import httpx
import pytest
from fastapi.testclient import TestClient

from app import main

may_khach = TestClient(main.app)

SAN_PHAM_MAU = {
    1: {"ma": 1, "ten": "Ban phim co", "gia": 890000, "ton_kho": 25},
    4: {"ma": 4, "ten": "Tai nghe", "gia": 590000, "ton_kho": 0},
}


class PhanHoiGia:
    def __init__(self, ma_trang_thai, du_lieu=None):
        self.status_code = ma_trang_thai
        self._du_lieu = du_lieu

    def json(self):
        return self._du_lieu


@pytest.fixture(autouse=True)
def lam_moi_du_lieu():
    main.danh_sach_don_hang.clear()


@pytest.fixture
def gia_lap_san_pham(monkeypatch):
    def lay_gia(url, timeout):
        ma = int(url.rsplit("/", 1)[-1])
        if ma in SAN_PHAM_MAU:
            return PhanHoiGia(200, SAN_PHAM_MAU[ma])
        return PhanHoiGia(404, {"detail": "Khong tim thay san pham"})

    monkeypatch.setattr(main.httpx, "get", lay_gia)


def test_health():
    phan_hoi = may_khach.get("/health")
    assert phan_hoi.status_code == 200
    assert phan_hoi.json()["dich_vu"] == "don-hang"


def test_tao_don_hang_thanh_cong(gia_lap_san_pham):
    phan_hoi = may_khach.post("/don-hang", json={"ma_san_pham": 1, "so_luong": 2})
    assert phan_hoi.status_code == 201
    assert phan_hoi.json()["tong_tien"] == 1780000
    assert phan_hoi.json()["ma_don"] == 1
    assert len(may_khach.get("/don-hang").json()) == 1


def test_san_pham_khong_ton_tai(gia_lap_san_pham):
    phan_hoi = may_khach.post("/don-hang", json={"ma_san_pham": 999, "so_luong": 1})
    assert phan_hoi.status_code == 404


def test_san_pham_het_hang(gia_lap_san_pham):
    phan_hoi = may_khach.post("/don-hang", json={"ma_san_pham": 4, "so_luong": 1})
    assert phan_hoi.status_code == 409


def test_so_luong_khong_hop_le(gia_lap_san_pham):
    phan_hoi = may_khach.post("/don-hang", json={"ma_san_pham": 1, "so_luong": 0})
    assert phan_hoi.status_code == 422


def test_dich_vu_san_pham_khong_phan_hoi(monkeypatch):
    def loi_ket_noi(url, timeout):
        raise httpx.ConnectError("khong ket noi duoc")

    monkeypatch.setattr(main.httpx, "get", loi_ket_noi)
    phan_hoi = may_khach.post("/don-hang", json={"ma_san_pham": 1, "so_luong": 1})
    assert phan_hoi.status_code == 503


def test_dich_vu_san_pham_tra_loi_bat_thuong(monkeypatch):
    monkeypatch.setattr(main.httpx, "get", lambda url, timeout: PhanHoiGia(500))
    phan_hoi = may_khach.post("/don-hang", json={"ma_san_pham": 1, "so_luong": 1})
    assert phan_hoi.status_code == 502

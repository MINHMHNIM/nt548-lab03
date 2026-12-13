from fastapi.testclient import TestClient

from app.main import app

may_khach = TestClient(app)


def test_health():
    phan_hoi = may_khach.get("/health")
    assert phan_hoi.status_code == 200
    assert phan_hoi.json() == {"trang_thai": "ok", "dich_vu": "san-pham"}


def test_liet_ke_tat_ca_san_pham():
    phan_hoi = may_khach.get("/san-pham")
    assert phan_hoi.status_code == 200
    assert len(phan_hoi.json()) == 4


def test_chi_lay_san_pham_con_hang():
    phan_hoi = may_khach.get("/san-pham", params={"con_hang": "true"})
    assert phan_hoi.status_code == 200
    assert all(sp["ton_kho"] > 0 for sp in phan_hoi.json())
    assert len(phan_hoi.json()) == 3


def test_lay_mot_san_pham():
    phan_hoi = may_khach.get("/san-pham/1")
    assert phan_hoi.status_code == 200
    assert phan_hoi.json()["ten"] == "Ban phim co"


def test_san_pham_khong_ton_tai():
    phan_hoi = may_khach.get("/san-pham/999")
    assert phan_hoi.status_code == 404


def test_ma_san_pham_sai_kieu():
    phan_hoi = may_khach.get("/san-pham/abc")
    assert phan_hoi.status_code == 422

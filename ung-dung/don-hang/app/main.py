import os
from threading import Lock

import httpx
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

from app.do_luong import gan_do_luong

SAN_PHAM_URL = os.getenv("SAN_PHAM_URL", "http://san-pham:8000")

app = FastAPI(title="Dich vu don hang", version="1.1.0")
so_dang_ky = gan_do_luong(app)


class YeuCauDatHang(BaseModel):
    ma_san_pham: int
    so_luong: int = Field(gt=0, le=100)


class DonHang(BaseModel):
    ma_don: int
    ma_san_pham: int
    ten_san_pham: str
    so_luong: int
    tong_tien: int


danh_sach_don_hang: list[DonHang] = []
khoa_ghi = Lock()


def lay_san_pham(ma: int) -> dict | None:
    try:
        phan_hoi = httpx.get(f"{SAN_PHAM_URL}/san-pham/{ma}", timeout=3.0)
    except httpx.HTTPError as loi:
        raise HTTPException(status_code=503, detail="Khong goi duoc dich vu san pham") from loi
    if phan_hoi.status_code == 404:
        return None
    if phan_hoi.status_code != 200:
        raise HTTPException(status_code=502, detail="Dich vu san pham tra loi bat thuong")
    return phan_hoi.json()


@app.get("/health")
def kiem_tra_suc_khoe():
    return {"trang_thai": "ok", "dich_vu": "don-hang"}


@app.get("/don-hang", response_model=list[DonHang])
def liet_ke_don_hang():
    return danh_sach_don_hang


@app.post("/don-hang", response_model=DonHang, status_code=201)
def tao_don_hang(yeu_cau: YeuCauDatHang):
    san_pham = lay_san_pham(yeu_cau.ma_san_pham)
    if san_pham is None:
        raise HTTPException(status_code=404, detail="San pham khong ton tai")
    if san_pham["ton_kho"] < yeu_cau.so_luong:
        raise HTTPException(status_code=409, detail="San pham khong du hang")
    with khoa_ghi:
        don_hang = DonHang(
            ma_don=len(danh_sach_don_hang) + 1,
            ma_san_pham=yeu_cau.ma_san_pham,
            ten_san_pham=san_pham["ten"],
            so_luong=yeu_cau.so_luong,
            tong_tien=san_pham["gia"] * yeu_cau.so_luong,
        )
        danh_sach_don_hang.append(don_hang)
    return don_hang

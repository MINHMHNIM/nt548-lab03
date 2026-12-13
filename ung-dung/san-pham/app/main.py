from fastapi import FastAPI, HTTPException
from pydantic import BaseModel

from app.do_luong import gan_do_luong

app = FastAPI(title="Dich vu san pham", version="1.1.0")
so_dang_ky = gan_do_luong(app)


class SanPham(BaseModel):
    ma: int
    ten: str
    gia: int
    ton_kho: int


DANH_SACH_SAN_PHAM = {
    1: SanPham(ma=1, ten="Ban phim co", gia=890000, ton_kho=25),
    2: SanPham(ma=2, ten="Chuot khong day", gia=350000, ton_kho=40),
    3: SanPham(ma=3, ten="Man hinh 24 inch", gia=3290000, ton_kho=8),
    4: SanPham(ma=4, ten="Tai nghe", gia=590000, ton_kho=0),
}


@app.get("/health")
def kiem_tra_suc_khoe():
    return {"trang_thai": "ok", "dich_vu": "san-pham"}


@app.get("/san-pham", response_model=list[SanPham])
def liet_ke_san_pham(con_hang: bool = False):
    ket_qua = list(DANH_SACH_SAN_PHAM.values())
    if con_hang:
        ket_qua = [sp for sp in ket_qua if sp.ton_kho > 0]
    return ket_qua


@app.get("/san-pham/{ma}", response_model=SanPham)
def lay_san_pham(ma: int):
    san_pham = DANH_SACH_SAN_PHAM.get(ma)
    if san_pham is None:
        raise HTTPException(status_code=404, detail="Khong tim thay san pham")
    return san_pham

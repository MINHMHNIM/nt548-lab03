import asyncio
import os
import time

from fastapi import FastAPI, Request, Response
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    CollectorRegistry,
    Counter,
    Histogram,
    ProcessCollector,
    generate_latest,
)

DUONG_DAN_BO_QUA = {"/metrics", "/health"}
NGUONG_DO_TRE = (0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0)


def gan_do_luong(app: FastAPI) -> CollectorRegistry:
    so_dang_ky = CollectorRegistry()
    ProcessCollector(registry=so_dang_ky)
    so_request = Counter(
        "http_requests_total",
        "So request HTTP da xu ly",
        ["method", "path", "status"],
        registry=so_dang_ky,
    )
    do_tre = Histogram(
        "http_request_duration_seconds",
        "Thoi gian xu ly request HTTP (giay)",
        ["method", "path"],
        buckets=NGUONG_DO_TRE,
        registry=so_dang_ky,
    )

    @app.middleware("http")
    async def ghi_do_luong(request: Request, call_next):
        if request.url.path in DUONG_DAN_BO_QUA:
            return await call_next(request)
        bat_dau = time.perf_counter()
        tre_gia_lap = int(os.getenv("DO_TRE_GIA_LAP_MS", "0"))
        if tre_gia_lap > 0:
            await asyncio.sleep(tre_gia_lap / 1000)
        ma_trang_thai = 500
        try:
            phan_hoi = await call_next(request)
            ma_trang_thai = phan_hoi.status_code
            return phan_hoi
        finally:
            route = request.scope.get("route")
            duong_dan = route.path if route is not None else "khong-khop"
            so_request.labels(request.method, duong_dan, str(ma_trang_thai)).inc()
            do_tre.labels(request.method, duong_dan).observe(time.perf_counter() - bat_dau)

    @app.get("/metrics", include_in_schema=False)
    def xuat_metrics():
        return Response(generate_latest(so_dang_ky), media_type=CONTENT_TYPE_LATEST)

    return so_dang_ky

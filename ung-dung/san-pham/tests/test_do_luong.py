from fastapi.testclient import TestClient
from prometheus_client.parser import text_string_to_metric_families

from app.main import app

may_khach = TestClient(app)


def gia_tri(ten_mau, **nhan):
    van_ban = may_khach.get("/metrics").text
    for ho in text_string_to_metric_families(van_ban):
        for mau in ho.samples:
            if mau.name == ten_mau and all(mau.labels.get(k) == v for k, v in nhan.items()):
                return mau.value
    return 0.0


def test_metrics_dung_dinh_dang_prometheus():
    phan_hoi = may_khach.get("/metrics")
    assert phan_hoi.status_code == 200
    assert phan_hoi.headers["content-type"].startswith("text/plain")
    assert "# TYPE http_requests_total counter" in phan_hoi.text
    assert "# TYPE http_request_duration_seconds histogram" in phan_hoi.text


def test_dem_request_theo_mau_duong_dan():
    nhan = {"method": "GET", "path": "/san-pham/{ma}", "status": "200"}
    truoc = gia_tri("http_requests_total", **nhan)
    may_khach.get("/san-pham/1")
    assert gia_tri("http_requests_total", **nhan) == truoc + 1


def test_dem_ma_trang_thai_404():
    nhan = {"method": "GET", "path": "/san-pham/{ma}", "status": "404"}
    truoc = gia_tri("http_requests_total", **nhan)
    may_khach.get("/san-pham/999")
    assert gia_tri("http_requests_total", **nhan) == truoc + 1


def test_khong_dem_health_va_metrics():
    may_khach.get("/health")
    van_ban = may_khach.get("/metrics").text
    assert 'path="/health"' not in van_ban
    assert 'path="/metrics"' not in van_ban


def test_duong_dan_khong_khop():
    nhan = {"method": "GET", "path": "khong-khop", "status": "404"}
    truoc = gia_tri("http_requests_total", **nhan)
    may_khach.get("/khong-co-trang-nay")
    assert gia_tri("http_requests_total", **nhan) == truoc + 1


def test_do_tre_gia_lap(monkeypatch):
    monkeypatch.setenv("DO_TRE_GIA_LAP_MS", "60")
    nhan = {"method": "GET", "path": "/san-pham"}
    truoc = gia_tri("http_request_duration_seconds_sum", **nhan)
    may_khach.get("/san-pham")
    assert gia_tri("http_request_duration_seconds_sum", **nhan) - truoc >= 0.06


def test_loi_khong_bat_duoc_dem_la_500():
    def gay_loi():
        raise RuntimeError("loi thu")

    app.add_api_route("/loi-thu", gay_loi, methods=["GET"])
    may_khach_loi = TestClient(app, raise_server_exceptions=False)
    nhan = {"method": "GET", "path": "/loi-thu", "status": "500"}
    truoc = gia_tri("http_requests_total", **nhan)
    assert may_khach_loi.get("/loi-thu").status_code == 500
    assert gia_tri("http_requests_total", **nhan) == truoc + 1

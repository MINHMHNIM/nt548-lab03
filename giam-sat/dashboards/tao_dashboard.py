import json
import sys

DS = {"type": "prometheus", "uid": "${datasource}"}


class Bo:
    def __init__(self):
        self.ds = []
        self.id = 0

    def them(self, loai, tieu_de, x, y, w, h, truy_van, don_vi=None, mo_ta=None, tuy_chon=None, cau_hinh=None, nguong=None):
        self.id += 1
        mac_dinh = {}
        if don_vi:
            mac_dinh["unit"] = don_vi
        if nguong:
            mac_dinh["thresholds"] = {"mode": "absolute", "steps": nguong}
            mac_dinh["color"] = {"mode": "thresholds"}
        if cau_hinh:
            mac_dinh.update(cau_hinh)
        bang = {
            "id": self.id,
            "type": loai,
            "title": tieu_de,
            "gridPos": {"x": x, "y": y, "w": w, "h": h},
            "datasource": DS,
            "targets": [dict({"refId": chr(65 + i), "datasource": DS}, **t) for i, t in enumerate(truy_van)],
            "fieldConfig": {"defaults": mac_dinh, "overrides": []},
            "options": tuy_chon or {},
        }
        if mo_ta:
            bang["description"] = mo_ta
        self.ds.append(bang)


def stat(ve=True):
    return {
        "reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False},
        "colorMode": "value",
        "graphMode": "area" if ve else "none",
        "justifyMode": "auto",
        "textMode": "value",
    }


CHUOI = {"legend": {"displayMode": "table", "placement": "right", "calcs": ["lastNotNull", "max"]}, "tooltip": {"mode": "multi", "sort": "desc"}}
CHUOI_DUOI = {"legend": {"displayMode": "list", "placement": "bottom"}, "tooltip": {"mode": "multi", "sort": "desc"}}
DUONG = {"custom": {"drawStyle": "line", "lineWidth": 2, "fillOpacity": 15, "showPoints": "never"}}
XANH = [{"color": "green", "value": None}]


def bien_datasource():
    return {
        "name": "datasource",
        "label": "Nguồn dữ liệu",
        "type": "datasource",
        "query": "prometheus",
        "current": {"text": "Prometheus", "value": "prometheus"},
        "hide": 0,
    }


def bien_truy_van(ten, nhan, truy_van):
    return {
        "name": ten,
        "label": nhan,
        "type": "query",
        "datasource": DS,
        "query": {"query": truy_van, "refId": "bien"},
        "definition": truy_van,
        "refresh": 2,
        "multi": True,
        "includeAll": True,
        "current": {"text": ["All"], "value": ["$__all"]},
        "sort": 1,
        "hide": 0,
    }


def dashboard(uid, tieu_de, mo_ta, bien, bang):
    return {
        "uid": uid,
        "title": tieu_de,
        "description": mo_ta,
        "tags": ["nt548", "lab3"],
        "timezone": "browser",
        "editable": True,
        "graphTooltip": 1,
        "schemaVersion": 39,
        "version": 1,
        "refresh": "15s",
        "time": {"from": "now-30m", "to": "now"},
        "templating": {"list": [bien_datasource()] + bien},
        "annotations": {"list": []},
        "links": [],
        "panels": bang,
    }


def cum():
    b = Bo()
    ns = 'namespace=~"$namespace"'
    cont = f'{ns}, container!="", image!=""'
    b.them("stat", "Số pod", 0, 0, 4, 4, [{"expr": f"count(kube_pod_info{{{ns}}})"}], tuy_chon=stat(), nguong=XANH,
           mo_ta="Tổng số pod trong các namespace đang chọn")
    b.them("stat", "Pod Running", 4, 0, 4, 4, [{"expr": f'sum(kube_pod_status_phase{{{ns}, phase="Running"}})'}], tuy_chon=stat(), nguong=XANH)
    b.them("stat", "Pod Pending", 8, 0, 4, 4, [{"expr": f'sum(kube_pod_status_phase{{{ns}, phase="Pending"}})'}], tuy_chon=stat(),
           nguong=[{"color": "green", "value": None}, {"color": "orange", "value": 1}])
    b.them("stat", "Pod Failed / Unknown", 12, 0, 4, 4, [{"expr": f'sum(kube_pod_status_phase{{{ns}, phase=~"Failed|Unknown"}})'}], tuy_chon=stat(),
           nguong=[{"color": "green", "value": None}, {"color": "red", "value": 1}])
    b.them("gauge", "CPU node", 16, 0, 4, 4, [{"expr": '(1 - avg(rate(node_cpu_seconds_total{mode="idle"}[2m]))) * 100'}],
           don_vi="percent", cau_hinh={"min": 0, "max": 100},
           nguong=[{"color": "green", "value": None}, {"color": "orange", "value": 70}, {"color": "red", "value": 80}],
           tuy_chon={"reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}})
    b.them("gauge", "RAM node", 20, 0, 4, 4, [{"expr": "(1 - sum(node_memory_MemAvailable_bytes) / sum(node_memory_MemTotal_bytes)) * 100"}],
           don_vi="percent", cau_hinh={"min": 0, "max": 100},
           nguong=[{"color": "green", "value": None}, {"color": "orange", "value": 75}, {"color": "red", "value": 90}],
           tuy_chon={"reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}})
    b.them("timeseries", "CPU theo namespace", 0, 4, 12, 9,
           [{"expr": f"sum by (namespace) (rate(container_cpu_usage_seconds_total{{{cont}}}[2m]))", "legendFormat": "{{namespace}}"}],
           don_vi="cores", cau_hinh=DUONG, tuy_chon=CHUOI, mo_ta="Số core CPU các container đang dùng, cộng theo namespace")
    b.them("timeseries", "RAM theo namespace", 12, 4, 12, 9,
           [{"expr": f"sum by (namespace) (container_memory_working_set_bytes{{{cont}}})", "legendFormat": "{{namespace}}"}],
           don_vi="bytes", cau_hinh=DUONG, tuy_chon=CHUOI, mo_ta="Bộ nhớ working set của container, cộng theo namespace")
    b.them("timeseries", "Số pod theo namespace", 0, 13, 12, 8,
           [{"expr": f"count by (namespace) (kube_pod_info{{{ns}}})", "legendFormat": "{{namespace}}"}],
           don_vi="short", cau_hinh=DUONG, tuy_chon=CHUOI)
    b.them("bargauge", "Trạng thái pod theo namespace", 12, 13, 12, 8,
           [{"expr": f"sum by (namespace, phase) (kube_pod_status_phase{{{ns}}}) > 0", "legendFormat": "{{namespace}} · {{phase}}", "instant": True}],
           don_vi="short", nguong=XANH,
           tuy_chon={"orientation": "horizontal", "displayMode": "gradient", "showUnfilled": True,
                     "reduceOptions": {"calcs": ["lastNotNull"], "fields": "", "values": False}})
    b.them("timeseries", "CPU theo pod (top 10)", 0, 21, 12, 9,
           [{"expr": f"topk(10, sum by (namespace, pod) (rate(container_cpu_usage_seconds_total{{{cont}}}[2m])))", "legendFormat": "{{namespace}}/{{pod}}"}],
           don_vi="cores", cau_hinh=DUONG, tuy_chon=CHUOI)
    b.them("timeseries", "RAM theo pod (top 10)", 12, 21, 12, 9,
           [{"expr": f"topk(10, sum by (namespace, pod) (container_memory_working_set_bytes{{{cont}}}))", "legendFormat": "{{namespace}}/{{pod}}"}],
           don_vi="bytes", cau_hinh=DUONG, tuy_chon=CHUOI)
    b.them("table", "Pod chưa chạy (Pending / Failed / Unknown)", 0, 30, 24, 7,
           [{"expr": f'kube_pod_status_phase{{{ns}, phase=~"Pending|Failed|Unknown"}} == 1', "instant": True, "format": "table"}],
           tuy_chon={"showHeader": True},
           mo_ta="Bảng trống nghĩa là mọi pod đều Running hoặc Succeeded")
    b.ds[-1]["transformations"] = [{"id": "organize", "options": {
        "excludeByName": {"Time": True, "Value": True, "__name__": True, "container": True, "endpoint": True, "instance": True, "job": True, "service": True, "uid": True},
        "renameByName": {"namespace": "Namespace", "pod": "Pod", "phase": "Trạng thái"}}}]
    bien = [bien_truy_van("namespace", "Namespace", "label_values(kube_pod_info, namespace)")]
    return dashboard("nt548-cum", "NT548 - Tổng quan cụm theo namespace",
                     "CPU, RAM, số lượng và trạng thái pod theo namespace (lọc bằng biến namespace)", bien, b.ds)


def ung_dung():
    b = Bo()
    loc = 'namespace="nt548", job=~"$dich_vu"'
    b.them("stat", "Request/giây", 0, 0, 6, 4, [{"expr": f"sum(rate(http_requests_total{{{loc}}}[1m]))"}], don_vi="reqps",
           tuy_chon=stat(), nguong=XANH)
    b.them("stat", "Tỉ lệ thành công (2xx)", 6, 0, 6, 4,
           [{"expr": f'(sum(rate(http_requests_total{{{loc}, status=~"2.."}}[2m])) or vector(0)) / sum(rate(http_requests_total{{{loc}}}[2m]))'}],
           don_vi="percentunit", tuy_chon=stat(),
           nguong=[{"color": "red", "value": None}, {"color": "orange", "value": 0.9}, {"color": "green", "value": 0.99}],
           mo_ta="Alert Nt548AppLowSuccessRate bắn khi tỉ lệ này dưới 90% ở một dịch vụ")
    b.them("stat", "Độ trễ p95", 12, 0, 6, 4,
           [{"expr": f"histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{{{loc}}}[2m])))"}],
           don_vi="s", tuy_chon=stat(),
           nguong=[{"color": "green", "value": None}, {"color": "orange", "value": 0.25}, {"color": "red", "value": 0.5}])
    b.them("stat", "Pod sẵn sàng / mong muốn", 18, 0, 6, 4,
           [{"expr": 'sum(kube_deployment_status_replicas_available{namespace="nt548"})', "legendFormat": "Sẵn sàng"},
            {"expr": 'sum(kube_deployment_spec_replicas{namespace="nt548"})', "legendFormat": "Mong muốn"}],
           tuy_chon=dict(stat(False), textMode="value_and_name"), nguong=XANH)
    b.them("timeseries", "Request rate theo dịch vụ", 0, 4, 12, 8,
           [{"expr": f"sum by (job) (rate(http_requests_total{{{loc}}}[1m]))", "legendFormat": "{{job}}"}],
           don_vi="reqps", cau_hinh=DUONG, tuy_chon=CHUOI_DUOI)
    b.them("timeseries", "Error rate (mã khác 2xx) theo dịch vụ", 12, 4, 12, 8,
           [{"expr": f'(sum by (job) (rate(http_requests_total{{{loc}, status!~"2.."}}[2m])) or (sum by (job) (rate(http_requests_total{{{loc}}}[2m])) * 0)) / sum by (job) (rate(http_requests_total{{{loc}}}[2m]))',
             "legendFormat": "{{job}}"}],
           don_vi="percentunit", cau_hinh=dict(DUONG, min=0, max=1), tuy_chon=CHUOI_DUOI,
           mo_ta="Tỉ lệ request trả 4xx hoặc 5xx (ví dụ 404, 503); alert Nt548AppLowSuccessRate bắn khi tỉ lệ thành công dưới 90%, tức error rate trên 10%")
    b.them("timeseries", "Độ trễ p50 / p95 / p99 theo dịch vụ", 0, 12, 12, 8,
           [{"expr": f"histogram_quantile({q}, sum by (job, le) (rate(http_request_duration_seconds_bucket{{{loc}}}[2m])))", "legendFormat": f"{{{{job}}}} p{int(q * 100)}"}
            for q in (0.5, 0.95, 0.99)],
           don_vi="s", cau_hinh=DUONG, tuy_chon=CHUOI_DUOI,
           mo_ta="Alert Nt548AppHighLatency bắn khi p95 vượt 500ms")
    b.them("timeseries", "Số replica theo deployment", 12, 12, 12, 8,
           [{"expr": 'kube_deployment_status_replicas_available{namespace="nt548"}', "legendFormat": "{{deployment}} sẵn sàng"},
            {"expr": 'kube_deployment_spec_replicas{namespace="nt548"}', "legendFormat": "{{deployment}} mong muốn"}],
           don_vi="short", cau_hinh=dict(DUONG, decimals=0, min=0), tuy_chon=CHUOI_DUOI)
    b.them("timeseries", "Request theo mã trạng thái", 0, 20, 12, 8,
           [{"expr": f"sum by (status) (rate(http_requests_total{{{loc}}}[1m]))", "legendFormat": "{{status}}"}],
           don_vi="reqps", cau_hinh=dict(DUONG, custom={"drawStyle": "line", "lineWidth": 1, "fillOpacity": 60, "showPoints": "never", "stacking": {"mode": "normal"}}),
           tuy_chon=CHUOI_DUOI)
    b.them("table", "Đường dẫn được gọi nhiều nhất (5 phút)", 12, 20, 12, 8,
           [{"expr": f"sort_desc(sum by (job, method, path) (rate(http_requests_total{{{loc}}}[5m])))", "instant": True, "format": "table"}],
           don_vi="reqps", tuy_chon={"showHeader": True})
    b.ds[-1]["transformations"] = [{"id": "organize", "options": {
        "excludeByName": {"Time": True},
        "renameByName": {"job": "Dịch vụ", "method": "Method", "path": "Đường dẫn", "Value": "Request/giây"}}}]
    bien = [bien_truy_van("dich_vu", "Dịch vụ", 'label_values(http_requests_total{namespace="nt548"}, job)')]
    return dashboard("nt548-ung-dung", "NT548 - Ứng dụng cửa hàng",
                     "Request rate, error rate, độ trễ và số replica của các dịch vụ trong namespace nt548", bien, b.ds)


thu_muc = sys.argv[1]
for ten, ham in (("nt548-tong-quan-cum.json", cum), ("nt548-ung-dung-cua-hang.json", ung_dung)):
    with open(f"{thu_muc}/{ten}", "w", encoding="utf-8") as f:
        json.dump(ham(), f, ensure_ascii=False, indent=2)
        f.write("\n")
    print("Da ghi", ten)

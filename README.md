# NT548 – Bài thực hành 03: Giám sát microservices trên Kubernetes với Prometheus, Grafana và Alertmanager

Ứng dụng cửa hàng 3 dịch vụ (dùng lại từ Lab 2) chạy trên một cluster k3s dùng **Cilium** làm CNI và ingress controller. Bộ giám sát **kube-prometheus-stack** thu thập metrics của cluster và ứng dụng, cảnh báo qua **Slack và Email**, hiển thị trên 2 dashboard Grafana tự xây. Giao diện Prometheus, Alertmanager, Grafana được mở qua **HTTPS** bằng chứng chỉ do **cert-manager** cấp.

```mermaid
flowchart LR
  NG[Trình duyệt] -->|HTTPS 443| ENV[Cilium Envoy<br/>ingress host network]
  ENV --> GF[Grafana]
  ENV --> PR[Prometheus]
  ENV --> AM[Alertmanager]
  ENV --> CV[cong-vao<br/>nginx]
  CV --> SP[san-pham<br/>/metrics]
  CV --> DH[don-hang<br/>/metrics]
  DH --> SP
  TT[tao-tai] --> CV
  PR -->|ServiceMonitor| SP
  PR -->|ServiceMonitor| DH
  PR -->|PrometheusRule| AM
  AM -->|Secret| SL[Slack]
  AM -->|Secret| EM[Gmail SMTP]
  CM[cert-manager<br/>ClusterIssuer self-signed] -.->|chứng chỉ TLS| ENV
```

## Đáp ứng yêu cầu

| Câu | Yêu cầu | Thực hiện | File |
| --- | --- | --- | --- |
| 1 | Helm kube-prometheus-stack vào namespace `monitoring`, cấu hình trong `values.yaml` không chứa bí mật, ghi rõ phiên bản chart | Release `giam-sat`, chart **96.2.1**: Prometheus, Alertmanager, Grafana, Node Exporter, kube-state-metrics, Prometheus Operator | `giam-sat/kube-prometheus-stack/values.yaml` |
| 2 | cert-manager, ClusterIssuer self-signed, Ingress TLS qua Cilium (`ingressClassName: cilium`), mỗi giao diện một hostname | ClusterIssuer `nt548-tu-ky` (selfSigned) cấp CA `nt548-ca`, ClusterIssuer `nt548-ca` ký chứng chỉ cho `grafana.*`, `prometheus.*`, `alertmanager.*` (và `cua-hang.*`) | `cum/cluster-issuer.yaml`, `giam-sat/ingress.yaml`, `cum/cilium-values.yaml` |
| 3 | ServiceMonitor được Prometheus chọn (label `release`), Service có port đặt tên, target UP | ServiceMonitor `nt548-cua-hang` (label `release: giam-sat`) lấy `/metrics` qua port `http` của `san-pham`, `don-hang` | `giam-sat/service-monitor.yaml` |
| 4 | ≥ 3 PrometheusRule (≥ 1 cho ứng dụng), đủ `expr`, `for`, `severity`, `summary`, `description`; Alertmanager gửi Slack + Email, bí mật trong Secret; gây lỗi để Firing | 4 rule `Nt548AppDown`, `Nt548AppLowSuccessRate`, `Nt548NodeCPUHigh` (3 rule theo gợi ý của thầy) và `Nt548AppHighLatency`; Alertmanager đọc webhook Slack và mật khẩu Gmail từ Secret `alertmanager-thong-bao` qua `api_url_file`, `smtp_auth_password_file`; `scripts/gay_loi.sh` gây lỗi | `giam-sat/prometheus-rule.yaml`, `scripts/cau_hinh_thong_bao.sh`, `scripts/gay_loi.sh` |
| 5 | Dashboard tự xây: CPU, RAM, số pod, trạng thái pod theo namespace, có biến namespace; dashboard ứng dụng ≥ 4 panel; JSON nạp qua ConfigMap | `NT548 - Tổng quan cụm theo namespace` (13 panel, biến `namespace`), `NT548 - Ứng dụng cửa hàng` (10 panel: request rate, error rate, độ trễ p50/p95/p99, replica…); nạp bằng ConfigMap label `grafana_dashboard: "1"`; tắt dashboard có sẵn của chart | `giam-sat/dashboards/` |

## Phiên bản

| Thành phần | Phiên bản | Nguồn |
| --- | --- | --- |
| kube-prometheus-stack | **96.2.1** | `oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack` |
| Cilium | **1.20.5** | `https://helm.cilium.io` |
| cert-manager | **v1.21.3** | `oci://quay.io/jetstack/charts/cert-manager` |
| k3s (Kubernetes) | v1.36.7+k3s1 | Cilium 1.20 kiểm thử với Kubernetes 1.33–1.36 |
| Helm | v4.3.3 | `get.helm.sh` (kiểm tra SHA-256) |
| Ứng dụng | 1.1.0 | build trên node từ `ung-dung/` |

Tất cả phiên bản nằm trong `scripts/phien_ban.env`.

## Cấu trúc

```
ha-tang/              Terraform: EC2 t3.large (Ubuntu 24.04) + Elastic IP + Security Group
cum/                  values Cilium, values cert-manager, ClusterIssuer
giam-sat/             values kube-prometheus-stack, Ingress, ServiceMonitor, PrometheusRule, dashboards
ung-dung/             3 dịch vụ (san-pham, don-hang có /metrics; cong-vao là nginx) + manifest k8s
scripts/              cài đặt, triển khai, cấu hình thông báo, gây lỗi, kiểm tra
.github/workflows/    CI: pytest, promtool check rules, amtool check-config, shellcheck
```

## Alert rule

| Rule | Điều kiện (`expr`) | `for` | `severity` |
| --- | --- | --- | --- |
| `Nt548AppDown` | Deployment `san-pham`, `don-hang` hoặc `cong-vao` không còn pod sẵn sàng (`kube_deployment_status_replicas_available == 0`) | 1m | critical |
| `Nt548AppLowSuccessRate` | Tỉ lệ request trả mã 2xx của một dịch vụ dưới 90% trong 2 phút (404, 409, 5xx đều tính là không thành công) | 1m | warning |
| `Nt548NodeCPUHigh` | CPU node trên 80% (`node_cpu_seconds_total`, mode idle) | 2m | warning |
| `Nt548AppHighLatency` | Độ trễ p95 của một dịch vụ trên 500 ms | 2m | warning |

`Nt548AppDown` không dùng `up == 0`: khi scale về 0 thì target biến mất khỏi Prometheus, không còn chuỗi `up` nào để so sánh. Rule tỉ lệ thành công dùng `... or ... * 0` để vẫn bắn khi một dịch vụ không còn request 2xx nào (ví dụ `don-hang` trả 503 toàn bộ).

## Đối chiếu gợi ý của thầy

| Gợi ý | Thực hiện trong repo |
| --- | --- |
| Ứng dụng microservice có sẵn, có metrics endpoint | Ứng dụng cửa hàng từ Lab 2; `san-pham`, `don-hang` xuất `/metrics` (request, mã trạng thái, độ trễ) |
| Helm chart cài Prometheus, Alertmanager, Grafana | kube-prometheus-stack 96.2.1, release `giam-sat` |
| Ingress 3 hostname | `grafana.*`, `prometheus.*`, `alertmanager.*` (thêm `cua-hang.*` cho ứng dụng) |
| ServiceMonitor: lấy mẫu của chart (`kubectl get servicemonitor -n monitoring -o yaml`), sửa lại cho ứng dụng | `giam-sat/service-monitor.yaml`: cùng cấu trúc với ServiceMonitor của chart, đổi `namespaceSelector`, `selector`, `endpoints` và giữ label `release: giam-sat` |
| 3 alert rule: app down, tỉ lệ thành công thấp (ví dụ 50% trả 404), CPU quá tải | `Nt548AppDown`, `Nt548AppLowSuccessRate`, `Nt548NodeCPUHigh`; kịch bản `gay_loi.sh loi-404` tái hiện đúng ví dụ 50% request trả 404 |
| Dashboard JSON ≥ 4 panel (request rate, error rate, số replica…) nạp qua ConfigMap | Dashboard ứng dụng 10 panel; ConfigMap có label `grafana_dashboard: "1"` giống ConfigMap dashboard của chart (`kubectl get configmap -n monitoring`), xem YAML sinh ra bằng `kubectl kustomize giam-sat/dashboards` |

## Ứng dụng và metrics

`san-pham` và `don-hang` (FastAPI) có middleware `app/do_luong.py` xuất ở `/metrics`:

| Metric | Loại | Nhãn |
| --- | --- | --- |
| `http_requests_total` | counter | `method`, `path` (mẫu route, ví dụ `/san-pham/{ma}`), `status` |
| `http_request_duration_seconds` | histogram | `method`, `path` |

`/metrics` và `/health` không được đếm. Biến môi trường `DO_TRE_GIA_LAP_MS` làm chậm mỗi request (dùng để demo cảnh báo độ trễ). Deployment `tao-tai` gửi request đều đặn để dashboard luôn có dữ liệu; lúc bình thường mọi request đều trả 2xx, biến `TI_LE_404` (0–1) cho nó gọi sản phẩm không tồn tại để tạo lỗi 404.

Unit test: 13 test cho `san-pham`, 14 test cho `don-hang`, độ phủ 100% (gồm cả module đo lường).

## Cài đặt

### 1. Chuẩn bị (một lần)

- Repo này ở chế độ **public** trên GitHub (máy chủ tự `git clone` khi khởi động).
- AWS Academy Learner Lab đã **Start Lab**, file `~/.aws/credentials` đã cập nhật, có `~/.ssh/labsuser.pem`.
- Terraform ≥ 1.10, AWS CLI v2.
- **Slack**: tạo workspace, vào <https://api.slack.com/apps> → *Create New App* → *Incoming Webhooks* → bật → *Add New Webhook to Workspace*, chọn kênh, lấy URL dạng `https://hooks.slack.com/services/...`.
- **Gmail**: dùng một tài khoản Gmail riêng cho nhóm, bật *Xác minh 2 bước*, tạo *Mật khẩu ứng dụng* (App Password, 16 ký tự) tại <https://myaccount.google.com/apppasswords>.

### 2. Tạo máy chủ và cluster

```powershell
cd ha-tang
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars
terraform init
terraform apply
```

Trong `terraform.tfvars` ghi IP của từng thành viên (lấy bằng `curl.exe -s https://checkip.amazonaws.com`), dạng `x.x.x.x/32`. Security Group chỉ mở cổng 22, 80, 443 cho các IP này.

Khi máy khởi động, `scripts/cai_dat.sh` tự chạy (khoảng 10–15 phút):

1. Cài k3s **không** flannel, kube-proxy, traefik, servicelb.
2. Cài Cilium: `kubeProxyReplacement=true`, ingress controller ở chế độ host network (Envoy nghe trực tiếp cổng 80/443 của máy), dải pod `10.42.0.0/16`.
3. Build 3 image ứng dụng và nạp vào containerd của k3s.
4. `scripts/trien_khai.sh`: cert-manager → ClusterIssuer → kube-prometheus-stack → ứng dụng → ServiceMonitor, PrometheusRule, dashboard → Ingress TLS.

Theo dõi và lấy thông tin truy cập:

```powershell
$ip = terraform output -raw public_ip
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo tail -n 30 /var/log/nt548-cai-dat.log"
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo cat /etc/nt548/thong-tin.txt"
```

Tên miền dùng dịch vụ `sslip.io` (`grafana.<ip-gạch-ngang>.sslip.io` tự trỏ về IP), không cần sửa file hosts. Máy dùng Elastic IP nên tên miền giữ nguyên qua các lần Start Lab.

### 3. Tin chứng chỉ HTTPS (tuỳ chọn)

Chứng chỉ do CA tự ký `nt548-ca` cấp, nên trình duyệt sẽ cảnh báo cho đến khi máy tin CA này:

```powershell
scp -i $HOME\.ssh\labsuser.pem "ubuntu@${ip}:nt548-ca.crt" .
Import-Certificate -FilePath .\nt548-ca.crt -CertStoreLocation Cert:\CurrentUser\Root
```

### 4. Cấu hình Slack và Email

```bash
ssh -i ~/.ssh/labsuser.pem ubuntu@<ip>
sudo bash /opt/nt548-lab03/scripts/cau_hinh_thong_bao.sh
sudo bash /opt/nt548-lab03/scripts/gay_loi.sh thu-thong-bao
```

Script hỏi địa chỉ Gmail, mật khẩu ứng dụng Gmail và webhook Slack (hai giá trị sau không hiện khi gõ), ghi vào Secret `alertmanager-thong-bao`, rồi cập nhật Alertmanager. `thu-thong-bao` gửi một cảnh báo thử để kiểm tra cả hai kênh.

Bí mật không nằm trong repo hay `values.yaml`:

| Bí mật | Nơi lưu | Alertmanager đọc bằng |
| --- | --- | --- |
| Slack webhook URL | Secret `alertmanager-thong-bao`, key `slack-webhook-url` | `api_url_file` |
| Mật khẩu ứng dụng Gmail | Secret `alertmanager-thong-bao`, key `smtp-password` | `smtp_auth_password_file` |
| Mật khẩu admin Grafana | Secret `grafana-admin` (sinh ngẫu nhiên) | `grafana.admin.existingSecret` |

Địa chỉ Gmail không phải bí mật nhưng cũng không ghi vào repo: `values.yaml` dùng `${EMAIL_CANH_BAO}`, `trien_khai.sh` thay bằng địa chỉ trong `/etc/nt548/thong-bao.env` lúc cài.

## Kiểm tra

```bash
sudo bash /opt/nt548-lab03/scripts/kiem_tra.sh
```

| Mã | Nội dung |
| --- | --- |
| TC01 | 3 Helm release đúng phiên bản chart (cilium 1.20.5, cert-manager v1.21.3, kube-prometheus-stack 96.2.1) |
| TC02 | Prometheus, Alertmanager, Grafana, Node Exporter, kube-state-metrics đều Ready trong `monitoring` |
| TC03 | Cilium là CNI, KubeProxyReplacement=True, có IngressClass `cilium` |
| TC04 | ClusterIssuer `nt548-tu-ky` (selfSigned) và `nt548-ca` Ready |
| TC05 | 4 Ingress dùng `ingressClassName: cilium`, có TLS, chứng chỉ Ready |
| TC06 | Grafana, Prometheus, Alertmanager trả 200 qua HTTPS (xác thực bằng CA `nt548-ca`); HTTP tự chuyển sang HTTPS |
| TC07 | ServiceMonitor được chọn, mọi target `san-pham`, `don-hang` đều UP |
| TC08 | Có metrics HTTP: request rate, nhãn mã trạng thái, bucket độ trễ |
| TC09 | 4 alert rule `Nt548*` được nạp, đủ `for`, `severity`, `summary`, `description` |
| TC10 | Alertmanager có Slack + Email, webhook và mật khẩu đọc từ Secret, không nằm trong cấu hình |
| TC11 | Grafana chỉ có 2 dashboard tự xây, nạp từ ConfigMap |

### Gây lỗi để cảnh báo chuyển sang Firing

```bash
sudo bash /opt/nt548-lab03/scripts/gay_loi.sh ngung-dich-vu
sudo bash /opt/nt548-lab03/scripts/gay_loi.sh trang-thai
sudo bash /opt/nt548-lab03/scripts/gay_loi.sh khoi-phuc
```

| Kịch bản | Làm gì | Cảnh báo Firing sau |
| --- | --- | --- |
| `ngung-dich-vu` | Scale `san-pham` về 0 | `Nt548AppDown` (san-pham) và `Nt548AppLowSuccessRate` (don-hang trả 503), ~1–2 phút |
| `loi-404` | `tao-tai` gọi sản phẩm không tồn tại: mỗi vòng 1 request 200 và 1 request 404 | `Nt548AppLowSuccessRate` (san-pham, tỉ lệ thành công 50%), ~1–2 phút |
| `cham` | `don-hang` chậm 800 ms mỗi request | `Nt548AppHighLatency`, ~2–3 phút |
| `cpu-cao` | Pod chiếm 2 core trong 6 phút | `Nt548NodeCPUHigh`, ~2–3 phút |
| `thu-thong-bao` | Gửi cảnh báo thử bằng `amtool` | Ngay (Slack + Email trong ~30 giây) |
| `khoi-phuc` | Đưa mọi thứ về bình thường (san-pham 2 replica, hết 404, hết độ trễ, xoá pod ép CPU) | Slack/Email nhận thông báo RESOLVED |

Xem trực tiếp trên Prometheus (*Alerts*), Alertmanager và dashboard *NT548 - Ứng dụng cửa hàng*; riêng kịch bản `cpu-cao` xem dashboard *NT548 - Tổng quan cụm theo namespace* và chọn thêm namespace `nt548-kiem-thu`.

### Lưu ý khi đọc kết quả

- Giao diện Prometheus và dòng *Bắt đầu* trong tin Slack dùng giờ UTC (01:40 UTC là 08:40 giờ Việt Nam).
- `Nt548AppHighLatency` tính p95 bằng `histogram_quantile`, giá trị được nội suy trong bucket 0.5–1 s nên cảnh báo báo khoảng 975 ms dù độ trễ giả lập là 800 ms.
- Khi `ngung-dich-vu` scale `san-pham` về 0, ô *Pod sẵn sàng / mong muốn* vẫn là 4/4 vì số mong muốn cũng giảm theo; sự cố thể hiện ở panel *Số replica theo deployment*, *Request theo mã trạng thái* (xuất hiện 503) và cảnh báo `Nt548AppDown`.
- Alert `Watchdog` của chart luôn Firing và đi tới receiver `null`; chỉ alert có nhãn `nhom="nt548"` mới được gửi Slack và Email.
- Alertmanager gom alert theo `alertname` và `namespace`. Tin Slack ghi *(đã hết)* và giờ kết thúc cho alert đã resolved nằm chung nhóm với alert đang Firing (ví dụ `Nt548AppLowSuccessRate` của `don-hang` sau kịch bản `ngung-dich-vu` và của `san-pham` trong kịch bản `loi-404`).

## Khi Learner Lab hết phiên

Máy EC2 dừng theo phiên; lần Start Lab sau máy chạy lại, k3s và mọi pod tự khởi động. Dữ liệu Prometheus nằm trên ổ (`local-path`) nên không mất. Elastic IP giữ nguyên nên tên miền và chứng chỉ không đổi. Nếu IP nhà của thành viên đổi, sửa `terraform.tfvars` và chạy lại `terraform apply`.

## Dọn tài nguyên

```powershell
cd ha-tang
terraform destroy
```

## Chạy test ở máy local

```powershell
cd ung-dung\san-pham
pip install -r requirements.txt -r requirements-test.txt
pytest
```

`giam-sat/dashboards/tao_dashboard.py` sinh lại 2 file JSON dashboard: `python tao_dashboard.py .` trong thư mục đó.

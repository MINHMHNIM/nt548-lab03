# NT548 – Bài thực hành 03: Giám sát microservices trên Kubernetes với Prometheus, Grafana và Alertmanager

Repo này dựng một hệ thống giám sát hoàn chỉnh cho một ứng dụng cửa hàng nhỏ (3 dịch vụ) chạy trên Kubernetes. Chỉ cần chạy `terraform apply`, máy chủ trên AWS sẽ tự cài mọi thứ; sau khoảng 10–15 phút là mở được Grafana, Prometheus, Alertmanager qua HTTPS và nhận cảnh báo qua Slack, Email.

README đi theo thứ tự: bài làm gì → hệ thống gồm những gì → thuật ngữ → đọc repo thế nào → cài đặt → kiểm tra → cảnh báo và gây lỗi → dọn dẹp.

---

## 1. Bài này làm gì

Nói ngắn gọn, nhóm làm 4 việc:

1. **Thu thập số liệu** (metrics) của máy chủ, Kubernetes và ứng dụng bằng **Prometheus**.
2. **Vẽ biểu đồ** từ số liệu đó bằng **Grafana** (2 dashboard do nhóm tự viết).
3. **Tự cảnh báo** khi có sự cố (dịch vụ chết, lỗi nhiều, chậm, CPU cao): Prometheus phát hiện, **Alertmanager** gửi tin qua **Slack** và **Email**.
4. **Mở 3 giao diện qua HTTPS**, mỗi giao diện một tên miền, chứng chỉ do **cert-manager** cấp.

### Đề yêu cầu gì, nhóm làm ở đâu

| Câu | Đề yêu cầu (2 điểm mỗi câu) | Nhóm làm | File chính |
| --- | --- | --- | --- |
| 1 | Cài kube-prometheus-stack bằng Helm vào namespace `monitoring`, cấu hình trong `values.yaml` không chứa mật khẩu, ghi rõ phiên bản chart | Release `giam-sat`, chart **96.2.1**: Prometheus, Alertmanager, Grafana, Node Exporter, kube-state-metrics, Prometheus Operator | `giam-sat/kube-prometheus-stack/values.yaml` |
| 2 | cert-manager + ClusterIssuer self-signed; Ingress có TLS dùng `ingressClassName: cilium`; mỗi giao diện một hostname | ClusterIssuer `nt548-tu-ky` (self-signed) tạo CA `nt548-ca`; ClusterIssuer `nt548-ca` ký chứng chỉ cho `grafana.*`, `prometheus.*`, `alertmanager.*` (thêm `cua-hang.*`) | `cum/cluster-issuer.yaml`, `giam-sat/ingress.yaml`, `cum/cilium-values.yaml` |
| 3 | ServiceMonitor được Prometheus chọn, Service có port đặt tên, target UP | ServiceMonitor `nt548-cua-hang` (label `release: giam-sat`) đọc `/metrics` qua port tên `http` của `san-pham`, `don-hang` | `giam-sat/service-monitor.yaml` |
| 4 | ≥ 3 alert rule bằng PrometheusRule (≥ 1 cho ứng dụng), đủ `expr`, `for`, `severity`, `summary`, `description`; gửi Slack + Email; mật khẩu trong Secret; gây lỗi để thấy Firing | 4 rule `Nt548AppDown`, `Nt548AppLowSuccessRate`, `Nt548AppHighLatency`, `Nt548NodeCPUHigh`; webhook Slack và mật khẩu Gmail nằm trong Secret `alertmanager-thong-bao`; `scripts/gay_loi.sh` tạo 4 kịch bản lỗi | `giam-sat/prometheus-rule.yaml`, `scripts/cau_hinh_thong_bao.sh`, `scripts/gay_loi.sh` |
| 5 | Dashboard tự xây: CPU, RAM, số pod, trạng thái pod theo namespace, có biến lọc namespace; thêm dashboard ứng dụng ≥ 4 panel; lưu JSON, nạp qua ConfigMap | `NT548 - Tổng quan cụm theo namespace` (13 panel, biến `namespace`) và `NT548 - Ứng dụng cửa hàng` (10 panel); nạp bằng ConfigMap có label `grafana_dashboard: "1"`; tắt dashboard có sẵn của chart | `giam-sat/dashboards/` |

---

## 2. Hệ thống gồm những gì

Toàn bộ chạy trên **một máy EC2** (t3.large, Ubuntu 24.04) có **Elastic IP 52.23.138.150**. Trên máy là cluster Kubernetes **k3s**, dùng **Cilium** làm mạng (CNI) và làm cổng vào (ingress controller).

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

Các namespace trong cluster:

| Namespace | Có gì |
| --- | --- |
| `kube-system` | Cilium (mạng + Envoy làm cổng vào), CoreDNS, local-path (ổ đĩa cho Prometheus) |
| `cert-manager` | cert-manager và chứng chỉ CA `nt548-ca` |
| `monitoring` | Prometheus, Alertmanager, Grafana, Node Exporter, kube-state-metrics, Prometheus Operator; ServiceMonitor, PrometheusRule, 2 ConfigMap dashboard |
| `nt548` | Ứng dụng cửa hàng: `cong-vao`, `san-pham`, `don-hang`, `tao-tai` |
| `nt548-kiem-thu` | Chỉ xuất hiện khi chạy kịch bản `cpu-cao` (pod ép CPU) |

### Ba luồng chính

**Luồng truy cập giao diện.** Trình duyệt mở `https://grafana.52-23-138-150.sslip.io`. Dịch vụ sslip.io tự trả về IP `52.23.138.150` có sẵn trong tên miền, nên không cần mua tên miền hay sửa file hosts. Request vào cổng 443 của máy, Envoy của Cilium nhận, giải mã TLS bằng chứng chỉ do cert-manager cấp, rồi chuyển tới Grafana. Prometheus, Alertmanager và trang cửa hàng đi cùng đường này, chỉ khác tên miền.

**Luồng số liệu.** Pod `tao-tai` gọi ứng dụng liên tục để biểu đồ luôn có dữ liệu. Mỗi request tới `san-pham` hoặc `don-hang` được đếm lại và hiện ở đường dẫn `/metrics`. Cứ 15 giây Prometheus đọc `/metrics` một lần; nó biết phải đọc ở đâu nhờ ServiceMonitor. Grafana hỏi Prometheus để vẽ biểu đồ.

**Luồng cảnh báo.** Prometheus liên tục kiểm tra 4 alert rule. Khi một điều kiện đúng đủ lâu (giá trị `for`), alert chuyển sang **Firing** và được gửi tới Alertmanager. Alertmanager gom nhóm rồi gửi tin vào kênh Slack `#canh-bao-nt548` và tới Gmail của nhóm. Khi sự cố hết, cả hai kênh nhận thêm tin **RESOLVED**.

### Ứng dụng cửa hàng và số liệu của nó

| Dịch vụ | Làm gì | Có `/metrics` |
| --- | --- | --- |
| `cong-vao` | nginx: trả trang web, chuyển `/san-pham` và `/don-hang` tới 2 dịch vụ bên dưới | Không |
| `san-pham` | FastAPI: danh sách sản phẩm (`GET /san-pham`, `GET /san-pham/{ma}`), 2 replica | Có |
| `don-hang` | FastAPI: đặt hàng (`POST /don-hang`), gọi `san-pham` để kiểm tra hàng | Có |
| `tao-tai` | Gửi request đều đặn; biến `TI_LE_404` cho nó cố tình gọi sản phẩm không tồn tại | Không |

Hai số liệu do ứng dụng tự xuất (code ở `app/do_luong.py`):

| Metric | Loại | Nhãn | Dùng để |
| --- | --- | --- | --- |
| `http_requests_total` | counter (chỉ tăng) | `method`, `path`, `status` | Tính số request mỗi giây và tỉ lệ request thành công (mã 2xx) |
| `http_request_duration_seconds` | histogram | `method`, `path` | Tính độ trễ p50, p95, p99 |

`path` ghi theo mẫu route (ví dụ `/san-pham/{ma}`) để số chuỗi metric không tăng vô hạn. `/metrics` và `/health` không bị đếm. Biến môi trường `DO_TRE_GIA_LAP_MS` làm chậm mỗi request, dùng cho kịch bản `cham`.

---

## 3. Thuật ngữ cần biết

| Thuật ngữ | Hiểu đơn giản | Trong bài này |
| --- | --- | --- |
| Kubernetes, **k3s** | Hệ thống chạy và quản lý container. k3s là bản Kubernetes gọn, cài bằng một lệnh | k3s v1.36.7 trên 1 máy EC2 |
| Pod, Deployment, Service | Pod là container đang chạy; Deployment giữ đủ số pod; Service là địa chỉ cố định để gọi tới các pod | Mỗi dịch vụ cửa hàng là 1 Deployment + 1 Service |
| Namespace | Thư mục để chia nhóm tài nguyên trong cluster | `monitoring`, `nt548`, `cert-manager`… |
| **Cilium** | Phần mạng của cluster (CNI); trong bài này còn làm cổng vào (ingress controller) bằng Envoy | Thay cho flannel, kube-proxy, traefik mặc định của k3s |
| **Ingress** | Luật "tên miền nào thì chuyển vào Service nào" | 4 Ingress: grafana, prometheus, alertmanager, cua-hang |
| **Helm**, chart, release | Helm là trình cài gói cho Kubernetes; chart là gói; release là một lần cài chart | Chart kube-prometheus-stack, release tên `giam-sat` |
| `values.yaml` | File tuỳ chỉnh cấu hình của chart | `giam-sat/kube-prometheus-stack/values.yaml` |
| **Prometheus** | Cơ sở dữ liệu số liệu theo thời gian; định kỳ đi đọc `/metrics` | Lưu 7 ngày, tối đa 6 GB |
| PromQL | Ngôn ngữ truy vấn số liệu của Prometheus | Dùng trong alert rule và dashboard |
| **ServiceMonitor** | Tài nguyên báo cho Prometheus "hãy đọc metrics ở các Service này" | `nt548-cua-hang` |
| **PrometheusRule**, alert rule | Tập điều kiện cảnh báo. Mỗi rule có `expr` (điều kiện), `for` (đúng bao lâu mới báo), `severity` (mức độ) | 4 rule tên bắt đầu bằng `Nt548` |
| **Alertmanager** | Nhận alert từ Prometheus, gom nhóm, gửi đi (Slack, Email…) | Receiver `slack-va-email` |
| **Grafana**, dashboard | Giao diện vẽ biểu đồ; dashboard là một trang gồm nhiều panel | 2 dashboard tự viết, lưu dạng JSON |
| ConfigMap | Tài nguyên lưu file cấu hình trong cluster | Chứa JSON dashboard để Grafana tự nạp |
| Secret | Giống ConfigMap nhưng dành cho dữ liệu bí mật | Webhook Slack, mật khẩu Gmail, mật khẩu Grafana |
| **cert-manager**, ClusterIssuer | cert-manager tự tạo và gia hạn chứng chỉ TLS; ClusterIssuer là "nơi ký" chứng chỉ | Tự tạo CA `NT548 Lab 3 CA` rồi ký chứng chỉ cho từng tên miền |
| Terraform | Viết hạ tầng AWS bằng mã | Tạo EC2, Elastic IP, Security Group trong `ha-tang/` |
| cloud-init (user data) | Script tự chạy khi máy EC2 khởi động lần đầu | Clone repo này rồi chạy `scripts/cai_dat.sh` |
| sslip.io | Dịch vụ DNS miễn phí: tên `x.1-2-3-4.sslip.io` luôn trỏ về IP `1.2.3.4` | Tên miền `*.52-23-138-150.sslip.io` |

---

## 4. Repo có gì và nên đọc theo thứ tự nào

```
ha-tang/                          Terraform tạo máy chủ trên AWS
  main.tf                         EC2 t3.large, Elastic IP, Security Group (chỉ mở 22/80/443 cho IP thành viên)
  user_data.sh.tftpl              script chạy khi máy khởi động: clone repo, gọi scripts/cai_dat.sh
  variables.tf, outputs.tf        biến đầu vào và thông tin in ra (IP, URL, lệnh ssh)
  terraform.tfvars.example        mẫu khai báo IP thành viên
scripts/
  phien_ban.env                   phiên bản của mọi thành phần
  cai_dat.sh                      cài k3s, Helm, Cilium; build ảnh; gọi trien_khai.sh
  build_anh.sh                    build 3 ảnh ứng dụng và nạp vào k3s
  trien_khai.sh                   cài cert-manager, kube-prometheus-stack, ứng dụng, ServiceMonitor, rule, dashboard, Ingress
  cau_hinh_thong_bao.sh           nhập Gmail, App Password, webhook Slack vào Secret
  gay_loi.sh                      tạo sự cố để thử cảnh báo
  kiem_tra.sh                     11 test case kiểm tra toàn bộ hệ thống
cum/                              cấu hình cluster
  cilium-values.yaml              Cilium làm CNI + ingress controller
  cert-manager-values.yaml        cấu hình chart cert-manager
  cluster-issuer.yaml             ClusterIssuer self-signed, CA nt548-ca, ClusterIssuer nt548-ca
giam-sat/                         bộ giám sát
  kube-prometheus-stack/values.yaml   cấu hình chart (không chứa bí mật)
  ingress.yaml                    3 Ingress HTTPS cho Grafana, Prometheus, Alertmanager
  service-monitor.yaml            ServiceMonitor cho ứng dụng
  prometheus-rule.yaml            4 alert rule
  dashboards/                     2 file JSON dashboard, tao_dashboard.py (sinh JSON), kustomization.yaml (tạo ConfigMap)
ung-dung/                         ứng dụng cửa hàng
  san-pham/, don-hang/            mã FastAPI, Dockerfile, unit test
  cong-vao/                       nginx và trang web
  k8s/                            manifest: namespace, 4 dịch vụ, NetworkPolicy, Ingress cửa hàng
.github/workflows/kiem-tra.yml    CI: pytest, promtool, amtool, kiểm tra JSON dashboard, shellcheck
```

Thứ tự đọc gợi ý cho người mới:

1. `ha-tang/main.tf` và `ha-tang/user_data.sh.tftpl`: máy chủ được tạo ra sao và tự chạy gì khi bật.
2. `scripts/cai_dat.sh`, rồi `scripts/trien_khai.sh`: thứ tự cài từng thành phần. Đọc hai file này là thấy toàn cảnh.
3. `giam-sat/kube-prometheus-stack/values.yaml`: Câu 1, kèm phần Alertmanager của Câu 4.
4. `cum/cluster-issuer.yaml`, `giam-sat/ingress.yaml`, `cum/cilium-values.yaml`: Câu 2.
5. `ung-dung/san-pham/app/do_luong.py`, `ung-dung/k8s/10-san-pham.yaml`, `giam-sat/service-monitor.yaml`: Câu 3.
6. `giam-sat/prometheus-rule.yaml`, `scripts/cau_hinh_thong_bao.sh`, `scripts/gay_loi.sh`: Câu 4.
7. `giam-sat/dashboards/`: Câu 5.
8. `scripts/kiem_tra.sh`: cách nhóm tự kiểm tra cả 5 câu.

---

## 5. Phiên bản

| Thành phần | Phiên bản | Nguồn |
| --- | --- | --- |
| kube-prometheus-stack | **96.2.1** | `oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack` |
| Cilium | **1.20.5** | `https://helm.cilium.io` |
| cert-manager | **v1.21.3** | `oci://quay.io/jetstack/charts/cert-manager` |
| k3s (Kubernetes) | v1.36.7+k3s1 | Cilium 1.20 chỉ hỗ trợ Kubernetes 1.33–1.36 |
| Helm | v4.3.3 | `get.helm.sh` (có kiểm tra SHA-256) |
| Ứng dụng | 1.1.0 | build ngay trên máy từ thư mục `ung-dung/` |
| Terraform | ≥ 1.10, AWS provider 6.75.0 | máy cá nhân |

Mọi phiên bản cài trên máy chủ nằm trong `scripts/phien_ban.env`.

---

## 6. Cài đặt và chạy

Các lệnh dưới đây chạy trên Windows (PowerShell), trừ khi có ghi chú khác.

### 6.1. Chuẩn bị (làm một lần)

- Repo này để **public** trên GitHub, vì máy chủ tự `git clone` khi khởi động.
- Vào AWS Academy Learner Lab, bấm **Start Lab**; cập nhật `~/.aws/credentials` theo *AWS Details*; tải `labsuser.pem` vào `~/.ssh/`.
- Cài Terraform ≥ 1.10 và AWS CLI v2.
- **Slack**: tạo workspace, vào <https://api.slack.com/apps> → *Create New App* → *Incoming Webhooks* → bật → *Add New Webhook to Workspace*, chọn kênh, lấy URL dạng `https://hooks.slack.com/services/...`.
- **Gmail**: dùng một tài khoản Gmail riêng cho nhóm, bật *Xác minh 2 bước*, tạo *Mật khẩu ứng dụng* (App Password, 16 ký tự) tại <https://myaccount.google.com/apppasswords>.

Webhook Slack và App Password là bí mật: chỉ nhập vào script ở bước 6.5, không gửi qua chat hay commit vào repo.

### 6.2. Tạo máy chủ

```powershell
cd ha-tang
Copy-Item terraform.tfvars.example terraform.tfvars
notepad terraform.tfvars
terraform init
terraform apply
```

Trong `terraform.tfvars`, ghi IP của từng thành viên dạng `x.x.x.x/32` (xem IP của mình bằng `curl.exe -s https://checkip.amazonaws.com`). Security Group chỉ mở cổng 22, 80, 443 cho các IP này; người ngoài không vào được. File `terraform.tfvars` nằm trong `.gitignore`.

Sau `terraform apply`, máy tự cài trong khoảng **10–15 phút**:

1. Cài k3s, **tắt** flannel, kube-proxy, traefik, servicelb (Cilium làm thay các phần này).
2. Cài Cilium: `kubeProxyReplacement=true`, ingress controller chạy trên mạng của máy (Envoy nghe thẳng cổng 80/443), dải IP pod `10.42.0.0/16`.
3. Build 3 ảnh ứng dụng và nạp vào containerd của k3s.
4. `scripts/trien_khai.sh`: cert-manager → ClusterIssuer → kube-prometheus-stack → ứng dụng → ServiceMonitor, PrometheusRule, dashboard → Ingress HTTPS.

### 6.3. Theo dõi cài đặt và lấy thông tin truy cập

```powershell
$ip = terraform output -raw public_ip
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo tail -n 30 /var/log/nt548-cai-dat.log"
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo cat /etc/nt548/thong-tin.txt"
```

Log kết thúc bằng dòng `Hoan tat` là cài xong. File `thong-tin.txt` có các URL và mật khẩu Grafana (sinh ngẫu nhiên); mật khẩu này chỉ để đăng nhập, không chia sẻ ra ngoài nhóm.

Các địa chỉ (với Elastic IP hiện tại):

| Giao diện | Địa chỉ |
| --- | --- |
| Grafana | <https://grafana.52-23-138-150.sslip.io> |
| Prometheus | <https://prometheus.52-23-138-150.sslip.io> |
| Alertmanager | <https://alertmanager.52-23-138-150.sslip.io> |
| Cửa hàng | <https://cua-hang.52-23-138-150.sslip.io> |

### 6.4. Cho trình duyệt tin chứng chỉ HTTPS (tuỳ chọn)

Chứng chỉ do CA tự tạo `nt548-ca` ký, nên trình duyệt báo "Not secure" cho tới khi máy tin CA này:

```powershell
scp -i $HOME\.ssh\labsuser.pem "ubuntu@${ip}:nt548-ca.crt" .
Import-Certificate -FilePath .\nt548-ca.crt -CertStoreLocation Cert:\CurrentUser\Root
```

Kiểm tra đã nhập: `Get-ChildItem Cert:\CurrentUser\Root | Where-Object Subject -like "*NT548*"`. Sau đó khởi động lại Chrome (`chrome://restart`) hoặc dùng Edge; Firefox không dùng kho chứng chỉ của Windows. Trên Chrome bản mới, bấm biểu tượng hai thanh trượt cạnh thanh địa chỉ → *Connection is secure* → *Certificate is valid* để xem chứng chỉ do **NT548 Lab 3 CA** cấp.

### 6.5. Cấu hình Slack và Email

```powershell
ssh -t -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo bash /opt/nt548-lab03/scripts/cau_hinh_thong_bao.sh"
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo bash /opt/nt548-lab03/scripts/gay_loi.sh thu-thong-bao"
```

Script hỏi lần lượt địa chỉ Gmail, App Password và webhook Slack (hai giá trị sau không hiện khi gõ). Nó ghi chúng vào Secret `alertmanager-thong-bao`, cập nhật Alertmanager rồi khởi động lại pod Alertmanager. Lệnh `thu-thong-bao` gửi một cảnh báo thử; khoảng 30 giây sau Slack và Gmail phải nhận được tin **[FIRING] Nt548ThuThongBao**, và 5 phút sau nhận tin RESOLVED.

Bí mật không nằm trong repo hay trong `values.yaml`:

| Bí mật | Nơi lưu | Alertmanager / Grafana đọc bằng |
| --- | --- | --- |
| Slack webhook URL | Secret `alertmanager-thong-bao`, key `slack-webhook-url` | `api_url_file` |
| App Password Gmail | Secret `alertmanager-thong-bao`, key `smtp-password` | `smtp_auth_password_file` |
| Mật khẩu admin Grafana | Secret `grafana-admin` (sinh ngẫu nhiên lúc cài) | `grafana.admin.existingSecret` |

Địa chỉ Gmail không phải bí mật nhưng cũng không ghi vào repo: `values.yaml` dùng chỗ trống `${EMAIL_CANH_BAO}`, script thay bằng địa chỉ lưu trong `/etc/nt548/thong-bao.env` trên máy chủ.

---

## 7. Kiểm tra kết quả

### 7.1. Bộ kiểm tra tự động

```powershell
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo bash /opt/nt548-lab03/scripts/kiem_tra.sh"
```

Kết quả đúng là `11 dat, 0 truot`:

| Mã | Kiểm tra | Câu |
| --- | --- | --- |
| TC01 | 3 Helm release đúng phiên bản chart (cilium 1.20.5, cert-manager v1.21.3, kube-prometheus-stack 96.2.1) | 1 |
| TC02 | Prometheus, Alertmanager, Grafana, Node Exporter, kube-state-metrics đều Ready trong `monitoring` | 1 |
| TC03 | Cilium là CNI, KubeProxyReplacement=True, có IngressClass `cilium` | 2 |
| TC04 | ClusterIssuer `nt548-tu-ky` (selfSigned) và `nt548-ca` Ready | 2 |
| TC05 | 4 Ingress dùng `ingressClassName: cilium`, có TLS, chứng chỉ Ready | 2 |
| TC06 | Grafana, Prometheus, Alertmanager trả 200 qua HTTPS (xác thực bằng CA `nt548-ca`); HTTP tự chuyển sang HTTPS | 2 |
| TC07 | ServiceMonitor được Prometheus chọn, mọi target `san-pham`, `don-hang` đều UP | 3 |
| TC08 | Có metrics HTTP: request rate, nhãn mã trạng thái, bucket độ trễ | 3 |
| TC09 | 4 alert rule `Nt548*` được nạp, đủ `for`, `severity`, `summary`, `description` | 4 |
| TC10 | Alertmanager có Slack + Email, webhook và mật khẩu đọc từ Secret, không nằm trong cấu hình | 4 |
| TC11 | Grafana chỉ có 2 dashboard tự xây, nạp từ ConfigMap | 5 |

### 7.2. Tự xem trên giao diện

| Xem gì | Ở đâu | Kết quả đúng |
| --- | --- | --- |
| Dashboard | Grafana → *Dashboards* | Chỉ có 2 dashboard `NT548 - …` (tag `lab3`, `nt548`) |
| Biến namespace | Dashboard *Tổng quan cụm theo namespace* | Chọn được một hoặc nhiều namespace; mọi panel đổi theo |
| Target ứng dụng | Prometheus → *Status* → *Target health*, chọn pool `serviceMonitor/monitoring/nt548-cua-hang/0` | 3/3 up: `job="san-pham"` 2 target, `job="don-hang"` 1 target |
| Số liệu ứng dụng | Prometheus → *Query*: `sum by (job, status) (rate(http_requests_total{namespace="nt548"}[2m]))` | Có đường `san-pham` mã 200 và `don-hang` mã 201 |
| Alert rule | Prometheus → *Alerts* | 2 nhóm `nt548-ung-dung` (3 rule) và `nt548-ha-tang` (1 rule), đều INACTIVE khi bình thường |
| Alertmanager | Trang Alertmanager | Bình thường chỉ có alert `Watchdog` (của chart, luôn bật) |

Lệnh xem nhanh trên máy chủ:

```bash
sudo bash -c 'export KUBECONFIG=/etc/rancher/k3s/k3s.yaml; helm list -A; kubectl get pods -n monitoring'
sudo bash -c 'export KUBECONFIG=/etc/rancher/k3s/k3s.yaml; kubectl get clusterissuer; kubectl get certificate -A; kubectl get ingress -A; kubectl get configmap -A -l grafana_dashboard=1'
```

---

## 8. Alert rule

| Rule | Hiểu đơn giản | Điều kiện (`expr`) | `for` | `severity` |
| --- | --- | --- | --- | --- |
| `Nt548AppDown` | Một dịch vụ không còn pod nào chạy | `kube_deployment_status_replicas_available == 0` cho `san-pham`, `don-hang`, `cong-vao` | 1m | critical |
| `Nt548AppLowSuccessRate` | Dưới 90% request trả về thành công (mã 2xx) | (request 2xx / tổng request) trong 2 phút < 0.9, tính riêng từng dịch vụ | 1m | warning |
| `Nt548AppHighLatency` | Dịch vụ trả lời chậm | độ trễ p95 trong 2 phút > 0.5 giây | 2m | warning |
| `Nt548NodeCPUHigh` | Máy chủ dùng quá nhiều CPU | CPU node (tính từ thời gian rảnh `mode="idle"`) > 80% | 2m | warning |

Một alert đi qua các trạng thái: **Inactive** (bình thường) → **Pending** (điều kiện đã đúng nhưng chưa đủ thời gian `for`) → **Firing** (đã gửi Alertmanager, Slack và Email nhận tin) → hết sự cố thì **Resolved** (Slack và Email nhận tin RESOLVED).

Hai điểm thiết kế:

- `Nt548AppDown` không dùng `up == 0`. Khi scale dịch vụ về 0, target biến mất khỏi Prometheus nên không còn chuỗi `up` nào để so sánh; số pod sẵn sàng do kube-state-metrics báo thì vẫn còn và bằng 0.
- Rule tỉ lệ thành công có thêm vế `or ... * 0`. Nhờ vậy, khi một dịch vụ không còn request 2xx nào (ví dụ `don-hang` trả 503 toàn bộ), tử số vẫn có giá trị 0 thay vì biến mất, và rule vẫn bắn.

Mọi rule có nhãn `nhom="nt548"`. Alertmanager chỉ gửi Slack + Email cho alert có nhãn này; các alert có sẵn của chart (như `Watchdog`) đi tới receiver `null`, không làm phiền kênh của nhóm. Alertmanager gom alert theo `alertname` và `namespace`, chờ 30 giây trước tin đầu tiên, nhắc lại mỗi 4 giờ nếu sự cố chưa hết.

---

## 9. Gây lỗi để thử cảnh báo

Từ máy Windows:

```powershell
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo bash /opt/nt548-lab03/scripts/gay_loi.sh ngung-dich-vu"
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo bash /opt/nt548-lab03/scripts/gay_loi.sh trang-thai"
ssh -i $HOME\.ssh\labsuser.pem ubuntu@$ip "sudo bash /opt/nt548-lab03/scripts/gay_loi.sh khoi-phuc"
```

Thay `ngung-dich-vu` bằng tên kịch bản cần thử:

| Kịch bản | Script làm gì | Cảnh báo chuyển Firing | Xem trên dashboard |
| --- | --- | --- | --- |
| `ngung-dich-vu` | Scale `san-pham` về 0 | `Nt548AppDown` (san-pham) và `Nt548AppLowSuccessRate` (don-hang trả 503 vì không gọi được san-pham), sau ~1–2 phút | *Ứng dụng cửa hàng*: Số replica theo deployment, Request theo mã trạng thái (xuất hiện 503) |
| `loi-404` | `tao-tai` mỗi vòng gửi 1 request đúng (200) và 1 request sản phẩm không tồn tại (404) | `Nt548AppLowSuccessRate` (san-pham, khoảng 50% thành công), sau ~1–2 phút | *Ứng dụng cửa hàng*: Tỉ lệ thành công, Request theo mã trạng thái (xuất hiện 404) |
| `cham` | `don-hang` chậm thêm 800 ms mỗi request | `Nt548AppHighLatency` (don-hang), sau ~2–3 phút | *Ứng dụng cửa hàng*: Độ trễ p50 / p95 / p99 |
| `cpu-cao` | Chạy pod `nt548-ep-cpu` chiếm 2 core trong 6 phút | `Nt548NodeCPUHigh`, sau ~2–3 phút | *Tổng quan cụm theo namespace*: CPU node, CPU theo pod (chọn thêm namespace `nt548-kiem-thu`) |
| `thu-thong-bao` | Gửi một cảnh báo thử bằng `amtool`, tự hết sau 5 phút | Ngay, Slack + Email nhận trong ~30 giây | – |
| `khoi-phuc` | Đưa mọi thứ về bình thường: san-pham 2 replica, hết 404, hết độ trễ, xoá pod ép CPU | Các alert về Resolved sau vài phút, Slack và Email nhận tin RESOLVED | – |
| `trang-thai` | Liệt kê alert của nhóm đang có trong Alertmanager | – | – |

Cách làm một kịch bản cho đúng:

1. Chạy kịch bản.
2. Khoảng 1 phút sau, mở Prometheus → *Alerts*: rule chuyển **Pending** (vàng), rồi **Firing** (đỏ).
3. Xem Alertmanager, kênh Slack, hộp thư Gmail và dashboard tương ứng.
4. Chạy `khoi-phuc`, chờ 3–5 phút để nhận tin **RESOLVED**.
5. Chỉ chạy kịch bản tiếp theo khi đã thấy RESOLVED, để số liệu các kịch bản không lẫn vào nhau.

Trong lúc thử, đừng tự đặt hàng lỗi trên trang cửa hàng: `don-hang` có ít request nên chỉ vài lỗi cũng làm alert bắn nhầm.

### Lưu ý khi đọc kết quả

- Giao diện Prometheus và dòng *Bắt đầu* trong tin Slack dùng giờ UTC (01:40 UTC là 08:40 giờ Việt Nam).
- `Nt548AppHighLatency` tính p95 bằng `histogram_quantile`, giá trị được nội suy trong bucket 0.5–1 s nên cảnh báo báo khoảng 975 ms dù độ trễ giả lập là 800 ms.
- Khi `ngung-dich-vu` scale `san-pham` về 0, ô *Pod sẵn sàng / mong muốn* vẫn là 4/4 vì số mong muốn cũng giảm theo; sự cố thể hiện ở panel *Số replica theo deployment*, *Request theo mã trạng thái* (xuất hiện 503) và cảnh báo `Nt548AppDown`.
- Alert `Watchdog` của chart luôn Firing và đi tới receiver `null`; chỉ alert có nhãn `nhom="nt548"` mới được gửi Slack và Email.
- Alertmanager gom alert theo `alertname` và `namespace`. Tin Slack ghi *(đã hết)* và giờ kết thúc cho alert đã resolved nằm chung nhóm với alert đang Firing (ví dụ `Nt548AppLowSuccessRate` của `don-hang` sau kịch bản `ngung-dich-vu` và của `san-pham` trong kịch bản `loi-404`).

---

## 10. Dashboard Grafana

| Dashboard | Biến lọc | Panel |
| --- | --- | --- |
| `NT548 - Tổng quan cụm theo namespace` | `namespace` (chọn nhiều, có All) | Số pod, Pod Running, Pod Pending, Pod Failed / Unknown, CPU node, RAM node, CPU theo namespace, RAM theo namespace, Số pod theo namespace, Trạng thái pod theo namespace, CPU theo pod (top 10), RAM theo pod (top 10), Pod chưa chạy |
| `NT548 - Ứng dụng cửa hàng` | `dich_vu` (san-pham, don-hang) | Request/giây, Tỉ lệ thành công (2xx), Độ trễ p95, Pod sẵn sàng / mong muốn, Request rate theo dịch vụ, Error rate (mã khác 2xx) theo dịch vụ, Độ trễ p50 / p95 / p99, Số replica theo deployment, Request theo mã trạng thái, Đường dẫn được gọi nhiều nhất |

Cách dashboard vào được Grafana:

1. `giam-sat/dashboards/tao_dashboard.py` sinh ra 2 file JSON (sửa dashboard thì sửa file Python này rồi chạy `python tao_dashboard.py .` trong thư mục đó).
2. `giam-sat/dashboards/kustomization.yaml` đóng gói mỗi file JSON thành một ConfigMap trong namespace `monitoring`, gắn label `grafana_dashboard: "1"`.
3. Sidecar của Grafana (bật trong `values.yaml`) thấy ConfigMap có label này và tự nạp dashboard. Dashboard có sẵn của chart đã tắt (`defaultDashboardsEnabled: false`), nên Grafana chỉ có 2 dashboard của nhóm.

Xem ConfigMap được sinh ra: `kubectl kustomize giam-sat/dashboards`.

---

## 11. Khi Learner Lab hết phiên

Máy EC2 dừng theo phiên. Lần **Start Lab** sau, máy chạy lại, k3s và mọi pod tự khởi động (chờ 3–5 phút rồi chạy `kiem_tra.sh`). Dữ liệu Prometheus nằm trên ổ đĩa (`local-path`) nên không mất. Elastic IP giữ nguyên, nên tên miền, chứng chỉ, Secret và dashboard vẫn còn. Nếu IP nhà của thành viên đổi, sửa `terraform.tfvars` rồi chạy lại `terraform apply`.

## 12. Dọn tài nguyên

```powershell
cd ha-tang
terraform destroy
```

Lệnh này xoá máy EC2, Elastic IP, Security Group và các rule của nó. Chỉ chạy khi không cần chụp thêm minh chứng, vì lần sau phải cài lại từ đầu (khoảng 15 phút).

## 13. Kiểm thử ở máy local và CI

Chạy unit test của một dịch vụ:

```powershell
cd ung-dung\san-pham
pip install -r requirements.txt -r requirements-test.txt
pytest
```

`san-pham` có 13 test, `don-hang` có 14 test, độ phủ 100% (gồm cả phần đo lường `/metrics`).

Mỗi lần push, GitHub Actions (`.github/workflows/kiem-tra.yml`) tự chạy: pytest cho 2 dịch vụ, `promtool check rules` cho file rule, `amtool check-config` cho cấu hình Alertmanager, kiểm tra `values.yaml` không chứa bí mật, kiểm tra 2 file JSON dashboard hợp lệ (≥ 4 panel) và `shellcheck` cho mọi script.

#!/bin/bash
set -euo pipefail

export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
POD_ALERTMANAGER=alertmanager-nt548-alertmanager-0

amtool() {
  kubectl -n monitoring exec "$POD_ALERTMANAGER" -c alertmanager -- \
    amtool --alertmanager.url=http://localhost:9093 "$@"
}

ngung_dich_vu() {
  echo "Dung dich vu san-pham (scale ve 0)."
  echo "Sau khoang 1-2 phut: Nt548AppDown (san-pham) va Nt548AppLowSuccessRate (don-hang tra 503) chuyen sang Firing."
  kubectl -n nt548 scale deployment/san-pham --replicas=0
}

loi_404() {
  echo "Cho tao-tai goi san pham khong ton tai: moi vong 1 request 200 va 1 request 404 (50% thanh cong)."
  echo "Sau khoang 1-2 phut: Nt548AppLowSuccessRate (san-pham) chuyen sang Firing."
  kubectl -n nt548 set env deployment/tao-tai TI_LE_404=1
  kubectl -n nt548 rollout status deployment/tao-tai --timeout=3m
}

cham() {
  echo "Lam don-hang phan hoi cham 800ms moi request."
  echo "Sau khoang 2-3 phut: Nt548AppHighLatency chuyen sang Firing."
  kubectl -n nt548 set env deployment/don-hang DO_TRE_GIA_LAP_MS=800
  kubectl -n nt548 rollout status deployment/don-hang --timeout=3m
}

cpu_cao() {
  echo "Chay pod nt548-ep-cpu chiem 2 core trong 6 phut."
  echo "Sau khoang 2-3 phut: Nt548NodeCPUHigh chuyen sang Firing."
  kubectl create namespace nt548-kiem-thu --dry-run=client -o yaml | kubectl apply -f -
  kubectl -n nt548-kiem-thu delete pod nt548-ep-cpu --ignore-not-found
  kubectl -n nt548-kiem-thu run nt548-ep-cpu --image=busybox:1.37 --restart=Never -- \
    sh -c 'for i in 1 2; do timeout 360 sh -c "while :; do :; done" & done; wait'
}

thu_thong_bao() {
  echo "Gui canh bao thu Nt548ThuThongBao qua Alertmanager (Slack + Email), tu het sau 5 phut."
  amtool alert add Nt548ThuThongBao severity=warning nhom=nt548 namespace=nt548 \
    --annotation=summary="Thu kenh thong bao NT548" \
    --annotation=description="Canh bao thu gui bang amtool de kiem tra Slack va Email." \
    --start="$(date -u '+%Y-%m-%dT%H:%M:%SZ')" \
    --end="$(date -u -d '+5 minutes' '+%Y-%m-%dT%H:%M:%SZ')"
}

khoi_phuc() {
  echo "Khoi phuc: san-pham 2 replica, tao-tai het goi 404, bo do tre gia lap, xoa pod ep CPU."
  kubectl -n nt548 scale deployment/san-pham --replicas=2
  kubectl -n nt548 set env deployment/tao-tai TI_LE_404=0
  kubectl -n nt548 set env deployment/don-hang DO_TRE_GIA_LAP_MS-
  kubectl -n nt548-kiem-thu delete pod nt548-ep-cpu --ignore-not-found
  kubectl -n nt548 wait --for=condition=Available deployment --all --timeout=5m
  echo "Cac alert se chuyen ve Resolved trong vai phut va Slack/Email nhan thong bao RESOLVED."
}

trang_thai() {
  amtool alert query nhom=nt548 --output=extended
}

case "${1:-}" in
  ngung-dich-vu) ngung_dich_vu ;;
  loi-404) loi_404 ;;
  cham) cham ;;
  cpu-cao) cpu_cao ;;
  thu-thong-bao) thu_thong_bao ;;
  khoi-phuc) khoi_phuc ;;
  trang-thai) trang_thai ;;
  *)
    echo "Cach dung: sudo bash $0 <ngung-dich-vu|loi-404|cham|cpu-cao|thu-thong-bao|khoi-phuc|trang-thai>" >&2
    exit 2
    ;;
esac

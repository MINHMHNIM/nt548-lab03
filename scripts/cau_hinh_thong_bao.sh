#!/bin/bash
set -euo pipefail

THU_MUC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

if [ "$(id -u)" -ne 0 ]; then
  echo "Chay bang sudo: sudo bash $0" >&2
  exit 1
fi

echo "Cau hinh kenh gui canh bao cua Alertmanager (Slack + Email)."
echo "Gia tri nhap vao khong hien tren man hinh va chi luu trong Kubernetes Secret alertmanager-thong-bao."
echo

read -r -p "Dia chi Gmail dung de gui va nhan canh bao: " email
if ! [[ "$email" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]]; then
  echo "Dia chi email khong hop le." >&2
  exit 1
fi

read -r -s -p "Mat khau ung dung Gmail (App Password 16 ky tu): " mat_khau
echo
mat_khau="${mat_khau// /}"
if [ "${#mat_khau}" -ne 16 ]; then
  echo "Mat khau ung dung Gmail phai co 16 ky tu (bo khoang trang)." >&2
  exit 1
fi

read -r -s -p "Slack Incoming Webhook URL: " slack
echo
if ! [[ "$slack" =~ ^https://hooks\.slack\.com/services/.+ ]]; then
  echo "Webhook phai co dang https://hooks.slack.com/services/..." >&2
  exit 1
fi

tam="$(mktemp -d)"
chmod 700 "$tam"
trap 'rm -rf "$tam"' EXIT
printf '%s' "$slack" > "$tam/slack-webhook-url"
printf '%s' "$mat_khau" > "$tam/smtp-password"
unset slack mat_khau

kubectl -n monitoring create secret generic alertmanager-thong-bao \
  --from-file=slack-webhook-url="$tam/slack-webhook-url" \
  --from-file=smtp-password="$tam/smtp-password" \
  --dry-run=client -o yaml | kubectl apply -f -

install -m 600 /dev/null /etc/nt548/thong-bao.env
printf 'EMAIL_CANH_BAO=%s\n' "$email" > /etc/nt548/thong-bao.env

bash "$THU_MUC/scripts/trien_khai.sh" giam-sat
kubectl -n monitoring delete pod alertmanager-nt548-alertmanager-0 --wait=true
until kubectl -n monitoring get pod alertmanager-nt548-alertmanager-0 >/dev/null 2>&1; do sleep 3; done
kubectl -n monitoring wait --for=condition=Ready pod/alertmanager-nt548-alertmanager-0 --timeout=5m

echo
echo "Da cap nhat. Gui thu mot canh bao: sudo bash $THU_MUC/scripts/gay_loi.sh thu-thong-bao"

#!/bin/bash
set -euo pipefail

THU_MUC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$(dirname "${BASH_SOURCE[0]}")/phien_ban.env"

export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
TEN_MIEN="${TEN_MIEN:-$(cat /etc/nt548/ten-mien)}"
export TEN_MIEN
EMAIL_CANH_BAO=""
if [ -f /etc/nt548/thong-bao.env ]; then
  EMAIL_CANH_BAO="$(sed -n 's/^EMAIL_CANH_BAO=//p' /etc/nt548/thong-bao.env)"
fi
EMAIL_CANH_BAO="${EMAIL_CANH_BAO:-chua-cau-hinh@example.com}"
export EMAIL_CANH_BAO

buoc() {
  echo "===== $(date '+%H:%M:%S') $* ====="
}

thu_lai() {
  local lan
  for lan in $(seq 1 20); do
    if "$@"; then
      return 0
    fi
    echo "Chua duoc (lan $lan), thu lai sau 10 giay..."
    sleep 10
  done
  return 1
}

cho_statefulset() {
  local ten="$1"
  until kubectl -n monitoring get statefulset "$ten" >/dev/null 2>&1; do sleep 5; done
  kubectl -n monitoring rollout status statefulset "$ten" --timeout=10m
}

cai_cert_manager() {
  buoc "Cai cert-manager $CERT_MANAGER_CHART_VERSION va ClusterIssuer self-signed"
  helm upgrade --install cert-manager oci://quay.io/jetstack/charts/cert-manager \
    --version "$CERT_MANAGER_CHART_VERSION" \
    --namespace cert-manager --create-namespace \
    --values "$THU_MUC/cum/cert-manager-values.yaml"
  kubectl -n cert-manager wait --for=condition=Available deployment --all --timeout=10m
  thu_lai kubectl apply -f "$THU_MUC/cum/cluster-issuer.yaml"
  kubectl -n cert-manager wait --for=condition=Ready certificate/nt548-ca --timeout=5m
  kubectl wait --for=condition=Ready clusterissuer/nt548-tu-ky clusterissuer/nt548-ca --timeout=5m
  kubectl -n cert-manager get secret nt548-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > /etc/nt548/nt548-ca.crt
  if [ -d /home/ubuntu ]; then
    install -m 644 -o ubuntu -g ubuntu /etc/nt548/nt548-ca.crt /home/ubuntu/nt548-ca.crt
  fi
}

tao_secret_neu_chua_co() {
  buoc "Tao Secret cho Grafana va Alertmanager (neu chua co)"
  kubectl create namespace monitoring --dry-run=client -o yaml | kubectl apply -f -
  if ! kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1; then
    kubectl -n monitoring create secret generic grafana-admin \
      --from-literal=admin-user=admin \
      --from-literal=admin-password="$(openssl rand -base64 24 | tr -dc 'A-Za-z0-9' | head -c 20)"
  fi
  if ! kubectl -n monitoring get secret alertmanager-thong-bao >/dev/null 2>&1; then
    kubectl -n monitoring create secret generic alertmanager-thong-bao \
      --from-literal=slack-webhook-url=https://hooks.slack.com/services/CHUA/CAU/HINH \
      --from-literal=smtp-password=chua-cau-hinh
  fi
}

cai_giam_sat() {
  buoc "Cai kube-prometheus-stack $KUBE_PROMETHEUS_STACK_CHART_VERSION (Prometheus, Alertmanager, Grafana, Node Exporter, kube-state-metrics)"
  local tep_values
  tep_values="$(mktemp)"
  envsubst "\${EMAIL_CANH_BAO}" < "$THU_MUC/giam-sat/kube-prometheus-stack/values.yaml" > "$tep_values"
  helm upgrade --install giam-sat oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
    --version "$KUBE_PROMETHEUS_STACK_CHART_VERSION" \
    --namespace monitoring \
    --values "$tep_values" \
    --set prometheus.prometheusSpec.externalUrl="https://prometheus.${TEN_MIEN}" \
    --set alertmanager.alertmanagerSpec.externalUrl="https://alertmanager.${TEN_MIEN}" \
    --set "grafana.grafana\.ini.server.root_url=https://grafana.${TEN_MIEN}"
  rm -f "$tep_values"
  kubectl -n monitoring wait --for=condition=Available deployment --all --timeout=10m
  for ds in $(kubectl -n monitoring get daemonset -o name); do
    kubectl -n monitoring rollout status "$ds" --timeout=5m
  done
  cho_statefulset prometheus-nt548-prometheus
  cho_statefulset alertmanager-nt548-alertmanager
}

trien_khai_ung_dung() {
  buoc "Trien khai ung dung cua hang (namespace nt548)"
  kubectl apply -f "$THU_MUC/ung-dung/k8s/"
  kubectl -n nt548 wait --for=condition=Available deployment --all --timeout=5m
}

cau_hinh_thu_thap_va_canh_bao() {
  buoc "ServiceMonitor, PrometheusRule va 2 dashboard Grafana"
  kubectl apply -f "$THU_MUC/giam-sat/service-monitor.yaml"
  kubectl apply -f "$THU_MUC/giam-sat/prometheus-rule.yaml"
  kubectl apply -k "$THU_MUC/giam-sat/dashboards"
}

tao_ingress() {
  buoc "Ingress HTTPS (ingressClassName cilium) cho ${TEN_MIEN}"
  envsubst "\${TEN_MIEN}" < "$THU_MUC/giam-sat/ingress.yaml" | kubectl apply -f -
  kubectl -n monitoring wait --for=condition=Ready certificate --all --timeout=5m
  kubectl -n nt548 wait --for=condition=Ready certificate --all --timeout=5m
}

ghi_thong_tin() {
  local mat_khau
  mat_khau="$(kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d)"
  install -m 600 /dev/null /etc/nt548/thong-tin.txt
  cat > /etc/nt548/thong-tin.txt <<EOF
Grafana      : https://grafana.${TEN_MIEN}   (admin / ${mat_khau})
Prometheus   : https://prometheus.${TEN_MIEN}
Alertmanager : https://alertmanager.${TEN_MIEN}
Ung dung     : https://cua-hang.${TEN_MIEN}
Chung chi CA : /home/ubuntu/nt548-ca.crt (import vao may de trinh duyet tin HTTPS)
Email canh bao: ${EMAIL_CANH_BAO}
EOF
}

main() {
  case "${1:-tat-ca}" in
    tat-ca)
      cai_cert_manager
      tao_secret_neu_chua_co
      cai_giam_sat
      trien_khai_ung_dung
      cau_hinh_thu_thap_va_canh_bao
      tao_ingress
      ;;
    giam-sat)
      cai_giam_sat
      ;;
    *)
      echo "Cach dung: $0 [tat-ca|giam-sat]" >&2
      exit 2
      ;;
  esac
  ghi_thong_tin
  buoc "Xong. Thong tin truy cap: sudo cat /etc/nt548/thong-tin.txt"
}

main "$@"

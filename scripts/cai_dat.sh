#!/bin/bash
set -euo pipefail

THU_MUC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$(dirname "${BASH_SOURCE[0]}")/phien_ban.env"

TEN_MIEN="${1:?Can ten mien, vi du 3-82-150-104.sslip.io}"
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml

buoc() {
  echo "===== $(date '+%H:%M:%S') $* ====="
}

ip_noi_bo() {
  local token
  token="$(curl -sS -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')"
  curl -sS -H "X-aws-ec2-metadata-token: $token" http://169.254.169.254/latest/meta-data/local-ipv4
}

cai_goi() {
  buoc "Cai goi he thong"
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -y
  apt-get install -y curl jq gettext-base openssl docker.io
  mkdir -p /etc/nt548
  chmod 700 /etc/nt548
  echo "$TEN_MIEN" > /etc/nt548/ten-mien
}

cai_helm() {
  if command -v helm >/dev/null && grep -q "^${HELM_VERSION}" <<< "$(helm version --short)"; then
    return
  fi
  buoc "Cai Helm $HELM_VERSION"
  local tam
  tam="$(mktemp -d)"
  curl -fsSL -o "$tam/helm.tar.gz" "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz"
  curl -fsSL -o "$tam/helm.tar.gz.sha256sum" "https://get.helm.sh/helm-${HELM_VERSION}-linux-amd64.tar.gz.sha256sum"
  (cd "$tam" && echo "$(cut -d' ' -f1 helm.tar.gz.sha256sum)  helm.tar.gz" | sha256sum -c -)
  tar -xzf "$tam/helm.tar.gz" -C "$tam"
  install -m 755 "$tam/linux-amd64/helm" /usr/local/bin/helm
  rm -rf "$tam"
}

cai_k3s() {
  if systemctl is-active --quiet k3s; then
    return
  fi
  buoc "Cai k3s $K3S_VERSION (khong flannel, khong kube-proxy, khong traefik, khong servicelb)"
  curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION="$K3S_VERSION" sh -s - server \
    --flannel-backend=none \
    --disable-network-policy \
    --disable-kube-proxy \
    --disable=traefik \
    --disable=servicelb \
    --write-kubeconfig-mode=600
  until kubectl get nodes >/dev/null 2>&1; do sleep 5; done
}

cai_cilium() {
  buoc "Cai Cilium $CILIUM_CHART_VERSION lam CNI va ingress controller"
  helm repo add cilium https://helm.cilium.io --force-update
  helm upgrade --install cilium cilium/cilium \
    --version "$CILIUM_CHART_VERSION" \
    --namespace kube-system \
    --values "$THU_MUC/cum/cilium-values.yaml" \
    --set k8sServiceHost="$(ip_noi_bo)"
  kubectl -n kube-system rollout status daemonset/cilium --timeout=10m
  kubectl -n kube-system rollout status daemonset/cilium-envoy --timeout=10m
  kubectl -n kube-system rollout status deployment/cilium-operator --timeout=10m
  kubectl wait --for=condition=Ready node --all --timeout=10m
  kubectl -n kube-system rollout status deployment/coredns --timeout=10m
}

main() {
  cai_goi
  cai_helm
  cai_k3s
  cai_cilium
  bash "$THU_MUC/scripts/build_anh.sh"
  bash "$THU_MUC/scripts/trien_khai.sh"
  touch /etc/nt548/da-cai-xong
  buoc "Hoan tat. Thong tin truy cap: sudo cat /etc/nt548/thong-tin.txt"
}

main

#!/bin/bash
set -uo pipefail

export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
TEN_MIEN="${TEN_MIEN:-$(cat /etc/nt548/ten-mien)}"
CA=/etc/nt548/nt548-ca.crt
dat=0
truot=0

ket_qua() {
  local ma="$1" mo_ta="$2" dieu_kien="$3"
  if [ "$dieu_kien" = "1" ]; then
    printf '\033[32m[PASS]\033[0m %s %s\n' "$ma" "$mo_ta"
    dat=$((dat + 1))
  else
    printf '\033[31m[FAIL]\033[0m %s %s\n' "$ma" "$mo_ta"
    truot=$((truot + 1))
  fi
}

dung() {
  if "$@" >/dev/null 2>&1; then echo 1; else echo 0; fi
}

https() {
  local host="$1" duong_dan="$2"
  shift 2
  curl -sS --max-time 10 --cacert "$CA" --resolve "${host}.${TEN_MIEN}:443:127.0.0.1" "$@" "https://${host}.${TEN_MIEN}${duong_dan}"
}

ma_http() {
  https "$1" "$2" -o /dev/null -w '%{http_code}'
}

prom() {
  https prometheus "/api/v1/query" --get --data-urlencode "query=$1"
}

echo "Kiem tra Lab 3 tren ${TEN_MIEN}"
echo

phien_ban="$(helm list -A -o json | jq -r '[.[] | "\(.name)=\(.chart)"] | join(" ")')"
ket_qua TC01 "Helm release va phien ban chart: $phien_ban" "$(dung test "$(helm list -A -o json | jq '[.[] | select(.status == "deployed") | .chart] | (index("cilium-1.20.5") != null) and (index("cert-manager-v1.21.3") != null) and (index("kube-prometheus-stack-96.2.1") != null)')" = true)"

thieu=""
for thanh_phan in prometheus alertmanager grafana prometheus-node-exporter kube-state-metrics; do
  so="$(kubectl -n monitoring get pods -l "app.kubernetes.io/name=${thanh_phan}" -o json | jq '[.items[] | select(all(.status.containerStatuses[]?; .ready))] | length')"
  [ "$so" -ge 1 ] || thieu="$thieu $thanh_phan"
done
ket_qua TC02 "Namespace monitoring co du Prometheus, Alertmanager, Grafana, Node Exporter, kube-state-metrics dang Ready${thieu:+ (thieu:$thieu)}" "$(dung test -z "$thieu")"

kpr="$(kubectl -n kube-system exec ds/cilium -c cilium-agent -- cilium-dbg status 2>/dev/null | awk -F: '/^KubeProxyReplacement/ {gsub(/^ +/, "", $2); print $2}' | cut -d' ' -f1)"
lop="$(kubectl get ingressclass cilium -o jsonpath='{.spec.controller}' 2>/dev/null)"
ket_qua TC03 "Cilium la CNI, KubeProxyReplacement=$kpr, IngressClass cilium ($lop)" "$(dung test "$kpr" = "True" -a "$lop" = "cilium.io/ingress-controller")"

issuer="$(kubectl get clusterissuer -o json | jq -r '[.items[] | select(any(.status.conditions[]?; .type == "Ready" and .status == "True")) | .metadata.name] | sort | join(",")')"
tu_ky="$(kubectl get clusterissuer nt548-tu-ky -o jsonpath='{.spec.selfSigned}' 2>/dev/null)"
ket_qua TC04 "ClusterIssuer Ready: $issuer (nt548-tu-ky la selfSigned)" "$(dung test "$issuer" = "nt548-ca,nt548-tu-ky" -a "$tu_ky" = "{}")"

ingress="$(kubectl get ingress -A -o json | jq -r '[.items[] | select(.spec.ingressClassName == "cilium" and (.spec.tls | length) > 0) | .metadata.name] | sort | join(",")')"
chung_chi="$(kubectl get certificate -A -o json | jq '[.items[] | select(any(.status.conditions[]?; .type == "Ready" and .status == "True"))] | length')"
ket_qua TC05 "Ingress cilium co TLS: $ingress; $chung_chi certificate Ready" "$(dung test "$ingress" = "alertmanager,cua-hang,grafana,prometheus" -a "$chung_chi" -ge 5)"

g="$(ma_http grafana /api/health)"
p="$(ma_http prometheus /-/ready)"
a="$(ma_http alertmanager /-/ready)"
chuyen="$(curl -sS --max-time 10 --resolve "grafana.${TEN_MIEN}:80:127.0.0.1" -o /dev/null -w '%{http_code}' "http://grafana.${TEN_MIEN}/")"
ket_qua TC06 "HTTPS bang chung chi nt548-ca: grafana=$g prometheus=$p alertmanager=$a; HTTP chuyen sang HTTPS ($chuyen)" "$(dung test "$g$p$a" = "200200200" -a \( "$chuyen" = "301" -o "$chuyen" = "308" \))"

muc_tieu="$(https prometheus /api/v1/targets --get --data-urlencode 'state=active' | jq -r '[.data.activeTargets[] | select(.labels.namespace == "nt548")] | "\(map(select(.health == "up")) | length)/\(length) " + (map(.labels.job) | unique | join(","))')"
ket_qua TC07 "ServiceMonitor nt548-cua-hang: target UP $muc_tieu" "$(dung test "$(echo "$muc_tieu" | awk -F'[/ ]' '$1 == $2 && $1 >= 3 && $3 == "don-hang,san-pham" {print "ok"}')" = ok)"

toc_do="$(prom 'sum by (job) (rate(http_requests_total{namespace="nt548"}[2m]))' | jq -r '[.data.result[] | "\(.metric.job)=\(.value[1] | tonumber * 100 | round / 100)/s"] | join(" ")')"
nhan="$(prom 'count by (status) (http_requests_total{namespace="nt548"})' | jq -r '[.data.result[].metric.status] | sort | join(",")')"
bucket="$(prom 'count(http_request_duration_seconds_bucket{namespace="nt548"})' | jq -r '.data.result[0].value[1] // "0"')"
ket_qua TC08 "Metrics HTTP: request $toc_do; ma trang thai [$nhan]; $bucket bucket do tre" "$(dung test -n "$toc_do" -a -n "$nhan" -a "$bucket" -gt 0)"

quy_tac="$(https prometheus /api/v1/rules | jq -r '[.data.groups[].rules[] | select(.name | startswith("Nt548")) | select(.labels.severity != null and .annotations.summary != null and .annotations.description != null and .duration > 0) | .name] | sort | join(",")')"
ket_qua TC09 "PrometheusRule duoc nap, du expr/for/severity/summary/description: $quy_tac" "$(dung test "$quy_tac" = "Nt548AppDown,Nt548AppHighLatency,Nt548AppLowSuccessRate,Nt548NodeCPUHigh")"

cau_hinh="$(https alertmanager /api/v2/status | jq -r '.config.original')"
khoa="$(kubectl -n monitoring get secret alertmanager-thong-bao -o json | jq -r '.data | keys | sort | join(",")')"
ok_am=0
if grep -q "slack_configs" <<<"$cau_hinh" && grep -q "email_configs" <<<"$cau_hinh" \
  && grep -q "api_url_file: /etc/alertmanager/secrets/alertmanager-thong-bao/slack-webhook-url" <<<"$cau_hinh" \
  && grep -q "smtp_auth_password_file: /etc/alertmanager/secrets/alertmanager-thong-bao/smtp-password" <<<"$cau_hinh" \
  && ! grep -q "hooks.slack.com" <<<"$cau_hinh" \
  && [ "$khoa" = "slack-webhook-url,smtp-password" ]; then
  ok_am=1
fi
ket_qua TC10 "Alertmanager gui Slack + Email, webhook va mat khau doc tu Secret ($khoa), khong nam trong cau hinh" "$ok_am"

nguoi_dung="$(kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-user}' | base64 -d)"
mat_khau="$(kubectl -n monitoring get secret grafana-admin -o jsonpath='{.data.admin-password}' | base64 -d)"
dashboard="$(https grafana '/api/search?type=dash-db' -u "${nguoi_dung}:${mat_khau}" | jq -r '[.[].uid] | sort | join(",")')"
cau_hinh_map="$(kubectl -n monitoring get configmap -l grafana_dashboard=1 -o name | sort | tr '\n' ' ')"
ket_qua TC11 "Grafana chi co 2 dashboard tu xay ($dashboard), nap tu ConfigMap: $cau_hinh_map" "$(dung test "$dashboard" = "nt548-cum,nt548-ung-dung")"

echo
echo "Ket qua: $dat dat, $truot truot (tong 11 test case)"
[ "$truot" -eq 0 ]

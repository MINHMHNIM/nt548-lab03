#!/bin/bash
set -euo pipefail

THU_MUC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$(dirname "${BASH_SOURCE[0]}")/phien_ban.env"

echo "===== $(date '+%H:%M:%S') Build 3 image phien ban $UNG_DUNG_VERSION va nap vao containerd cua k3s ====="
systemctl start docker
for dich_vu in san-pham don-hang cong-vao; do
  docker build --pull -t "nt548/${dich_vu}:${UNG_DUNG_VERSION}" "$THU_MUC/ung-dung/${dich_vu}"
done
docker save \
  "nt548/san-pham:${UNG_DUNG_VERSION}" \
  "nt548/don-hang:${UNG_DUNG_VERSION}" \
  "nt548/cong-vao:${UNG_DUNG_VERSION}" \
  | k3s ctr images import -
docker image prune -f
systemctl stop docker docker.socket
k3s ctr images list -q | grep "docker.io/nt548/"

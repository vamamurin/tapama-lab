#!/bin/bash
# Proxmox hookscript — /var/lib/vz/snippets/oom-adj.sh
# Proxmox goi: <vmid> <phase>. Khi host thieu RAM: PnetLab bi hy sinh truoc, Nginx/step-ca duoc giu.
# Gan: for id in 100 102 1010; do qm set $id --hookscript local:snippets/oom-adj.sh; done
[ "$2" = "post-start" ] || exit 0
case "$1" in
  1010)    adj=500  ;;   # PnetLab: hy sinh truoc
  100|102) adj=-500 ;;   # Nginx, step-ca: giu lai
  *)       exit 0 ;;
esac
echo "$adj" > /proc/$(cat /run/qemu-server/$1.pid)/oom_score_adj

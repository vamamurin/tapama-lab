#!/bin/bash
# Proxmox goi: <vmid> <phase>
[ "$2" = "post-start" ] || exit 0
case "$1" in
  1010)    adj=500  ;;   # PnetLab: hy sinh truoc
  100|102) adj=-500 ;;   # Nginx, step-ca: giu lai
  *)       exit 0 ;;
esac
echo "$adj" > /proc/$(cat /run/qemu-server/$1.pid)/oom_score_adj

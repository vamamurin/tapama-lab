#!/bin/bash
# /usr/local/sbin/check-thinpool.sh
# Canh bao khi thin pool pve/data vuot 80% (du lieu hoac metadata). Log tag thinpool.
# Chay moi gio bang configs/systemd/check-thinpool.{service,timer}.
read -r d m < <(lvs --noheadings -o data_percent,metadata_percent pve/data)
if awk -v d="$d" -v m="$m" 'BEGIN{exit !(d>=80 || m>=80)}'; then
  logger -t thinpool "WARNING: pve/data Data=${d}% Meta=${m}% - sap het cho cho moi VM tren local-lvm"
fi
exit 0

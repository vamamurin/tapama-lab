#!/usr/bin/env bash
# vm-audit.sh - kiem VM/LXC tren mot node Proxmox theo docs/tieu-chuan-van-hanh.md (muc 3, 4, 8).
# Bao: pve-firewall khong chay, VMID ngoai dai, ten sai mau, hau to pair tro toi VMID khong ton tai,
#      VMID lech IP (VLAN x 1000 + octet), NIC net0 thieu firewall=1.
# Chay tren TUNG node (cac node khong cluster voi nhau). Can: pvesh, jq.
re='^([a-z][a-z0-9]{2}|tnt-[0-9]{4})-(prd|stg|dev|lab)-[a-z][a-z0-9]{2}-(0[1-9]|[1-9][0-9])(-pair-[1-9][0-9]{4})?$'
pve-firewall status | grep -q 'enabled/running' || echo "LOI       pve-firewall khong chay"
list=$(pvesh get /cluster/resources --type vm --output-format json |
       jq -r '.[] | [.vmid, .type, .node, .name] | @tsv')
ids=$(cut -f1 <<<"$list")
while IFS=$'\t' read -r id type node name; do
  [[ -z $id ]] && continue
  (( id >= 9000 && id <= 9999 )) && continue                # template
  (( id < 10000 )) && echo "NGOAI DAI $id $name"
  [[ $name =~ $re ]] || echo "SAI TEN   $id $name"
  pair=${name##*-pair-}; [[ $pair == "$name" ]] && pair=
  [[ -n $pair ]] && ! grep -qx "$pair" <<<"$ids" && echo "PAIR ?    $id $name (khong thay VMID $pair tren node nay)"
  cfg=$(pvesh get /nodes/$node/$type/$id/config --output-format json)
  jq -r '.net0 // ""' <<<"$cfg" | grep -q 'firewall=1' || echo "THIEU FW  $id $name"
  if [[ $type == qemu ]]; then key=ipconfig0; else key=net0; fi
  ip=$(jq -r --arg k "$key" '.[$k] // ""' <<<"$cfg" | sed -n 's/.*ip=\([0-9.]*\).*/\1/p')
  [[ -z $ip ]] && { echo "KHONG IP  $id $name"; continue; }
  IFS=. read -r a b c d <<<"$ip"
  (( id == c*1000 + d )) || echo "LECH VMID $id $name ip=$ip can=$((c*1000+d))"
done <<<"$list"

#!/bin/bash
# fw-export.sh — xuat TOAN BO lop firewall Proxmox kem ngu canh (service, firewall=1, ruleset da nap).
# Chay tren host Proxmox (10.0.10.11). pfSense xuat rieng: pfctl -sr -vv > fw-pfsense-$(date +%F).txt
OUT=~/fw-export-$(date +%F).txt
{
echo "===== 1. DICH VU pve-firewall (bai hoc 6.20) ====="
pve-firewall status; systemctl is-enabled pve-firewall
echo; echo "===== 2. DATACENTER + VM .fw (giu ten file) ====="
tail -n +1 /etc/pve/firewall/*.fw
echo; echo "===== 3. NODE host.fw ====="
cat /etc/pve/nodes/*/host.fw 2>/dev/null || echo "(khong co)"
echo; echo "===== 4. Co firewall=1 tren NIC khong (.fw vo nghia neu thieu) ====="
for v in $(qm list | awk 'NR>1{print $1}'); do
  echo -n "VM $v: "; qm config "$v" | grep -E '^net[0-9]' | grep -oE 'firewall=[01]' | head -1 || echo "(?)"
done
echo; echo "===== 5. Rule da NAP vao kernel (su that cuoi cung) ====="
iptables-save | grep -E 'tap|fwbr' | head -n 80
} | tee "$OUT"
echo "Luu tai: $OUT"

#!/bin/bash
# m3-q.sh — chay tren Wazuh server. Truy van canh bao cua MOT kich ban.
# Dung:  sudo ./m3-q.sh <T0> <IP-attacker> [ten-kich-ban]
#   T0 = gio DIA PHUONG cua Wazuh server (+07): date +%Y-%m-%dT%H:%M:%S  (KHONG dung date -u)
# Xem docs/do-luong/do-luong-m3.md.
set -u
T0=$1; IP=$2; NAME=${3:-kb}
F=${ALERTS:-/var/ossec/logs/alerts/alerts.json}
OUT="m3-$NAME-$(date +%H%M%S)"
NOISE='^(5501|5502|5402|550|553|554)$'   # PAM/sudo/FIM cua chinh server

jq -c --arg t0 "$T0" 'select(.timestamp >= $t0)' "$F" > "$OUT.raw.json"
echo "##### $NAME | T0=$T0 | attacker=$IP | $(wc -l < "$OUT.raw.json") canh bao tu T0"
echo; echo "== A. Canh bao CO srcip = $IP (quy duoc cho attacker) =="
jq -r --arg ip "$IP" 'select((.data.srcip // "") == $ip)
  | "\(.rule.id)\tL\(.rule.level)\t\((.rule.mitre.id // ["-"]) | join(","))\t\(.agent.name)\t\(.rule.description)"' \
  "$OUT.raw.json" | sort | uniq -c | sort -rn
echo; echo "== B. Canh bao KHONG co srcip, L>=5, bo nhieu PAM/FIM (vd Authelia) =="
jq -r --arg n "$NOISE" 'select(((.data.srcip // "") == "") and .rule.level >= 5 and (.rule.id | test($n) | not))
  | "\(.rule.id)\tL\(.rule.level)\t\((.rule.mitre.id // ["-"]) | join(","))\t\(.agent.name)\t\(.rule.description)"' \
  "$OUT.raw.json" | sort | uniq -c | sort -rn
echo; echo "== C. Nhieu nen tu IP KHAC (khong tinh cho kich ban) =="
jq -r --arg ip "$IP" 'select((.data.srcip // "") != "" and .data.srcip != $ip) | "\(.data.srcip)\t\(.rule.id)\t\(.rule.description)"' \
  "$OUT.raw.json" | sort | uniq -c | sort -rn | head -n 10
echo; echo "== D. ATT&CK cua phan A (dem vao K) =="
jq -r --arg ip "$IP" 'select((.data.srcip // "") == $ip) | (.rule.mitre.id // [])[]' "$OUT.raw.json" | sort -u
echo; echo "Bang chung tho: $OUT.raw.json"

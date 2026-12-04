#!/bin/bash
# ttb.sh v2 — do time-to-block end-to-end tu may tan cong (Kali trong LAN).
# SUA: them -k (Kali khong tin Tapama Root CA -> thieu -k thi moi request 000 gia).
# Chi tinh "bi chan" sau khi da co >=3 phan hoi that (tranh block ton dong tu lan truoc).
# Giua hai lan do phai cach nhau > 300 s (timeout active-response). Xem docs/do-luong/do-luong.md muc M4.
URL="https://auth.tapama.cloud/api/firstfactor"
MAX=${1:-3000}

# Preflight: khong ket noi duoc (bi chan san / TLS) thi dung ngay, khong lap 3000 lan timeout
pre=$(curl -sk -o /dev/null -m 3 -w '%{http_code}' https://auth.tapama.cloud/ 2>/dev/null)
if [ "$pre" = "000" ]; then
  echo "KHONG KET NOI duoc toi auth.tapama.cloud (bi chan san? kiem iptables tren Nginx, hoac /etc/hosts). Dung."
  exit 1
fi

t0=""; n000=0; okcount=0; blockt=""; sent=0
for p in $(seq 1 "$MAX"); do
  code=$(curl -sk -o /dev/null -m 3 -w '%{http_code}' \
    -X POST -H 'Content-Type: application/json' \
    --data "{\"username\":\"nosuchuser\",\"password\":\"x$RANDOM$p\"}" \
    "$URL" 2>/dev/null) || code=000
  sent=$((sent+1)); [ -z "$t0" ] && t0=$(date +%s.%N)
  if [ "$code" = "000" ]; then
    if [ "$okcount" -ge 3 ]; then
      n000=$((n000+1)); [ -z "$blockt" ] && blockt=$(date +%s.%N)
      [ "$n000" -ge 3 ] && break
    fi
  else
    okcount=$((okcount+1)); n000=0; blockt=""
  fi
  sleep 0.1
done

if [ -n "$blockt" ]; then
  awk -v a="$t0" -v b="$blockt" -v s="$sent" \
    'BEGIN{d=b-a; printf "BI CHAN sau %.2f s | requests=%d | rate ~ %.1f req/s\n", d, s, s/d}'
else
  echo "KHONG BI CHAN sau $sent requests (401 lien tuc, khong thay 000)."
  echo "  -> Kiem Wazuh: co alert level>=10 + rule 651 (Host Blocked) khong? Neu khong, can them rule leo thang."
fi

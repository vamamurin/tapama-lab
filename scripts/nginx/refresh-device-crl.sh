#!/bin/bash
# Keo CRL cua Device Intermediate tu step-ca-device, ghep voi CRL cua Device Root,
# cai vao Nginx neu hop le. Canh bao qua syslog (tag device-crl) de Wazuh bat duoc.
set -uo pipefail
DIR=/etc/nginx/ca
URL="https://10.0.10.21:9001/1.0/crl"   # trung voi idpURL / crlDistributionPoints
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
log() { logger -t device-crl "$*"; }

if ! curl -fsS --max-time 10 --cacert "$DIR/device-root-ca.crt" "$URL" -o "$TMP/int.der"; then
  log "ERROR: khong tai duoc CRL tu $URL - giu nguyen CRL dang dung"
elif ! openssl crl -inform DER -in "$TMP/int.der" -out "$TMP/int.pem" 2>/dev/null; then
  log "ERROR: CRL tai ve khong doc duoc - bo qua"
elif ! openssl crl -in "$TMP/int.pem" -noout -CAfile "$DIR/device-ca-bundle.pem" 2>&1 | grep -q "verify OK"; then
  log "ERROR: chu ky CRL khong hop le - bo qua"
else
  cat "$TMP/int.pem" "$DIR/device-root.crl.pem" > "$TMP/device-crl.pem"
  if ! cmp -s "$TMP/device-crl.pem" "$DIR/device-crl.pem"; then
    cp -p "$DIR/device-crl.pem" "$DIR/device-crl.pem.prev" 2>/dev/null || true
    install -m 644 "$TMP/device-crl.pem" "$DIR/device-crl.pem"
    if nginx -t -q 2>/dev/null; then
      systemctl reload nginx && log "OK: da cap nhat CRL thiet bi va reload nginx"
    else
      cp -p "$DIR/device-crl.pem.prev" "$DIR/device-crl.pem"
      log "ERROR: nginx -t that bai voi CRL moi - da khoi phuc CRL cu"
    fi
  fi
fi

# Canh bao han cua TUNG CRL trong file dang dung - tach file ra nen khong phu thuoc thu tu ghep
now=$(date +%s)
cnt=$(grep -c "BEGIN X509 CRL" "$DIR/device-crl.pem" 2>/dev/null || echo 0)
if [ "$cnt" -ne 2 ]; then log "ERROR: device-crl.pem co $cnt CRL (can dung 2: intermediate + root)"; fi
awk -v d="$TMP" '/BEGIN X509 CRL/{n++} n{print > (d "/chk" n ".pem")}' "$DIR/device-crl.pem"
for f in "$TMP"/chk*.pem; do
  [ -f "$f" ] || continue
  iss=$(openssl crl -in "$f" -noout -issuer | sed 's/^issuer=//')
  nu=$(openssl crl -in "$f" -noout -nextupdate | cut -d= -f2)
  left=$(( ( $(date -d "$nu" +%s) - now ) / 3600 ))
  if [ "$left" -lt 72 ]; then
    log "WARNING: CRL cua [$iss] het han sau ${left} gio - khi het han nginx tu choi MOI thiet bi"
  fi
done
exit 0

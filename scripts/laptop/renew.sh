#!/bin/bash
# ~/.tapama-device/renew.sh — gia han chung chi thiet bi CO xac thuc nguoi dung (Authelia MFA).
# Xem docs/runbooks/device-ca-mtls.md muc 5.8.
set -euo pipefail
STEP=${STEP:-step-cli}                               # Arch: step-cli; Debian: step
D="$HOME/.tapama-device"; CN=${TAPAMA_CN:-vamamurin}
PROFILE="$HOME/.mozilla/firefox/<ten-profile>"
P12PASS=$(cat "$D/p12pass")

if openssl x509 -checkend $((30*86400)) -noout -in "$D/$CN.crt" >/dev/null; then
  echo "Chung chi con han hon 30 ngay - chua can gia han."; exit 0
fi

xdg-open "https://devca.tapama.cloud/approve" >/dev/null 2>&1 || true
read -r -p "Dang nhap Authelia xong va thay thong bao 'Da mo cua so gia han'? Nhan Enter... "

"$STEP" ca renew "$D/$CN.crt" "$D/$CN.key" --mtls=false --force \
  --ca-url https://devca.tapama.cloud --root "$D/tapama_root_ca.crt"

openssl pkcs12 -export -inkey "$D/$CN.key" -in "$D/$CN.crt" \
  -name "Tapama device $CN" -out "$D/$CN.p12" -passout pass:"$P12PASS"
certutil -d sql:"$PROFILE" -D -n "Tapama device $CN" 2>/dev/null || true
pk12util -d sql:"$PROFILE" -i "$D/$CN.p12" -W "$P12PASS"
shred -u "$D/$CN.p12"
echo "Xong. Khoi dong lai Firefox de dung chung chi moi."

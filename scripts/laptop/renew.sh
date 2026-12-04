#!/bin/bash
set -euo pipefail
D="$HOME/.tapama-device"; CN=vamamurin
PROFILE="$HOME/.config/mozilla/firefox/<ma-profile>.default-release"   # sua theo client-laptop.md muc 3.3.2
NICK="Tapama device $CN"
CAURL=https://devca.tapama.cloud

# 1. Chua vao 30 ngay cuoi thi thoi (--now de ep gia han som)
if [ "${1:-}" != "--now" ] && openssl x509 -in "$D/$CN.crt" -noout -checkend $((30*86400)) >/dev/null; then
  echo "Chua den han: $(openssl x509 -in "$D/$CN.crt" -noout -enddate). Dung --now de gia han som."; exit 0
fi
openssl x509 -in "$D/$CN.crt" -noout -checkend 0 >/dev/null || {
  echo "Chung chi DA HET HAN: khong gia han duoc, phai cap lai qua USB."; exit 1; }

# 2. Firefox phai giu dung chung chi nay (approve gan voi serial chung chi trong trinh duyet)
n=$(certutil -d sql:"$PROFILE" -L -n "$NICK" -a 2>/dev/null | grep -c "BEGIN CERTIFICATE" || true)
[ "$n" -le 1 ] || { echo "Firefox dang giu $n chung chi ten '$NICK'. Xoa ban cu trong Firefox truoc."; exit 1; }
file_serial=$(openssl x509 -in "$D/$CN.crt" -noout -serial | cut -d= -f2)
ff_serial=$( (certutil -d sql:"$PROFILE" -L -n "$NICK" -a 2>/dev/null | openssl x509 -noout -serial 2>/dev/null | cut -d= -f2) || true)
if [ "$ff_serial" != "$file_serial" ]; then
  echo "Firefox giu serial '${ff_serial:-khong co}', file la $file_serial. Nap lai p12 vao Firefox truoc."; exit 1
fi

# 3. Approve: mTLS + Authelia 2FA trong trinh duyet
echo "Firefox se mo: chon chung chi '$NICK', dang nhap Authelia (2FA)."
firefox --new-tab "$CAURL/approve" >/dev/null 2>&1 &
read -r -p "Khi trang bao 'Da mo cua so gia han', nhan Enter (trong 10 phut)... "

# 4. Gia han
cp -p "$D/$CN.crt" "$D/$CN.crt.bak"
if ! step-cli ca renew "$D/$CN.crt" "$D/$CN.key" --mtls=false --force \
       --ca-url "$CAURL" --root "$D/root_ca.crt"; then
  echo "Gia han that bai (chua approve, qua 10 phut, hoac da dung luot). Chay lai script."; exit 1
fi
new_serial=$(openssl x509 -in "$D/$CN.crt" -noout -serial | cut -d= -f2)
[ "$new_serial" != "$file_serial" ] || { echo "Serial khong doi: bat thuong, kiem tra lai."; exit 1; }

# 5. Nap vao Firefox
umask 077
trap 'shred -u "$D/$CN.p12" 2>/dev/null || true' EXIT
openssl pkcs12 -export -inkey "$D/$CN.key" -in "$D/$CN.crt" \
  -name "$NICK" -out "$D/$CN.p12" -passout file:"$D/p12pass"
while certutil -d sql:"$PROFILE" -D -n "$NICK" 2>/dev/null; do :; done   # xoa HET cac ban cung ten
pk12util -d sql:"$PROFILE" -i "$D/$CN.p12" -w "$D/p12pass" || {
  echo "Nap vao Firefox that bai. Chung chi moi da luu o $D/$CN.crt - nap tay theo muc 2.5."; exit 1; }
shred -u "$D/$CN.p12"        # bo dong nay neu ban con dung p12 cho may khac
echo "Xong: serial $new_serial, $(openssl x509 -in "$D/$CN.crt" -noout -enddate). Khoi dong lai Firefox."

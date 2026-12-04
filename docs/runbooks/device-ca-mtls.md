# Runbook — Giai đoạn 1, bước 6–7: Device CA và mTLS

> **Phiên bản:** 1.1 — 07/10/2026 · **Trạng thái (cập nhật 04/12/2026):** đã triển khai toàn bộ, gồm mục 5.8 (gia hạn có MFA qua `renew-gate`) và mục 5.6 (cấp mới qua guest agent khi không có SSH). Quy trình phía người dùng: [`client-laptop.md`](client-laptop.md) mục 2–3. *(Bản 1.1 — 07/10: đã triển khai trừ 5.8 và 5.6.)* Hiện trạng chính thức: tài liệu bàn giao bản 2.2, mục 7.
> **Liên quan:** [`../01-ban-giao-he-thong.md`](../01-ban-giao-he-thong.md) — mục 3.2, 4.4, 5.x, 7 (Giai đoạn 1)
> **Quy ước:** các mục đánh dấu **⚠️ Cần kiểm** là điểm chưa xác minh được trên hệ thống thật (tên trường cấu hình theo phiên bản, nội dung file hiện có). Chạy lệnh kiểm tương ứng trước khi tin.

---

## 0. Kiến trúc và quyết định thiết kế

```
 [Máy offline]                                  [VM 102 step-ca-01 — 10.0.10.21]
 Tapama Root CA ──ký──► Tapama Intermediate ──► step-ca        :9000  ACME → chứng chỉ server (đã có)
 Tapama Device Root CA ─ký─► Device Intermediate ► step-ca-device :9001  JWK → chứng chỉ thiết bị + CRL (mới)
                                                                 │ CRL, Nginx kéo mỗi giờ
                                                                 ▼
                          [VM 100 nginx-prod-01 — 10.0.10.12]
                          ssl_client_certificate = Device Root + Device Intermediate
                          ssl_crl = CRL(Device Intermediate) + CRL(Device Root)
```

| Quyết định | Lựa chọn | Lý do |
|---|---|---|
| Quan hệ với PKI hiện có | **Root riêng** `Tapama Device Root CA`, không ký dưới `Tapama Root CA` | Template leaf mặc định của step-ca gắn cả `serverAuth` lẫn `clientAuth` (kiểm ở 1.3). Nếu Device CA chung root với Server CA, Nginx buộc phải tin `Tapama Root CA` để xác thực client, khi đó **mọi chứng chỉ server của 9 site** (key nằm ngay trên Nginx) đều là chứng chỉ thiết bị hợp lệ. Nginx không cho "chỉ tin intermediate" (không bật partial chain), nên không thể tách bằng cấu hình. Root riêng tách được ngay ở tầng mật mã. |
| Nơi chạy Device Intermediate | **Instance step-ca thứ hai** trên VM 102, cổng 9001, `STEPPATH=/etc/step-ca-device` | Mỗi instance step-ca chỉ ký bằng một intermediate. VM 102 đã được cô lập và có quy trình vận hành; step-ca rất nhẹ. |
| Nơi sinh private key thiết bị | **Trên chính thiết bị** (CSR), CA chỉ ký | Key không bao giờ rời laptop. Đó mới là "danh tính thiết bị". |
| Thời hạn chứng chỉ thiết bị | **90 ngày** (2160h) | Chứng chỉ phải cài tay vào trình duyệt; ngắn hơn thì quá phiền. Thu hồi sớm dựa vào CRL. |
| Cơ chế thu hồi | **CRL**, Nginx kéo mỗi giờ; CRL có hạn 7 ngày | Đúng mô hình PKI, minh họa tốt cho báo cáo. Hạn 7 ngày cho phép step-ca tắt vài ngày mà không khóa quản trị viên. |
| Phạm vi | `test` → `wazuh` → `pfsense` → (`portal`) → `proxmox` | Không áp cho `auth` và site khách thuê (xem mục 7). |

### Dùng chung gì, tách riêng gì trên VM 102 *(bổ sung 02/10/2026)*

Hai CA chạy **cùng VM, cùng phần mềm**, nhưng là **hai tiến trình step-ca độc lập**. Một instance step-ca chỉ có một cặp `crt`/`key` ký trong `ca.json`, nên không thể dùng instance đang chạy để ký chứng chỉ chain lên Device Root.

| Thành phần | `step-ca` (đã có) | `step-ca-device` (mới) |
|---|---|---|
| Root (offline, USB) | `Tapama Root CA` | `Tapama Device Root CA` — key riêng, mật khẩu riêng |
| Intermediate ký online | `Tapama Intermediate CA` | `Tapama Device Intermediate CA` |
| `STEPPATH` / cấu hình | `/etc/step-ca` | `/etc/step-ca-device` |
| Cổng | `:9000` | `:9001` |
| CSDL (badger) | `/etc/step-ca/db` | `/etc/step-ca-device/db` |
| Provisioner | `admin@tapama.cloud` (JWK), `acme` | `devices-admin` (JWK, template chỉ `clientAuth`) |
| Ai được gọi tới (Proxmox FW) | Nginx, Teleport | Chỉ Nginx (lấy CRL) |
| **Dùng chung** | VM 102, gói `step-ca`/`step-cli`, user `step`, mẫu unit systemd | |

**Đánh đổi được chấp nhận:** chiếm được VM 102 là có cả hai intermediate key. Vì hai root vẫn offline, cách khôi phục là thu hồi và ký lại hai intermediate. Muốn cách ly hơn thì đặt `step-ca-device` lên một VM riêng; mọi lệnh trong runbook giữ nguyên, chỉ đổi IP.

### Các bẫy tự khóa mình — đọc trước khi làm

1. **CRL hết hạn = Nginx từ chối MỌI thiết bị.** OpenSSL coi CRL quá `nextUpdate` là lỗi. Có hai CRL phải giữ tươi: CRL của Device Intermediate (step-ca tự sinh, hạn 7 ngày) và CRL của Device Root (ký offline, hạn 1 năm).
2. **Nginx bật kiểm tra CRL cho toàn chuỗi** (`CRL_CHECK_ALL`). Thiếu CRL của root → lỗi `unable to get certificate CRL` cho mọi thiết bị, kể cả hợp lệ. Vì vậy phải có CRL của Device Root dù chưa thu hồi gì.
3. **`ssl_verify_depth` mặc định là 1.** Chuỗi thiết bị có 2 cấp (leaf → intermediate → root), phải đặt `ssl_verify_depth 2`.
4. **Vòng phụ thuộc Proxmox.** Nếu bật mTLS cho `proxmox.tapama.cloud` mà CRL hỏng, bạn mất đường vào Proxmox, tức mất cách bật lại VM 102. Vì vậy: `onboot = Yes` cho VM 102 (bắt buộc từ giờ), `proxmox` bật cuối cùng, và chuẩn bị break-glass (mục 7.3) trước.
5. **`access_log` là chỉ thị đa trị.** Thêm dòng thứ hai trỏ cùng file sẽ ghi mỗi request hai lần. Phải **thay** dòng cũ, không thêm.

---

## 1. Kiểm tra tiền đề

### 1.1 Trên Proxmox (10.0.10.11)

```bash
qm config 102 | grep -i onboot        # can: onboot: 1   (da bat — 02/10/2026)
qm snapshot 102 pre-devca
qm snapshot 100 pre-mtls
```

### 1.2 Trên VM 102

```bash
step-ca version        # CRL can step-ca >= 0.24
step version
systemctl cat step-ca  # dung lam mau cho unit moi o muc 3.6
```

### 1.3 Trên Nginx (10.0.10.12) — bằng chứng cho quyết định "root riêng"

```bash
nginx -v
sudo openssl x509 -in /etc/letsencrypt/live/test.tapama.cloud/cert.pem -noout -ext extendedKeyUsage
```

Nếu kết quả có `TLS Web Client Authentication`, chứng chỉ server **dùng được làm chứng chỉ client**. Đây là bằng chứng trực tiếp cho lý do phải tách root. Ghi kết quả này vào báo cáo.

### 1.4 Việc tồn đọng nên đóng trước

- Xem `/var/log/letsencrypt/letsencrypt.log` trên Nginx để biết gia hạn tự động đã chạy thành công chưa.
- **Bỏ hẳn rule SSH vào VM 100** (`IN ACCEPT -p tcp -dport 22`, đang mở cho mọi nguồn) và quản trị Nginx qua console của Proxmox (mục 7.3). Từ nay Nginx còn nắm cả cấu hình xác thực thiết bị.
- **Kiểm Proxmox Firewall có thực sự chặn trong cùng VLAN không.** Từ một máy cắm vào VLAN 10 (không phải `10.0.10.11`):
  ```bash
  nc -zv -w 3 10.0.10.21 22    # VM 102: rule chi cho 10.0.10.11 -> phai TIMEOUT
  nc -zv -w 3 10.0.10.13 8080  # VM 101: rule chi cho 10.0.10.12 -> phai TIMEOUT
  nc -zv -w 3 10.0.10.12 22    # VM 100: hien THANH CONG vi rule thieu -source
  ```
  Nếu hai lệnh đầu cũng thành công thì firewall chưa được bật đủ ba cấp (Datacenter → Options, VM → Firewall → Options, và cờ `firewall=1` trên NIC của VM).

---

## 2. Nghi thức offline — tạo Device Root, Device Intermediate, CRL của root

Thực hiện trên **máy đã ngắt mạng** dùng để tạo `Tapama Root CA`.

### 2.1 Tạo cặp CA

```bash
mkdir device-ca && cd device-ca

# Root rieng cho thiet bi — 10 nam
step certificate create "Tapama Device Root CA" device_root_ca.crt device_root_ca.key \
  --profile root-ca --kty EC --curve P-256 --not-after 87600h

# Intermediate cho thiet bi — 5 nam, ky boi Device Root
step certificate create "Tapama Device Intermediate CA" device_int_ca.crt device_int_ca.key \
  --profile intermediate-ca --ca device_root_ca.crt --ca-key device_root_ca.key \
  --kty EC --curve P-256 --not-after 43800h
```

Dùng **mật khẩu khác nhau** cho hai key. Mật khẩu của `device_int_ca.key` sẽ nằm trong `password.txt` trên VM 102 (giống instance hiện có).

```bash
step certificate verify device_int_ca.crt --roots device_root_ca.crt   # khong in gi = hop le
step certificate inspect device_int_ca.crt --short
openssl x509 -in device_int_ca.crt -noout -ext basicConstraints        # CA:TRUE, pathlen:0
```

### 2.2 Tạo CRL của Device Root (hạn 1 năm)

```bash
mkdir crl-root && touch crl-root/index.txt && echo 1000 > crl-root/crlnumber
cat > crl-root/crl.cnf <<'EOF'
[ ca ]
default_ca = devroot

[ devroot ]
database         = ./crl-root/index.txt
crlnumber        = ./crl-root/crlnumber
default_md       = sha256
default_crl_days = 365
EOF

openssl ca -config crl-root/crl.cnf -gencrl \
  -cert device_root_ca.crt -keyfile device_root_ca.key \
  -out device_root.crl.pem          # nhap mat khau device_root_ca.key

openssl crl -in device_root.crl.pem -noout -text -CAfile device_root_ca.crt | head -20
# can thay: verify OK, Next Update = ~1 nam sau
```

> CRL này rỗng — chưa thu hồi gì — nhưng **bắt buộc** phải có (bẫy #2). Đặt lịch nhắc ký lại **trước ngày Next Update**; quá hạn là mất quyền quản trị. Lưu cả thư mục `crl-root/` cùng root key vì lần ký sau cần `index.txt` và `crlnumber`.

### 2.3 Phân phối

| File | Đi đâu | Bí mật? |
|---|---|---|
| `device_root_ca.key` + thư mục `crl-root/` | USB mã hóa (cả hai bản), sau đó `shred -u` trên máy offline | **Có** — tối mật |
| `device_int_ca.key` | VM 102, đi theo đúng đường đã đưa `Tapama Intermediate` lên | **Có** |
| `device_root_ca.crt`, `device_int_ca.crt` | VM 102 và Nginx | Không |
| `device_root.crl.pem` | Nginx | Không |

---

## 3. Dựng instance step-ca thứ hai trên VM 102

### 3.1 Thư mục và mật khẩu

```bash
sudo install -d -o step -g step -m 700 /etc/step-ca-device

# password.txt = mat khau cua device_int_ca.key (go roi Ctrl-D)
sudo -u step sh -c 'umask 077; cat > /etc/step-ca-device/password.txt'

# mat khau provisioner JWK — file tam, xoa sau khi init
sudo -u step sh -c 'umask 077; cat > /tmp/prov-pass.txt'
```

Mẹo: truyền chính mật khẩu của `device_int_ca.key` vào `step ca init` qua `--password-file`. Sau khi thay key ở 3.3, `password.txt` đã khớp sẵn.

### 3.2 Khởi tạo

```bash
sudo -u step STEPPATH=/etc/step-ca-device step ca init \
  --deployment-type standalone \
  --name "Tapama Device CA" \
  --dns 10.0.10.21 \
  --address :9001 \
  --provisioner devices-admin \
  --password-file /etc/step-ca-device/password.txt \
  --provisioner-password-file /tmp/prov-pass.txt

sudo shred -u /tmp/prov-pass.txt     # luu mat khau provisioner vao password manager
```

**Luôn kèm `STEPPATH`.** Thiếu nó, lệnh ghi vào `~/.step` (bài học 6.11 của tài liệu bàn giao).

### 3.3 Thay root/intermediate do `init` tự sinh bằng bộ offline

```bash
D=/etc/step-ca-device
sudo cp device_root_ca.crt $D/certs/root_ca.crt
sudo cp device_int_ca.crt  $D/certs/intermediate_ca.crt
sudo cp device_int_ca.key  $D/secrets/intermediate_ca_key
sudo shred -u $D/secrets/root_ca_key            # root key do init sinh — khong dung
sudo chown -R step:step $D && sudo chmod 600 $D/secrets/*

# cap nhat fingerprint moi vao defaults.json
step certificate fingerprint $D/certs/root_ca.crt
sudo -u step nano $D/config/defaults.json       # sua truong "fingerprint"
```

### 3.4 Template chứng chỉ thiết bị (chỉ `clientAuth`)

`/etc/step-ca-device/templates/device-leaf.tpl`:

```json
{
  "subject": {{ toJson .Subject }},
  "sans": {{ toJson .SANs }},
  "keyUsage": ["digitalSignature"],
  "extKeyUsage": ["clientAuth"],
  "crlDistributionPoints": ["https://10.0.10.21:9001/1.0/crl"]
}
```

> **Bắt buộc *(hiệu chỉnh 02/10/2026, đã gặp thực tế)*:** CRL của step-ca luôn mang extension `Issuing Distribution Point` (critical). Khi chưa khai `idpURL`, giá trị mặc định là `https://10.0.10.21/1.0/crl`. OpenSSL chỉ dùng CRL có IDP cho chứng chỉ có `crlDistributionPoints` **trùng từng ký tự** với IDP; nếu không, Nginx báo `unable to get certificate CRL` cho mọi thiết bị. Vì vậy URL trong template phải trùng với `crl.idpURL` ở mục 3.5.

```bash
sudo install -d -o step -g step /etc/step-ca-device/templates
# tao file tren, roi:
sudo chown step:step /etc/step-ca-device/templates/device-leaf.tpl
```

### 3.5 Sửa `ca.json`

Sửa `/etc/step-ca-device/config/ca.json` (sao lưu thành `ca.json.bak` trước) để có các phần sau. Giữ nguyên các trường khác do `init` sinh.

```json
{
  "address": ":9001",
  "dnsNames": ["10.0.10.21"],
  "crl": {
    "enabled": true,
    "generateOnRevoke": true,
    "cacheDuration": "168h",
    "renewPeriod": "24h",
    "idpURL": "https://10.0.10.21:9001/1.0/crl"
  },
  "authority": {
    "provisioners": [
      {
        "type": "JWK",
        "name": "devices-admin",
        "claims": {
          "minTLSCertDuration": "1h",
          "maxTLSCertDuration": "2160h",
          "defaultTLSCertDuration": "2160h"
        },
        "options": {
          "x509": { "templateFile": "/etc/step-ca-device/templates/device-leaf.tpl" }
        }
      }
    ]
  }
}
```

> ⚠️ **Cần kiểm:** tên trường trong khối `crl` (`cacheDuration`, `renewPeriod`) theo tài liệu Smallstep cho **đúng phiên bản** `step-ca version` đang cài. Sau khi chạy, xác minh bằng thực tế ở 3.7: `Next Update − Last Update` phải bằng khoảng 7 ngày.

### 3.6 Service systemd

Dựa trên `systemctl cat step-ca` (mục 1.2) để giữ đúng đường dẫn binary và các tùy chọn hardening đang dùng. Bản đích nên trông như sau — `/etc/systemd/system/step-ca-device.service`:

```ini
[Unit]
Description=step-ca Device CA (Tapama)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=step
Group=step
Environment=STEPPATH=/etc/step-ca-device
WorkingDirectory=/etc/step-ca-device
ExecStart=/usr/bin/step-ca /etc/step-ca-device/config/ca.json --password-file /etc/step-ca-device/password.txt
Restart=on-failure
ProtectSystem=full
ReadWritePaths=/etc/step-ca-device
PrivateTmp=true
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now step-ca-device
sudo journalctl -u step-ca-device -n 30 --no-pager
```

### 3.7 Kiểm chứng

```bash
R=/etc/step-ca-device/certs/root_ca.crt
curl --cacert $R https://10.0.10.21:9001/health                  # {"status":"ok"}
curl -s --cacert $R https://10.0.10.21:9001/crl | \
  openssl crl -inform DER -noout -issuer -lastupdate -nextupdate
# issuer = Tapama Device Intermediate CA ; nextupdate ~ +7 ngay
curl --cacert /etc/step-ca/certs/root_ca.crt https://10.0.10.21:9000/health   # instance cu van song
```

---

## 4. Đường phân phối CRL tới Nginx

### 4.1 Proxmox Firewall — VMID 102 (cùng VLAN 10 → lớp Proxmox, không phải pfSense)

Thêm vào `/etc/pve/firewall/102.fw` (hoặc qua GUI):

```
IN ACCEPT -source 10.0.10.12 -p tcp -dport 9001 # Nginx -> Device CA (CRL) - NO DELETE
```

Kiểm từ Nginx: `nc -zv -w 3 10.0.10.21 9001` → `succeeded`. Từ máy VLAN 10 khác → timeout.

### 4.2 Đặt file CA trên Nginx

```bash
sudo install -d -m 755 /etc/nginx/ca
sudo cp device_root_ca.crt /etc/nginx/ca/device-root-ca.crt
cat device_root_ca.crt device_int_ca.crt | sudo tee /etc/nginx/ca/device-ca-bundle.pem >/dev/null
sudo cp device_root.crl.pem /etc/nginx/ca/device-root.crl.pem
```

### 4.3 Script làm mới CRL — `/usr/local/sbin/refresh-device-crl.sh`

Nguyên tắc: **không bao giờ ghi đè CRL đang tốt bằng thứ chưa kiểm**, reload khi nội dung đổi, và cảnh báo trước khi CRL hết hạn. Bản đầy đủ: [`../../scripts/nginx/refresh-device-crl.sh`](../../scripts/nginx/refresh-device-crl.sh).

```bash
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
```

> **Thứ tự ghép CRL** *(ghi chú 02/10/2026)*: Nginx/OpenSSL nạp **mọi** CRL trong file vào kho xác thực và chọn CRL theo issuer, nên thứ tự intermediate/root **không ảnh hưởng** kết quả xác thực. Phần cảnh báo hạn ở trên tách file ra kiểm từng CRL, nên cũng không phụ thuộc thứ tự. Bản cũ của script chỉ đọc CRL **đầu tiên** trong file; khi đó nếu đặt root lên trước, CRL intermediate (hạn 7 ngày, loại dễ hết hạn nhất) sẽ không bao giờ được kiểm.

```bash
sudo chmod 750 /usr/local/sbin/refresh-device-crl.sh
sudo /usr/local/sbin/refresh-device-crl.sh && journalctl -t device-crl -n 5 --no-pager
ls -l /etc/nginx/ca/device-crl.pem
```

### 4.4 Timer chạy mỗi giờ

`/etc/systemd/system/device-crl-refresh.service`:

```ini
[Unit]
Description=Refresh Tapama device CRL for nginx

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/refresh-device-crl.sh
```

`/etc/systemd/system/device-crl-refresh.timer`:

```ini
[Unit]
Description=Hourly device CRL refresh

[Timer]
OnBootSec=2min
OnUnitActiveSec=1h

[Install]
WantedBy=timers.target
```

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now device-crl-refresh.timer
systemctl list-timers device-crl-refresh.timer
```

---

## 5. Cấp chứng chỉ thiết bị

Quy ước tên: `CN = <người>-<thiết bị>`, ví dụ `vamamurin-laptop`.

### 5.1 Trên laptop admin — sinh key và CSR (key không rời máy)

Linux/macOS, hoặc Windows dùng OpenSSL đi kèm Git for Windows / WSL:

```bash
openssl ecparam -genkey -name prime256v1 -noout -out vamamurin-laptop.key
chmod 600 vamamurin-laptop.key
openssl req -new -key vamamurin-laptop.key -subj "/CN=vamamurin-laptop" -out vamamurin-laptop.csr
```

Chuyển **chỉ file `.csr`** lên VM 102. CSR là dữ liệu công khai.

### 5.2 Trên VM 102 — ký

```bash
step ca sign vamamurin-laptop.csr vamamurin-laptop.crt \
  --provisioner devices-admin \
  --ca-url https://10.0.10.21:9001 \
  --root /etc/step-ca-device/certs/root_ca.crt \
  --not-after 2160h                     # nhap mat khau provisioner

openssl x509 -in vamamurin-laptop.crt -noout -subject -issuer -enddate -serial -ext extendedKeyUsage
# issuer = Tapama Device Intermediate CA ; EKU CHI co "TLS Web Client Authentication"
step certificate inspect vamamurin-laptop.crt --format json | grep -m1 serial_number   # serial dang thap phan
```

File `.crt` do `step` xuất ra chứa **leaf + intermediate**. Mang nó về laptop.

### 5.3 Trên laptop — đóng gói và cài vào trình duyệt

```bash
openssl pkcs12 -export -inkey vamamurin-laptop.key -in vamamurin-laptop.crt \
  -name "Tapama device vamamurin-laptop" -out vamamurin-laptop.p12
# macOS Keychain bao sai mat khau khi import -> tao lai voi them co -legacy
```

- **Windows (Chrome/Edge):** mở file `.p12` → Current User → để Windows tự chọn store.
- **Chrome trên Linux:** Settings → Privacy and security → Security → Manage certificates → Your certificates → Import.
- **Firefox:** Settings → Privacy & Security → Certificates → View Certificates → **Your Certificates** → Import.
- **Không** cần cài Device Root vào trình duyệt. Trình duyệt chỉ cần `Tapama Root CA` (server) như trước.

### 5.4 Sổ đăng ký thiết bị

Lưu cùng tài liệu bàn giao, **không** chứa key:

| CN | Người giữ | Serial (hex, như Nginx log) | Serial (thập phân, cho `step ca revoke`) | Cấp ngày | Hết hạn | Trạng thái |
|---|---|---|---|---|---|---|
| vamamurin-laptop | vamamurin | | | | | active |

Nginx ghi serial dạng **hex** (`$ssl_client_serial`); `step ca revoke` nhận dạng **thập phân**. Ghi cả hai để tra cứu nhanh khi có sự cố.

### 5.5 Hai luồng cấp phát *(bổ sung 03/10/2026)*

| Luồng | Khi nào | Bằng chứng xác thực | Đường đi |
|---|---|---|---|
| **Cấp mới** (enrollment) | Thiết bị mới, hoặc chứng chỉ đã hết hạn / bị thu hồi | Quản trị viên có mặt vật lý tại host Proxmox | USB + guest agent, **không qua mạng** (5.6) |
| **Gia hạn** (renewal) | Chứng chỉ còn hiệu lực, sắp hết hạn | Chữ ký bằng chính private key của chứng chỉ đang hợp lệ (token x5c) | Qua Nginx, chỉ mở đúng endpoint `/renew` (5.7) |

Không bao giờ tắt Proxmox Firewall để chuyển file. Chặng host → VM 102 đã được phép (SSH từ `10.0.10.11`), và luồng dưới đây không cần cả chặng đó.

### 5.6 Cấp mới không dùng mạng — USB + qemu-guest-agent

```bash
# Tren laptop: sinh key + CSR (5.1), chep CSR ra USB
# Tren shell VAT LY cua Proxmox, USB mount tai /mnt/usb:
NODE=$(hostname)
pvesh create /nodes/$NODE/qemu/102/agent/file-write --file /tmp/new.csr --content "$(cat /mnt/usb/new.csr)"

# Ky trong VM 102 qua console serial (can nhap mat khau provisioner)
qm terminal 102          # dang nhap, roi:
#   step ca sign /tmp/new.csr /tmp/new.crt --provisioner devices-admin \
#     --ca-url https://10.0.10.21:9001 --root /etc/step-ca-device/certs/root_ca.crt --not-after 2160h
#   thoat: Ctrl+O

# Lay chung chi ra USB
pvesh get /nodes/$NODE/qemu/102/agent/file-read --file /tmp/new.crt --output-format json \
  | python3 -c 'import sys,json; sys.stdout.write(json.load(sys.stdin)["content"])' > /mnt/usb/new.crt
qm guest exec 102 -- rm -f /tmp/new.csr /tmp/new.crt
```

⚠️ **Cần kiểm:** VM 102 có `serial0` (`qm config 102 | grep serial`) và guest agent đang chạy (`qm agent 102 ping`).

### 5.7 Gia hạn qua endpoint hẹp trên Nginx

**Nguyên lý:** `step ca renew --mtls=false` xác thực bằng một token x5c ký bởi private key của chứng chỉ đang dùng, đặt trong header HTTP. Cách này được Smallstep thiết kế cho trường hợp step-ca đứng sau proxy tầng 7. step-ca kiểm tra chứng chỉ chain về Device Root, còn hạn, chưa bị thu hồi, rồi cấp chứng chỉ mới với cùng subject và extension (giữ nguyên `crlDistributionPoints`).

**Chỉ mở `/renew`.** Không publish cả step-ca: endpoint `/provisioners` trả về khóa JWK *đã mã hóa* của provisioner `devices-admin`, ai tải được thì có thể dò mật khẩu offline. Endpoint `/sign` cũng không được lộ ra ngoài.

1. **DNS:** Host Override `devca.tapama.cloud → 10.0.10.12` trên pfSense, bản ghi A công cộng trỏ về IP WAN, rồi xin chứng chỉ server bằng certbot như các site khác.
2. **Nginx** — `sites-available/devca.conf`:
   ```nginx
   server {
       listen 443 ssl;
       server_name devca.tapama.cloud;

       ssl_certificate     /etc/letsencrypt/live/devca.tapama.cloud/fullchain.pem;
       ssl_certificate_key /etc/letsencrypt/live/devca.tapama.cloud/privkey.pem;
       include snippets/ssl-params.conf;
       include snippets/security-headers.conf;

       # Khong dung mTLS cua Nginx: client gia han bang token x5c, step-ca tu kiem.
       access_log /var/log/nginx/devca.access.log;
       error_log  /var/log/nginx/devca.error.log;
       client_max_body_size 16k;

       location ~ ^/(1\.0/)?renew$ {
           limit_except POST { deny all; }
           limit_req zone=authlimit burst=5 nodelay;
           proxy_pass https://10.0.10.21:9001;
           proxy_set_header Host              $host;
           proxy_set_header X-Real-IP         $remote_addr;
           proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
           proxy_set_header X-Forwarded-Proto $scheme;
           proxy_ssl_verify off;   # chang noi bo VLAN 10, giong cac backend khac
       }

       location / { return 404; }
   }
   ```
   Proxmox Firewall đã cho `10.0.10.12 → 10.0.10.21:9001` (mục 4.1) nên không cần thêm rule.
3. **Kiểm:** `curl -s -o /dev/null -w "%{http_code}\n" https://devca.tapama.cloud/provisioners` → **404**; `.../1.0/sign` → **404**.
4. **Trên laptop** — `~/.tapama-device/renew.sh`:
   ```bash
   #!/bin/bash
   set -euo pipefail
   D="$HOME/.tapama-device"; CN=vamamurin
   PROFILE="$HOME/.mozilla/firefox/<ten-profile>"      # thu muc profile Firefox
   P12PASS=$(cat "$D/p12pass")                          # file 600

   before=$(sha256sum "$D/$CN.crt")
   step ca renew "$D/$CN.crt" "$D/$CN.key" --mtls=false --expires-in 720h --force \
     --ca-url https://devca.tapama.cloud --root "$D/tapama_root_ca.crt"
   [ "$before" = "$(sha256sum "$D/$CN.crt")" ] && exit 0   # chua den han 30 ngay cuoi

   openssl pkcs12 -export -inkey "$D/$CN.key" -in "$D/$CN.crt" \
     -name "Tapama device $CN" -out "$D/$CN.p12" -passout pass:"$P12PASS"
   certutil -d sql:"$PROFILE" -D -n "Tapama device $CN" 2>/dev/null || true
   pk12util -d sql:"$PROFILE" -i "$D/$CN.p12" -W "$P12PASS"
   ```
   Chạy hằng ngày bằng systemd user timer. `--expires-in 720h` làm lệnh chỉ thực sự gia hạn trong 30 ngày cuối. `certutil`/`pk12util` nằm trong gói `nss` (Arch) hoặc `libnss3-tools` (Debian). Khởi động lại Firefox sau lần gia hạn đầu để xác nhận chứng chỉ mới được dùng.
5. ⚠️ **Cần kiểm khi chạy lần đầu:** đường dẫn chính xác CLI gọi tới (xem `devca.access.log`; nếu có 404 ở đường dẫn khác `/renew`, bổ sung vào regex), và hành vi exit code của `--expires-in` theo phiên bản `step` đang cài.
6. **Kiểm thu hồi:** gia hạn bằng một chứng chỉ đã thu hồi phải bị step-ca từ chối. Ghi kết quả vào báo cáo.

**Giới hạn còn lại:** private key thiết bị là file trên đĩa, không nằm trong TPM như BeyondCorp yêu cầu. Ai chiếm được laptop khi chứng chỉ còn hạn có thể tự gia hạn mãi cho tới khi bị thu hồi. Thu hồi (mục 8) vẫn là biện pháp chặn.

### 5.8 Gia hạn có xác thực người dùng (Authelia MFA) *(bổ sung 07/10/2026)*

**Vì sao:** ở 5.7, gia hạn chỉ cần private key thiết bị. Ai lấy được file key thì gia hạn được mãi, biến một vụ lộ key vốn có thời hạn (≤ 90 ngày) thành vô thời hạn. Site quản trị đòi **thiết bị + người dùng**, nên gia hạn cũng phải đòi đủ cả hai, cộng thêm kiểm tra kho thiết bị ("checks are also enforced as certificates are renewed periodically" — BeyondCorp, 2014).

**Luồng:**

```
laptop: renew.sh
  1. mo trinh duyet -> https://devca.tapama.cloud/approve
       Nginx: chung chi thiet bi hop le (mTLS + CRL)  ->  Authelia: mat khau + TOTP
       renew-gate: CN thiet bi thuoc dung user Authelia (so dang ky)?  -> mo "cua so" 10 phut cho DUNG serial nay
  2. nguoi dung nhan Enter -> step ca renew --mtls=false
       Nginx: auth_request -> renew-gate doc serial trong token x5c -> cua so con mo? (dung mot lan)
       -> step-ca: kiem chu ky token, han, thu hoi -> cap chung chi moi
  3. dong goi .p12 -> nap vao Firefox
```

`renew-gate` không giữ khóa hay mật khẩu nào. Nó chỉ đọc serial trong header token; chữ ký vẫn do step-ca kiểm. Token giả mạo đọc ra serial của người khác cũng không qua được step-ca.

#### 5.8.1 Dịch vụ `renew-gate` trên Nginx (VM 100)

Mã nguồn đầy đủ: [`../../scripts/nginx/renew-gate.py`](../../scripts/nginx/renew-gate.py) (chỉ dùng thư viện chuẩn Python + `openssl`, nghe `127.0.0.1:9100`).

Sổ đăng ký thiết bị — `/etc/renew-gate/devices` (CN thiết bị → user Authelia):

```
# CN thiet bi    user Authelia
vamamurin        <user-authelia>
```

`/etc/systemd/system/renew-gate.service`:

```ini
[Unit]
Description=Renewal gate cho Tapama Device CA
After=network.target

[Service]
ExecStart=/usr/bin/python3 -I /usr/local/sbin/renew-gate.py
DynamicUser=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
NoNewPrivileges=yes
Restart=on-failure

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload && sudo systemctl enable --now renew-gate
journalctl -u renew-gate -f        # moi approve / cho phep / tu choi deu ghi log -> dua vao Wazuh
```

Đã chạy thử logic (không qua Nginx): renew trước khi approve → 403; approve bằng user không sở hữu thiết bị → 403; approve đúng → 200; renew → 204; renew lần hai cùng cửa sổ → 403; token rác → 403.

#### 5.8.2 `devca.conf` — thay bản ở 5.7

Bản đầy đủ: [`../../configs/nginx/sites-available/devca-mfa.conf`](../../configs/nginx/sites-available/devca-mfa.conf).

```nginx
server {
    listen 443 ssl;
    server_name devca.tapama.cloud;

    ssl_certificate     /etc/letsencrypt/live/devca.tapama.cloud/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/devca.tapama.cloud/privkey.pem;
    include snippets/ssl-params.conf;
    include snippets/security-headers.conf;

    include snippets/mtls-device.conf;
    ssl_verify_client optional;   # /approve can chung chi; /renew thi CLI dung token, khong gui chung chi

    access_log /var/log/nginx/devca.access.log mtls;
    error_log  /var/log/nginx/devca.error.log;
    client_max_body_size 16k;

    # (cac location noi bo cua Authelia - GIONG HET cach wazuh.conf dang lam)

    location = /approve {
        if ($ssl_client_verify != SUCCESS) { return 403; }

        # --- chep NGUYEN cac dong auth_request / auth_request_set / error_page tu wazuh.conf ---
        # can co dong lay user ma Authelia tra ve, vi du:
        #   auth_request_set $user $upstream_http_remote_user;

        proxy_set_header X-Device-Serial $ssl_client_serial;
        proxy_set_header X-Device-DN     $ssl_client_s_dn;
        proxy_set_header Remote-User     $user;
        proxy_pass http://127.0.0.1:9100;
    }

    location = /_renew_gate {
        internal;
        proxy_pass http://127.0.0.1:9100/check;
        proxy_pass_request_body off;
        proxy_set_header Content-Length "";
        proxy_set_header Authorization $http_authorization;
    }

    location ~ ^/(1\.0/)?renew$ {
        limit_except POST { deny all; }
        limit_req zone=authlimit burst=5 nodelay;
        auth_request /_renew_gate;
        proxy_pass https://10.0.10.21:9001;
        proxy_set_header Host              $host;
        proxy_set_header X-Real-IP         $remote_addr;
        proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_ssl_verify off;
    }

    location / { return 404; }
}
```

⚠️ **Cần kiểm:** các dòng Authelia phải khớp đúng snippet đang dùng cho `wazuh.conf`. Nếu `$user` rỗng, `renew-gate` trả 403 với log "thieu serial/CN/user".

#### 5.8.3 Authelia — thêm quy tắc (đặt trước các rule chung)

```yaml
access_control:
  rules:
    - domain: devca.tapama.cloud
      resources: ['^/approve$']
      policy: two_factor
```

Lưu ý: nếu trình duyệt còn phiên Authelia hợp lệ (vừa vào site quản trị), bước approve sẽ không hỏi lại mật khẩu. Nó vẫn chứng minh một lần đăng nhập MFA còn hiệu lực. Muốn chặt hơn thì rút ngắn `inactivity`/`expiration` của phiên Authelia.

#### 5.8.4 Script trên laptop — thay bản ở 5.7

Bản đầy đủ: [`../../scripts/laptop/renew.sh`](../../scripts/laptop/renew.sh). Timer hằng ngày giờ chỉ **nhắc** (`notify-send` khi còn < 30 ngày), không tự gia hạn. Người dùng chạy `renew.sh` khi được nhắc.

#### 5.8.5 Kiểm thử (ghi vào báo cáo)

| # | Tình huống | Kỳ vọng |
|---|---|---|
| R1 | `step ca renew` khi **chưa** approve | 403 từ Nginx; log `renew-gate`: "chua approve" |
| R2 | Approve rồi renew trong 10 phút | Chứng chỉ mới; log "cho phep renew" |
| R3 | Renew lần hai trong cùng cửa sổ | 403 (cửa sổ dùng một lần) |
| R4 | Mở `/approve` không có chứng chỉ thiết bị | 403 trước khi tới Authelia |
| R5 | Approve bằng tài khoản Authelia khác chủ thiết bị | 403 "Thiet bi khong thuoc nguoi dung nay" |
| R6 | Renew bằng chứng chỉ đã thu hồi (đã approve trước khi thu hồi) | step-ca từ chối |

---

## 6. Bật mTLS trên `test.tapama.cloud`: quan sát → kiểm thử → cưỡng chế

### 6.1 `log_format` — thêm vào khối `http` của `nginx.conf`

```nginx
log_format mtls '$remote_addr - $remote_user [$time_local] "$request" '
                '$status $body_bytes_sent "$http_referer" "$http_user_agent" '
                'dev_verify="$ssl_client_verify" dev_serial=$ssl_client_serial '
                'dev_dn="$ssl_client_s_dn"';
```

Các trường thêm nằm **cuối** dòng để decoder access log của Wazuh vẫn khớp phần đầu (kiểm ở mục 9).

### 6.2 Snippet — `/etc/nginx/snippets/mtls-device.conf`

```nginx
# Xac thuc thiet bi bang Device CA.
# ssl_verify_client KHONG dat o day: moi server tu khai (test dung optional_no_ca
# - chi bo qua loi "khong tin CA", loi CRL/thu hoi/het han van tra 400 -,
# site quan tri dung on) - tranh loi "directive is duplicate".
ssl_client_certificate /etc/nginx/ca/device-ca-bundle.pem;
ssl_verify_depth       2;
ssl_crl                /etc/nginx/ca/device-crl.pem;
```

### 6.3 Khối 443 của `test.conf` — chế độ quan sát

Giữ nguyên khối cổng 80 riêng của `test.conf`. Khối 443:

```nginx
server {
    listen 443 ssl;
    server_name test.tapama.cloud;

    ssl_certificate     /etc/letsencrypt/live/test.tapama.cloud/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/test.tapama.cloud/privkey.pem;
    include snippets/ssl-params.conf;
    include snippets/security-headers.conf;

    include snippets/mtls-device.conf;
    ssl_verify_client optional_no_ca;     # QUAN SAT: xem muc ghi chu duoi khoi nay

    access_log /var/log/nginx/test.access.log mtls;   # THAY dong access_log cu
    error_log  /var/log/nginx/test.error.log;

    location = /whoami {
        default_type text/plain;
        return 200 "verify=$ssl_client_verify\nserial=$ssl_client_serial\nsubject=$ssl_client_s_dn\nissuer=$ssl_client_i_dn\n";
    }
    location / {
        default_type text/plain;
        return 200 "step-ca OK\n";
    }
}
```

```bash
sudo nginx -t && sudo systemctl reload nginx
```

### 6.4 Ma trận kiểm thử (ghi kết quả vào báo cáo)

Chạy từ laptop admin. Thêm `--cacert tapama_root_ca.crt` nếu Tapama Root chưa nằm trong trust store của hệ điều hành.

| # | Tình huống | Lệnh | Kỳ vọng `verify=` |
|---|---|---|---|
| T1 | Không có chứng chỉ | `curl -s https://test.tapama.cloud/whoami` | `NONE` |
| T2 | Chứng chỉ thiết bị hợp lệ | `curl -s --cert vamamurin-laptop.crt --key vamamurin-laptop.key https://test.tapama.cloud/whoami` | `SUCCESS`, issuer = Device Intermediate |
| T3 | **Chứng chỉ server của chính hệ thống dùng làm client** (chạy trên Nginx) | `sudo curl -s --cert /etc/letsencrypt/live/test.tapama.cloud/fullchain.pem --key /etc/letsencrypt/live/test.tapama.cloud/privkey.pem https://test.tapama.cloud/whoami` | `FAILED:unable to get local issuer certificate` — **chứng minh tách CA có hiệu lực** |
| T4 | Chứng chỉ tự ký giả tên thiết bị | `openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -keyout fake.key -out fake.crt -subj "/CN=vamamurin-laptop" -days 1` rồi curl với `fake.*` | `FAILED:self-signed certificate` (câu chữ tùy bản OpenSSL) |
| T5 | Chứng chỉ đã thu hồi | Cấp một chứng chỉ phụ `test-revoke`, thu hồi (mục 8), chạy `refresh-device-crl.sh`, rồi curl | **HTTP 400** ngay cả ở chế độ quan sát; lý do `certificate revoked` xem trong `access.log`/`error.log` |
| T6 | Trình duyệt | Mở `https://test.tapama.cloud/whoami` sau khi import `.p12` | Trình duyệt hỏi chọn chứng chỉ → `SUCCESS` |

> **Hiệu chỉnh 02/10/2026 — `optional_no_ca` không "cho qua mọi request".** Nó chỉ bỏ qua các lỗi kiểu *không tìm thấy / không tin CA phát hành* (tự ký, thiếu issuer — T3, T4). Các lỗi CRL, chứng chỉ bị thu hồi, chứng chỉ hết hạn **vẫn bị trả 400** ngay ở chế độ quan sát. Hệ quả: nếu CRL cấu hình sai, thiết bị **hợp lệ** sẽ bị 400, còn request **không gửi** chứng chỉ vẫn qua. Đây là hành vi đã quan sát thực tế trên `flux` ngày 02/10.

**Chẩn đoán `FAILED:unable to get certificate CRL`** (OpenSSL không tìm được CRL *áp dụng được* cho một cấp trong chuỗi). Kiểm độc lập với Nginx:

```bash
# 1. File CRL phai co dung 2 CRL, issuer la Device Intermediate va Device Root
grep -c "BEGIN X509 CRL" /etc/nginx/ca/device-crl.pem
awk '/BEGIN X509 CRL/{n++} {print > ("/tmp/devcrl" n ".pem")}' /etc/nginx/ca/device-crl.pem
for f in /tmp/devcrl*.pem; do echo "== $f"; openssl crl -in "$f" -noout -issuer -lastupdate -nextupdate
  openssl crl -in "$f" -noout -text | grep -A3 "Issuing Distribution Point"; done

# 2. Chung chi thiet bi co CRL Distribution Point khong
openssl x509 -in <thiet-bi>.crt -noout -ext crlDistributionPoints

# 3. Tai hien loi bang openssl - dong "error ... at N depth" chi ra cap bi thieu CRL
openssl verify -crl_check_all -CAfile /etc/nginx/ca/device-ca-bundle.pem \
  -CRLfile /etc/nginx/ca/device-crl.pem <thiet-bi>.crt
```

| Kết quả | Nguyên nhân | Cách sửa |
|---|---|---|
| Lỗi ở **depth 1 hoặc 2**, hoặc file chỉ có 1 CRL | Thiếu CRL của Device Root (bẫy #2) | Ghép lại `device-root.crl.pem` vào bundle (script mục 4.3) |
| Lỗi ở **depth 0**, CRL của intermediate **có** `Issuing Distribution Point`, chứng chỉ **không có** `crlDistributionPoints` | OpenSSL coi CRL có IDP là *ngoài phạm vi* với chứng chỉ không khai CRLDP khớp (RFC 5280) | Thêm `crlDistributionPoints` vào template (mục 3.4) **trùng đúng** URL IDP của CRL, đặt `crl.idpURL` cùng giá trị, rồi cấp lại chứng chỉ thiết bị |
| Có `CRL has expired` | CRL quá `nextUpdate` | Chạy lại script, kiểm timer |

Nếu ra `certificate chain too long`: thiếu `ssl_verify_depth 2` (bẫy #3).

### 6.5 Chuyển sang cưỡng chế

Đổi `optional_no_ca` → `on` trong `test.conf`, rồi `nginx -t && reload`. Chạy lại:
- T1 → HTTP **400** "No required SSL certificate was sent";
- T3/T4/T5 → **400** "The SSL certificate error";
- T2 → 200.

Request bị chặn **trước khi** tới `proxy_pass` hay `auth_request` — Authelia và backend không bao giờ thấy nó.

---

## 7. Mở rộng sang site quản trị

### 7.1 Thứ tự và cách làm cho từng site

Thứ tự: `wazuh` → `pfsense` → (`portal`) → `proxmox` (cuối cùng, sau khi 7.3 sẵn sàng).

Với mỗi site:

```bash
sudo cp /etc/nginx/sites-available/wazuh.conf /etc/nginx/sites-available/wazuh.conf.pre-mtls
```

Trong khối `server` 443 của site, thêm:

```nginx
    include snippets/mtls-device.conf;
    ssl_verify_client on;
    access_log /var/log/nginx/wazuh.access.log mtls;   # THAY dong access_log cu
```

```bash
sudo nginx -t && sudo systemctl reload nginx
curl -s -o /dev/null -w "%{http_code}\n" https://wazuh.tapama.cloud/                        # 400
curl -s -o /dev/null -w "%{http_code}\n" --cert vamamurin-laptop.crt --key vamamurin-laptop.key \
  https://wazuh.tapama.cloud/                                                               # 302 -> auth
```

Sau đó kiểm thủ công các luồng phiên dài (như 5.6 của tài liệu bàn giao): console noVNC của Proxmox, một phiên SSH/RDP qua Guacamole, dashboard Wazuh.

### 7.2 Về `portal` và `auth`

- **`portal`** (Guacamole): hiện mọi "khách thuê" đều là quản trị viên, nên bật mTLS được. Khi có khách thuê thật, khách sẽ không có chứng chỉ thiết bị của nhà cung cấp → phải tách luồng admin khỏi luồng tenant trước (vấn đề thiết kế đã nêu ở lần rà soát trước).
- **`auth`**: **không bật** ở giai đoạn này. Luồng `auth_request` đi nội bộ tới `10.0.10.10:9091`, không qua vhost `auth`. Site quản trị đã được mTLS chặn nên mật khẩu đúng cũng vô dụng nếu thiếu thiết bị. Bật mTLS cho `auth` sẽ chặn luôn khách thuê của `portal` sau này.

### 7.3 Break-glass — chuẩn bị TRƯỚC khi bật `proxmox`

Đường vào khi mTLS hỏng (CRL hết hạn, mất laptop duy nhất có chứng chỉ…). **Chỉ dùng thao tác vật lý trên host Proxmox, không mở cổng mạng nào vào VM 100** *(cập nhật 02/10/2026)*:

1. Bàn phím và màn hình của máy Proxmox → đăng nhập shell của host. Đường này không phụ thuộc Nginx, Authelia hay mạng.
2. Vào VM 100 bằng **một trong hai** cách sau (chuẩn bị và **thử trước** khi bật mTLS cho `proxmox`):
   - **Console serial:** `qm terminal 100` (thoát bằng `Ctrl+O`). Cần VM có `serial0`:
     ```bash
     qm config 100 | grep -E 'serial|vga'      # can co: serial0: socket
     # neu chua co:
     qm set 100 --serial0 socket                # roi khoi dong lai VM 100
     # ben trong VM 100 (anh genericcloud thuong da bat san):
     sudo systemctl enable --now serial-getty@ttyS0.service
     ```
   - **qemu-guest-agent** (chạy lệnh với quyền root, không cần đăng nhập):
     ```bash
     qm agent 100 ping                          # khong bao loi = agent dang chay
     qm guest exec 100 -- nginx -t
     ```
3. Khôi phục một site:
   ```bash
   # trong qm terminal:
   sudo cp /etc/nginx/sites-available/proxmox.conf.pre-mtls /etc/nginx/sites-available/proxmox.conf
   sudo nginx -t && sudo systemctl reload nginx

   # hoac tu host qua guest agent:
   qm guest exec 100 -- cp /etc/nginx/sites-available/proxmox.conf.pre-mtls /etc/nginx/sites-available/proxmox.conf
   qm guest exec 100 -- nginx -t
   qm guest exec 100 -- systemctl reload nginx
   ```
   Hoặc gỡ mTLS toàn bộ tạm thời: comment dòng `ssl_crl` trong snippet (nếu lỗi do CRL) rồi reload.
4. Sửa nguyên nhân, bật lại, ghi sự cố vào mục 6 của tài liệu bàn giao.

Lưu ý: guest agent cho host quyền root trong mọi VM có agent. Điều này chấp nhận được vì host Proxmox vốn đã là gốc tin cậy của mọi VM chạy trên nó, nhưng nên ghi rõ trong tài liệu.

**Nên cấp ít nhất hai chứng chỉ thiết bị** trên hai máy khác nhau, để mất một máy không đồng nghĩa với phải dùng break-glass.

---

## 8. Thu hồi thiết bị (quy trình sự cố)

```bash
# 1. Tren VM 102 — serial dang THAP PHAN (so dang ky 5.4)
step ca revoke <serial-thap-phan> --reason "mat laptop" \
  --ca-url https://10.0.10.21:9001 --root /etc/step-ca-device/certs/root_ca.crt
# nhap provisioner devices-admin + mat khau
curl -s --cacert /etc/step-ca-device/certs/root_ca.crt https://10.0.10.21:9001/crl | \
  openssl crl -inform DER -noout -text | grep -A1 "Serial Number"      # serial phai co mat

# 2. Tren Nginx — khong cho timer
sudo /usr/local/sbin/refresh-device-crl.sh
journalctl -t device-crl -n 3 --no-pager

# 3. Cat ca phien dang mo — RESTART, khong phai reload
sudo systemctl restart nginx
```

**Vì sao `restart`:** `reload` chỉ áp CRL cho **kết nối mới**. Kết nối cũ vẫn sống: WebSocket của Guacamole/noVNC giữ tới 3600s, và trình duyệt có thể resume phiên TLS từ cache phiên dùng chung (`ssl_session_timeout 1d`) mà không xác thực lại chứng chỉ. `restart` đóng mọi kết nối và xóa cache phiên. Đây cũng là giới hạn thật của trụ "ủy quyền từng request" — nên nêu trong báo cáo.

Cuối cùng: đánh dấu `revoked` trong sổ đăng ký, đổi mật khẩu Authelia và TOTP của người giữ máy.

---

## 9. Đưa vào Wazuh

1. **Kiểm decoder với format log mới** — trên Wazuh manager:
   ```bash
   /var/ossec/bin/wazuh-logtest
   # dan mot dong tu /var/log/nginx/test.access.log
   # can: decoder web-accesslog van khop, rule 31100/31101 van ban
   ```
2. **Rule gợi ý** — `/var/ossec/etc/rules/local_rules.xml` (bản đầy đủ: [`../../configs/wazuh/local_rules.xml`](../../configs/wazuh/local_rules.xml)). ⚠️ **Cần kiểm:** ID cha phải khớp với kết quả logtest ở bước 1.
   ```xml
   <group name="nginx,mtls,">
     <rule id="100300" level="7">
       <if_sid>31101</if_sid>
       <match>dev_verify="FAILED</match>
       <description>mTLS: chung chi thiet bi bi tu choi (thu hoi / sai CA / het han)</description>
     </rule>
     <rule id="100301" level="5">
       <if_sid>31101</if_sid>
       <match>dev_verify="NONE"</match>
       <description>mTLS: truy cap trang quan tri khong co chung chi thiet bi</description>
     </rule>
     <rule id="100302" level="9">
       <program_name>device-crl</program_name>
       <match>WARNING|ERROR</match>
       <description>CRL thiet bi: loi lam moi hoac sap het han - nguy co khoa quan tri</description>
     </rule>
   </group>
   ```
   - Mức 7/5 là cố ý dưới 10, để **không** kích Active Response `firewall-drop` chặn IP của chính quản trị viên có chứng chỉ hết hạn.
   - Rule 100302 cần agent trên Nginx đọc được log syslog tag `device-crl`. Debian 12 mặc định chỉ có journald, nên kiểm cấu hình `localfile` của agent.
3. **Kiểm thật:** chạy lại T3, T5 trong mục 6.4 → cảnh báo 100300 phải hiện trên dashboard.

---

## 10. Cập nhật tài liệu bàn giao sau khi xong

| Mục | Nội dung cần sửa |
|---|---|
| 3.1 / 3.2 | VM 102 chạy 2 dịch vụ: `step-ca` `:9000`, `step-ca-device` `:9001`; `onboot = Yes` (bắt buộc) |
| 4.4 | Rule mới trên VMID 102: `10.0.10.12 → 9001` |
| 5.2 / 5.4 | Snippet `mtls-device.conf`, `log_format mtls`, thư mục `/etc/nginx/ca/`, timer `device-crl-refresh` |
| 5.1 | Cột "mTLS" cho từng subdomain |
| 7 | Giai đoạn 1 bước 6–7 ✅; BeyondCorp **2.5/3 trụ** (Thiết bị ✅ cho mặt phẳng quản trị) |
| 8 | Rủi ro mới: CRL hết hạn khóa quản trị (🟠); ký lại CRL Device Root hằng năm (ghi ngày); Device Root key trong cold storage |
| 8 | Rủi ro mới *(02/10/2026)*: cổng switch (ví dụ cổng 6) cho phép frame gắn tag VLAN 10, DHCP của VLAN 10 cấp IP → thiết bị lạ cắm vào có ngay chỗ đứng trong control plane (🟠). Biện pháp: giới hạn VLAN thành viên theo từng cổng trên switch, tắt DHCP VLAN 10; về sau xem xét 802.1X |
| 4.4 | Bỏ rule SSH vào VM 100; break-glass qua `qm terminal` / `qm guest exec` |
| 9 | Checklist: ≥ 2 thiết bị có chứng chỉ; lịch nhắc ký CRL root; sổ đăng ký thiết bị |
| Phụ lục A | Lệnh cấp, thu hồi, làm mới CRL |

---

## Phụ lục — Vị trí file

| File | Máy | Ghi chú |
|---|---|---|
| `device_root_ca.key`, `crl-root/` | USB mã hóa ×2 | Chỉ dùng khi ký lại CRL root hoặc thay intermediate |
| `/etc/step-ca-device/` | VM 102 | `secrets/intermediate_ca_key`, `password.txt` (600, `step`) |
| `/etc/step-ca-device/templates/device-leaf.tpl` | VM 102 | Chỉ `clientAuth` |
| `/etc/nginx/ca/device-ca-bundle.pem` | Nginx | Device Root + Device Intermediate |
| `/etc/nginx/ca/device-root.crl.pem` | Nginx | Ký offline, hạn 1 năm |
| `/etc/nginx/ca/device-crl.pem` | Nginx | Do script sinh = CRL intermediate + CRL root |
| `/usr/local/sbin/refresh-device-crl.sh` + timer | Nginx | Mỗi giờ, log tag `device-crl` |
| `*.key`, `*.p12` của thiết bị | Laptop admin | Không bao giờ rời máy |

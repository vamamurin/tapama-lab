# configs/ — cấu hình đang chạy

Phần lớn file ở đây được **lấy nguyên từ máy thật ngày 04/12/2026** rồi che bí mật. Một số ít file còn là bản dựng lại từ tài liệu, vì chưa lấy được bản thật; bảng dưới ghi rõ file nào thuộc loại nào.

Đường dẫn trên máy thật ghi ở cột "Trên máy". Không sửa trực tiếp trong repo rồi chép ngược lên máy: sửa trên máy, kiểm (`nginx -t`, `sshd -t`, `pve-firewall compile`), rồi lấy lại bản mới về repo.

## 1. Nguồn gốc từng file

| Thư mục / file | Trên máy | Nguồn |
|---|---|---|
| `nginx/` (`nginx.conf`, `conf.d/olpub.conf`, `snippets/`, `sites-available/`) | VM 100 `nginx-prod-01`, `/etc/nginx/` | ✅ Thật, 04/12 |
| `letsencrypt/renewal-hooks/deploy/reload-nginx.sh` | VM 100, `/etc/letsencrypt/` | ✅ Thật, 04/12 |
| `step-ca/server-ca.ca.json` | VM 102 `step-ca-01`, `/etc/step-ca/config/ca.json` | ✅ Thật, 04/12 |
| `step-ca/device-ca.ca.json`, `device-leaf.tpl` | VM 102, `/etc/step-ca-device/` | ✅ Thật, 04/12 |
| `step-ca/ssh-ca.ca.json`, `ssh-user.tpl` | VM 104 `ssh-ca-01`, `/etc/step-ca-ssh/` | ✅ Thật, 04/12 (`clientSecret` đã che) |
| `step-ca/crl-root.cnf` | máy offline giữ Device Root CA | Dựng lại từ runbook device-ca-mtls |
| `ssh/bastion/` | VM 103 `ssh-gw-01`, `/etc/ssh/` | ✅ Thật, 04/12 |
| `ssh/target/sshd_config.d/10-tapama-ca.conf` | máy đích (bản lấy từ VM 100) | ✅ Thật, 04/12 |
| `ssh/laptop/ssh_config.tapama` | laptop quản trị viên, `~/.ssh/config` | Dựng lại từ runbook client-laptop |
| `systemd/` | VM 100 (`device-crl-refresh.*`, `renew-gate.service`), VM 102 (`step-ca*.service`), VM 103 (`wstunnel.service`), VM 104 (`step-ca-ssh.service`) | ✅ Thật, 04/12 |
| `systemd/check-thinpool.*` | host Proxmox | Dựng lại từ tài liệu bàn giao |
| `systemd-user/tapama-cert-notify.*` | laptop, `~/.config/systemd/user/` | ✅ Thật, 04/12 |
| `proxmox/firewall/*.fw` | host Proxmox, `/etc/pve/firewall/`, `host.fw` từ `/etc/pve/nodes/tapamanode1/` | ✅ Thật, 04/12 |
| `authelia/configuration.redacted.yml` | Raspberry Pi, `/opt/authelia/config/configuration.yml` | ✅ Thật, 04/12 (mọi bí mật → `<REDACTED>`) |
| `rsyslog/10-authelia.conf` | Raspberry Pi, `/etc/rsyslog.d/` | ✅ Thật, 04/12 |
| `wazuh/local_rules.xml` | Wazuh server | Dựng lại từ runbook brute-force-detection |
| `wazuh/ossec-snippets.xml` | nhiều máy | Ví dụ minh họa, không phải bản trích |
| `auditd/50-tapama-exec.rules` | máy control plane | Bản dự kiến theo runbook ssh-ca-bastion §12 — **chưa triển khai** |
| `guacamole/tomcat-server-connector.xml` | VM 101 | Dựng lại từ tài liệu bàn giao §6.5 |

**Chưa lấy về:** cấu hình Wazuh server (VM 201), pfSense (`config.xml` chỉ đưa lên sau khi lọc), Guacamole, máy tenant `ela`.

**Cố ý không đưa lên:** khóa riêng, `password.txt` của step-ca, `/etc/wstunnel/server.env`, `/etc/renew-gate/devices`, `users_database.yml`, `db.sqlite3`, `notification.txt` của Authelia, `client.keys`/`authd.pass` của Wazuh, `sites-available-bak/`, `nginx -T`. Prefix đường hầm SSH trong `nginx/sites-available/ssh.conf` được thay bằng `<PREFIX>`.

## 2. Chỗ cấu hình thật khác tài liệu

| Tài liệu nói | Cấu hình thật (04/12) |
|---|---|
| `overleaf.tapama.cloud` là site khách thuê, không mTLS, không Authelia (bàn giao §5.1) | Đã đóng lại: mTLS `on` + Authelia `group:admins` + 2FA, vì Overleaf cho phép thực thi lệnh trên máy chủ. Có thêm `/_pub/` cho nút Publish sang VM 1007 |
| `proxy-params-stream.conf` không còn `client_max_body_size 0` (bàn giao v2.3 §5.5) | Dòng đó **vẫn còn**; `proxmox.conf` khai thêm `10G` ở cấp server |
| `lab-mode` tắt 1001/1002/1005/1006 | Tắt cả **1007** → `read.tapama.cloud` ngừng khi bật lab |
| Ghi chú cũ trong `read.conf`: chứng chỉ Let's Encrypt | Chứng chỉ step-ca nội bộ, có chủ đích (đổi khi dựng). Ghi chú trong file đã sửa |
| `renew-gate.py` bản trong runbook đọc `x5c` | Bản chạy đọc cả `x5cInsecure` (step-cli gia hạn với `--mtls=false` dùng trường này) và tách CN đúng khi DN có nhiều thành phần |

## 3. Rà soát 04/12/2026

Mức: 🔴 sửa ngay · 🟠 sửa sớm · 🟡 dọn khi tiện. ⚠️ = cần kiểm trên máy trước khi sửa.

### 🔴

1. **Prefix đường hầm SSH nằm nguyên văn trong `sites-available/ssh.conf`** (và trong mọi bản `nginx -T`). Ai có bản sao file này đều biết đường dẫn. Repo đã thay bằng `<PREFIX>`; khi chép cấu hình Nginx ra khỏi máy (gom tài liệu, gửi người hỗ trợ), che dòng đó trước. Prefix chỉ là lớp che thêm: không có chứng chỉ thiết bị thì Nginx từ chối ở bước TLS. Đổi prefix (ssh-ca-bastion §11.6) khi file từng ra ngoài nhóm. Về lâu dài, tách khối `location` ra một file include riêng.
2. ~~`read.tapama.cloud` dùng chứng chỉ step-ca~~ — có chủ đích (xem mục 2); chỉ sửa ghi chú trong `read.conf`.
3. **Tắt chức năng quên mật khẩu của Authelia** (`authentication_backend.password_reset.disable: true`). Notifier là file, không ai nhận được thư, và yêu cầu reset là thao tác cuối trước khi Authelia ngừng trong sự cố 04/12. *(Để sau — 04/12.)*

### 🟠

4. **certbot gia hạn cả 12 chứng chỉ ở mỗi lần chạy.** Chứng chỉ step-ca hạn 720h (30 ngày) còn mặc định `renew_before_expiry` là 30 ngày, nên lúc nào cũng "đến hạn". Thêm `renew_before_expiry = 10 days` vào đầu từng file `/etc/letsencrypt/renewal/*.conf`. ⚠️ Xác nhận: `grep -c "Renewing an existing" /var/log/letsencrypt/letsencrypt.log*`.
5. **`ssl_session_timeout 1d` làm CRL chậm tác dụng.** Phiên TLS được nối lại không kiểm chứng chỉ client lần nữa, nên thiết bị vừa bị thu hồi vẫn vào được tới 1 ngày. Hạ xuống `10m` trong `snippets/ssl-params.conf`.
6. **Gọi Authelia không có timeout.** `location = /authelia` dùng mặc định 60s. Thêm `proxy_connect_timeout 3s; proxy_read_timeout 5s;` để khi Authelia treo, Nginx báo lỗi ngay thay vì giữ kết nối. Cùng lúc, chuyển `/api/verify` (cũ từ Authelia 4.38) sang `/api/authz/auth-request` theo hướng dẫn Nginx của Authelia, kèm `X-Original-Method`.
7. **VM 401 (`mariadb-tenant-01`) không có firewall Proxmox.** NIC thiếu `firewall=1` và kernel không có chain `tap401i0`, nên `401.fw` (chỉ cho 3306 từ Guacamole) không có tác dụng. ⚠️ `qm config 401 | grep ^net`, rồi `qm set 401 --net0 <giữ nguyên>,firewall=1`.
8. **`1007.fw` cho SSH từ 10.0.10.11 (host Proxmox) nhưng ghi chú là "Guacamole SSH".** Guacamole là 10.0.10.13 (các VM tenant khác đều dùng IP này). Sửa nguồn hoặc sửa ghi chú cho đúng ý định.
9. **Máy đích SSH vẫn nhận `authorized_keys`.** `ssh/target/.../10-tapama-ca.conf` không có `AuthorizedKeysFile none` và `RevokedKeys`, nên khóa thường vẫn đăng nhập được, vượt qua SSH CA. Thêm hai dòng này (giữ lối break-glass bằng `Match Address 10.0.10.11` như bastion), và `AllowTcpForwarding no` vì chứng chỉ có `permit-port-forwarding`.
10. **Bastion có thể không đồng bộ giờ.** `103.fw` có `OUT DROP 10.0.0.0/8` và không cho UDP 123 ra ngoài (`104.fw` có). Đồng hồ lệch làm chứng chỉ SSH 8h bị từ chối. ⚠️ `timedatectl` trên `ssh-gw-01`; nếu chưa đồng bộ, thêm `OUT ACCEPT -p udp -dport 123`.
11. **Rate limit Authelia mới phủ `/api/firstfactor`.** Thêm cùng giới hạn cho `/api/secondfactor/` và `/api/reset-password/` (nếu chưa tắt theo mục 3). `devca` `/renew` đang dùng chung zone `authlimit` với đăng nhập; tách zone riêng.

### 🟡

12. `devca.conf` `/renew` gọi step-ca với `proxy_ssl_verify off`. Bật kiểm: `proxy_ssl_trusted_certificate /etc/nginx/ca/device-root-ca.crt; proxy_ssl_verify on; proxy_ssl_name devca.tapama.cloud;` (chứng chỉ của step-ca device có tên này; `refresh-device-crl.sh` đã gọi cổng 9001 theo cách tương tự).
13. Snippet `proxy-params-stream.conf` vẫn còn `client_max_body_size 0` (xem mục 2). Hoặc bỏ dòng như tài liệu v2.3, hoặc sửa tài liệu. `ssh.conf`, `pnetlab.conf` và `proxmox.conf` đang không giới hạn kích thước body.
14. Authelia dùng khóa cũ: `jwt_secret` → `identity_validation.reset_password.jwt_secret`; `server.host/port` → `server.address: 'tcp://0.0.0.0:9091'`; `session.domain` → `session.cookies`. ⚠️ Chạy `authelia validate-config` trước khi khởi động lại.
15. step-ca Server CA: `enableSSHCA: true` ở provisioner ACME không cần thiết; nên thêm `policy.x509.allow.dns: ["*.tapama.cloud"]` và giới hạn ACME ở `http-01`. SSH CA có provisioner `SSHPOP`, chỉ cần khi dùng chứng chỉ host; ⚠️ gỡ nếu không dùng.
16. Wazuh agent trên Pi chạy lệnh `last -n 20` mỗi chu kỳ, nhưng Debian 13 không còn `last`; lệnh lỗi đều đặn. Đổi sang `wtmpdb last -n 20` (⚠️ kiểm gói `wtmpdb`) hoặc bỏ khối đó.
17. Bastion có hai drop-in trùng nhau (`10-tapama-ca.conf` và `10-tapama-gw.conf`). Vô hại vì giá trị giống nhau, nhưng nên giữ một (`10-tapama-gw.conf`, có thêm `RevokedKeys`).
18. `step-ca-device.service` thiếu `RestartSec`; nếu lỗi liên tục, systemd ngừng thử sau 5 lần trong 10 giây. Thêm `RestartSec=5` như hai unit kia.
19. `pnetlab.conf` vẫn bật và chứng chỉ vẫn được gia hạn dù VM 1010 thường tắt. Giữ nếu còn dùng lab; nếu không, `rm sites-enabled/pnetlab.conf` và `certbot delete --cert-name pnetlab.tapama.cloud`.
20. Tên file `Ela.conf` viết hoa, trái tiêu chuẩn đặt tên; đổi thành `ela.conf` (nhớ sửa symlink trong `sites-enabled`).
21. `lab-mode` tắt cả VM 1007: khi bật lab, `read.tapama.cloud` ngừng. Nếu trang đọc cần chạy liên tục, bỏ 1007 khỏi `GUESTS`.

### Đã kiểm, không có vấn đề

- `refresh-device-crl.sh`: tải CRL qua kênh tin cậy root, kiểm chữ ký, `nginx -t` trước khi reload, có rollback và cảnh báo khi CRL còn dưới 72h.
- `renew-gate.py` + unit: chỉ nghe 127.0.0.1, duyệt dùng một lần gắn với serial của chứng chỉ trong trình duyệt, kiểm chủ thiết bị qua danh sách; unit chạy `DynamicUser`, `ProtectSystem=strict`.
- `wstunnel.service`: chỉ cho tới `127.0.0.1:22` và `10.0.10.22:9002`, unit khóa chặt.
- Bastion `sshd`: chỉ nhận chứng chỉ CA, có KRL, `jump-*` chỉ forward theo `PermitOpen`, không TTY. `PermitOpen` khớp `103.fw`, trừ `10.0.20.10:22` (firewall mở nhưng `PermitOpen` không có).
- Template SSH: principal lấy từ nhóm Authelia, `source-address` khóa về bastion.
- `00-default-redirect.conf`: `ssl_reject_handshake` cho tên lạ.
- `overleaf.conf`: header danh tính do Nginx đặt, ghi đè header client gửi; `/_pub/` có CSP sandbox; nút Publish có SRI + nonce.
- Firewall Proxmox: `pve-firewall` chạy; 11/12 VM có chain trong kernel; `1005.fw`, `1006.fw`, `102.fw` không khai `policy_in` nhưng kernel vẫn kết thúc bằng `DROP`.
- Các VM tenant và `101`/`401` chưa cho SSH từ bastion (10.0.10.20). Khớp với hạng mục "chưa thiết lập SSH CA cho mọi máy"; khi mở, thêm rule `IN ACCEPT -source 10.0.10.20 -p tcp -dport 22` cho máy đó.

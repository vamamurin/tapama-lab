# Hướng dẫn đọc tài liệu

Tài liệu vận hành của hệ thống tapama-lab, viết cho đội ngũ tiếp nhận vận hành. Mỗi tài liệu giữ nguyên lịch sử phiên bản; khối **📌 / 🆕 Cập nhật** đánh dấu nội dung thêm ở từng phiên bản, **⚠️ Cần xác nhận / Cần kiểm** là điểm chưa có bằng chứng trực tiếp tại thời điểm viết.

## Thứ tự đọc đề xuất

| # | Tài liệu | Nội dung | Phiên bản |
|---|---|---|---|
| 1 | [`01-ban-giao-he-thong.md`](01-ban-giao-he-thong.md) | Kiến trúc, phân vùng mạng, firewall hai lớp, Nginx/PKI, 14 sự cố + RCA, lộ trình 4 giai đoạn, sổ rủi ro | 2.2 — 07/10/2026 |
| 2 | [`02-ban-giao-bo-sung-v2.3.md`](02-ban-giao-bo-sung-v2.3.md) | Bổ sung: lab PnetLab, sự cố `pve-firewall`, 6 sự cố mới (6.15–6.20) | 2.3 — 21/10/2026 |
| 3 | [`runbooks/device-ca-mtls.md`](runbooks/device-ca-mtls.md) | Giai đoạn 1: Device CA (root offline riêng), mTLS, CRL, gia hạn, thu hồi | 1.1 — 07/10/2026 |
| 4 | [`runbooks/ssh-ca-bastion.md`](runbooks/ssh-ca-bastion.md) | Giai đoạn 2: SSH CA + Authelia OIDC + đường hầm WebSocket qua mTLS + bastion | 1.2 — 09/11/2026 |
| 5 | [`runbooks/brute-force-detection.md`](runbooks/brute-force-detection.md) | Ba lớp chống brute-force, rule Wazuh tương quan, active-response | 1.1 — 30/11/2026 |
| 6 | [`do-luong/do-luong.md`](do-luong/do-luong.md) | Đo lường M1–M4 kèm bằng chứng plaintext | 2.1 — 30/11/2026 |
| 7 | [`do-luong/do-luong-m3.md`](do-luong/do-luong-m3.md) | Quy trình đo độ phủ phát hiện | 1.1 — 30/11/2026 |
| 8 | [`runbooks/pnetlab.md`](runbooks/pnetlab.md) | Lab ảo hóa lồng đặt ở DMZ, publish như site quản trị | 1.6 — 21/10/2026 |
| 9 | [`runbooks/pnetlab-don-dep.md`](runbooks/pnetlab-don-dep.md) | Mô hình lưu trữ PnetLab, commit image, dọn dung lượng | 1.0 — 03/11/2026 |
| 10 | [`runbooks/client-laptop.md`](runbooks/client-laptop.md) | Phía người dùng: từ laptop mới tới vào được trang quản trị và SSH; gia hạn, cấp quyền người mới, đưa máy mới vào SSH | 1.1 — 25/11/2026 |
| 11 | [`kien-truc/ssh-phan-tich-mat-ma.md`](kien-truc/ssh-phan-tich-mat-ma.md) | Vì sao luồng SSH an toàn: khóa và chứng chỉ, bắt tay TLS/SSH, các chốt kiểm, bảng mối đe dọa | 1.0 — 04/12/2026 |
| 12 | [`tieu-chuan-van-hanh.md`](tieu-chuan-van-hanh.md) | Bộ luật vận hành: zone, VMID, đặt tên, tài khoản, phân tầng bí mật, checklist máy mới | 1.0 — 21/10/2026 |

Bằng chứng gốc của đợt đo (output và ảnh chụp): [`../evidence/2026-11-29/`](../evidence/2026-11-29/).

**Báo cáo sự cố sau bàn giao** ([`../incidents/`](../incidents/), mỗi sự cố một thư mục gồm báo cáo và bằng chứng):

| Ngày | Sự cố | Trạng thái |
|---|---|---|
| 04/12/2026 | [Authelia từ chối mọi lần đăng nhập rồi ngừng hẳn, site quản trị trả 500](../incidents/2026-12-04-authelia-outage/) | Đã khôi phục; nguyên nhân gốc là giả thuyết mạnh |

## Quy ước

- **IP:** dải nội bộ RFC 1918 giữ nguyên (xem Phụ lục B của tài liệu bàn giao). IP public, serial chứng chỉ, prefix đường hầm, bí mật — đã lược hoặc thay bằng `<placeholder>` (xem [`../SECURITY.md`](../SECURITY.md)).
- **Lệnh trong code block** viết không dấu (chạy được trên mọi terminal); diễn giải viết có dấu.
- **Đường dẫn file trên máy thật** (`/etc/nginx/...`, `/etc/pve/firewall/...`) là vị trí triển khai; bản trong repo nằm ở [`../configs/`](../configs/) và [`../scripts/`](../scripts/).
- Tài liệu bàn giao bản 2.1 (21/09/2026) không đưa riêng vào repo: toàn bộ nội dung của nó nằm trong bản 2.2 dưới dạng các khối **📌 Cập nhật — 21/09/2026**.

## Bản đồ máy

| VMID / máy | Tên | IP | Vai trò |
|---|---|---|---|
| vật lý | pfSense | 192.168.1.50 (WAN), gateway mọi VLAN | Router, firewall liên VLAN, Snort, DNS (Unbound) |
| vật lý | Raspberry Pi | 10.0.10.10 | Authelia — IdP, TOTP, OIDC |
| vật lý | pve-control | 10.0.10.11 | Proxmox VE |
| vật lý | Wazuh server | 10.0.20.10 | SIEM |
| 100 | nginx-prod-01 | 10.0.10.12 | Reverse proxy, mTLS, cổng vào duy nhất |
| 101 | apache-guacamole-01 | 10.0.10.13 | Remote desktop gateway |
| 102 | step-ca-01 | 10.0.10.21 | Server CA (ACME) + Device CA (CRL) |
| 103 | ssh-gw-01 | 10.0.10.20 | Bastion SSH (wstunnel + sshd) |
| 104 | ssh-ca-01 | 10.0.10.22 | SSH CA (OIDC) |
| 401 | mariadb-tenant-01 | 10.0.40.13 | CSDL (Guacamole) |
| 1001, 1002, 1005, 1006 | tenant web | 10.0.30.51, .52, .55, .56 | Workload khách thuê |
| 1007 | host-publish-overleaf (`olpub`) | VLAN 30 | Dịch vụ `read.tapama.cloud` — ⚠️ chưa ghi vào tài liệu bàn giao |
| 1010 | pnetlab-01 | 10.0.30.60 | Lab tạm, chỉ chạy ở `lab-mode` |

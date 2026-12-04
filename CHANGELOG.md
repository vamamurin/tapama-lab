# Timeline

Mốc chính của hệ thống, tổng hợp từ lịch sử phiên bản của các tài liệu trong `docs/`.

| Thời gian | Mốc | Tài liệu |
|---|---|---|
| trước 09/2026 | Dựng nền: pfSense + 4 VLAN, Proxmox, Wazuh SIEM, Snort, Authelia (Raspberry Pi) + Nginx IAP, Guacamole. Xử lý sự cố phần cứng/hiệu năng ban đầu (USB 2.0, PHP-FPM pfSense, Wazuh quá tải, decoder Snort, upload Guacamole) | Bàn giao §6.1–6.5 |
| 17/09/2026 | Bàn giao **v2.0** — rà soát config pfSense, phát hiện 5 sai lệch giữa chính sách mô tả và chính sách đang chạy | Bàn giao §0, §4.6 |
| 18–21/09/2026 | Đóng 5 sai lệch + 3 phát hiện bổ sung; DNS nội bộ chuyển sang Host Override; dựng **step-ca** (root offline + intermediate online, ACME); cấp lại chứng chỉ 9 subdomain; chuẩn hóa Nginx (snippet, TLS, header, rate limit). Bàn giao **v2.1** | Bàn giao §4–§7 |
| 02–07/10/2026 | **Giai đoạn 1 xong:** Device CA root riêng, mTLS bắt buộc ở site quản trị, CRL tự làm mới mỗi giờ, gia hạn qua `/renew`. BeyondCorp 1.5 → **2.5/3 trụ**. Bàn giao **v2.2** | `runbooks/device-ca-mtls.md` |
| 19/10/2026 | Thiết kế Giai đoạn 2: SSH CA + OIDC + bastion thay Teleport; kiểm trước cấu hình trên môi trường giả lập | `runbooks/ssh-ca-bastion.md` v1.0 |
| 20–21/10/2026 | Lab PnetLab trong DMZ, publish như site quản trị. Kiểm thử P11 lộ ra **`pve-firewall` không chạy** — mọi rule cùng VLAN vô hiệu; đã bật lại. Bàn giao **v2.3** | `runbooks/pnetlab.md`, `02-ban-giao-bo-sung-v2.3.md` |
| 21/10/2026 | Ban hành **tiêu chuẩn vận hành**: zone, VMID theo IP, đặt tên, tài khoản, phân tầng bí mật | `tieu-chuan-van-hanh.md` |
| 26–29/10/2026 | Dựng lại bastion VM 103 + SSH CA VM 104 với egress `DROP`; **29/10 SSH qua bastion chạy** | `runbooks/ssh-ca-bastion.md` v1.1 |
| 29/10/2026 | Kịch bản thao tác trên laptop cho quản trị viên (bản 1.0). Gia hạn chứng chỉ thiết bị đã chạy qua `renew-gate`: cửa sổ duyệt một lần, 10 phút, mở sau khi đăng nhập Authelia | `runbooks/client-laptop.md`, `runbooks/device-ca-mtls.md` §5.8 |
| 03/11/2026 | Công cụ kiểm kê / commit image / dọn dung lượng PnetLab | `runbooks/pnetlab-don-dep.md` |
| 09/11/2026 | Chuẩn hóa ssh-agent cho team, quy trình đổi prefix đường hầm | `runbooks/ssh-ca-bastion.md` v1.2 |
| 29–30/11/2026 | **Đo lường M1–M4**; đóng 2 điểm firewall tồn đọng; khôi phục chuỗi phát hiện–chặn brute-force sau khi thay Raspberry Pi | `do-luong/`, `runbooks/brute-force-detection.md` |
| 04/12/2026 | **Sự cố:** Authelia từ chối mọi lần đăng nhập (14:04), rồi ngừng hẳn khi có người bấm quên mật khẩu (14:11); site quản trị trả 500 tới khi khởi động lại Pi (16:31). Dấu vết: Pi thiếu nguồn, ổ đĩa ngừng ghi từ tối 03/12 | `incidents/2026-12-04-authelia-outage/` |
| 04/12/2026 | Kịch bản laptop bản 1.1; tách phân tích mật mã luồng SSH thành tài liệu riêng; đưa bằng chứng gốc M1/M2 vào repo | `runbooks/client-laptop.md`, `kien-truc/`, `evidence/` |
| 04/12/2026 | Thay cấu hình dựng lại bằng **cấu hình lấy từ máy thật** (Nginx, step-ca, sshd bastion, Proxmox FW, Authelia, systemd, script laptop); rà soát được 21 điểm cần sửa | `configs/README.md` |

## Trạng thái (04/12/2026)

Mọi runbook trong `docs/runbooks/` đã triển khai xong, kể cả gia hạn chứng chỉ thiết bị có MFA (`renew-gate`), trừ mục 12 của `ssh-ca-bastion.md` (auditd). Các máy dùng thường xuyên đã SSH được qua bastion; các máy quan trọng đã có Wazuh agent.

**Đang làm tiếp:**

- Sửa nguồn cho Raspberry Pi (Authelia) và backup Authelia ra ngoài Pi — sau sự cố 04/12.

- Cài Wazuh agent cho các máy còn lại.
- Đưa các máy còn lại vào SSH CA (client-laptop mục 4.11).
- Bật auditd ghi lệnh theo người trên các máy control plane và đưa vào Wazuh (ssh-ca-bastion mục 12).

**Còn mở theo tài liệu tại 30/11, chưa có cập nhật mới:**

- Backup tự động (vzdump) và backup Authelia; bản USB thứ hai cho root key.
- Bỏ cổng 22 break-glass còn lại trên VM 100/102 khi đường guest agent đã chạy ổn.
- Cổng switch nhận tag VLAN 10 (bàn giao 4.6 #9); phát hiện quét cổng thấp (`sfportscan`).

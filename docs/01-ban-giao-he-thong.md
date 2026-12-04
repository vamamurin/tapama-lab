# Tài liệu bàn giao hệ thống — Hạ tầng SOC & Cho thuê máy ảo (tapama.cloud)

> **Phiên bản:** 2.2 — 07/10/2026 *(bản trước: 2.1 — 21/09/2026)* · Phần bổ sung bản 2.3 (21/10/2026) nằm ở [`02-ban-giao-bo-sung-v2.3.md`](02-ban-giao-bo-sung-v2.3.md).
> **Nguồn dữ liệu:** `config-pfSense_home_arpa-20260917232110.xml`, `config-pfSense_home_arpa-20260918101049.xml`, các bản `filter-config` ngày 18/09, cấu hình Proxmox Firewall, cấu hình Nginx và step-ca thu thập trực tiếp trong quá trình triển khai, danh mục VM do quản trị viên cung cấp. Bản 2.2 bổ sung: `config-pfSense.home.arpa-20260925072618.xml` và `filter-config` cùng ngày, runbook `runbooks/device-ca-mtls.md`, log Nginx và output kiểm tra do quản trị viên gửi trong đợt triển khai 27/09–07/10. Phần Device CA/mTLS mô tả theo runbook kèm xác nhận của quản trị viên (07/10: đã thực hiện xong runbook, trừ hai điểm nêu ở mục 7); điểm nào chưa thấy bằng chứng trực tiếp được ghi **Cần xác nhận**.
> **Mục đích:** Bàn giao cho đơn vị tiếp nhận vận hành và phát triển tiếp.

### Lịch sử phiên bản

| Phiên bản | Ngày | Nội dung chính |
|---|---|---|
| 2.0 | 17/09/2026 | Bản bàn giao đầu tiên, phát hiện 5 sai lệch chính sách |
| 2.1 | 21/09/2026 | Xử lý xong 5 sai lệch và 3 phát hiện bổ sung; chuyển DNS nội bộ sang Host Override; dựng step-ca (root offline + intermediate online, ACME); cấp lại chứng chỉ cho toàn bộ subdomain; chuẩn hóa cấu hình Nginx (snippet, TLS, header bảo mật, rate limit, log tách riêng). Giai đoạn 1 hoàn thành phần Server CA, còn Device CA + mTLS. |
| 2.2 | 07/10/2026 | Hoàn thành Giai đoạn 1: Device CA riêng (root offline + instance step-ca thứ hai trên VM 102), mTLS bắt buộc ở site quản trị, CRL tự làm mới mỗi giờ, gia hạn chứng chỉ thiết bị qua `devca.tapama.cloud`; VM 102 `onboot = Yes`. Ghi nhận 3 mục sự cố/kiến thức mới (6.12–6.14) và 8 phát hiện mới (4.6 #9–#16, từ thí nghiệm 02/10 và config 25/09). Còn mở: MFA cho bước gia hạn (sẽ triển khai sớm), cấp mới qua `qm terminal`/`qm guest exec`. |

> **Quy ước đọc tài liệu:** nội dung cũ còn đúng được giữ nguyên; nội dung cũ sai lệch với thực tế đã được sửa trực tiếp; nội dung mới của phiên bản này nằm trong các khối **🆕 Cập nhật mới nhất — 07/10/2026** đặt ngay sau mục liên quan. Các khối **📌 Cập nhật — 21/09/2026** là nội dung mới của bản 2.1, giữ lại để truy vết. Mục đánh dấu **⚠️ Cần xác nhận** là điểm chưa có bằng chứng trực tiếp.

---

## ⚠️ 0. Cảnh báo ưu tiên — Xử lý trước khi tiếp nhận

Kiểm tra file backup pfSense phát hiện **5 sai lệch giữa chính sách được mô tả và chính sách đang chạy**. Mục 4.6 trình bày chi tiết. Tóm tắt theo mức ưu tiên:

| # | Vấn đề | Mức độ | Rule | Trạng thái |
|---|---|---|---|---|
| 1 | VLAN 30 (DMZ) được phép **khởi tạo kết nối ngược** vào 10.0.10.13 cổng 22 và 3389 | 🔴 **Nghiêm trọng** | pfSense #16, #17 (đánh số bản 2.0) | ✅ Đã xóa — 18/09/2026 |
| 2 | VLAN 40 (CSDL) được phép **ra Internet** | 🟠 Cao | pfSense #22 (đánh số bản 2.0) | ✅ Đã vô hiệu hóa — 18/09/2026 |
| 3 | Cổng **80/TCP mở ra WAN** (tài liệu chỉ nêu 443) | 🟡 Trung bình | NAT | ✅ Giữ có chủ đích, tài liệu đã thống nhất (xem 4.6 #3) |
| 4 | VMID 102, 103, 1005, 1006 **chưa có Proxmox Firewall** | 🟠 Cao | Proxmox | ✅ Đã bổ sung — 18/09/2026 |
| 5 | Host `10.0.30.55` chưa có rule Nginx → không truy cập được | 🔵 Thấp | Thiếu rule | ✅ Đã thêm rule — 18/09/2026 |

> **📌 Cập nhật — 21/09/2026**
>
> Cả 5 sai lệch đã được xử lý. Trong quá trình rà soát phát sinh thêm 3 phát hiện (mục 4.6, #6–#8), cũng đã xử lý xong. Số thứ tự rule pfSense trong bản 2.0 **không còn đúng** sau khi xóa/thêm rule — mục 4.3 đã được viết lại theo cấu hình ngày 18/09.
>
> Các điểm còn mở cần đơn vị tiếp nhận lưu ý ngay:
>
> | Vấn đề | Mức độ | Chi tiết |
> |---|---|---|
> | **Chưa có backup tự động (vzdump) và chưa backup Authelia** | 🔴 Cao | Quản trị viên quyết định tạm hoãn. Hiện chỉ có snapshot VMID 100–103 và backup config pfSense. Xem mục 8. |
> | **`step-ca-01` đặt `onboot = No`** trong khi Nginx đã dùng ACME tự gia hạn | 🟠 Cao | Proxmox khởi động lại mà không bật lại VM 102 → gia hạn chứng chỉ thất bại âm thầm. Xem 3.2. |
> | **Device CA và mTLS chưa triển khai** | 🟠 Cao | Trụ "Thiết bị" của BeyondCorp vẫn trống. Việc tiếp theo của Giai đoạn 1. |
> | Một số chỉnh sửa Proxmox Firewall chưa có xác nhận | 🟡 Trung bình | Xem 4.4 — mục "Cần xác nhận". |

> **🆕 Cập nhật mới nhất — 07/10/2026**
>
> **Giai đoạn 1 đã hoàn thành:** Device CA riêng và mTLS hoạt động trên mặt phẳng quản trị (mục 7). `step-ca-01` đã đặt `onboot = Yes` ngày 02/10 — điểm "`onboot = No`" ở khối 21/09 phía trên đã đóng.
>
> Các điểm còn mở cần đơn vị tiếp nhận lưu ý ngay:
>
> | Vấn đề | Mức độ | Chi tiết |
> |---|---|---|
> | **Chưa có backup tự động (vzdump) và chưa backup Authelia** | 🔴 Cao | Không đổi so với 21/09. Nay có thêm hai thư mục phải backup (mã hóa): `/etc/step-ca` và `/etc/step-ca-device` — chứa intermediate key và CSDL thu hồi. Xem mục 8. |
> | **Chưa có bằng chứng chứng chỉ server tự gia hạn thành công** | 🟠 Cao — **có hạn chót** | Chứng chỉ 720h cấp khoảng 18–21/09 sẽ hết hạn khoảng **18–21/10/2026** nếu certbot chưa từng gia hạn được. Chạy ngay `sudo certbot certificates`. Xem 5.5. |
> | **Gia hạn chứng chỉ thiết bị chưa đòi xác thực người dùng** | 🟠 Cao | Ai lấy được private key thiết bị có thể tự gia hạn vô thời hạn cho tới khi bị thu hồi. Thiết kế MFA qua Authelia đã sẵn sàng — **sẽ triển khai sớm** (mục 7). |
> | **CRL hết hạn sẽ khóa toàn bộ quản trị** | 🟠 Cao | CRL của Device Root (ký offline) **hết hạn 02/10/2027 09:33 UTC** — phải ký lại trước ngày này. CRL intermediate tự làm mới mỗi giờ; `step-ca-device` tắt quá 7 ngày cũng gây khóa. Xem mục 7 và 8. |
> | **Cổng switch nhận tag VLAN 10, DHCP VLAN 10 cấp IP cho thiết bị lạ** | 🟠 Cao | Thí nghiệm 02/10. Xem 4.6 #9. Quản trị viên để xử lý cùng đợt phân đoạn vi mô. |
> | **Đường quản trị không qua mạng (`qm terminal`, `qm guest exec`) chưa dùng được** | 🟡 Trung bình | Cấp chứng chỉ mới và break-glass vào VM 100/102 vẫn dựa vào SSH từ host Proxmox. **Giữ SSH giới hạn nguồn `10.0.10.11`** cho tới khi đường mới chạy được. Xem 4.4 và 7. |
> | Một số chỉnh sửa Proxmox Firewall chưa có xác nhận | 🟡 Trung bình | Không đổi — xem 4.4. |

---

## 1. Tổng quan kiến trúc

Hệ thống mô phỏng dịch vụ cho thuê máy ảo, đồng thời phục vụ sử dụng nội bộ, xây dựng theo **Zero Trust Architecture (ZTA)**.

Nguyên tắc thiết kế cốt lõi:

- **Không sử dụng VPN** — lựa chọn có chủ đích theo mô hình Google BeyondCorp: không tồn tại khái niệm "mạng nội bộ đáng tin cậy".
- **Cổng vào duy nhất là HTTPS** — không publish cổng quản trị (22, 3389, 8006) ra Internet.
- **Tách mặt phẳng ở ba tầng:** vật lý (hypervisor riêng), mạng (VLAN), truy cập (Identity-Aware Proxy).
- **Micro-segmentation hai lớp:** pfSense cho inter-VLAN, Proxmox Firewall cho intra-VLAN.

### 1.1 Phân vùng mạng

| VLAN | Interface pfSense | Tên vùng | Dải IP | Gateway | Chức năng |
|---|---|---|---|---|---|
| — | `em0` | WAN | 192.168.1.0/24 | — | IP: 192.168.1.50 |
| — | `ue0` | LAN | 10.0.1.0/24 | 10.0.1.1 | Interface gốc (lưu lượng không gắn tag). **Không còn rule người dùng** — chỉ còn anti-lockout làm đường break-glass (xem 4.3) |
| 10 | `ue0.10` | MGMT | 10.0.10.0/24 | 10.0.10.1 | Quản trị và xác thực (control plane) |
| 20 | `ue0.20` | SEC | 10.0.20.0/24 | 10.0.20.1 | Giám sát an ninh (Wazuh SIEM) |
| 30 | `ue0.30` | DMZ | 10.0.30.0/24 | 10.0.30.1 | Dịch vụ khách thuê (tenant workload) |
| 40 | `ue0.40` | DB | 10.0.40.0/24 | 10.0.40.1 | Cơ sở dữ liệu |

> `ue0` là interface USB-Ethernet. Xem mục 6.1 — ràng buộc phần cứng bắt buộc.

---

## 2. Thiết bị vật lý

| Thiết bị | Vai trò | Địa chỉ | Ghi chú vận hành |
|---|---|---|---|
| **pfSense Gateway** | Router / Firewall / NIDS | WAN `em0`: 192.168.1.50<br>LAN `ue0`: 10.0.1.1 | Adapter USB-to-RJ45 **bắt buộc chuẩn USB 3.0**. Xem 6.1. |
| **Wazuh Server** | SIEM / Log Manager | 10.0.20.10 | Máy vật lý riêng. Đã giới hạn heap Indexer sau sự cố quá tải. |
| **Authelia** | MFA / Identity Provider | **10.0.10.10** | **Chạy trên Raspberry Pi — thiết bị vật lý độc lập**, không phải VM. |
| **Switch quản lý** | Phân tách VLAN tầng 2 | 10.0.10.2 | Trunk 802.1Q xuống pfSense và Proxmox node. |
| **pve-control** | Hypervisor — control plane | 10.0.10.11:8006 | Node Proxmox VE duy nhất hiện tại. |
| **pve-tenant** | Hypervisor — tenant plane | *(chưa triển khai)* | Kế hoạch: máy vật lý 4GB RAM. Xem Giai đoạn 4. |

> **🆕 Cập nhật mới nhất — 07/10/2026 — Switch quản lý:** ngoài các cổng trunk xuống pfSense và Proxmox, ít nhất một cổng truy cập (cổng 6) đang nhận frame gắn tag VLAN 10 — thiết bị cắm vào có thể tự gắn tag và vào thẳng control plane. Xem 4.6 #9.

### 2.1 Ghi chú về Authelia trên Raspberry Pi

Đây là thiết bị vật lý, cần được quản lý như hạ tầng chứ không phải như VM:

- **Không có snapshot.** Phải backup thủ công thư mục cấu hình và cơ sở dữ liệu người dùng (chứa TOTP secret).
- **Thẻ nhớ SD có tuổi thọ giới hạn.** Ghi log liên tục làm hỏng thẻ. Cần chuyển log sang tmpfs hoặc đẩy thẳng sang Wazuh.
- **Là single point of failure cho toàn bộ xác thực.** Raspberry Pi hỏng = không ai đăng nhập được vào bất kỳ dịch vụ quản trị nào.
- Cần Wazuh agent và đồng bộ NTP nghiêm ngặt (TOTP phụ thuộc thời gian).

> **📌 Cập nhật — 21/09/2026**
>
> - Rule pfSense `10.0.10.10 → any` (cho Authelia đi mọi nơi) **đã bị xóa**. Authelia giờ chỉ còn: ra Internet (rule chung VLAN 10), gửi log Wazuh 1514–1515, và truy vấn DNS tại pfSense (`10.0.10.10 → (self):53`). Authelia là dịch vụ *bị gọi tới*, không cần chủ động mở kết nối xuống DMZ hay CSDL.
> - Cổng đăng nhập được publish tại `auth.tapama.cloud`, có rate limit ở endpoint nhận mật khẩu (xem 5.4).
> - **Backup cấu hình và TOTP secret vẫn chưa thực hiện.** Rủi ro SPOF giữ nguyên mức 🔴.

### 2.2 Lý do tách hai hypervisor

Quyết định thiết kế cần giữ nguyên khi phát triển tiếp:

1. **Ranh giới tin cậy.** Nếu Teleport (nắm SSH CA) nằm chung hypervisor với VM khách thuê, một tenant escape sẽ chạm tới `/var/lib/teleport` trên host và lấy được CA key — từ đó tự cấp chứng chỉ SSH cho mọi node.
2. **Fate sharing.** Node chết = mất đồng thời dịch vụ khách hàng và đường vào quản trị.

**Không gộp hai node thành Proxmox Cluster.** Cluster 2 node không đạt quorum; mất một node khiến node còn lại bị khóa ghi.

---

## 3. Máy ảo trên pve-control

### 3.1 Danh mục đầy đủ

Quy tắc VMID hiện dùng: **100–199** cho VLAN 10, **4xx** cho VLAN 40, **10xx** cho VLAN 30 (tenant).

| VMID | Tên | IP | VLAN | Dịch vụ | Cổng |
|---|---|---|---|---|---|
| 100 | `nginx-prod-01` | 10.0.10.12 | 10 | Nginx Reverse Proxy | 80, 443 |
| 101 | `apache-guacamole-01` | 10.0.10.13 | 10 | Tomcat 9 + guacd 1.5.5 | 8080 |
| 102 | `step-ca-01` | 10.0.10.21 | 10 | step-ca: Server CA (ACME) + Device CA (chứng chỉ thiết bị, CRL) | **9000**, **9001** |
| 103 | `teleport-proxy-01` | 10.0.10.20 | 10 | Teleport Auth + Proxy | 3080 |
| 401 | `mariadb-tenant-01` | 10.0.40.13 | 40 | MariaDB | 3306 |
| 1001 | `Ela-studio-web-host` | 10.0.30.51 | 30 | Tenant web | 80 |
| 1002 | `Flux-web-host` | 10.0.30.52 | 30 | Tenant web | 80 |
| 1005 | `host-CMS-beacon` | 10.0.30.55 | 30 | Tenant web | 80 |
| 1006 | `host-overleaf-opensrc` | 10.0.30.56 | 30 | Tenant web | 80 |
| 9000 | `tpl-debian-12` | — | — | Template dùng chung | — |

**Các tenant VM hiện do chính quản trị viên sử dụng**, chưa có khách thuê bên ngoài.

### 3.2 Cấu hình control plane mới

| VMID | Tên | vCPU / RAM / Disk | onboot |
|---|---|---|---|
| 102 | `step-ca-01` | 1 / 1GB / 10GB | **Yes** *(đổi 02/10/2026)* |
| 103 | `teleport-proxy-01` | 2 / 4GB / 40GB | Yes |

**`step-ca-01` tự khởi động cùng Proxmox** *(đã sửa — 07/10/2026)*. Thiết kế ban đầu đặt `No` để giảm thời gian phơi nhiễm của intermediate key, nhưng không còn phù hợp: certbot gia hạn chứng chỉ server qua ACME, và Nginx kéo CRL thiết bị mỗi giờ từ VM này — VM 102 tắt quá 7 ngày là mọi thiết bị quản trị bị từ chối (mục 7).

**`teleport-proxy-01` chạy cả Auth Service lẫn Proxy Service** (single-node, backend SQLite). Nếu tách role về sau, cần đổi tên cho khỏi hiểu nhầm.

> **📌 Cập nhật — 21/09/2026 — Xung đột `onboot = No` với ACME**
>
> Lý do "chỉ bật khi cần cấp hoặc thu hồi" được đưa ra khi dự kiến cấp chứng chỉ thủ công. Thực tế triển khai dùng **ACME tự gia hạn**: certbot trên Nginx gọi step-ca định kỳ. Nếu VM 102 tắt, việc gia hạn thất bại **âm thầm** và chứng chỉ hết hạn cùng lúc trên mọi site.
>
> Phải chọn một trong hai:
> - Đặt `onboot = Yes` cho VM 102 (khuyến nghị, phù hợp chứng chỉ ngắn hạn), hoặc
> - Giữ `onboot = No` và bảo đảm quy trình bật VM 102 trước hạn gia hạn — không phù hợp khi siết thời hạn chứng chỉ xuống 24h.
>
> Hiện VM 102 **đang chạy** và dịch vụ `step-ca` được `systemctl enable`, nhưng tùy chọn `onboot` trên Proxmox chưa được xác nhận đã đổi.

> **🆕 Cập nhật mới nhất — 07/10/2026 — Hai dịch vụ step-ca trên VM 102**
>
> ✅ `onboot = Yes` (02/10/2026). VM 102 nay chạy **hai tiến trình step-ca độc lập** — mỗi instance chỉ ký bằng một intermediate, nên không thể dùng instance cũ để cấp chứng chỉ thiết bị:
>
> | Dịch vụ | `STEPPATH` | Cổng | Ký bằng | Chain lên (offline) | Ai được gọi tới (Proxmox FW) |
> |---|---|---|---|---|---|
> | `step-ca.service` | `/etc/step-ca` | 9000 | `Tapama Intermediate CA` | `Tapama Root CA` | Nginx, Teleport |
> | `step-ca-device.service` | `/etc/step-ca-device` | 9001 | `Tapama Device Intermediate CA` | `Tapama Device Root CA` | Nginx (lấy CRL, chuyển tiếp `/renew`) |
>
> Dùng chung: VM, gói `step-ca`/`step-cli`, user `step`, mẫu unit systemd. **Đánh đổi được chấp nhận:** chiếm được VM 102 là có cả hai intermediate key; vì hai root vẫn offline, khôi phục bằng cách thu hồi và ký lại hai intermediate. Muốn cách ly hơn, chuyển `step-ca-device` sang VM riêng — mọi lệnh giữ nguyên, chỉ đổi IP.

### 3.3 Template Debian cloud-init (VMID 9000)

Base image: `debian-12-genericcloud-amd64.qcow2` — bản `genericcloud` đã lược driver phần cứng vật lý, ~250MB.

| Tùy chọn | Lý do |
|---|---|
| `--vga serial0` + `--serial0 socket` | Console text thay vì đồ họa — noVNC hiển thị đúng, giảm lỗi font |
| `discard=on,ssd=1` | Cho phép TRIM, giữ dung lượng thực trên LVM-thin không phình |
| `--agent enabled=1,fstrim_cloned_disks=1` | qemu-guest-agent phục vụ snapshot nhất quán |

> Image gốc chỉ 2GB disk — **bắt buộc `qm resize` sau khi clone**. qemu-guest-agent **phải cài thủ công** trong OS.

### 3.4 Chuẩn cấu hình bắt buộc cho VM mới

```bash
sudo apt update && sudo apt upgrade -y
sudo apt install -y qemu-guest-agent curl gnupg
sudo systemctl enable --now qemu-guest-agent
sudo timedatectl set-timezone Asia/Ho_Chi_Minh
```

**Đồng bộ thời gian là bắt buộc.** Chứng chỉ TLS, TOTP của Authelia, và chứng chỉ ngắn hạn của Teleport đều hỏng khi lệch giờ. Xác minh: `timedatectl status` → `System clock synchronized: yes`.

Cài Wazuh agent lên mọi máy control plane.

> **🆕 Cập nhật mới nhất — 07/10/2026 — Điều kiện cho đường quản trị không qua mạng**
>
> Hai tùy chọn `--serial0 socket` và `--agent enabled=1` của template, cùng gói `qemu-guest-agent` cài trong OS, là điều kiện để dùng `qm terminal` và `qm guest exec` từ shell vật lý của host Proxmox (mục 7). Kiểm trên từng VM control plane — trước hết là VM 100 và VM 102:
>
> ```bash
> qm config <vmid> | grep -E 'serial|vga|agent'   # can co: serial0: socket ; agent: 1 (hoac enabled=1)
> qm guest cmd <vmid> ping                        # khong bao loi = agent dang chay
> ```
>
> VM tạo không từ template 9000 có thể thiếu `serial0` hoặc chưa cài agent.

---

## 4. Chính sách tường lửa

### 4.1 Nguyên tắc phân tầng — đọc kỹ trước khi sửa

Hệ thống dùng **hai lớp firewall độc lập, xử lý hai loại lưu lượng khác nhau**:

| Lớp | Xử lý | Ví dụ |
|---|---|---|
| **pfSense** | Lưu lượng **liên VLAN** và WAN ↔ nội bộ | 10.0.10.13 → 10.0.30.51 |
| **Proxmox Firewall** | Lưu lượng **trong cùng VLAN** | 10.0.10.12 → 10.0.10.20 |

**Lý do:** hai máy cùng subnet giao tiếp qua switch ở tầng 2; gói tin không đi qua gateway nên pfSense không bao giờ thấy.

> Đặt rule sai lớp tạo ra rule **không bao giờ khớp** — hệ thống trông như có kiểm soát nhưng thực tế không có.

**pfSense là stateful firewall.** Chỉ cần rule cho **chiều khởi tạo**; lưu lượng phản hồi được tự động cho phép. Đây là điểm mấu chốt của vấn đề #1 ở mục 4.6.

### 4.2 NAT / Port Forward (WAN)

| Protocol | Cổng ngoài | Đích | Mô tả |
|---|---|---|---|
| TCP | 80 | 10.0.10.12:80 | `Chuyen_huong_Web_vao_Nginx` |
| TCP | 443 | 10.0.10.12:443 | `Chuyen_huong_Web_vao_Nginx` |

Chính sách ingress: **Default Deny**. Chỉ hai cổng trên được mở.

> Cổng 80 được giữ có chủ đích để chuyển hướng HTTP → HTTPS cho người dùng Internet — xem vấn đề #3 mục 4.6. *(đã hiệu chỉnh 21/09/2026)*

### 4.3 pfSense — Rule theo interface

> *Đã viết lại toàn bộ theo `config-pfSense_home_arpa-20260918101049.xml` — 21/09/2026.* Số thứ tự là thứ tự xuất hiện trong file cấu hình, **không trùng** với đánh số của bản 2.0. Khi trao đổi, nên gọi rule theo mô tả thay vì theo số.

> **🆕 Cập nhật mới nhất — 07/10/2026:** đối chiếu với `config-pfSense.home.arpa-20260925072618.xml` — 29 rule khớp bảng dưới, cùng thứ tự. Lần sửa cuối là 19/09: hai rule Nginx → tenant (`10.0.30.52`, `10.0.30.55`) được lưu lại; mô tả rule của `10.0.30.55` nay là `Allow nginx transfer CMS web` (ghi chú ở 4.6 #5 đã đóng). Đợt Device CA/mTLS **không** cần thêm rule pfSense nào — mọi luồng mới đều nằm trong VLAN 10, thuộc lớp Proxmox Firewall.

#### WAN — rule gắn với NAT

| # | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|
| 1 | tcp | any | 10.0.10.12:80 | NAT `Chuyen_huong_Web_vao_Nginx` |
| 2 | tcp | any | 10.0.10.12:443 | NAT `Chuyen_huong_Web_vao_Nginx` |

#### LAN (`ue0`, untagged)

**Không có rule người dùng.** Hai rule mặc định "Default allow LAN to any" (IPv4, IPv6) đã bị xóa ngày 18/09 — xem 4.6 #6. Chỉ còn **anti-lockout rule** tự động của pfSense (config không có thẻ `<noantilockout>`), cho phép host trong `10.0.1.0/24` truy cập WebGUI và SSH của pfSense. SSH của pfSense đang bật. DHCP trên LAN cấp dải `10.0.1.100–200`.

> Đây là **đường break-glass từ xa duy nhất** vào pfSense khi Nginx hỏng: gắn một NIC **không VLAN tag** vào một VM trên Proxmox → nhận IP `10.0.1.x` → `ssh admin@10.0.1.1`. Không được bật `noantilockout`.

#### VLAN 10 (`opt1`) — MGMT

| # | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|
| 3 | tcp | 10.0.10.12 | 10.0.30.51:80 | Nginx → tenant Ela |
| 4 | tcp | 10.0.10.12 | 10.0.30.52:80 | Nginx → tenant Flux |
| 5 | tcp | 10.0.10.12 | 10.0.30.56:80 | Nginx → tenant Overleaf |
| 6 | tcp | 10.0.10.12 | 10.0.30.55:80 | Nginx → host-CMS-beacon *(mới, 18/09)* |
| 7 | tcp | 10.0.10.13 | VLAN30:22 | Guacamole → DMZ (SSH) |
| 8 | tcp/udp | 10.0.10.13 | VLAN30:3389 | Guacamole → DMZ (RDP) |
| 9 | tcp | 10.0.10.13 | 10.0.40.13:3306 | Guacamole → MariaDB |
| 10 | tcp | VLAN10 | 10.0.20.10:1514-1515 | Wazuh agent |
| 11 | tcp | 10.0.10.12 | pfSense(self):443 | Nginx → pfSense WebGUI |
| 12 | tcp/udp | 10.0.10.21 | pfSense(self):53 | step-ca → DNS *(mới)* |
| 13 | tcp/udp | 10.0.10.20 | pfSense(self):53 | Teleport → DNS *(mới)* |
| 14 | tcp/udp | 10.0.10.12 | pfSense(self):53 | Nginx → DNS *(mới)* |
| 15 | tcp/udp | 10.0.10.11 | pfSense(self):53 | Proxmox → DNS *(mới)* |
| 16 | tcp/udp | 10.0.10.10 | pfSense(self):53 | Authelia → DNS *(mới)* |
| 17 | tcp/udp | 10.0.10.13 | pfSense(self):53 | Guacamole → DNS *(mới)* |
| 18 | tcp | 10.0.10.12 | 10.0.20.10:443 | Nginx → Wazuh Dashboard |
| 19 | any | VLAN10 | **NOT** RFC1918 | Ra Internet |

Rule `10.0.10.10 → any` ("allow vlan10 access all") của bản 2.0 **đã bị xóa** — xem 4.6 #7.

#### VLAN 20 (`opt2`) — SEC

| # | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|
| 20 | any | VLAN20 | **NOT** RFC1918 | Ra Internet |

#### VLAN 30 (`opt3`) — DMZ

| # | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|
| 21 | tcp/udp | VLAN30 | 10.0.20.10:1514-1515 | Wazuh agent |
| 22 | any | VLAN30 | **NOT** RFC1918 | Ra Internet |
| 23 | tcp/udp | 10.0.30.51 | pfSense(self):53 | Ela → DNS *(mới)* |
| 24 | tcp/udp | 10.0.30.55 | pfSense(self):53 | CMS → DNS *(mới)* |
| 25 | tcp/udp | 10.0.30.52 | pfSense(self):53 | Flux → DNS *(mới)* |
| 26 | tcp/udp | 10.0.30.56 | pfSense(self):53 | Overleaf → DNS *(mới)* |

Đã xóa so với bản 2.0: hai rule chiều ngược VLAN30 → `10.0.10.13:22/3389` (4.6 #1) và rule `VLAN30 → VLAN40:3306` (4.6 #8).

#### VLAN 40 (`opt4`) — DB

| # | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|
| 27 | tcp/udp | VLAN40 | 10.0.20.10:1514-1515 | Wazuh agent |
| 28 | any | VLAN40 | **NOT** RFC1918 | Ra Internet — **DISABLED** (4.6 #2) |
| 29 | tcp/udp | 10.0.40.13 | pfSense(self):53 | MariaDB → DNS *(mới)* |

> **📌 Cập nhật — 21/09/2026 — Nguyên tắc DNS theo từng host**
>
> Quyền truy vấn DNS tại pfSense được cấp **theo từng host có mô tả riêng**, không mở cả subnet. Khi thêm VM mới, phải thêm một rule `<IP> → (self):53` tương ứng, nếu không VM đó không phân giải được tên miền nội bộ. Không có rule ICMP tới pfSense, nên `ping 10.0.10.1` thất bại **cả khi hệ thống khỏe** — không dùng ping để chẩn đoán gateway.

#### Alias

| Tên | Giá trị |
|---|---|
| `RFC1918` | `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16` |

> Các rule "ra Internet" dùng cờ **negate** trên destination (`NOT RFC1918`), nghĩa là chỉ cho phép đi ra địa chỉ public. Cách viết này đúng và nên giữ.

### 4.4 Proxmox Firewall — Intra-VLAN

Cấu trúc ba cấp: **Datacenter → Node → VM**. Rule đặt ở cấp VM để chính sách đi theo workload khi migrate.

> ⚠️ Bật firewall cấp Datacenter đặt input policy mặc định là DROP. Chưa có rule cho phép → **mất giao diện web Proxmox**. Luôn tạo rule cấp VM trước.

Cấu hình hiện tại *(đã cập nhật theo danh sách rule quản trị viên cung cấp — 21/09/2026; bổ sung rule Device CA — 10/2026)*:

| Đối tượng | Policy IN / OUT | Rules |
|---|---|---|
| **Node pve-control** | DROP / ACCEPT | `IN ACCEPT -source 10.0.10.12 -p tcp -dport 8006` |
| **VMID 100** nginx-prod-01 | DROP / ACCEPT | `IN ACCEPT -source 10.0.10.21 -p tcp -dport 80 # step-ca ACME HTTP-01 challenge - NO DELETE`<br>`IN ACCEPT -p tcp -dport 22` ⚠️<br>`IN HTTP(ACCEPT)`<br>`IN HTTPS(ACCEPT)` |
| **VMID 101** apache-guacamole-01 | DROP / ACCEPT | `IN ACCEPT -source 10.0.10.12 -p tcp -dport 8080` |
| **VMID 102** step-ca-01 | *(mặc định DROP)* / — | `IN ACCEPT -source 10.0.10.12 -p tcp -dport 9000 # Nginx -> step-ca`<br>`IN ACCEPT -source 10.0.10.20 -p tcp -dport 9000 # Teleport -> step-ca (ACME)`<br>`IN ACCEPT -source 10.0.10.11 -p tcp -dport 22`<br>`IN ACCEPT -source 10.0.10.12 -p tcp -dport 9001` *(mới, 10/2026 — Nginx lấy CRL thiết bị và chuyển tiếp `/renew`)* |
| **VMID 103** teleport-proxy-01 | *(mặc định DROP)* / — | `IN ACCEPT -source 10.0.10.11 -p tcp -dport 22`<br>`IN ACCEPT -source 10.0.10.12 -p tcp -dport 3080 # Nginx -> Teleport Proxy` |
| **VMID 401** mariadb-tenant-01 | DROP / ACCEPT | `IN ACCEPT -source 10.0.10.13 -p tcp -dport 3306` |
| **VMID 1001, 1002, 1005, 1006** tenant | DROP / ACCEPT *(hai block chỉ khai `enable: 1`)* | `IN ACCEPT -source 10.0.10.12 -p tcp -dport 80`<br>`IN ACCEPT -source 10.0.10.12 -p tcp -dport 443`<br>`IN ACCEPT -source 10.0.10.13 -p tcp -dport 22` |

**Giải thích các rule đáng chú ý:**

- **VMID 100 mở HTTP/HTTPS cho mọi nguồn là đúng và bắt buộc** — Nginx phải nhận lưu lượng Internet đã qua NAT. Không được siết thành `-source 10.0.10.12` (đó chính là IP của nó).
- **Rule `10.0.10.21 → 80` trên VMID 100 thừa về kỹ thuật** (macro `HTTP` đã phủ), nhưng được giữ làm *tài liệu sống*: khi ai đó siết macro `HTTP` sau này, ACME HTTP-01 vẫn không bị cắt. ACME có kết nối **hai chiều**: Nginx → step-ca:9000 để xin cert, và step-ca → Nginx:80 để xác thực token.
- **step-ca nghe cổng 9000** (mặc định của công cụ), không phải 443 như bản 2.0 dự kiến.
- **MariaDB (VMID 401) chỉ mở 3306 cho Guacamole.** Instance này lưu cấu hình kết nối, tài khoản và RBAC của Guacamole — tức là CSDL của **control plane**. Lớp Proxmox Firewall này đã chặn tenant chạm tới nó ngay cả khi pfSense còn rule `VLAN30 → VLAN40:3306` — minh chứng thực tế cho giá trị của micro-segmentation hai lớp.

#### Cần xác nhận

| Mục | Chi tiết |
|---|---|
| ⚠️ SSH trên VMID 100 mở cho mọi nguồn | `IN ACCEPT -p tcp -dport 22` thiếu `-source`. Mọi block khác đều giới hạn SSH theo nguồn. Nginx nắm private key TLS của mọi site — cần đổi thành `-source 10.0.10.11`. **Chưa có xác nhận đã sửa.** *(Đã đóng 29/11/2026 — xem `do-luong/do-luong.md` mục 6.2.)* |
| Ký tự `\|` thừa ở đầu một dòng SSH của một block tenant | Proxmox không đọc được dòng đó. Chưa có xác nhận đã sửa. |
| Hai block tenant không khai `policy_in` | Mặc định Proxmox là DROP nên hành vi đúng, nhưng nên ghi tường minh. |
| Một block `policy_in: DROP` không có rule nào | Chưa xác định thuộc VM nào. |

> **🆕 Cập nhật mới nhất — 07/10/2026**
>
> - **SSH vào VM 100 — chưa bỏ được, nhưng phải giới hạn nguồn.** Runbook đề xuất bỏ hẳn cổng 22 và quản trị Nginx qua `qm terminal` / `qm guest exec`. Hai công cụ này chưa dùng được (mục 7), nên SSH từ host Proxmox đang là **đường break-glass duy nhất vào Nginx** khi mTLS hỏng. Vì vậy: giữ rule nhưng đổi thành `-source 10.0.10.11`; chỉ bỏ cổng 22 sau khi đã chạy thử thành công `qm terminal 100` hoặc `qm guest exec 100`.
> - **VM 102:** cổng 22 từ `10.0.10.11` hiện được dùng để chuyển CSR và chứng chỉ khi cấp mới cho thiết bị (mục 7). Khi chuyển sang guest agent có thể bỏ rule này — VM 102 khi đó không còn cổng quản trị nào mở vào.
> - **Proxmox Firewall có lọc lưu lượng cùng VLAN — đối với VM.** Firewall áp tại cổng tap của từng VM trên bridge, nên chặn được cả máy cùng VLAN 10. Điều nó **không** làm được là bảo vệ các máy **vật lý** trong VLAN 10 (Authelia, host Proxmox, switch). Thí nghiệm 02/10 (4.6 #9) SSH được vào máy trong VLAN 10 — nhiều khả năng do rule SSH thiếu `-source` của VM 100, không phải do firewall bất lực.
>
> ⚠️ **Cần xác nhận** bằng các lệnh sau, chạy từ một máy trong VLAN 10 khác `10.0.10.11`:
>
> ```bash
> nc -zv -w 3 10.0.10.21 22     # VM 102: phai TIMEOUT
> nc -zv -w 3 10.0.10.13 8080   # VM 101: phai TIMEOUT
> nc -zv -w 3 10.0.10.11 22     # host Proxmox: THANH CONG nghia la chua khai ipset "management"
> ```
>
> Hai lệnh đầu thành công → firewall chưa bật đủ ba cấp (Datacenter, VM, cờ `firewall=1` trên NIC). Lệnh thứ ba kiểm một giả định chưa xác minh: Proxmox mặc định cho cả subnet quản trị vào SSH/8006 của host khi chưa khai ipset `management`.

#### Ghi chú về `policy_out: ACCEPT`

Toàn bộ VM đang cho phép mọi lưu lượng đi ra ở tầng Proxmox. Chấp nhận được vì pfSense đã kiểm soát chiều egress liên VLAN. Tuy nhiên với VM tenant, siết `policy_out` ở tầng Proxmox sẽ tạo lớp phòng thủ thứ hai — cân nhắc khi có khách thuê thật.

### 4.5 Giám sát NIDS (Snort)

| Interface | Mô tả | IPS mode | Block offenders |
|---|---|---|---|
| `wan` | WAN_Monitor | legacy | **off** |
| `opt3` (VLAN30) | DMZ_VLAN30_Monitor | legacy | **off** |

Rule set đang bật: Snort Community, Emerging Threats, Feodo Botnet C2. Tự cập nhật mỗi 12 giờ lúc 00:58.

**Hai điểm cần lưu ý:**

- `blockoffenders = off` nghĩa là Snort đang chạy ở chế độ **phát hiện (IDS), không chặn (IPS)**. Đây là lựa chọn hợp lý cho môi trường thực nghiệm — tránh false positive làm gián đoạn dịch vụ — nhưng cần nêu rõ trong báo cáo để không bị hiểu là IPS.
- **VLAN 10 không được giám sát.** Control plane hiện là vùng nhạy cảm nhất nhưng không có NIDS. Cân nhắc bật Snort trên `opt1`, đặc biệt sau khi triển khai Teleport.

### 4.6 Sai lệch phát hiện — Chi tiết và cách xử lý

#### 🔴 #1 — VLAN 30 khởi tạo kết nối ngược vào VLAN 10

**Rule liên quan:** pfSense #16, #17 (`opt3` → `10.0.10.13:22`, `:3389`)

Tài liệu thiết kế ban đầu nêu: *"VLAN 30 bị chặn quyền truy cập ngược về VLAN 10 và 20"*. Nhưng hai rule này cho phép **bất kỳ máy nào trong DMZ** mở kết nối SSH và RDP vào máy Guacamole.

**Vì sao đây là lỗ hổng thật:** một tenant VM bị chiếm có thể SSH thẳng vào `apache-guacamole-01` — máy nắm cấu hình kết nối của toàn bộ tenant khác và có quyền truy cập ngược lên VLAN 10. Đây đúng là kịch bản lateral movement mà kiến trúc được thiết kế để ngăn.

**Vì sao hai rule này không cần thiết:** pfSense là stateful firewall. Rule #8 và #9 (Guacamole → DMZ) đã cho phép chiều khởi tạo; lưu lượng phản hồi được tự động chấp nhận. Hai rule chiều ngược không phục vụ chức năng nào.

**Xử lý:** xóa rule #16 và #17. Sau khi xóa, kiểm chứng bằng cách mở một phiên SSH tới tenant VM qua Guacamole — phải hoạt động bình thường.

> **📌 Cập nhật — 21/09/2026:** ✅ Đã xóa ngày 18/09. Chiều Guacamole → DMZ vẫn hoạt động, xác nhận đúng cơ chế stateful.

#### 🟠 #2 — VLAN 40 ra Internet

**Rule liên quan:** pfSense #22 (`opt4` → NOT RFC1918)

Tài liệu nêu VLAN 40 *"hoàn toàn cách ly với Internet"*. Rule hiện tại cho phép ngược lại.

**Rủi ro:** CSDL bị khai thác có thể exfiltrate dữ liệu trực tiếp ra ngoài, hoặc tải payload giai đoạn hai.

**Xử lý:** máy CSDL vẫn cần cập nhật gói. Hai lựa chọn:
- Giới hạn đích còn máy chủ repo Debian (cổng 80, 443) thay vì `any`
- Dựng local mirror trong VLAN 10 và đóng hẳn đường ra Internet của VLAN 40

Lựa chọn thứ hai chặt hơn và đáng làm khi có khách thuê thật.

> **📌 Cập nhật — 21/09/2026:** ✅ Rule đã được **vô hiệu hóa** (disabled, chưa xóa) ngày 18/09. Hệ quả: VLAN 40 hiện không cập nhật gói được. Khi cần cập nhật, bật tạm rule rồi tắt lại, hoặc triển khai local mirror.

#### 🟡 #3 — Cổng 80 mở ra WAN

Tài liệu nêu *"dịch vụ duy nhất được phép tiếp nhận kết nối là HTTPS (443/TCP)"*, nhưng NAT đang forward cả cổng 80.

**Đánh giá:** không nghiêm trọng nếu Nginx redirect toàn bộ 80 → 443. Nhưng cần thống nhất giữa tài liệu và thực tế.

> **📌 Cập nhật — 21/09/2026 — Hiệu chỉnh và kết luận**
>
> Bản 2.0 cho rằng ACME HTTP-01 cần cổng 80 mở ra WAN. **Điều đó không đúng với CA nội bộ:** challenge đi từ step-ca (`10.0.10.21`) tới Nginx (`10.0.10.12`) **trong nội bộ VLAN 10**, không qua WAN.
>
> Kết luận: **giữ cổng 80 trên WAN có chủ đích**, với lý do duy nhất là chuyển hướng người dùng Internet gõ `http://` sang HTTPS. Mọi request cổng 80 đều bị `00-default-redirect.conf` trả 301, trừ đường dẫn `/.well-known/acme-challenge/`. Nguyên tắc "cổng vào duy nhất là HTTPS" được hiểu là: **cổng duy nhất phục vụ nội dung** là 443.

#### 🟠 #4 — Thiếu Proxmox Firewall cho 4 VM

Xem bảng ở mục 4.4. VMID 102 và 103 là control plane nên cần ưu tiên.

> **📌 Cập nhật — 21/09/2026:** ✅ Đã bổ sung cho cả 4 VM ngày 18/09. Còn một số điểm cần xác nhận — xem 4.4 "Cần xác nhận".

#### 🔵 #5 — Thiếu rule Nginx → 10.0.30.55

`host-CMS-beacon` (VMID 1005) có trong danh mục VM nhưng không có rule pfSense tương ứng như .51, .52, .56. Nếu máy này cần publish qua Nginx, bổ sung:

```
pass tcp from 10.0.10.12 to 10.0.30.55 port 80
```

Nếu không dùng, nên tắt VM hoặc ghi chú rõ trạng thái.

> **📌 Cập nhật — 21/09/2026:** ✅ Đã thêm rule ngày 18/09 (rule #6 mục 4.3). Proxmox Firewall của VM 1005 cũng đã có. Lưu ý: rule này mang mô tả "Allow nginx transfer tapama overleaf web" — sao chép từ rule của Overleaf, nên sửa lại mô tả cho đúng máy.

> **📌 Cập nhật — 21/09/2026 — Phát hiện bổ sung trong quá trình rà soát**

#### 🟠 #6 — Rule "Default allow LAN to any" còn bật *(đã xử lý 18/09)*

Toàn bộ VLAN là subinterface tagged trên `ue0`; lưu lượng **không gắn tag** trên cùng interface rơi vào LAN `10.0.1.0/24`. Rule mặc định này cho LAN đi tới **mọi VLAN và Internet không giới hạn** — đường vòng qua toàn bộ micro-segmentation. Chỉ cần một thiết bị cắm vào cổng không gắn tag là có quyền đi khắp nơi.

**Xử lý:** xóa cả hai rule (IPv4, IPv6). Đường quản trị qua LAN vẫn còn nhờ anti-lockout (mục 4.3).

#### 🟠 #7 — Authelia được đi mọi nơi (`10.0.10.10 → any`) *(đã xử lý 18/09)*

Trái nguyên tắc least-privilege trên chính thành phần nắm danh tính của hệ thống. Authelia không cần khởi tạo kết nối xuống DMZ hay CSDL.

**Xử lý:** xóa rule. Authelia giữ quyền ra Internet, gửi log Wazuh và dùng DNS qua các rule riêng.

#### 🟡 #8 — Toàn bộ VLAN 30 truy vấn được 3306 xuống VLAN 40 *(đã xử lý 18/09)*

`10.0.40.13` vừa là CSDL của Guacamole (control plane), vừa nằm trong tầm với của mọi tenant qua rule `VLAN30 → VLAN40:3306` — hai mặt phẳng gặp nhau ở tầng CSDL.

**Xử lý:** xóa rule. Proxmox Firewall trên VMID 401 cũng chỉ mở 3306 cho Guacamole, nên hai lớp đã nhất quán.

> ⚠️ **Cần xác nhận:** nếu site tenant nào dùng MariaDB tập trung, chúng đã mất kết nối CSDL. Kiểm tra từ tenant: `nc -zv -w 3 10.0.40.13 3306`. Nếu thật sự cần, thêm lại rule **theo từng host**, không theo subnet. Về lâu dài, CSDL tenant nên tách instance khỏi CSDL của Guacamole.

> **🆕 Cập nhật mới nhất — 07/10/2026 — Phát hiện từ thí nghiệm 02/10 và rà soát config 25/09**
>
> Nguồn: thí nghiệm của quản trị viên ngày 02/10 (#9) và file `config-pfSense.home.arpa-20260925072618.xml` (#10–#16).

#### 🟠 #9 — Cổng switch nhận tag VLAN 10, DHCP VLAN 10 cấp IP cho thiết bị lạ *(chưa xử lý)*

**Bằng chứng:** ngày 02/10, laptop cắm vào cổng 6 của switch, tự tạo interface gắn tag VLAN 10 (`ip link add link <nic> name <nic>.10 type vlan id 10`), chạy `dhcpcd` và **nhận được IP trong `10.0.10.0/24`**, sau đó SSH được tới máy trong VLAN 10.

**Vì sao nghiêm trọng:** ai tiếp cận được một cổng switch là có chỗ đứng trong control plane — ngược với nguyên tắc BeyondCorp coi mạng trong tòa nhà như mạng bên ngoài ("unprivileged network"). pfSense không thấy lưu lượng cùng VLAN; Proxmox Firewall chỉ che VM; Authelia, host Proxmox và switch không được lớp nào che.

**Xử lý đề xuất** *(quản trị viên để xử lý cùng đợt phân đoạn vi mô)*:

1. Trên switch: giới hạn VLAN thành viên theo từng cổng — chỉ cổng trunk xuống pfSense/Proxmox mang tag 10/20/30/40; cổng truy cập để untagged ở một VLAN xác định, hoặc một VLAN không được định tuyến.
2. Tắt DHCP trên VLAN 10 — máy chủ dùng IP tĩnh (#10).
3. Về lâu dài: 802.1X + RADIUS gán VLAN theo danh tính thiết bị — cách Google xử lý mạng trong tòa nhà.

#### 🟡 #10 — DHCP bật trên cả 4 VLAN, cấp kèm DNS công cộng

**Bằng chứng:** `<dhcpd>` có `<enable>` cho `opt1`–`opt4` (dải `.100–.200`); `dnsserver` gồm gateway rồi `1.1.1.1`, `8.8.8.8`.

**Đánh giá:** VM dùng IP tĩnh nên DHCP chủ yếu phục vụ thiết bị lạ (#9). DNS công cộng làm DNS phụ có thể khiến tên nội bộ phân giải chập chờn ở máy nhận DHCP.

**Xử lý:** tắt DHCP ở VLAN không cần; nếu giữ, bỏ DNS công cộng khỏi danh sách cấp phát.

#### 🟡 #11 — File backup config pfSense không mã hóa

**Bằng chứng:** file 25/09 là XML thô, chứa private key WebGUI (`<prv>`), bcrypt hash của `admin` và SSH host key (`<sshdata>`). File đang được lưu trong kho tài liệu dự án.

**Đánh giá:** key WebGUI thuộc chứng chỉ tự ký mà Nginx không kiểm (`proxy_ssl_verify off`) nên tác động thấp; điểm cần lo là bcrypt hash nếu mật khẩu yếu.

**Xử lý:** bật tùy chọn mã hóa khi backup (Diagnostics → Backup & Restore); hạn chế nơi lưu bản thô; bảo đảm mật khẩu `admin` đủ mạnh.

#### 🔵 #12 — Một tài khoản `admin` dùng chung

**Bằng chứng:** config chỉ có một `<user>`; lịch sử sửa ghi `admin@10.0.10.12[<IP public>]` từ nhiều IP khác nhau. Nhiều IP cũng có thể là một người đổi mạng — chưa đủ để kết luận nhiều người dùng chung.

**Xử lý:** mỗi quản trị viên một tài khoản pfSense để truy vết thay đổi theo người.

#### 🔵 #13 — Host Override chưa có trong tài liệu

`tenant1.tapama.cloud` và `anything.tapama.cloud` → `10.0.10.12` có trong config nhưng không có trong mục 4.8. `anything` có thể là tàn dư của lần thử wildcard (6.6). Xóa, hoặc ghi vào tài liệu.

#### 🔵 #14 — VLAN 20 không có rule DNS tới pfSense

`opt2` chỉ có rule "NOT RFC1918", loại cả IP của pfSense → Wazuh không phân giải được `*.tapama.cloud`. Chỉ cần xử lý khi cho Wazuh kiểm tra hạn chứng chỉ theo tên.

#### ❓ #15 — Serial console pfSense có thể đang bật

Config có thẻ `<enableserial></enableserial>`; theo cách pfSense lưu checkbox, thẻ có mặt nghĩa là **bật** — mâu thuẫn với mục 8 ("serial console đang tắt"). ⚠️ **Cần xác nhận** tại System → Advanced → Admin Access. Nếu đúng là bật, đây là thêm một đường break-glass vật lý vào pfSense.

#### 🔵 #16 — Unbound chạy forwarding mode

Thẻ `<forwarding>` có mặt: Unbound chuyển truy vấn ra ngoài lên `8.8.8.8`, `1.1.1.1` thay vì tự phân giải từ root. Không phải lỗi — ghi nhận để mục 4.8 mô tả đúng.

### 4.7 Quy trình kiểm chứng rule

| Kết quả `nc -zv -w 3 <ip> <port>` | Ý nghĩa |
|---|---|
| `Connection refused` | Gói tin **tới được máy**, không ai lắng nghe cổng đó. Firewall cho qua, chỉ thiếu dịch vụ. |
| `Timeout` / `No route to host` | Gói tin **bị chặn hoặc rơi**. Firewall đang chặn. |

Test khi dịch vụ chưa cài — mở listener tạm trên máy đích:

```bash
sudo python3 -m http.server 3080 --bind 0.0.0.0
```

Từ 10.0.10.12 → phải **thành công**. Từ 10.0.10.21 → phải **thất bại**.


### 4.8 DNS nội bộ (Unbound trên pfSense)

> **📌 Cập nhật — 21/09/2026** *(mục mới)*

pfSense chạy DNS Resolver (Unbound), nghe trên gateway của mọi VLAN và `127.0.0.1`. Các VM trỏ DNS về gateway VLAN của mình; quyền truy vấn được cấp theo từng host (mục 4.3).

**Cấu hình hiện tại: chỉ dùng Host Override, không dùng Custom Options, không có wildcard.**

| Tên | Trỏ về |
|---|---|
| `proxmox`, `wazuh`, `pfsense`, `portal`, `auth`, `overleaf`, `flux`, `ela`, `test` `.tapama.cloud` | 10.0.10.12 (Nginx) |
| `ca.tapama.cloud` | 10.0.10.21 (step-ca) |

> **🆕 Cập nhật mới nhất — 07/10/2026**
>
> - Thêm Host Override **`devca.tapama.cloud` → 10.0.10.12** (Nginx) — endpoint gia hạn chứng chỉ thiết bị (mục 5.1, 7). Từ Internet, `devca` phải phân giải về IP công cộng của hệ thống như các site khác để laptop gia hạn được khi ở ngoài.
> - `step-ca-device` (`:9001`) **không có tên DNS**: Nginx gọi thẳng `https://10.0.10.21:9001`.
> - Config 25/09 còn hai tên chưa được ghi ở đây: `tenant1`, `anything` (4.6 #13).
> - Unbound đang ở **forwarding mode** lên `8.8.8.8`, `1.1.1.1` (4.6 #16).

**Hệ quả vận hành:** mỗi subdomain mới **bắt buộc** thêm Host Override trước khi cấu hình Nginx và trước khi xin chứng chỉ — step-ca chỉ xác thực được tên phân giải ra IP nội bộ. Kiểm tra nhanh: `getent hosts <ten>.tapama.cloud` trên Nginx, hoặc `host <ten>.tapama.cloud 127.0.0.1` trên pfSense.

**Không phân giải qua DNS công cộng.** Nếu tên nội bộ trỏ ra IP public, challenge ACME phải đi vòng qua WAN (hairpin NAT) — pfSense đang tắt NAT reflection nên sẽ timeout.

**Bài học khi cấu hình Unbound — xem 6.6.** Không trộn `local-zone ... redirect` trong Custom Options với Host Override trên GUI.

Cấu hình WebGUI pfSense liên quan đến proxy (từ file config):

| Thiết lập | Giá trị | Ý nghĩa |
|---|---|---|
| `althostnames` | `pfsense.tapama.cloud` | Tên được chấp nhận trong Host header |
| DNS Rebind Check | **Bật** | Từ chối Host header không nằm trong danh sách — xem 6.8 |
| HTTP_REFERER check | Tắt | |
| `max_procs` | 2 | Chỉ 2 PHP worker — dễ cạn khi request treo, xem 6.7 |
| Chứng chỉ WebGUI | Tự ký `GUI default`, hạn 16/03/2027 | SAN chỉ có hostname mặc định của pfSense |

---

## 5. Định tuyến ứng dụng (Nginx — 10.0.10.12)

### 5.1 Bảng subdomain

*Đã hiệu chỉnh theo `nginx -T` thực tế — 21/09/2026.* Bản 2.0 ghi `pve.tapama.cloud` và `soc.tapama.cloud`; tên thực tế là `proxmox` và `wazuh`.

| Subdomain | File cấu hình | Dịch vụ | Đích | Authelia | Snippet proxy |
|---|---|---|---|---|---|
| `portal.tapama.cloud` | `guacamole.conf` | Apache Guacamole | http://10.0.10.13:8080/guacamole/ | Có | stream |
| `proxmox.tapama.cloud` | `proxmox.conf` | Proxmox Web UI | https://10.0.10.11:8006 | Có | stream |
| `wazuh.tapama.cloud` | `wazuh.conf` | Wazuh Dashboard | https://10.0.20.10:443 | Có | tiêu chuẩn |
| `pfsense.tapama.cloud` | `pfsense.conf` | pfSense WebGUI | https://10.0.10.1:443 | Có | tiêu chuẩn |
| `auth.tapama.cloud` | `authelia.conf` | Cổng đăng nhập Authelia | http://10.0.10.10:9091 | — *(chính nó)* | tiêu chuẩn |
| `overleaf.tapama.cloud` | `overleaf.conf` | host-overleaf-opensrc | http://10.0.30.56:80 | **Không** | tiêu chuẩn |
| `flux.tapama.cloud` | `flux.conf` | Flux-web-host | http://10.0.30.52:80 | **Không** | tiêu chuẩn |
| `ela.tapama.cloud` | `Ela.conf` | Ela-studio-web-host | http://10.0.30.51:80 | **Không** | tiêu chuẩn |
| `test.tapama.cloud` | `test.conf` | Site thử nghiệm step-ca / mTLS | trả về `step-ca OK` | Không | — |
| `ssh.tapama.cloud` | *(chưa có)* | Teleport Proxy | 10.0.10.20:3080 | — | *(Giai đoạn 2)* |

Tất cả site phục vụ qua **HTTPS 443** với chứng chỉ do step-ca cấp. Cổng 80 của mọi tên miền do `00-default-redirect.conf` xử lý (mục 5.2).

> **📌 Cập nhật — 21/09/2026 — Phân tách xác thực theo mặt phẳng**
>
> Việc Overleaf, Flux, Ela **không** đặt sau Authelia là **có chủ đích**, không phải thiếu sót:
>
> | Mặt phẳng | Site | Xác thực |
> |---|---|---|
> | Quản trị | pfsense, proxmox, wazuh, portal | Authelia (IAP) + MFA |
> | Khách thuê | overleaf, flux, ela | Đăng nhập riêng của ứng dụng |
>
> Đặt Authelia trước dịch vụ của khách thuê buộc khách phải có tài khoản trong hệ SSO nội bộ của nhà cung cấp — sai mô hình CSP. Phân tách này là hiện thực hóa nguyên tắc "tách mặt phẳng". Biện pháp bù trừ cho site không có IAP: **cập nhật ứng dụng thường xuyên** (Overleaf CE từng có lỗ hổng công bố) và cân nhắc rate limit đường đăng nhập của ứng dụng.

> **🆕 Cập nhật mới nhất — 07/10/2026 — mTLS thiết bị theo subdomain**
>
> | Subdomain | `ssl_verify_client` | Ghi chú |
> |---|---|---|
> | `wazuh`, `pfsense`, `proxmox` | **`on`** | Thiếu hoặc sai chứng chỉ thiết bị → **400** trước khi request tới Authelia |
> | `portal` | ⚠️ Cần xác nhận | Bật được khi mọi người dùng Guacamole đều là admin. Khi có khách thuê thật, khách sẽ bị chặn — phải tách luồng admin/tenant trước |
> | `auth` | Không *(có chủ đích)* | `auth_request` đi nội bộ tới `10.0.10.10:9091`, không qua vhost này; bật ở đây sẽ chặn cả khách thuê của `portal` sau này |
> | `overleaf`, `flux`, `ela` | Không *(có chủ đích)* | Site khách thuê — đúng nguyên tắc tách mặt phẳng ở trên |
> | `test` | ⚠️ Cần xác nhận | Đợt 02/10 thử mTLS trên `flux` thay cho `test`. Cần xác nhận `flux.conf` đã trả về cấu hình khách thuê (không mTLS, `proxy_pass` tới `10.0.30.52`) |
> | `devca` *(mới)* | Không | `devca.conf`: chỉ mở `POST /renew` và `/1.0/renew` → `https://10.0.10.21:9001`; mọi đường dẫn khác trả 404; rate limit zone `authlimit`. CLI gia hạn bằng token ký bởi key thiết bị, không gửi chứng chỉ client (mục 7) |
>
> Kiểm phạm vi từ cấu hình đang chạy — chỉ các site quản trị được có `ssl_verify_client on`:
>
> ```bash
> sudo nginx -T 2>/dev/null | grep -E "^\s*server_name|ssl_verify_client"
> ```

### 5.2 Cấu trúc file cấu hình

*Đã hiệu chỉnh — 21/09/2026.*

```
/etc/nginx/nginx.conf                          → khối http: map, limit_req_zone, TLS, body size mặc định
/etc/nginx/sites-available/                    → file cấu hình thật (chỉnh sửa tại đây)
/etc/nginx/sites-enabled/                      → symlink, KHÔNG chỉnh sửa
/etc/nginx/sites-available/00-default-redirect.conf → default_server cổng 80: ACME + chuyển hướng HTTPS
/etc/nginx/snippets/proxy-params.conf          → proxy tiêu chuẩn
/etc/nginx/snippets/proxy-params-stream.conf   → proxy cho WebSocket / phiên dài (Guacamole, Proxmox)
/etc/nginx/snippets/ssl-params.conf            → giao thức và phiên TLS
/etc/nginx/snippets/security-headers.conf      → header bảo mật
/etc/nginx/snippets/authelia.conf              → tích hợp auth_request tới 10.0.10.10
/var/www/acme/.well-known/acme-challenge/      → webroot cho ACME HTTP-01
/var/log/nginx/<ten>.access.log | .error.log   → log tách riêng từng site
```

File `sites-available/default` còn tồn tại nhưng **không** được symlink vào `sites-enabled` — không bật nó, vì nó cũng khai `default_server` và sẽ xung đột.

**Nguyên tắc:** directive dùng chung đặt trong snippet, **không lặp lại** trong server block.

- `proxy_http_version` lặp → lỗi `nginx -t` ngay.
- `proxy_set_header` lặp → **không báo lỗi nhưng cộng dồn header**. Nguy hiểm hơn vì lỗi âm thầm.

> **📌 Cập nhật — 21/09/2026 — Quy tắc ghi đè chỉ thị**
>
> - Chỉ thị **đơn trị** (`proxy_read_timeout`, `proxy_buffering`, `client_max_body_size`, `proxy_http_version`…) khai hai lần **trong cùng một context** → `nginx -t` báo `"..." directive is duplicate`. Đặt dòng thứ hai sau `include` **không** ghi đè được.
> - Ghi đè chỉ hợp lệ giữa **các context khác nhau**, và context trong cùng thắng: `http` < `server` < `location`. Ví dụ: `client_max_body_size 64M` ở `http`, `100M` ở `server` của overleaf → overleaf nhận 100M.
> - Vì vậy dùng **hai biến thể snippet** thay vì ghi đè: mỗi `location` include **đúng một** snippet proxy.
> - Kiểm tra mỗi chỉ thị chỉ có một nguồn trên mỗi site:
>   `grep -rn "proxy_read_timeout\|client_max_body_size\|proxy_buffering " /etc/nginx/nginx.conf /etc/nginx/snippets/ /etc/nginx/sites-available/`
>
> **Cổng 80 và server block:** Nginx lọc theo cổng trước, rồi mới khớp `server_name`; không khớp thì rơi về `default_server`. Site **chỉ khai `listen 443`** sẽ tự động dùng block cổng 80 chung (ACME + 301). Site nào khai `listen 80` riêng thì **chiếm quyền** khỏi default_server và phải tự lo ACME. Hiện không site nào khai `listen 80` riêng ngoài `00-default-redirect.conf` và `test.conf`.

> **🆕 Cập nhật mới nhất — 07/10/2026 — File mới cho Device CA / mTLS**
>
> ```
> /etc/nginx/snippets/mtls-device.conf             → ssl_client_certificate, ssl_verify_depth 2, ssl_crl (KHÔNG chứa ssl_verify_client)
> /etc/nginx/ca/device-root-ca.crt                 → Device Root — để curl kiểm TLS của step-ca-device
> /etc/nginx/ca/device-ca-bundle.pem               → Device Root + Device Intermediate — trust anchor xác thực client
> /etc/nginx/ca/device-root.crl.pem                → CRL của Device Root, ký offline, hạn 1 năm
> /etc/nginx/ca/device-crl.pem                     → do script sinh: CRL intermediate + CRL root
> /usr/local/sbin/refresh-device-crl.sh            → kéo CRL mỗi giờ, kiểm chữ ký, reload khi đổi, cảnh báo hạn
> /etc/systemd/system/device-crl-refresh.{service,timer}
> /etc/nginx/sites-available/devca.conf            → endpoint gia hạn chứng chỉ thiết bị
> /etc/nginx/sites-available/<site>.conf.pre-mtls  → bản sao lưu trước khi bật mTLS — đường lùi khi break-glass, không symlink
> ```
>
> **Quy tắc khi bật mTLS cho một site:** khai `include snippets/mtls-device.conf;` và `ssl_verify_client on;` **ở cấp `server`** (Nginx không cho đặt `ssl_verify_client` trong `location`), và **sửa** dòng `access_log` sẵn có thành `... mtls;` — không thêm dòng thứ hai: `access_log` là chỉ thị đa trị, hai dòng cùng trỏ một file sẽ ghi mỗi request hai lần.

### 5.3 Khối `http` trong `nginx.conf`

*Đã hiệu chỉnh — 21/09/2026.* Bản 2.0 mô tả `map $http_upgrade $http_connection`. **Cách viết đó sai:** `$http_connection` là biến có sẵn của nginx (giá trị header `Connection` client gửi lên); khai `map` trùng tên sẽ ghi đè nó trên toàn server. Ngoài ra snippet thực tế lúc đó đang **hardcode** `Connection "upgrade"`, không dùng map. Cấu hình đúng hiện tại:

```nginx
map $http_upgrade $connection_upgrade {
    default upgrade;
    ''      close;
}

client_max_body_size 64M;          # mặc định toàn cục

limit_req_zone $binary_remote_addr zone=authlimit:10m rate=5r/m;

server_tokens off;
ssl_protocols TLSv1.2 TLSv1.3;
ssl_prefer_server_ciphers off;
```

và `worker_connections 2048;` trong khối `events` (nâng từ 768 vì Guacamole/Proxmox giữ kết nối tới 1 giờ, mỗi kết nối proxy tốn hai slot).

Không hardcode `Connection "upgrade"`. Header đó chỉ đúng cho WebSocket; gắn vào mọi request (kể cả POST truyền file) khiến Tomcat xử lý bất thường và đóng kết nối giữa chừng.

`ssl_protocols` phải đặt ở cấp `http`: phiên bản TLS được thương lượng **trước** khi nginx biết client muốn tên miền nào (SNI), nên thiết lập ở từng server block có thể không được áp dụng.

**Kiểm chứng đã thực hiện (21/09/2026):**

```bash
openssl s_client -connect wazuh.tapama.cloud:443 -tls1_1 </dev/null
#  -> tlsv1 alert protocol version (SSL alert number 70), Cipher is (NONE)  => TLS 1.1 bị từ chối
curl -sI https://auth.tapama.cloud/ | grep -i server
#  -> Server: nginx   (không lộ số phiên bản)
```

> **🆕 Cập nhật mới nhất — 07/10/2026 — `log_format mtls`** (thêm vào khối `http`)
>
> ```nginx
> log_format mtls '$remote_addr - $remote_user [$time_local] "$request" '
>                 '$status $body_bytes_sent "$http_referer" "$http_user_agent" '
>                 'dev_verify="$ssl_client_verify" dev_serial=$ssl_client_serial '
>                 'dev_dn="$ssl_client_s_dn"';
> ```
>
> Ba trường thiết bị nằm **cuối** dòng để decoder access log của Wazuh vẫn khớp phần đầu. Ví dụ dòng thật (02/10): `... dev_verify="SUCCESS" dev_serial=<SERIAL_HEX> dev_dn="CN=vamamurin"`. `dev_serial` ở dạng **hex**, còn `step ca revoke` cần dạng **thập phân** (mục 7, "Sổ đăng ký thiết bị").

### 5.4 Các snippet

*Đã hiệu chỉnh — 21/09/2026.* Bản 2.0 ghi `Connection $http_connection` và một snippet duy nhất; thực tế lúc đó snippet hardcode `Connection "upgrade"` và áp `proxy_read_timeout 3600`, `client_max_body_size 0`, `proxy_buffering off` cho **mọi** site — kể cả pfSense chỉ có 2 PHP worker (xem 6.7). Nay tách làm hai biến thể.

**`snippets/proxy-params.conf`** — tiêu chuẩn (pfsense, wazuh, auth, overleaf, flux, ela):

```nginx
proxy_set_header Host              $host;
proxy_set_header X-Real-IP         $remote_addr;
proxy_set_header X-Forwarded-For   $proxy_add_x_forwarded_for;
proxy_set_header X-Forwarded-Proto $scheme;

proxy_http_version 1.1;
proxy_set_header Upgrade    $http_upgrade;
proxy_set_header Connection $connection_upgrade;

proxy_ssl_verify off;

proxy_connect_timeout 10s;
proxy_read_timeout   300s;
proxy_send_timeout   300s;

proxy_buffering         off;   # xem ghi chú
proxy_request_buffering off;
```

**`snippets/proxy-params-stream.conf`** — WebSocket / phiên dài (portal, proxmox): giống bản tiêu chuẩn, khác ở:

```nginx
proxy_read_timeout  3600s;
proxy_send_timeout  3600s;
proxy_buffering         off;
proxy_request_buffering off;
client_max_body_size    0;
```

**`snippets/ssl-params.conf`:**

```nginx
ssl_protocols TLSv1.2 TLSv1.3;
ssl_prefer_server_ciphers off;
ssl_session_cache shared:SSL:10m;
ssl_session_timeout 1d;
ssl_session_tickets off;
```

**`snippets/security-headers.conf`:**

```nginx
add_header X-Content-Type-Options "nosniff" always;
add_header X-Frame-Options        "SAMEORIGIN" always;
add_header Referrer-Policy        "strict-origin-when-cross-origin" always;
```

**Ghi chú và điểm còn mở:**

- **`proxy_buffering off` trong snippet tiêu chuẩn** là lựa chọn của quản trị viên (phục vụ tải lên/tải xuống). Khuyến nghị cân nhắc đổi về `on`: nó chỉ ảnh hưởng chiều backend → client, còn nhu cầu upload lớn do `proxy_request_buffering` đảm nhận. Buffering tắt khiến client mạng chậm giữ kết nối backend lâu — bất lợi cho pfSense.
- **`client_max_body_size`** phải chỉ còn ở ba nơi: `nginx.conf` (64M), `proxy-params-stream.conf` (0), `overleaf.conf` cấp server (100M). Nếu snippet tiêu chuẩn vẫn còn dòng này, overleaf sẽ bị giới hạn 64M (context `location` thắng `server`). **Cần chạy lệnh grep ở 5.2 để xác nhận.** *(Bản 2.3 đổi lại cách đặt — xem `02-ban-giao-bo-sung-v2.3.md` mục 5.4.)*
- **HSTS chưa bật** có chủ đích. HSTS không gỡ được từ phía server trong suốt `max-age`. Chỉ bật khi mọi site đã ổn định; **không** dùng `includeSubDomains` nếu còn site nào cần HTTP.
- **`add_header` trong một `location` sẽ hủy toàn bộ header kế thừa** từ cấp server. Không thêm `add_header` vào `location` nếu không muốn mất header bảo mật.
- **`proxy_ssl_verify off`** hiện bắt buộc vì pfSense, Proxmox, Wazuh dùng chứng chỉ tự ký. Hướng mở rộng: cấp chứng chỉ step-ca cho chính các backend rồi bật `proxy_ssl_verify on` — xác thực cả chặng Nginx → backend.
- **Không bao giờ ghi đè `Host`** ở site pfSense (xem 6.8).

> **🆕 Cập nhật mới nhất — 07/10/2026 — `snippets/mtls-device.conf`**
>
> ```nginx
> ssl_client_certificate /etc/nginx/ca/device-ca-bundle.pem;
> ssl_verify_depth       2;
> ssl_crl                /etc/nginx/ca/device-crl.pem;
> ```
>
> - **`ssl_verify_client` không nằm trong snippet** — mỗi server tự khai, tránh lỗi `directive is duplicate` khi một site cần giá trị khác (ví dụ site thử nghiệm dùng `optional_no_ca`).
> - **`ssl_verify_depth 2` là bắt buộc:** mặc định là 1, trong khi chuỗi thiết bị có hai cấp (leaf → intermediate → root).
> - **Phải có CRL của cả hai cấp:** khi có `ssl_crl`, Nginx kiểm CRL cho **toàn chuỗi** — thiếu CRL của Device Root thì mọi thiết bị, kể cả hợp lệ, bị từ chối với `unable to get certificate CRL`.
> - **`optional_no_ca` không cho qua mọi request** — xem 6.13.

### 5.5 Chứng chỉ TLS — hiện trạng

*Đã hiệu chỉnh — 21/09/2026.* Toàn bộ site đã chuyển sang chứng chỉ do **step-ca nội bộ** cấp qua ACME. Chứng chỉ tự ký cũ được **giữ lại làm đường lùi**, không còn được site nào tham chiếu.

| Hạng mục | Chứng chỉ mới (đang dùng) | Chứng chỉ cũ (dự phòng) |
|---|---|---|
| Nơi cấp | step-ca `ca.tapama.cloud:9000`, ACME provisioner `acme` | OpenSSL tự ký |
| Phạm vi | Một chứng chỉ cho mỗi subdomain | Wildcard `*.tapama.cloud` |
| Đường dẫn | `/etc/letsencrypt/live/<ten>.tapama.cloud/{fullchain,privkey}.pem` | `/etc/ssl/certs/tapama.crt`, `/etc/ssl/private/tapama.key` |
| Subject / Issuer | Issuer: `Tapama Intermediate CA` | `C=VN, O=Tapama, CN=*.tapama.cloud` |
| Thời hạn | 720h (30 ngày), tự gia hạn | Hết hạn **01/05/2027** |

Đã cấp cho: `test`, `wazuh`, `proxmox`, `pfsense`, `overleaf`, `portal`, `flux`, `ela`, `auth`.

**Lùi về chứng chỉ cũ** khi step-ca có sự cố: trỏ hai dòng `ssl_certificate` / `ssl_certificate_key` của site về file cũ, rồi `nginx -t && systemctl reload nginx`. **Không xóa chứng chỉ cũ** cho tới khi đã qua ít nhất một chu kỳ gia hạn tự động thành công.

Kiểm tra nhanh:

```bash
sudo certbot certificates | grep -E "Certificate Name|Expiry"
openssl s_client -connect <ten>.tapama.cloud:443 </dev/null 2>/dev/null | openssl x509 -noout -issuer -dates
```

Chi tiết về step-ca và quy trình gia hạn: xem Giai đoạn 1, mục 7.

> **🆕 Cập nhật mới nhất — 07/10/2026**
>
> ⚠️ **Cần xác nhận gấp — gia hạn tự động chứng chỉ server.** Tài liệu chưa có bằng chứng certbot đã gia hạn thành công lần nào. Chứng chỉ 720h cấp khoảng 18–21/09 sẽ hết hạn khoảng **18–21/10/2026** nếu chưa được gia hạn. *(Đã có bằng chứng 29/11/2026 — 12 chứng chỉ tự gia hạn, xem `do-luong/do-luong.md` M2.)*
>
> ```bash
> sudo certbot certificates | grep -E "Certificate Name|Expiry"
> sudo grep -iE "renew|error" /var/log/letsencrypt/letsencrypt.log | tail -n 20
> ```
>
> - Đã cấp thêm chứng chỉ server cho `devca` (cùng quy trình ACME).
> - Chứng chỉ **thiết bị** không đi qua certbot — do `step-ca-device` cấp, quy trình ở mục 7.

### 5.6 Kiểm chứng định tuyến

> **📌 Cập nhật — 21/09/2026** *(mục mới)*

```bash
for d in auth flux ela overleaf pfsense portal proxmox wazuh; do
  echo -n "$d: "; curl -s -o /dev/null -w "%{http_code} -> %{redirect_url}\n" https://$d.tapama.cloud/
done
```

Kết quả đúng (đo ngày 21/09/2026; `ela` chưa có trong lần đo, kỳ vọng giống `flux`):

| Site | Mã | Ý nghĩa |
|---|---|---|
| auth, flux | 200 | Không có lớp xác thực phía trước |
| pfsense, portal, proxmox, wazuh | **302** → `auth.tapama.cloud` | **Authelia chặn request không có phiên** — minh chứng IAP đang gác cổng. Nếu 4 site này trả 200 cho request vô danh thì mới là sự cố. |
| overleaf | 302 → `/login` của Overleaf | Ứng dụng tự chuyển người chưa đăng nhập về trang đăng nhập |

Sau mỗi thay đổi cấu hình, kiểm tra thủ công thêm ba luồng WebSocket mà mã trạng thái không phát hiện được: **console noVNC của Proxmox**, **một phiên RDP/SSH qua Guacamole**, **biên dịch một tài liệu trên Overleaf**.

> **🆕 Cập nhật mới nhất — 07/10/2026 — Kết quả đúng sau khi bật mTLS**
>
> Vòng lặp `curl` ở trên **không gửi chứng chỉ thiết bị**, nên với site quản trị kết quả đúng nay là **400**, không còn là 302:
>
> | Site | Không có chứng chỉ thiết bị | Có chứng chỉ thiết bị hợp lệ |
> |---|---|---|
> | wazuh, pfsense, proxmox *(và portal nếu đã bật)* | **400** — `No required SSL certificate was sent` | **302** → `auth.tapama.cloud` |
> | auth, flux, ela, overleaf | Như bảng trên | Như bảng trên |
> | devca | `/` → 404; `GET /renew` → 403 | — |
>
> ```bash
> curl -s -o /dev/null -w "%{http_code}\n" --cert <thiet-bi>.crt --key <thiet-bi>.key https://wazuh.tapama.cloud/   # 302
> sudo tail -n 3 /var/log/nginx/wazuh.access.log                                                                  # dev_verify="SUCCESS"
> ```
>
> Kiểm thủ công thêm trên trình duyệt đã nạp chứng chỉ thiết bị: console noVNC của Proxmox và một phiên Guacamole (WebSocket dùng chung kết nối TLS đã xác thực).

---

## 6. Sự cố đã xử lý — kiến thức vận hành

### 6.1 Nghẽn băng thông do USB 2.0

**Triệu chứng:** toàn mạng chậm, cả nội bộ lẫn Internet.
**Nguyên nhân:** card mạng mở rộng cho pfSense cắm qua cổng USB 2.0, không đủ băng thông định tuyến toàn hệ thống.
**Xử lý:** tráo vai trò hai máy vật lý — Wazuh (chỉ nhận log) sang máy USB 2.0; pfSense sang máy có USB 3.0.

> ⚠️ **Không đảo ngược quyết định này khi tái bố trí phần cứng.** Toàn bộ VLAN của hệ thống chạy trên interface `ue0` — đây là USB adapter, và là nút thắt băng thông duy nhất của kiến trúc.

### 6.2 Mất WebGUI pfSense

**Nguyên nhân:** USB-to-RJ45 kém chất lượng gây mất gói tầng vật lý, treo tiến trình PHP-FPM.
**Xử lý:** thay adapter chất lượng tốt, tắt widget real-time (Traffic Graphs, System Info) trên Dashboard.

### 6.3 Wazuh Manager sập do quá tải

**Nguyên nhân:** Wazuh Indexer (Elasticsearch) yêu cầu RAM vượt khả năng phần cứng.
**Xử lý:** giới hạn heap size Indexer, vô hiệu hóa module không cần thiết.
**Hệ quả:** không bật thêm module hoặc tăng lưu lượng log nếu chưa nâng phần cứng.

### 6.4 Bất đồng bộ decoder Snort ↔ Wazuh

**Nguyên nhân:** prefix syslog mặc định của pfSense không khớp decoder Snort của Wazuh.
**Xử lý:** custom decoder + cấu hình pfSense gửi đúng Snort alert format.

**Cấu hình syslog hiện tại:**

```
remoteserver: 10.0.20.10:514
format: rfc3164
logall: enabled
logconfigchanges: enabled
nentries: 500
```

### 6.5 Lỗi upload file lớn qua Guacamole

**Triệu chứng:** `An internal error has occurred within the Guacamole server` khi đẩy file lớn; file nhỏ bình thường.

**Ba nguyên nhân cộng hưởng:**

1. **`maxSwallowSize` của Tomcat** — mặc định 2MB. Vượt ngưỡng, Tomcat reset thẳng kết nối TCP. Thủ phạm chính, giải thích đúng ranh giới "file nhỏ được, file lớn đứt".
2. **`connectionTimeout="20000"`** — 20 giây, quá ngắn cho luồng upload nhiều phút.
3. **`Connection: upgrade` hardcode** — gắn vào cả request POST truyền file, phá vỡ keep-alive.

**Cấu hình Tomcat đã sửa** (`/opt/tomcat/conf/server.xml`):

```xml
<Connector port="8080" protocol="HTTP/1.1"
           connectionTimeout="600000"
           redirectPort="8443"
           maxParameterCount="1000"
           maxPostSize="-1"
           maxSwallowSize="-1"
           disableUploadTimeout="true"
           compression="off" />
```

> **Ghi chú kỹ thuật:** Guacamole không có cơ chế upload riêng — file được đẩy qua chính đường hầm HTTP của phiên bằng request POST tới endpoint tunnel. Vì vậy **mọi giới hạn HTTP của Tomcat và Nginx đều áp lên luồng file**.

**Về thanh tiến trình:** Guacamole vẽ tiến trình dựa trên số byte trình duyệt đã gửi và được ack, không phải số byte đã ghi xong xuống đĩa VM đích. Lệch pha là bình thường. Kiểm chứng bằng `sha256sum` hai đầu.


> **📌 Cập nhật — 21/09/2026 — Sự cố phát sinh trong đợt triển khai 18–21/09**

### 6.6 Unbound xung đột giữa wildcard và Host Override

**Triệu chứng:** thêm Host Override `ca` → `10.0.10.21` nhưng `ca.tapama.cloud` vẫn phân giải về `10.0.10.12`; ở một cách cấu hình khác, toàn hệ thống báo `Temporary failure in name resolution`.

**Nguyên nhân:** wildcard được khai bằng Custom Options:

```
local-zone: "tapama.cloud" redirect
local-data: "tapama.cloud 86400 IN A 10.0.10.12"
```

Kiểu `redirect` trả **dữ liệu của vùng gốc cho mọi tên con** — Host Override (chỉ là một `local-data` bên trong vùng) bị nuốt trọn, không bao giờ thắng. Trộn Custom Options và Host Override cho cùng vùng tên còn khiến pfSense sinh cấu hình mâu thuẫn, Unbound từ chối nạp.

**Xử lý đã chọn:** xóa hẳn Custom Options, khai **tất cả tên bằng Host Override** (mục 4.8). Đánh đổi: không còn wildcard, mỗi subdomain mới phải khai tay.

**Phương án thay thế (chưa áp dụng):** giữ toàn bộ trong Custom Options, tạo vùng hẹp hơn cho tên ngoại lệ — Unbound chọn vùng bao gần nhất:

```
server:
local-zone: "tapama.cloud" redirect
local-data: "tapama.cloud 86400 IN A 10.0.10.12"
local-zone: "ca.tapama.cloud" static
local-data: "ca.tapama.cloud 86400 IN A 10.0.10.21"
```

**Quy tắc:** một vùng tên chỉ được khai ở **một nguồn** — hoặc GUI, hoặc Custom Options. Sau mỗi thay đổi: `unbound-checkconf /var/unbound/unbound.conf` phải không báo lỗi.

### 6.7 pfSense WebGUI không phản hồi qua Nginx (502, rồi timeout)

**Triệu chứng:** `pfsense.tapama.cloud` trả 502 trong khi Proxmox và Wazuh vẫn vào được nhưng rất chậm. Từ Nginx, `curl https://10.0.10.1/` treo ở bước `Trying…`. Rule firewall `10.0.10.12 → (self):443` vẫn có trong `pfctl -sr`.

**Kiểm tra đã loại trừ:** đĩa pfSense (1%), bảng state (48/400000), `unbound-checkconf` sạch, nginx và php-fpm của pfSense đều chạy, `proxy_pass` khai bằng IP, `auth_request` khai bằng IP.

**Xử lý:** **khởi động lại pfSense** — WebGUI phản hồi trở lại.

**Nguyên nhân gốc: chưa xác định chắc chắn.** Giả thuyết mạnh nhất: `max_procs = 2` của WebGUI pfSense kết hợp `proxy_read_timeout 3600` (khi đó áp cho mọi site) — hai request treo là giữ cả hai PHP worker tới một giờ. Snippet đã được tách (mục 5.4) để pfSense dùng timeout 300s. Nếu tái diễn, thu thập `sockstat -4 -l | grep :443` và `ps aux | grep php-fpm` **trước** khi reboot.

**Bài học:** pfSense là thành phần chịu đựng kém nhất trong chuỗi proxy — khi toàn hệ thống chậm, nó đổ trước. Cân nhắc nâng `max_procs` lên 4 (System → Advanced → Admin Access) để còn đường vào chẩn đoán.

### 6.8 pfSense trả 400 Bad Request khi ghi đè Host header

**Triệu chứng:** thêm `proxy_set_header Host 10.0.10.1;` vào `pfsense.conf` → lỗi nặng hơn, WebGUI trả 400.

**Nguyên nhân:** DNS Rebind Check của pfSense chỉ chấp nhận Host header là hostname của nó hoặc tên trong `althostnames` (`pfsense.tapama.cloud`). Snippet đã đặt `Host $host` đúng; dòng thêm vào ghi đè thành IP → bị từ chối.

**Xử lý:** xóa dòng ghi đè. **Không bao giờ đặt `proxy_set_header Host` trong `pfsense.conf`.**

### 6.9 Authelia trả 400 khi truy cập bằng HTTP

**Nguyên nhân:** `authelia.conf` khai chung `listen 80` và `listen 443 ssl`. Truy cập HTTP khiến Nginx gửi `X-Forwarded-Proto: http`, không khớp `authelia_url` dạng HTTPS → Authelia từ chối.

**Xử lý:** xóa `listen 80` khỏi `authelia.conf`. Request HTTP rơi về `00-default-redirect.conf` và bị chuyển sang HTTPS trước khi chạm Authelia. Cổng đăng nhập **không bao giờ** được phục vụ qua HTTP.

### 6.10 Guacamole reset kết nối (17/09, 22:38)

**Triệu chứng trong `error.log`:** `upstream prematurely closed connection` và `Connection reset by peer` từ `10.0.10.13:8080`, tập trung ở các endpoint `/api/session/data/mysql/...`.

**Đánh giá:** Tomcat nhận kết nối rồi đóng giữa chừng — dấu hiệu ứng dụng lỗi khi truy vấn MariaDB, trùng thời điểm siết firewall. Quản trị viên đã khắc phục; **nguyên nhân cụ thể chưa được ghi nhận** — cần bổ sung.

### 6.11 Các lỗi khi dựng step-ca và certbot

| Triệu chứng | Nguyên nhân | Xử lý |
|---|---|---|
| `open /etc/step-ca/db/LOCK: read-only file system` | `ProtectSystem=full` trong unit systemd chặn ghi DB Badger | Thêm `ReadWritePaths=/etc/step-ca` vào `[Service]` — giữ được lớp bảo vệ |
| `ca.json` không có ACME provisioner dù đã chạy lệnh thêm | `step ca provisioner add` chạy **thiếu `STEPPATH`**, ghi vào `~/.step/config/ca.json` | Chạy lại với `sudo -u step STEPPATH=/etc/step-ca …` |
| `certbot renew --dry-run` báo `NXDOMAIN` | `--dry-run` chuyển sang **staging của Let's Encrypt**, máy chủ công cộng không phân giải được tên nội bộ. Lỗi mang văn phong Boulder, step-ca không hề nhận request. | Kiểm thử bằng `certbot renew --force-renewal --cert-name <ten>`, hoặc `--dry-run --server <ACME URL nội bộ>` |
| `unknown directive "http2"` | `http2 on;` chỉ có từ nginx 1.25; bản đang dùng cũ hơn | HTTP/2 tạm tắt trên mọi site. Nếu bật lại, dùng `listen 443 ssl http2;` và bật đồng loạt |
| `"proxy_read_timeout" directive is duplicate` | Khai lại chỉ thị đơn trị đã có trong snippet, cùng context | Tách hai biến thể snippet (mục 5.2, 5.4) |

> **🆕 Cập nhật mới nhất — 07/10/2026 — Sự cố và kiến thức từ đợt triển khai Device CA / mTLS (02–07/10)**

### 6.12 Thiết bị hợp lệ bị 400: `FAILED:unable to get certificate CRL`

**Triệu chứng (02/10, thử trên `flux` ở chế độ `optional_no_ca`):** không gửi chứng chỉ → 200; gửi chứng chỉ thiết bị hợp lệ → **400**. Log `mtls` ghi `dev_verify="FAILED:unable to get certificate CRL"` kèm đúng serial và `CN=vamamurin` — chuỗi chứng chỉ đã được chấp nhận, chỉ khâu CRL thất bại.

**Đã loại trừ:** `device-crl.pem` có đủ 2 CRL (issuer `Tapama Device Root CA` và `Tapama Device Intermediate CA`), cả hai còn hạn.

**Nguyên nhân:** CRL do step-ca sinh mang extension `Issuing Distribution Point` (critical). Khi `ca.json` chưa khai `idpURL`, giá trị mặc định là `https://10.0.10.21/1.0/crl` — tên đầu tiên trong `dnsNames`, **không có cổng**. Chứng chỉ thiết bị cấp bằng template không có `crlDistributionPoints`. Theo quy tắc phạm vi CRL của RFC 5280, OpenSSL coi CRL có IDP là **ngoài phạm vi** với chứng chỉ không khai CRLDP khớp → không còn CRL nào áp dụng được cho cấp leaf.

**Xử lý:**

1. `ca.json` của `step-ca-device`: thêm `"idpURL": "https://10.0.10.21:9001/1.0/crl"` vào khối `crl`.
2. Template `device-leaf.tpl`: thêm `"crlDistributionPoints": ["https://10.0.10.21:9001/1.0/crl"]`.
3. Script làm mới CRL: đổi URL sang `/1.0/crl` cho khớp.
4. Ký lại **cùng CSR** (key trên laptop không đổi) và thu hồi chứng chỉ cũ.
5. Kiểm độc lập với Nginx: `openssl verify -crl_check_all -CAfile /etc/nginx/ca/device-ca-bundle.pem -CRLfile /etc/nginx/ca/device-crl.pem <thiet-bi>.crt` → `OK`.

**Bài học:** URL trong `idpURL` và `crlDistributionPoints` phải **trùng từng ký tự**. Lỗi chỉ lộ ra khi chạy thật — nên đưa vào báo cáo.

### 6.13 `optional_no_ca` không "cho qua mọi request"

Chế độ này chỉ bỏ qua lỗi kiểu **không tin CA phát hành** (chứng chỉ tự ký, thiếu issuer). Lỗi CRL, chứng chỉ bị thu hồi, chứng chỉ hết hạn **vẫn trả 400** ngay ở chế độ quan sát. Dấu hiệu nhận biết: cấu hình CRL sai thì thiết bị hợp lệ bị 400 trong khi request không gửi chứng chỉ vẫn qua — đúng hiện tượng 6.12.

### 6.14 Ghi chú vận hành rút ra

- **VM Nginx chạy giờ UTC** (log ghi `+0000`): `journalctl --since "21:30"` được hiểu là 21:30 UTC. Dùng mốc tương đối, ví dụ `--since "-3h"`.
- **Thứ tự ghép CRL không ảnh hưởng xác thực:** OpenSSL nạp mọi CRL trong file và chọn theo issuer. Bản đầu của script chỉ kiểm hạn CRL **đầu tiên** trong file — nếu root đứng trước, CRL intermediate (hạn 7 ngày, dễ hết hạn nhất) không bao giờ được kiểm. Đã sửa: tách file, kiểm từng CRL, báo lỗi nếu số CRL khác 2.
- **Firefox nhớ chứng chỉ client đã chọn** trong suốt phiên chạy: sau khi thay chứng chỉ phải khởi động lại Firefox.
- **`step ca renew` không thu hồi chứng chỉ cũ:** bản trước khi gia hạn vẫn hợp lệ tới ngày hết hạn của nó. Xóa các bản sao cũ (`.crt`, `.p12`) sau khi nạp bản mới.
- **Tên gói CLI khác nhau:** trên Arch là `step-cli`, trên Debian là `step`. Lệnh trong tài liệu viết `step`; trên laptop Arch đổi tương ứng.

---

## 7. Lộ trình phát triển — 4 giai đoạn

Mục tiêu: hoàn thiện mô hình BeyondCorp. Hiện đạt **2.5/3 trụ** *(bản 2.1: 1.5/3 — đã sửa 07/10/2026)*.

| Trụ BeyondCorp | Hiện trạng |
|---|---|
| **Danh tính** | ✅ Authelia + MFA (OTP) trên Raspberry Pi 10.0.10.10 |
| **Thiết bị** | ✅ Device CA riêng + mTLS bắt buộc ở site quản trị *(02–07/10/2026)*. Mức cơ bản: key thiết bị là file, chưa gắn phần cứng (TPM); gia hạn chưa kiểm lại người dùng (xem "Sẽ triển khai sớm" ở cuối Giai đoạn 1) |
| **Ủy quyền từng request** | ⚠️ Một nửa — Authelia kiểm tra ở tầng HTTP, nhưng sau khi Guacamole mở phiên RDP/SSH thì không còn đánh giá nào |

Vấn đề bổ sung: SSH key tĩnh trong `authorized_keys` là credential dài hạn, trái nguyên tắc ZTA.

> **📌 Cập nhật — 21/09/2026:** vẫn **1.5/3 trụ**. Giai đoạn 1 đã dựng xong hạ tầng PKI và chuyển toàn bộ chứng chỉ server sang CA nội bộ, nhưng trụ "Thiết bị" chỉ được lấp khi Device CA + mTLS hoạt động. Phần đã làm là **điều kiện tiên quyết** cho trụ đó, và đã nâng chất lượng trụ "Danh tính" (cảnh báo TLS trên trình duyệt nay quay lại đúng ý nghĩa là tín hiệu bất thường).

> **🆕 Cập nhật mới nhất — 07/10/2026:** đạt **2.5/3 trụ**. Trụ "Thiết bị" đã có cho mặt phẳng quản trị: muốn vào pfSense, Proxmox, Wazuh phải có **cả** chứng chỉ thiết bị hợp lệ (mTLS, kiểm CRL) **và** mật khẩu + TOTP (Authelia). Trụ "Ủy quyền từng request" vẫn một nửa: thu hồi chứng chỉ chỉ áp cho **kết nối mới** — phiên WebSocket của Guacamole/noVNC đang mở vẫn sống tới 3600s, muốn cắt ngay phải `restart` Nginx.

---

### Giai đoạn 1 — PKI nội bộ và Device Trust (mTLS)

**Mục tiêu:** vá trụ "thiết bị" — lỗ hổng lớn nhất hiện tại.
**Ước lượng:** ~1 buổi. Tỷ lệ giá trị/công sức cao nhất.
**Máy thực hiện:** VMID 102 `step-ca-01` (10.0.10.21)

> **📌 Cập nhật — 21/09/2026 — Tiến độ:** hoàn thành bước 1–5 (Server CA). Còn bước 6–7 (Device CA, mTLS). Chi tiết trong "Thứ tự thực hiện" và "Hiện trạng triển khai step-ca" bên dưới.

> **🆕 Cập nhật mới nhất — 07/10/2026 — Tiến độ:** ✅ hoàn thành bước 6–7 (02–07/10). Còn hai việc để khép lại giai đoạn: **MFA cho bước gia hạn** và **đường cấp mới qua `qm terminal` / `qm guest exec`**. Chi tiết: "Hiện trạng triển khai Device CA và mTLS" ở cuối Giai đoạn 1. Lệnh đầy đủ: runbook `runbooks/device-ca-mtls.md`.

#### Kiến trúc hai CA độc lập

| CA | Cấp chứng chỉ cho | Được kiểm tra bởi |
|---|---|---|
| **Server CA** | `tapama.crt` và các subdomain | Trình duyệt |
| **Device CA** | Laptop/máy trạm của admin | Nginx (`ssl_verify_client`) |

> ⚠️ **Tuyệt đối không dùng chung một CA.** Nếu dùng chung, mọi chứng chỉ server đều trở thành chứng chỉ thiết bị hợp lệ — một VM tenant bị chiếm có thể dùng chứng chỉ của chính nó để giả làm thiết bị quản trị.

> **🆕 Cập nhật mới nhất — 07/10/2026:** thực tế đã tách tới **cấp root** — `Tapama Device Root CA` là root riêng, không ký dưới `Tapama Root CA`. Lý do: template leaf mặc định của step-ca gắn cả `serverAuth` lẫn `clientAuth`. Nếu hai CA chung root, Nginx phải tin `Tapama Root CA` khi xác thực client, và chứng chỉ server của mọi site (key nằm ngay trên Nginx) đều thành chứng chỉ thiết bị hợp lệ; Nginx không cho "chỉ tin một intermediate" nên không tách được bằng cấu hình. Phép thử: dùng chứng chỉ server của chính hệ thống làm chứng chỉ client phải ra `FAILED:unable to get local issuer certificate`.

#### Root offline + Intermediate online

Tạo root CA **offline hoàn toàn**, ký một intermediate, chỉ đưa intermediate lên `step-ca-01`. Root key lưu USB mã hóa, cất riêng, **không bao giờ nối mạng**.

`step-ca-01` bị chiếm → thu hồi intermediate và cấp lại, không mất toàn bộ chuỗi tin cậy.

> **📌 Cập nhật — 21/09/2026 — Đã thực hiện**
>
> | Hạng mục | Thực tế |
> |---|---|
> | Máy tạo root | Máy tính **đã ngắt mạng** hoàn toàn |
> | Root CA | `Tapama Root CA`, EC P-256, hạn 10 năm (`--profile root-ca`) |
> | Intermediate CA | `Tapama Intermediate CA`, EC P-256, hạn 5 năm, ký bởi root (`--profile intermediate-ca`) |
> | Root key | Nén mã hóa, cất USB (cold storage). Bản trên máy tạo đã xóa bằng `shred`. **Không bao giờ nối mạng.** |
> | Lên `step-ca-01` | Chỉ `root_ca.crt`, `intermediate_ca.crt`, `intermediate_ca.key`. Root key do `step ca init` tự sinh trên máy CA đã bị `shred`. |
> | Fingerprint root | Đã ghi lại, dùng cho `step ca bootstrap` |
>
> Khuyến nghị bổ sung: giữ **hai bản USB** ở hai nơi — mất root key không gây rò rỉ, nhưng sẽ không ký được intermediate mới khi intermediate hết hạn (5 năm) hoặc bị lộ. Quy trình cất giữ cần văn bản hóa riêng.

#### Công cụ

Dùng **step-ca (Smallstep)** thay vì OpenSSL thủ công — có ACME nội bộ, Nginx tự gia hạn chứng chỉ như với Let's Encrypt. Chứng chỉ ngắn hạn tự gia hạn đúng tinh thần ZTA hơn chứng chỉ 10 năm.

> **📌 Cập nhật — 21/09/2026 — Hiện trạng triển khai step-ca**
>
> | Hạng mục | Giá trị |
> |---|---|
> | Cài đặt | Gói `step-cli`, `step-ca` từ APT repo chính thức của Smallstep |
> | User dịch vụ | `step` (system user, không shell) |
> | `STEPPATH` | `/etc/step-ca` |
> | Cấu hình | `/etc/step-ca/config/ca.json` (bản sao lưu `ca.json.bak`) |
> | Địa chỉ | `:9000`, `dnsNames`: `ca.tapama.cloud`, `10.0.10.21` |
> | CSDL | `badgerv2` tại `/etc/step-ca/db` |
> | Mật khẩu intermediate key | `/etc/step-ca/password.txt`, quyền `600`, chủ sở hữu `step` |
> | Provisioner | `admin@tapama.cloud` (JWK — cấp tay bằng `step ca certificate`, dùng khi cần tách lỗi CA khỏi lỗi ACME)<br>`acme` (ACME) với `claims`: `maxTLSCertDuration` = `defaultTLSCertDuration` = **720h** |
> | ACME directory | `https://ca.tapama.cloud:9000/acme/acme/directory` (đoạn `acme` đầu là **tên** provisioner) |
> | Dịch vụ | systemd `step-ca.service`, `enable`, có `ProtectSystem=full`, `ReadWritePaths=/etc/step-ca`, `PrivateTmp`, `NoNewPrivileges` |
> | Tin cậy root | Đã cài vào trust store của Nginx (`step ca bootstrap --install` + `update-ca-certificates`) |
>
> **Thời hạn chứng chỉ:** step-ca mặc định 24h. Đặt tạm 720h trong giai đoạn dựng để có thời gian ổn định tự động hóa. Siết lại về 24h ở cuối Giai đoạn 1 — khi đó `certbot.timer` mặc định (2 lần/ngày) sẽ **quá thưa**, phải chạy dày hơn, và `step-ca-01` bắt buộc `onboot = Yes` (mục 3.2).
>
> **Luồng ACME HTTP-01 trong hệ thống:**
>
> 1. certbot trên Nginx → step-ca `:9000`: xin cert, nhận token
> 2. certbot ghi token vào `/var/www/acme/.well-known/acme-challenge/`
> 3. step-ca → `http://<ten>.tapama.cloud/.well-known/acme-challenge/<token>` — **chiều ngược**, cần DNS nội bộ trỏ tên về `10.0.10.12` và Proxmox Firewall VMID 100 cho `10.0.10.21 → 80`
> 4. `00-default-redirect.conf` phục vụ token (không chuyển hướng đường dẫn này), step-ca ký cert
>
> Lệnh cấp chứng chỉ chuẩn:
>
> ```bash
> sudo certbot certonly --webroot -w /var/www/acme -d <ten>.tapama.cloud \
>   --server https://ca.tapama.cloud:9000/acme/acme/directory \
>   --agree-tos -m admin@tapama.cloud --no-eff-email --non-interactive
> ```

#### Cấu hình Nginx cho mặt phẳng quản trị

*Đã sửa theo cấu hình thực tế — 07/10/2026.*

```nginx
# snippets/mtls-device.conf (mục 5.4)
ssl_client_certificate /etc/nginx/ca/device-ca-bundle.pem;
ssl_verify_depth       2;
ssl_crl                /etc/nginx/ca/device-crl.pem;

# trong server block 443 của mỗi site quản trị
include snippets/mtls-device.conf;
ssl_verify_client on;
access_log /var/log/nginx/<site>.access.log mtls;   # sửa dòng cũ, không thêm dòng
```

Thiếu hoặc sai chứng chỉ thiết bị → Nginx trả **400** ngay sau bắt tay TLS, **trước khi** request tới `auth_request` hay `proxy_pass` — Authelia và backend không bao giờ thấy nó. Máy bị mất → thu hồi serial; CRL mới về Nginx trong ≤ 1 giờ (hoặc chạy script ngay), rồi `restart` Nginx để cắt phiên đang mở (xem "Thu hồi thiết bị" bên dưới).

Hai header `X-Device-Serial` / `X-Device-Verify` dự kiến ở bản 2.1 **không dùng**: không backend nào đọc chúng; thông tin thiết bị được ghi vào log `mtls` thay thế.

#### Thứ tự thực hiện

1. Bổ sung Proxmox Firewall cho VMID 102 (xem 4.4) — ✅ *18/09*
2. Dựng step-ca trên `step-ca-01` — ✅ *18–20/09*
3. Tạo root offline + intermediate — ✅
4. Cấp lại chứng chỉ cho **toàn bộ** subdomain hiện có — ✅ *9 subdomain, xem 5.5*
5. Cài root vào máy admin *(sau bước này mọi subdomain hiện khóa xanh — cảnh báo TLS quay lại đúng ý nghĩa là tín hiệu bất thường)* — ✅ Nginx; ⚠️ cần xác nhận trên **mọi** máy admin, kể cả Firefox (dùng trust store riêng)
6. Tạo Device CA, cấp chứng chỉ thiết bị — ✅ *02/10* (root riêng, instance step-ca thứ hai)
7. Bật `ssl_verify_client on` — ✅ *02–07/10* (thử trên `flux`, rồi wazuh → pfsense → proxmox)

> **📌 Cập nhật — 21/09/2026 — Việc còn lại trước khi sang bước 6**
>
> - Xác nhận `certbot.timer` đã bật và hook `/etc/letsencrypt/renewal-hooks/deploy/reload-nginx.sh` tồn tại, có quyền thực thi.
> - Kiểm chứng gia hạn thật: `sudo certbot renew --force-renewal --cert-name test.tapama.cloud` — **không** dùng `--dry-run` (xem 6.11).
> - Kiểm tra dòng `server` trong mọi file `/etc/letsencrypt/renewal/*.conf` trỏ về ACME nội bộ.
> - Kiểm tra `certbot` không gia hạn liên tục: với chứng chỉ 30 ngày, ngưỡng gia hạn mặc định có thể khiến mỗi lần timer chạy đều gia hạn. Nếu xảy ra, đặt `renew_before_expiry = 10 days` trong file renewal.
> - Đổi `onboot` của VM 102 (mục 3.2).
> - **Device CA phải là một CA riêng**, không dùng intermediate hiện tại (xem cảnh báo "Tuyệt đối không dùng chung một CA" ở trên). Ký thêm một intermediate thứ hai từ root offline, hoặc root riêng cho thiết bị.
> - Bật mTLS trên `test.tapama.cloud` trước — site này đã có sẵn cho mục đích đó.

> ⚠️ **Bật mTLS trên một subdomain thử nghiệm trước.** Không bật thẳng cho `proxmox.tapama.cloud` *(bản 2.0 ghi `pve.tapama.cloud`)* — sai một bước là tự khóa mình khỏi giao diện Proxmox.

**Snapshot trước khi bắt đầu:** `qm snapshot 102 pre-stepca`

> **🆕 Cập nhật mới nhất — 07/10/2026 — Hiện trạng triển khai Device CA và mTLS**

#### Kiến trúc đã triển khai

```
 [Máy offline]                                    [VM 102 step-ca-01 — 10.0.10.21]
 Tapama Root CA ─ký─► Tapama Intermediate ──────► step-ca        :9000  ACME → chứng chỉ server
 Tapama Device Root CA ─ký─► Device Intermediate ► step-ca-device :9001  JWK  → chứng chỉ thiết bị + CRL
                                                                   │ CRL mỗi giờ, /renew
                                                                   ▼
                          [VM 100 nginx-prod-01 — 10.0.10.12]
                          ssl_client_certificate = Device Root + Device Intermediate
                          ssl_crl                = CRL(Device Intermediate) + CRL(Device Root)
```

| Hạng mục | Giá trị |
|---|---|
| Device Root CA | `Tapama Device Root CA`, EC P-256, 10 năm, tạo trên máy offline. Key và thư mục `crl-root/` (cần cho lần ký CRL sau) cất USB mã hóa |
| Device Intermediate CA | `Tapama Device Intermediate CA`, EC P-256, 5 năm, `pathlen:0`, ký bởi Device Root |
| Dịch vụ | `step-ca-device.service`, `STEPPATH=/etc/step-ca-device`, cổng `9001`, `dnsNames`: `10.0.10.21`; hardening giống `step-ca.service` |
| Provisioner | `devices-admin` (JWK). Theo runbook, mật khẩu provisioner **không** lưu trên VM — giữ trong trình quản lý mật khẩu |
| Template chứng chỉ thiết bị | `/etc/step-ca-device/templates/device-leaf.tpl`: `keyUsage: digitalSignature`, `extKeyUsage: clientAuth` (chỉ client), `crlDistributionPoints: https://10.0.10.21:9001/1.0/crl` |
| Thời hạn chứng chỉ thiết bị | 90 ngày (`2160h`) |
| CRL | `enabled`, `generateOnRevoke`, `cacheDuration 168h`, `renewPeriod 24h`, `idpURL https://10.0.10.21:9001/1.0/crl`. Đo ngày 02/10: CRL intermediate có hạn đúng 7 ngày; CRL Device Root ký 02/10/2026 09:33 UTC, hạn 1 năm |
| Tên thiết bị | Quy ước đề xuất `CN = <người>-<thiết bị>`; chứng chỉ đầu tiên dùng `CN=vamamurin` |

#### Phân phối CRL tới Nginx

- `refresh-device-crl.sh` chạy mỗi giờ (timer `device-crl-refresh`): tải CRL từ `https://10.0.10.21:9001/1.0/crl`, kiểm chữ ký bằng `device-ca-bundle.pem`, ghép với CRL root, chỉ cài và `reload` khi nội dung đổi và `nginx -t` qua — **không bao giờ ghi đè CRL đang tốt bằng bản chưa kiểm**.
- Cảnh báo qua syslog tag `device-crl` khi một CRL còn dưới 72 giờ, khi tải lỗi, hoặc khi file không có đúng 2 CRL.
- **Hai mốc phải canh:** CRL intermediate (hạn 7 ngày, tự làm mới) và CRL Device Root (ký offline, **hết hạn 02/10/2027 09:33 UTC**). CRL nào hết hạn thì Nginx từ chối **mọi** thiết bị.
- Ký lại CRL Device Root trên máy offline, dùng thư mục `crl-root/` đã lưu, rồi chép `device_root.crl.pem` vào `/etc/nginx/ca/device-root.crl.pem` và chạy script làm mới:

```bash
openssl ca -config crl-root/crl.cnf -gencrl \
  -cert device_root_ca.crt -keyfile device_root_ca.key -out device_root.crl.pem
```

#### Cấp chứng chỉ mới (enrollment) — đường không qua mạng

Dùng cho thiết bị mới, hoặc thiết bị có chứng chỉ đã hết hạn / bị thu hồi. **Private key sinh trên chính laptop và không bao giờ rời máy**; chỉ CSR và chứng chỉ — đều là dữ liệu công khai — đi qua USB.

1. Trên laptop — sinh key và CSR:

```bash
openssl ecparam -genkey -name prime256v1 -noout -out <cn>.key && chmod 600 <cn>.key
openssl req -new -key <cn>.key -subj "/CN=<cn>" -out <cn>.csr
```

2. Trên **shell vật lý của host Proxmox** (USB gắn tại `/mnt/usb`) — đưa CSR vào VM 102 qua guest agent:

```bash
NODE=$(hostname)
pvesh create /nodes/$NODE/qemu/102/agent/file-write --file /tmp/<cn>.csr --content "$(cat /mnt/usb/<cn>.csr)"
```

3. Ký trong VM 102 qua console serial (cần mật khẩu provisioner):

```bash
qm terminal 102          # đăng nhập; thoát bằng Ctrl+O
step ca sign /tmp/<cn>.csr /tmp/<cn>.crt --provisioner devices-admin --not-after 2160h \
  --ca-url https://10.0.10.21:9001 --root /etc/step-ca-device/certs/root_ca.crt
```

4. Lấy chứng chỉ ra USB và dọn file tạm:

```bash
pvesh get /nodes/$NODE/qemu/102/agent/file-read --file /tmp/<cn>.crt --output-format json \
  | python3 -c 'import sys,json; sys.stdout.write(json.load(sys.stdin)["content"])' > /mnt/usb/<cn>.crt
qm guest exec 102 -- rm -f /tmp/<cn>.csr /tmp/<cn>.crt
```

5. Trên laptop — đóng gói `.p12`, nạp vào trình duyệt, ghi serial vào sổ đăng ký:

```bash
openssl pkcs12 -export -inkey <cn>.key -in <cn>.crt -name "Tapama device <cn>" -out <cn>.p12
```

**Điều kiện để dùng được đường này** (hiện chưa đạt — xem lưu ý ngay dưới): VM 102 có `serial0: socket` và getty trên `ttyS0`; `agent: 1` trong cấu hình VM và `qemu-guest-agent` đang chạy trong OS (mục 3.3, 3.4):

```bash
qm config 102 | grep -E 'serial|agent'
qm guest cmd 102 ping
# neu thieu serial0:
qm set 102 --serial0 socket                               # roi khoi dong lai VM 102
sudo systemctl enable --now serial-getty@ttyS0.service    # chay ben trong VM 102
```

> **Lưu ý — cách đang dùng (07/10/2026):** `qm terminal` và `qm guest exec` **chưa dùng được**. Hiện cấp chứng chỉ bằng cách: cắm USB vào host Proxmox → `scp` CSR tới VM 102 qua **cổng 22** → ký → `scp` chứng chỉ ngược về → USB. **Không tắt Proxmox Firewall** — rule của VM 102 vốn cho SSH từ `10.0.10.11`. Cách này chấp nhận được vì chỉ dữ liệu công khai đi qua, nhưng buộc VM 102 giữ một cổng quản trị mở. Khi guest agent chạy được, chuyển sang quy trình trên và bỏ rule SSH của VM 102.

#### Gia hạn (hiện tại) — dựa trên chứng chỉ đang còn hạn

```bash
step ca renew <cn>.crt <cn>.key --mtls=false \
  --ca-url https://devca.tapama.cloud \
  --root tapama_root_ca.crt     # root của chứng chỉ SERVER (Tapama Root CA) — TLS kết thúc ở Nginx
```

- `--mtls=false`: CLI xác thực bằng một token ký bởi private key của chứng chỉ đang dùng, đặt trong header HTTP — cơ chế Smallstep thiết kế cho trường hợp step-ca đứng sau proxy tầng 7.
- Nginx (`devca.conf`) chỉ chuyển tiếp `POST /renew` và `/1.0/renew`; mọi đường dẫn khác trả 404. **Không publish** `/provisioners` (trả về khóa JWK đã mã hóa của provisioner, có thể bị dò mật khẩu offline) hay `/sign`.
- step-ca kiểm: chữ ký token, chứng chỉ chain về Device Root, còn hạn, chưa bị thu hồi; rồi cấp chứng chỉ mới **cùng key, cùng subject và extension** (giữ `crlDistributionPoints` — kiểm bằng `openssl x509 -in <cn>.crt -noout -ext crlDistributionPoints`).
- Sau khi gia hạn: đóng gói lại `.p12`, xóa bản cũ trong trình duyệt, nạp bản mới, khởi động lại Firefox. Có thể tự động hóa bằng script + timer trên laptop (runbook mục 5.7).
- **Chỉ gia hạn được khi chứng chỉ còn hạn.** Quá hạn hoặc bị thu hồi → quay về quy trình cấp mới.

#### 🔜 Sẽ triển khai sớm — MFA (Authelia) cho bước gia hạn

**Hiện trạng:** gia hạn chỉ cần private key thiết bị. Ai lấy được file key (mã độc trên laptop, bản sao `.p12`, kho khóa Firefox không đặt Primary Password) có thể tự gia hạn mãi — biến một vụ lộ key vốn có thời hạn (≤ 90 ngày) thành vô thời hạn cho tới khi bị phát hiện và thu hồi. Site quản trị đòi **thiết bị + người dùng**, còn gia hạn chỉ đòi **thiết bị** — hai bên không cân xứng. BeyondCorp yêu cầu kiểm tra lại ở mỗi lần gia hạn: *"checks are also enforced as certificates are renewed periodically"*.

**Thiết kế đã chuẩn bị** (runbook mục 5.8; logic `renew-gate` đã chạy thử, chưa triển khai):

1. Script gia hạn mở trình duyệt tới `https://devca.tapama.cloud/approve`. Nginx đòi chứng chỉ thiết bị hiện tại (mTLS + CRL) → Authelia đòi mật khẩu + TOTP (`two_factor`) → dịch vụ `renew-gate` kiểm CN thiết bị có thuộc đúng user Authelia trong sổ đăng ký không → mở "cửa sổ gia hạn" 10 phút cho **đúng serial** này.
2. Người dùng xác nhận trong terminal → `step ca renew --mtls=false`. Nginx `auth_request` hỏi `renew-gate`: serial trong token có cửa sổ mở không → cho qua **một lần**. step-ca vẫn tự kiểm chữ ký, hạn, thu hồi.
3. Đóng gói `.p12`, nạp vào Firefox.

**Thành phần cần thêm:** dịch vụ `renew-gate` (khoảng 100 dòng Python thư viện chuẩn, chỉ nghe `127.0.0.1:9100`, không giữ khóa hay mật khẩu); sổ đăng ký `/etc/renew-gate/devices` (CN → user Authelia); trong `devca.conf`: `ssl_verify_client optional`, `location = /approve`, và `auth_request` cho `/renew`; rule Authelia `two_factor` cho `devca.tapama.cloud` đường dẫn `^/approve$`; script laptop mới.

**Cần chuẩn bị trước khi làm:** chép đúng các dòng Authelia đang dùng trong `wazuh.conf` sang `devca.conf` (cần biến `$user` lấy từ Authelia); cân nhắc rút ngắn thời gian sống phiên Authelia nếu muốn bước approve luôn hỏi lại mật khẩu.

**Kiểm thử chấp nhận (ghi vào báo cáo):**

| # | Tình huống | Kỳ vọng |
|---|---|---|
| R1 | `step ca renew` khi chưa approve | 403 |
| R2 | Approve rồi renew trong 10 phút | Chứng chỉ mới |
| R3 | Renew lần hai trong cùng cửa sổ | 403 (cửa sổ dùng một lần) |
| R4 | Mở `/approve` không có chứng chỉ thiết bị | 403 trước khi tới Authelia |
| R5 | Approve bằng tài khoản không sở hữu thiết bị | 403 |
| R6 | Renew bằng chứng chỉ đã thu hồi | step-ca từ chối |

#### Thu hồi thiết bị (quy trình sự cố)

```bash
# 1. VM 102 — serial dạng THẬP PHÂN (sổ đăng ký)
step ca revoke <serial-thap-phan> --reason "<ly do>" \
  --ca-url https://10.0.10.21:9001 --root /etc/step-ca-device/certs/root_ca.crt
# 2. Nginx — không chờ timer
sudo /usr/local/sbin/refresh-device-crl.sh && journalctl -t device-crl --since "-1h" --no-pager
# 3. Cắt phiên đang mở — RESTART, không phải reload
sudo systemctl restart nginx
```

`reload` chỉ áp CRL cho kết nối mới: WebSocket Guacamole/noVNC giữ tới 3600s, và trình duyệt có thể resume phiên TLS (`ssl_session_timeout 1d`) mà không xác thực lại chứng chỉ. Sau đó: đổi mật khẩu + TOTP Authelia của người giữ máy, cập nhật sổ đăng ký.

#### Sổ đăng ký thiết bị

Không chứa key. Nginx ghi serial dạng **hex**; `step ca revoke` cần dạng **thập phân** — ghi cả hai.

| CN | Người giữ | Serial (hex) | Serial (thập phân) | Trạng thái | Ghi chú |
|---|---|---|---|---|---|
| `vamamurin` | *(điền)* | *(ẩn trong bản công khai)* | *(ẩn)* | Thu hồi 02/10/2026 | Bản đầu, thiếu `crlDistributionPoints` (6.12) |
| `vamamurin` | *(điền)* | *(điền)* | *(điền)* | Còn hạn — đã được thay | Ký lại cùng CSR, 02/10 |
| `vamamurin` | *(điền)* | *(điền)* | *(điền)* | **Đang dùng** | Gia hạn qua `devca` |

Lấy serial: `openssl x509 -in <cn>.crt -noout -serial -enddate` (hex), `python3 -c "print(int('<HEX>',16))"` (thập phân). Kiểm một serial đã nằm trong CRL (trên Nginx, hỏi thẳng CRL của intermediate): `curl -s --cacert /etc/nginx/ca/device-root-ca.crt https://10.0.10.21:9001/1.0/crl | openssl crl -inform DER -noout -text | grep -i <HEX>`.

**Khuyến nghị:** cấp chứng chỉ cho ít nhất **hai thiết bị** khác nhau, để mất một máy không đồng nghĩa với phải dùng break-glass.

#### Giới hạn còn lại của trụ "Thiết bị"

- **Key thiết bị là file, chưa gắn phần cứng.** Đang có nhiều bản sao: file `.key`, các file `.p12`, kho khóa của Firefox (`key4.db`, lấy ra được nếu chưa đặt Primary Password). Việc nên làm ngay: mã hóa toàn đĩa laptop (LUKS), đặt Primary Password cho Firefox, gom key vào một thư mục quyền 700 và `shred` bản thừa. Lâu dài: key trong TPM (`tpm2-pkcs11` cho Firefox) — đúng yêu cầu của BeyondCorp.
- **Gia hạn chưa có MFA** — mục "Sẽ triển khai sớm" ở trên.
- **Thu hồi chỉ áp cho kết nối mới** — phải `restart` Nginx khi có sự cố thật.
- **Rule Wazuh cho log `mtls` và `device-crl`** (runbook mục 9: rule 100300–100302) — ⚠️ cần xác nhận đã nạp và đã kiểm bằng `wazuh-logtest`.

---

### Giai đoạn 2 — Teleport thay thế SSH truyền thống

> *Ghi chú bản công khai:* kế hoạch Teleport dưới đây **đã được thay** bằng SSH CA + Authelia OIDC + bastion qua đường hầm mTLS — xem [`runbooks/ssh-ca-bastion.md`](runbooks/ssh-ca-bastion.md) (mục 0.2 nêu lý do).

**Mục tiêu:** loại bỏ credential dài hạn, chấm dứt phụ thuộc noVNC.
**Ước lượng:** 1–2 ngày.
**Máy thực hiện:** VMID 103 `teleport-proxy-01` (10.0.10.20)

| Vấn đề hiện tại | Cách Teleport xử lý |
|---|---|
| `authorized_keys` là credential vĩnh viễn | SSH CA cấp chứng chỉ sống 8 giờ; node dùng `TrustedUserCAKeys` |
| noVNC không copy được, lỗi hiển thị | `tsh ssh <node>` cho terminal gốc, copy/paste bình thường |
| Guacamole phải copy qua side tab | Không còn dùng Guacamole cho luồng admin |

#### Kiến trúc triển khai

- Teleport Proxy tại `10.0.10.20:3080`, publish qua Nginx tại `ssh.tapama.cloud` với mTLS bật.
- Agent trên mỗi VM chạy chế độ **reverse tunnel** — agent chủ động quay ra Proxy.

> **Hệ quả quan trọng:** không VM nào cần mở cổng 22 vào. Chặt hơn mô hình bastion, giữ nguyên micro-segmentation ở VLAN 30.

Sau khi agent hoạt động, **rule pfSense #8 và #9** (Guacamole → DMZ 22/3389) có thể siết lại hoặc bỏ, tùy việc còn giữ Guacamole cho tenant hay không.

> **🆕 Cập nhật mới nhất — 07/10/2026 — Hai điểm thiết kế phải giải quyết trước khi làm** *(phân tích, chưa thử nghiệm)*
>
> 1. **Reverse tunnel đi theo chiều đang bị chặn.** Agent ở DMZ phải chủ động kết nối về Proxy ở VLAN 10 — đúng loại luồng pfSense chặn có chủ đích (4.6 #1). Cần rule hẹp theo từng host → `10.0.10.20` (ghi rõ lý do: agent xác thực bằng join token và mTLS riêng của Teleport), hoặc đặt Proxy ở vùng edge (Giai đoạn 4). NAT reflection đang tắt nên không đi vòng qua WAN được.
> 2. **`tsh` không xuất trình chứng chỉ của Device CA.** Không thể bật `ssl_verify_client on` cho `ssh.tapama.cloud` theo kiểu site web. Hướng xử lý: chuyển tiếp tầng 4 (`stream` + `ssl_preread`) cho Teleport và chỉ áp mTLS cho giao diện web, hoặc dùng cơ chế đi qua proxy tầng 7 của Teleport — kiểm theo đúng phiên bản sẽ cài.

#### Phạm vi bản Community

| Tính năng | Community |
|---|---|
| SSH CA, chứng chỉ ngắn hạn | ✅ |
| RBAC | ✅ |
| Session recording | ✅ |
| Device Trust (TPM attestation) | ❌ (bản thương mại) |

Lớp mTLS ở Giai đoạn 1 đã phủ vai trò Device Trust cho quy mô hiện tại.

#### Tích hợp danh tính

Kết nối OIDC giữa Teleport và Authelia (10.0.10.10) để đăng nhập thống nhất. Tránh tạo silo danh tính thứ hai.

---

### Giai đoạn 3 — Audit pipeline vào Wazuh

**Mục tiêu:** biến control plane thành nguồn dữ liệu an ninh chất lượng cao.
**Ước lượng:** vài ngày. Phần tạo chiều sâu cho báo cáo.

Teleport phát audit log **JSON có cấu trúc** và ghi hình toàn bộ phiên SSH — nguyên liệu tốt hơn nhiều so với `auth.log` thô.

Công việc:

1. Viết custom decoder cho định dạng log Teleport
2. Xây correlation rule: lệnh bất thường, truy cập ngoài giờ, leo thang quyền, session dài bất thường
3. **Liên kết ngược:** Wazuh agent báo bất thường trên một thiết bị → thu hồi chứng chỉ thiết bị đó trong CRL

Điểm 3 hiện thực hóa **trụ thứ ba** — ủy quyền động theo tín hiệu, thay vì kiểm tra một lần lúc đăng nhập.

> **🆕 Cập nhật mới nhất — 07/10/2026:** nền cho điểm 3 đã có — log `mtls` (`dev_verify`, `dev_serial`, `dev_dn`), log `device-crl`, và quy trình thu hồi (cuối Giai đoạn 1). Còn thiếu: ánh xạ máy có Wazuh agent ↔ CN chứng chỉ thiết bị trong sổ đăng ký, và rule Wazuh (runbook mục 9 — cần xác nhận đã nạp).

Bổ sung: dùng **access request** của Teleport cho thao tác nhạy cảm (SSH vào node DB, quyền root) — phê duyệt just-in-time thay vì cấp sẵn.

Cân nhắc bật Snort trên `opt1` (VLAN 10) ở giai đoạn này.

---

### Giai đoạn 4 — Tách cụm Access Proxy

**Mục tiêu:** hoàn tất phân tách vật lý giữa edge và core.

Nginx + Teleport Proxy trở thành cụm edge độc lập trên phần cứng riêng; phần còn lại thuần ảo hóa.

Đồng thời: triển khai `pve-tenant` để trả lại đúng ý nghĩa vùng cho thuê. Di chuyển VMID 1001, 1002, 1005, 1006 sang node mới.

#### Lưu ý cấu hình `pve-tenant` (máy 4GB RAM)

| Hạng mục | Quyết định | Lý do |
|---|---|---|
| Storage | **LVM-thin**, tuyệt đối không ZFS | ZFS ARC mặc định chiếm ~50% RAM — mất ngay 2GB trước khi tạo VM nào |
| Loại workload | Ưu tiên **LXC** thay vì KVM | Container tốn 200–300MB thay vì 1GB → chạy được 6–8 tenant thay vì 2–3 |
| Bridge VLAN | **Chỉ khai VLAN 30 và 40** | Tenant không có đường tới VLAN quản trị ngay từ tầng bridge |
| Giao diện quản trị | NIC riêng hoặc VLAN quản trị chuyên biệt | Tách khỏi bridge mà VM sử dụng |

Đánh đổi của LXC là cách ly yếu hơn KVM. Chấp nhận được trong môi trường mô phỏng; khi có khách thuê thật cần chuyển sang KVM và nâng phần cứng.

---

## 8. Rủi ro tồn đọng

| Rủi ro | Mức độ | Biện pháp |
|---|---|---|
| **Chưa có backup tự động** | 🔴 Cao | Chưa thiết lập vzdump. Cần làm **trước** khi chuyển sang Giai đoạn 2. *Cập nhật 21/09: quản trị viên quyết định tạm hoãn. Hiện có snapshot VMID 100–103 (lưu trên cùng ổ đĩa — không thay thế backup) và backup config pfSense.* |
| **Authelia là SPOF trên Raspberry Pi** | 🔴 Cao | Thiết bị hỏng = không ai đăng nhập được. Backup cấu hình + DB người dùng (TOTP secret) ra ngoài. Cân nhắc thiết bị dự phòng đã cấu hình sẵn. |
| ~~**Chứng chỉ tự ký, không rõ vị trí và hạn**~~ | ✅ Đã giảm thiểu | *Cập nhật 21/09:* mọi site dùng chứng chỉ step-ca. Chứng chỉ cũ đã xác định vị trí, hạn 01/05/2027, giữ làm dự phòng (mục 5.5). |
| **`ue0` là USB adapter — nút thắt băng thông duy nhất** | 🟠 Cao | Toàn bộ VLAN chạy qua interface này. Bắt buộc USB 3.0. Không có dự phòng. |
| **Access Proxy là SPOF cho quyền quản trị** | 🟠 Cao | Đánh đổi cố hữu của BeyondCorp. Giữ console Proxmox làm **break-glass** — không dùng thường xuyên, nhưng để không tự khóa mình khi Teleport hỏng. *Cập nhật 07/10: với mTLS, break-glass = bàn phím/màn hình host Proxmox → (đích) `qm terminal`/`qm guest exec`; (hiện tại) SSH từ host vào VM 100 rồi khôi phục `<site>.conf.pre-mtls`.* |
| **Proxmox single-node, không HA** | 🟡 Trung bình | Chấp nhận giai đoạn hiện tại. Hướng mở rộng: Cluster + Ceph (tối thiểu 3 node). |
| **Wazuh chạy sát ngưỡng tài nguyên** | 🟡 Trung bình | Không bật thêm module. Ưu tiên nâng RAM khi có ngân sách. |
| **Snort chạy IDS không phải IPS** | 🔵 Thấp | `blockoffenders = off`. Lựa chọn hợp lý cho môi trường thực nghiệm — cần nêu rõ trong báo cáo. |
| **VLAN 10 không có NIDS** | 🔵 Thấp | Cân nhắc bật Snort trên `opt1` ở Giai đoạn 3. |
| **Root CA key** | 🔴 Cao *(khi triển khai)* | Phải offline tuyệt đối. Quy trình cất giữ cần văn bản hóa riêng. *Cập nhật 21/09: đã tạo offline, cất USB mã hóa. Còn thiếu: bản USB thứ hai và văn bản quy trình.* *Cập nhật 07/10: thêm `Tapama Device Root CA` key và thư mục `crl-root/` — cùng yêu cầu cất giữ; vẫn thiếu bản USB thứ hai.* |

> **📌 Cập nhật — 21/09/2026 — Rủi ro mới**
>
> | Rủi ro | Mức độ | Biện pháp |
> |---|---|---|
> | **step-ca là phụ thuộc của mọi chứng chỉ** | 🟠 Cao | VM 102 tắt hoặc hỏng → gia hạn thất bại âm thầm, mọi site hết hạn cùng lúc. Đặt `onboot = Yes`, thêm giám sát hạn chứng chỉ vào Wazuh, giữ chứng chỉ cũ làm đường lùi. |
> | **pfSense WebGUI chỉ có 2 PHP worker** | 🟡 Trung bình | Là mắt xích yếu nhất trong chuỗi proxy (mục 6.7). Cân nhắc nâng `max_procs`. |
> | **Đường break-glass pfSense phụ thuộc anti-lockout trên LAN** | 🟡 Trung bình | LAN không còn rule người dùng. Không được bật `noantilockout`. pfSense là máy vật lý, serial console đang tắt — ngoài đường LAN chỉ còn bàn phím/màn hình trực tiếp. |
> | **DNS nội bộ khai tay từng tên** | 🔵 Thấp | Quên Host Override → site mới không vào được và không xin được chứng chỉ. Đưa vào quy trình tạo site mới. |
> | **Site khách thuê không có IAP** | 🔵 Thấp *(có chủ đích)* | Phụ thuộc bảo mật của chính ứng dụng. Cập nhật thường xuyên, cân nhắc rate limit. |
> | **SSH trên Nginx mở cho mọi nguồn trong VLAN 10** | 🟠 Cao *(nếu chưa sửa)* | Xem 4.4 "Cần xác nhận". |

> **🆕 Cập nhật mới nhất — 07/10/2026 — Rủi ro mới**
>
> | Rủi ro | Mức độ | Biện pháp |
> |---|---|---|
> | **CRL hết hạn khóa toàn bộ quản trị** | 🟠 Cao | CRL Device Root hết hạn **02/10/2027 09:33 UTC** → đặt lịch ký lại offline trước ngày này. CRL intermediate hạn 7 ngày, làm mới mỗi giờ; `step-ca-device` tắt quá 7 ngày = khóa. Theo dõi log `device-crl` (cảnh báo khi còn < 72 giờ) qua Wazuh. Break-glass: comment `ssl_crl` trong snippet rồi reload. |
> | **Gia hạn chỉ cần private key thiết bị** | 🟠 Cao | Key bị lộ → gia hạn vô thời hạn tới khi bị thu hồi. **Sẽ triển khai sớm** MFA cho bước gia hạn (mục 7). |
> | **Cổng switch nhận tag VLAN 10, DHCP VLAN 10 cấp IP** | 🟠 Cao | 4.6 #9 — giới hạn VLAN theo cổng, tắt DHCP VLAN 10; lâu dài 802.1X. |
> | **Key thiết bị là file, nhiều bản sao** | 🟡 Trung bình | Mã hóa toàn đĩa, Primary Password cho Firefox, gom key một chỗ; lâu dài TPM. |
> | **Đường không qua mạng chưa dùng được** | 🟡 Trung bình | Cấp mới và break-glass vào VM 100/102 vẫn qua SSH từ host. Giữ SSH giới hạn nguồn `10.0.10.11` tới khi `qm terminal` / `qm guest exec` chạy được. |
> | **Hai intermediate key trên cùng VM 102** | 🔵 Thấp *(chấp nhận)* | Chiếm VM 102 = có cả hai; root offline nên khôi phục được. Backup mã hóa `/etc/step-ca` và `/etc/step-ca-device`. |
> | **Endpoint `/renew` công khai** | 🔵 Thấp *(chấp nhận)* | Chỉ một đường dẫn, rate limit, đòi chữ ký bằng key thiết bị hợp lệ. Giữ step-ca cập nhật vì mã xử lý token chạy trước bước xác thực. |
> | **Thu hồi chỉ áp cho kết nối mới** | 🔵 Thấp | Sự cố thật → `systemctl restart nginx` (không phải reload). |
> | ~~**`step-ca-01` đặt `onboot = No`**~~ | ✅ Đã xử lý | `onboot = Yes` từ 02/10/2026. |

---

## 9. Việc cần làm ngay khi tiếp nhận

*Cập nhật trạng thái — 07/10/2026.* Mục đánh dấu 🆕 là việc mới của bản 2.2.

### Ưu tiên 1 — An ninh

- [x] Xóa pfSense rule #16, #17 (VLAN30 → 10.0.10.13:22/3389) — *18/09*
- [x] Siết pfSense rule #22 (VLAN40 → Internet) về repo cụ thể hoặc đóng hẳn — *đã vô hiệu hóa 18/09*
- [x] Bổ sung Proxmox Firewall cho VMID 102, 103, 1005, 1006 — *18/09*
- [ ] Xác nhận ánh xạ VMID ↔ block firewall ở mục 4.4 — *còn một block chưa xác định VM*
- [x] Xóa rule "Default allow LAN to any" (IPv4, IPv6) — *18/09*
- [x] Xóa rule `10.0.10.10 → any` của Authelia — *18/09*
- [x] Xóa rule `VLAN30 → VLAN40:3306` — *18/09*
- [ ] Giới hạn SSH trên VMID 100 về `-source 10.0.10.11` — *giữ cổng 22 (không bỏ) cho tới khi `qm terminal` / `qm guest exec` chạy được, xem 4.4*
- [ ] Sửa ký tự `|` thừa và khai tường minh `policy_in` ở các block tenant
- [ ] Xác nhận tenant không cần CSDL tập trung sau khi xóa rule 3306
- [x] 🆕 Device CA riêng + mTLS bắt buộc ở site quản trị — *02–07/10*
- [ ] 🆕 **Triển khai MFA (Authelia) cho bước gia hạn chứng chỉ thiết bị** — *sẽ triển khai sớm, mục 7*
- [ ] 🆕 Giới hạn VLAN thành viên theo từng cổng switch; tắt DHCP VLAN 10 (4.6 #9, #10)
- [ ] 🆕 Laptop admin: mã hóa toàn đĩa, Primary Password cho Firefox, gom và xóa bản sao key thiết bị
- [ ] 🆕 Bật mã hóa cho file backup config pfSense (4.6 #11)

### Ưu tiên 2 — Vận hành

- [ ] Thiết lập lịch vzdump cho toàn bộ VM, đặc biệt control plane — *tạm hoãn theo quyết định quản trị viên*
- [ ] Backup cấu hình và DB người dùng của Authelia (Raspberry Pi)
- [ ] 🆕 Backup mã hóa `/etc/step-ca` và `/etc/step-ca-device` ra ngoài VM 102
- [x] Xác định vị trí `tapama.key`, kiểm tra ngày hết hạn chứng chỉ, đặt nhắc nhở — *hạn 01/05/2027, xem 5.5*
- [x] Xác nhận subdomain cho 10.0.30.52 và 10.0.30.56 — *`flux`, `overleaf`*
- [x] Đặt `onboot = Yes` cho VM 102 `step-ca-01` — *02/10*
- [ ] **Xác nhận `certbot.timer` + hook reload Nginx đã gia hạn thành công** — *gấp: hạn khoảng 18–21/10, xem 5.5*
- [ ] Cài root CA trên mọi máy admin (kể cả Firefox)
- [ ] Xác nhận `client_max_body_size` chỉ còn ở 3 nơi (mục 5.4)
- [ ] Tạo bản USB thứ hai cho root key — nay gồm cả **Device Root key** và `crl-root/` — và văn bản hóa quy trình cất giữ
- [ ] Ghi nhận nguyên nhân sự cố Guacamole 17/09 (mục 6.10)
- [ ] 🆕 Đặt lịch nhắc ký lại CRL Device Root trước **02/10/2027**
- [ ] 🆕 Làm cho `qm terminal` / `qm guest exec` chạy được trên VM 100 và VM 102; chạy thử break-glass; sau đó bỏ cổng 22 của hai VM
- [ ] 🆕 Cấp chứng chỉ cho thiết bị admin thứ hai
- [ ] 🆕 Điền đủ sổ đăng ký thiết bị (serial hex + thập phân, người giữ) — mục 7
- [ ] 🆕 Nạp rule Wazuh cho log `mtls` và `device-crl` (runbook mục 9), kiểm bằng `wazuh-logtest`
- [ ] 🆕 Xác nhận phạm vi mTLS bằng `nginx -T` (`portal`, `test`) và `flux.conf` đã trả về cấu hình khách thuê — mục 5.1

### Ưu tiên 3 — Dọn dẹp

- [x] Quyết định trạng thái VMID 1005 (thiếu rule Nginx) — publish hay tắt — *đã thêm rule; chưa có subdomain*
- [x] Thống nhất tài liệu về cổng 80 ra WAN — *xem 4.6 #3*
- [ ] Kiểm tra VMID 1003, 1004 — không có trong danh mục, xác nhận đã xóa hay bị bỏ sót
- [x] Sửa mô tả rule pfSense của 10.0.30.55 — *19/09, xác nhận qua config 25/09*
- [ ] Viết lại comment trong các file Nginx cũ theo văn phong chuẩn mực trước khi đưa vào báo cáo
- [ ] Cân nhắc đổi `proxy_buffering` về `on` trong snippet tiêu chuẩn
- [ ] Sau một chu kỳ gia hạn thành công: siết thời hạn chứng chỉ, cân nhắc bật HSTS và HTTP/2
- [ ] 🆕 Xóa hoặc ghi vào tài liệu Host Override `tenant1`, `anything` (4.6 #13)
- [ ] 🆕 Tài khoản pfSense riêng cho từng quản trị viên (4.6 #12)
- [ ] 🆕 Xác nhận trạng thái serial console của pfSense (4.6 #15)

### Việc tiếp theo của lộ trình

- [x] Giai đoạn 1, bước 6: tạo **Device CA riêng**, cấp chứng chỉ thiết bị cho máy admin — *02/10*
- [x] Giai đoạn 1, bước 7: bật `ssl_verify_client on` — thử trên `flux`, rồi các site quản trị — *02–07/10*
- [ ] 🆕 Khép lại Giai đoạn 1: MFA cho bước gia hạn; đường cấp mới qua `qm terminal` / `qm guest exec`
- [ ] Giai đoạn 2 (Teleport): giải quyết trước hai điểm thiết kế ở mục 7

---

## Phụ lục A — Lệnh thường dùng

```bash
# Tạo VM từ template
qm clone 9000 <vmid> --name <tên> --full
qm set <vmid> --memory <MB> --cores <n>
qm resize <vmid> scsi0 <size>G
qm set <vmid> --ciuser sysadmin \
  --ipconfig0 ip=10.0.10.<x>/24,gw=10.0.10.1 \
  --nameserver 10.0.10.1 --searchdomain tapama.cloud \
  --sshkeys /root/.ssh/id_ed25519.pub

# Snapshot trước thay đổi lớn
qm snapshot <vmid> <tên-snapshot>
qm rollback <vmid> <tên-snapshot>

# Backup
vzdump <vmid> --storage local --mode snapshot --compress zstd

# Kiểm tra listener
ss -lntp | grep <port>

# Kiểm chứng firewall
nc -zv -w 3 <ip> <port>

# Nginx
nginx -t && systemctl reload nginx    # reload, KHÔNG restart — giữ phiên đang mở
tail -f /var/log/nginx/error.log

# Tomcat
systemctl restart tomcat
tail -f /opt/tomcat/logs/catalina.out

# guacd debug
systemctl stop guacd && /usr/local/sbin/guacd -L debug -f

# Kiểm tra chứng chỉ
openssl x509 -in <file.crt> -noout -dates -subject -issuer

# --- Bổ sung 21/09/2026 ---

# step-ca (trên 10.0.10.21)
sudo systemctl status step-ca --no-pager
sudo journalctl -u step-ca -n 30 --no-pager
curl https://ca.tapama.cloud:9000/health
sudo -u step STEPPATH=/etc/step-ca step ca provisioner list   # LUÔN kèm STEPPATH

# Chứng chỉ (trên Nginx)
sudo certbot certificates
sudo certbot renew --force-renewal --cert-name <ten>.tapama.cloud
systemctl list-timers certbot.timer
openssl s_client -connect <ten>.tapama.cloud:443 </dev/null 2>/dev/null | openssl x509 -noout -issuer -dates

# Đường ACME challenge
curl -s http://<ten>.tapama.cloud/.well-known/acme-challenge/probe   # phải ra probe-ok

# Nginx — xem cấu hình đang chạy thật, không phải file trên đĩa
sudo nginx -T | grep -B3 -A8 "server_name <ten>"
grep -RhoE "[a-z0-9_-]+\.tapama\.cloud" /etc/nginx/sites-available/ | sort -u   # -R, không phải -r (sites-enabled là symlink)

# DNS nội bộ
getent hosts <ten>.tapama.cloud            # trên Nginx
host <ten>.tapama.cloud 127.0.0.1          # trên pfSense
unbound-checkconf /var/unbound/unbound.conf

# pfSense shell
pfctl -sr | grep "<ip>"
sockstat -4 -l | grep -E ':(443|53)'
pfSsh.php playback restartwebgui

# --- Bổ sung 07/10/2026 — Device CA / mTLS ---

# step-ca-device (trên 10.0.10.21)
sudo systemctl status step-ca-device --no-pager
curl --cacert /etc/step-ca-device/certs/root_ca.crt https://10.0.10.21:9001/health
curl -s --cacert /etc/step-ca-device/certs/root_ca.crt https://10.0.10.21:9001/1.0/crl \
  | openssl crl -inform DER -noout -issuer -lastupdate -nextupdate
sudo -u step STEPPATH=/etc/step-ca-device step ca provisioner list   # LUÔN kèm STEPPATH

# Ký CSR thiết bị / thu hồi (trên VM 102; serial thu hồi ở dạng THẬP PHÂN)
step ca sign <cn>.csr <cn>.crt --provisioner devices-admin --not-after 2160h \
  --ca-url https://10.0.10.21:9001 --root /etc/step-ca-device/certs/root_ca.crt
step ca revoke <serial> --reason "<ly do>" \
  --ca-url https://10.0.10.21:9001 --root /etc/step-ca-device/certs/root_ca.crt

# CRL và mTLS (trên Nginx — server chạy UTC, dùng mốc --since tương đối)
sudo /usr/local/sbin/refresh-device-crl.sh && journalctl -t device-crl --since "-1h" --no-pager
systemctl list-timers device-crl-refresh.timer
openssl verify -crl_check_all -CAfile /etc/nginx/ca/device-ca-bundle.pem \
  -CRLfile /etc/nginx/ca/device-crl.pem <cn>.crt              # phải ra: OK
sudo nginx -T 2>/dev/null | grep -E "^\s*server_name|ssl_verify_client"
sudo tail -n 5 /var/log/nginx/wazuh.access.log                # dev_verify / dev_serial / dev_dn

# Trên laptop (Arch: step-cli)
step-cli ca renew <cn>.crt <cn>.key --mtls=false \
  --ca-url https://devca.tapama.cloud --root <tapama_root_ca.crt>
openssl x509 -in <cn>.crt -noout -serial -enddate
python3 -c "print(int('<SERIAL_HEX>',16))"                    # hex (log Nginx) -> thập phân (step ca revoke)

# Đường không qua mạng (shell vật lý của host Proxmox)
qm guest cmd <vmid> ping
qm terminal <vmid>                                            # thoát: Ctrl+O
qm guest exec <vmid> -- <lệnh>
```

## Phụ lục B — Bảng tra cứu IP nhanh

| IP | Thiết bị | Loại |
|---|---|---|
| 192.168.1.50 | pfSense WAN | Vật lý |
| 10.0.1.1 | pfSense LAN (`ue0`) — đường break-glass qua anti-lockout | Vật lý |
| 10.0.10.1 | Gateway VLAN 10 | Vật lý |
| 10.0.10.2 | Switch quản lý | Vật lý |
| 10.0.10.10 | Authelia (Raspberry Pi) | **Vật lý** |
| 10.0.10.11 | pve-control (Proxmox node) | **Vật lý** |
| 10.0.10.12 | nginx-prod-01 (VMID 100) | Ảo |
| 10.0.10.13 | apache-guacamole-01 (VMID 101) | Ảo |
| 10.0.10.20 | teleport-proxy-01 (VMID 103) — *nay là `ssh-gw-01`* | Ảo |
| 10.0.10.21 | step-ca-01 (VMID 102) — Server CA (ACME) `:9000`, tên `ca.tapama.cloud`; Device CA `:9001` (gọi bằng IP; gia hạn từ ngoài qua `devca.tapama.cloud` → Nginx) | Ảo |
| 10.0.20.1 | Gateway VLAN 20 | Vật lý |
| 10.0.20.10 | Wazuh Server | **Vật lý** |
| 10.0.30.1 | Gateway VLAN 30 | Vật lý |
| 10.0.30.51 | Ela-studio-web-host (VMID 1001) | Ảo |
| 10.0.30.52 | Flux-web-host (VMID 1002) | Ảo |
| 10.0.30.55 | host-CMS-beacon (VMID 1005) | Ảo |
| 10.0.30.56 | host-overleaf-opensrc (VMID 1006) | Ảo |
| 10.0.40.1 | Gateway VLAN 40 | Vật lý |
| 10.0.40.13 | mariadb-tenant-01 (VMID 401) | Ảo |

---

*Hết tài liệu.*

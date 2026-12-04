# Sự cố 04/12/2026 — Authelia từ chối mọi lần đăng nhập rồi ngừng hẳn, site quản trị trả 500

> **Trạng thái:** đã khôi phục 04/12 16:31. Nguyên nhân trực tiếp đã xác định bằng log; nguyên nhân gốc (ổ đĩa của Pi ngừng ghi được do thiếu nguồn) là **giả thuyết mạnh**, còn mở các điểm ở mục 6.
> **Ảnh hưởng:** khoảng 2 giờ 27 phút (14:04 → 16:31), toàn bộ đường quản trị: site `pfsense`, `proxmox`, `wazuh`, `portal` và việc xin chứng chỉ SSH (`ssh-login` cần Authelia). Site khách thuê không đặt sau Authelia (`flux`, `ela`, `overleaf`) không bị ảnh hưởng.
> **Giờ:** trong tài liệu là giờ Việt Nam (+07). Log Nginx và log của Pi ghi **UTC** (chậm 7 giờ); cảnh báo Wazuh ghi +07. IP public trong bằng chứng đã thay bằng `<ip-public-N>`; serial chứng chỉ thiết bị → `<device-serial-N>`; tham số OIDC dùng một lần (`state`, `nonce`, `code_challenge`, `consent_id`) → `<redacted>`; mã dự án Overleaf → `<project-id>`.

## 1. Triệu chứng

- Hai quản trị viên đăng nhập Authelia đều bị báo sai mật khẩu, dù nhập đúng.
- Một người thử "quên mật khẩu"; từ đó trang đăng nhập không mở được nữa và các site quản trị trả **500 Internal Server Error**.
- `flux.tapama.cloud` vẫn vào bình thường.
- Khởi động lại Raspberry Pi → đăng nhập được ngay.

## 2. Dòng thời gian

| Giờ (+07) | Sự kiện | Bằng chứng |
|---|---|---|
| 03/12 17:59:38 | Dòng log cuối cùng Authelia còn ghi được xuống đĩa. Từ đây tới khi Pi khởi động lại, **không có dòng log nào**, kể cả các lần đăng nhập thất bại bên dưới | `pi/authelia-0312-0412.log` |
| 03/12 19:11:17 | Mốc đồng hồ cuối cùng hệ thống lưu xuống đĩa. Pi không có đồng hồ phần cứng (`RTC time: n/a`), nên lần khởi động sau bắt đầu từ đúng mốc này (journal: *first entry* `2026-12-03 12:11:17 GMT`) | `pi/reboot-history.txt`, `pi/time.txt` |
| 04/12 07:00:10 | Wazuh agent trên Pi báo **dừng** (rule 506) và không gửi gì nữa cho tới khi Pi khởi động lại | `wazuh/alerts-0412.jsonl` dòng 1 |
| 14:04:24 | Quản trị viên thứ nhất chạy `ssh-login`; trang đăng nhập Authelia tải bình thường (HTTP 200) | `nginx/auth.access-0412.log` |
| 14:04 – 14:11 | **9 lần `POST /api/firstfactor` → 401** từ hai quản trị viên (`<ip-public-1>`, `<ip-public-2>`). Wazuh rule 100120 ghi đủ 9 lần nhưng chưa tới ngưỡng chặn của 100121 (10 lần / 30 s) → **không có IP nào bị chặn** | `nginx/auth.access-0412.log`, `wazuh/alerts-0412.jsonl` dòng 2–11 |
| 14:11:54 | Quản trị viên thứ hai bấm quên mật khẩu: `POST /api/reset-password/identity/start` → Nginx báo `upstream prematurely closed connection` (**502**). Tiến trình Authelia chết giữa request | `nginx/error-0412.log` dòng 2 |
| 14:11:58 → | Mọi kết nối tới `10.0.10.10:9091` bị `Connection refused`: cổng không còn tiến trình nghe. Site quản trị: `auth request unexpected status: 502` → Nginx trả **500** | `nginx/error-0412.log`, `nginx/proxmox.access-0412-khac-200.log` |
| 16:22 – 16:27 | Quản trị viên thứ nhất thử lại: `ssh-login` (OIDC discovery) và `proxmox` → 502/500 | như trên |
| 16:30:45 | Pi khởi động lại bằng cách **rút điện**. Kernel: `orphan cleanup on readonly fs` — đúng với việc ngắt điện đột ngột | `pi/reboot-history.txt`, `pi/dmesg-loc.txt` |
| 16:31:12 | Kernel: **`Undervoltage detected!`** | `pi/dmesg-loc.txt` |
| 16:31:36 | Wazuh agent trên Pi chạy lại (rule 503) | `wazuh/alerts-0412.jsonl` dòng 12 |
| 16:31:58 | Authelia `Startup complete` | `pi/authelia-0312-0412.log` |
| 16:50:40 – 16:50:58 | Đăng nhập thành công: `firstfactor` 200, TOTP 200 | `nginx/auth.access-0412.log` |
| 17:01 – 17:02 | Trong lúc điều tra: `apt` nâng cấp 14 gói `util-linux` (Wazuh ghi lại, rule 2902/2904 và 23502). Không liên quan Authelia, ghi lại cho đủ | `pi/apt-trong-luc-dieu-tra.txt` |
| 17:13 | `vcgencmd get_throttled` = **`0x50005`**: lúc đo, Pi **đang** thiếu áp và **đang** bị hạ xung | `pi/pi-nguon-nhiet.txt` |
| 17:23:54 | `ssh-login` chạy trọn luồng OIDC (`/api/oidc/token` 200) | `nginx/auth.access-0412.log` |

## 3. Phân tích

### 3.1 Vì sao mật khẩu đúng vẫn bị báo sai (14:04 – 14:11)

Trong lúc này Authelia **vẫn chạy**: trang đăng nhập, `/api/state` đều trả 200. Nhưng mọi `POST /api/firstfactor` đều trả 401, và **không lần nào được ghi vào log của Authelia** — trong khi bình thường mỗi lần đăng nhập sai sinh một dòng `Unsuccessful 1FA authentication attempt` (xem các ngày trước trong cùng file).

Hai điều này cùng chỉ về một chỗ: **Authelia không ghi được xuống đĩa**.

- Mỗi lần đăng nhập, Authelia ghi lần thử vào CSDL SQLite (`db.sqlite3`) để tính khóa tài khoản (regulation). Thao tác ghi này hỏng thì Authelia trả lời "xác thực thất bại" chung — trên giao diện trông y hệt sai mật khẩu. ⚠️ Cần xác nhận lại hành vi này trong mã nguồn Authelia 4.39.
- Log đi qua Docker → rsyslog → `/var/log/authelia.log` cũng cần ghi đĩa, nên cũng mất.

### 3.2 Vì sao chuyển sang 500 (từ 14:11:54)

Request "quên mật khẩu" cần ghi token xác minh vào CSDL và ghi thông báo ra file `notification.txt`. Tiến trình Authelia chết đúng giữa request này (`upstream prematurely closed connection`), sau đó cổng 9091 đóng hẳn (`Connection refused`).

Container đặt restart policy `unless-stopped`, nghĩa là Docker **lẽ ra phải tự chạy lại Authelia** trong vài giây. Thực tế không: `Restarts=0`, container chỉ chạy lại khi cả máy khởi động lại. Docker daemon cũng không làm được việc của nó — thêm một dấu hiệu cho thấy cả hệ thống, không riêng Authelia, đang kẹt ở thao tác ghi đĩa.

Với các site quản trị, Nginx hỏi Authelia qua `auth_request`. Subrequest nhận 502, Nginx chuyển thành **500** cho người dùng (`auth request unexpected status: 502`).

### 3.3 Vì sao Pi không ghi được đĩa — giả thuyết

| Dấu hiệu | Ý nghĩa |
|---|---|
| `throttled=0x50005`, kernel `Undervoltage detected!` | Pi thiếu nguồn, và **vẫn đang** thiếu sau khi khôi phục |
| Hệ điều hành chạy từ ổ USB (`root=/dev/sda2`) | Thiếu nguồn trên Pi rất hay làm ổ USB chập chờn hoặc treo I/O |
| Log Authelia dừng từ 03/12 17:59, mốc đồng hồ lưu cuối 03/12 19:11 | Việc ghi đĩa ngừng từ tối 03/12, trong khi tiến trình vẫn chạy trên RAM |
| Wazuh agent dừng lúc 07:00 04/12 | Có thể agent dừng vì không ghi được hàng đợi của nó; ⚠️ chưa có log để xác nhận |
| Docker không tự chạy lại container dù restart policy là `unless-stopped` | Docker daemon cũng không hoạt động bình thường |

**Kết luận tạm:** Pi thiếu nguồn kéo dài → ổ USB chứa hệ điều hành ngừng ghi được từ tối 03/12 → Authelia vẫn phục vụ được trang tĩnh nhưng mọi thao tác cần ghi CSDL đều hỏng → đăng nhập bị từ chối → request "quên mật khẩu" làm tiến trình chết → mất hẳn đường quản trị tới khi khởi động lại máy.

### 3.4 Đã loại trừ

| Khả năng | Vì sao loại |
|---|---|
| Mật khẩu thật sự sai, hoặc ai đó sửa danh sách người dùng | Hai người cùng bị; `users_database.yml` sửa lần cuối 27/10, `configuration.yml` 07/11 (`pi/config-ls.txt`); sau khởi động lại đăng nhập được bằng chính mật khẩu đó |
| Tài khoản bị khóa do đăng nhập sai nhiều lần (regulation) | Không giải thích được việc log trống, việc tiến trình chết và lỗi 500 |
| Wazuh tự chặn IP quản trị viên | Rule 100121 không kích hoạt, không có rule 651 (`firewall-drop`) |
| Đầy đĩa, lệch giờ, hết RAM | `/` dùng 29%, đồng hồ đồng bộ, RAM còn trống (`pi/df.txt`, `pi/time.txt`, `pi/free.txt`) |
| Nginx hoặc mạng | `flux` vẫn chạy; Nginx tới được Pi (lỗi là `Connection refused`, không phải timeout) |

## 4. Xử lý đã làm

- Khởi động lại Raspberry Pi bằng cách rút điện lúc 16:30. Authelia chạy lại từ 16:31:58, đăng nhập bình thường từ 16:50.
- Thu bằng chứng trên Pi, Nginx và Wazuh trước khi thay đổi gì thêm.

## 5. Bài học

1. **Hỏng âm thầm nguy hiểm hơn hỏng hẳn.** Authelia "sống" nhưng từ chối mọi người, và cả team đọc thành sai mật khẩu. Thao tác tự nhiên tiếp theo — quên mật khẩu — lại chính là thứ làm nó chết hẳn.
2. **Không có cảnh báo nào kêu.** Wazuh có ghi agent dừng lúc 07:00 (mức 3) và 9 lần 401 (mức 5), nhưng không có rule nào đủ mức để báo người. Team biết sự cố khi không đăng nhập được, 7 giờ sau dấu hiệu đầu tiên.
3. **Mất bằng chứng do journal không lưu xuống đĩa.** Toàn bộ log kernel và hệ thống của lần chạy trước khi khởi động lại đã mất; dòng thời gian phải ghép lại từ Nginx và Wazuh.
4. **Authelia trên một chiếc Pi là điểm hỏng duy nhất** của mọi đường quản trị, gồm cả đường cấp chứng chỉ SSH.

## 6. Việc cần làm

| # | Việc | Mức | Trạng thái |
|---|---|---|---|
| 1 | Sửa nguồn cho Pi: adapter chuẩn đủ dòng, cáp ngắn và tốt; cấp nguồn riêng cho ổ USB qua hub có nguồn nếu cần. Kiểm `vcgencmd get_throttled` = `0x0` sau vài ngày chạy | 🔴 | Mở |
| 2 | Backup Authelia (cấu hình + `db.sqlite3` chứa TOTP) ra ngoài Pi, mã hóa. Các file `.bak` hiện nằm cùng ổ với bản gốc nên không tính | 🔴 | Mở |
| 3 | Lưu journal xuống đĩa (`/var/log/journal`) | 🟠 | Mở |
| 4 | Cảnh báo Wazuh mức cao cho: agent `authelia-pi` dừng hoặc mất kết nối; Nginx `auth request unexpected status` / `connect() failed … 10.0.10.10:9091`; kernel `Undervoltage`; nhiều 401 ở `/api/firstfactor` từ nhiều IP trong thời gian ngắn | 🟠 | Mở |
| 5 | Theo dõi bên ngoài Pi: restart policy (`unless-stopped`) không cứu được khi chính Docker daemon kẹt, nên cần một bên ngoài phát hiện Authelia chết (cảnh báo ở #4) hoặc watchdog phần cứng của Pi tự khởi động lại máy khi hệ thống treo | 🟠 | Mở |
| 6 | Thiết bị dự phòng cho Authelia, hoặc ít nhất quy trình khôi phục từ backup đã chạy thử | 🟠 | Mở |
| 7 | Dọn các khóa cấu hình lỗi thời (`jwt_secret`, `server.host/port/path`, `session.domain`) trước Authelia 5.0 | 🔵 | Mở |
| 8 | Sửa tên file mã xác minh trong kịch bản laptop: file thật là `notification.txt` | 🔵 | ✅ Xong |

**Câu hỏi còn mở:** Wazuh agent dừng lúc 07:00 vì sao? Log của agent (`/var/ossec/logs/ossec.log`) trong khoảng đó không còn: nếu ổ đĩa đã ngừng ghi từ tối 03/12 thì log đó chưa bao giờ được ghi xuống.

## 7. Bằng chứng

| File | Nội dung |
|---|---|
| `evidence/nginx/auth.access-0412.log` | Mọi request tới `auth.tapama.cloud` ngày 04/12 (UTC) |
| `evidence/nginx/error-0412.log` | Lỗi Nginx ngày 04/12 (UTC): `prematurely closed`, `Connection refused`, `auth request unexpected status: 502` |
| `evidence/nginx/proxmox.access-0412-khac-200.log` | Các request tới `proxmox` không trả 200 (302 chuyển hướng, 500 lỗi) |
| `evidence/nginx/proxmox-ma-trang-thai-theo-gio.txt` | Số request `proxmox` theo giờ và mã trạng thái |
| `evidence/wazuh/alerts-0412.jsonl` | Cảnh báo Wazuh 04/12 liên quan agent `authelia-pi` và rule 100120/100121/651 (+07). Từ 16:51 là thao tác điều tra của quản trị viên |
| `evidence/pi/` | Trạng thái Pi thu lúc 16:58 – 17:15: lịch sử khởi động, kernel, nguồn, đĩa, RAM, giờ, Docker, giờ sửa file cấu hình, log Authelia từ 03/12 |

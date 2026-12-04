# Bổ sung tài liệu bàn giao — bản 2.3 (21/10/2026)

> **Tài liệu gốc:** [`01-ban-giao-he-thong.md`](01-ban-giao-he-thong.md) bản 2.2 (07/10/2026). File này chứa toàn bộ nội dung mới của bản 2.3, sắp theo **số mục của tài liệu gốc**, để gộp vào đó dưới dạng các khối **🆕 Cập nhật mới nhất — 21/10/2026** như quy ước đọc tài liệu.
> **Nguồn:** runbook `runbooks/pnetlab.md` bản 1.6; config pfSense `config-pfSense.home.arpa-20261020130539.xml` (20/10, đối chiếu rule); log Nginx và output do quản trị viên gửi trong đợt 20–21/10.
> **Phạm vi:** lab PnetLab tạm (VM 1010) — hạ tầng lab mạng/tấn công–phòng thủ chạy tạm trên control plane — và các phát hiện về hệ thống hiện hữu trong lúc triển khai. Trạng thái 21/10: runbook đã làm tới hết mục 9.1; **9.2 (truy cập cho cả team) và 9.3 (giám sát thin pool) chưa làm**.
> **Quy ước:** ⚠️ **Cần xác nhận** = chưa có bằng chứng trực tiếp.

| Phiên bản | Ngày | Nội dung chính |
|---|---|---|
| 2.3 | 21/10/2026 | **`pve-firewall` từng không chạy — mọi rule Proxmox Firewall vô hiệu (6.20), đã bật lại.** Lab PnetLab (VM 1010, VLAN 30) publish như site quản trị; 6 sự cố/kiến thức mới (6.15–6.20); sửa bảng 5.1 (`portal` dùng snippet tiêu chuẩn; gỡ site `test`); `client_max_body_size` cho Proxmox chuyển lên cấp `server`; rủi ro mới của lab |

---

## 0. Cảnh báo ưu tiên — mục mới

| Vấn đề | Mức độ | Chi tiết |
|---|---|---|
| **Proxmox Firewall (`pve-firewall`) chưa được bật — mọi rule cấp VM vô hiệu** | 🔴 Cao | Phát hiện qua kiểm thử P11 (21/10), đã bật lại. Trong thời gian dịch vụ tắt, **không VM nào được lớp Proxmox Firewall che** — mọi rule ở mục 4.4 chỉ nằm trên giấy, lưu lượng cùng VLAN đi tự do. Chưa rõ tắt từ khi nào. Chạy lại các lệnh `nc` ở mục 4.4 và P6–P11 runbook PnetLab; xác nhận dịch vụ tự bật khi host khởi động lại. Xem 6.20 |
| ~~**Symlink hỏng `sites-enabled/test.conf` chặn mọi `nginx -t`/reload**~~ | ✅ Đã xử lý 21/10 | Đã xóa symlink. Còn kiểm: chứng chỉ đang phục vụ khớp `certbot certificates`, CRL thiết bị đã được làm mới. Xem 6.16 |
| Rule pfSense "PnetLab - Deny all" chưa bật log | 🔵 Thấp | Bật log để kiểm thử P12 và chẩn đoán egress của PnetLab |

---

## 2. Thiết bị vật lý — bổ sung cho pfSense

> **🆕 Cập nhật mới nhất — 21/10/2026:** ngày 20/10, chép 10 GB từ host sang VM 1010 bằng `scp` làm **mất truy cập toàn hệ thống**; khởi động lại pfSense thì hồi phục. Host (VLAN 10) và VM 1010 (VLAN 30) cùng máy nhưng khác VLAN, nên mỗi byte qua `ue0` hai lần và Snort `opt3` soi cả luồng — khớp với điểm yếu đã ghi ở 6.1/6.2. Không lấy được log lúc sập. Xem 6.17.

---

## 3. Máy ảo trên pve-control

### 3.1 Danh mục — thêm

| VMID | Tên | IP | VLAN | Dịch vụ | Cổng |
|---|---|---|---|---|---|
| 1010 | `pnetlab-01` | 10.0.30.60 | 30 | PnetLab 5.3.11 — **lab tạm**, chỉ chạy ở chế độ lab | 80 (chỉ Nginx vào) |

### 3.2 Cấu hình — thêm

| VMID | Tên | vCPU / RAM / Disk | onboot |
|---|---|---|---|
| 1010 | `pnetlab-01` | 6 / 9 GiB cố định / 100 GiB thin (`discard=on,ssd=1`) | **No** |

- **Chế độ lab:** `/usr/local/sbin/lab-mode on|off` tắt VM khách 1001/1002/1005/1006 rồi bật 1010, và ngược lại. Không bao giờ chạy chồng: không đủ RAM, và 1010 chạy image cố ý có lỗ hổng.
- **Nguồn gốc:** import từ OVA chính thức PNET 4.2.10, nâng offline 4.2.10 → 5.0.1 → 5.3.11 (link 5.2.7 trên trang releases đã chết). Hệ điều hành nền Ubuntu 18.04.
- **Hookscript OOM** `local:snippets/oom-adj.sh` cho 100/102/1010: PnetLab `oom_score_adj` +500 (hy sinh trước), Nginx và step-ca −500.
- **VM 102:** `allow-ksm 0` (không gộp trang với VM khác — chống side-channel KSM khi host chạy Kali/Windows).
- **Image trong VM 1010** (do người hướng dẫn lab cung cấp): Cisco IOL L2/L3, Dynamips c3725/c7200, Kali 2019.3, Metasploitable 2, pfSense CE 2.6, Windows 7. Dự kiến thêm 2 × Windows Server 2012 R2 cấu hình thấp. Image Cisco không có nguồn tải chính thức — chỉ dùng bản được cung cấp.
- ⚠️ Xóa các snapshot `fresh-import`, `pre-501`, `pre-5311` của VM 1010 nếu còn; giữ `base-*` mới nhất.
- **Ngày gỡ dự kiến:** khi kết thúc đợt lab, theo mục 10 runbook PnetLab.

---

## 4. Chính sách tường lửa

### 4.3 pfSense — bổ sung (đối chiếu config 20/10)

#### VLAN 10 (`opt1`) — thêm

| Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|
| tcp | 10.0.10.12 | 10.0.30.60:80 | Nginx → PnetLab web |
| tcp | 10.0.10.11 | 10.0.30.60:22 | Proxmox → PnetLab SSH (break-glass, chuyển file) |

#### VLAN 20 (`opt2`) — thêm

| Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|
| tcp/udp | 10.0.20.10 | pfSense(self):53 | `Allow wazuh to use pfSense DNS` — **đóng 4.6 #14** |

#### VLAN 30 (`opt3`) — thứ tự mới, đầu tab

| Thứ tự | Hành động | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|---|
| 1 | Pass | tcp/udp | 10.0.30.60 | (self):53 | PnetLab → DNS |
| 2 | Pass *(DISABLED)* | tcp/udp | 10.0.30.60 | 10.0.20.10:1514-1515 | PnetLab → Wazuh — tạm tắt |
| 3 | Pass | tcp | 10.0.30.60 | **NOT** RFC1918 : `LAB_WEB` (80, 443) | PnetLab ra Internet (web) |
| 4 | Pass | udp | 10.0.30.60 | **NOT** RFC1918 : 123 | PnetLab NTP |
| 5 | Block | any | 10.0.30.60 | any | `PnetLab - Deny all` — ⚠️ **chưa bật log** |
| … | | | | | Các rule DNS từng host; `Allow vlan30 send to soc server` (đã thêm lại, khớp bản gốc); `Allow vlan30 to internet` |

- Bốn rule PnetLab phải nằm **trên** rule "VLAN30 → Internet" (cho cả subnet ra mọi cổng) — pfSense dừng ở rule khớp đầu tiên.
- Khi bật lại rule Wazuh (thứ tự 2), thêm `OUT ACCEPT -dest 10.0.20.10 -p tcp -dport 1514:1515` vào `1010.fw` **trên** các dòng DROP.
- **Alias mới:** `LAB_WEB` = 80, 443.

### 4.4 Proxmox Firewall — thêm

| Đối tượng | Policy IN / OUT | Rules |
|---|---|---|
| **VMID 1010** pnetlab-01 | DROP / **DROP**, `macfilter: 1` | `IN ACCEPT -source 10.0.10.12 -p tcp -dport 80 # Nginx -> PnetLab web - NO DELETE`<br>`IN ACCEPT -source 10.0.10.11 -p tcp -dport 22`<br>`OUT ACCEPT -dest 10.0.30.1 -p udp/tcp -dport 53`<br>`OUT DROP -dest 10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`<br>`OUT ACCEPT -p tcp -dport 80`, `443`; `-p udp -dport 123` |

- Đây là VM đầu tiên có `policy_out: DROP` — lớp chặn thứ hai sau pfSense, và là lớp **duy nhất** tách PnetLab khỏi VM khách cùng VLAN 30.
- `macfilter: 1` làm node lab nối `Cloud0` không ra được VLAN 30.
- Rule Guacamole #7/#8 (`10.0.10.13 → VLAN30:22/3389`) phủ cả 10.0.30.60 ở tầng pfSense; `1010.fw` là lớp chặn.
- 🔴 **21/10 — `pve-firewall` đã từng không chạy** (6.20): toàn bộ bảng trên không có hiệu lực trong thời gian đó. Đã bật lại. Sau mỗi lần khởi động lại host, kiểm `pve-firewall status` → `Status: enabled/running`; và chạy lại các lệnh `nc` ở cuối mục này — đây cũng là câu trả lời cho mục "Cần xác nhận" của bản 2.2.

### 4.6 Sai lệch — cập nhật trạng thái

- **#13:** Host Override `test` và `anything` đã bị xóa (config 20/10). `tenant1` ⚠️ cần xác nhận.
- **#14:** ✅ đóng — đã có rule DNS cho Wazuh (4.3).

### 4.8 DNS nội bộ — cập nhật

- Thêm Host Override **`pnetlab.tapama.cloud` → 10.0.10.12**.
- Xóa `test`, `anything` khỏi bảng.
- VM 1010: PnetLab tự ghi `nameserver 8.8.8.8` vào `/etc/resolv.conf` (bỏ qua giá trị nhập ở trình hướng dẫn) — đã sửa tay về `10.0.30.1`. Xem 6.18.

---

## 5. Định tuyến ứng dụng (Nginx)

### 5.1 Bảng subdomain — sửa và thêm

| Subdomain | File cấu hình | Dịch vụ | Đích | Authelia | Snippet proxy | mTLS |
|---|---|---|---|---|---|---|
| `portal.tapama.cloud` | `guacamole.conf` | Guacamole | http://10.0.10.13:8080/guacamole/ | Có | **tiêu chuẩn** *(sửa — bản 2.2 ghi `stream`; thực tế 20/10 là `proxy-params.conf`)* | on |
| `pnetlab.tapama.cloud` *(mới)* | `pnetlab.conf` | PnetLab | http://10.0.30.60:80 | Có, `two_factor` | `stream` | **on** |
| ~~`test.tapama.cloud`~~ | ~~`test.conf`~~ | **Đã gỡ** | | | | |

- **`pnetlab` là site quản trị dù máy nằm ở VLAN khách thuê — có chủ đích.** VLAN quyết định máy đứng cạnh ai; ai được vào thì do mTLS + Authelia quyết định. PnetLab cho console tới Kali nên không mở kiểu site khách thuê.
- Hệ quả của `portal` dùng snippet tiêu chuẩn: upload qua Guacamole bị giới hạn **64M** (5.4), timeout 300 s.
- Gỡ site `test`: ✅ đã xóa symlink `sites-enabled/test.conf` (21/10). ⚠️ Còn `certbot delete --cert-name test.tapama.cloud` — chưa có xác nhận.

### 5.2 Cấu trúc file — thêm

```
/etc/nginx/sites-available/pnetlab.conf     → vhost PnetLab (chép từ wazuh.conf, đổi sang snippet stream)
/var/log/nginx/pnetlab.access.log (mtls) | pnetlab.error.log
```

**Quy tắc khi gỡ một site:** xóa symlink trong `sites-enabled` **trước**, rồi mới xóa file trong `sites-available`; sau đó `sudo find /etc/nginx/sites-enabled -xtype l` phải không in gì (6.16).

### 5.4 `client_max_body_size` — sửa

Ba nơi khai:

| Nơi | Giá trị |
|---|---|
| `nginx.conf` (http) | 64M |
| `overleaf.conf` (server) | 100M |
| `proxmox.conf` (**server**) | **10G** — đủ cho bộ file 10 GB của lab upload qua ISO Images (21/10) |

Snippet `proxy-params-stream.conf` **không còn** dòng `client_max_body_size 0` (dòng đó chưa bao giờ có tác dụng — xem 6.15).

**Quy tắc mới:** với site có Authelia, subrequest `location = /authelia` thừa hưởng giới hạn ở cấp `server`/`http`, nên giới hạn thật là giá trị **nhỏ hơn** giữa `location /` và `/authelia`. Giới hạn cho upload lớn **phải đặt ở cấp `server`** của site đó, không đặt trong snippet dùng chung. Không thêm gì vào `snippets/authelia.conf` (dùng chung cho pfsense, wazuh, portal, proxmox).

> Lưu ý trùng tên: `snippets/authelia.conf` là phần tích hợp `auth_request`; `sites-available/authelia.conf` là vhost công khai `auth.tapama.cloud` (không mTLS) — không sửa nhầm.

### 5.6 Kiểm chứng định tuyến — thêm

| Site | Không có chứng chỉ thiết bị | Có thiết bị, chưa đăng nhập | Ngoài giờ lab (`lab-mode off`) |
|---|---|---|---|
| `pnetlab` | 400 | 302 → `auth.tapama.cloud` | 502 |

---

## 6. Sự cố đã xử lý — mục mới

### 6.15 Upload file lớn qua `proxmox.tapama.cloud`: thanh tiến trình chạy một đoạn rồi về 0 (20/10)

**Triệu chứng:** upload OVA ~2 GB (Storage `local` → Import) chạy được một đoạn rồi quay về 0, lặp lại.

**Log (`proxmox.error.log`, mỗi lần thử cách nhau đúng 30 giây):**
```
client intended to send too large body: 2061676375 bytes ... subrequest: "/authelia"
auth request unexpected status: 413
```

**Nguyên nhân:** `location /` của Proxmox include snippet `stream` (`client_max_body_size 0`), nhưng location nội bộ `/authelia` thừa hưởng 64M từ `nginx.conf`. Nginx từ chối ngay ở subrequest xác thực, `auth_request` đổi thành 500, rồi đọc-bỏ dữ liệu tối đa 30 giây (`lingering_time`) trước khi cắt kết nối — trình duyệt gửi lại từ đầu. Dòng `0` trong snippet `stream` vì vậy chưa bao giờ có tác dụng.

**Xử lý:** bỏ `client_max_body_size 0` khỏi snippet `stream`; đặt giới hạn hữu hạn ở cấp `server` của `proxmox.conf` (5.4). File quá cỡ nay nhận 413 gọn ở `location /`, Authelia không bị gọi. Đã tái hiện và kiểm chứng trên Nginx 1.24 thử với cùng bố cục.

### 6.16 Symlink hỏng `sites-enabled/test.conf` (phát hiện 20/10)

**Phát hiện:** `tree` cho thấy `sites-enabled/test.conf → sites-available/test.conf`, nhưng file đích không còn.

**Hệ quả (đã tái hiện trên Nginx thử):** `nginx -t` báo `open() ".../test.conf" failed (2: No such file or directory)`; `nginx -s reload` (và `systemctl reload nginx`) thất bại; Nginx đang chạy vẫn phục vụ cấu hình cũ nên không ai nhận ra. Trong thời gian đó:
- hook reload của certbot hỏng — chứng chỉ gia hạn xong không được nạp;
- script `refresh-device-crl.sh` trả lại CRL cũ mỗi lần có bản mới và ghi `ERROR: nginx -t that bai voi CRL moi` — **thông báo đổ lỗi nhầm cho CRL**. CRL intermediate hạn 7 ngày; hết hạn là mọi thiết bị bị từ chối ở site quản trị.

**Xử lý:** `rm /etc/nginx/sites-enabled/test.conf`, `nginx -t && systemctl reload nginx`, chạy script CRL, so ngày hết hạn chứng chỉ đang phục vụ (`openssl s_client`) với `certbot certificates`; `certbot delete --cert-name test.tapama.cloud` vì Host Override `test` đã xóa. ✅ Đã xóa symlink 21/10. ⚠️ Còn xác nhận: `certbot delete`, chứng chỉ và CRL đã được nạp mới, và lỗi tồn tại từ bao giờ (`journalctl -t device-crl`, `journalctl -u nginx`).

**Bài học:** gỡ site = xóa symlink trước; kiểm `find /etc/nginx/sites-enabled -xtype l`. Khi script CRL báo `nginx -t that bai`, chạy `nginx -t` bằng tay để xem lỗi thật.

### 6.17 `scp` 10 GB từ host sang VM 1010 làm treo pfSense (20/10)

**Triệu chứng:** tới 87% thì mất truy cập mọi site; `auth.tapama.cloud` báo "Unable to connect". Khởi động lại pfSense thì hồi phục. Không lấy được log lúc sập.

**Nguyên nhân (suy luận, ⚠️ chưa có log):** đường đi host (VLAN 10) → pfSense `ue0` → VLAN 30: mỗi byte qua adapter USB hai lần, cộng Snort trên `opt3` soi cả luồng — đúng điểm yếu ở 6.1/6.2.

**Xử lý / cách làm đúng:** đưa file vào VM như **ổ CD ảo**, không qua mạng: `qm set 1010 --ide2 local:iso/<file>.iso,media=cdrom`, trong VM `head -c <kích-thước> /dev/sr0 > <file>`, đối chiếu `sha256sum`. Gỡ: `qm set 1010 --delete ide2` rồi **tắt hẳn và bật lại** VM (`reboot` trong VM không đủ; file `.iso` đã xóa trên host vẫn chiếm chỗ tới lúc QEMU đóng nó). Nếu buộc qua mạng: `rsync -P --bwlimit=20000`.

**Bài học:** mọi luồng lớn giữa hai VLAN — kể cả giữa hai VM trên cùng host — đều đi qua `ue0`. Cân nhắc tắt tạm Snort `opt3` khi buộc phải chép file lớn qua mạng.

### 6.18 PnetLab bỏ qua DNS nhập ở trình hướng dẫn (20/10)

Trình hướng dẫn ghi đúng `dns-nameservers 10.0.30.1` vào `/etc/network/interfaces`, nhưng dòng đó chỉ có tác dụng khi cài gói `resolvconf`; `/etc/resolv.conf` là file thường chứa `nameserver 8.8.8.8`. Hai lớp firewall chặn DNS ra ngoài nên máy không phân giải được tên — **đúng thiết kế**. Sửa tay `echo "nameserver 10.0.30.1" > /etc/resolv.conf`; giữ được sau khi khởi động lại và sau hai lần nâng cấp. Kiểm lại sau mỗi lần nâng cấp PnetLab.

### 6.19 PnetLab trắng trang sau reverse proxy: mixed content (20/10)

**Triệu chứng:** console trình duyệt báo `Blocked loading mixed active content "http://pnetlab.tapama.cloud/store/..."`, rồi `$ is not defined`.

**Nguyên nhân:** phần Laravel (`/store`) sinh link CSS/JS theo giao thức nó nhìn thấy (HTTP từ Nginx), bỏ qua `X-Forwarded-Proto` vì không cấu hình trusted proxy.

**Xử lý:** trong VM 1010, `/etc/apache2/conf-available/tapama-proxy.conf` với `SetEnvIf X-Forwarded-Proto "^https$" HTTPS=on`, `a2enconf tapama-proxy`. An toàn vì `1010.fw` chỉ cho Nginx vào cổng 80 và Nginx tự đặt header này. Chặng Nginx → PnetLab giữ HTTP (cùng mức với site khách thuê); phương án HTTPS ghim chứng chỉ (`proxy_ssl_verify on` + `proxy_ssl_name`) đã thử nghiệm được nhưng không áp dụng.

### 6.20 Kiểm thử P11 trượt: PnetLab chạm VM khách cùng VLAN (21/10)

**Triệu chứng:** từ PnetLab, `nc -zv -w 3 10.0.30.52 80` → `succeeded`.

**Đánh giá:** kết nối lẽ ra bị chặn ở hai lớp độc lập (`1010.fw`: `OUT DROP -dest 10.0.0.0/8`; VM 1002: `policy_in DROP`). Hai firewall riêng cùng không chặn → nghi lỗi ở cấp chung (firewall Datacenter tắt, `pve-firewall` không chạy) hoặc NIC thiếu `firewall=1` sau lần import lại VM.

**Nguyên nhân (xác nhận 21/10):** dịch vụ Proxmox Firewall **`pve-firewall` chưa được bật** trên host. Khi dịch vụ không chạy, không có rule nào được nạp vào bridge: mọi file `<vmid>.fw` — kể cả `1010.fw` và firewall của VM 1002 — đều vô hiệu, nên hai lớp cùng không chặn.

**Xử lý:** bật lại dịch vụ và cho tự khởi động cùng host; chạy lại P11 → timeout.

```bash
systemctl enable --now pve-firewall
pve-firewall status                   # Status: enabled/running
systemctl is-enabled pve-firewall     # enabled
```

**Phạm vi ảnh hưởng:** trong thời gian dịch vụ tắt, **mọi VM** mất lớp Proxmox Firewall, không riêng VM 1010. Chưa rõ tắt từ khi nào — nếu từ lúc dựng hệ thống thì các kết luận ở 4.4 về chặn lưu lượng cùng VLAN chưa từng được thực thi. Lớp pfSense (liên VLAN) không bị ảnh hưởng. ⚠️ Chạy lại các lệnh `nc` ở 4.4 (VM 101, 102 từ máy VLAN 10 khác) và P6–P11 để xác nhận mọi VM đã được che trở lại.

**Chẩn đoán (host):** `pve-firewall status`; `grep -E '^enable' /etc/pve/firewall/cluster.fw`; `qm config <vmid> | grep ^net0`; `ls /sys/class/net | grep fwbr<vmid>`; `iptables-save | grep -c tap<vmid>i0` (hoặc `nft list ruleset`).

**Bài học:** đúng điểm 4.4 "Cần xác nhận" từ bản 2.2 — rule firewall chỉ có giá trị khi đã kiểm bằng `nc` từ phía bị chặn. Thêm `pve-firewall status` vào danh sách kiểm sau mỗi lần khởi động lại host và sau mỗi đợt thay đổi firewall.

---

## 8. Rủi ro tồn đọng — thêm

| Rủi ro | Mức độ | Biện pháp |
|---|---|---|
| **Hypervisor lồng trên host control plane** — đi ngược nguyên tắc tách hypervisor ở mục 2.2 | 🟠 Cao *(chấp nhận tạm, có hạn)* | Chỉ chạy ở chế độ lab, `onboot = No`, hookscript OOM, `allow-ksm 0` cho VM 102; gỡ khi hết đợt lab |
| **PnetLab có lịch sử CVE** (CVE-2025-40629 path traversal không cần đăng nhập ở 4.2.10; dòng EVE-NG: CVE-2022-27903) | 🟠 Cao | Đã nâng lên 5.3.11 — chưa có thông tin bản này vá CVE-2025-40629; lớp chắn chính là mTLS + Authelia + `1010.fw` (chỉ Nginx vào cổng 80) |
| **Hệ điều hành nền Ubuntu 18.04 hết hỗ trợ tiêu chuẩn** | 🟡 Trung bình | Chấp nhận cho lab tạm; không chạy `do-release-upgrade` |
| **Image cố ý có lỗ hổng / EOL** (Metasploitable 2, Win7, Kali 2019.3, IOS cũ) trên cùng VLAN với VM khách | 🟠 Cao | `lab-mode` (VM khách tắt khi lab chạy), `1010.fw` chặn mọi dải nội bộ, `macfilter` khóa `Cloud0`; **không nối node vào `Cloud0`; chỉ nối NAT cho node cần (Kali) và không bao giờ cho Metasploitable/Win7** |
| **Cookie phiên Authelia được chuyển tới PnetLab** | 🟡 Trung bình | Nginx chuyển nguyên header `Cookie` sang VM ở DMZ. mTLS chặn việc dùng lại từ thiết bị khác. Đề xuất gỡ `authelia_session` bằng `map` trong `pnetlab.conf` (đã thử nghiệm) — ⚠️ chưa áp dụng |
| Cảnh báo Snort nhiễu từ 10.0.30.60 | 🔵 Thấp | Lọc theo IP này, không suppress cả subnet |
| Thin pool `local-lvm` khi PnetLab ghi nhiều | 🟡 Trung bình | Giám sát (runbook 9.3) — **chưa làm** |
| Image Cisco (IOL/Dynamips) không có nguồn phát hành chính thức | 🔵 Thấp | Chỉ dùng bản được cung cấp cho lab; xóa khi gỡ lab |

---

## 9. Việc cần làm — thêm

### Ưu tiên 1 — An ninh

- [x] Bật lại `pve-firewall` (nguyên nhân P11, 6.20) — *21/10*
- [ ] Chạy lại `nc` của mục 4.4 và kiểm thử P6–P11 của runbook PnetLab, xác nhận mọi VM được che trở lại
- [ ] Xác nhận `pve-firewall` tự chạy sau khi host khởi động lại (`systemctl is-enabled pve-firewall`)
- [x] Gỡ symlink `test.conf` — *21/10*
- [ ] `certbot delete --cert-name test.tapama.cloud`; xác nhận chứng chỉ server đang phục vụ khớp `certbot certificates` và CRL thiết bị đã làm mới (6.16)
- [ ] Bật log cho rule pfSense `PnetLab - Deny all`
- [ ] Gỡ cookie `authelia_session` trước khi chuyển tới PnetLab (8)

### Ưu tiên 2 — Vận hành

- [ ] Runbook PnetLab 9.2: truy cập cho cả team (chứng chỉ thiết bị + nhóm Authelia `lab`)
- [ ] Runbook PnetLab 9.3: giám sát thin pool `pve/data`
- [ ] Thêm 2 × Windows Server 2012 R2 cấu hình thấp (2 GiB mỗi máy); không start mọi node cùng lúc
- [ ] Dọn snapshot cũ của VM 1010
- [ ] Ghi kết quả từng kiểm thử P1–P16 vào báo cáo

### Khi kết thúc đợt lab

- [ ] Gỡ lab theo mục 10 runbook PnetLab; gỡ các dòng 2.3 này khỏi tài liệu và ghi một dòng lịch sử "Lab PnetLab `<ngày>`–`<ngày>`, VM 1010, đã gỡ"

---

## Phụ lục B — Bảng tra cứu IP — thêm

| IP | Thiết bị | Loại |
|---|---|---|
| 10.0.30.60 | pnetlab-01 (VMID 1010) — lab tạm | Ảo |
| 10.0.137.0/24 | `pnet_nat` — mạng NAT bên trong VM 1010 (không phải VLAN thật) | Ảo, nội bộ VM |

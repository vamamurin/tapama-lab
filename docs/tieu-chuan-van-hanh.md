# Tiêu chuẩn đặt tên, VMID, tài khoản và bí mật

> **Phiên bản:** 1.0 - 21/10/2026 · **Người soạn:** Tấn (team tapama)
> **Ghi chú khi đưa vào repo:** bảng "Các điểm tapama đang lệch luật" ở mục 9 và bảng ngoại lệ ở mục 10 là **trạng thái ngày 21/10/2026**. Một số điểm đã đóng sau đó (SSH CA và bastion, `renew-gate`, bằng chứng certbot tự gia hạn, SSH vào VM 100 giới hạn nguồn) - xem [`../CHANGELOG.md`](../CHANGELOG.md) và [`do-luong/do-luong.md`](do-luong/do-luong.md).

Mỗi luật dựa trên một quyết định đã triển khai hoặc một sự cố đã gặp. Mục 9 áp chính bộ luật này lên tapama.

## 1. Nguyên tắc và phạm vi

**Hệ thống theo Zero Trust kiểu Google BeyondCorp: không VPN, không có mạng tin cậy.** Mọi truy cập của người đi qua access proxy và phải qua đủ ba trụ: thiết bị, người dùng, ủy quyền.

**Từ khóa:** BẮT BUỘC = vi phạm là lỗi, phải sửa. NÊN = làm trừ khi có lý do ghi lại. CẤM = chỉ được làm qua quy trình ngoại lệ ở mục 10, trừ khi mục đó ghi "không ngoại lệ".

**Phạm vi:** mọi thứ phía sau pfSense. Mạng 192.168.1.0/24 là WAN của pfSense và được đối xử như Internet. Kịch bản đo M3 cũng đặt máy tấn công ở chính dải này.

1. **Không VPN, không mạng tin cậy.** Đứng trong VLAN nào hay cắm vào cổng switch nào cũng không được thêm quyền. Thí nghiệm 02/10 cho thấy điều này cần thiết: laptop tự gắn tag VLAN 10 ở cổng 3 đã vào được control plane. (Cổng anti-lockout hiện tạm giữ lại.)
2. **Cửa vào duy nhất là 443 của access proxy.** WAN chỉ NAT 443 và 80. Cổng 80 chỉ được trả 301 sang HTTPS và phục vụ ACME. CẤM publish 22, 3389, 8006 hay cổng quản trị nào khác (không ngoại lệ).
3. **Ba trụ được kiểm tại access proxy, cho cả web lẫn SSH:**
   - Thiết bị: mTLS bằng chứng chỉ Device CA, có kiểm CRL. Thiếu thiết bị hợp lệ thì bị chặn ngay ở bắt tay TLS (400), trước khi request tới Authelia.
   - Người: Authelia, mật khẩu + 2FA.
   - Ủy quyền: nhóm Authelia quyết định site được vào và principal SSH; firewall giới hạn đích.
4. **Tách mặt phẳng ở ba tầng.**
   - Vật lý: hiện chỉ có 1 hypervisor ở một site, phân tách bằng VLAN và VMID.
   - Mạng: chia làm 4 VLAN chính.
   - Truy cập: site quản trị đứng sau IAP; site khách thuê dùng đăng nhập của chính ứng dụng, có thể thêm IAP theo yêu cầu của khách thuê. Khách thuê có tài khoản Authelia, nhóm `tnt-<mã>`.
   - Giai đoạn 4 sẽ chuyển máy khách thuê sang một cluster Proxmox khác cùng vị trí (dự kiến khoảng tháng 5/2027).
5. **Hai lớp firewall, mỗi lớp đúng việc của nó.** pfSense xử lý luồng liên VLAN và WAN; Proxmox Firewall xử lý luồng trong cùng VLAN. Rule đặt sai lớp sẽ không bao giờ khớp.
   - Một rule chỉ được coi là có hiệu lực khi đã thử bằng `nc` từ phía bị chặn.
   - Sự cố 6.20 là ví dụ: `pve-firewall` không chạy nên mọi rule cấp VM chỉ nằm trên giấy.
6. **Credential ngắn hạn, chỉ cấp sau khi xác thực.** SSH dùng chứng chỉ 8 giờ thay cho `authorized_keys`. Chứng chỉ thiết bị sống 90 ngày và thu hồi bằng CRL. Chứng chỉ server cấp qua ACME nội bộ.
7. **Mọi khóa gốc đều offline.** Root CA được tạo trên máy ngắt mạng và cất trong USB mã hóa. Trên mạng chỉ có intermediate.
8. **Break-glass phải có sẵn và đã chạy thử trước khi khóa cửa.** Đường cuối cùng là bàn phím và màn hình của host Proxmox và của pfSense. CẤM bật mTLS hay khóa SSH cho thành phần chưa có break-glass đã chạy thử.
9. **Mọi quyết định truy cập đều để lại log về Wazuh.** Nguồn log gồm: log `mtls` của Nginx, tag `device-crl`, sshd ở `LogLevel VERBOSE`, step-ca và auditd.

## 2. Phân vùng mạng và luồng

**Địa chỉ theo mẫu `10.<site>.<VLAN>.<host>`, trong đó tapama là site 0.** VLAN ID chính là octet thứ ba và giữ đúng số VLAN mà tapama đang dùng. Zone chỉ để thu hẹp thiệt hại khi bị xâm nhập; zone không phải căn cứ để cấp quyền.

| VLAN | Zone | Mặt phẳng | Dành cho | Luật riêng |
| --- | --- | --- | --- | --- |
| không tag (`10.S.1.0/24`) | `lan` | — | Không chạy workload. Chỉ là đường break-glass vào pfSense nhờ anti-lockout | Không có rule người dùng. CẤM bật `noantilockout` |
| 10 | `mgmt` | Control | Access proxy, Authelia, CA, SSH CA, cổng SSH, Guacamole, host Proxmox, switch | Thiết bị vật lý ở đây không được Proxmox FW che |
| 20 | `sec` | Control | Wazuh, các thành phần giám sát | Chỉ nhận 1514–1515 từ agent và syslog 514 từ pfSense |
| 30 | `dmz` | Data | Workload khách thuê dùng chung | CẤM khởi tạo kết nối về 10, 20, 40 |
| 40 | `db` | Data | CSDL | Không ra Internet. Mở cổng theo từng host nguồn, không mở theo subnet |

**Octet cuối:**

- `.1` là gateway pfSense.
- `.2–.9` cho thiết bị mạng và VIP.
- `.10–.249` là IP tĩnh, đăng ký trước khi tạo máy.

**Luật mạng:**

1. **Switch:** chỉ cổng trunk xuống pfSense và host Proxmox được mang tag. Cổng access để untagged ở một VLAN không được định tuyến. Về lâu dài NÊN dùng 802.1X. Luật này đóng lỗ 4.6 #9 của tài liệu bàn giao.
2. **DHCP:** CẤM DHCP.
3. **DNS:** Unbound trên pfSense là resolver duy nhất.
   - Quyền truy vấn cấp theo từng host bằng rule `<IP> → (self):53` có mô tả riêng.
   - Mỗi vùng tên chỉ khai ở một nguồn: Host Override, không wildcard, không trộn với Custom Options (sự cố 6.6).
   - Tên nội bộ phải phân giải ra IP nội bộ vì NAT reflection đang tắt.
4. **Biết giới hạn đường truyền:** mọi luồng liên VLAN đều đi qua NIC USB `ue0` của pfSense, kể cả giữa hai VM trên cùng một host.
   - CẤM chép file lớn hơn 5 GB giữa hai VLAN qua mạng. Dùng ổ CD ảo, hoặc `rsync --bwlimit=20000` (sự cố 6.17 gây quá nhiệt card USB `ue0`).
5. **Rule pfSense:**
   - Chỉ khai chiều khởi tạo, vì pfSense là stateful. CẤM thêm rule chiều ngược (lỗi 4.6 #1).
   - Rule riêng của từng host phải nằm trên rule chung của subnet: pfSense duyệt rule từ trên xuống, khớp rule nào thì bỏ qua các rule bên dưới. **Thứ tự rất quan trọng.**
   - Rule "ra Internet" viết dạng `NOT RFC1918`.
   - Rule thêm mới phải có mô tả.
6. **Rule Proxmox FW:**
   - VM có `policy_in: DROP`. VM chạy công cụ tấn công hoặc image có lỗ hổng thêm `policy_out: DROP`.
   - File `.fw` phải tạo trước khi khởi động VM. NIC phải có `firewall=1`.
   - Rule có lý do không hiển nhiên thì ghi comment `NO DELETE`.
   - Rule thêm mới phải có mô tả.
7. **Host Proxmox:** khai ipset `management` chỉ gồm access proxy và các nguồn break-glass. Nếu không khai, Proxmox mặc định cho cả subnet quản trị vào cổng 22 và 8006.

**Bảng luồng.** Mọi luồng không có trong bảng đều bị chặn.

| Nguồn | Đích | Cho phép | Lớp chặn |
| --- | --- | --- | --- |
| WAN | Access proxy | TCP 443; TCP 80 chỉ để trả 301 và phục vụ ACME | pfSense NAT |
| Access proxy | Từng backend | Đúng cổng dịch vụ, khai cho từng host | pfSense nếu khác VLAN; Proxmox FW nếu cùng VLAN |
| Access proxy | CA | 9000 (ACME), 9001 (CRL thiết bị, `/renew`) | Proxmox FW |
| CA | Access proxy | TCP 80, cho chiều xác thực của ACME HTTP-01 | Proxmox FW, `NO DELETE` |
| Access proxy | Cổng SSH | 8022 (wstunnel); chỉ nguồn này được phép | Proxmox FW. Thiếu rule này là mở đường vòng qua mTLS |
| Cổng SSH | Máy đích | TCP 22, từ đúng IP của cổng SSH | pfSense (alias) + Proxmox FW |
| Host Proxmox | VM control plane | TCP 22 bằng khóa tĩnh, dành cho break-glass | Proxmox FW |
| Mọi máy | Wazuh | 1514–1515 | pfSense |
| Từng host | pfSense | 53, mỗi host một rule | pfSense |
| `mgmt`, `sec`, `dmz` | Internet | `NOT RFC1918` | pfSense |
| `db` | Internet | CẤM. Khi cần cập nhật thì bật tạm rule hoặc dùng mirror nội bộ | pfSense |
| `dmz` | `mgmt`, `sec`, `db` | CẤM khởi tạo. Vào `db` chỉ khi thật cần, khai theo từng host | pfSense + Proxmox FW |
| VM ↔ VM cùng VLAN | — | CẤM mặc định, chỉ mở theo khai báo | Proxmox FW |

**CSDL của control plane** (ví dụ CSDL của Guacamole) BẮT BUỘC chạy instance riêng, không dùng chung với CSDL của khách thuê. NÊN đặt nó ở `mgmt`, cạnh ứng dụng dùng nó. Lý do: ở tapama, hai mặt phẳng đã gặp nhau tại `10.0.40.13` (4.6 #8).

## 3. Cấp phát VMID

**VMID = VLAN (octet thứ 3) × 1000 + octet cuối của IP trên `net0`.** Ví dụ: 10.0.10.12 ở VLAN 10 → `10012`; 10.0.30.60 ở VLAN 30 → `30060`. Từ đó:

- VMID của VLAN 10 nằm trong khoảng 10000–19999.
- VMID của VLAN 20 nằm trong khoảng 20000–29999.
- VMID của VLAN 30 nằm trong khoảng 30000–39999.
- VMID của VLAN 40 nằm trong khoảng 40000–49999.

Bỏ cách chia cũ (100–199 cho VLAN 10, 4xx cho VLAN 40, 10xx cho VLAN 30) vì cách cũ vẫn phải tra bảng mới biết IP, ví dụ VM 1001 ứng với `.51`.

| Dải VMID | Dành cho | Quy tắc |
| --- | --- | --- |
| 9000–9199 | Template Linux | Tên: `tpl-<os><phiên bản>-<yyyymm>` |
| 9200–9499 | Template Windows | Tên: `tpl-<os><phiên bản>-<yyyymm>` |
| 9500–9999 | Template khác (OS đặc thù) | Tên: `tpl-<os><phiên bản>-<yyyymm>` |
| 10000–19999 | VLAN 10 (core) | Thành phần quan trọng, cần thông báo và được hai người còn lại duyệt. Cần có tài liệu rõ ràng |
| 20000–29999 | VLAN 20 (security): giám sát, bảo mật | Thành phần quan trọng, cần thông báo và được hai người còn lại duyệt. Cần có tài liệu rõ ràng |
| 30000–39999 | VLAN 30 (DMZ): máy khách thuê | Khách thuê có thể tự tạo máy ở phân vùng này. Chọn ID theo quy tắc bên dưới |
| 40000–44999 | VLAN 40 (database): CSDL cho máy VLAN 10 | Chọn ID theo quy tắc bên dưới |
| 45000–49999 | VLAN 40 (database): CSDL cho máy VLAN 20 | Chọn ID theo quy tắc bên dưới |
| 50000–59999 | VLAN 40 (database): CSDL cho máy khách thuê (VLAN 30) | Chọn ID theo quy tắc bên dưới |
| 50000+ | Thiết bị khác, ví dụ lab riêng của team | ⚠️ Trùng với dải 50000–59999, cần xác nhận lại ranh giới |

**Quy tắc:**

- BẮT BUỘC: VMID khớp IP của `net0`, và `net0` luôn là NIC dịch vụ chính. VM và LXC dùng chung không gian VMID. ⚠️ Cần xác nhận lại cách áp công thức cho các dải CSDL 45000–59999 (công thức VLAN × 1000 + octet chỉ cho ra 40000–40249).
- BẮT BUỘC: máy dùng CSDL ở VLAN 40 phải thêm hậu tố `pair-<VMID của CSDL>` vào cuối hostname.
- CSDL chạy riêng, không gắn với máy nào thì đặt VMID và IP tiếp tục theo thứ tự, ghi chú lại, và VLAN 10, 20, 30 phải chừa ra ID tương ứng. Ví dụ: máy trước là 40012 thì máy kế tiếp là 40013; ở VLAN 10 sẽ chừa VMID 10013, IP 10.0.10.13 không dùng.
- Đổi IP là việc hiếm. Nếu phải đổi thì đổi VMID cùng lúc bằng backup rồi restore sang ID mới. Chỉ đổi khi thật cần vì đổi VMID kéo theo nhiều hệ lụy.
- Thiết bị vật lý không có VMID, nhưng IP vẫn theo quy ước octet ở mục 2 và phải có trong sổ đăng ký (mục 8). Gán cho nó một ID ảo theo quy chuẩn trên và ghi vào tài liệu.
- `onboot = 1` cho mọi thành phần mà hệ thống phụ thuộc liên tục: CA, access proxy, cổng SSH.
- Snapshot lưu trên cùng ổ đĩa với VM, nên không thay được backup. Chi tiết backup ở mục 7.

## 4. Quy tắc đặt tên

**Tên máy đọc từ trái sang phải: của ai → môi trường nào → làm việc gì → máy thứ mấy.** CẤM viết hoa.

- Máy thường có 4 phần và dài đúng 14 ký tự.
- Máy dùng CSDL ở VLAN 40 có 6 phần: thêm `pair` và VMID của CSDL (mục 3). Tên này được phép vượt 14 ký tự.
- **Ngoại lệ cho khách thuê:** chủ sở hữu là `tnt-<mã>`, dài 8 ký tự, nên tên máy khách thuê được phép vượt 14 ký tự. `tnt-<mã>` vẫn tính là một phần.

```
tpm-prd-prx-01
 │   │   │   └─ máy thứ 01 cùng vai trò
 │   │   └───── vai trò: proxy, cổng vào duy nhất (Nginx)
 │   └───────── môi trường: production
 └───────────── chủ sở hữu: tapama (nhà cung cấp)

tpm-prd-rmt-01-pair-40013
 └──────┬─────┘ └────┬───┘
   4 phần như trên   CSDL đi kèm có VMID 40013

tnt-0001-prd-web-01
 └──────┬────────┘
   4 phần như trên
```

Cách đọc thành câu:

- `tpm-prd-prx-01` là "máy proxy số 01 của tapama, chạy production".
- `tpm-prd-rmt-01-pair-40013` là "máy truy cập từ xa số 01 của tapama, chạy production, dùng CSDL VMID 40013".
- `tnt-0001-prd-web-01` là "máy web số 01 của khách thuê số 0001, chạy production".

| Phần | Trả lời câu hỏi | Giá trị |
| --- | --- | --- |
| 1. Chủ sở hữu | Máy này của ai? | `tpm` (3 ký tự) hoặc `tnt-<mã>` (8 ký tự). Xem từ điển chủ sở hữu bên dưới |
| 2. Môi trường (3 chữ) | Máy chạy thật hay chạy thử? | Xem từ điển môi trường bên dưới |
| 3. Vai trò (3 chữ) | Máy làm việc gì? | Xem từ điển vai trò bên dưới |
| 4. Số thứ tự (2 số) | Máy thứ mấy có cùng ba phần đầu? | 01–99, tăng dần, không dùng lại số đã hủy |
| 5–6. CSDL (chỉ khi có) | Máy dùng CSDL nào? | `pair-<VMID của CSDL>`. Bản thân máy CSDL không mang hậu tố này |

**Từ điển chủ sở hữu:**

| Mã | Đọc là | Dùng cho | Ví dụ |
| --- | --- | --- | --- |
| `tpm` | tapama | Nhà cung cấp: hạ tầng, control plane và các máy quản trị viên tự dùng | `tpm-prd-prx-01` |
| `vam` | vamamurin | Mạnh. Nên dùng chung `tpm`; chỉ dùng mã riêng khi máy hoàn toàn phục vụ mục đích cá nhân, không liên quan tới tapama | `vam-prd-web-01` |
| `m4l` | malboro | Tấn. Quy tắc như trên | `m4l-prd-web-01` |
| `pat` | pát | Phát. Quy tắc như trên | `pat-prd-web-01` |
| `tnt-<mã>` | tenant + mã khách thuê | Máy của một khách thuê. `<mã>` gồm 4 số, cấp khi tạo khách thuê, trùng với nhóm Authelia `tnt-<mã>` (mục 5.2). Được vượt 14 ký tự | `tnt-0001-prd-web-01` |

Mã khách thuê phải là số, không được trùng, ghi vào sổ mã khách thuê (mục 8).

**Từ điển môi trường:**

| Mã | Đọc là | Khi nào dùng |
| --- | --- | --- |
| `prd` | production | Máy đang phục vụ thật. Máy control plane luôn là `prd` |
| `stg` | staging | Bản thử cuối trước khi lên `prd`, cấu hình giống `prd` |
| `dev` | development | Máy phát triển, được phép hỏng |
| `lab` | laboratory | Thí nghiệm hoặc bài lab tạm, gỡ khi xong |

**Luật chung:**

- Ba thứ sau BẮT BUỘC trùng nhau, kể cả hậu tố: tên VM trong Proxmox, hostname trong OS, bản ghi DNS nội bộ.
- Chỉ dùng chữ thường `a-z`, số `0-9` và dấu `-`.
- Máy Windows: NetBIOS chỉ nhận 15 ký tự. Tên NetBIOS lấy 4 phần đầu; với máy khách thuê thì bỏ tiền tố `tnt-` (ví dụ `0001-prd-web-01`). Tên đầy đủ vẫn có ở tên VM và DNS.

**Từ điển vai trò.** Mã lấy từ tên tiếng Anh thông dụng của chức năng, để nhìn là đoán được. Muốn dùng mã mới thì phải thêm vào bảng này trước.

| Mã | Đọc là | Dùng cho | Máy ở tapama |
| --- | --- | --- | --- |
| `fwl` | firewall | Tường lửa, định tuyến (pfSense) | pfSense |
| `swi` | switch | Switch quản lý | Switch 10.0.10.2 |
| `prx` | proxy | Cổng vào duy nhất: Nginx + mTLS + Authelia | `nginx-prod-01` |
| `pve` | Proxmox VE | Node hypervisor. Mặt phẳng control hay tenant ghi trong sổ đăng ký | `pve-control` |
| `pbs` | Proxmox Backup Server | Backup | Chưa có |
| `sso` | single sign-on | Đăng nhập tập trung, MFA (Authelia) | Raspberry Pi 10.0.10.10 |
| `pki` | public key infrastructure | CA cấp chứng chỉ server và chứng chỉ thiết bị (step-ca) | `step-ca-01` |
| `sca` | SSH CA | Ký chứng chỉ SSH | `ssh-ca-01` |
| `bst` | bastion | Cổng SSH: wstunnel + bastion | `ssh-gw-01` |
| `rmt` | remote access | Truy cập từ xa qua trình duyệt (Guacamole) | `apache-guacamole-01` |
| `soc` | security operations | SIEM, giám sát (Wazuh) | Wazuh 10.0.20.10 |
| `mdb` | MariaDB | CSDL MariaDB/MySQL | `mariadb-tenant-01` |
| `pgs` | PostgreSQL | CSDL PostgreSQL | — |
| `rds` | Redis | Cache Redis/Valkey | — |
| `web` | web | Trang web | Ela, Flux, CMS |
| `app` | application | Ứng dụng nguyên khối | Overleaf |
| `api` | API | Dịch vụ API | — |
| `wrk` | worker | Tiến trình xử lý nền | — |
| `emu` | emulator | Giả lập mạng cho bài lab | `pnetlab-01` |

Không có mã `vpn`, vì hệ thống không dùng VPN.

**Các đối tượng khác:**

| Đối tượng | Mẫu | Ví dụ |
| --- | --- | --- |
| Tên dịch vụ công khai | `<dịch vụ>.<domain>`, đặt theo dịch vụ chứ không theo hostname. Host Override trỏ về proxy và phải khai **trước** khi cấu hình Nginx và xin chứng chỉ | `wazuh.tapama.cloud` |
| Bản ghi host nội bộ | `<hostname>.int.<domain>`, chỉ khai trong Unbound, không đưa lên DNS công cộng | `tpm-prd-prx-01.int.tapama.cloud` |
| Nginx vhost | File `sites-available/<dịch vụ>.conf`. Log `<dịch vụ>.access.log` và `<dịch vụ>.error.log`; site quản trị ghi theo format `mtls`. Bản lùi đặt tên `<dịch vụ>.conf.pre-<việc>` | `pnetlab.conf`, `pnetlab.conf.pre-mtls` |
| CN chứng chỉ thiết bị | `<user>-<loại><nn>`, loại là `lap` (laptop), `dsk` (desktop) hoặc `mob` (điện thoại). CN giữ nguyên khi gia hạn, nên phải đặt đúng ngay lần cấp mới | `vamamurin-lap01` |
| VIP | 3 phần đầu + `vip`, dùng IP trong dải `.2–.9` | `tpm-prd-prx-vip` |
| Template | `tpl-<os><phiên bản>-<yyyymm>` | `tpl-deb12-202610` |
| Snapshot | `pre-<việc>-<yyyymmdd>` | `pre-mtls-20261002` |
| Proxmox pool, tag | Pool `<chủ sở hữu>-<zone>`; tag `env-<môi trường>`, `zone-<zone>` | `tpm-mgmt`, `env-prd` |
| Rule Proxmox FW | Comment dạng `# <nguồn> -> <đích> (<mục đích>)`. Thêm `NO DELETE` khi lý do không hiển nhiên | `# Nginx -> step-ca (CRL) - NO DELETE` |
| Rule pfSense | Mô tả nêu đúng nguồn, đích và mục đích. CẤM chép mô tả của rule khác (lỗi 4.6 #5) | `Nginx -> CMS web` |
| Alias pfSense | Alias nhóm `<NHÓM>_<MỤC ĐÍCH>`; alias host `H_<hostname>` | `TENANT_VMS`, `LAB_WEB` |
| Interface pfSense | `VL<ID>_<ZONE>` | `VL10_MGMT` |
| Instance step-ca | Service `step-ca-<chức năng>`, `STEPPATH=/etc/step-ca-<chức năng>`. Mỗi instance một cổng và chỉ ký bằng một intermediate | `step-ca-device` :9001, `step-ca-ssh` :9002 |
| Script và timer tự viết | Script `/usr/local/sbin/<chức năng>.sh`, unit `<chức năng>.{service,timer}`. Syslog tag ngắn để Wazuh lọc được | `device-crl-refresh`, tag `device-crl` |

## 5. Danh tính: người, thiết bị, máy

**Người có một nguồn danh tính duy nhất là Authelia; thiết bị có một nguồn duy nhất là Device CA.** Mọi quyền khác đều suy ra từ hai nguồn này: SSH CA ký chứng chỉ theo nhóm Authelia; site quản trị đòi cả hai. CẤM tạo kho danh tính thứ hai. Đây cũng là lý do bỏ Teleport bản Community, vì bản này chỉ SSO được qua GitHub.

### 5.1 Tài khoản

| Loại | Mẫu | Ví dụ | Xác thực | Ghi chú |
| --- | --- | --- | --- | --- |
| Người (quản trị viên) | Username Authelia: chữ thường, số, `-`. Trùng thì thêm số | `vamamurin` | Mật khẩu + 2FA; site quản trị đòi thêm mTLS | |
| Tài khoản cá nhân trên máy đích | **Trùng username Authelia**, principal khai ở `/etc/ssh/auth_principals/<user>`. NÊN mỗi quản trị viên một tài khoản riêng; trước khi có SSH CA tạm dùng `admin` chung (ngoại lệ mục 10) | `admin`, `vamamurin`, `m4lboro` | Chứng chỉ SSH 8 giờ | |
| Khách thuê | Username Authelia `tnt-<mã>-<tên khách, tùy chọn>`, chỉ thuộc nhóm `tnt-<mã>` của mình | `tnt-0001-acme`, `tnt-0002-minhanh` | Mật khẩu + 2FA. Không có chứng chỉ thiết bị, không có chứng chỉ SSH | |
| Tài khoản bastion | `jump-<vai trò>`: không có shell, `PermitOpen` theo vai trò | `jump-infra`, `jump-tenant` | Principal `<vai trò>` | Tại 21/10 chưa triển khai |
| Break-glass hệ thống | Tài khoản gốc của từng sản phẩm | `root@pam`, `admin` của pfSense | Mật khẩu trong password manager | |
| User dịch vụ trên OS | Tên theo dịch vụ, tạo bằng `--system`, shell `nologin` | `step`, `wstunnel`, `tomcat` | Không đăng nhập | Ví dụ step-ca chạy bằng user `step` nhưng user này không đăng nhập được |
| Provisioner CA, OIDC client | Theo mục đích | `acme`, `devices-admin`, `authelia`; client `step-ca-ssh` | Theo mục 7 | Tại 21/10 chưa triển khai đủ |
| User CSDL | `<ứng dụng>_<env>_<own\|rw\|ro>`. CẤM ứng dụng dùng `root` | `guacamole_prd_rw` | Mật khẩu máy | |
| Admin trong ứng dụng | NÊN mỗi người một tài khoản. Tài khoản mặc định bị khóa ngay sau khi cài. Hiện vẫn dùng chung một số tài khoản vì chỉ có 3 quản trị viên | `guacadmin` đã khóa, thay bằng `tapama_root` | Theo ứng dụng | |

**Luật tài khoản:**

- Khách thuê CẤM thuộc nhóm `admins`, `ssh-infra`, `ssh-tenant`, `lab`. Mỗi tài khoản khách thuê chỉ thuộc đúng nhóm `tnt-<mã>` của mình.
- Khách thuê không được cấp chứng chỉ thiết bị hay chứng chỉ SSH của nhà cung cấp.
- Mỗi quản trị viên có một tài khoản Authelia riêng. Tài khoản dùng chung chỉ được dùng trên máy đích và trong ứng dụng, và phải ghi trong bảng ngoại lệ ở mục 10.
- Tài khoản mặc định của mọi ứng dụng bị khóa ngay sau khi cài.
- Tài khoản dịch vụ trên OS không đăng nhập được (`--system`, shell `nologin`).

### 5.2 Nhóm Authelia

Tên nhóm quản trị có dạng `<vai trò>`; mỗi khách thuê một nhóm `tnt-<mã>`. Khi rút một người khỏi nhóm, chứng chỉ SSH kế tiếp của họ sẽ không còn principal đó.

**Mọi rule `access_control` của Authelia BẮT BUỘC có `subject: group:<nhóm>`.** Rule chỉ có `policy: two_factor` mà không có `subject` là lỗi. Lý do: quản trị viên và khách thuê dùng chung một Authelia, nên chỉ nhóm mới phân biệt được hai bên.

| Nhóm | Cho phép | Ghi chú |
| --- | --- | --- |
| `admins` | Vào các site quản trị. BẮT BUỘC có trên mọi rule của site quản trị | |
| `ssh-infra` | SSH vào VLAN 10 và 40. Principal `infra`, `infra:<user>` | Tại 21/10 chưa triển khai |
| `ssh-tenant` | SSH vào VM khách mà quản trị viên tự dùng. Principal `tenant`, `tenant:<user>`. Không dành cho khách thuê | Tại 21/10 chưa triển khai |
| `tnt-<mã>` | Vào site của đúng khách thuê đó, khi khách yêu cầu đặt IAP. Mỗi khách một nhóm, để khách A không qua được IAP của khách B | |

### 5.3 Thiết bị

- Mọi thiết bị vào site quản trị hay vào SSH BẮT BUỘC có chứng chỉ Device CA, CN theo mục 4. Khóa riêng sinh trên chính thiết bị (qua CSR) và không bao giờ rời máy.
- **Cấp mới** (cập nhật 04/12/2026, xem [`runbooks/client-laptop.md`](runbooks/client-laptop.md) mục 2.2): một quản trị viên **đã có quyền SSH** tới VM 102 ký CSR qua SSH/`scp` (Cách A). Không ai có quyền SSH thì ký tại host Proxmox bằng USB, yêu cầu có mặt tại site (Cách B). Cả hai cách đều bắt buộc đối chiếu mã băm khóa công khai qua một kênh khác. **Gia hạn** qua `devca`, chỉ khi chứng chỉ còn hạn. Chứng chỉ đã hết hạn hoặc bị thu hồi thì phải cấp mới.
- Gia hạn BẮT BUỘC đòi xác nhận qua Authelia (`renew-gate`, runbook Device CA mục 5.8). ✅ Đã triển khai: gia hạn phải mở cửa sổ một lần, 10 phút, qua `https://devca.tapama.cloud/approve` sau khi đăng nhập Authelia.
- **Điều kiện trước khi cấp** (kiểm tay lúc cấp, vì chưa có kiểm tra tự động):
  - Mã hóa toàn đĩa.
  - Đặt Primary Password cho Firefox.
  - Khóa nằm trong một thư mục quyền 700; không để bản sao `.p12` thừa.
  - Lâu dài: chuyển khóa vào TPM.
- Mỗi quản trị viên có ít nhất hai thiết bị đã có chứng chỉ, để mất một máy không đồng nghĩa với phải dùng break-glass.
- Thiết bị không có chứng chỉ (kể cả máy gia đình) chỉ dùng được site khách thuê và site công khai.

### 5.4 Phân loại site

Mỗi site mới BẮT BUỘC được xếp vào một dòng của bảng dưới đây trước khi mở. VLAN quyết định máy đứng cạnh ai; còn ai được vào thì do dòng này quyết định.

| Loại | mTLS | Authelia | Site ở tapama |
| --- | --- | --- | --- |
| Quản trị | `on` | `two_factor` + `subject: group:admins` (site lab dùng `group:lab`) | `pfsense`, `proxmox`, `wazuh`, `portal`, `pnetlab` |
| Đường hầm SSH | `on` | Không ở Nginx; nhóm `ssh-*` được kiểm khi SSH CA cấp chứng chỉ | `ssh` |
| Cổng đăng nhập | Không | Chính nó | `auth` |
| Gia hạn thiết bị | `optional` (`/approve`) hoặc token (`/renew`) | `/approve` | `devca` |
| Khách thuê | Không | Mặc định không, dùng đăng nhập của ứng dụng. Khi khách yêu cầu: `two_factor` + `subject: group:tnt-<mã>` | `flux`, `ela`, `overleaf` |

### 5.5 Thu hồi

| Sự việc | Làm gì |
| --- | --- |
| Người rời đi hoặc bị rút quyền | 1. Bỏ khỏi nhóm Authelia hoặc khóa tài khoản. 2. Đưa serial chứng chỉ SSH đang dùng vào KRL ở bastion. 3. Restart `wstunnel` để cắt phiên đang mở. 4. Xoay mọi bí mật người đó từng xem được. |
| Mất thiết bị | 1. `step ca revoke` theo serial dạng thập phân. 2. Chạy ngay `refresh-device-crl.sh`. 3. `systemctl restart nginx` (không phải `reload`) và restart `wstunnel`. 4. Đổi mật khẩu và TOTP của người giữ máy. |
| Thu hồi chỉ áp cho kết nối mới | CRL về tới Nginx trong tối đa 1 giờ. Phiên WebSocket đang mở vẫn sống tới 3600 giây, nên khi có sự cố thật luôn phải restart |
| Rà soát định kỳ | Mỗi quý đối chiếu ba nguồn: user Authelia, sổ đăng ký thiết bị, file trong `auth_principals` trên các máy |

## 6. Luật thiết lập IP

**Mọi máy dùng IP tĩnh, do người cấp chọn từ sổ đăng ký.** IP quyết định VMID (mục 3), nên chọn sai IP cũng là chọn sai VMID. DHCP bị cấm (mục 2), vì vậy không có máy nào tự nhận IP.

### 6.1 Chọn IP

1. Chọn VLAN theo vai trò của máy, dựa vào bảng zone ở mục 2. Máy của khách thuê luôn ở VLAN 30. CSDL luôn ở VLAN 40.
2. Chọn octet cuối còn trống trong sổ:
   - VM, LXC và server vật lý: `.10–.249`.
   - Thiết bị mạng và VIP: `.2–.9`.
   - `.1` luôn là gateway pfSense, không cấp cho máy nào.
3. Tính VMID = VLAN × 1000 + octet. Ghi IP, VMID, hostname và người chịu trách nhiệm vào sổ **trước khi** tạo máy. Hai người cùng muốn một IP thì ai ghi sổ trước người đó được dùng.
4. IP đã thu hồi phải để trống 30 ngày rồi mới cấp lại (mục 10).

### 6.2 Thông số mạng trên mỗi máy

| Thông số | Giá trị | Ghi chú |
| --- | --- | --- |
| Địa chỉ | `10.<site>.<VLAN>.<octet>/24` | Ví dụ `10.0.30.61/24` |
| Gateway | `10.<site>.<VLAN>.1` | Chỉ có một default route |
| DNS | Chỉ `10.<site>.<VLAN>.1` (Unbound trên pfSense) | CẤM dùng `8.8.8.8` hay `1.1.1.1`: hai lớp firewall chặn DNS ra ngoài, nên máy sẽ không phân giải được tên (sự cố PnetLab 20/10). Mỗi máy cần một rule DNS riêng ở pfSense (mục 2) |
| Search domain | `int.<domain>` | Để gọi máy bằng hostname ngắn, theo bản ghi nội bộ ở mục 4 |
| Bridge, VLAN | `vmbr0`, `tag=<VLAN>` | Tag VLAN gắn ở NIC của VM trên Proxmox, không gắn trong OS |
| Firewall | `firewall=1` trên NIC | Thiếu cờ này thì Proxmox FW không áp cho VM (mục 2) |
| IPv6 | Tắt | NÊN tắt, vì rule pfSense và Proxmox FW chỉ viết cho IPv4; IPv6 sẽ là đường không được kiểm soát |

### 6.3 Cách đặt theo loại máy

- **VM tạo từ template (cloud-init):** BẮT BUỘC đặt IP bằng cloud-init, không sửa tay trong OS. Script ở mục 8 đọc IP từ `ipconfig0`; sửa tay trong OS sẽ làm IP thật lệch với cấu hình mà không ai biết.
- **LXC:** đặt IP ngay trong `net0`.
- **VM không dùng cloud-init** (appliance, image dựng sẵn như PnetLab): đặt IP trong OS. Sau đó kiểm `/etc/resolv.conf` thực sự trỏ về gateway, vì có image ghi đè file này. Script không đọc được IP của loại máy này, nên sổ đăng ký là nguồn duy nhất.
- **Thiết bị vật lý:** đặt IP tĩnh trên chính thiết bị; VMID ảo theo mục 3.

```bash
# VM cloud-init: VLAN 30, IP .61 -> VMID 30061
qm set 30061 --net0 virtio,bridge=vmbr0,tag=30,firewall=1 \
  --ipconfig0 ip=10.0.30.61/24,gw=10.0.30.1 \
  --nameserver 10.0.30.1 --searchdomain int.tapama.cloud

# LXC: VLAN 30, IP .62 -> VMID 30062
pct set 30062 --net0 name=eth0,bridge=vmbr0,tag=30,ip=10.0.30.62/24,gw=10.0.30.1,firewall=1 \
  --nameserver 10.0.30.1 --searchdomain int.tapama.cloud
```

### 6.4 Máy có nhiều NIC

- `net0` mang IP chính, quyết định VMID và hostname.
- NIC phụ cũng phải có trong sổ và phải có `firewall=1`.
- CẤM một máy có NIC ở hai mặt phẳng khác nhau, ví dụ một chân `dmz` và một chân `mgmt`. Máy như vậy trở thành đường vòng qua pfSense. Muốn nối hai mặt phẳng thì đi qua pfSense hoặc access proxy.
- Mạng riêng bên trong một VM (ví dụ mạng NAT của PnetLab) không được trùng dải `10.<site>.0.0/16` và không được định tuyến ra ngoài VM.

### 6.5 Kiểm sau khi đặt IP

| Lệnh | Kỳ vọng |
| --- | --- |
| Trên host: `qm config <vmid> \| grep -E 'net0\|ipconfig0'` | Tag VLAN, IP và `firewall=1` khớp với sổ |
| Trong máy: `ip -br addr` | Đúng IP, trên đúng NIC |
| Trong máy: `ip route` | Đúng một dòng `default via 10.<site>.<VLAN>.1` |
| Trong máy: `getent hosts <tên>` | Phân giải được qua gateway |
| Từ phía bị chặn: `nc -zv -w 3 <ip> <port>` | Timeout (mục 2) |
| Trên host: script ở mục 8 | Không báo `LECH VMID`, `THIEU FW` cho máy này |

### 6.6 Đổi và thu hồi IP

- Đổi IP thì phải đổi VMID theo (mục 3). Nếu máy đổi IP là CSDL, hậu tố `pair` của máy dùng CSDL đó cũng phải đổi (mục 4).
- Khi đổi hoặc thu hồi IP, gỡ mọi thứ gắn với IP cũ: rule DNS của host, Host Override, alias và rule pfSense, file `.fw`. Sau đó đánh dấu thu hồi trong sổ.

## 7. Bí mật và khóa

**Bí mật được xếp theo tầng; tầng càng cao thì càng ít tiếp xúc mạng.** Ở quy mô này không bắt buộc có kho bí mật tập trung. Bí mật của máy nằm ngay tại dịch vụ dùng nó (quyền 600, thuộc user dịch vụ) và được backup mã hóa ra ngoài VM. Bí mật người cần nhớ thì nằm trong password manager.

| Tầng | Gồm | Lưu ở đâu | Quy tắc |
| --- | --- | --- | --- |
| 0 — Offline | Khóa Tapama Root CA; khóa Device Root CA kèm thư mục `crl-root/`; root X.509 của instance SSH CA | USB mã hóa, **hai bản ở hai nơi** | Chỉ cắm vào máy đã ngắt mạng. Chỉ dùng để ký intermediate mới hoặc ký lại CRL root. Bản trên máy tạo xóa bằng `shred -u` |
| 1 — CA online | Khóa intermediate kèm `password.txt`; `ssh_user_ca_key`, `ssh_host_ca_key` | Trên VM CA, quyền 600, chủ là `step` | SSH CA chạy trên VM riêng, vì khóa này ký được quyền vào mọi máy. Backup mã hóa các thư mục `/etc/step-ca*` ra ngoài VM |
| 1 — Danh tính | CSDL người dùng Authelia (có TOTP secret), `hmac_secret` của OIDC, khóa ký JWKS, digest client secret | Raspberry Pi | Backup mã hóa ra ngoài host |
| 2 — Người giữ | Mật khẩu provisioner `devices-admin`; client secret OIDC dạng rõ; mật khẩu `root@pam` và `admin` của pfSense; mật khẩu file `.p12` | Password manager của từng người. Bản break-glass nằm trong phong bì niêm phong | CẤM lưu trên VM |
| 2 — Thiết bị | Khóa riêng của thiết bị | Chỉ trên chính thiết bị đó | Không sao chép. Mất máy thì thu hồi (mục 5.5) |
| 3 — Ngắn hạn | Chứng chỉ SSH, chứng chỉ server cấp qua ACME | `ssh-agent`, `/etc/letsencrypt` | Không cần backup vì cấp lại được |
| Lớp phụ | `<PREFIX>` của wstunnel | `server.env` (640) trên cổng SSH; file 600 trên laptop | Chỉ là lớp phòng thủ thứ hai, không thay được firewall |

**Thời hạn:**

| Thứ | Thời hạn | Cách làm mới |
| --- | --- | --- |
| Root CA | 10 năm | — |
| Intermediate CA | 5 năm | Ký lại offline |
| CRL của Device Root | 1 năm (bản hiện tại hết hạn 02/10/2027) | Ký lại offline. Đặt nhắc lịch trước ngày hết hạn |
| CRL của Device Intermediate | 7 ngày | step-ca tự sinh; Nginx kéo về mỗi giờ |
| Chứng chỉ server | 720 giờ; mục tiêu 24 giờ sau khi đã có bằng chứng gia hạn tự động chạy được | certbot qua ACME nội bộ |
| Chứng chỉ thiết bị | 90 ngày | Gia hạn qua `devca` trong 30 ngày cuối |
| Chứng chỉ SSH | 8 giờ (tối thiểu 5 phút, dùng khi kiểm thử) | Chạy `ssh-login` mỗi ngày |

CRL hết hạn thì Nginx từ chối **mọi** thiết bị. Chứng chỉ server hết hạn thì mọi site cùng hỏng một lúc. Vì vậy cả hai loại đều BẮT BUỘC có cảnh báo về Wazuh trước ít nhất 72 giờ.

**Độ mạnh:**

- Master password: passphrase từ 5 từ ngẫu nhiên trở lên.
- Bí mật máy (`password.txt`, client secret): từ 32 ký tự ngẫu nhiên trở lên.
- Mật khẩu break-glass: từ 24 ký tự ngẫu nhiên trở lên, in ra giấy.
- Không ép người đổi mật khẩu định kỳ; đổi ngay khi nghi lộ.

**CẤM:**

- Để bí mật trong Git, trong Notes của VM, trong chat hay ảnh chụp màn hình.
- Đưa bí mật lên dòng lệnh, vì nó lộ qua `ps`. Truyền qua biến môi trường hoặc file 600, như cách làm với prefix của wstunnel.
- Giữ file tạm chứa mật khẩu. Xóa bằng `shred -u` ngay sau khi dùng.
- Lưu backup config pfSense dạng thô. File này chứa khóa WebGUI, bcrypt của `admin` và SSH host key (4.6 #11). Phải bật mã hóa khi backup và không để bản thô trong kho tài liệu.

**Backup.** Snapshot không phải backup, vì nó nằm trên cùng ổ đĩa. BẮT BUỘC có backup mã hóa, đặt ngoài host, cho các thứ sau:

- `/etc/step-ca`, `/etc/step-ca-device`, `/etc/step-ca-ssh`.
- Cấu hình và CSDL của Authelia.
- Config pfSense (bản đã mã hóa).
- `/etc/nginx` và `/etc/letsencrypt`.
- vzdump của VM control plane.

Thử khôi phục mỗi quý, sang một VMID chưa cấp, không gắn IP thật, xóa ngay sau khi kiểm. Đây là rủi ro 🔴 đang mở ở tapama: việc thiết lập backup đang bị hoãn.

## 8. Kiểm chứng và nguồn sự thật

**Một luật chỉ có giá trị khi có lệnh kiểm được và có người hoặc timer chạy lệnh đó.** Đã có hai lần tapama trông như có kiểm soát nhưng thực tế không:

- `pve-firewall` bị tắt nên mọi rule cấp VM vô hiệu (6.20).
- Một symlink hỏng làm hỏng mọi lần reload Nginx. Hệ quả là chứng chỉ mới và CRL mới không được nạp, trong khi script CRL lại báo lỗi nhầm chỗ (6.16).

**Nguồn sự thật:**

1. **Sổ đăng ký máy và IP** giữ các cột: IP, hostname, VMID, VLAN, vật lý hay ảo, `onboot`, người chịu trách nhiệm. Sổ phải được cập nhật **trước khi** tạo máy. Khi quá khoảng 30 máy thì NÊN chuyển sang NetBox.
2. **Sổ đăng ký thiết bị** giữ các cột: CN, người giữ, serial dạng hex (cách Nginx ghi log), serial dạng thập phân (cách `step ca revoke` nhận), ngày cấp, ngày hết hạn, trạng thái. File `/etc/renew-gate/devices` được sinh ra từ sổ này.
3. **Tài liệu bàn giao** là nơi ghi mọi thay đổi, theo quy ước khối 🆕 và đánh dấu ⚠️ Cần xác nhận.
4. **Sổ mã khách thuê:** mã gồm 4 chữ số, không trùng, không cấp lại. Mỗi mã gắn với nhóm Authelia `tnt-<mã>`, các tài khoản `tnt-<mã>-<tên>` và các máy `tnt-<mã>-…`.

**Kiểm định kỳ:**

| Khi nào | Lệnh | Kỳ vọng |
| --- | --- | --- |
| Sau mỗi lần khởi động lại host và sau mỗi đợt sửa firewall | `pve-firewall status`; `systemctl is-enabled pve-firewall` | `enabled/running`; `enabled` |
| Như trên | `nc -zv -w 3 <ip> <port>`, chạy từ phía bị chặn | Timeout |
| Sau mỗi lần sửa Nginx | `nginx -t`; `find /etc/nginx/sites-enabled -xtype l` | `nginx -t` sạch; lệnh `find` không in gì |
| Như trên | `nginx -T \| grep -E "server_name\|ssl_verify_client"` | Chỉ các site quản trị có `ssl_verify_client on` |
| Hằng ngày, chạy bằng timer | `certbot certificates`, so với `openssl s_client` | Còn hạn hơn 10 ngày; chứng chỉ đang phục vụ trùng với chứng chỉ trên đĩa |
| Hằng giờ, chạy bằng timer | `journalctl -t device-crl` | Không có `WARNING` hay `ERROR`. Nếu thấy `nginx -t that bai` thì chạy tay `nginx -t` để xem lỗi thật |
| Sau mỗi lần sửa Unbound | `unbound-checkconf /var/unbound/unbound.conf` | Sạch |
| Mỗi quý | Khôi phục thử từ backup; đối chiếu nhóm, thiết bị và principal | Khôi phục chạy được; ba nguồn khớp nhau |
| Mỗi năm | Ký lại CRL của Device Root | Xong trước `nextUpdate` |
| Sau mỗi lần sửa Authelia | `authelia validate-config`; đọc lại mọi rule `access_control` | Config hợp lệ; rule nào cũng có `subject: group:...` |

**Biểu thức kiểm tra.** Khi tên đã khớp regex, `role` còn phải nằm trong từ điển và `owner` phải có trong từ điển chủ sở hữu hoặc sổ mã khách thuê.

```
hostname       ^([a-z][a-z0-9]{2}|tnt-[0-9]{4})-(prd|stg|dev|lab)-[a-z][a-z0-9]{2}-(0[1-9]|[1-9][0-9])(-pair-[1-9][0-9]{4})?$
vip            ^([a-z][a-z0-9]{2}|tnt-[0-9]{4})-(prd|stg|dev|lab)-[a-z][a-z0-9]{2}-vip$
template       ^tpl-[a-z0-9]+-20[0-9]{4}$
user           ^[a-z][a-z0-9-]{1,31}$
user khach     ^tnt-[0-9]{4}-[a-z0-9]+$
CN thiet bi    ^[a-z][a-z0-9-]*-(lap|dsk|mob)[0-9]{2}$
nhom           ^(admins|ssh-infra|ssh-tenant|lab|tnt-[0-9]{4})$
user CSDL      ^[a-z0-9]+_(prd|stg|dev|lab)_(own|rw|ro)$
```

**Script kiểm trên host Proxmox:** [`../scripts/proxmox/vm-audit.sh`](../scripts/proxmox/vm-audit.sh). Script báo các lỗi sau: `pve-firewall` không chạy, VMID nằm ngoài các dải ở mục 3, tên sai mẫu, hậu tố `pair` trỏ tới VMID không tồn tại, VMID lệch IP, NIC thiếu `firewall=1`.

- Phải chạy trên **từng** node, vì các node không cluster với nhau. Nếu CSDL nằm ở node khác, script sẽ báo `PAIR ?`; khi đó đối chiếu tay với sổ đăng ký.
- VM không dùng cloud-init sẽ bị báo `KHONG IP`. Những VM đó cũng cần đối chiếu tay.

## 9. Áp vào tapama

**tapama có 10 VM cần đổi VMID và tên, 1 template chỉ cần đổi tên, cùng 5 thiết bị vật lý chỉ cần đổi tên trong sổ đăng ký.** VM 104 chưa tạo nên có thể tạo thẳng bằng ID mới `10022`. Các VM còn lại chuyển dần theo thứ tự ở cuối mục.

| VMID cũ | Tên cũ | IP | VMID mới | Tên mới | Ghi chú |
| --- | --- | --- | --- | --- | --- |
| 100 | `nginx-prod-01` | 10.0.10.12 | 10012 | `tpm-prd-prx-01` | Chuyển cuối cùng, vì máy này chở mọi site và đường hầm SSH |
| 101 | `apache-guacamole-01` | 10.0.10.13 | 10013 | `tpm-prd-rmt-01-pair-40013` | |
| 102 | `step-ca-01` | 10.0.10.21 | 10021 | `tpm-prd-pki-01` | Chạy hai instance: `step-ca` và `step-ca-device` |
| 103 | `teleport-proxy-01`, sau đổi thành `ssh-gw-01` | 10.0.10.20 | 10020 | `tpm-prd-bst-01` | Đổi ngay trong đợt triển khai runbook SSH CA |
| (104) | `ssh-ca-01` | 10.0.10.22 | 10022 | `tpm-prd-sca-01` | Chưa tạo, nên tạo thẳng bằng ID mới |
| 401 | `mariadb-tenant-01` | 10.0.40.13 | 40013 | `tpm-prd-mdb-01` | CSDL của Guacamole; VM 101 mang hậu tố `pair-40013`. Theo mục 2, NÊN chuyển về `mgmt`; đổi IP thì VMID đổi theo |
| 1001 | `Ela-studio-web-host` | 10.0.30.51 | 30051 | `tpm-prd-web-01` | Chủ sở hữu là `tpm` vì quản trị viên đang tự dùng |
| 1002 | `Flux-web-host` | 10.0.30.52 | 30052 | `tpm-prd-web-02` | |
| 1005 | `host-CMS-beacon` | 10.0.30.55 | 30055 | `tpm-prd-web-03` | |
| 1006 | `host-overleaf-opensrc` | 10.0.30.56 | 30056 | `tpm-prd-app-01` | |
| 1010 | `pnetlab-01` | 10.0.30.60 | 30060 | `tpm-lab-emu-01` | Lab tạm. Giữ nguyên tới khi gỡ |
| 9000 | `tpl-debian-12` | — | 9000 | `tpl-deb12-<yyyymm>` | Chỉ đổi tên |
| — | `pve-control` (hostname thật là `tapamanode1`) | 10.0.10.11 | — | `tpm-prd-pve-01` | Đổi tên node Proxmox rất rủi ro. Chỉ làm khi cài lại; trước mắt ghi tên cũ làm bí danh trong sổ |
| — | Authelia (Raspberry Pi) | 10.0.10.10 | — | `tpm-prd-sso-01` | |
| — | pfSense | 10.0.10.1 | — | `tpm-prd-fwl-01` | |
| — | Switch | 10.0.10.2 | — | `tpm-prd-swi-01` | |
| — | Wazuh | 10.0.20.10 | — | `tpm-prd-soc-01` | |

Chứng chỉ thiết bị `vamamurin` giữ nguyên tới hết hạn, vì gia hạn không đổi được CN. Lần cấp mới tiếp theo dùng CN đúng mẫu, ví dụ `vamamurin-lap01`.

**Khi đổi VMID của một VM:**

1. Snapshot, rồi backup bằng vzdump.
2. **Tạo `/etc/pve/firewall/<vmid-mới>.fw` trước khi khởi động.** File `.fw` gắn theo VMID: nếu quên bước này, VM mới sẽ chạy mà không có firewall.
3. Restore sang ID mới (`qmrestore` cho VM, `pct restore` cho LXC). Kiểm `net0` giữ đúng MAC và có `firewall=1`.
4. Sửa mọi nơi có ghi số VMID cũ:
   - hookscript `oom-adj.sh` (đang ghi 100, 102, 1010);
   - danh sách `GUESTS` trong `lab-mode`;
   - các lệnh `qm` trong runbook;
   - sổ đăng ký.
5. Đổi hostname trong OS, kể cả hậu tố `pair` của máy dùng CSDL này nếu VMID của CSDL đổi. Đăng ký lại Wazuh agent nếu tên agent đổi theo.
6. Chạy `nc` từ phía bị chặn, rồi chạy script ở mục 8. Sau đó mới xóa VM cũ.

Thứ tự chuyển: 101 → 401 → VM khách → 103 → 102 → 100. Ngoại lệ duy nhất là 104, tạo mới nên không cần chuyển. Thứ tự này theo đúng tinh thần runbook SSH CA: máy đang chở đường vào thì để cuối.

**Các điểm tapama đang lệch luật** (theo bản 2.3 ngày 21/10/2026):

| Mức | Điểm lệch | Luật | Việc cần làm |
| --- | --- | --- | --- |
| 🔴 | Chưa có bằng chứng chứng chỉ server đã tự gia hạn. Hạn dự kiến rơi vào khoảng 18–21/10, và symlink hỏng đã chặn reload trước ngày 21/10 | 7, 8 | Chạy ngay `certbot certificates`, so với `openssl s_client`, rồi `systemctl reload nginx` |
| 🔴 | Chưa có backup tự động; Authelia và ba thư mục step-ca chưa được backup | 7 | Thiết lập backup mã hóa ra ngoài host |
| 🟠 | Chưa chạy lại `nc` cho mục 4.4 và các kiểm thử P6–P11 sau sự cố `pve-firewall` | 1.5, 8 | Chạy lại toàn bộ |
| 🟠 | SSH vào VM 100 mở cho mọi nguồn | 2 | Giới hạn thành `-source 10.0.10.11` |
| 🟠 | Cổng 6 của switch nhận tag VLAN 10; DHCP bật trên VLAN 10 | 2 | Giới hạn VLAN theo từng cổng; tắt DHCP |
| ✅ | ~~Gia hạn chứng chỉ thiết bị chưa đòi MFA~~ | 5.3 | Đã triển khai `renew-gate` |
| 🟠 | Khóa gốc chỉ có một bản USB | 7 | Làm bản thứ hai, cất ở nơi khác |
| 🟡 | CSDL của Guacamole nằm ở VLAN của khách thuê | 2 | Tách instance, chuyển về `mgmt` |
| 🟡 | pfSense dùng chung tài khoản `admin`; backup config không mã hóa | 5.1, 7 | Mỗi người một tài khoản; bật mã hóa backup |
| 🟠 | Site quản trị chỉ đòi `two_factor`, rule Authelia chưa có subject nhóm | 5.2 | Thêm `subject: group:admins` cho mọi rule của site quản trị, trước khi tạo tài khoản khách thuê đầu tiên |
| 🔵 | PnetLab chạy chung VLAN với khách thuê | 2 | Chấp nhận tạm thời; gỡ khi xong đợt lab |

## 10. Checklist và ngoại lệ

**Mỗi VM hoặc LXC mới phải qua đủ các bước dưới đây. Thiếu bước nào thì máy chưa được coi là đang vận hành.**

- [ ] Chọn IP và thông số mạng theo mục 6; đăng ký IP, hostname, VMID và người chịu trách nhiệm vào sổ trước khi tạo máy. Máy dùng CSDL ở VLAN 40 thêm hậu tố `-pair-<VMID của CSDL>`
- [ ] Clone từ template hiện hành (có `serial0`, `agent`), chạy `qm resize`, đặt `onboot` theo mục 3
- [ ] Tạo `<vmid>.fw` trước khi start: `policy_in: DROP`; máy lab thêm `policy_out: DROP`. `net0` có `firewall=1`
- [ ] Thêm rule pfSense: rule DNS riêng cho host này; rule liên VLAN khai theo từng host, mô tả đúng, đặt đúng thứ tự
- [ ] Trong OS: cập nhật gói, cài `qemu-guest-agent`, `timedatectl` báo `synchronized: yes`, cài Wazuh agent
- [ ] SSH: tạm dùng tài khoản `admin` chung (xem ngoại lệ ở dưới); giữ đường SSH từ host Proxmox theo bảng luồng mục 2. Khi đã có SSH CA: cấu hình `TrustedUserCAKeys` và `AuthorizedPrincipalsFile`, thêm IP vào `PermitOpen` của bastion
- [ ] Nếu publish: Host Override → chứng chỉ ACME → vhost theo loại site ở mục 5.4 → `nginx -t` và `find -xtype l` → kiểm mã trả về (400 khi không có thiết bị, 302 khi có thiết bị). Rule Authelia của site có subject nhóm theo mục 5.2
- [ ] Chạy `nc` từ phía bị chặn; chạy script ở mục 8 trên node chứa máy
- [ ] Ghi một khối 🆕 vào tài liệu bàn giao

**Gỡ một site hoặc một máy:**

1. Xóa symlink trong `sites-enabled` **trước**, sau đó mới xóa file trong `sites-available`. Nếu làm ngược thứ tự, sẽ lặp lại sự cố 6.16.
2. Chạy `certbot delete`, xóa Host Override, xóa rule pfSense và file `.fw`.
3. Đánh dấu đã hủy trong sổ. VMID và IP để trống 30 ngày rồi mới cấp lại.

**Ngoại lệ.** Mọi sai lệch cố ý so với bộ luật phải được ghi lại, gồm: lý do, người duyệt, hạn tối đa 90 ngày và điều kiện để đóng. Bốn điều sau **không có ngoại lệ**:

- Publish cổng quản trị ra WAN.
- Dùng VPN làm đường vào.
- Đưa khóa gốc lên máy có mạng.
- Truy cập quản trị không qua access proxy. Break-glass bằng bàn phím và màn hình của host là trường hợp được phép.

**Ngoại lệ đang mở ở tapama** (tại 21/10/2026):

| Ngoại lệ | Vì sao | Điều kiện đóng |
| --- | --- | --- |
| VM 100 và VM 102 mở cổng 22 cho host Proxmox | `qm terminal` và `qm guest exec` chưa dùng được, nên đây là đường break-glass duy nhất | Chạy thử thành công đường không qua mạng, sau đó bỏ cổng 22 |
| ✅ ~~Gia hạn chứng chỉ thiết bị chỉ cần khóa thiết bị~~ | — | Đã đóng: `renew-gate` đã triển khai |
| Chặng Nginx → backend dùng `proxy_ssl_verify off` | pfSense, Proxmox và Wazuh đang dùng chứng chỉ tự ký | Backend có chứng chỉ do step-ca cấp |
| PnetLab chạy ở VLAN 30 | Lab tạm, ngắn hạn | Gỡ khi xong đợt lab |
| Tài khoản `admin` dùng chung trên máy đích; tài khoản `tapama_root` dùng chung trong Guacamole | Chỉ có 3 quản trị viên ngang hàng; SSH CA chưa triển khai | Triển khai SSH CA, hoặc có thêm quản trị viên hay khách thuê thật |

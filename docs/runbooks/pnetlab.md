# Runbook — PnetLab trên `pve-control`: đặt ở VLAN 30, publish qua Nginx (mTLS + Authelia)

> **Phiên bản:** 1.6 — 21/10/2026 · **Trạng thái (cập nhật 04/12/2026):** đã triển khai hết. VM 1010 hiện tắt (30/11), chỉ bật khi cần lab. *(Bản 1.6 — 21/10: xong tới mục 9.1; còn 9.2, 9.3, Windows Server 2012 R2 ×2.)* Nội dung cần đưa vào tài liệu bàn giao (mục 11) đã soạn ở [`../02-ban-giao-bo-sung-v2.3.md`](../02-ban-giao-bo-sung-v2.3.md).
> **Mục đích:** chạy bài lab PnetLab (Windows Server 2012 R2, Windows 10 Pro, Kali, Metasploitable 2) trên `pve-control` (hostname `tapamanode1`), truy cập từ Internet theo đúng mô hình site quản trị: Nginx 443 → mTLS thiết bị → Authelia 2FA → PnetLab. **Lab tạm** — gỡ toàn bộ theo mục 10 khi kết thúc đợt lab.
> **Liên quan:** [`../01-ban-giao-he-thong.md`](../01-ban-giao-he-thong.md) bản 2.2 (mục 3, 4.3, 4.4, 4.8, 5, 8; số rule pfSense theo mục 4.3); `config-pfSense.home.arpa-20260925072618.xml`; [`device-ca-mtls.md`](device-ca-mtls.md) (`mtls-device.conf`, cấp và thu hồi chứng chỉ thiết bị); [`ssh-ca-bastion.md`](ssh-ca-bastion.md) (mục 2.3–2.4: nhóm, validate và restart Authelia).
> **Quy ước:** như hai runbook trước — **⚠️ Cần kiểm** là điểm chưa xác minh được trên hệ thống thật, nhất là chi tiết của bản PnetLab tải về. Danh sách đầy đủ ở Phụ lục B.
> **Ký hiệu:** `<cn>` là CN chứng chỉ thiết bị (hiện là `vamamurin`); `<disk>` là khóa đĩa của VM 1010 sau khi import (`scsi0`, `sata0`…); `<so>` là số partition.

| Phiên bản | Ngày | Nội dung |
|---|---|---|
| 1.0 | 20/10/2026 | Bản đầu |
| 1.1 | 20/10/2026 | Đặt PnetLab ở VLAN 30 có sẵn — không đụng switch, không thêm interface pfSense. VMID 1010, IP 10.0.30.60 theo quy tắc 10xx. Rule pfSense của PnetLab nằm trên rule "VLAN30 → Internet"; `1010.fw` chặn chiều ra tới mọi dải nội bộ. Thêm bẫy và kiểm thử riêng của VLAN 30; mục 10 thành quy trình gỡ sau đợt lab |
| 1.2 | 20/10/2026 | Viết lại 3.1 theo lần chạy thật: OVA chính thức là PNET 4.2.10, chỉ phát qua Google Drive và Mega; upload qua web cần thêm `client_max_body_size 0` vào location `/authelia` của Nginx (lỗi 413 ở subrequest); hàm `gd` tải file Drive trên host; kiểm checksum bằng `.mf`. 4.5: nâng cấp khỏi 4.2.10 (CVE-2025-40629) ngay sau P4. Thêm bẫy #13–#14, kiểm thử P16 |
| 1.3 | 20/10/2026 | 3.1: `nginx -t` phải sạch trước khi sửa (symlink hỏng `sites-enabled/test.conf`, bẫy #15); sửa đúng `snippets/authelia.conf`, không phải vhost `sites-available/authelia.conf`; kiểm trùng lặp bằng `nginx -T`; hiệu chỉnh ghi chú về `proxy_pass_request_body`/`Content-Length`; ghi kết quả tái hiện trên Nginx thử. Mục 10: kiểm symlink hỏng sau khi gỡ |
| 1.4 | 20/10/2026 | 3.1: đổi cách sửa — không thêm gì vào `snippets/authelia.conf`; bỏ `client_max_body_size 0` khỏi snippet `stream` và đặt giới hạn hữu hạn ở cấp `server` của `proxmox.conf`. Các site khác giữ 64M. Ghi nhận `portal` dùng snippet tiêu chuẩn |
| 1.5 | 20/10/2026 | Mục 7.0 mới: bảng image được cung cấp (Cisco IOL/Dynamips + Kali/Metasploitable/pfSense/Win7), đường dẫn đặt theo loại (qemu/iol/dynamips), ghi chú bản quyền Cisco, không nối Cloud0/pnet_nat, và phương án thay Kali bằng Arch/BlackArch |
| 1.6 | 21/10/2026 | Ghi nhận triển khai 20–21/10: chép file lớn bằng ổ CD ảo (bẫy #16, sau sự cố `scp` làm treo pfSense); gỡ ổ CD cần tắt hẳn VM; topo 7.5 đã dựng, IOL chạy được; chính sách NAT cho node; tránh tab Store; P11 trượt và đã sửa (mục 8). Lab thật: Windows Server 2012 R2 ×2 cấu hình thấp thay cho 2012/2019 trong đề |

---

## 0. Kiến trúc và quyết định thiết kế

### 0.1 Luồng

```
 Laptop (Internet), trình duyệt có chứng chỉ thiết bị
        │ https://pnetlab.tapama.cloud
        ▼
 pfSense NAT 443 ─► Nginx 10.0.10.12    mtls-device.conf + ssl_verify_client on   thiếu/sai/thu hồi -> 400
                                         Authelia two_factor                        chưa đăng nhập   -> 302
        │ HTTP + WebSocket   (pfSense: chỉ 10.0.10.12 -> 10.0.30.60:80)
        ▼
 VLAN 30 DMZ ── VM 1010 pnetlab-01 10.0.30.60        (VM khách 1001–1006 tắt trong giờ lab)
                Proxmox FW  IN : :80 từ Nginx, :22 từ host 10.0.10.11
                            OUT: DNS -> 10.0.30.1; TCP 80/443, UDP 123 chỉ ra Internet
                                 chặn 10/8, 172.16/12, 192.168/16 — kể cả VM khách cùng VLAN
                            macfilter: frame của node lab không ra được VLAN 30
        │ (bridge nội bộ bên trong PnetLab)
        ▼
 Topo lab: Kali ── Windows Server 2012 R2 ── Windows 10 ── Metasploitable 2
```

Ba trụ được kiểm ở đúng chỗ như các site quản trị khác: thiết bị (Nginx mTLS + CRL), người dùng (Authelia 2FA), ủy quyền (tài khoản PnetLab + firewall hai lớp). Ngoài giờ lab, VM 1010 tắt: Nginx trả 502 và không còn gì để tấn công.

### 0.2 Quyết định

| Quyết định | Lựa chọn | Lý do |
|---|---|---|
| Nơi chạy | VM 1010 `pnetlab-01` trên `pve-control`, chỉ bật ở chế độ lab (VM 1001–1006 tắt) | Không đủ RAM chạy cả hai; VM tắt thì không còn bề mặt tấn công |
| Mạng | VLAN 30 (DMZ) có sẵn — coi PnetLab là workload khách thuê tạm thời | VLAN 30 vốn dành cho workload không tin cậy: pfSense cấm khởi tạo kết nối về VLAN 10/20/40 (trừ cổng Wazuh). Không đụng switch, không thêm interface; gỡ gọn khi xong |
| Không dùng VLAN 10 | — | VLAN 10 chứa Authelia (Raspberry Pi), host Proxmox và switch — máy vật lý, không lớp Proxmox FW nào che (mục 4.4 và 4.6 #9 tài liệu bàn giao). Máy chạy Kali không được đứng cạnh chúng |
| Định danh | VMID 1010, IP 10.0.30.60 | Theo quy tắc 10xx của VLAN 30 và cách đánh IP hiện có (1001 → .51 … 1006 → .56). Nằm ngoài dải DHCP .100–.200 |
| Lối vào | Nginx 443 + mTLS thiết bị + Authelia `two_factor`, như `wazuh`/`proxmox` — dù máy nằm ở VLAN khách thuê | VLAN quyết định máy đứng cạnh ai; ai được vào thì do mTLS + Authelia quyết định. PnetLab cho console Kali nên không mở theo kiểu site khách thuê (`flux`, `ela`, `overleaf`) |
| Tách khỏi VM khách cùng VLAN | `1010.fw` chặn chiều ra tới mọi dải nội bộ; VM khách vốn có `policy_in DROP`; `lab-mode` không bao giờ chạy chồng | Lưu lượng cùng VLAN không đi qua pfSense — chỉ Proxmox FW thấy |
| Egress của PnetLab | pfSense: rule riêng cho 10.0.30.60 đặt **trên** rule "VLAN30 → Internet" — chỉ DNS, 80/443, 123, còn lại chặn. Proxmox FW: tương tự | Rule VLAN 30 hiện cho cả subnet ra Internet mọi cổng; PnetLab không được hưởng mức đó |
| Console node | HTML5 console qua cùng vhost | Không mở telnet/VNC/RDP; bỏ EVE Client Pack |
| Node lab ra mạng thật | Chặn bằng `macfilter` của Proxmox FW: `Cloud0` không dùng được | Bài lab chỉ cần mạng nội bộ; Kali dựng sẵn đã có Metasploit |
| Quản trị hệ điều hành | Console Proxmox; SSH chỉ từ host `10.0.10.11`, chỉ bằng khóa | Giống đường break-glass của VM 100/102 |
| Đĩa | 100 GiB thin trên `local-lvm`, `discard=on,ssd=1` | Đủ cho bốn image nếu giữ kỷ luật ở mục 7 |
| RAM | 9 GiB cố định; giữ thiết bị balloon, không đặt mức tối thiểu | Proxmox bơm balloon vào PnetLab thì kernel bên trong sẽ giết node; giữ thiết bị để RAM được giải phóng trả về host |
| Khởi động cùng host | `onboot = 0` | Host khởi động lại thì chỉ chế độ thường lên — không bao giờ chạy chồng |
| Bảo vệ control plane khi thiếu RAM | Hookscript OOM: PnetLab bị hy sinh trước, Nginx/step-ca được giữ | Host đang cấp RAM vượt mức |
| Vòng đời | Lab tạm — gỡ theo mục 10 | Không để lại rule, chứng chỉ, bản ghi DNS hay đĩa thừa |

### 0.3 Ngân sách tài nguyên

**RAM trong VM 1010:**

| Thành phần | RAM |
|---|---|
| Bản thân PnetLab | ~1 GiB |
| Windows Server 2012 R2 | 2 GiB |
| Windows 10 Pro (64-bit) | 2 GiB — mức tối thiểu của Microsoft |
| Kali | 2 GiB — mức Kali khuyên cho bản desktop |
| Metasploitable 2 | 512 MiB |
| **Tổng** | **~7,5 GiB** trong VM 9 GiB |

**Cập nhật 21/10:** lab thật dùng **hai** Windows Server 2012 R2 cấu hình thấp (2 GiB mỗi máy) thay cho 2012 (16 GB) / 2019 (32 GB) trong đề — con số của đề vượt cả RAM host (15,35 GiB). Tổng đủ bộ thành ~9,5 GiB, vượt VM 1010: **không start mọi node cùng lúc**, start theo nhóm cần dùng. Topo kiểm thử 7.5 (IOL ×2 + VPCS) chỉ ~1 GiB.

Ở chế độ lab, host trống ~9,4 GiB (đo 20/10). VM 9 GiB chỉ để lại ~0,4 GiB cho host; KSM (trang trùng và trang số 0 của Windows) cùng zram gánh phần thiếu. Khi VM 104 (runbook SSH CA) đã chạy, hạ VM 1010 xuống 8 GiB.

**Đĩa trong VM 1010** (ước lượng — đo thật ở 7.4):

| Thành phần | Dung lượng |
|---|---|
| Hệ thống PnetLab | ~15 GB ⚠️ |
| Windows Server 2012 R2 (đã dọn, nén) | 8–10 GB |
| Windows 10 Pro (đã dọn, nén) | 10–14 GB |
| Kali (image QEMU dựng sẵn) | 15–20 GB |
| Metasploitable 2 | ~2 GB |
| ISO cài đặt — xóa ngay sau khi cài | ~10 GB tạm thời |
| Overlay node của một buổi lab — wipe sau buổi | 5–10 GB |
| **Đỉnh** | **~70–80 GB** |

### 0.4 Các bẫy — đọc trước khi làm

1. **"Available" của `local-lvm` không trừ dung lượng đã khai cho đĩa VM.** LVM-thin chỉ trừ phần đã ghi thật. Pool đầy là mọi VM trên `local-lvm` cùng lỗi ghi. Xem 1.2 và 9.3.
2. **Xóa file trong PnetLab không tự trả chỗ cho pool.** Cần cả `discard=on` trên đĩa Proxmox lẫn `fstrim` trong PnetLab; thiếu một trong hai thì dung lượng thật chỉ tăng.
3. **Không nối node vào `Cloud0`.** `Cloud0` (`pnet0`) bridge thẳng ra NIC của VM 1010. `macfilter` của Proxmox FW chặn frame mang MAC lạ — đó là chủ ý. Ngoài ra bridge `pnet0` có thể đổi MAC theo cổng mới gắn vào, khi đó chính PnetLab mất mạng. ⚠️ Cần kiểm (P13).
4. **Thứ tự rule pfSense trên VLAN 30.** Rule "Allow vlan30 to internet" (#22) cho cả subnet ra Internet mọi cổng. Bốn rule của PnetLab (2.3) phải nằm **trên** #21 và #22, và rule DNS phải nằm trên rule chặn — pfSense dừng ở rule khớp đầu tiên.
5. **Rule Guacamole #7/#8 phủ cả VLAN 30** (`10.0.10.13 → VLAN30:22` và `:3389`). Ở tầng pfSense, Guacamole chạm được PnetLab; lớp chặn là `1010.fw`. Không nới `policy_in` của VM 1010 và không tạo kết nối Guacamole tới nó.
6. **VLAN 30 có DHCP (.100–.200) và Snort (IDS).** PnetLab dùng IP tĩnh ngoài dải DHCP. Cảnh báo Snort từ `10.0.30.60` khi tải công cụ hoặc image là nhiễu của lab — lọc theo IP này, không thêm suppress cho cả subnet.
7. **Không đưa `10.0.30.60` vào alias `TENANT_VMS`** của runbook SSH CA — bastion không có việc gì vào PnetLab.
8. **Chép nguyên các dòng Authelia từ `wazuh.conf`**, không tự viết. Thiếu một dòng là site mở ra Internet mà không qua 2FA.
9. **Mỗi `location` chỉ include một snippet proxy** (mục 5.2 tài liệu bàn giao). PnetLab cần `proxy-params-stream.conf`: HTML5 console là WebSocket, phiên dài.
10. **Proxmox FW phải bật đủ ba cấp**: Datacenter, VM (`enable: 1`), cờ `firewall=1` trên NIC — **và dịch vụ `pve-firewall` phải đang chạy** (`pve-firewall status`). Thiếu một trong bốn là mọi rule ở 3.3 vô tác dụng. Ghi nhận 21/10: quên bật `pve-firewall` → P11 trượt.
11. **OVA xuất từ VMware thường không khai bộ điều khiển SCSI.** Đặt `virtio-scsi-single`; không boot được thì đổi về `lsi`.
12. **Không chạy chồng chế độ lab và chế độ thường** — chỉ chuyển bằng `lab-mode` (3.5).
13. **Upload file > 64 MB qua `proxmox.tapama.cloud` bị chặn ở subrequest Authelia.** Location `/authelia` không include snippet `stream` nên thừa hưởng `client_max_body_size 64M` của `nginx.conf`. Dấu hiệu trong `proxmox.error.log`: `client intended to send too large body ... subrequest: "/authelia"` rồi `auth request unexpected status: 413`; thanh tiến trình chạy được một đoạn rồi về 0, lặp lại mỗi 30 giây. Sửa ở 3.1 trước khi upload OVA hay ISO.
14. **`wget` link Google Drive chỉ nhận trang HTML ~2 KB.** Dùng hàm `gd` (3.1). Không `wget -c` tiếp vào một file đang chứa trang HTML — file sẽ thành HTML + OVA và hỏng.
15. **Symlink hỏng trong `sites-enabled` chặn mọi `nginx -t` và reload.** Xóa file trong `sites-available` mà quên symlink thì `nginx -t` báo `open() ... failed (2: No such file or directory)` và `systemctl reload nginx` thất bại. Nginx đang chạy vẫn phục vụ cấu hình cũ nên không ai thấy — nhưng hook reload của certbot cũng hỏng (chứng chỉ gia hạn xong không được nạp), và script CRL trả lại CRL cũ mỗi lần có bản mới, ghi `ERROR: nginx -t that bai voi CRL moi` (thông báo đổ lỗi cho CRL, nguyên nhân thật là symlink). CRL intermediate hạn 7 ngày: CRL đang dùng hết hạn là Nginx từ chối **mọi** thiết bị ở các site quản trị. Gỡ site nào thì xóa symlink trước, rồi `sudo find /etc/nginx/sites-enabled -xtype l` phải không in gì.
16. **Chép file lớn host → PnetLab bằng `scp` đi vòng qua pfSense.** Host (VLAN 10) và VM 1010 (VLAN 30) cùng máy nhưng khác VLAN: mỗi byte qua `ue0` (USB, mục 6.1/6.2 tài liệu bàn giao) hai lần, Snort trên `opt3` soi cả luồng. Ghi nhận 20/10: `scp` 10 GB tới 87% thì mất truy cập toàn hệ thống. Dùng ổ CD ảo (7.0) hoặc `rsync --bwlimit`.

---

## 1. Kiểm tra tiền đề

### 1.1 Host Proxmox

```bash
cat /sys/module/kvm_intel/parameters/nested         # Y
swapon --show                                       # co /dev/zram0 PRIO 100 (Phu luc C)
grep -E '^enable' /etc/pve/firewall/cluster.fw      # enable: 1
pve-firewall status                                 # Status: enabled/running (21/10: tung bi tat - P11)
pvesm status                                        # local-lvm con du cho dia 100 GiB
grep -l '10.0.30.60' /etc/pve/qemu-server/*.conf    # khong in gi = chua VM nao khai IP nay
```

Trên pfSense, **Diagnostics → ARP Table**: không có dòng `10.0.30.60`.

### 1.2 Thin pool — đọc đúng con số

`pvesm status` của `local-lvm` là số thật: *Used* là khối đã ghi, *Available* là khối còn trống trong pool. Nó **không** trừ dung lượng khai cho từng đĩa — đĩa 40 GiB của Overleaf chỉ chiếm phần Overleaf đã ghi.

- Không có "đụng độ" giữa các VM: mỗi đĩa là một thin LV riêng, VM này không ghi được vào khối của VM khác.
- Rủi ro thật là **hết pool**: tổng phần ghi thật chạm 100% thì mọi VM trên `local-lvm` cùng lỗi ghi, có thể treo hoặc hỏng filesystem. Hết metadata (`Meta%`) còn tệ hơn.
- Ngày 20/10: pool 349 GiB, đã ghi 76 GiB. Tổng dung lượng khai theo `qm list` là 199 GiB; thêm 100 GiB cho PnetLab là ~300 GiB — kể cả khi mọi đĩa bị ghi đầy vẫn chưa tràn. Snapshot cũ (`pre-mtls`, `pre-stepca`…) cũng ăn dần pool khi VM gốc thay đổi.

```bash
lvs pve                                    # dong 'data' = thin pool: Data% va Meta%, giu duoi 80%
pvesm list local-lvm                       # tung dia va dung luong khai bao
lvs --noheadings --nosuffix --units g -o lv_size,pool_lv pve \
  | awk '$2=="data"{s+=$1} END{printf "Tong dung luong khai trong pool: %.0f GiB\n", s}'
```

Con số cuối gồm cả snapshot nên là mức xấu nhất; so với *Total* của `local-lvm` (349 GiB).

### 1.3 Việc làm trước

```bash
qm snapshot 100 pre-pnetlab                 # Nginx: duong lui cho muc 5
qm set 102 --allow-ksm 0                    # VM giu intermediate key: khong gop trang voi VM khac
qm reboot 102                               # ap dung allow-ksm; step-ca gian doan vai chuc giay
```

- Làm tương tự `allow-ksm 0` cho VM 104 khi tạo theo runbook SSH CA. Lý do: PnetLab đưa Kali và Windows lên cùng host với các VM giữ khóa CA, mà KSM mở đường side-channel giữa các VM (Proxmox khuyên bên cung cấp hosting cân nhắc tắt KSM).
- Datacenter → Storage → `local` → Content: thêm **Import** và **Snippets**.
- Backup cấu hình Authelia trên Raspberry Pi: `sudo cp -a /opt/authelia/config /opt/authelia/config.bak-$(date +%F)`.
- Backup config pfSense — bật mã hóa (4.6 #11).
- zram trên host: Phụ lục C.

---

## 2. pfSense — không đụng switch, không thêm interface

VLAN 30 đã có sẵn trên trunk, trên `vmbr0` và trong Unbound (interface `opt3`, ACL `Allow_VLANs` đã gồm 10.0.30.0/24), nên chỉ cần alias, Host Override và rule.

### 2.1 Alias và DNS

1. **Firewall → Aliases → Ports:** tạo `LAB_WEB` = `80`, `443`.
2. **Services → DNS Resolver → Host Overrides:** `pnetlab.tapama.cloud` → `10.0.10.12`.

### 2.2 Rule trên VLAN 10 (`opt1`)

| Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|
| tcp | 10.0.10.12 | 10.0.30.60:80 | Nginx → PnetLab web |
| tcp | 10.0.10.11 | 10.0.30.60:22 | Proxmox → PnetLab SSH (chuyển image, break-glass) |

### 2.3 Rule trên VLAN 30 (`opt3`) — thứ tự quan trọng

Tạo bốn rule rồi **kéo lên đầu** tab VLAN30, trên rule Wazuh (#21) và "Allow vlan30 to internet" (#22):

| Thứ tự | Hành động | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|---|
| 1 | Pass | tcp/udp | 10.0.30.60 | (self):53 | PnetLab → DNS |
| 2 | Pass | tcp | 10.0.30.60 | **NOT** RFC1918 : `LAB_WEB` | PnetLab ra Internet (web) |
| 3 | Pass | udp | 10.0.30.60 | **NOT** RFC1918 : 123 | PnetLab NTP |
| 4 | Block, bật log | any | 10.0.30.60 | any | PnetLab — chặn mọi thứ còn lại |
| … | | | | | Các rule cũ: #21 Wazuh, #22 VLAN30 → Internet, #23–26 DNS từng host |

- Không có rule 4, PnetLab rơi xuống #22 và ra Internet mọi cổng — đúng thứ cần chặn với một máy chạy Kali.
- Rule 4 cũng chặn luôn cổng Wazuh mà #21 mở cho cả subnet. Nếu cài Wazuh agent trong PnetLab, thêm một rule pass `10.0.30.60 → 10.0.20.10:1514-1515` **trên** rule 4 (và rule tương ứng trong `1010.fw`).
- Sau khi lưu: backup config (mã hóa). Kiểm thứ tự từ shell pfSense:

```bash
pfctl -sr | grep -n 'ue0.30'        # cac dong 10.0.30.60 phai co so dong NHO HON dong "from 10.0.30.0/24 to ! <RFC1918>"
```

---

## 3. VM 1010 `pnetlab-01`

### 3.1 Đưa file OVA lên host

OVA chính thức trên trang tải của PnetLab (kiểm 20/10/2026) là **PNET 4.2.10**, khoảng 2 GB, chỉ phát qua Google Drive (link chính, Backup 1) và Mega (Backup 2). Trang không công bố checksum. Bản 4.2.10 dính CVE-2025-40629 — nâng cấp ở 4.5.

**Cách A — upload từ laptop qua giao diện Proxmox** (khi đã tải OVA bằng trình duyệt)

Bước 1, làm một lần trên Nginx (VM 100). Location `/authelia` không include snippet `stream` nên thừa hưởng `client_max_body_size 64M` của `nginx.conf`. File lớn hơn bị từ chối ngay ở subrequest xác thực; `auth_request` đổi lỗi đó thành 500, Nginx đọc-bỏ phần dữ liệu còn lại thêm tối đa 30 giây (`lingering_time` mặc định) rồi cắt kết nối, và trình duyệt gửi lại từ đầu (bẫy #13).

Trước khi sửa, cấu hình hiện tại phải test sạch — symlink hỏng làm mọi lần test và reload thất bại (bẫy #15):

```bash
sudo nginx -t
sudo find /etc/nginx/sites-enabled -xtype l          # khong in gi moi dung
```

Xem mọi chỗ đang khai `client_max_body_size` và block `/authelia` nằm ở file nào (`nginx -T` in tên từng file trước nội dung của nó):

```bash
sudo nginx -T 2>/dev/null | grep -nE '^# configuration file|client_max_body_size|location /authelia'
```

Cách sửa: **giới hạn hữu hạn ở cấp `server` của riêng `proxmox.conf`**, không đụng `snippets/authelia.conf` (snippet dùng chung cho pfsense, wazuh, portal, proxmox). Block `location = /authelia` được include ở cấp `server` nên thừa hưởng giá trị này, và chỉ trong vhost Proxmox.

1. Bỏ dòng `client_max_body_size 0;` khỏi `snippets/proxy-params-stream.conf` — hiện chỉ `proxmox.conf` include snippet này (`grep -rn proxy-params-stream.conf /etc/nginx/`). Còn giữ thì `location /` vẫn là 0, file vượt giới hạn sẽ bị chặn ở subrequest (500 + cắt sau 30 s) thay vì nhận 413 gọn.
2. Trong `proxmox.conf`, thêm ở cấp `server` (ví dụ ngay dưới `error_log`):

```nginx
    client_max_body_size 10G;  # ISO/OVA lon nhat can upload; ap cho ca location / va subrequest /authelia
```

```bash
sudo nginx -t && sudo systemctl reload nginx
sudo nginx -T 2>/dev/null | grep -nE '^# configuration file|client_max_body_size'
# dung ba noi: nginx.conf 64M, overleaf.conf 100M, proxmox.conf 10G (gia tri dang dung tu 21/10)
```

- Các site khác không đổi: pfsense, wazuh, portal vẫn 64M ở cả `location /` lẫn `/authelia`.
- Proxmox từ không giới hạn (ý định ban đầu của snippet `stream`, bị subrequest chặn ngầm ở 64M) thành giới hạn hữu hạn. File lớn hơn nhận 413 ngay ở `location /`, Authelia không bị gọi.
- `pnetlab.conf` (mục 5.2) include snippet `stream` sẽ thừa hưởng 64M — đủ cho import lab; image đưa vào qua SSH (mục 7).
- Snippet Authelia đã có sẵn `proxy_pass_request_body off;` và `proxy_set_header Content-Length "";` (kiểm 20/10).
- Không sửa nhầm `sites-available/authelia.conf`: đó là vhost công khai `auth.tapama.cloud`, không có mTLS.

Đã thử trên Nginx 1.24 với cùng bố cục: trước khi sửa, POST 100 MB vào site kiểu `proxmox` → 500 với đúng hai dòng log như log thật, upload kiểu trình duyệt bị cắt sau 29,9 s. Sau khi sửa (giới hạn thử 150M): 100 MB → 200; 200 MB → 413 ở `location /`, Authelia không bị gọi; site kiểu `wazuh` và `portal` vẫn 413 với 100 MB.

Bước 2 — upload: Proxmox → `local` → **Import** → Upload. File nằm ở `/var/lib/vz/import/<ten-file>.ova`. Nếu vẫn lỗi: `sudo tail -f /var/log/nginx/proxmox.error.log` trên VM 100, và `ls -lh /var/tmp/pveupload-*` trên host (file tạm phải lớn dần).

**Cách B — tải thẳng trên host.** `wget` link Drive chỉ nhận trang HTML ~2 KB (bẫy #14). Hàm `gd` (bản đầy đủ: [`../../scripts/proxmox/gd.sh`](../../scripts/proxmox/gd.sh)) làm như nút "Download anyway": giữ cookie, gửi đủ các trường của form xác nhận, và in thông báo của Google nếu không lấy được file. Hàm chỉ sống trong phiên shell hiện tại.

```bash
source gd.sh
install -d /var/lib/vz/import/pnetlab && cd /var/lib/vz/import/pnetlab
gd <file-id-link-chinh> PNET_4.2.10.ova      # link chinh tren trang tai PnetLab; dut giua chung thi chay lai dung lenh nay de tai tiep
gd <file-id-backup-1>   PNET_4.2.10-b1.ova   # Backup 1 - chi khi link chinh bao "Quota exceeded"
```

"Quota exceeded" nghĩa là file đã bị tải quá nhiều trong thời gian gần đây: đợi vài giờ (có thể tới một ngày), dùng Backup 1, hoặc tải bản Mega trên laptop rồi theo Cách A. Hàm đã chạy được với Google thật (OVA, gói 5.0.1). Bản 20/10 tối thêm kiểm lỗi HTTP và file rỗng — bản trước nhận nhầm phản hồi rỗng thành file 0 byte.

**Kiểm và giải nén** (cả hai cách):

```bash
cd /var/lib/vz/import/pnetlab
OVA=/var/lib/vz/import/<ten-file>.ova     # Cach A; Cach B: OVA=PNET_4.2.10.ova
file "$OVA"                               # POSIX tar archive
tar tvf "$OVA"                            # .ovf + .vmdk (thuong co .mf)
tar xf "$OVA"
ALG=$(grep -oPm1 '^SHA\K[0-9]+' *.mf); sed -E 's/^SHA[0-9]+\((.*)\)= *([0-9a-fA-F]+)\r?$/\2  \1/' *.mf | sha${ALG}sum -c
```

Mọi dòng phải `OK`. File `.mf` nằm ngay trong OVA nên chỉ bắt được file hỏng khi tải hay giải nén, không chứng minh được nguồn — nguồn dựa vào link trên trang chính thức. Storage `local` còn ~74 GiB, đủ chỗ. Xóa sau khi VM boot được (3.6).

### 3.2 Import và cấu hình

```bash
qm importovf 1010 /var/lib/vz/import/pnetlab/<ten-file>.ovf local-lvm --dryrun   # xem truoc
qm importovf 1010 /var/lib/vz/import/pnetlab/<ten-file>.ovf local-lvm
qm config 1010                                  # tim <disk>: dong scsi0/sata0/ide0 tro toi vm-1010-disk-0

qm set 1010 --name pnetlab-01 --ostype l26 --cpu host --cores 6 --memory 9216 \
  --scsihw virtio-scsi-single --onboot 0 \
  --net0 virtio,bridge=vmbr0,tag=30,firewall=1
qm set 1010 --<disk> local-lvm:vm-1010-disk-0,discard=on,ssd=1     # dung ten volume trong qm config
qm set 1010 --boot order=<disk>
```

- Bridge và tag lấy theo VM khách hiện có: `qm config 1001 | grep ^net0`.
- **Không** đặt `--balloon`. Không có dòng `balloon:` trong `qm config 1010` nghĩa là thiết bị balloon vẫn có và RAM cố định 9 GiB.
- Kích thước đĩa: xem `qm config 1010`. Nhỏ hơn 100G thì `qm resize 1010 <disk> 100G` rồi nới filesystem ở 4.3. Lớn hơn thì để nguyên — đĩa thin chỉ chiếm phần đã ghi; đừng thu nhỏ.

### 3.3 Proxmox Firewall — tạo **trước** khi khởi động VM

`/etc/pve/firewall/1010.fw` (bản file: [`../../configs/proxmox/firewall/1010.fw`](../../configs/proxmox/firewall/1010.fw)):

```
[OPTIONS]
enable: 1
policy_in: DROP
policy_out: DROP
macfilter: 1

[RULES]
IN ACCEPT -source 10.0.10.12 -p tcp -dport 80 # Nginx -> PnetLab web - NO DELETE
IN ACCEPT -source 10.0.10.11 -p tcp -dport 22 # host Proxmox -> SSH (chuyen image, break-glass)
OUT ACCEPT -dest 10.0.30.1 -p udp -dport 53 # DNS -> pfSense
OUT ACCEPT -dest 10.0.30.1 -p tcp -dport 53 # DNS -> pfSense
OUT DROP -dest 10.0.0.0/8 # khong cham mang noi bo - ke ca VM khach cung VLAN 30
OUT DROP -dest 172.16.0.0/12 # dai noi bo
OUT DROP -dest 192.168.0.0/16 # dai noi bo, gom ca mang WAN 192.168.1.0/24
OUT ACCEPT -p tcp -dport 80 # web ra Internet
OUT ACCEPT -p tcp -dport 443 # web ra Internet
OUT ACCEPT -p udp -dport 123 # NTP
```

- Rule xét từ trên xuống, khớp đầu tiên thì dừng: DNS tới `10.0.30.1` phải nằm trên ba dòng DROP.
- Ba dòng DROP là thứ tách PnetLab khỏi VM khách cùng VLAN 30 — lưu lượng cùng VLAN không bao giờ qua pfSense.
- `policy_out: DROP` là lớp chặn thứ hai sau pfSense cho một máy chạy công cụ tấn công. Firewall theo dõi trạng thái kết nối nên phản hồi cho Nginx và host vẫn đi được.
- `macfilter: 1` là mặc định, ghi ra để làm tài liệu sống: VM chỉ được gửi frame bằng MAC của chính NIC, nên node lab nối `Cloud0` không ra được VLAN 30.
- Lưu lượng giữa các node lab nằm hoàn toàn bên trong VM 1010, không đi qua các rule này.
- Một tính năng PnetLab cần cổng khác: thêm tạm `log_level_out: info` vào `[OPTIONS]`, xem log firewall của VM 1010, rồi mở đúng cổng đó ở cả hai lớp.

### 3.4 Hookscript OOM

Script: [`../../scripts/proxmox/oom-adj.sh`](../../scripts/proxmox/oom-adj.sh) — đặt ở `/var/lib/vz/snippets/oom-adj.sh`.

```bash
chmod +x /var/lib/vz/snippets/oom-adj.sh
for id in 100 102 1010; do qm set $id --hookscript local:snippets/oom-adj.sh; done
echo -500 > /proc/$(cat /run/qemu-server/100.pid)/oom_score_adj     # VM dang chay: ap ngay
echo -500 > /proc/$(cat /run/qemu-server/102.pid)/oom_score_adj
```

### 3.5 Script `lab-mode`

Script: [`../../scripts/proxmox/lab-mode`](../../scripts/proxmox/lab-mode) — đặt ở `/usr/local/sbin/lab-mode`, `chmod 755`.

- Một VM không tắt kịp trong thời gian chờ thì script dừng lại, không bật chồng.
- VM 1010 cùng dải VMID 10xx với VM khách nhưng **không** nằm trong `GUESTS` — đừng dùng lệnh kiểu "tắt mọi VM 1000+".

### 3.6 Khởi động lần đầu

```bash
lab-mode on                      # tat VM khach, bat 1010
```

Mở console: Proxmox → VM 1010 → Console. Boot được và vào mạng (4.2) thì xóa thư mục giải nén `rm -rf /var/lib/vz/import/pnetlab` và, nếu dùng Cách A ở 3.1, cả file đã upload `rm /var/lib/vz/import/<ten-file>.ova`.

---

## 4. PnetLab — cấu hình lần đầu (console VM 1010)

### 4.1 Trình hướng dẫn lần đầu ⚠️

Đăng nhập bằng tài khoản mặc định ghi trong tài liệu của bản PnetLab tải về. Khi trình hướng dẫn hỏi:

| Mục | Giá trị |
|---|---|
| Mật khẩu root | Mật khẩu mới, lưu trong trình quản lý mật khẩu |
| Hostname / domain | `pnetlab-01` / `tapama.cloud` |
| IP | Tĩnh `10.0.30.60/24`, gateway `10.0.30.1`, DNS `10.0.30.1` |
| NTP | `ntp.ubuntu.com` hoặc pool công cộng (UDP 123 đã mở) |
| Proxy | Không dùng |

### 4.2 Kiểm tra

```bash
ip -br addr                                  # pnet0 (hoac eth0) mang 10.0.30.60/24
egrep -c '(vmx|svm)' /proc/cpuinfo           # > 0: ao hoa long chay duoc
ss -lntp | grep -E ':(80|443) '              # cong web cua PnetLab - runbook gia dinh :80
getent hosts www.kali.org                    # DNS qua pfSense
curl -sI https://www.kali.org | head -1      # ra Internet qua 443
systemctl enable --now fstrim.timer          # tra cho trong cho thin pool hang tuan
```

Cổng web khác 80 thì sửa cho khớp ở ba nơi: `proxy_pass` (5.2), rule pfSense (2.2) và `1010.fw` (3.3).

**DNS (ghi nhận 20/10, bản 4.2.10):** trình hướng dẫn ghi đúng `dns-nameservers 10.0.30.1` vào `/etc/network/interfaces`, nhưng `/etc/resolv.conf` là file thường chứa `nameserver 8.8.8.8` — dòng `dns-*` chỉ có tác dụng khi cài gói `resolvconf`. Hai lớp firewall chặn DNS ra ngoài nên máy không phân giải được tên. Sửa: `echo "nameserver 10.0.30.1" > /etc/resolv.conf`, rồi khởi động lại VM và kiểm lại. Nếu bị ghi đè lại, tìm thủ phạm bằng `grep -rl 8.8.8.8 /etc /opt/unetlab 2>/dev/null`. ⚠️

### 4.3 Nới filesystem — chỉ khi đã `qm resize` ở 3.2

```bash
lsblk -f                                     # xac dinh partition chua / (hoac PV cua LVM)
growpart /dev/sda <so>
# / nam tren LVM:
pvresize /dev/sda<so> && lvextend -r -l +100%FREE <duong-dan-LV-cua-/>
# / la partition thuong:
# resize2fs /dev/sda<so>
df -h /
```

⚠️ Bố cục đĩa tùy bản PnetLab.

### 4.4 SSH chỉ bằng khóa, chỉ từ host

Trên host (một lần, nhập mật khẩu root của PnetLab):

```bash
ssh-copy-id -i /root/.ssh/id_ed25519.pub root@10.0.30.60
```

Trong PnetLab, giữ console Proxmox mở trong lúc sửa:

```bash
grep -i '^Include' /etc/ssh/sshd_config      # can: Include /etc/ssh/sshd_config.d/*.conf
cat > /etc/ssh/sshd_config.d/10-tapama.conf <<'EOF'
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin prohibit-password
EOF
sshd -t && systemctl reload ssh
```

Không có dòng `Include` (bản Ubuntu cũ): đặt ba dòng trên lên **đầu** `/etc/ssh/sshd_config` — sshd lấy giá trị đầu tiên gặp.

### 4.5 Cập nhật

- **OVA chính thức là 4.2.10 — đúng bản dính CVE-2025-40629:** path traversal đọc được file nhạy cảm ngoài thư mục dự kiến, **không cần đăng nhập** (CVSS 4.0: 8,7; công bố 16/05/2025; INCIBE-CERT chỉ nêu bản 4.2.10, chưa nêu bản sửa). Ngay sau P4, nâng lên bản mới nhất (trang releases ngày 20/10/2026: 5.3.11) qua giao diện web → **System → Version → Upgrade** — cần Internet, đi qua 80/443 đã mở. ⚠️ Cách nâng offline của PnetLab yêu cầu đi từng bản một; xem trang Upgrade xử lý bước nhảy 4.x → 5.x thế nào.
- **Ghi nhận 20/10:** nút Upgrade của 4.2.10 báo "latest version: 4.2.10" và không làm gì — kênh nâng cấp online không lên 5.x. Phải nâng offline từng bản theo trang releases: 4.2.10 → 5.0.1 → 5.2.7 → 5.3.11 (5.3.11 chỉ có trên Mega: tải trên laptop rồi upload qua Proxmox). Mỗi bản, trong `/root` của PnetLab: `qm snapshot 1010 pre-<ban>` trên host trước, rồi `unzip <ban>.zip -d ./upgrade`, `chmod 755 -R upgrade`, `find upgrade -type f -print0 | xargs -0 dos2unix`, `./upgrade/upgrade`, `reboot`; kiểm System → Version, `/etc/resolv.conf`, trang web. Gói nâng cấp không có chữ ký và chạy bằng root — cùng mức tin cậy với OVA.
- Trước và cả sau khi nâng, lỗi kiểu này chỉ chạm được từ phía Nginx — tức là sau mTLS + Authelia — vì `1010.fw` chỉ cho Nginx vào cổng 80. Không nới hai lớp đó.
- Dòng EVE-NG mà PnetLab kế thừa từng có lỗi chạy lệnh quyền root qua file lab import (CVE-2022-27903) — lỗi cần đăng nhập, nên mật khẩu mặc định là đủ để chiếm root.
- Hướng dẫn cài đặt của PnetLab dựa trên Ubuntu 18.04 — đã hết hỗ trợ tiêu chuẩn. Chấp nhận như rủi ro của lab tạm, dựa vào các lớp chắn ở trên và việc VM tắt ngoài giờ lab. Kiểm bản thật: `lsb_release -d`. ⚠️
- Không chạy `do-release-upgrade` trên VM PnetLab. ⚠️

---

## 5. Nginx (VM 100)

### 5.1 DNS công cộng và chứng chỉ

- Bản ghi A `pnetlab.tapama.cloud` → IP WAN (bỏ qua nếu đang dùng wildcard). ⚠️
- Host Override đã thêm ở 2.1.

```bash
getent hosts pnetlab.tapama.cloud            # 10.0.10.12
sudo certbot certonly --webroot -w /var/www/acme -d pnetlab.tapama.cloud \
  --server https://ca.tapama.cloud:9000/acme/acme/directory \
  --agree-tos -m admin@tapama.cloud --no-eff-email --non-interactive
```

### 5.2 vhost — lấy `wazuh.conf` làm mẫu

`wazuh.conf` đã có sẵn mTLS, CRL và Authelia, nên chép nó thay vì viết mới:

```bash
cd /etc/nginx/sites-available
sudo cp wazuh.conf pnetlab.conf
sudo sed -i -e 's/wazuh\.tapama\.cloud/pnetlab.tapama.cloud/g' \
            -e 's#/var/log/nginx/wazuh\.#/var/log/nginx/pnetlab.#g' \
            -e 's#snippets/proxy-params\.conf#snippets/proxy-params-stream.conf#g' pnetlab.conf
sudo nano pnetlab.conf                       # sua dong proxy_pass thanh: proxy_pass http://10.0.30.60:80;
sudo grep -nE 'server_name|ssl_certificate|_log |proxy_pass|include|ssl_verify_client|auth_request' pnetlab.conf
```

Kết quả `grep` phải cho thấy:

- `server_name pnetlab.tapama.cloud`; chứng chỉ trong `/etc/letsencrypt/live/pnetlab.tapama.cloud/`.
- `access_log /var/log/nginx/pnetlab.access.log mtls;` và `error_log /var/log/nginx/pnetlab.error.log`.
- `include snippets/mtls-device.conf;` và `ssl_verify_client on;`.
- Các dòng `auth_request` / Authelia giống hệt `wazuh.conf`.
- Trong `location`: đúng **một** `include snippets/proxy-params-stream.conf;` và `proxy_pass http://10.0.30.60:80;`.

```bash
sudo ln -s /etc/nginx/sites-available/pnetlab.conf /etc/nginx/sites-enabled/pnetlab.conf
sudo nginx -t && sudo systemctl reload nginx
sudo nginx -T 2>/dev/null | grep -E "^\s*server_name|ssl_verify_client"    # pnetlab phai co ssl_verify_client on
```

Snippet `stream` đã có `proxy_http_version 1.1`, `Upgrade` / `Connection $connection_upgrade`, timeout 3600 s và tắt buffering — đúng thứ HTML5 console cần. Giới hạn body thừa hưởng 64M của `nginx.conf` (sau bước 1 ở 3.1) — đủ cho import lab qua web.

**Trang trắng, console báo `Blocked loading mixed active content "http://pnetlab.tapama.cloud/store/..."`** (ghi nhận 20/10, bản 4.2.10). Phần Laravel (`/store`) sinh link CSS/JS theo giao thức mà nó nhìn thấy — HTTP từ Nginx — và bỏ qua `X-Forwarded-Proto` vì không cấu hình trusted proxy. Sửa ở Apache trong VM 1010, không sửa mã PnetLab:

```bash
cat > /etc/apache2/conf-available/tapama-proxy.conf <<'EOF'
# Nginx (10.0.10.12) ket thuc TLS va gui X-Forwarded-Proto: https.
# 1010.fw chi cho Nginx vao cong 80, nen header nay khong the bi client khac gia mao.
SetEnvIf X-Forwarded-Proto "^https$" HTTPS=on
EOF
a2enconf tapama-proxy && apachectl configtest && systemctl reload apache2
curl -s -H 'X-Forwarded-Proto: https' http://127.0.0.1/store/public/auth/login/initial | grep -oE 'https?://[^"]*bootstrap\.min\.css' | head -1   # phai la https://
```

Nginx phải gửi header này: `grep -n X-Forwarded-Proto /etc/nginx/snippets/proxy-params-stream.conf`.

### 5.3 Wazuh

Agent trên VM 100 phải đọc `/var/log/nginx/pnetlab.access.log` (format `mtls`). Nếu cấu hình `localfile` không dùng wildcard thì thêm file này. Rule 100300–100301 của runbook Device CA áp luôn cho site mới.

---

## 6. Authelia (Raspberry Pi)

Thêm vào `access_control.rules` trong `/opt/authelia/config/configuration.yml`, **trước** các rule chung:

```yaml
    - domain: 'pnetlab.tapama.cloud'
      policy: 'two_factor'
      # subject: 'group:lab'      # bat khi ca team dung (9.2)
```

```bash
docker exec authelia authelia validate-config --config /config/configuration.yml
docker restart authelia && sleep 5 && docker logs --since 1m authelia 2>&1 | tail -n 20
```

Lùi: chép lại bản backup ở 1.3 rồi `docker restart authelia`.

---

## 7. Image (thay WinSCP) và giữ dưới 100 GiB

### 7.0 Bộ image được cung cấp cho lab (ghi nhận 20/10)

Lab mạng doanh nghiệp + tấn công/phòng thủ. Topo suy ra: switch IOL L2 + router IOL L3 + hai router Dynamips (3725, 7200) + pfSense biên; Kali tấn công; Metasploitable 2 và Win7 là target. ⚠️ Hỏi người hướng dẫn sơ đồ IP/topo cụ thể.

| File | Loại | Thư mục đặt |
|---|---|---|
| `i86bi_linux_l2-advipservicesk9-ms...bin` | Cisco IOL L2 (switch) | `/opt/unetlab/addons/iol/bin/` |
| `i86bi_Linux-L3-AdvEnterpriseK9...bin` | Cisco IOL L3 (router) | `/opt/unetlab/addons/iol/bin/` |
| `Rc3725-...124-15.T14.image` | Dynamips IOS 3725 | `/opt/unetlab/addons/dynamips/` |
| `Rc7200-[2]-...152-4.M7.image` | Dynamips IOS 7200 | `/opt/unetlab/addons/dynamips/` |
| `linux-kali-large-2019.3.tgz` | Kali 2019.3 (gói qemu) | `/opt/unetlab/addons/qemu/` |
| `linux-metasploitable-2.0.0.tgz` | Metasploitable 2 (gói qemu) | `/opt/unetlab/addons/qemu/` |
| `pfsense-CE2.6.zip` | pfSense CE 2.6 (gói qemu) | `/opt/unetlab/addons/qemu/` |
| `win-7-Ent-main.zip` | Windows 7 Ent (gói qemu) | `/opt/unetlab/addons/qemu/` |

**Dùng file được cung cấp, không tải lại từ web.** Bốn file Cisco (`.bin`, `.image`) là phần mềm có bản quyền, **không có nguồn tải chính thức công khai** — không tải từ mirror lạ. Kali/Metasploitable/pfSense có nguồn chính thức nhưng ở dạng thô, không phải gói PNETLab, đóng lại mất công hơn giải nén gói sẵn. Đánh đổi: các bản này **cũ, không checksum** (Kali 2019.3, pfSense 2.6, Win7 EOL, Metasploitable cố ý đầy lỗ hổng) — đúng loại phải nhốt kỹ.

> ⚠️ **Không nối node nào vào `Cloud0` hay `pnet_nat`.** Đây là các image EOL/cố ý lỗ hổng; chỉ dùng mạng nội bộ giữa các node. `1010.fw` + `lab-mode` + `macfilter` đã chặn, giữ nguyên (bẫy #3).

**Đặt file** (không cần WinSCP — `scp` cả thư mục lên host rồi sang VM 1010, hoặc upload qua Proxmox như 7.1):

```bash
# QEMU: moi goi tu tao thu muc dung ten tien to (linux-..., pfsense-...)
tar tf linux-kali-large-2019.3.tgz | head -1               # kiem ten thu muc dau goi
tar xf linux-kali-large-2019.3.tgz    -C /opt/unetlab/addons/qemu/
tar xf linux-metasploitable-2.0.0.tgz -C /opt/unetlab/addons/qemu/
unzip -l pfsense-CE2.6.zip | head                          # ⚠️ kiem thu muc dau trong zip
unzip pfsense-CE2.6.zip -d /opt/unetlab/addons/qemu/
unzip win-7-Ent-main.zip  -d /opt/unetlab/addons/qemu/
# IOL: can them file license iourc o /opt/unetlab/addons/iol/bin/iourc ⚠️
install -d /opt/unetlab/addons/iol/bin && cp i86bi_*.bin /opt/unetlab/addons/iol/bin/
# Dynamips
cp Rc3725-*.image 'Rc7200-[2]-'*.image /opt/unetlab/addons/dynamips/
/opt/unetlab/wrappers/unl_wrapper -a fixpermissions
```

**Chuyển ~10 GB vào VM 1010** — từng file một, dọn ngay sau khi giải nén:

1. Nếu file được chia sẻ qua Google Drive: tải thẳng trong PnetLab bằng `gd <ID> <ten-file>` (3.1) vào `/root/img` — không qua laptop, không qua host.
2. Nếu file chỉ có trên laptop: đổi tên thành tên đơn giản đuôi `.iso` (dấu `[ ]` trong `Rc7200-[2]-...` có thể bị Proxmox từ chối), upload vào `local` → ISO Images. Rồi đưa vào VM **bằng ổ CD ảo, không qua mạng** (bẫy #16):

```bash
# Host
stat -c %s /var/lib/vz/template/iso/<x>.iso; sha256sum /var/lib/vz/template/iso/<x>.iso
qm shutdown 1010 && qm set 1010 --ide2 local:iso/<x>.iso,media=cdrom && qm start 1010
# PnetLab: cat dung kich thuoc de bo phan dem sector cuoi
mkdir -p /root/img && head -c <kich-thuoc> /dev/sr0 > /root/img/<ten-that> && sha256sum /root/img/<ten-that>
# Host, khi sha256 trung
qm set 1010 --delete ide2 && rm /var/lib/vz/template/iso/<x>.iso
```

Nếu buộc phải qua mạng: `rsync -P --bwlimit=20000 <file> root@10.0.30.60:/root/img/` (tiếp được khi đứt, không bóp nghẹt `ue0`).
3. Trong PnetLab: giải nén, `rm` file nén, `fixpermissions`, `fstrim -av`. Xem trước kích thước sau giải nén: `tar tvzf <f>.tgz | awk '{s+=$3} END{printf "%.1f GiB\n", s/1024^3}'`, `unzip -l <f>.zip | tail -1`.

**Tên image Dynamips:** PNETLab nhận tên dạng `c3725-adventerprisek9-mz.124-15.T14.image`, `c7200-adventerprisek9-mz.152-4.M7.image` — bỏ tiền tố `Rc...-[2]-` của file gốc khi chép vào `/opt/unetlab/addons/dynamips/`. ⚠️ Kiểm bằng cách thêm node Dynamips trên web.

**Quyết định 20/10:** dùng Kali theo hướng dẫn của lab; Arch/BlackArch để sau, nếu làm thì thêm node riêng.

Nếu `.zip` không tự tạo thư mục con theo đúng quy ước tên PNETLab, tạo thư mục đúng tên trước rồi giải nén vào (xem `unzip -l`). Metasploitable ở đây đã là gói qemu nên **không** cần bước `qemu-img convert` ở 7.2.

**Thay Kali bằng Arch:** được. Gọn nhất là BlackArch (pacman + AUR + repo pentest ~2800 tool), hoặc `strap.sh` thêm repo BlackArch lên một bản Arch; hoặc tự đóng qcow2 vào `addons/qemu/` với tên tiền tố `linux-...`. Lưu ý: AUR không kiểm duyệt (rủi ro chuỗi cung ứng — chấp nhận được vì lab đã cô lập); một số tool Kali là bản đã vá riêng; nếu bài lab chấm theo đường dẫn/tool mặc định của Kali thì lệch đi dễ mất thời gian. Có thể giữ Kali làm node khớp hướng dẫn và thêm một node Arch riêng để dùng.

### 7.1 Tải image — không cần WinSCP

**Cách 1 (khuyên dùng):** tải thẳng trong PnetLab, qua console hoặc SSH từ host:

```bash
cd /root && wget -c '<link chinh thuc>'
```

Image Kali dựng sẵn được nén `.7z`: cần lệnh `7z` (gói `p7zip-full`) để giải nén.

**Cách 2:** qua host. Proxmox web → `local` → ISO Images → Upload, rồi trên host:

```bash
scp /var/lib/vz/template/iso/<file> root@10.0.30.60:/root/ && rm /var/lib/vz/template/iso/<file>
```

Cách 2 cần sửa Nginx ở 3.1 (Cách A, bước 1) trước — ISO vài GB bị chặn y như OVA. Image chỉ có trên Google Drive: dùng hàm `gd` ở 3.1, chạy được cả trong PnetLab.

Nguồn image: ưu tiên bộ file được cung cấp (7.0). Khi cần tự tải: ISO Evaluation của Microsoft (Windows), image Kali (kali.org), Metasploitable 2 của Rapid7, pfSense của Netgate. Image Cisco (IOL/Dynamips) không có nguồn chính thức — không tải từ mirror lạ.

### 7.2 Đặt đúng chỗ và `fixpermissions`

Theo hướng dẫn bài lab: mỗi image một thư mục trong `/opt/unetlab/addons/qemu/`, tên thư mục mang tiền tố template và tên file đĩa đúng quy ước. ⚠️

Metasploitable 2 phát hành dạng đĩa VMware, phải chuyển sang qcow2 trước:

```bash
qemu-img convert -p -f vmdk -O qcow2 Metasploitable.vmdk /opt/unetlab/addons/qemu/<thu-muc>/<ten-dia>.qcow2
```

Sau mỗi lần thêm hoặc sửa image:

```bash
/opt/unetlab/wrappers/unl_wrapper -a fixpermissions
```

### 7.3 Thu gọn

- **Xóa ngay** ISO, file `.7z`, `.zip`, `.vmdk` khi đã dùng xong, rồi chạy `fstrim -av`.
- **Windows, trước khi commit image** (cmd quyền Administrator trong node):

```
powercfg /h off
Dism.exe /Online /Cleanup-Image /StartComponentCleanup /ResetBase
```

- **Nén image gốc.** Wipe các node đang dùng image đó trước, và không node nào được chạy:

```bash
cd /opt/unetlab/addons/qemu/<thu-muc>
qemu-img convert -c -p -O qcow2 <ten-dia>.qcow2 <ten-dia>.c.qcow2 && mv <ten-dia>.c.qcow2 <ten-dia>.qcow2
/opt/unetlab/wrappers/unl_wrapper -a fixpermissions
fstrim -av
```

- **Sau mỗi buổi lab:** Wipe các node không cần giữ để xóa overlay trong `/opt/unetlab/tmp/`.

### 7.4 Đo

```bash
du -sh /opt/unetlab/addons/qemu/* /opt/unetlab/tmp 2>/dev/null | sort -h    # trong PnetLab
df -h /                                                                     # trong PnetLab
lvs pve/vm-1010-disk-0                                                      # tren host: Data% that cua dia PnetLab
```

### 7.5 Topo cơ bản để chạy kiểm thử mục 8 (20/10)

Mục đích: đủ node để kiểm P5 (HTML5 console) và P13 (Cloud0 bị khóa), RAM tổng ~1 GB. Các kiểm thử còn lại của mục 8 không phụ thuộc topo. Windows Server 2012 R2 ×2 (cấu hình thấp) để sau.

```
 PC1 (VPCS) ── e0/1 SW1 (IOL L2) e0/0 ── e0/0 R1 (IOL L3) e0/1 ── PC2 (VPCS)
 172.20.10.10                              .10.1 | .20.1            172.20.20.10
           LAN-A 172.20.10.0/24                         LAN-B 172.20.20.0/24
 PC-CLOUD (VPCS) ── Cloud0      <- chi de kiem P13, xoa ngay sau do
```

- Dải `172.20.x` không trùng hạ tầng thật (10.0.x, 192.168.1.0/24, `pnet_nat` 10.0.137.0/24). Lưu lượng giữa các node nằm trong VM 1010, không qua `1010.fw`.
- RAM node: R1 và SW1 512 MB mỗi cái; VPCS không đáng kể.
- IOL không chạy (thiếu `iourc`) thì thay R1 bằng Dynamips `c7200` (không cần license) và đổi tên cổng cho khớp. Ghi nhận 21/10: node IOL start được trên bản 5.3.11.

**Ghi nhận khi dựng (20–21/10):**

- **Gỡ ổ CD ảo:** `qm set 1010 --delete ide2` chỉ ghi thay đổi chờ; `reboot` trong VM không áp dụng. Phải `qm shutdown 1010 && qm start 1010`. File `.iso` đã `rm` trên host vẫn chiếm chỗ tới lúc đó vì QEMU còn mở nó. Thứ tự đúng: chép xong → `--delete ide2` → tắt hẳn rồi bật VM → mới `rm` file.
- **RAM node:** template Linux mặc định 4096 MB — hạ Kali về 2048 MB theo ngân sách 0.3. Không start mọi node cùng lúc; start theo nhóm cần dùng.
- **Tab Add device / Store:** nút **Get** tải image từ kho online của PnetLab về VM 1010 (ví dụ Cisco NSO, thường là image Docker vài GB). Không dùng — image đã đặt tay ở 7.0. Bấm nhầm thì kiểm `docker images`, `ls -lt /opt/unetlab/addons/qemu/` và xóa.
- **Node ra Internet:** chỉ qua network **NAT** (`pnet_nat`, 10.0.137.0/24), không qua Cloud0. Node đi NAT dùng chung IP 10.0.30.60 nên chịu đúng luật của nó: chỉ TCP 80/443, UDP 123, DNS qua 10.0.30.1 (đặt tay nếu DHCP cấp 8.8.8.8); `ping` luôn thất bại. Chỉ nối NAT cho node cần (Kali khi cập nhật), ngắt khi xong; **không bao giờ** nối Metasploitable 2 hay Windows 7.
- **Tài khoản mặc định:** Kali 2019.3 dùng tài khoản mặc định kiểu cũ của Kali (trước 2020.1); image đóng gói lại có thể khác. Đổi mật khẩu bằng `passwd` ngay sau lần đăng nhập đầu.

## 8. Kiểm thử chấp nhận (ghi kết quả vào báo cáo)

| # | Tình huống | Cách làm | Kỳ vọng |
|---|---|---|---|
| P1 | Không có chứng chỉ thiết bị | `curl -s -o /dev/null -w '%{http_code}\n' https://pnetlab.tapama.cloud/` | `400` |
| P2 | Có thiết bị, chưa đăng nhập Authelia | Như P1, thêm `--cert <cn>.crt --key <cn>.key` | `302` → `auth.tapama.cloud` |
| P3 | Trình duyệt có đủ thiết bị + 2FA | Mở site | Trang đăng nhập PnetLab; `pnetlab.access.log` có `dev_verify="SUCCESS"` |
| P4 | Đổi mật khẩu web của PnetLab | Làm ngay sau P3 | Mật khẩu mặc định không đăng nhập được nữa |
| P5 | HTML5 console | Mở một node | Console hiện ra; log có dòng `101` |
| P6 | Host đi vòng Nginx | Trên host: `nc -zv -w 3 10.0.30.60 80` | Timeout |
| P7 | Nginx vào cổng khác | Trên Nginx: `nc -zv -w 3 10.0.30.60 22`; `nc -zv -w 3 10.0.30.60 32769` | Timeout cả hai |
| P8 | Guacamole vào PnetLab (rule #7/#8 phủ VLAN 30) | Trên VM 101: `nc -zv -w 3 10.0.30.60 22`; `nc -zv -w 3 10.0.30.60 3389` | Timeout cả hai — chặn ở `1010.fw` |
| P9 | SSH bằng mật khẩu | Trên host: `ssh -o PubkeyAuthentication=no root@10.0.30.60` | `Permission denied (publickey)` |
| P10 | PnetLab không chạm mạng nội bộ | Trong PnetLab: `nc -zv -w 3 10.0.10.12 443`; `nc -zv -w 3 10.0.40.13 3306`; `nc -zv -w 3 10.0.20.10 1514`; `nc -zv -w 3 10.0.30.1 443` | Timeout cả bốn |
| P11 | PnetLab không chạm VM khách cùng VLAN | Bật tạm VM 1002 (`qm start 1002`); trong PnetLab: `nc -zv -w 3 10.0.30.52 80`; xong thì `qm shutdown 1002` | Timeout |
| P12 | Egress bị giới hạn | Trong PnetLab: `curl -sI https://www.kali.org \| head -1`; `nc -zv -w 3 1.1.1.1 22` | Có dòng HTTP; Timeout. Log pfSense có dòng block của rule 4 |
| P13 | Cloud0 bị khóa | Node VPCS nối `Cloud0`: `ip 10.0.30.61/24 10.0.30.1` rồi `ping 10.0.30.1` | Thất bại. Ngắt node khỏi Cloud0 ngay sau đó (bẫy #3) |
| P14 | Ngoài giờ lab | `lab-mode off`, chạy lại P2 | `502` |
| P15 | Các site khác không đổi | pfsense, proxmox (cả noVNC), wazuh, portal; `flux`, `ela`, `overleaf` sau `lab-mode off` | Như trước |
| P16 | Upload lớn qua Proxmox sau khi sửa `/authelia` | Upload một file > 64 MB (OVA, ISO) qua `proxmox.tapama.cloud` | Thành công; `proxmox.error.log` không có dòng `too large body` |

**Kết quả ghi nhận:**

- **P11 trượt (21/10), đã sửa.** `nc -zv -w 3 10.0.30.52 80` từ PnetLab báo `succeeded`. Kết nối này lẽ ra bị chặn ở **hai** lớp độc lập (`OUT DROP -dest 10.0.0.0/8` trong `1010.fw` và `policy_in DROP` của VM 1002), nên nghi lỗi ở cấp chung của Proxmox Firewall. **Nguyên nhân: dịch vụ `pve-firewall` chưa được bật trên host** — mọi file `<vmid>.fw` vô hiệu. Sửa: `systemctl enable --now pve-firewall`, kiểm `pve-firewall status` → `enabled/running`, chạy lại P11 → timeout. Trong thời gian dịch vụ tắt, **mọi VM** mất lớp Proxmox Firewall — ⚠️ chạy lại các lệnh `nc` ở mục 4.4 tài liệu bàn giao và P6–P11 của runbook này. Thêm `pve-firewall status` vào mục 1.1 mỗi khi kiểm tiền đề.
- Chẩn đoán đã dùng (host): `pve-firewall status`; `grep -E '^enable' /etc/pve/firewall/cluster.fw`; `qm config <vmid> | grep ^net0` (phải có `firewall=1`); `ls /sys/class/net | grep fwbr<vmid>`; `iptables-save | grep -c tap<vmid>i0` hoặc `nft list ruleset | grep -c <vmid>`. Sửa `net0` thì giữ nguyên MAC cũ.
- Các kiểm thử khác: ⚠️ ghi kết quả khi chạy.

---

## 9. Vận hành

### 9.1 Một buổi lab

```bash
lab-mode on          # tat 1001/1002/1005/1006/1007, bat 1010 (read.tapama.cloud ngung trong luc lab)
# ... lam lab ...
# Truoc khi tat: write memory tren router / Export CFG; Stop node; Wipe node khong can giu
lab-mode off         # tat 1010, bat lai VM khach
```

- Trong lúc lab, `flux`, `ela`, `overleaf` trả 502 và Wazuh báo agent của các VM khách mất kết nối. Cả hai đều bình thường; báo trước cho team.
- Tắt VM 1010 là giết mọi node đang chạy; cấu hình chưa lưu sẽ mất.

### 9.2 Cả team cùng dùng

| Cách | Làm gì | Đánh đổi |
|---|---|---|
| **A — khuyên dùng** | Mỗi người có chứng chỉ thiết bị (runbook Device CA, quy trình cấp mới), tài khoản Authelia trong nhóm `lab`, và tài khoản PnetLab riêng | Giữ nguyên mô hình; tốn công cấp chứng chỉ |
| B | Bỏ `ssl_verify_client on` **riêng** trong `pnetlab.conf`; giữ Authelia `two_factor` + `subject: 'group:lab'` | Nhanh hơn, nhưng mất trụ "thiết bị" cho site này. Ghi ngoại lệ ở mục 5.1 và rủi ro ở mục 8 |

Nhóm Authelia khai trong `users_database.yml` như mục 2.3 runbook SSH CA.

### 9.3 Giám sát thin pool (host)

Script + unit: [`../../scripts/proxmox/check-thinpool.sh`](../../scripts/proxmox/check-thinpool.sh), [`../../configs/systemd/check-thinpool.service`](../../configs/systemd/check-thinpool.service), [`../../configs/systemd/check-thinpool.timer`](../../configs/systemd/check-thinpool.timer).

```bash
install -m 750 check-thinpool.sh /usr/local/sbin/check-thinpool.sh
install -m 644 check-thinpool.service check-thinpool.timer /etc/systemd/system/
systemctl daemon-reload && systemctl enable --now check-thinpool.timer
journalctl -t thinpool --since "-1d" --no-pager
```

Chưa có Wazuh agent trên host thì cảnh báo chỉ nằm trong journal; kiểm tay bằng `journalctl -t thinpool` và `lvs pve`. ⚠️

---

## 10. Gỡ toàn bộ khi kết thúc đợt lab

Làm theo thứ tự, rồi chạy phần kiểm ở cuối.

**Host Proxmox:**

```bash
lab-mode off
qm destroy 1010 --purge                  # xoa VM va dia
rm -f /etc/pve/firewall/1010.fw /usr/local/sbin/lab-mode
```

**Nginx (VM 100):**

```bash
sudo rm /etc/nginx/sites-enabled/pnetlab.conf /etc/nginx/sites-available/pnetlab.conf
sudo nginx -t && sudo systemctl reload nginx
sudo certbot delete --cert-name pnetlab.tapama.cloud
```

**Authelia:** xóa rule `pnetlab` (và nhóm `lab` nếu đã tạo), `validate-config`, restart.

**pfSense:** xóa bốn rule PnetLab trên VLAN30, hai rule trên VLAN10, alias `LAB_WEB`, Host Override `pnetlab`. Backup config (mã hóa).

**DNS công cộng:** xóa bản ghi `pnetlab`.

**Chứng chỉ thiết bị** cấp riêng cho thành viên để làm lab (9.2 A): thu hồi theo runbook Device CA mục 8.

**Giữ lại** — vẫn có ích khi không còn lab: hookscript OOM cho VM 100/102 (dòng `1010` trong script trở thành vô hại), `allow-ksm 0` của VM 102, zram, giám sát thin pool.

**Kiểm sau khi gỡ:**

```bash
qm list | grep 1010                                   # host: khong con
lvs pve | grep 1010                                   # host: khong con; Data% cua pool giam
pfctl -sr | grep 10.0.30.60                           # pfSense: khong con
sudo nginx -T 2>/dev/null | grep pnetlab              # Nginx: khong con
sudo find /etc/nginx/sites-enabled -xtype l           # Nginx: khong in gi (bay #15)
sudo certbot certificates 2>/dev/null | grep pnetlab  # Nginx: khong con
```

Cuối cùng, gỡ các dòng đã thêm vào tài liệu bàn giao (mục 11) và ghi một dòng lịch sử: "Lab PnetLab `<ngày bắt đầu>`–`<ngày gỡ>`, VM 1010, đã gỡ".

---

## 11. Cập nhật tài liệu bàn giao sau khi triển khai

| Mục | Nội dung |
|---|---|
| 3.1 / 3.2 | VM 1010 `pnetlab-01` 10.0.30.60 (VLAN 30) — lab tạm, 6 vCPU / 9 GiB / 100 GiB, `onboot = No`; chỉ chạy ở chế độ lab; ngày gỡ dự kiến |
| 4.3 | Hai rule VLAN 10 (2.2); bốn rule VLAN 30 nằm trên #21/#22 (2.3) |
| 4.4 | `1010.fw` (3.3); hookscript OOM cho 100/102/1010; `allow-ksm 0` cho 102 (và 104) |
| 4.8 | Host Override `pnetlab` |
| 5.1 / 5.2 | Subdomain `pnetlab`: mTLS `on`, Authelia `two_factor`, snippet `stream`; file `pnetlab.conf`, log `pnetlab.*.log`. Ghi chú: máy nằm ở VLAN khách thuê nhưng lối vào là site quản trị — có chủ đích |
| 5.4 | `client_max_body_size` nay ở ba nơi: `nginx.conf` 64M, `overleaf.conf` 100M, `proxmox.conf` cấp server (3.1); snippet `stream` không còn dòng này. Ghi chú: subrequest `/authelia` thừa hưởng giới hạn của `server`/`http`, nên mỗi site có Authelia bị chặn ở mức nhỏ hơn trong hai giá trị — giới hạn cho upload lớn phải đặt ở cấp `server`. Sửa bảng 5.1: `portal` thực tế dùng snippet **tiêu chuẩn** (kiểm 20/10), không phải `stream` |
| 6 (mục mới) | Sự cố 20/10: upload OVA ~2 GB qua `proxmox` → 413 ở subrequest `/authelia`, `auth_request` trả 500, trình duyệt gửi lại mỗi 30 giây (`lingering_time`). Nhiều khả năng upload > 64 MB qua `portal` (Guacamole) cũng dính. Nguyên nhân và cách sửa ở 3.1. Cùng ngày: symlink hỏng `sites-enabled/test.conf` làm `nginx -t`/reload thất bại — hook certbot và script CRL bị ảnh hưởng (bẫy #15) ⚠️ |
| 5.1 / 5.2 (site `test`) | Site `test` đã gỡ (Host Override `test` không còn trong config pfSense 20/10): bỏ khỏi bảng 5.1 và mục 5.6; xóa symlink `sites-enabled/test.conf` và chứng chỉ `test` trong certbot |
| 8 | Rủi ro mới: hypervisor lồng trên host control plane (đi ngược mục 2.2); PnetLab 4.2.10 dính CVE-2025-40629 cho tới khi nâng cấp, cùng lịch sử CVE của dòng EVE-NG; hệ điều hành nền Ubuntu 18.04 hết hỗ trợ tiêu chuẩn; image cố ý có lỗ hổng chung VLAN với VM khách (giảm bằng `lab-mode` + `1010.fw`); cảnh báo Snort nhiễu từ 10.0.30.60; thin pool `local-lvm` |
| 9 | Checklist P1–P16; giám sát thin pool; gỡ theo mục 10 khi hết đợt lab |
| Phụ lục B | IP 10.0.30.60 |

---

## Phụ lục A — Vị trí file

| File | Máy | Ghi chú |
|---|---|---|
| `/etc/pve/firewall/1010.fw` | Host | Tạo trước khi bật VM |
| `/var/lib/vz/snippets/oom-adj.sh` | Host | Hookscript OOM cho 100/102/1010 |
| `/usr/local/sbin/lab-mode` | Host | Chuyển chế độ lab/thường |
| `/usr/local/sbin/check-thinpool.sh`, `/etc/systemd/system/check-thinpool.{service,timer}` | Host | Cảnh báo pool vượt 80% |
| `/etc/default/zramswap`, `/etc/sysctl.d/90-zram.conf`, `/etc/tmpfiles.d/zswap-off.conf` | Host | zram (Phụ lục C) |
| `/etc/nginx/sites-available/pnetlab.conf`, `/var/log/nginx/pnetlab.*.log` | VM 100 | |
| `/etc/letsencrypt/live/pnetlab.tapama.cloud/` | VM 100 | |
| `/opt/authelia/config/configuration.yml` (rule `pnetlab`) | Raspberry Pi | |
| `/etc/ssh/sshd_config.d/10-tapama.conf` | VM 1010 | |
| `/opt/unetlab/addons/qemu/` | VM 1010 | Image gốc |
| `/opt/unetlab/tmp/` | VM 1010 | Overlay node — wipe sau buổi lab |

## Phụ lục B — Các điểm ⚠️ Cần kiểm

| # | Điểm | Mục | Cách kiểm |
|---|---|---|---|
| 1 | Hệ điều hành nền, tài khoản mặc định, các bước của trình hướng dẫn lần đầu (bản OVA đã xác định: 4.2.10) | 4.1 | `lsb_release -d`; tài liệu của bản tải về |
| 2 | Cổng web của PnetLab là 80 | 4.2 | `ss -lntp` |
| 3 | PnetLab chạy đúng sau reverse proxy (đường dẫn, WebSocket của HTML5 console) | 5.2 | P3, P5 |
| 4 | Chế độ online có cần đăng nhập pnetlab.com, có cần cổng nào ngoài 80/443 | 4, 3.3 | Thử sau khi cài; log firewall VM 1010 và log pfSense của rule 4 |
| 5 | Bus đĩa sau `qm importovf`; boot được với `virtio-scsi-single` | 3.2 | `qm config 1010`, console |
| 6 | Bố cục đĩa để nới filesystem | 4.3 | `lsblk -f` |
| 7 | `sshd_config` có dòng `Include` | 4.4 | `grep` |
| 8 | `macfilter` chặn node trên Cloud0; PnetLab có mất mạng khi nối node vào Cloud0 | 0.4 #3 | P13 |
| 9 | Tên thư mục và tên file đĩa của image theo template | 7.2 | Hướng dẫn bài lab |
| 10 | IP 10.0.30.60 chưa được dùng | 1.1 | `grep` cấu hình VM, ARP table pfSense |
| 11 | Bốn rule PnetLab nằm trên #21/#22 trong tab VLAN30 | 2.3 | `pfctl -sr`, P10, P12 |
| 12 | Bản ghi DNS công cộng riêng hay wildcard | 5.1 | Nhà cung cấp DNS |
| 13 | Wazuh agent trên host (cho tag `thinpool`); `localfile` của agent trên Nginx | 5.3, 9.3 | `ossec.conf` |
| 14 | Kích thước image thật so với bảng 0.3 | 0.3 | Mục 7.4 |
| 15 | Nâng 4.2.10 lên bản mới nhất qua System → Version → Upgrade đi thẳng được hay phải qua từng bản | 4.5 | Trang Version sau khi nâng |
| 16 | Block `/authelia` có `proxy_pass_request_body off` và `Content-Length ""`; nằm ở snippet chung hay từng vhost | 3.1 | `grep` ở 3.1, P16 |
| 17 | Hàm `gd` chạy đúng với Google Drive thật | 3.1 | Kết quả lệnh `gd` |
| 18 | ✅ Đã xóa symlink `test.conf` (21/10). Còn: lỗi có từ khi nào; CRL thiết bị và chứng chỉ server đang phục vụ đã được nạp mới; `certbot delete` chứng chỉ `test` | 3.1, bẫy #15 | `journalctl -t device-crl`, `journalctl -u nginx`, `openssl s_client` so với `certbot certificates` |
| 19 | ✅ Nguyên nhân P11: `pve-firewall` chưa bật (21/10). Còn: chạy lại `nc` 4.4 + P6–P11 xác nhận mọi VM được che; dịch vụ tự chạy sau khi khởi động lại host | 8 | Lệnh chẩn đoán ở mục 8; `nc` ở mục 4.4 tài liệu bàn giao |
| 20 | Nguyên nhân pfSense treo khi `scp` 10 GB qua `ue0` (không lấy được log lúc sập) | bẫy #16 | Log System/General của pfSense nếu tái diễn; cân nhắc tắt Snort `opt3` khi chép file lớn qua mạng |

## Phụ lục C — zram trên host

Không cần khởi động lại host, không ảnh hưởng VM đang chạy.

```bash
modinfo zram >/dev/null && echo "co zram"          # kernel phai co module zram
cat /sys/module/zswap/parameters/enabled            # phai la N; neu Y thi chay 2 dong duoi
echo 'w /sys/module/zswap/parameters/enabled - - - - N' > /etc/tmpfiles.d/zswap-off.conf
systemd-tmpfiles --create /etc/tmpfiles.d/zswap-off.conf

apt update && apt install -y zram-tools
cat > /etc/default/zramswap <<'EOF'
ALGO=zstd
PERCENT=50
PRIORITY=100
EOF
systemctl restart zramswap

cat > /etc/sysctl.d/90-zram.conf <<'EOF'
vm.swappiness = 100
vm.page-cluster = 0
EOF
sysctl --system

swapon --show   # /dev/zram0 ~7,7G PRIO 100; LV swap 8G PRIO am
zramctl         # luc ranh DATA gan 0 la dung
```

Gỡ: `systemctl disable --now zramswap`, xóa `/etc/sysctl.d/90-zram.conf` và `/etc/tmpfiles.d/zswap-off.conf`, rồi `sysctl -w vm.swappiness=60 vm.page-cluster=3`.

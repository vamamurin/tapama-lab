# Đo lường hiệu quả phòng thủ tapama-lab (M1–M4)

> **Phiên bản:** 2.1 — 30/11/2026 · **Trạng thái:** **ĐÃ ĐO** — M1, M2, M3 (6/6), M4 xong. v2.1: KB3 chạy lại 16:49 đạt; chốt số VM (11 VM + 4 máy vật lý).
> **Mục đích:** sinh ra con số kiểm chứng được cho hệ thống tapama-lab. Mỗi phép đo có: định nghĩa, cách đo, **bằng chứng plaintext** (output lệnh dán nguyên văn — không có ảnh chụp), diễn biến và kết luận.
> **Liên quan:** [`do-luong-m3.md`](do-luong-m3.md) (quy trình M3 chi tiết); [`../runbooks/brute-force-detection.md`](../runbooks/brute-force-detection.md) (chuỗi phát hiện–chặn brute-force khôi phục 30/11); [`../runbooks/ssh-ca-bastion.md`](../runbooks/ssh-ca-bastion.md) (S1–S17); [`../01-ban-giao-he-thong.md`](../01-ban-giao-he-thong.md).
> **Script dùng để đo:** [`scripts/measurement/`](../../scripts/measurement/) — `seg-check.sh` + `policy.csv` (M1), `ttb.sh` (M4), `m3-q.sh` (M3), `fw-export.sh`.
> **Quy ước:** ⚠️ = còn mở / cần xác nhận. Output được dán nguyên văn; khoảng trắng (tab) có thể khác bản gốc.

| Phiên bản | Ngày | Nội dung |
|---|---|---|
| 1.0 | 29/11/2026 | Bản đầu: 4 phép đo M1–M4 |
| 1.1 | 29/11/2026 | M1: xuất rule firewall hai lớp, giải thích `policy.csv`, `fw-export.sh` |
| 2.0 | 30/11/2026 | **Ghi kết quả đo thật** + bằng chứng plaintext; thay script bằng bản đã sửa lỗi (seg-check v2, ttb.sh v2); sửa hướng dẫn sai của 1.x (T0 theo UTC, đếm K toàn file, không dùng ping, chờ 30 s giữa các lần M4); ghi các thay đổi hệ thống phát sinh trong đợt đo |
| 2.1 | 30/11/2026 | KB3 chạy lại (cổng mặc định) đạt → M3 = **6/6**; ghi bằng chứng `qm list`, chốt `11 VMs, 4 physical hosts`; VM 1010 còn tồn tại (stopped), `olpub` = VM 1007 |

---

## 0. Tổng kết

| Phép đo | Kết quả | Câu trong CV |
|---|---|---|
| **M1** Phân đoạn mạng | **30** luồng kiểm, **0** sai, 0 lỗi SSH (30/11/2026 00:01) | `verified 30 network paths with a scripted reachability matrix, 0 unintended` |
| **M2** Chứng chỉ tự động | **12** chứng chỉ do certbot quản lý; log có 141 dòng gia hạn thành công; 0 gia hạn tay | `auto-renewed 12 TLS certificates with 0 manual renewals` |
| **M3** Độ phủ phát hiện | **6/6** kịch bản phát hiện có bằng chứng (KB3 đạt ở lần chạy lại 16:49). K = 2 (T1046, T1110) | `detected 6/6 simulated attack scenarios` |
| **M4** Time-to-block | **median 10.65 s** (min 9.91, max 12.68; mean 10.89), **12 lần**, ~1.8 req/s | `auto-blocked credential brute-force at the proxy in a median 10.7 s (12 runs)` |
| *(phụ)* Cổng quản trị trên WAN | nmap `-p-` vào WAN pfSense: chỉ 80, 443 mở; 65 533 cổng filtered (KB1) | `0 admin ports open on WAN` |

Các con số khác không đo trong tài liệu này: `17-case acceptance test suite` (S1–S17, quản trị viên xác nhận đã chạy đủ, runbook SSH mục 9); `8 firewall policy deviations` (bàn giao 4.6 #1–#8); `20 root-cause analyses` (bàn giao 6.1–6.20); `11 VMs, 4 physical hosts` (`qm list` 30/11 16:43 — xem mục 6.1).

---

## 1. Nguyên tắc chung (đã chỉnh theo thực tế đo)

1. **Định nghĩa trước khi đo**, ghi đơn vị và mốc bắt đầu/kết thúc.
2. **Lặp lại** phép đo thời gian (M4: 12 lần), báo median + min/max.
3. **Ghi điều kiện**: tốc độ tấn công, vị trí attacker, phiên bản.
4. **Lưu bằng chứng plaintext** — số trong CV phải khớp output trong tài liệu này.
5. **Hệ thống đang chạy thật:** cửa sổ bảo trì, báo trước các thành viên team, attacker dùng IP riêng (Kali `192.168.1.11`).

**Bài học về thời gian (sửa lỗi 1.x):**
- `alerts.json` của Wazuh ghi **giờ địa phương +0700**. Lấy `T0` trên Wazuh bằng `date +%Y-%m-%dT%H:%M:%S` — **không** dùng `date -u` (lệch 7 giờ).
- Lấy `T0` **trước** khi tấn công, truy vấn **sau** khi tấn công xong + chờ ~2 phút.
- Đo thời gian end-to-end từ phía attacker (một đồng hồ) — M4.

**Không dùng `ping` để kiểm WAN pfSense**: WAN không có rule ICMP, ping luôn 100% loss là đúng thiết kế. Kiểm bằng `nc -zv -w 3 192.168.1.50 443`.

---

## M1 — Phân đoạn mạng: ma trận khả thông

### Định nghĩa và cách đo

- `policy.csv` = **bảng kỳ vọng** viết theo ý đồ thiết kế (không phải dump rule). Mỗi dòng: nguồn, đích, cổng, ALLOW/BLOCK.
- `seg-check.sh` chạy từ laptop, SSH qua bastion vào từng host nguồn, chạy `nc -z -w3` (hoặc `/dev/tcp`), phân loại theo mã thoát, so với kỳ vọng.
- `M` = số dòng đã kiểm; "unintended" = số dòng thực tế khác kỳ vọng.
- Nguồn dùng được: 4 máy vào được qua bastion lúc đo — `nginx-prod-01`, `step-ca-01`, `ssh-ca-01`, `ssh-gw-01`. Bảng kỳ vọng được dựng bằng cách đối chiếu dump `.fw` 29/11 (mục 6.1).

### Diễn biến (29–30/11/2026)

| Lần chạy | Kết quả | Nguyên nhân / xử lý |
|---|---|---|
| 1 | 28 dòng `ERR-SSH`, `M = 0` | SSH từ laptop chưa sẵn (agent/chứng chỉ SSH). Xử lý phía laptop |
| 2 | Dừng sau dòng 1, `M = 1` | **Lỗi script:** `ssh` trong vòng `while read` nuốt stdin (đọc hết `policy.csv`). Sửa: `ssh -n` |
| 3 (`policy-findings.csv`) | 2 dòng cố ý lệch | Ghi lại 2 khoảng trống: SSH thiếu `-source` trên VM 100; MariaDB chưa onboard bastion |
| — | Sửa hệ thống | Bỏ rule SSH thiếu nguồn trên `100.fw` (lỡ xóa nhầm `IN HTTP(ACCEPT)`, đã khôi phục — mục 6.2); onboard MariaDB (`401.fw` + pfSense). Gộp 2 dòng findings vào `policy.csv` → 30 dòng |
| 4 | `M = 29` | **Lỗi script:** dòng cuối file thiếu ký tự xuống dòng nên `read` bỏ qua. Sửa vòng lặp `|| [ -n "$src" ]` |
| **5 (chính thức)** | **`M = 30`, unintended = 0, ERR-SSH = 0** | |

### Bằng chứng — lần chạy chính thức

```
$ ./seg-check.sh policy.csv seg-core-$(date +%F).txt
# seg-check 2026-11-29T17:01:06Z  nguon: policy.csv
SRC              DST             PORT   EXPECT  ACTUAL  KQ       NOTE
nginx-prod-01    10.0.30.51      80     ALLOW   ALLOW   OK       Nginx -> tenant ela
nginx-prod-01    10.0.30.52      80     ALLOW   ALLOW   OK       Nginx -> tenant flux
nginx-prod-01    10.0.30.55      80     ALLOW   ALLOW   OK       Nginx -> tenant cms
nginx-prod-01    10.0.30.56      80     ALLOW   ALLOW   OK       Nginx -> tenant overleaf
nginx-prod-01    10.0.10.21      9000   ALLOW   ALLOW   OK       Nginx -> Server CA (ACME)
nginx-prod-01    10.0.10.21      9001   ALLOW   ALLOW   OK       Nginx -> Device CA (CRL)
nginx-prod-01    10.0.10.13      8080   ALLOW   ALLOW   OK       Nginx -> Guacamole
nginx-prod-01    10.0.20.10      443    ALLOW   ALLOW   OK       Nginx -> Wazuh dashboard
nginx-prod-01    10.0.10.20      8022   ALLOW   ALLOW   OK       Nginx -> wstunnel (bastion)
nginx-prod-01    10.0.10.10      9091   ALLOW   ALLOW   OK       Nginx -> Authelia (auth_request)
nginx-prod-01    10.0.40.13      3306   BLOCK   BLOCK   OK       Nginx khong phai duong toi CSDL (chi Guacamole)
nginx-prod-01    10.0.10.21      22     BLOCK   BLOCK   OK       Nginx khong SSH duoc step-ca (102 chi cho .11/.20)
step-ca-01       10.0.40.13      3306   BLOCK   BLOCK   OK       step-ca khong cham CSDL
step-ca-01       10.0.30.52      80     BLOCK   BLOCK   OK       step-ca khong cham tenant web
step-ca-01       10.0.10.12      22     BLOCK   BLOCK   OK       SSH vao Nginx chi tu .11/.20 (da bo rule thieu -source 29/11)
ssh-ca-01        10.0.10.12      443    ALLOW   ALLOW   OK       SSH CA -> Nginx 443 (OIDC discovery)
ssh-ca-01        10.0.20.10      1514   ALLOW   ALLOW   OK       SSH CA -> Wazuh agent
ssh-ca-01        10.0.10.21      9000   BLOCK   BLOCK   OK       SSH CA egress chan toi Server CA (S17)
ssh-ca-01        10.0.10.21      9001   BLOCK   BLOCK   OK       SSH CA egress chan toi Device CA
ssh-ca-01        10.0.10.20      22     BLOCK   BLOCK   OK       SSH CA khong mo duoc toi bastion
ssh-ca-01        10.0.40.13      3306   BLOCK   BLOCK   OK       SSH CA khong cham CSDL
ssh-gw-01        10.0.10.22      9002   ALLOW   ALLOW   OK       bastion -> SSH CA (duong ham)
ssh-gw-01        10.0.10.12      22     ALLOW   ALLOW   OK       bastion -> nginx SSH (jump-infra)
ssh-gw-01        10.0.10.21      22     ALLOW   ALLOW   OK       bastion -> step-ca SSH (jump-infra)
ssh-gw-01        10.0.40.13      22     ALLOW   ALLOW   OK       bastion -> mariadb SSH (jump-infra; can 401.fw .20:22 + rule pfSense)
ssh-gw-01        10.0.20.10      1514   ALLOW   ALLOW   OK       bastion -> Wazuh agent
ssh-gw-01        10.0.10.21      9000   BLOCK   BLOCK   OK       bastion khong cham Server CA
ssh-gw-01        10.0.10.10      9091   BLOCK   BLOCK   OK       bastion khong cham Authelia
ssh-gw-01        10.0.20.10      443    BLOCK   BLOCK   OK       bastion khong cham Wazuh dashboard
ssh-gw-01        10.0.30.52      80     BLOCK   BLOCK   OK       bastion chi mo :22 toi tenant khong :80
--------------------------------------------------------------
M (luong da kiem)      = 30
unintended (SAI<<)     = 0
ERR-SSH (chua kiem)    = 0
```

### Kết luận M1

- **30 luồng, 0 sai**: 14 ALLOW + 16 BLOCK, phủ cả lớp Proxmox (cùng VLAN) lẫn pfSense (khác VLAN), gồm các khẳng định cô lập: egress bị chặn của bastion và SSH CA (S16/S17), chỉ Nginx gọi được step-ca, không máy nào ngoài Guacamole chạm CSDL.
- Phạm vi: chưa có dòng nào dùng tenant/Guacamole làm **nguồn** (chưa onboard SSH qua bastion). Các khẳng định tenant↔tenant đã kiểm riêng ở sự cố 6.20 (bàn giao 2.3), chưa đưa vào ma trận.
- Audit kèm theo đã tìm và đóng 2 điểm (SSH thiếu nguồn trên VM 100; MariaDB chưa onboard) và ghi 2 điểm còn mở (mục 6).

---

## M2 — Tự động hóa chứng chỉ

### Cách đo (trên VM 100)

```bash
sudo certbot certificates
sudo certbot certificates | grep -c "Certificate Name"
sudo grep -ciE "renew.*success|Congratulations" /var/log/letsencrypt/letsencrypt.log
systemctl list-timers certbot.timer
sudo grep -iE "Renewing|renewed" /var/log/letsencrypt/letsencrypt.log | tail -n 5
```

### Bằng chứng (30/11/2026)

```
vamamurin@nginx-prod-01:~$ sudo certbot certificates
Saving debug log to /var/log/letsencrypt/letsencrypt.log

- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
Found the following certs:
  Certificate Name: auth.tapama.cloud
    Key Type: ECDSA
    Domains: auth.tapama.cloud
    Expiry Date: 2026-12-29 14:47:56+00:00 (VALID: 29 days)
  Certificate Name: devca.tapama.cloud
    Key Type: ECDSA
    Domains: devca.tapama.cloud
    Expiry Date: 2026-12-29 14:47:58+00:00 (VALID: 29 days)
  Certificate Name: ela.tapama.cloud
    Key Type: ECDSA
    Domains: ela.tapama.cloud
    Expiry Date: 2026-12-29 14:48:00+00:00 (VALID: 29 days)
  Certificate Name: flux.tapama.cloud
    Key Type: ECDSA
    Domains: flux.tapama.cloud
    Expiry Date: 2026-12-29 14:48:03+00:00 (VALID: 29 days)
  Certificate Name: overleaf.tapama.cloud
    Key Type: ECDSA
    Domains: overleaf.tapama.cloud
    Expiry Date: 2026-12-29 14:48:05+00:00 (VALID: 29 days)
  Certificate Name: pfsense.tapama.cloud
    Key Type: ECDSA
    Domains: pfsense.tapama.cloud
    Expiry Date: 2026-12-29 14:48:07+00:00 (VALID: 29 days)
  Certificate Name: pnetlab.tapama.cloud
    Key Type: ECDSA
    Domains: pnetlab.tapama.cloud
    Expiry Date: 2026-12-29 14:48:09+00:00 (VALID: 29 days)
  Certificate Name: portal.tapama.cloud
    Key Type: ECDSA
    Domains: portal.tapama.cloud
    Expiry Date: 2026-12-29 14:48:12+00:00 (VALID: 29 days)
  Certificate Name: proxmox.tapama.cloud
    Key Type: ECDSA
    Domains: proxmox.tapama.cloud
    Expiry Date: 2026-12-29 14:48:14+00:00 (VALID: 29 days)
  Certificate Name: read.tapama.cloud
    Key Type: ECDSA
    Domains: read.tapama.cloud
    Expiry Date: 2026-12-29 14:48:16+00:00 (VALID: 29 days)
  Certificate Name: ssh.tapama.cloud
    Key Type: ECDSA
    Domains: ssh.tapama.cloud
    Expiry Date: 2026-12-29 14:48:18+00:00 (VALID: 29 days)
  Certificate Name: wazuh.tapama.cloud
    Key Type: ECDSA
    Domains: wazuh.tapama.cloud
    Expiry Date: 2026-12-29 14:48:21+00:00 (VALID: 29 days)
- - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - - -
(Serial Number, Certificate Path, Private Key Path luoc bo trong ban cong khai)

vamamurin@nginx-prod-01:~$ sudo certbot certificates | grep -c "Certificate Name"
12
vamamurin@nginx-prod-01:~$ sudo grep -ciE "renew.*success|Congratulations" /var/log/letsencrypt/letsencrypt.log
141
vamamurin@nginx-prod-01:~$ systemctl list-timers certbot.timer
NEXT                        LEFT     LAST                        PASSED       UNIT          ACTIVATES
Mon 2026-11-30 04:41:50 UTC 11h left Sun 2026-11-29 14:47:56 UTC 2h 12min ago certbot.timer certbot.service
vamamurin@nginx-prod-01:~$ sudo grep -iE "Renewing|renewed" /var/log/letsencrypt/letsencrypt.log | tail -n 5
2026-11-29 14:48:16,712:DEBUG:certbot._internal.display.obj:Notifying user: Renewing an existing certificate for read.tapama.cloud
2026-11-29 14:48:18,859:INFO:certbot._internal.renewal:Certificate is due for renewal, auto-renewing...
2026-11-29 14:48:18,962:DEBUG:certbot._internal.display.obj:Notifying user: Renewing an existing certificate for ssh.tapama.cloud
2026-11-29 14:48:21,117:INFO:certbot._internal.renewal:Certificate is due for renewal, auto-renewing...
2026-11-29 14:48:21,219:DEBUG:certbot._internal.display.obj:Notifying user: Renewing an existing certificate for wazuh.tapama.cloud
```

### Kết luận M2

- **12 chứng chỉ ECDSA**, hạn 30 ngày, do step-ca (ACME nội bộ) cấp; cả 12 được timer gia hạn tự động trong cùng một lượt 29/11 14:47–14:48 UTC ("Certificate is due for renewal, auto-renewing..."). Log có 141 dòng gia hạn thành công tính từ khi dựng; không có lần gia hạn tay.
- Đóng điểm "chưa có bằng chứng certbot tự gia hạn" của bàn giao 2.2 (mục 5.5).
- ⚠️ `pnetlab.tapama.cloud` vẫn còn và vẫn được gia hạn dù lab PnetLab đã ngừng → xóa (mục 6.3). Sau khi xóa còn 11; CV ghi 12 là đúng tại thời điểm đo.
- `read.tapama.cloud` thuộc VM `olpub` (dịch vụ thật, chưa có trong tài liệu bàn giao).

---

## M3 — Độ phủ phát hiện

Quy trình chi tiết: [`do-luong-m3.md`](do-luong-m3.md). Tóm tắt điều kiện:

- Attacker: **Kali VMware bridged trong LAN, IP `192.168.1.11`**; đích: **WAN pfSense `192.168.1.50`** (Kali có `/etc/hosts` trỏ các tên `*.tapama.cloud` về `192.168.1.50`).
- Truy vấn bằng `m3-q.sh <T0> 192.168.1.11 <kb>` trên Wazuh server: phần A = cảnh báo có `srcip` = Kali; B = cảnh báo không có srcip; C = nhiễu từ IP khác; D = ATT&CK của phần A.
- "Phát hiện" = có ≥ 1 cảnh báo đúng loại quy được cho attacker trong cửa sổ kịch bản.

> Lần thử đầu (30/11 01:38, quét IP public từ Internet) **không dùng được**: modem chỉ chuyển 80/443 nên Snort không thấy phần lớn gói; nmap dừng ở ~7%; truy vấn chạy trước khi quét; `T0` theo UTC. Toàn bộ M3 dưới đây là lần làm lại từ Kali trong LAN.

### Kết quả

| KB | Kịch bản | Lệnh | Kết quả | ATT&CK |
|---|---|---|---|---|
| 1 | Quét aggressive | `sudo nmap -sS -p- -T4 -A 192.168.1.50` | ✅ **Phát hiện**: 48 cảnh báo Snort 100002 + 3 × 31101, tất cả quy cho `192.168.1.11` | T1046 |
| 2 | Stealth + phân mảnh | lần 1 `-p 1-1000`; **lần 2** `sudo nmap -sS -f 192.168.1.50` (top-1000 cổng mặc định) | lần 1 ✗ không có cảnh báo quy được; **lần 2 ✅ phát hiện**: 9 cảnh báo 100002 quy cho Kali | T1046 |
| 3 | Decoy scan | lần 1 `-p 1-1000`; **lần 2** `sudo nmap -sS -f -D RND:10 192.168.1.50` (top-1000 cổng mặc định) | lần 1 ⚠️ không có cảnh báo quy được; **lần 2 ✅ phát hiện**: 7 cảnh báo 100002 quy cho Kali (PostgreSQL, Oracle, MySQL, VNC), lẫn giữa các IP giả ở phần C | T1046 |
| 4 | Dò thư mục site khách (ffuf) | `ffuf ... https://flux.tapama.cloud/FUZZ` *(dòng lệnh attacker không được lưu)* | ✅ **Phát hiện, quy nhầm nguồn**: Snort bắt "Web Scanner - Fuzz Faster U Fool" + 9 chữ ký WEB_SERVER, nhưng srcip = `10.0.10.12` (Nginx) | (T1046) |
| 5 | Vào site quản trị không có chứng chỉ thiết bị | 20 × `curl -sk https://wazuh.tapama.cloud/` → 20 × HTTP 400 | ✅ **Phát hiện**: rule tùy chỉnh **100301** × 20, quy cho Kali | *(rule chưa gán)* |
| 6 | Brute-force Authelia | `ttb.sh` | ✅ **Phát hiện + chặn**: 100120 → **100121 (L10)** → 651 Host Blocked, iptables DROP `192.168.1.11` trên Nginx (bằng chứng ở M4) | T1110 |

**D/T = 6/6 đã xác nhận.** K = **2** kỹ thuật có `mitre.id` trong cảnh báo thật: T1046, T1110.

### Bằng chứng plaintext

**KB1** — attacker (Kali):
```
└─$ date; sudo nmap -sS -p- -T4 -A 192.168.1.50 -oN kb1.nmap; date
Mon Nov 30 04:35:07 AM +07 2026
Starting Nmap 7.99 ( https://nmap.org ) at 2026-11-30 04:35 +0700
Nmap scan report for auth.tapama.cloud (192.168.1.50)
Host is up (0.0025s latency).
Not shown: 65533 filtered tcp ports (no-response)
PORT    STATE SERVICE   VERSION
80/tcp  open  http      nginx
|_http-title: Did not follow redirect to https://auth.tapama.cloud/
443/tcp open  ssl/https nginx
|_http-server-header: nginx
|_http-title: 400 The plain HTTP request was sent to HTTPS port
Warning: OSScan results may be unreliable because we could not find at least 1 open and 1 closed port
Device type: general purpose|router
Running (JUST GUESSING): Linux 4.X|6.X|5.X|2.6.X|3.X (92%), MikroTik RouterOS 7.X (85%)
...
Network Distance: 1 hop
...
Nmap done: 1 IP address (1 host up) scanned in 102.84 seconds
Mon Nov 30 04:36:50 AM +07 2026
```
KB1 — Wazuh:
```
admin@debian-wazuh:~$ T0=$(date +%Y-%m-%dT%H:%M:%S); echo "KB1 T0=$T0"
KB1 T0=2026-11-30T04:34:53
admin@debian-wazuh:~$ sudo ./m3-q.sh "$T0" 192.168.1.11 kb1 | tee kb1.txt
##### kb1 | T0=2026-11-30T04:34:53 | attacker=192.168.1.11 | 55 canh bao tu T0

== A. Canh bao CO srcip = 192.168.1.11 (quy duoc cho attacker) ==
     29 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Nmap Scripting Engine User-Agent Detected (Nmap Scripting Engine)
      8 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN NMAP OS Detection Probe
      3 31101   L5  -      nginx-prod-01  Web server 400 error code.
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to PostgreSQL port 5432
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to Oracle SQL port 1521
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to mySQL port 3306
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to MSSQL port 1433
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Potential VNC Scan 5800-5820
      1 100002  L8  T1046  debian-wazuh   pfSense Snort: (http_inspect) UNKNOWN METHOD

== B. Canh bao KHONG co srcip, L>=5, bo nhieu PAM/FIM (vd Authelia) ==
      2 1005    L5  -      debian-wazuh   Syslogd restarted.
      1 100002  L8  T1046  debian-wazuh   pfSense Snort: 

== C. Nhieu nen tu IP KHAC (khong tinh cho kich ban) ==

== D. ATT&CK cua phan A (dem vao K) ==
T1046

Bang chung tho: m3-kb1-043845.raw.json
```

**KB2 lần 1** (`-p 1-1000`, 04:44 — không đạt):
```
└─$ date; sudo nmap -sS -f -p 1-1000 192.168.1.50 -oN kb2.nmap; date
Mon Nov 30 04:44:17 AM +07 2026
Not shown: 998 filtered tcp ports (no-response)
80/tcp  open  http
443/tcp open  https
Nmap done: 1 IP address (1 host up) scanned in 4.81 seconds

##### kb2 | T0=2026-11-30T04:44:02 | attacker=192.168.1.11 | 4 canh bao tu T0
== A. Canh bao CO srcip = 192.168.1.11 (quy duoc cho attacker) ==

== B. Canh bao KHONG co srcip, L>=5, bo nhieu PAM/FIM (vd Authelia) ==
      1 100002  L8  T1046  debian-wazuh   pfSense Snort: 
== C. ...
== D. ...
Bang chung tho: m3-kb2-044547.raw.json
```

**KB2 lần 2** (top-1000 cổng mặc định, 16:12 — đạt):
```
##### kb2new | T0=2026-11-30T16:12:42 | attacker=192.168.1.11 | 15 canh bao tu T0

== A. Canh bao CO srcip = 192.168.1.11 (quy duoc cho attacker) ==
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to PostgreSQL port 5432
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to Oracle SQL port 1521
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to mySQL port 3306
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Suspicious inbound to MSSQL port 1433
      1 100002  L8  T1046  debian-wazuh   pfSense Snort: ET SCAN Potential VNC Scan 5800-5820

== B. Canh bao KHONG co srcip, L>=5, bo nhieu PAM/FIM (vd Authelia) ==
      1 1005    L5  -      debian-wazuh   Syslogd restarted.
      1 100002  L8  T1046  debian-wazuh   pfSense Snort: 

== C. Nhieu nen tu IP KHAC (khong tinh cho kich ban) ==
      1 <ip-internet>  31101   Web server 400 error code.
      1 <ip-internet>  100002  pfSense Snort: ET DROP Spamhaus DROP Listed Traffic Inbound group 6

== D. ATT&CK cua phan A (dem vao K) ==
T1046

Bang chung tho: m3-kb2new-161327.raw.json
```
*(Ghi chú: lệnh lần 2 không có `-p-` — nmap quét top-1000 cổng phổ biến, trong đó có 1433/1521/3306/5432/5800. Chính các cổng này kích hoạt chữ ký Snort. Phần C cho thấy bộ lọc theo IP loại đúng nhiễu Internet.)*

**KB3** (decoy, `-p 1-1000`, 04:47 — chưa kết luận):
```
└─$ sudo nmap -sS -f -D RND:10 -p 1-1000 192.168.1.50 -oN kb3.nmap
Starting Nmap 7.99 ( https://nmap.org ) at 2026-11-30 04:47 +0700
Not shown: 998 filtered tcp ports (no-response)
80/tcp  open  http
443/tcp open  https
Nmap done: 1 IP address (1 host up) scanned in 4.78 seconds

##### kb3 | T0=2026-11-30T04:47:28 | attacker=192.168.1.11 | 6 canh bao tu T0
== A. Canh bao CO srcip = 192.168.1.11 (quy duoc cho attacker) ==

== B. Canh bao KHONG co srcip, L>=5, bo nhieu PAM/FIM (vd Authelia) ==
      2 100002  L8  T1046  debian-wazuh   pfSense Snort: 
      1 1005    L5  -      debian-wazuh   Syslogd restarted.
== C. Nhieu nen tu IP KHAC (khong tinh cho kich ban) ==

== D. ATT&CK cua phan A (dem vao K) ==

Bang chung tho: m3-kb3-044944.raw.json
```

**KB3 lần 2** (decoy, cổng mặc định, 30/11 16:49 — **đạt**):
```
admin@debian-wazuh:~$ T0=$(date +%Y-%m-%dT%H:%M:%S)
admin@debian-wazuh:~$ sudo ~/m3-q.sh "$T0" 192.168.1.11 kb3new | tee ~/kb3new.txt
##### kb3new | T0=2026-11-30T16:49:02 | attacker=192.168.1.11 | 80 canh bao tu T0

== A. Canh bao CO srcip = 192.168.1.11 (quy duoc cho attacker) ==
      2 100002	L8	T1046	debian-wazuh	pfSense Snort: ET SCAN Suspicious inbound to PostgreSQL port 5432
      2 100002	L8	T1046	debian-wazuh	pfSense Snort: ET SCAN Suspicious inbound to Oracle SQL port 1521
      2 100002	L8	T1046	debian-wazuh	pfSense Snort: ET SCAN Suspicious inbound to mySQL port 3306
      1 100002	L8	T1046	debian-wazuh	pfSense Snort: ET SCAN Potential VNC Scan 5800-5820

== B. Canh bao KHONG co srcip, L>=5, bo nhieu PAM/FIM (vd Authelia) ==
      2 100002	L8	T1046	debian-wazuh	pfSense Snort: 
      1 1005	L5	-	debian-wazuh	Syslogd restarted.

== C. Nhieu nen tu IP KHAC (khong tinh cho kich ban) ==
      2 <decoy-1>	100002	pfSense Snort: ET SCAN Suspicious inbound to PostgreSQL port 5432
      2 <decoy-1>	100002	pfSense Snort: ET SCAN Suspicious inbound to Oracle SQL port 1521
      2 <decoy-1>	100002	pfSense Snort: ET SCAN Suspicious inbound to mySQL port 3306
      2 <decoy-2>	100002	pfSense Snort: ET SCAN Suspicious inbound to PostgreSQL port 5432
      2 <decoy-2>	100002	pfSense Snort: ET SCAN Suspicious inbound to Oracle SQL port 1521
      2 <decoy-2>	100002	pfSense Snort: ET SCAN Suspicious inbound to mySQL port 3306
      2 <decoy-3>	100002	pfSense Snort: ET SCAN Suspicious inbound to PostgreSQL port 5432
      2 <decoy-3>	100002	pfSense Snort: ET SCAN Suspicious inbound to Oracle SQL port 1521
      2 <decoy-3>	100002	pfSense Snort: ET SCAN Suspicious inbound to mySQL port 3306
      2 <decoy-4>	100002	pfSense Snort: ET SCAN Suspicious inbound to PostgreSQL port 5432

== D. ATT&CK cua phan A (dem vao K) ==
T1046

Bang chung tho: m3-kb3new-165013.raw.json
```
*(Ghi chú: phần C chính là các IP giả do `-D RND:10` sinh ra — cùng bộ chữ ký, cùng thời điểm với IP thật (IP ngẫu nhiên được thay bằng `<decoy-n>` trong bản công khai). Snort phát hiện được hành vi quét, nhưng analyst **không phân biệt được IP thật** chỉ từ NIDS: mọi nguồn trông giống nhau. Cách tách: IP thật là nguồn duy nhất hoàn tất bắt tay TCP / nhận được SYN-ACK trên 80/443 — đối chiếu bằng log firewall pfSense hoặc log Nginx.)*

**KB4** (ffuf — trích phần C của truy vấn từ `T0=2026-11-30T04:50:38`; file bị đặt nhầm tên `kb3`):
```
== C. Nhieu nen tu IP KHAC (khong tinh cho kich ban) ==
      2 10.0.10.12  100002  pfSense Snort: GPL WEB_SERVER global.asa access
      1 10.0.10.12  100002  pfSense Snort: GPL WEB_SERVER /~root access
      1 10.0.10.12  100002  pfSense Snort: GPL WEB_SERVER printenv access
      1 10.0.10.12  100002  pfSense Snort: GPL WEB_SERVER iisadmin access
      1 10.0.10.12  100002  pfSense Snort: GPL WEB_SERVER .htpasswd access
      1 10.0.10.12  100002  pfSense Snort: GPL WEB_SERVER .htaccess access
      1 10.0.10.12  100002  pfSense Snort: ET WEB_SERVER WEB-PHP phpinfo access
      1 10.0.10.12  100002  pfSense Snort: ET WEB_SERVER Possible Cherokee Web Server GET AUX Request Denial Of Service Attempt
      1 10.0.10.12  100002  pfSense Snort: ET WEB_SERVER .bash_history Detected in URI
      1 10.0.10.12  100002  pfSense Snort: ET SCAN Web Scanner - Fuzz Faster U Fool (Inbound)
Bang chung tho: m3-kb3-045702.raw.json
```

**KB5** (mTLS — file bị đặt nhầm tên `kb4.txt`):
```
└─$ for i in $(seq 1 20); do curl -sk -o /dev/null -w '%{http_code}\n' https://wazuh.tapama.cloud/; done
400   (x20)

##### kb4 | T0=2026-11-30T04:58:12 | attacker=192.168.1.11 | 20 canh bao tu T0
== A. Canh bao CO srcip = 192.168.1.11 (quy duoc cho attacker) ==
     20 100301  L5  -  nginx-prod-01  mTLS: truy cap trang quan tri khong co chung chi thiet bi
== B. ...
== C. ...
== D. ...
Bang chung tho: m3-kb4-045903.raw.json
```

**KB6**: xem bằng chứng M4. (File `kb6.txt` trên Wazuh là lần chạy hỏng 05:02, trước khi sửa `ttb.sh` — không dùng.)

### Kết luận và hạn chế M3

1. **6/6 phát hiện có bằng chứng.** KB2 và KB3 chỉ đạt khi quét top-1000 cổng mặc định (có 1433/1521/3306/5432/5800); bản `-p 1-1000` của cả hai đều không sinh cảnh báo.
   - **Decoy làm nhiễu quy kết:** KB3 lần 2 sinh cảnh báo cho cả IP thật lẫn IP giả. Phát hiện được *có quét*, nhưng xác định *ai quét* cần thêm nguồn log (xem ghi chú bằng chứng KB3).
2. **Lỗ hổng phát hiện thật (đáng ghi vào báo cáo):** SYN scan chỉ nhắm cổng 1–1000 (KB2 lần 1, KB3 lần 1) **không sinh cảnh báo nào**. Các chữ ký Snort đang bật chỉ bắt NSE, OS probe và cổng dịch vụ cụ thể (CSDL, VNC). Hệ thống không có phát hiện quét theo ngưỡng (ví dụ preprocessor `sfportscan`). Kẻ tấn công quét chậm vào cổng thấp sẽ lọt.
3. **Mất truy vết sau reverse proxy (KB4):** Snort ở VLAN 30 thấy lưu lượng sau Nginx nên quy cho `10.0.10.12`. Muốn có IP gốc cho tấn công tầng ứng dụng phải lấy từ log Nginx hoặc Authelia (`X-Forwarded-For`), không phải từ NIDS nội bộ.
4. **K thấp do ánh xạ thô:** rule 100002 gán mọi cảnh báo Snort về T1046; rule 100301 chưa gán ATT&CK. Muốn K phản ánh đúng thực tế thì map từng chữ ký Snort sang kỹ thuật riêng (ví dụ ffuf → T1595.003).
5. **Ghi chép:** một số file kết quả bị đặt nhầm tên (kb3/kb4) và một số `T0` bị dùng lại; lần đo sau nên đặt `T0` riêng và tên file đúng cho từng KB.

---

## M4 — Thời gian tới khi chặn (time-to-block)

### Định nghĩa và điều kiện

- `time-to-block` = từ request brute-force đầu tiên tới request đầu tiên bị rớt (`000`) sau khi đã có ≥ 3 phản hồi thật — đo end-to-end trên Kali bằng `ttb.sh` v2.
- Request: `POST https://auth.tapama.cloud/api/firstfactor`, username không tồn tại, mật khẩu ngẫu nhiên, `sleep 0.1` giữa các request. Phần lớn request nhận **429** từ Nginx `limit_req`.
- Chuỗi chặn: Nginx access log (401/429) → Wazuh rule **100120** → **100121** (≥ 10 trong 30 s, cùng IP, L10) → active-response `firewall-drop` chạy trên Nginx (`timeout 300`). Chi tiết: [`../runbooks/brute-force-detection.md`](../runbooks/brute-force-detection.md).

### Diễn biến (30/11/2026)

| Mốc | Hiện tượng | Nguyên nhân / xử lý |
|---|---|---|
| 05:03 | `BI CHAN sau 0.04 s`, 0 cảnh báo | **Lỗi `ttb.sh` v1:** thiếu `-k`; Kali không tin Tapama Root CA nên mọi request TLS hỏng → `000` giả. Không request nào tới Nginx |
| 05:27 | Agent Wazuh trên Pi Authelia không tồn tại (agent cũ `debian-manager` Disconnected) | Pi thay mới chỉ còn thư mục `authelia` → khôi phục: rsyslog + Docker syslog tag `authelia` + agent `authelia-pi` 4.14.9 |
| 11:29 | 100101 chảy đều (L7, `src: null`), nhịp 12 s, không chặn | Không có rule leo thang dùng được: 100102 ("is regulated") **chưa từng bắn** (`grep -c` = 0); 31101 dựng sẵn không leo thang 401/429 |
| 13:31–14:19 | Thêm 100120/100121; logtest lần đầu ra 31101 | `if_sid 31100` làm 100120 thành anh em của 31101 → đổi sang `if_sid 31101`. Logtest: 100120 × 9 → **100121 L10** ở dòng 10 |
| 14:23 | **Chặn lần đầu** | |
| 14:34–14:36, 15:36–15:38 | 5 lần chạy không chặn (Ctrl+C) | Bắt đầu **< 300 s** sau lần chặn trước: Wazuh giữ IP trong danh sách active-response suốt `timeout 300`, xóa tay iptables không xóa trạng thái này. Không tính các lần này |

### Bằng chứng — 12 lần chặn thành công (Kali)

```
Mon Nov 30 02:23:49 PM +07 2026   BI CHAN sau 10.94 s | requests=20 | rate ~ 1.8 req/s
Mon Nov 30 02:33:50 PM +07 2026   BI CHAN sau 12.04 s | requests=25 | rate ~ 2.1 req/s
Mon Nov 30 02:49:58 PM +07 2026   BI CHAN sau 10.17 s | requests=14 | rate ~ 1.4 req/s
Mon Nov 30 03:05:48 PM +07 2026   BI CHAN sau 10.18 s | requests=15 | rate ~ 1.5 req/s
Mon Nov 30 03:15:24 PM +07 2026   BI CHAN sau 9.97 s  | requests=14 | rate ~ 1.4 req/s
Mon Nov 30 03:20:54 PM +07 2026   BI CHAN sau 10.36 s | requests=16 | rate ~ 1.5 req/s
Mon Nov 30 03:27:52 PM +07 2026   BI CHAN sau 11.94 s | requests=29 | rate ~ 2.4 req/s
Mon Nov 30 03:34:06 PM +07 2026   BI CHAN sau 9.91 s  | requests=15 | rate ~ 1.5 req/s
Mon Nov 30 03:44:23 PM +07 2026   BI CHAN sau 12.68 s | requests=26 | rate ~ 2.1 req/s
Mon Nov 30 03:50:58 PM +07 2026   BI CHAN sau 10.21 s | requests=17 | rate ~ 1.7 req/s
Mon Nov 30 03:57:38 PM +07 2026   BI CHAN sau 11.07 s | requests=23 | rate ~ 2.1 req/s
Mon Nov 30 04:02:51 PM +07 2026   BI CHAN sau 11.25 s | requests=25 | rate ~ 2.2 req/s
```
(Mỗi dòng gộp `date` đầu và kết quả `ttb.sh` của một lần chạy. Khoảng cách giữa các lần thành công ≥ 5 phút 20 giây, nhất quán với `timeout 300` của active-response.)

Thống kê:
```
n       = 12
sorted  = [9.91, 9.97, 10.17, 10.18, 10.21, 10.36, 10.94, 11.07, 11.25, 11.94, 12.04, 12.68]
median  = 10.65 s
mean    = 10.89 s
min/max = 9.91 / 12.68 s
rate    = 1.4-2.4 req/s (median 1.8)
```

### Bằng chứng — chuỗi phát hiện–chặn (lần 14:23)

Wazuh:
```
admin@debian-wazuh:~$ T0=$(date +%Y-%m-%dT%H:%M:%S); echo "T0=$T0"
T0=2026-11-30T14:23:41
admin@debian-wazuh:~$ sudo jq -c --arg t0 "$T0" 'select(.timestamp>=$t0 and (.rule.id=="100120" or .rule.id=="100121" or .rule.id=="651")) | {ts,id:.rule.id,lvl:.rule.level,src:.data.srcip}' /var/ossec/logs/alerts/alerts.json | tail -n 15
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100121","lvl":10,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
{"ts":null,"id":"651","lvl":3,"src":null}
{"ts":null,"id":"100120","lvl":5,"src":"192.168.1.11"}
```
*(`ts: null` do lệnh jq viết `{ts,...}` thay vì `{ts:.timestamp,...}` — lỗi hiển thị, không ảnh hưởng dữ liệu.)*

Nginx:
```
vamamurin@nginx-prod-01:~$ sudo iptables -S | grep 192.168.1.11
-A INPUT -s 192.168.1.11/32 -j DROP
-A FORWARD -s 192.168.1.11/32 -j DROP
```

Logtest xác nhận rule (trích):
```
**Phase 2: Completed decoding.
	name: 'web-accesslog'
	id: '429'
	protocol: 'POST'
	srcip: '192.168.1.11'
	url: '/api/firstfactor'
**Phase 3: Completed filtering (rules).
	id: '100120'
	level: '5'
	description: 'Authelia login: HTTP 429 tu 192.168.1.11'
	firedtimes: '9'
...
**Phase 3: Completed filtering (rules).
	id: '100121'
	level: '10'
	description: 'Authelia: Brute-force tu 192.168.1.11 - kich hoat chan tu dong'
	frequency: '10'
	mitre.id: '['T1110']'
	mitre.technique: '['Brute Force']'
**Alert to be generated.
```

### Kết luận M4

- **Median 10.65 s** (12 lần, min 9.91 s, max 12.68 s), ở tốc độ tấn công 1.4–2.4 req/s. Con số gồm: ~10 request để vượt ngưỡng 100121 + độ trễ log → manager → lệnh active-response → iptables trên Nginx.
- Brute-force bị ghìm bởi **ba lớp**: Nginx `limit_req` (429), Authelia regulation (nhịp ~12 s), Wazuh active-response (DROP IP 300 s). Lớp 3 là lớp đã mất khi thay Pi và được dựng lại trong đợt đo này.
- Khi nêu con số, luôn kèm tốc độ tấn công.

---

## 6. Thay đổi hệ thống và việc tồn đọng phát sinh trong đợt đo

### 6.1 Phát hiện từ dump firewall (29/11)

- Rule SSH thiếu `-source` trên VM 100 → **đã đóng** (6.2).
- `1010.fw` (PnetLab): `qm list` cho thấy **VM 1010 `pnetlab-01` vẫn tồn tại (stopped)** — chưa gỡ hẳn, nên `.fw` không mồ côi. ⚠️ Còn mở: quyết định `qm destroy 1010 --purge` hay giữ.
- VM `olpub` (`read.tapama.cloud`, cổng 8080/8082, ingest 8081 từ VM 1006) — tương ứng VM **1007 `host-publish-overleaf`**; chưa có trong tài liệu bàn giao → ⚠️ còn mở.
- **Đếm máy (30/11 16:43):**
```
root@tapamanode1:~# qm list
      VMID NAME                 STATUS     MEM(MB)    BOOTDISK(GB) PID
       100 nginx-prod-01        running    1024              30.00 1146357
       101 apache-guacamole-01  running    2048              20.00 1160021
       102 step-ca-01           running    1024              10.00 3326240
       103 ssh-gw-01            running    512               10.00 2565281
       104 ssh-ca-01            running    512               10.00 2524972
       401 mariadb-tenant-01    running    1024              20.00 1160184
      1001 Ela-studio-web-host  running    1024               3.00 1008627
      1002 Flux-web-host        running    1024               3.00 1008723
      1005 host-CMS-beacon      running    4096              30.00 1008835
      1006 host-overleaf-opensrc running    4096              40.00 1008927
      1007 host-publish-overleaf running    1024              10.00 1009018
      1010 pnetlab-01           stopped    9216             100.00 0
      9000 tpl-debian-12        stopped    1024               3.00 0
```
  → **11 VM đang chạy** (không tính 1010 đã dừng và template 9000) + **4 máy vật lý** (pfSense gateway, Wazuh server, Raspberry Pi Authelia, node Proxmox; switch không tính) + **5 phân đoạn** (LAN gốc, VLAN 10/20/30/40). CV: `11 VMs, 4 physical hosts, 5 network segments`.

### 6.2 Thay đổi đã thực hiện

| Ngày | Máy | Thay đổi |
|---|---|---|
| 29/11 | Host Proxmox, `100.fw` | Bỏ `IN ACCEPT -p tcp -dport 22` (không nguồn). Lỡ xóa nhầm `IN HTTP(ACCEPT)` → cổng 80 công cộng timeout (chuyển hướng HTTP→HTTPS hỏng; ACME không ảnh hưởng nhờ rule `10.0.10.21 → 80 NO DELETE`) → **đã khôi phục** từ bản dump. Sao lưu `.fw` trước khi sửa: `/root/fw-bak/` |
| 29/11 | `401.fw` + pfSense | Onboard MariaDB vào bastion: `10.0.10.20 → 10.0.40.13:22` |
| 30/11 | Pi Authelia | rsyslog (UDP 127.0.0.1:514 → `/var/log/authelia.log`), Docker log driver syslog tag `authelia`, Wazuh agent `authelia-pi` 4.14.9 |
| 30/11 | Wazuh manager | Thêm rule 100120, 100121 vào `local_rules.xml` |
| 30/11 | ssh-gw-01 | Lỡ chạy lệnh cài agent dành cho Pi: thêm repo Wazuh (vô hại); `apt` không đổi gói; khối `localfile` Authelia đã gỡ, config agent kiểm OK, danh tính vẫn `007 ssh-gw-01` |

`100.fw` sau khi sửa:
```
[OPTIONS]

policy_out: ACCEPT
enable: 1
policy_in: DROP

[RULES]

IN ACCEPT -source 10.0.10.20 -p tcp -dport 22 -log nolog
IN ACCEPT -source 10.0.10.11 -p tcp -dport 22 -log nolog
IN ACCEPT -source 10.0.10.21 -p tcp -dport 80 -log nolog # step-ca ACME HTTP-01 challenge - NO DELETE
IN HTTP(ACCEPT)
IN HTTPS(ACCEPT)
```

### 6.3 Việc còn lại

- [x] ~~KB3 chạy lại~~ → đạt 30/11 16:49, D/T = 6/6.
- [ ] ⚠️ Xác nhận `timeout` active-response trong `ossec.conf` đang là **300** (nếu đã hạ xuống 60 để đo thì trả lại).
- [ ] `sudo certbot delete --cert-name pnetlab.tapama.cloud`
- [ ] PnetLab: VM 1010 còn tồn tại (stopped). Nếu gỡ hẳn: `qm destroy 1010 --purge` (xóa cả `1010.fw`).
- [ ] Bổ sung VM 1007 (`olpub`) vào tài liệu bàn giao (3.1, 4.4, 5.1). ~~Đếm lại tổng VM cho CV~~ → xong (11).
- [ ] Xóa agent cũ `002 debian-manager` trên Wazuh (`manage_agents -r 002`); `apt-mark hold wazuh-agent` trên Pi và bastion.
- [ ] Bastion: kernel `6.1.0-57` đã cài 28/11, chờ reboot trong cửa sổ bảo trì; sau reboot chạy lại `seg-check.sh`.
- [ ] (Cải tiến) Bật Portscan Detection (`sfportscan`) cho Snort WAN để bắt quét cổng thấp (`-p 1-1000`), rồi đo lại KB2/KB3 bản `-p 1-1000`; map ATT&CK chi tiết thay cho gán gộp T1046.

---

## Phụ lục — Script

| Script | Dùng cho | Ghi chú |
|---|---|---|
| [`seg-check.sh`](../../scripts/measurement/seg-check.sh) + [`policy.csv`](../../scripts/measurement/policy.csv) | M1 | Chạy từ laptop; `ssh -n` để không nuốt stdin; đọc được dòng cuối thiếu `\n` |
| [`ttb.sh`](../../scripts/measurement/ttb.sh) | M4 | Chạy từ Kali; `-k` vì Kali không tin Tapama Root CA. Giữa hai lần đo phải cách nhau **> 300 s** (hoặc tạm hạ `timeout` active-response xuống 60 và chờ ~75 s), xem runbook brute-force mục 5 |
| [`m3-q.sh`](../../scripts/measurement/m3-q.sh) | M3 | Chạy trên Wazuh server; `T0` theo giờ địa phương |
| [`fw-export.sh`](../../scripts/measurement/fw-export.sh) | Đối chiếu M1 | Chạy trên host Proxmox. pfSense xuất riêng (SSH 10.0.10.1): `pfctl -sr -vv > fw-pfsense-$(date +%F).txt`. Không dùng `cat *.fw` (mất tên file, thiếu cờ `firewall=1`, thiếu trạng thái dịch vụ, thiếu pfSense) |

Tính median:

```bash
# moi dong mot so giay trong /tmp/ttb.txt
sort -n /tmp/ttb.txt | awk '{a[NR]=$1} END{m=(NR%2)?a[(NR+1)/2]:(a[NR/2]+a[NR/2+1])/2; print "median="m" min="a[1]" max="a[NR]}'
```

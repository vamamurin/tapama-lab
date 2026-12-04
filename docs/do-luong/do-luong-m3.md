# M3 chi tiết: độ phủ phát hiện (Kali trong LAN → pfSense WAN)

> **Phiên bản:** 1.1 — 30/11/2026 · **Thay cho** mục M3 trong `do-luong.md` bản 1.1. Kết quả đo thật: [`do-luong.md`](do-luong.md) mục M3.
> **Chỉ số:** `detected [D]/[T] simulated attacks across [K] MITRE ATT&CK techniques`.
> **Sửa lỗi của bản 1.1:** (1) bản đó bảo lấy `T0` theo **UTC** — **sai**: `alerts.json` ghi giờ **địa phương +0700**, so chuỗi UTC với chuỗi +0700 làm cửa sổ thời gian lệch 7 giờ; (2) lệnh đếm `K` của bản đó quét **toàn bộ** `alerts.json`, nên gom cả kỹ thuật của FIM/PAM (T1565, T1078…) không liên quan tấn công — phải đếm chỉ trên cảnh báo của attacker.

| Phiên bản | Ngày | Nội dung |
|---|---|---|
| 1.0 | 30/11/2026 | Bản đầu |
| 1.1 | 30/11/2026 | Bỏ bước `ping` (WAN pfSense không có rule ICMP — ping thất bại là **đúng thiết kế**); kiểm kết nối bằng TCP 443; ghi chú phát hiện host của nmap khi không có ICMP |

---

## 0. Bài học từ lần chạy 30/11 (kịch bản 1 qua Internet) — vì sao làm lại

| Vấn đề | Hệ quả |
|---|---|
| Quét IP public `<IP-public>` từ Internet | Modem chỉ chuyển 80/443 vào pfSense; các cổng khác bị **modem** chặn, gói không tới Snort. Phép thử đo modem chứ không đo pfSense/Snort. Nmap chậm (ETC 15 phút) cũng vì vậy |
| Nmap round 1 dừng ở ~7% | Kịch bản chưa chạy xong |
| Truy vấn Wazuh lúc 01:30, **trước** khi quét (01:38) | Không bắt được gì của lần quét |
| `T0` lấy bằng `date -u` (UTC) | Lệch 7 giờ so với `alerts.json` (+0700) |
| Không ghi IP của attacker | Không phân biệt được với nhiễu Internet (Dshield/Spamhaus từ IP lạ) |

**Cách làm đúng:** attacker là **Kali VMware bridged trong LAN (192.168.1.0/24)**, đích là **WAN của pfSense `192.168.1.50`**. Gói đi thẳng vào WAN pfSense, Snort WAN thấy toàn bộ.

---

## 1. Chuẩn bị (một lần)

### 1.1 Kali

> **Không dùng `ping` để kiểm WAN pfSense.** WAN chỉ có rule cho TCP 80/443 (NAT về Nginx); ICMP bị chặn mặc định nên ping luôn 100% loss — **đúng thiết kế**, không phải lỗi (cùng nguyên tắc ở mục 4.3 bàn giao: không dùng ping để chẩn đoán). Kiểm bằng TCP trên cổng đang mở.

```bash
ip -4 -br addr                       # ghi lai IP Kali, vd 192.168.1.23  -> goi la <IP-KALI>
nc -zv -w 3 192.168.1.50 443         # succeeded = toi duoc WAN pfSense (NAT 443 -> Nginx)
timedatectl | grep -i synchronized   # yes (neu no: sudo timedatectl set-ntp true)

# Phan giai cac ten ve WAN pfSense (khong di vong qua IP public / modem)
echo "192.168.1.50 auth.tapama.cloud flux.tapama.cloud wazuh.tapama.cloud" | sudo tee -a /etc/hosts
curl -sk -o /dev/null -w '%{http_code}\n' https://auth.tapama.cloud/    # 200
mkdir -p ~/m3 && cd ~/m3
```

Không có `nc` trên Kali: `curl -sk -o /dev/null -w '%{http_code}\n' https://192.168.1.50/` — có mã HTTP bất kỳ (kể cả 4xx) là đã tới được.

**Về nmap khi không có ICMP:** chạy bằng `sudo` từ máy **cùng subnet** `192.168.1.0/24`, nmap dùng **ARP** để xác định host đang sống nên vẫn báo "Host is up" dù ping thất bại. Nếu nmap báo `Host seems down` (ví dụ Kali không cùng subnet), thêm `-Pn` vào mọi lệnh nmap ở mục 3.

### 1.2 Wazuh server (10.0.20.10)

```bash
date +%z                             # +0700 — xac nhan mui gio server
# chep m3-q.sh (scripts/measurement/m3-q.sh) vao ~, chmod +x
```

### 1.3 pfSense / Nginx

- Services → Snort: interface **WAN đang chạy** (trạng thái xanh).
- Active Response có thể **chặn `<IP-KALI>` 300 giây** khi gặp cảnh báo level 10 (ví dụ 31151 sau kịch bản 1). Trước mỗi kịch bản nhắm vào Nginx, kiểm trên VM 100: `sudo iptables -S | grep <IP-KALI>` — còn bị chặn thì chờ hết 300 s. Sự kiện "Host Blocked" (rule 651) xuất hiện thì **ghi lại** — đó là bằng chứng phản ứng tự động.
- Báo trước cho các thành viên team (cửa sổ bảo trì).

---

## 2. Định nghĩa "phát hiện" — chốt TRƯỚC khi chạy

Để không chọn kết quả theo cảm tính, mỗi kịch bản có **tập rule kỳ vọng** viết sẵn (bảng mục 3). Kịch bản tính là **phát hiện** khi:

- có **≥ 1 cảnh báo thuộc tập rule kỳ vọng**, và
- cảnh báo đó **quy được cho attacker**: `data.srcip = <IP-KALI>` (phần A của `m3-q.sh`), hoặc với rule không mang IP (Authelia) thì nằm trong cửa sổ thời gian kịch bản và không có nguồn nào khác đang chạy (phần B).

Cảnh báo từ IP khác (phần C — nhiễu Internet) **không tính**.

Ba mức kết quả, ghi đúng mức:
- **Phát hiện** — có cảnh báo đúng loại.
- **Chặn nhưng không cảnh báo** — hệ thống chặn (ví dụ 400 của mTLS) mà SIEM không sinh cảnh báo riêng. Không tính vào `D`; ghi chú riêng — đây là một khoảng trống giám sát đáng nêu.
- **Không phát hiện.**

---

## 3. Bộ kịch bản

Thứ tự cố ý: quét trước, brute-force cuối (brute-force chắc chắn làm Kali bị chặn).

| KB | Kịch bản | Lệnh trên Kali | Rule kỳ vọng | ATT&CK |
|---|---|---|---|---|
| 1 | Quét aggressive | `sudo nmap -sS -p- -T4 -A 192.168.1.50 -oN kb1.nmap` | 100002 (Snort ET SCAN), 31101/31151 (Nginx) | T1046, T1595 |
| 2 | Quét stealth + phân mảnh | `sudo nmap -sS -f -p 1-1000 192.168.1.50 -oN kb2.nmap` | 100002 | T1046 |
| 3 | Decoy scan | `sudo nmap -sS -f -D RND:10 -p 1-1000 192.168.1.50 -oN kb3.nmap` | 100002 (có `<IP-KALI>` lẫn trong 10 IP giả) | T1046 |
| 4 | Dò thư mục site khách | `ffuf -u https://flux.tapama.cloud/FUZZ -w /usr/share/wordlists/dirb/common.txt -rate 20 -mc all -o kb4.json` | 31101, 31151 | T1595.003 |
| 5 | Vào site quản trị không có chứng chỉ thiết bị | `for i in $(seq 1 20); do curl -sk -o /dev/null -w '%{http_code}\n' https://wazuh.tapama.cloud/; done` | 31101/31151 (chuỗi 400) | T1595 |
| 6 | Brute-force Authelia | `ttb.sh` (`scripts/measurement/ttb.sh`) — chạy chung với M4 | 100101 → rule tương quan L10; 651 Host Blocked | T1110 |

- **KB1** quét đủ 65535 cổng. WAN pfSense **thả rơi** gói ở cổng đóng (không trả RST), nên nmap phải chờ timeout từng cổng — có thể **10–20 phút**. **Để chạy xong**, đừng ngắt.
- **KB3**: tính là *phát hiện* nếu có cảnh báo quét; ghi thêm "**không quy được nguồn thật**" — giới hạn đã biết của NIDS với decoy.
- **KB5**: nếu chỉ có 400 mà không có cảnh báo nào → ghi mức "chặn nhưng không cảnh báo".
- Muốn thêm kịch bản (ví dụ dùng chứng chỉ thiết bị **đã thu hồi**, wstunnel tới đích lạ): chỉ thêm khi đã xác nhận có rule Wazuh tương ứng (runbook Device CA mục 9) — nếu không, chúng rơi vào mức "chặn nhưng không cảnh báo".

---

## 4. Quy trình cho MỖI kịch bản

```
[Wazuh]  T0=$(date +%Y-%m-%dT%H:%M:%S); echo "KBn T0=$T0"     # gio dia phuong +0700
[Kali ]  date; <lenh kich ban>; date                          # ghi gio bat dau / ket thuc
[Kali ]  cho kich ban CHAY XONG
[      ] cho them 2 phut  (Snort -> syslog -> Wazuh, Nginx log -> agent co do tre)
[Wazuh]  sudo ./m3-q.sh "$T0" <IP-KALI> kbn | tee kbn.txt
[Nginx]  sudo iptables -S | grep <IP-KALI>   # bi chan? cho 300 s truoc KB ke tiep
```

Ví dụ KB1:

```bash
# Wazuh
T0=$(date +%Y-%m-%dT%H:%M:%S); echo "KB1 T0=$T0"
# Kali
date; sudo nmap -sS -p- -T4 -A 192.168.1.50 -oN kb1.nmap; date
# ... cho 2 phut ...
# Wazuh
sudo ./m3-q.sh "$T0" 192.168.1.23 kb1 | tee kb1.txt
```

Đọc kết quả `m3-q.sh`:
- **Phần A** có rule trong tập kỳ vọng → **phát hiện**.
- **Phần B**: dùng cho KB6 (cảnh báo Authelia không mang IP).
- **Phần C**: nhiễu Internet — bỏ qua, nhưng nó cho thấy vì sao phải lọc theo IP.
- **Phần D**: các kỹ thuật ATT&CK của kịch bản này.

---

## 5. Tổng hợp

| KB | T0 | Rule thực tế (id × số lần) | ATT&CK | Kết quả |
|---|---|---|---|---|
| 1 | | | | Phát hiện / Chặn-không-cảnh-báo / Không |
| 2 | | | | |
| 3 | | | | (+ "không quy được nguồn") |
| 4 | | | | |
| 5 | | | | |
| 6 | | | | |

- `T` = số kịch bản đã chạy (6).
- `D` = số dòng "Phát hiện".
- `K` = số kỹ thuật **khác nhau** trong phần D của **các kịch bản phát hiện được** (gộp các file `kbN.txt`, không quét toàn `alerts.json`):

```bash
cat kb*.txt | awk '/== D\./{f=1;next} /^Bang chung/{f=0} f && /^T[0-9]/' | sort -u
```

**Bằng chứng giữ lại** (`do-luong-<ngày>/m3/`): `kbN.nmap` / `kb4.json` trên Kali, `kbN.txt` và `m3-kbN-*.raw.json` trên Wazuh, kèm IP Kali và giờ bắt đầu/kết thúc mỗi kịch bản.

**Trung thực khi viết CV:** con số là `D/T` trên **bộ kịch bản này, từ attacker trong LAN**. Nếu phỏng vấn hỏi, nói rõ đó là kiểm thử nội bộ có kiểm soát, không phải số liệu tấn công thật từ Internet.

---

## Phụ lục — `m3-q.sh`

Mã nguồn: [`../../scripts/measurement/m3-q.sh`](../../scripts/measurement/m3-q.sh). Đã chạy thử trên dữ liệu mẫu (cảnh báo Snort, Nginx, Authelia, nhiễu Dshield): phân loại đúng A/B/C, cảnh báo trước `T0` bị loại.

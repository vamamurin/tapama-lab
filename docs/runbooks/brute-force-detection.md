# Chuỗi phát hiện & phản ứng brute-force Authelia (khôi phục 30/11/2026)

> **Phiên bản:** 1.1 — 30/11/2026 · **Trạng thái:** đã kiểm chứng trên hệ thống thật — chặn hoạt động (time-to-block median 10.65 s @ ~1.8 req/s, 12 lần đo).
> **Bối cảnh:** sau khi thay Raspberry Pi Authelia (Pi cũ hỏng), chuỗi phát hiện–phản ứng brute-force đứt. Tài liệu này ghi lại chuỗi đã khôi phục để lần thay phần cứng sau không mất.
> **Liên quan:** [`../01-ban-giao-he-thong.md`](../01-ban-giao-he-thong.md) (2.1 Authelia trên Pi; 5.3 `limit_req`); [`../do-luong/do-luong.md`](../do-luong/do-luong.md) (M4); [`../do-luong/do-luong-m3.md`](../do-luong/do-luong-m3.md).

---

## 1. Phòng thủ brute-force có BA lớp

| Lớp | Thành phần | Cơ chế | Nhìn thấy ở đâu |
|---|---|---|---|
| 1. Rate-limit cổng vào | Nginx `limit_req zone=authlimit` trên `/api/firstfactor` (`rate=5r/m, burst=5`) | Quá ngưỡng → **429** ngay tại Nginx, phần lớn request không tới Authelia | access log 429 |
| 2. Regulation ứng dụng | Authelia fail2ban nội bộ | Sai nhiều lần → ghìm user/IP (nhịp ~12 s) | log Authelia, rule 100101/100102 |
| 3. Chặn mạng tự động | Wazuh rule 100120/100121 → active-response `firewall-drop` | ≥10 request 4xx tới `/api/firstfactor` từ một IP trong 30 s → DROP IP tại Nginx 300 s | rule 100121, 651 Host Blocked, iptables Nginx |

Lớp 3 là lớp từng mất khi thay Pi. Lớp 1 và 2 vẫn chạy độc lập.

```mermaid
sequenceDiagram
    participant A as Attacker
    participant N as Nginx (10.0.10.12)
    participant P as Authelia (Pi)
    participant W as Wazuh manager
    A->>N: POST /api/firstfactor (x N)
    N-->>A: 401 / 429 (limit_req)
    N->>P: (request lọt qua rate-limit)
    N->>W: access log 4xx (agent)
    W->>W: 100120 x10 trong 30s → 100121 (L10, T1110)
    W->>N: active-response firewall-drop (timeout 300s)
    N-->>A: DROP (000)
```

---

## 2. Điều kiện tiên quyết — agent trên Pi Authelia

Pi (10.0.10.10) chạy Authelia trong Docker, **phải có Wazuh agent** đọc log Authelia, nếu không rule 100101/100102 không bao giờ chạy.

- Docker gửi log Authelia qua **syslog tag `authelia`** → rsyslog trên Pi ghi ra `/var/log/authelia.log` → agent đọc. (compose: `logging.driver: syslog`, `tag: authelia`; rsyslog: `/etc/rsyslog.d/10-authelia.conf` lọc `programname == 'authelia'`.)
- Agent Pi tên `authelia-pi`, `wazuh-agent=4.14.9-1` (trùng manager), `apt-mark hold`.
- Kiểm: `wazuh-logtest` với một dòng "Unsuccessful 1FA authentication attempt" phải ra rule **100101**.

> ⚠️ Khi thay phần cứng Pi lần sau: cài lại agent + đường syslog này **trước** khi coi là xong.

---

## 3. Vì sao chặn đi qua Nginx, không qua Authelia

- Rule **100102** ("Authelia is regulated", L10) **chưa bao giờ bắn** trên hệ thống hiện tại (`grep -c '"id":"100102"'` = 0): Authelia 4.39 đổi câu chữ log, và Nginx 429 ghìm request trước khi Authelia regulate đủ.
- Kể cả nếu 100102 bắn, nó phát từ agent **Pi** → `firewall-drop` chạy trên Pi, mà Pi chỉ thấy kết nối từ Nginx, không thấy IP tấn công → **vô dụng**.
- Cú chặn hiệu quả phải phát từ agent **Nginx** (nơi thấy IP thật qua `$remote_addr`, và nơi DROP có tác dụng). Đó là lý do dùng access log Nginx làm nguồn.

---

## 4. Rule (trên Wazuh manager, `local_rules.xml`)

Web decoder dựng sẵn (`web-accesslog`) **đã tự trích** `srcip`, `id` (status), `url` — **không cần decoder tay**. Chỉ cần hai rule, theo đúng mẫu rule 100030 có sẵn (`if_sid 31101` + `url`). Bản đầy đủ: [`../../configs/wazuh/local_rules.xml`](../../configs/wazuh/local_rules.xml).

```xml
<group name="authelia,attack,">
  <!-- Dem moi request 4xx (401 that bai / 429 rate-limit) toi endpoint dang nhap -->
  <rule id="100120" level="5">
    <if_sid>31101</if_sid>              <!-- 31101 bat ca 40x lan 42x; KHONG dung 31100 (se bi 31101 thang) -->
    <url>/api/firstfactor</url>
    <description>Authelia login: HTTP $(id) tu $(srcip)</description>
    <group>authentication_failed,</group>
  </rule>

  <!-- >=10 cai tren tu CUNG mot IP trong 30s = brute-force -> L10 -->
  <rule id="100121" level="10" frequency="10" timeframe="30">
    <if_matched_sid>100120</if_matched_sid>
    <same_source_ip />
    <description>Authelia: Brute-force tu $(srcip) - kich hoat chan tu dong</description>
    <mitre><id>T1110</id></mitre>
    <group>brute_force,authentication_failures,</group>
  </rule>
</group>
```

**Bẫy đã gặp:** để `if_sid 31100` thì 100120 thành anh em với 31101 và **không thắng** — phải là `if_sid 31101` (con của nó). logtest là cách kiểm chắc: dán dòng 429 một lần phải ra 100120; dán 10 lần phải ra 100121.

Active-response dùng lại khối có sẵn trong `ossec.conf` (`firewall-drop`, `location local`, `level 10`, `timeout 300`). Vì 100121 phát từ agent Nginx nên `local` = chạy trên Nginx = chặn đúng chỗ. Không cần `defined-agent`.

Yêu cầu: agent Nginx phải đọc `/var/log/nginx/auth.access.log` (kiểm `grep location /var/ossec/etc/ossec.conf` trên Nginx).

---

## 5. Kết quả đo (M4)

12 lần chặn thành công ngày 30/11/2026: **median 10.65 s** (min 9.91 s, max 12.68 s, mean 10.89 s) ở tốc độ 1.4–2.4 req/s. Bằng chứng đầy đủ: [`../do-luong/do-luong.md`](../do-luong/do-luong.md) mục M4.

Con số phụ thuộc tốc độ tấn công (bị lớp 1 ghìm). Luôn nêu kèm rate.

> ⚠️ **Bẫy khi đo nhiều lần — `timeout` của active-response.** Khi một IP bị chặn với `timeout 300`, Wazuh giữ IP đó trong danh sách "đang có phản ứng" **suốt 300 s** và **không chạy lại `firewall-drop`** cho cùng IP trong thời gian đó. Xóa tay dòng iptables **không** xóa trạng thái nội bộ này. Vì vậy hai lần đo cách nhau **< 300 s sẽ không chặn lại** (dù iptables đã sạch) — `ttb.sh` chạy mãi.
> **Cách đo median nhanh:** hạ `<timeout>` của active-response xuống **60** tạm thời, `systemctl restart wazuh-manager`, chạy mỗi **~75 s** (block tự hết → cả iptables lẫn trạng thái Wazuh tự xóa, không cần `iptables -D` tay). `timeout` không ảnh hưởng con số (ttb.sh đo lúc chặn *bắt đầu*). **Đo xong trả `<timeout>` về 300** và restart manager.

---

## 6. Kiểm nhanh khi nghi chuỗi đứt

```bash
# Pi: agent song, Authelia log chay
systemctl is-active wazuh-agent; tail -1 /var/log/authelia.log
# Wazuh: rule con, va 100101 fire duoc
sudo /var/ossec/bin/wazuh-logtest   # dan 1 dong "Unsuccessful 1FA" -> 100101
# Nginx: agent doc auth.access.log
sudo grep -n auth.access /var/ossec/etc/ossec.conf
# Live: ttb.sh tu Kali -> "BI CHAN sau X s" + iptables -S | grep <IP>
```

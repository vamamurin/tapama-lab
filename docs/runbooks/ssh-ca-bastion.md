# Runbook — Giai đoạn 2: SSH qua terminal (SSH CA + Authelia OIDC + đường hầm mTLS)

> **Phiên bản:** 1.2 — 09/11/2026 · **Trạng thái (cập nhật 04/12/2026):** đã triển khai. SSH qua bastion chạy từ 29/10/2026; các máy dùng thường xuyên đã đưa vào SSH CA, các máy còn lại đưa dần theo mục 8 (quy trình rút gọn: [`client-laptop.md`](client-laptop.md) mục 4.11). **Mục 12 (auditd) chưa thực hiện.**
> **Thay cho:** kế hoạch Teleport ở mục 7, Giai đoạn 2 của tài liệu bàn giao bản 2.2 (lý do ở mục 0.2).
> **Liên quan:** [`../01-ban-giao-he-thong.md`](../01-ban-giao-he-thong.md) bản 2.2 và bổ sung bản 2.3 [`../02-ban-giao-bo-sung-v2.3.md`](../02-ban-giao-bo-sung-v2.3.md) (mục 3, 4.3, 4.4, 4.8, 5, 6.20, 7); [`device-ca-mtls.md`](device-ca-mtls.md) (Device CA, `mtls-device.conf`, CRL, thu hồi thiết bị).
> **Quy ước:** giống runbook Device CA — **⚠️ Cần kiểm** là điểm chưa xác minh được trên hệ thống thật; chạy lệnh kiểm tương ứng trước khi tin. Danh sách đầy đủ ở Phụ lục B.
> **Ký hiệu:** `<user>` là username Authelia của người dùng (ví dụ `vamamurin`); `<cn>` là CN chứng chỉ thiết bị (hiện là `vamamurin`); `<PREFIX>` là chuỗi bí mật của đường hầm (mục 4.3).

| Phiên bản | Ngày | Nội dung chính |
|---|---|---|
| 1.0 | 19/10/2026 | Bản đầu: SSH CA trên VM 104, tái dùng VM 103 làm bastion |
| 1.1 | 26–27/10/2026 | **Xóa VM 103 cũ (chưa từng cài Teleport) và dựng mới** cùng VMID/IP; kiểm `pve-firewall` là điều kiện tiên quyết (sự cố 6.20 bản 2.3); **chặn chiều ra (`policy_out: DROP`)** cho VM 103 và VM 104 — bastion chỉ mở được kết nối tới đúng các máy đích; bỏ rule cũ của Teleport ngay từ đầu; hạ tài nguyên (512 MB mỗi VM); `allow-ksm 0` cho VM 104; kiểm thử S16–S17 |
| 1.2 | 09/11/2026 | Mục 7.1: cách bật ssh-agent chuẩn của team (systemd user + biến `SSH_AUTH_SOCK`); mục 7.4: tùy chọn `./ssh-login -f`; mục 11.6: đổi prefix đường hầm; ví dụ tên người dùng đổi thành `vamamurin` |

---

## 0. Kiến trúc và quyết định thiết kế

### 0.1 Luồng

```
 Laptop admin (Internet)
  (1) ssh-login : đường hầm tạm tới SSH CA -> step ssh login -> Authelia (mật khẩu + TOTP)
                  -> SSH CA ký chứng chỉ SSH 8h, principal theo nhóm Authelia -> nạp vào ssh-agent
  (2) ssh <máy> : ProxyCommand = wstunnel + chứng chỉ thiết bị (<cn>.crt/.key đang dùng)
        │ wss://ssh.tapama.cloud:443/<PREFIX>/...
        ▼
 pfSense NAT 443 ─► Nginx 10.0.10.12     mtls-device.conf + ssl_verify_client on
                                         thiếu / sai / bị thu hồi -> 400, dừng tại đây
        │ WebSocket (Proxmox FW: chỉ 10.0.10.12 -> 10.0.10.20:8022)
        ▼
 VM 103 ssh-gw-01 10.0.10.20   wstunnel server: chỉ tới 127.0.0.1:22 và 10.0.10.22:9002
                               sshd bastion: chỉ nhận chứng chỉ SSH; jump-infra / jump-tenant
        │ ProxyJump, giới hạn bằng PermitOpen + Proxmox FW chiều ra — kết nối luôn xuất phát từ 10.0.10.20
        ▼
 VLAN 10: VM 100/101/102/104 · VLAN 40: VM 401 · VLAN 30: VM 1001/1002/1005/1006
 sshd đích: TrustedUserCAKeys + AuthorizedPrincipalsFile; AuthorizedKeysFile none (trừ break-glass)

 VM 104 ssh-ca-01 10.0.10.22:9002   step-ca-ssh: SSH CA, provisioner OIDC -> Authelia
```

Ba trụ BeyondCorp được kiểm ở đúng chỗ, giống mặt phẳng web:

| Trụ | Kiểm ở đâu | Khi nào |
|---|---|---|
| Thiết bị | Nginx (mTLS + CRL, cùng snippet với site quản trị) | Mỗi lần mở đường hầm — kể cả đường hầm tới SSH CA để xin chứng chỉ |
| Người dùng | Authelia (2FA) → SSH CA | Mỗi lần cấp chứng chỉ (tối đa 8 giờ một lần) |
| Ủy quyền | Principal theo nhóm (bastion + máy đích), `PermitOpen`, firewall | Mỗi kết nối SSH |

### 0.2 Quyết định

| Quyết định | Lựa chọn | Lý do |
|---|---|---|
| Credential | Chứng chỉ SSH ngắn hạn do step-ca ký, cấp sau Authelia 2FA qua OIDC | Một nguồn danh tính; bỏ `authorized_keys`; cùng công cụ step-ca đang vận hành |
| Đường vào | SSH bọc trong WebSocket qua Nginx 443, bắt buộc mTLS thiết bị | Giữ "cổng vào duy nhất 443"; dùng lại Device CA + CRL; đúng cách bài *BeyondCorp: The Access Proxy* đưa SSH qua access proxy |
| Không dùng Teleport | — | Bản Community chỉ SSO qua GitHub (silo danh tính thứ hai), không có Device Trust, proxy giải mã phiên; ghi hình phiên không cần |
| Nơi đặt SSH CA | VM mới 104 `ssh-ca-01` (10.0.10.22) | Khóa này ký được quyền vào mọi máy — không gom vào VM 102 |
| Cổng SSH | **Xóa VM 103 cũ, dựng mới** cùng VMID 103 và IP 10.0.10.20, tên `ssh-gw-01` | Bastion là cửa vào nhạy cảm nhất: dựng sạch từ template thay vì kế thừa một VM dựng cho việc khác (và đã chạy một thời gian khi `pve-firewall` tắt). Giữ VMID/IP để rule DNS pfSense, quy ước VMID 1xx và tài liệu không phải đổi |
| Firewall hai chiều cho VM 103 và VM 104 | `policy_out: DROP` + danh sách đích được phép | Lớp chặn thứ hai, độc lập với cấu hình phần mềm: dù `PermitOpen` hay `--restrict-to` cấu hình sai, bastion vẫn không mở được kết nối tới máy nào ngoài danh sách. Cùng mẫu với VM 1010 |
| Tài nguyên | VM 103 và VM 104: 1 vCPU / 512 MB / 10 GB | sshd, wstunnel và step-ca đều nhẹ; trả RAM cho host đang chạy lab PnetLab |
| Thời hạn chứng chỉ SSH | 8 giờ (tối thiểu 5 phút — để kiểm thử) | Một lần đăng nhập cho một ngày làm việc |
| Phân quyền | Nhóm Authelia → principal `<vai-trò>` (bastion) và `<vai-trò>:<user>` (máy đích) | Phân quyền một chỗ; tài khoản cá nhân trên máy đích để auditd truy vết theo người |
| Ràng buộc nguồn | Critical option `source-address=127.0.0.1/32,10.0.10.20/32` | Chứng chỉ bị lấy cắp không dùng được ngoài bastion |
| Danh tính máy chủ | Ghim `known_hosts` (so vân tay qua console) | Chứng chỉ host để sau (mục 14) |

### 0.3 Mô hình principal

| Nhóm Authelia | Principal trong chứng chỉ | Bastion nhận ở tài khoản | Máy đích nhận ở tài khoản |
|---|---|---|---|
| `ssh-infra` | `infra`, `infra:<user>` | `jump-infra` → VLAN 10, 40 | `<user>` trên VM 100, 101, 102, 103, 104, 401 |
| `ssh-tenant` | `tenant`, `tenant:<user>` | `jump-tenant` → VLAN 30 | `<user>` trên VM 1001, 1002, 1005, 1006 |

Rút một người khỏi nhóm trong Authelia thì chứng chỉ kế tiếp không còn principal đó, và họ bị từ chối ở cả bastion lẫn máy đích dù tài khoản Linux vẫn còn.

`ssh-tenant` dành cho **admin của lab** vào các VM khách mà chính admin đang dùng. Khách thuê thật không có tài khoản trong Authelia của nhà cung cấp (nguyên tắc tách mặt phẳng, mục 5.1 tài liệu bàn giao); đường SSH cho khách là một nhánh riêng, ngoài phạm vi runbook này.

### 0.4 Các bẫy — đọc trước khi làm

1. **Authelia ≥ 4.39 không đưa `email`, `groups`, `preferred_username` vào ID token** nếu không khai `claims_policies` (mục 2.2). step-ca chỉ đọc ID token: thiếu `groups` thì chứng chỉ không có principal và mọi đăng nhập bị từ chối — an toàn nhưng khó chẩn đoán.
2. **Không khai trường `admins`** trong provisioner OIDC. Trường này nhận cả email lẫn **tên nhóm**; ai khớp được tự chọn principal, tức tự cấp quyền vào mọi tài khoản, và ký được cả chứng chỉ host.
3. **Khối `Match` của sshd đặt ở cuối `/etc/ssh/sshd_config`**, không đặt trong `sshd_config.d/`. Các file trong đó được `Include` ở đầu file chính; đặt `Match` ở cuối file chính là cách chắc chắn khối đó không lan sang các dòng phía sau. Mọi thiết lập toàn cục mới thì đặt trong `sshd_config.d/10-*.conf` — sshd lấy giá trị **đầu tiên** gặp, nên file `10-` thắng cả `50-cloud-init.conf` lẫn phần sau của file chính.
4. **`PermitOpen` so khớp đúng chuỗi đích mà client gửi**, không phân giải tên. `HostName` trong `~/.ssh/config` và `PermitOpen` phải cùng dùng IP.
5. **Không tắt `AuthorizedKeysFile` trước khi có ngoại lệ cho `10.0.10.11`.** SSH bằng khóa tĩnh từ host Proxmox là đường break-glass vào VM 100/102/103/104 cho tới khi `qm terminal` dùng được (mục 4.4 tài liệu bàn giao).
6. **`RevokedKeys` trỏ tới file không tồn tại thì sshd từ chối mọi khóa.** Tạo KRL rỗng trước khi bật (mục 4.2).
7. **step-ca-ssh cần đọc được cấu hình OIDC của Authelia lúc khởi động** (provisioner OIDC tải `configurationEndpoint` và JWKS ngay khi khởi tạo — đã đối chiếu mã nguồn step-ca). Authelia hoặc Nginx chưa lên thì dịch vụ không chạy; unit ở mục 3.5 thử lại mỗi 30 giây, không giới hạn số lần.
8. **Trụ "Thiết bị" của đường SSH dựa vào Proxmox Firewall.** Ngày 21/10 phát hiện `pve-firewall` từng không chạy (bản 2.3, mục 6.20) — khi đó không rule `<vmid>.fw` nào có hiệu lực. Firewall tắt **không** có nghĩa ai cũng SSH vào được: vẫn phải có chứng chỉ SSH, và chứng chỉ chỉ được cấp sau Authelia 2FA. Cái mất đi là: một máy trong VLAN 10 đã bị chiếm, biết prefix, tới thẳng cổng 8022 là bỏ qua được mTLS thiết bị; và sshd/wstunnel lộ phần xử lý trước xác thực cho máy đó. Kiểm dịch vụ ở mục 1.2 trước khi làm, và chạy lại S8, S16, S17 sau mỗi lần khởi động lại host.

---

## 1. Kiểm tra tiền đề

### 1.1 Trên Proxmox (10.0.10.11)

```bash
qm snapshot 100 pre-sshvhost
qm config 102 | grep -E '^net0'                      # bridge + tag lam mau cho VM 103 moi va VM 104
qm config 103 | grep -E '^(name|net0|ipconfig0)'     # VM 103 cu: xac nhan dung may truoc khi xoa (muc 4.1)
ls /etc/pve/firewall/ | grep -E '^10[34]\.fw' || true # file firewall cu cua 103 (neu co)
```

VM 103 cũ chưa từng cài Teleport, không giữ dữ liệu gì — không cần snapshot hay backup trước khi xóa.

### 1.2 Proxmox Firewall phải đang chạy

```bash
pve-firewall status                                  # Status: enabled/running
systemctl is-enabled pve-firewall                    # enabled  (tu chay khi host khoi dong lai)
grep -E '^enable' /etc/pve/firewall/cluster.fw       # enable: 1
qm config 102 | grep -E '^net0' | grep -o 'firewall=1'   # NIC co bat firewall
```

Rồi thử một rule đang có, từ phía bị chặn — từ VM 101 (Guacamole):

```bash
nc -zv -w 3 10.0.10.21 9000      # TIMEOUT (VM 102 chi nhan 9000 tu Nginx)
```

`succeeded` nghĩa là firewall không thực thi: **dừng lại**, xử lý theo mục 6.20 bản 2.3 trước khi làm tiếp. Toàn bộ runbook dựa vào lớp này (bẫy #8).

### 1.3 Authelia (Raspberry Pi)

Đang chạy `authelia/authelia:latest` = **4.39.20**. Ghim phiên bản trước: cú pháp OIDC đã đổi giữa 4.38 và 4.39, một lần `docker pull` không để ý có thể làm hỏng luồng này.

```bash
docker inspect authelia --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}'
#  in ra duong dan -> chay bang docker compose: sua image trong file compose thanh authelia/authelia:4.39.20
#  rong            -> chay bang docker run: khi tao lai container thi dung tag 4.39.20

sudo cp -a /opt/authelia/config /opt/authelia/config.bak-$(date +%F)   # duong lui cho muc 2
sudo grep -nE '^\s+path:' /opt/authelia/config/configuration.yml      # vi tri users_database (khoi file:, dong 14-16)
```

### 1.4 Laptop admin

```bash
trust list | grep -i "Tapama Root CA"    # Tapama Root phai nam trong kho he thong - wstunnel va step-cli dung kho nay
echo "$SSH_AUTH_SOCK"                     # can ssh-agent dang chay
ls ~/.tapama-device/                      # <cn>.crt, <cn>.key (runbook Device CA 5.7)
```

Chưa có Tapama Root trong kho: `sudo trust anchor --store tapama_root_ca.crt`.

### 1.5 Guacamole vào VM khách bằng gì

Mở cấu hình kết nối SSH của từng VM khách trong Guacamole: mật khẩu hay private key. Kết quả quyết định khối `Match Address 10.0.10.13` ở mục 10.2. ⚠️ Cần kiểm.

### 1.6 Giá trị cần chọn trước

| Giá trị | Cách lấy | Ghi chú |
|---|---|---|
| `<user>` | username trong `users_database.yml` | Phải là tên Linux hợp lệ: chữ thường, số, `-`, `_` |
| Email Authelia | trường `email` của user | `step ssh login` cần |
| `<PREFIX>` | sinh ở mục 4.3 | Bí mật; nằm trên VM 103, Nginx, laptop |

---

## 2. Authelia: bật OIDC provider và client cho SSH CA

Chạy trên Raspberry Pi. Authelia hỏng = không ai đăng nhập được site quản trị, nên **luôn `validate-config` trước khi restart** và giữ bản backup ở 1.3.

### 2.1 Sinh bí mật

```bash
sudo install -d -m 700 /opt/authelia/config/secrets/oidc

# HMAC secret (64 ky tu)
docker exec authelia authelia crypto rand --length 64 --charset alphanumeric

# Khoa ky ID token (RSA 2048)
docker exec authelia authelia crypto pair rsa generate --bits 2048 --directory /config/secrets/oidc
sudo ls -l /opt/authelia/config/secrets/oidc

# Client secret: in ra "Random Password" (ban ro -> step-ca, muc 3.4) va "Digest" (-> Authelia, muc 2.2)
docker exec authelia authelia crypto hash generate pbkdf2 --variant sha512 --random --random.length 72 --random.charset rfc3986
```

- Lưu "Random Password" vào trình quản lý mật khẩu. Theo thiết kế của Smallstep, client secret của provisioner OIDC không thực sự bí mật (CA trả nó qua `/provisioners`); ở đây SSH CA chỉ với tới được qua đường hầm mTLS nên nó vẫn không ra Internet.
- ⚠️ Cần kiểm: tên tệp khóa do `crypto pair rsa generate` sinh. Mục 2.2 giả định `private.pem`.

### 2.2 Thêm `identity_providers` vào `configuration.yml`

Thêm vào cuối file, ngang cấp với `access_control:`:

```yaml
identity_providers:
  oidc:
    hmac_secret: '<chuoi 64 ky tu o 2.1>'
    jwks:
      - algorithm: 'RS256'
        use: 'sig'
        key: |
          <noi dung private.pem, moi dong thut le 10 khoang trang>
    claims_policies:
      ssh_ca:
        id_token: ['email', 'email_verified', 'preferred_username', 'groups']
    clients:
      - client_id: 'step-ca-ssh'
        client_name: 'Tapama SSH CA'
        client_secret: '<Digest o 2.1, bat dau bang $pbkdf2-sha512$>'
        public: false
        authorization_policy: 'two_factor'
        consent_mode: 'explicit'
        require_pkce: true
        pkce_challenge_method: 'S256'
        redirect_uris:
          - 'http://127.0.0.1:10000'
        scopes: ['openid', 'email', 'profile', 'groups']
        response_types: ['code']
        grant_types: ['authorization_code']
        token_endpoint_auth_method: 'client_secret_post'
        claims_policy: 'ssh_ca'
```

Lấy khối khóa đã thụt lề sẵn để dán dưới `key: |`:

```bash
sudo sed 's/^/          /' /opt/authelia/config/secrets/oidc/private.pem
```

Ghi chú:

- **`redirect_uris`**: Authelia so khớp chính xác từng ký tự. Provisioner khai `listenAddress: 127.0.0.1:10000` (mục 3.4), nên step CLI gửi đúng `http://127.0.0.1:10000` — không có `/` cuối (đã đối chiếu mã nguồn step CLI). Nếu Authelia vẫn báo `redirect_uri` không khớp, lấy giá trị thật trong `docker logs authelia` rồi sửa cho trùng — cùng bài học "trùng từng ký tự" với `idpURL` của Device CA.
- **`token_endpoint_auth_method: client_secret_post`**: step CLI gửi `client_id` và `client_secret` trong thân request đổi mã, kèm PKCE `S256` (đã đối chiếu mã nguồn). Authelia mặc định chờ `client_secret_basic` cho client bí mật, nên phải khai dòng này.
- **`claims_policy`**: bắt buộc trên 4.39 (bẫy #1). `preferred_username` là username Authelia — template ở mục 3.3 dùng nó làm tên tài khoản Linux.
- **`consent_mode: explicit`**: mỗi lần cấp có màn hình xác nhận. Không thay được MFA, nhưng là một lần xác nhận có người đang ngồi trước máy.
- Muốn giữ khóa ngoài `configuration.yml`: dùng bộ lọc template (`key: {{ secret "/config/secrets/oidc/private.pem" | mindent 10 "|" | msquote }}`). Cách này cần thêm biến môi trường `X_AUTHELIA_CONFIG_FILTERS=template` cho container.

### 2.3 Gán nhóm

Trong `users_database.yml` (đường dẫn ở 1.3), thêm nhóm cho từng người:

```yaml
users:
  vamamurin:
    # ... giu nguyen cac truong hien co
    groups:
      - 'ssh-infra'
      - 'ssh-tenant'
```

### 2.4 Kiểm và áp dụng

```bash
docker exec authelia authelia validate-config --config /config/configuration.yml
docker restart authelia && sleep 5 && docker logs --since 1m authelia 2>&1 | tail -n 20
```

Từ Nginx hoặc laptop:

```bash
curl -s https://auth.tapama.cloud/.well-known/openid-configuration \
  | python3 -m json.tool | grep -E '"(issuer|jwks_uri|token_endpoint)"'
# issuer phai la: https://auth.tapama.cloud
```

Đăng nhập thử pfsense/proxmox/wazuh: phải như cũ — OIDC không đụng tới luồng `auth_request`.

**Lùi:** chép lại `config.bak-<ngày>` vào `/opt/authelia/config`, `docker restart authelia`.

---

## 3. VM 104 `ssh-ca-01`: SSH CA

### 3.1 Tạo VM (trên Proxmox)

```bash
qm clone 9000 104 --name ssh-ca-01 --full
qm set 104 --memory 512 --cores 1 --onboot 1 --allow-ksm 0
qm resize 104 scsi0 10G
BR=vmbr0      # sua theo net0 cua VM 102 (muc 1.1)
qm set 104 --net0 virtio,bridge=$BR,tag=10,firewall=1
qm set 104 --ciuser sysadmin --ipconfig0 ip=10.0.10.22/24,gw=10.0.10.1 \
  --nameserver 10.0.10.1 --searchdomain tapama.cloud --sshkeys /root/.ssh/id_ed25519.pub
```

- `--allow-ksm 0`: VM giữ khóa ký quyền SSH vào mọi máy, không cho gộp trang nhớ với VM khác — cùng lý do với VM 102 (chống side-channel KSM khi host chạy lab PnetLab).
- 512 MB đủ cho Debian + step-ca + Wazuh agent. Thiếu thì nâng lên 1024.

`/etc/pve/firewall/104.fw` — tạo **trước** khi khởi động VM:

```
[OPTIONS]
enable: 1
policy_in: DROP
policy_out: DROP

[RULES]
IN ACCEPT -source 10.0.10.20 -p tcp -dport 9002 # ssh-gw (duong ham) -> SSH CA - NO DELETE
IN ACCEPT -source 10.0.10.20 -p tcp -dport 22 # ssh-gw -> sshd (quan tri qua bastion)
IN ACCEPT -source 10.0.10.11 -p tcp -dport 22 # break-glass tu host Proxmox
OUT ACCEPT -dest 10.0.10.12 -p tcp -dport 443 # OIDC discovery + JWKS cua Authelia (qua Nginx) - NO DELETE
OUT ACCEPT -dest 10.0.10.1 -p udp -dport 53 # DNS pfSense
OUT ACCEPT -dest 10.0.10.1 -p tcp -dport 53 # DNS pfSense
OUT ACCEPT -dest 10.0.20.10 -p tcp -dport 1514:1515 # Wazuh agent
OUT DROP -dest 10.0.0.0/8 # moi dich noi bo khac
OUT DROP -dest 172.16.0.0/12
OUT DROP -dest 192.168.0.0/16
OUT ACCEPT -p tcp -dport 80 # apt
OUT ACCEPT -p tcp -dport 443 # apt (Debian, Smallstep, Wazuh)
OUT ACCEPT -p udp -dport 123 # NTP
```

- Rule đọc từ trên xuống, dừng ở dòng khớp đầu tiên: các đích nội bộ được phép phải nằm **trên** ba dòng `OUT DROP`. Phản hồi của kết nối đi vào (SSH, cổng 9002) không cần rule `OUT` — firewall có trạng thái.
- Kết quả: VM 104 bị chiếm cũng không tự mở được kết nối tới máy nào trong hệ thống, ngoài Nginx:443, DNS và Wazuh. Cùng mẫu với `1010.fw` (bản 2.3, mục 4.4).

```bash
qm start 104
```

Trên pfSense: rule DNS `10.0.10.22 → (self):53` (nguyên tắc DNS theo từng host, mục 4.3 tài liệu bàn giao; bảng ở mục 6).

Trong VM: làm chuẩn cấu hình VM mới (mục 3.4 tài liệu bàn giao: cập nhật gói, `qemu-guest-agent`, múi giờ, `timedatectl` phải `synchronized: yes`, Wazuh agent), thêm `unattended-upgrades` và `netcat-openbsd`. Cài `step-cli` và `step-ca` từ repo APT của Smallstep **giống VM 102** (chép file nguồn APT và khóa ký từ VM 102). Rồi cho VM tin Tapama Root — step-ca cần nó để đọc cấu hình OIDC qua `https://auth.tapama.cloud`:

```bash
sudo apt install -y unattended-upgrades netcat-openbsd     # unattended-upgrades: mac dinh chi tu cai ban va bao mat
sudo cp tapama_root_ca.crt /usr/local/share/ca-certificates/tapama-root-ca.crt
sudo update-ca-certificates
getent hosts auth.tapama.cloud                                      # 10.0.10.12 (Host Override)
curl -s -o /dev/null -w '%{http_code}\n' https://auth.tapama.cloud/.well-known/openid-configuration   # 200
nc -zv -w 3 10.0.10.21 9000                                         # TIMEOUT - chieu ra bi chan (S17)
```

`apt` hoặc `curl` treo: thiếu rule `OUT` tương ứng trong `104.fw`, hoặc thiếu rule DNS trên pfSense.

### 3.2 Khởi tạo instance

```bash
sudo useradd --system --home /etc/step-ca-ssh --shell /bin/false step
sudo install -d -o step -g step -m 700 /etc/step-ca-ssh
sudo -u step sh -c 'umask 077; cat > /etc/step-ca-ssh/password.txt'   # mat khau khoa CA (go roi Ctrl-D)
sudo -u step sh -c 'umask 077; cat > /tmp/prov-pass.txt'              # mat khau provisioner JWK tam (se xoa)

sudo -u step STEPPATH=/etc/step-ca-ssh step ca init \
  --deployment-type standalone --ssh \
  --name "Tapama SSH CA" \
  --dns 10.0.10.22 --dns 127.0.0.1 \
  --address :9002 \
  --provisioner init-tam \
  --password-file /etc/step-ca-ssh/password.txt \
  --provisioner-password-file /tmp/prov-pass.txt
sudo shred -u /tmp/prov-pass.txt
```

- **Luôn kèm `STEPPATH`** (bài học 6.11 tài liệu bàn giao).
- `--ssh` sinh `secrets/ssh_user_ca_key`, `secrets/ssh_host_ca_key` (mã hóa bằng `password.txt`), hai khóa công khai trong `certs/` và provisioner `sshpop`.
- `127.0.0.1` trong `--dns`: laptop gọi CA qua cổng cục bộ của đường hầm (mục 7) nên chứng chỉ TLS của CA phải hợp lệ cho địa chỉ này.
- Root X.509 của instance chỉ dùng cho TLS của chính nó; không ai khác tin root này. Chép `secrets/root_ca_key` ra USB mã hóa cùng hai root kia, rồi `sudo shred -u /etc/step-ca-ssh/secrets/root_ca_key`.

### 3.3 Template chứng chỉ SSH

`/etc/step-ca-ssh/templates/ssh-user.tpl`:

```
{{- /* Nhom Authelia -> principal. Chi nhan cac nhom liet ke duoi day. */ -}}
{{- $u := .Token.preferred_username -}}
{{- $g := .Token.groups -}}
{{- if kindIs "string" $g -}}{{- $g = splitList " " $g -}}{{- end -}}
{{- $p := list -}}
{{- range $g -}}
  {{- if eq (toString .) "ssh-infra" -}}
    {{- $p = append $p "infra" -}}
    {{- $p = append $p (printf "infra:%s" $u) -}}
  {{- end -}}
  {{- if eq (toString .) "ssh-tenant" -}}
    {{- $p = append $p "tenant" -}}
    {{- $p = append $p (printf "tenant:%s" $u) -}}
  {{- end -}}
{{- end -}}
{{- if or (not $u) (not $p) -}}
  {{- fail "Token khong co preferred_username hoac khong thuoc nhom SSH nao" -}}
{{- end -}}
{
  "type": {{ toJson .Type }},
  "keyId": {{ toJson .KeyID }},
  "principals": {{ toJson ($p | uniq) }},
  "extensions": {
    "permit-pty": "",
    "permit-port-forwarding": ""
  },
  "criticalOptions": {
    "source-address": "127.0.0.1/32,10.0.10.20/32"
  }
}
```

```bash
sudo install -d -o step -g step /etc/step-ca-ssh/templates
# tao file tren, roi:
sudo chown step:step /etc/step-ca-ssh/templates/ssh-user.tpl
```

- Principal **chỉ** sinh từ nhóm; principal mặc định suy từ email bị bỏ, để email không vô tình trùng tên một tài khoản Linux.
- `keyId` = email Authelia: dòng log của sshd ghi `ID <email>`, nối được người với phiên (mục 12).
- `extensions`: chỉ PTY và chuyển tiếp cổng. ProxyJump cần `permit-port-forwarding`; bỏ agent forwarding, X11 và `~/.ssh/rc` ngay từ chứng chỉ.
- `source-address`: kết nối vào bastion đến từ `127.0.0.1` (wstunnel), kết nối vào máy đích đến từ `10.0.10.20`; mọi nơi khác bị từ chối.
- Hàm `fail` dừng việc cấp nếu thiếu username hoặc không có nhóm hợp lệ — lớp chặn thứ hai sau trường `groups` (mục 3.4).
- Logic template đã chạy thử với `text/template` của Go (Phụ lục C): hai nhóm, một nhóm, nhóm dạng chuỗi, nhóm lặp, thiếu nhóm, thiếu username. Trên CA thật vẫn kiểm lại bằng `ssh-keygen -L` ở mục 7.4.

### 3.4 Sửa `ca.json`

Sao lưu `/etc/step-ca-ssh/config/ca.json` thành `ca.json.bak`. Rồi trong `authority.provisioners`:

1. **Xóa** provisioner JWK `init-tam` — không để một cửa ký chứng chỉ SSH với principal tùy ý. Giữ `sshpop` (chỉ gia hạn chứng chỉ host; chưa cấp chứng chỉ host nào thì nó không làm gì).
2. **Thêm** provisioner OIDC:

```json
{
  "type": "OIDC",
  "name": "authelia",
  "clientID": "step-ca-ssh",
  "clientSecret": "<Random Password o muc 2.1>",
  "configurationEndpoint": "https://auth.tapama.cloud/.well-known/openid-configuration",
  "listenAddress": "127.0.0.1:10000",
  "scopes": ["openid", "email", "profile", "groups"],
  "groups": ["ssh-infra", "ssh-tenant"],
  "claims": {
    "enableSSHCA": true,
    "minUserSSHCertDuration": "5m",
    "maxUserSSHCertDuration": "8h",
    "defaultUserSSHCertDuration": "8h"
  },
  "options": {
    "ssh": { "templateFile": "/etc/step-ca-ssh/templates/ssh-user.tpl" }
  }
}
```

```bash
sudo -u step jq . /etc/step-ca-ssh/config/ca.json >/dev/null && echo "JSON OK"
```

- `groups`: chỉ người thuộc một trong các nhóm này mới được cấp — lớp chặn thứ nhất. Claim `groups` phải là mảng JSON (Authelia gửi đúng dạng này).
- **Không** có trường `admins` (bẫy #2).
- Tên trường đã đối chiếu mã nguồn step-ca bản 10/2026. Bản đang cài cũ hơn nhiều thì đối chiếu lại tài liệu Smallstep, như đã làm với khối `crl` của Device CA.
- step-ca **không** tự chặn chứng chỉ không có principal khi dùng template riêng — đó là lý do template có `fail` (mục 3.3).

### 3.5 Service systemd

`/etc/systemd/system/step-ca-ssh.service`:

```ini
[Unit]
Description=step-ca SSH CA (Tapama)
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=0

[Service]
Type=simple
User=step
Group=step
Environment=STEPPATH=/etc/step-ca-ssh
WorkingDirectory=/etc/step-ca-ssh
ExecStart=/usr/bin/step-ca /etc/step-ca-ssh/config/ca.json --password-file /etc/step-ca-ssh/password.txt
Restart=on-failure
RestartSec=30
ProtectSystem=full
ReadWritePaths=/etc/step-ca-ssh
PrivateTmp=true
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload && sudo systemctl enable --now step-ca-ssh
sudo journalctl -u step-ca-ssh -n 30 --no-pager
```

`StartLimitIntervalSec=0` + `RestartSec=30`: nếu VM 104 khởi động trước Nginx hoặc Authelia, dịch vụ cứ thử lại cho tới khi đọc được cấu hình OIDC (bẫy #7).

### 3.6 Kiểm chứng

```bash
R=/etc/step-ca-ssh/certs/root_ca.crt
curl -s --cacert $R https://127.0.0.1:9002/health                         # {"status":"ok"}
curl -s --cacert $R https://127.0.0.1:9002/provisioners | python3 -m json.tool | grep -E '"(type|name)"'
#   chi con: OIDC / authelia va SSHPOP / sshpop
step certificate fingerprint $R                                            # ghi lai -> laptop (muc 7.3)
cat /etc/step-ca-ssh/certs/ssh_user_ca_key.pub                             # -> /etc/ssh/tapama_user_ca.pub (muc 4.2, 8.1)
```

**Backup** (mã hóa, ra ngoài VM, cùng đợt với `/etc/step-ca` và `/etc/step-ca-device`): toàn bộ `/etc/step-ca-ssh`. Mất `ssh_user_ca_key` thì phải đổi CA trên mọi máy.

---

## 4. VM 103 `ssh-gw-01`: bastion và đường hầm (dựng mới)

### 4.1 Xóa VM cũ, dựng VM mới

VM 103 cũ (`teleport-proxy-01`) chưa từng cài Teleport, không giữ dữ liệu — xóa thẳng. VM mới **giữ VMID 103 và IP 10.0.10.20**: rule DNS trên pfSense, quy ước VMID 1xx cho VLAN 10 và các tham chiếu trong tài liệu bàn giao vẫn đúng.

**Xóa** (trên Proxmox):

```bash
qm config 103 | grep -E '^(name|ipconfig0)'      # phai la teleport-proxy-01 / 10.0.10.20 - dung may roi moi xoa
qm stop 103
qm destroy 103 --purge                            # --purge: go ca khoi job backup / replication / HA neu co
rm -f /etc/pve/firewall/103.fw                    # rule cu (3080 cua Teleport); file moi viet lai ben duoi
ssh-keygen -R 10.0.10.20                          # khoa host cu trong known_hosts cua root tren host
```

Đã có Wazuh agent trên máy cũ thì gỡ ở Wazuh server, để agent mới không trùng tên/IP:

```bash
sudo /var/ossec/bin/manage_agents -l | grep -iE 'teleport|10\.0\.10\.20'   # tren 10.0.20.10
# sudo /var/ossec/bin/manage_agents -r <ID>
```

**Dọn rule cũ của Teleport ngay**, không đợi tới cắt chuyển: trong `/etc/pve/firewall/102.fw` xóa dòng `IN ACCEPT -source 10.0.10.20 -p tcp -dport 9000` (Teleport xin ACME). Bastion không cần chứng chỉ server; giữ dòng này thì một lỗi cấu hình trên bastion là chạm được Server CA. Trên pfSense, sửa mô tả rule `10.0.10.20 → (self):53` thành `ssh-gw → DNS` (giữ rule).

**Dựng** (trên Proxmox):

```bash
BR=vmbr0      # sua theo net0 cua VM 102 (muc 1.1)
qm clone 9000 103 --name ssh-gw-01 --full
qm set 103 --memory 512 --cores 1 --onboot 1
qm resize 103 scsi0 10G
qm set 103 --net0 virtio,bridge=$BR,tag=10,firewall=1
qm set 103 --ciuser sysadmin --ipconfig0 ip=10.0.10.20/24,gw=10.0.10.1 \
  --nameserver 10.0.10.1 --searchdomain tapama.cloud --sshkeys /root/.ssh/id_ed25519.pub
```

`/etc/pve/firewall/103.fw` — tạo **trước** khi khởi động VM:

```
[OPTIONS]
enable: 1
policy_in: DROP
policy_out: DROP

[RULES]
IN ACCEPT -source 10.0.10.12 -p tcp -dport 8022 # Nginx -> wstunnel (cong SSH) - NO DELETE
IN ACCEPT -source 10.0.10.11 -p tcp -dport 22 # break-glass tu host Proxmox
OUT ACCEPT -dest 10.0.10.22 -p tcp -dport 9002 # duong ham -> SSH CA - NO DELETE
OUT ACCEPT -dest 10.0.10.12,10.0.10.13,10.0.10.21,10.0.10.22,10.0.40.13 -p tcp -dport 22 # jump-infra - khop PermitOpen
OUT ACCEPT -dest 10.0.30.51,10.0.30.52,10.0.30.55,10.0.30.56 -p tcp -dport 22 # jump-tenant - khop PermitOpen
OUT ACCEPT -dest 10.0.10.1 -p udp -dport 53 # DNS pfSense
OUT ACCEPT -dest 10.0.10.1 -p tcp -dport 53 # DNS pfSense
OUT ACCEPT -dest 10.0.20.10 -p tcp -dport 1514:1515 # Wazuh agent
OUT DROP -dest 10.0.0.0/8 # moi dich noi bo khac
OUT DROP -dest 172.16.0.0/12
OUT DROP -dest 192.168.0.0/16
OUT ACCEPT -p tcp -dport 80 # apt
OUT ACCEPT -p tcp -dport 443 # apt, tai wstunnel
OUT ACCEPT -p udp -dport 123 # NTP
```

- Hai dòng `-dport 22` là **bản sao ở tầng mạng của `PermitOpen`** (mục 4.2): sửa một bên thì sửa cả bên kia. Đây là câu trả lời cho rủi ro "dùng bastion làm bàn đạp TCP": dù `PermitOpen` hay `--restrict-to` của wstunnel cấu hình sai, bastion vẫn không mở được kết nối tới máy nào ngoài danh sách — kể cả VM 1010 PnetLab (10.0.30.60), Authelia, host Proxmox hay Server CA.
- Kết nối từ wstunnel tới sshd của chính bastion đi qua `127.0.0.1`, không qua firewall của VM.
- Muốn chặt hơn nữa: thêm `|` ở đầu ba dòng cuối (Proxmox coi là rule bị tắt) ngoài lúc cập nhật gói. Đánh đổi: `unattended-upgrades` và NTP không chạy được trong thời gian đó.

```bash
qm start 103
```

Trong VM 103 (đăng nhập từ host Proxmox: `ssh sysadmin@10.0.10.20`):

```bash
hostname                                            # ssh-gw-01 (cloud-init lay tu ten VM)
sudo apt install -y qemu-guest-agent unattended-upgrades netcat-openbsd
sudo systemctl enable --now qemu-guest-agent
sudo timedatectl set-timezone Asia/Ho_Chi_Minh && timedatectl | grep synchronized   # yes
```

Cài Wazuh agent như mọi máy control plane (mục 3.4 tài liệu bàn giao).

### 4.2 sshd của bastion

```bash
sudo install -m 644 tapama_user_ca.pub /etc/ssh/tapama_user_ca.pub     # khoa cong khai tu muc 3.6
sudo ssh-keygen -k -f /etc/ssh/tapama_revoked.krl                       # KRL rong - phai co TRUOC khi bat (bay #6)
sudo install -d -m 755 /etc/ssh/auth_principals

sudo useradd --system --no-create-home --shell /usr/sbin/nologin jump-infra
sudo useradd --system --no-create-home --shell /usr/sbin/nologin jump-tenant
echo 'infra'  | sudo tee /etc/ssh/auth_principals/jump-infra
echo 'tenant' | sudo tee /etc/ssh/auth_principals/jump-tenant
```

Tài khoản cá nhân để quản trị chính VM 103 (principal `infra:<user>`): tạo như mục 8.1, bỏ bước file `10-tapama-ca.conf` vì bastion đã có cấu hình riêng dưới đây.

`/etc/ssh/sshd_config.d/10-tapama-gw.conf`:

```
# Bastion Tapama: chi nhan chung chi do SSH CA ky
TrustedUserCAKeys /etc/ssh/tapama_user_ca.pub
AuthorizedPrincipalsFile /etc/ssh/auth_principals/%u
AuthorizedKeysFile none
RevokedKeys /etc/ssh/tapama_revoked.krl
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
LogLevel VERBOSE
# Cat phien khong con client (mat mang, laptop ngu) sau khoang 3 phut
ClientAliveInterval 60
ClientAliveCountMax 3

# Mac dinh khong chuyen tiep gi; chi mo cho jump-* (cuoi sshd_config)
AllowTcpForwarding no
AllowAgentForwarding no
AllowStreamLocalForwarding no
X11Forwarding no
PermitTunnel no
GatewayPorts no
```

Thêm vào **cuối** `/etc/ssh/sshd_config` (bẫy #3):

```
# --- Tapama bastion: phai nam cuoi file ---
Match Address 10.0.10.11
    AuthorizedKeysFile .ssh/authorized_keys

Match User jump-infra
    AllowTcpForwarding local
    PermitOpen 10.0.10.12:22 10.0.10.13:22 10.0.10.21:22 10.0.10.22:22 10.0.40.13:22
    PermitTTY no
    ForceCommand /usr/sbin/nologin

Match User jump-tenant
    AllowTcpForwarding local
    PermitOpen 10.0.30.51:22 10.0.30.52:22 10.0.30.55:22 10.0.30.56:22
    PermitTTY no
    ForceCommand /usr/sbin/nologin
```

```bash
sudo sshd -t
sudo sshd -T -C user=jump-infra,addr=127.0.0.1,host=localhost \
  | grep -Ei '^(permitopen|allowtcpforwarding|forcecommand|authorizedkeysfile|permittty) '
sudo sshd -T -C user=sysadmin,addr=10.0.10.11,host=pve | grep -i '^authorizedkeysfile '   # .ssh/authorized_keys
sudo systemctl reload ssh
```

- `ForceCommand` + `PermitTTY no`: tài khoản `jump-*` không có shell; ProxyJump dùng kênh chuyển tiếp nên không bị ảnh hưởng.
- `Match Address 10.0.10.11`: SSH bằng khóa tĩnh từ host Proxmox vẫn vào được — đường break-glass, và Proxmox FW đã chỉ cho đúng nguồn đó vào cổng 22.
- Thử ngay từ host Proxmox: `ssh sysadmin@10.0.10.20` phải vào được. Không được thì sửa qua console trước khi đi tiếp.

### 4.3 wstunnel server

```bash
# Tai ban phat hanh linux amd64 tu https://github.com/erebe/wstunnel/releases (ghi lai so phien ban).
# Doi chieu sha256sum voi file checksum di kem ban phat hanh truoc khi cai - binary nay chay tren cua vao SSH. Roi:
sudo install -m 755 wstunnel /usr/local/bin/wstunnel
wstunnel --version

sudo useradd --system --no-create-home --shell /usr/sbin/nologin wstunnel
sudo install -d -m 750 -o root -g wstunnel /etc/wstunnel
echo "WSTUNNEL_RESTRICT_HTTP_UPGRADE_PATH_PREFIX=$(openssl rand -hex 16)" | sudo tee /etc/wstunnel/server.env >/dev/null
sudo chown root:wstunnel /etc/wstunnel/server.env && sudo chmod 640 /etc/wstunnel/server.env
sudo cat /etc/wstunnel/server.env      # phan sau dau '=' la <PREFIX>: chep sang Nginx (5.2) va laptop (7.2)
```

Prefix truyền qua biến môi trường mà wstunnel tự đọc, nên không lộ trong `ps` như khi đặt trên dòng lệnh.

`/etc/systemd/system/wstunnel.service`:

```ini
[Unit]
Description=wstunnel server - cong SSH Tapama (chi nhan tu Nginx)
After=network-online.target
Wants=network-online.target

[Service]
User=wstunnel
Group=wstunnel
EnvironmentFile=/etc/wstunnel/server.env
ExecStart=/usr/local/bin/wstunnel server ws://10.0.10.20:8022 \
    --restrict-to 127.0.0.1:22 \
    --restrict-to 10.0.10.22:9002
Restart=on-failure
RestartSec=5
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectKernelModules=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
CapabilityBoundingSet=
LockPersonality=yes
MemoryDenyWriteExecute=yes

[Install]
WantedBy=multi-user.target
```

```bash
sudo systemctl daemon-reload && sudo systemctl enable --now wstunnel
sudo journalctl -u wstunnel -n 20 --no-pager
ss -lntp | grep 8022                    # chi nghe 10.0.10.20:8022
```

- `--restrict-to` liệt kê **đúng hai đích**: sshd của chính bastion và SSH CA. Không có cờ này, wstunnel cho mở kết nối tới bất kỳ đâu VM 103 chạm được — với `policy_out` ở 4.1 vẫn còn cổng 22 của mọi máy đích và Internet cổng 80/443. Hai lớp chặn độc lập: cờ này (phần mềm) và `103.fw` (mạng). Khi có `--restrict-to`, wstunnel chỉ sinh luật cho đường hầm xuôi tới đúng các đích đó; reverse tunnel không còn luật nào cho phép.
- Prefix (biến `WSTUNNEL_RESTRICT_HTTP_UPGRADE_PATH_PREFIX`) là lớp thứ hai: sai đường dẫn bị từ chối. Nó **không thay** được firewall ở 4.4 — biết prefix và tới thẳng cổng 8022 là mở được đường hầm mà không cần chứng chỉ thiết bị (đã thử, Phụ lục C).
- Cờ và hành vi trên đã chạy thử với wstunnel **11.0.0** (Phụ lục C). Cài bản khác thì đối chiếu `wstunnel server --help` và chạy lại S9.

### 4.4 Kiểm Proxmox Firewall VM 103

`103.fw` đã có từ 4.1. Kiểm từ **phía bị chặn** — rule chỉ có giá trị khi đã thử bằng `nc` (bài học 6.20 bản 2.3):

```bash
# Chieu vao
nc -zv -w 3 10.0.10.20 8022     # tu Nginx: succeeded
nc -zv -w 3 10.0.10.20 8022     # tu host Proxmox va tu VM 101: TIMEOUT
nc -zv -w 3 10.0.10.20 22       # tu VM 101: TIMEOUT

# Chieu ra - chay trong VM 103
nc -zv -w 3 10.0.10.22 9002     # succeeded (sau khi step-ca-ssh chay, muc 3.5)
nc -zv -w 3 10.0.10.21 9000     # TIMEOUT - Server CA
nc -zv -w 3 10.0.10.10 9091     # TIMEOUT - Authelia
nc -zv -w 3 10.0.30.60 22       # TIMEOUT - PnetLab (khi dang bat)
```

Cổng 8022 mở được từ một máy khác Nginx nghĩa là một máy VLAN 10 bị chiếm có thể mở đường hầm mà không qua mTLS: trụ "Thiết bị" bị bỏ qua (người dùng vẫn cần chứng chỉ SSH cấp sau Authelia), và phần xử lý trước xác thực của wstunnel/sshd lộ cho máy đó. Dừng lại và sửa firewall trước khi đi tiếp. Nếu cả ba lệnh `TIMEOUT` mong đợi đều `succeeded`: kiểm lại `pve-firewall status` (mục 1.2).

---

## 5. Nginx: vhost `ssh.tapama.cloud`

### 5.1 DNS và chứng chỉ

- pfSense, Host Override: thêm `ssh` vào nhóm tên trỏ về `10.0.10.12` (cùng chỗ với `wazuh`, `portal`…).
- DNS công cộng: bản ghi A `ssh.tapama.cloud` → IP WAN.
- Cấp chứng chỉ server như các site khác:

```bash
getent hosts ssh.tapama.cloud        # 10.0.10.12
sudo certbot certonly --webroot -w /var/www/acme -d ssh.tapama.cloud \
  --server https://ca.tapama.cloud:9000/acme/acme/directory \
  --agree-tos -m admin@tapama.cloud --no-eff-email --non-interactive
```

### 5.2 `sites-available/ssh.conf`

Thay `<PREFIX>` bằng giá trị trong `/etc/wstunnel/server.env` ở 4.3.

```nginx
server {
    listen 443 ssl;
    server_name ssh.tapama.cloud;

    ssl_certificate     /etc/letsencrypt/live/ssh.tapama.cloud/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/ssh.tapama.cloud/privkey.pem;
    include snippets/ssl-params.conf;
    include snippets/security-headers.conf;

    # Thiet bi: bat buoc chung chi Device CA + CRL, cung snippet voi site quan tri
    include snippets/mtls-device.conf;
    ssl_verify_client on;

    access_log /var/log/nginx/ssh.access.log mtls;
    error_log  /var/log/nginx/ssh.error.log;

    # Chi duong dan bi mat moi toi wstunnel (WebSocket, phien dai)
    location /<PREFIX>/ {
        include snippets/proxy-params-stream.conf;
        proxy_pass http://10.0.10.20:8022;
    }

    location / { return 404; }
}
```

```bash
sudo ln -s /etc/nginx/sites-available/ssh.conf /etc/nginx/sites-enabled/ssh.conf
sudo nginx -t && sudo systemctl reload nginx
```

- `proxy-params-stream.conf` đã có `proxy_http_version 1.1`, `Upgrade` / `Connection $connection_upgrade`, timeout 3600 s và tắt buffering — đúng thứ WebSocket cần. Không khai lại các chỉ thị này trong `location` (lỗi `directive is duplicate`, mục 5.2 tài liệu bàn giao).
- `proxy_read_timeout 3600s` là thời gian **rảnh** giữa hai lần đọc, không phải giới hạn của phiên. Phiên đang dùng hoặc có ping không bao giờ chạm mốc đó; muốn cắt phiên đang mở phải restart (mục 11).

### 5.3 Kiểm

```bash
# Tren laptop
P='<PREFIX>'; CRT=~/.tapama-device/vamamurin.crt; KEY=~/.tapama-device/vamamurin.key
curl -s -o /dev/null -w "%{http_code}\n" "https://ssh.tapama.cloud/$P/"                         # 400 - khong co chung chi thiet bi
curl -s -o /dev/null -w "%{http_code}\n" --cert $CRT --key $KEY https://ssh.tapama.cloud/        # 404
curl -s -o /dev/null -w "%{http_code}\n" --cert $CRT --key $KEY "https://ssh.tapama.cloud/$P/"   # 400 do wstunnel tra

# Tren Nginx
sudo tail -n 3 /var/log/nginx/ssh.access.log                                                        # dev_verify="SUCCESS"
```

Lệnh thứ ba ra **400** là đúng: wstunnel đã nhận request và từ chối vì đó không phải yêu cầu WebSocket. Ra **502** nghĩa là Nginx không tới được wstunnel — kiểm rule ở 4.4 và `systemctl status wstunnel`. Khi đi qua đường hầm thật (mục 7), log ghi `"GET /<PREFIX>/events HTTP/1.1" 101 … dev_verify="SUCCESS" dev_serial=…`.

---

## 6. pfSense

| Interface | Proto | Nguồn | Đích | Mô tả |
|---|---|---|---|---|
| VLAN10 (`opt1`) | tcp/udp | 10.0.10.22 | (self):53 | ssh-ca → DNS |
| VLAN10 (`opt1`) | tcp | 10.0.10.20 | 10.0.40.13:22 | ssh-gw → MariaDB (SSH) |
| VLAN10 (`opt1`) | tcp | 10.0.10.20 | alias `TENANT_VMS`:22 | ssh-gw → VM khách (SSH) |

Alias `TENANT_VMS` = `10.0.30.51`, `10.0.30.52`, `10.0.30.55`, `10.0.30.56`.

- Chỉ **thêm** rule. Không sửa rule #7/#8 của Guacamole — đó là đường của khách thuê qua `portal`; siết ở mục 10.3 khi đã rõ VM nào còn dùng.
- VM 100/101/102/104 cùng VLAN 10 với bastion nên không đi qua pfSense; chỉ cần Proxmox FW (mục 8.2).
- Sau khi sửa: backup config pfSense, **bật mã hóa** khi backup (4.6 #11 tài liệu bàn giao).

---

## 7. Laptop admin (Arch)

### 7.1 Công cụ và ssh-agent

- `step-cli` (đã có).
- `wstunnel`: cùng phiên bản với server (AUR hoặc bản phát hành trên GitHub), đặt trong `PATH`.
- ssh-agent chạy theo cách chuẩn của team, dưới đây.

**ssh-agent — cách chuẩn của team (Arch, systemd của user).** Gói `openssh` có sẵn hai unit user `ssh-agent.socket` và `ssh-agent.service`. Bật một lần:

```bash
systemctl --user enable --now ssh-agent.socket
```

- Lúc đăng nhập, systemd mở sẵn socket `$XDG_RUNTIME_DIR/ssh-agent.socket` (`/run/user/<uid>/ssh-agent.socket`). Kết nối đầu tiên (`ssh`, `ssh-add`, `step`) làm systemd khởi động `ssh-agent.service` (`ssh-agent -D`). Cả phiên đăng nhập chỉ có **một** agent, mọi terminal dùng chung — `ssh-login` ở cửa sổ này thì `ssh` ở cửa sổ khác vẫn thấy chứng chỉ.
- **Không** thêm `eval $(ssh-agent)` vào file rc của shell: mỗi terminal sẽ có agent riêng, và unit có `ConditionEnvironment=!SSH_AGENT_PID` nên tự đứng ngoài khi thấy agent khác.
- Unit **không** đặt biến `SSH_AUTH_SOCK` — phải tự khai, một lần:

| Shell | Lệnh / nơi khai | Ghi chú |
|---|---|---|
| fish | `set -Ux SSH_AUTH_SOCK "$XDG_RUNTIME_DIR/ssh-agent.socket"` | Biến universal: fish lưu vào `~/.config/fish/fish_variables` (dòng `SETUVAR --export SSH_AUTH_SOCK:…`), **không** nằm trong `config.fish`. Xem lại bằng `set --show SSH_AUTH_SOCK` |
| bash / zsh | `export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/ssh-agent.socket"` trong `~/.bashrc` / `~/.zshrc` | |
| Tùy chọn, cho ứng dụng mở từ launcher (VS Code Remote-SSH…) | `~/.config/environment.d/ssh-agent.conf`: `SSH_AUTH_SOCK=${XDG_RUNTIME_DIR}/ssh-agent.socket` | Xem ghi chú `environment.d` bên dưới |

Kiểm:

```bash
echo "$SSH_AUTH_SOCK"                           # /run/user/<uid>/ssh-agent.socket
systemctl --user is-enabled ssh-agent.socket    # enabled
ssh-add -l                                      # truoc ssh-login: "The agent has no identities." - KHONG phai "Could not open a connection"
```

- `gpg-agent-ssh.socket` có thể cũng đang mở (gói `gnupg` bật sẵn). Không ảnh hưởng, vì `SSH_AUTH_SOCK` trỏ vào ssh-agent của OpenSSH. Không dùng khóa GPG cho SSH thì tắt cho khỏi nhầm: `systemctl --user disable --now gpg-agent-ssh.socket`.
- Các lệnh `set -gx SSH_AUTH_SOCK …` gõ tay chỉ sống trong cửa sổ fish đó. `sudo set …` không có tác dụng (`set` là lệnh dựng sẵn của fish).

**Ghi chú `environment.d`.** Mỗi file `~/.config/environment.d/*.conf` gồm các dòng `TÊN=giá trị` (không `export`, mở rộng được `${BIẾN}`). Trình quản lý systemd của user đọc chúng khi khởi động, nên biến có hiệu lực cho **phiên đăng nhập mới**, không cho tiến trình đang chạy. Biến tới được các dịch vụ do `systemd --user` chạy, và tới shell/desktop chỉ khi phiên lấy môi trường từ systemd (đa số display manager và desktop chạy qua systemd). Đăng nhập ở TTY rồi bật desktop từ shell thì shell **không** đọc file này — vì vậy với fish vẫn giữ `set -Ux`. Kiểm biến đã vào systemd: `systemctl --user show-environment | grep SSH_AUTH_SOCK`.

### 7.2 Tệp đường hầm

```bash
D=~/.tapama-device
umask 077
echo '<PREFIX>' > $D/ws-prefix
```

`~/.tapama-device/ws-proxy` (`chmod 700`):

```sh
#!/bin/sh
# ProxyCommand: duong ham WebSocket qua Nginx (mTLS thiet bi) toi sshd cua bastion.
# Dung thang .crt/.key thiet bi -> sau khi gia han thiet bi thi tu dung chung chi moi.
D="$HOME/.tapama-device"; CN="${TAPAMA_CN:-vamamurin}"     # TAPAMA_CN: thu bang thiet bi khac (S5)
WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX="$(cat "$D/ws-prefix")"
export WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX
exec wstunnel client --log-lvl=off \
  --tls-certificate "$D/$CN.crt" --tls-private-key "$D/$CN.key" \
  --tls-verify-certificate \
  -L stdio://127.0.0.1:22 \
  wss://ssh.tapama.cloud:443
```

- **Prefix là bắt buộc**: khi có `--tls-certificate` mà không đặt prefix, wstunnel lấy CN của chứng chỉ thiết bị làm đường dẫn, Nginx trả 404.
- `--tls-verify-certificate` là **bắt buộc**: mặc định wstunnel không kiểm chứng chỉ server.
- wstunnel kiểm chứng chỉ server bằng kho chứng chỉ của hệ điều hành, nên Tapama Root phải có trong kho (mục 1.4). Nếu shell có biến `SSL_CERT_FILE`, wstunnel **chỉ** tin file đó — bỏ biến này cho `ws-proxy` nếu gặp lỗi chứng chỉ.
- Khóa EC dạng SEC1 (`BEGIN EC PRIVATE KEY`, sinh bằng `openssl ecparam` như runbook Device CA) dùng được trực tiếp. Hai điểm trên đã chạy thử với wstunnel 11.0.0 (Phụ lục C).

### 7.3 Bootstrap SSH CA (một lần)

```bash
D=~/.tapama-device; CN=vamamurin
WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX="$(cat $D/ws-prefix)" \
wstunnel client --log-lvl=off \
  --tls-certificate $D/$CN.crt --tls-private-key $D/$CN.key --tls-verify-certificate \
  -L tcp://127.0.0.1:9002:10.0.10.22:9002 wss://ssh.tapama.cloud:443 &
sleep 1
step-cli ca bootstrap --ca-url https://127.0.0.1:9002 --fingerprint '<fingerprint o muc 3.6>' --context tapama-ssh
kill %1
```

Lệnh gia hạn chứng chỉ thiết bị đang dùng truyền `--ca-url` và `--root` tường minh, nên không bị context mới ảnh hưởng.

### 7.4 Lấy chứng chỉ SSH — `~/.tapama-device/ssh-login` (`chmod 700`)

```bash
#!/bin/bash
# Moi ngay mot lan: duong ham tam toi SSH CA -> Authelia (mat khau + TOTP) -> chung chi SSH 8h trong ssh-agent.
set -euo pipefail
STEP=${STEP:-step-cli}
D="$HOME/.tapama-device"; CN=vamamurin
EMAIL='<email-trong-authelia>'      # PHAI thay: dung lam comment cua khoa trong ssh-agent
FORCE=0; [ "${1:-}" = "-f" ] && FORCE=1   # ./ssh-login -f : bo chung chi cu, xin lai ngay

export WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX="$(cat "$D/ws-prefix")"   # nhu ws-proxy: prefix khong nam tren dong lenh
wstunnel client --log-lvl=off \
  --tls-certificate "$D/$CN.crt" --tls-private-key "$D/$CN.key" --tls-verify-certificate \
  -L tcp://127.0.0.1:9002:10.0.10.22:9002 \
  wss://ssh.tapama.cloud:443 &
WS=$!
trap 'kill "$WS" 2>/dev/null' EXIT
sleep 1

# Chi go chung chi do Tapama SSH CA ky; khoa SSH khac trong agent giu nguyen
[ "$FORCE" = 1 ] && { "$STEP" ssh logout --context tapama-ssh || true; }
"$STEP" ssh login "$EMAIL" --provisioner authelia --context tapama-ssh
ssh-add -l | grep -i cert
```

Trình duyệt mở trang Authelia → mật khẩu + TOTP → xác nhận → terminal báo đã nạp chứng chỉ. Kiểm nội dung:

```bash
ssh-add -L | grep cert-v01 | head -n 1 > /tmp/tapama-cert.pub && ssh-keygen -L -f /tmp/tapama-cert.pub
# Key ID: <email> ; Valid: ~8 gio ; Principals: infra, infra:<user> (+ tenant...)
# Critical Options: source-address 127.0.0.1/32,10.0.10.20/32 ; Extensions: permit-port-forwarding, permit-pty
```

Không thấy principal nào: thiếu `groups` hoặc `preferred_username` trong ID token (bẫy #1). Thiếu `source-address`: template chưa được dùng — kiểm `templateFile` ở 3.4 và log `step-ca-ssh`.

Chạy lại `ssh-login` khi chứng chỉ cũ còn hạn: `step` chỉ báo `already present in the SSH agent` và không cấp mới. Muốn cấp lại ngay (ví dụ sau khi đổi nhóm): `./ssh-login -f` — gỡ đúng các chứng chỉ do Tapama SSH CA ký khỏi agent (`step ssh logout`) rồi xin lại. Muốn Authelia hỏi lại mật khẩu + TOTP thay vì dùng phiên đang còn: mở `https://auth.tapama.cloud/logout` trước.

- Gỡ khỏi agent **không** thu hồi chứng chỉ cũ: nếu nó đã bị chép đi đâu thì vẫn dùng được tới khi hết hạn. Muốn vô hiệu thật: KRL (11.2).
- `EMAIL` để nguyên placeholder thì vẫn cấp được (step lấy email thật trong ID token làm Key ID) nhưng comment trong agent là `<email-trong-authelia>`; sửa cho đúng để `ssh-add -l` và `step ssh logout <email>` dễ đọc.

### 7.5 `~/.ssh/config`

```
# --- Tapama: cong SSH (bastion) ---
Host tapama-gw-infra tapama-gw-tenant ssh-gw-01
    HostName 127.0.0.1
    HostKeyAlias ssh-gw-01
    ProxyCommand ~/.tapama-device/ws-proxy
Host tapama-gw-infra
    User jump-infra
Host tapama-gw-tenant
    User jump-tenant
Host ssh-gw-01
    User <user>

# --- VLAN 10 / 40 (vai tro infra) ---
Host nginx-prod-01
    HostName 10.0.10.12
Host guacamole-01
    HostName 10.0.10.13
Host step-ca-01
    HostName 10.0.10.21
Host ssh-ca-01
    HostName 10.0.10.22
Host mariadb-tenant-01
    HostName 10.0.40.13
Host nginx-prod-01 guacamole-01 step-ca-01 ssh-ca-01 mariadb-tenant-01
    ProxyJump tapama-gw-infra
    User <user>

# --- VLAN 30 (vai tro tenant) ---
Host ela
    HostName 10.0.30.51
Host flux
    HostName 10.0.30.52
Host cms
    HostName 10.0.30.55
Host overleaf
    HostName 10.0.30.56
Host ela flux cms overleaf
    ProxyJump tapama-gw-tenant
    User <user>

# --- Chung cho moi may Tapama ---
Host tapama-gw-* ssh-gw-01 nginx-prod-01 guacamole-01 step-ca-01 ssh-ca-01 mariadb-tenant-01 ela flux cms overleaf
    ForwardAgent no
    UserKnownHostsFile ~/.ssh/known_hosts.tapama
    StrictHostKeyChecking ask
```

- `HostName` là IP để khớp `PermitOpen` (bẫy #4).
- ProxyJump giữ mã hóa đầu-cuối tới máy đích: bastion chỉ chuyển byte đã mã hóa và không bao giờ cầm agent của người dùng. **Không** dùng `ForwardAgent`.
- Dùng hằng ngày: `~/.tapama-device/ssh-login` một lần, rồi `ssh nginx-prod-01`, `scp`, `sftp`, VS Code Remote-SSH… như bình thường.

### 7.6 Ghim khóa host

Lần kết nối đầu tới mỗi máy, ssh in vân tay khóa host. So với vân tay đọc trên console của chính máy đó (noVNC của Proxmox, hoặc SSH từ host Proxmox với VM 100/102/103/104):

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

Chỉ chấp nhận khi trùng. `~/.ssh/known_hosts.tapama` là dữ liệu công khai — chia sẻ cho cả nhóm để mỗi người không phải so lại. Sau khi đủ máy, đổi `StrictHostKeyChecking` thành `yes`.

---

## 8. Đưa máy đích vào

Thứ tự: **101 → 401 → 1001/1002/1005/1006 → 104 → 100 → 102**. Nginx (đang chở chính đường hầm) và VM 102 làm cuối. Ở bước này **chưa** tắt khóa tĩnh — đường cũ vẫn chạy song song cho tới mục 10.

### 8.1 Trên mỗi máy (qua đường quản trị hiện có)

```bash
sudo install -m 644 tapama_user_ca.pub /etc/ssh/tapama_user_ca.pub
sudo install -d -m 755 /etc/ssh/auth_principals

ROLE=infra          # infra: VLAN 10/40 ; tenant: VLAN 30
U=vamamurin         # <- username Authelia cua nguoi dung
sudo groupadd -f tapama-$ROLE
id "$U" >/dev/null 2>&1 || sudo useradd -m -s /bin/bash "$U"
sudo usermod -aG tapama-$ROLE "$U"
echo "$ROLE:$U" | sudo tee /etc/ssh/auth_principals/$U
echo "%tapama-$ROLE ALL=(ALL:ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/90-tapama-$ROLE >/dev/null
sudo chmod 440 /etc/sudoers.d/90-tapama-$ROLE && sudo visudo -cf /etc/sudoers.d/90-tapama-$ROLE
```

- Mỗi người một tài khoản và một file principal; auditd (mục 12) nhờ đó ghi đúng người.
- Tài khoản không có mật khẩu vẫn đăng nhập bằng chứng chỉ được (Debian để `UsePAM yes`).
- `sudo` không hỏi mật khẩu: lớp xác thực mạnh nằm ở bước cấp chứng chỉ (thiết bị + 2FA); tài khoản không có mật khẩu nào để hỏi.

`/etc/ssh/sshd_config.d/10-tapama-ca.conf`:

```
TrustedUserCAKeys /etc/ssh/tapama_user_ca.pub
AuthorizedPrincipalsFile /etc/ssh/auth_principals/%u
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
AllowAgentForwarding no
X11Forwarding no
LogLevel VERBOSE
```

VM khách: **bỏ dòng `PasswordAuthentication no`** nếu Guacamole đăng nhập bằng mật khẩu (mục 1.5) — xử lý gọn ở mục 10.2.

```bash
sudo sshd -t && sudo systemctl reload ssh
```

### 8.2 Firewall theo từng máy

| Máy | Vai trò | Proxmox FW — thêm | pfSense |
|---|---|---|---|
| VM 101 guacamole (10.0.10.13) | infra | `IN ACCEPT -source 10.0.10.20 -p tcp -dport 22` | — |
| VM 401 mariadb (10.0.40.13) | infra | như trên | rule ở mục 6 |
| VM 1001, 1002, 1005, 1006 | tenant | như trên; **giữ** rule `10.0.10.13` của Guacamole | alias `TENANT_VMS` (mục 6) |
| VM 104 ssh-ca (10.0.10.22) | infra | đã có (3.1) | — |
| VM 100 nginx (10.0.10.12) | infra | như trên; **sửa** rule 22 thiếu nguồn thành `-source 10.0.10.11` | — |
| VM 102 step-ca (10.0.10.21) | infra | như trên | — |
| VM 103 ssh-gw | infra | — (cục bộ) | — |

Rule 22 thiếu `-source` trên VM 100 là điểm "Cần xác nhận" mở từ bản 2.1 của tài liệu bàn giao; mục này đóng nó.

### 8.3 Kiểm từng máy

```bash
ssh nginx-prod-01 'id; sudo -n true && echo sudo-ok'       # tu laptop, lan luot tung may
sudo journalctl -u ssh --since "-10min" | grep -E 'Accepted publickey .*CERT'   # tren may dich
# ... Accepted publickey for <user> from 10.0.10.20 port N ssh2: ECDSA-CERT SHA256:... ID <email> (serial N) CA ...
```

Dòng log mang `ID <email>` và `serial`: đó là cách biết ai vào, bằng chứng chỉ nào (mục 11, 12).

---

## 9. Kiểm thử chấp nhận (ghi kết quả vào báo cáo)

| # | Tình huống | Cách làm | Kỳ vọng |
|---|---|---|---|
| S1 | Không có chứng chỉ thiết bị | `curl -s -o /dev/null -w '%{http_code}\n' https://ssh.tapama.cloud/<PREFIX>/` | `400` |
| S2 | Có thiết bị, chưa lấy chứng chỉ SSH | `ssh-add -D; ssh nginx-prod-01` | `Permission denied (publickey)` tại bastion |
| S3 | Thiết bị + chứng chỉ nhóm `ssh-infra` | `ssh-login`, rồi `ssh nginx-prod-01` | Vào được; `ssh-keygen -L` khớp mục 7.4 |
| S4 | Chứng chỉ hết hạn | `ssh-add -D` (còn chứng chỉ 8 giờ trong agent thì `step` không cấp mới), mở đường hầm như `ssh-login`, chạy `step-cli ssh login <email> --provisioner authelia --context tapama-ssh --not-after 5m`; chờ 6 phút, mở kết nối mới | Bị từ chối |
| S5 | Thiết bị bị thu hồi | Cấp một chứng chỉ thiết bị phụ `<cn-phu>` (runbook Device CA), mở phiên bằng nó: `TAPAMA_CN=<cn-phu> ssh nginx-prod-01`; thu hồi (runbook Device CA mục 8), chạy `refresh-device-crl.sh` | Đường hầm mới bằng `<cn-phu>`: `400`. Phiên đang mở vẫn sống cho tới `systemctl restart wstunnel` |
| S6 | Sai vai trò | Đổi nhóm của user thành chỉ `ssh-tenant` trong `users_database.yml`, `docker restart authelia`, đăng xuất Authelia; `ssh-add -D`, `ssh-login`, rồi `ssh nginx-prod-01` | Bastion từ chối `jump-infra` (thiếu principal `infra`) |
| S7 | Đích ngoài `PermitOpen` | `ssh -J tapama-gw-tenant <user>@10.0.10.12` | Client báo `stdio forwarding failed`; log bastion: `… connect to host 10.0.10.12 port 22, but the request was denied` |
| S8 | Đi vòng Nginx | Từ host Proxmox: `curl -m 5 http://10.0.10.20:8022/` | Timeout |
| S9 | wstunnel: đích lạ, reverse, SOCKS | `wstunnel client` với cờ như `ws-proxy` nhưng thay `-L stdio://…` bằng: (a) `-L tcp://127.0.0.1:19000:10.0.10.21:9000` rồi `curl -k https://127.0.0.1:19000/health`; (b) `-R tcp://0.0.0.0:2222:127.0.0.1:22`; (c) `-L socks5://127.0.0.1:1080` rồi `curl -k --socks5 127.0.0.1:1080 https://10.0.10.21:9000/health` | Cả ba thất bại; `journalctl -u wstunnel` trên VM 103 ghi `Rejecting connection with not allowed destination` |
| S10 | Chứng chỉ SSH dùng ngoài bastion | Mở đường hầm như `ssh-login`, cấp chứng chỉ thử ra file: `step-cli ssh certificate <email> /tmp/t --provisioner authelia --context tapama-ssh --not-after 5m --no-password --insecure --no-agent`; chép `/tmp/t*` sang host Proxmox; `ssh -i /tmp/t <user>@10.0.10.12` | Bị từ chối; log VM 100: `Authentication tried for <user> with valid certificate but not from a permitted source address`. Xóa `/tmp/t*` ở cả hai nơi |
| S11 | Rút khỏi nhóm | Bỏ mọi nhóm `ssh-*` của user (đổi nhóm như S6); `ssh-add -D`, `ssh-login` | step-ca từ chối cấp; log `step-ca-ssh`: `invalid group` |
| S12 | KRL | Đưa serial của chứng chỉ đang dùng vào KRL (11.2) | Bastion từ chối kết nối mới |
| S13 | Khóa tĩnh sau cắt chuyển | Sinh khóa tạm, thêm vào `authorized_keys` của mình trên VM 101, `ssh -o IdentitiesOnly=yes -i <khoa-tam> guacamole-01` | Bị từ chối (sau mục 10); xóa khóa tạm |
| S14 | Break-glass sau cắt chuyển | Từ host Proxmox: `ssh sysadmin@10.0.10.12` bằng khóa hiện có | Vào được |
| S15 | Mặt phẳng web không đổi | pfsense, proxmox (cả noVNC), wazuh, portal (một phiên Guacamole) | Như trước |
| S16 | Bastion làm bàn đạp | Trong VM 103: `nc -zv -w 3 10.0.10.21 9000`; `nc -zv -w 3 10.0.10.10 9091`; `nc -zv -w 3 10.0.10.11 8006` | Cả ba `TIMEOUT` (`103.fw` chiều ra) |
| S17 | SSH CA ra mạng | Trong VM 104: `nc -zv -w 3 10.0.10.21 9000`; `nc -zv -w 3 10.0.10.20 22` | `TIMEOUT`; `curl` tới `https://auth.tapama.cloud/.well-known/openid-configuration` vẫn `200` |

S6 và S11 đổi nhóm của user: xong thì trả lại như mục 2.3, restart Authelia, `ssh-add -D` và `ssh-login` lại.

---

## 10. Cắt chuyển

Chỉ làm khi S1–S12, S16, S17 đạt. Mỗi máy: mở sẵn console, `sshd -t` trước khi reload, rồi chạy S13 và S14.

### 10.1 VLAN 10 / 40 — VM 100, 101, 102, 104, 401

Thêm vào `/etc/ssh/sshd_config.d/10-tapama-ca.conf`:

```
AuthorizedKeysFile none
```

Trên VM 100, 102, 104 — nơi host Proxmox có rule SSH — thêm vào **cuối** `/etc/ssh/sshd_config`:

```
# --- Tapama break-glass: phai nam cuoi file ---
Match Address 10.0.10.11
    AuthorizedKeysFile .ssh/authorized_keys
```

VM 101 và 401 không có rule SSH từ host, nên không cần khối này; break-glass của hai máy là console.

```bash
sudo sshd -t
sudo sshd -T -C user=vamamurin,addr=10.0.10.20,host=x | grep -i '^authorizedkeysfile '  # none   (tai khoan ca nhan)
sudo sshd -T -C user=sysadmin,addr=10.0.10.11,host=x | grep -i '^authorizedkeysfile '   # .ssh/authorized_keys (VM 100/102/104)
sudo systemctl reload ssh
```

### 10.2 VM khách — 1001, 1002, 1005, 1006

`10-tapama-ca.conf`: thêm `AuthorizedKeysFile none`; thêm lại `PasswordAuthentication no` nếu đã bỏ ở 8.1. Cuối `/etc/ssh/sshd_config` — giữ đúng cách Guacamole đang đăng nhập (mục 1.5):

```
# --- Duong cua khach thue qua Guacamole: phai nam cuoi file ---
Match Address 10.0.10.13
    AuthorizedKeysFile .ssh/authorized_keys
    # PasswordAuthentication yes     # chi bat neu Guacamole dang nhap bang mat khau
```

Kiểm thêm: mở một phiên SSH qua `portal` (Guacamole) tới từng VM khách — phải như cũ.

### 10.3 Dọn rule và thành phần cũ

| Nơi | Bỏ | Lý do |
|---|---|---|
| pfSense rule #7 (Guacamole → DMZ:22) | Không xóa; siết về đúng VM khách còn dùng Guacamole SSH | Đường của khách thuê qua `portal` |

Rule cũ của Teleport (`103.fw` cổng 3080, `102.fw` nguồn 10.0.10.20 cổng 9000) đã bỏ ở mục 4.1. Giữ rule pfSense `10.0.10.20 → (self):53` (DNS của VM 103, mô tả `ssh-gw → DNS`).

---

## 11. Thu hồi và sự cố

### 11.1 Mất thiết bị

1. Thu hồi chứng chỉ thiết bị và làm mới CRL: runbook Device CA mục 8.
2. Cắt đường hầm SSH đang mở — chỉ ảnh hưởng SSH, không đá văng phiên web của người khác:

```bash
sudo systemctl restart wstunnel        # VM 103
```

   Cần cắt cả phiên web (Guacamole, noVNC) thì làm thêm `systemctl restart nginx` như runbook Device CA.
3. Đổi mật khẩu + TOTP Authelia của người giữ máy; đưa serial chứng chỉ SSH đang nằm trong agent của máy đó vào KRL (11.2).

### 11.2 Thu hồi người dùng hoặc một chứng chỉ SSH

Chứng chỉ SSH không có CRL; dựa vào hạn 8 giờ và KRL. Mọi đường SSH đều đi qua bastion và chứng chỉ mang `source-address`, nên **KRL đặt ở bastion là đủ**.

1. Authelia: bỏ nhóm `ssh-*` hoặc khóa tài khoản → không cấp được chứng chỉ mới.
2. KRL trên VM 103 — giữ file spec làm nguồn, dựng lại KRL từ nó mỗi lần:

```bash
# Lay serial tu log: journalctl -u ssh | grep "ID <email>"
echo "serial: <N>"   | sudo tee -a /etc/ssh/tapama_revoked.spec     # mot chung chi
# echo "id: <email>" | sudo tee -a /etc/ssh/tapama_revoked.spec     # moi chung chi mang key ID nay, cho toi khi go dong nay
sudo ssh-keygen -k -s /etc/ssh/tapama_user_ca.pub -f /etc/ssh/tapama_revoked.krl /etc/ssh/tapama_revoked.spec
sudo ssh-keygen -Q -f /etc/ssh/tapama_revoked.krl /tmp/tapama-cert.pub     # kiem: REVOKED (file chep tu laptop, muc 7.4)
```

   sshd đọc lại KRL ở mỗi lần xác thực; không cần reload.
3. Cắt phiên đang mở: tìm PID trong `journalctl -u ssh | grep "ID <email>"` rồi `kill` tiến trình sshd đó, hoặc `systemctl restart wstunnel` (cắt mọi phiên SSH).

### 11.3 Lộ khóa SSH CA

Chứng chỉ ký thẳng bằng khóa bị lộ **không** đi qua template, nên không mang `source-address`. Lớp mạng (máy đích chỉ nhận cổng 22 từ `10.0.10.20` và `10.0.10.11`) vẫn giới hạn nơi chúng dùng được, nhưng không thay được việc thay khóa.

1. Ngay lập tức: đưa khóa công khai của CA vào KRL ở bastion — sshd kiểm cả khóa CA đã ký chứng chỉ, nên mọi chứng chỉ của CA đó bị chặn tại bastion:

```bash
echo "key: $(cat /etc/ssh/tapama_user_ca.pub)" | sudo tee -a /etc/ssh/tapama_revoked.spec
sudo ssh-keygen -k -s /etc/ssh/tapama_user_ca.pub -f /etc/ssh/tapama_revoked.krl /etc/ssh/tapama_revoked.spec
```

2. Dựng lại SSH CA với khóa mới (mục 3.2–3.6), thay `/etc/ssh/tapama_user_ca.pub` trên bastion và mọi máy đích qua break-glass. Trong lúc đó chỉ còn đường break-glass.
3. Xoay `hmac_secret` và client secret ở Authelia nếu VM 104 bị chiếm toàn bộ.

### 11.4 Authelia hoặc SSH CA ngừng

Chứng chỉ đang có vẫn dùng tới khi hết hạn (≤ 8 giờ). Sau đó dùng break-glass: console host Proxmox; SSH bằng khóa tĩnh từ `10.0.10.11` vào VM 100/102/103/104 — giống mặt phẳng web khi Authelia hỏng.

### 11.5 Gỡ toàn bộ

- Máy đích: xóa `10-tapama-ca.conf` và khối `Match` cuối file, `sshd -t`, reload; bỏ rule Proxmox FW `-source 10.0.10.20 -dport 22` (8.2).
- Nginx: xóa symlink `sites-enabled/ssh.conf`, reload.
- VM 103: `qm stop 103` (không có trạng thái cũ để lùi về — VM trước đó chưa chạy dịch vụ nào). Giữ đĩa nếu gỡ vì sự cố, để điều tra.
- VM 104: `qm shutdown 104` — giữ đĩa nếu gỡ vì sự cố, để điều tra.
- pfSense: tắt các rule ở mục 6.
- Authelia: xóa khối `identity_providers` (hoặc chép lại bản backup), restart.

### 11.6 Đổi prefix đường hầm (`<PREFIX>`)

Prefix đặt một lần ở 4.3 và **không tự đổi**. Nó là lớp lọc phụ, không phải lớp xác thực: lớp chặn thật là chứng chỉ thiết bị (mTLS + CRL) và chứng chỉ SSH (Authelia). Prefix cũng không thật sự bí mật — nằm trên laptop của mọi thành viên và trong log Nginx (`GET /<PREFIX>/events` ở `ssh.access.log`, đẩy sang Wazuh).

**Khi nào đổi:** mất hoặc nghi nhiễm mã độc một laptop (làm cùng 11.1); một thành viên rời team; log Nginx/Wazuh lọt ra ngoài; định kỳ nếu muốn (mỗi quý).

**Cách đổi** — đường hầm đứt vài giây, phiên SSH đang mở bị cắt:

```bash
NEW=$(openssl rand -hex 16)          # sinh o mot may, chuyen qua trinh quan ly mat khau cua team - khong qua chat

# VM 103
echo "WSTUNNEL_RESTRICT_HTTP_UPGRADE_PATH_PREFIX=$NEW" | sudo tee /etc/wstunnel/server.env >/dev/null
sudo chown root:wstunnel /etc/wstunnel/server.env && sudo chmod 640 /etc/wstunnel/server.env
sudo systemctl restart wstunnel

# VM 100: sua "location /<PREFIX-cu>/" thanh "location /<NEW>/" trong sites-available/ssh.conf
sudo nginx -t && sudo systemctl reload nginx

# Moi laptop
umask 077; echo "$NEW" > ~/.tapama-device/ws-prefix
```

Kiểm: S1 (không chứng chỉ thiết bị → `400`), S3 (`ssh-login` rồi `ssh nginx-prod-01` vào được); log Nginx có `GET /<NEW>/events … 101`. Laptop còn prefix cũ nhận `404` từ Nginx. Làm VM 103 và VM 100 liền nhau: lệch nhau thì mọi đường hầm hỏng cho tới khi xong bước còn lại.

---

## 12. Đưa vào Wazuh

| Nguồn | Máy | Trả lời câu hỏi |
|---|---|---|
| `/var/log/nginx/ssh.access.log` (format `mtls`) | VM 100 | Thiết bị nào (serial, CN) mở đường hầm, lúc nào, từ IP nào |
| `journalctl -u wstunnel` | VM 103 | Đường hầm tới đích nào; yêu cầu nào bị từ chối |
| `journalctl -u ssh` (`LogLevel VERBOSE`) | VM 103 + máy đích | `Accepted publickey for <tài khoản> … ID <email> (serial N)` |
| `journalctl -u step-ca-ssh` | VM 104 | Cấp chứng chỉ cho ai, lúc nào |
| `/var/log/audit/audit.log` | Máy đích control plane | Lệnh đã chạy, gắn với tài khoản cá nhân |

- Ghép theo thời gian: serial thiết bị (Nginx) → email (step-ca, sshd) → lệnh (auditd).
- Debian 12 genericcloud chỉ có journald. Cách đơn giản: `apt install rsyslog` để có `/var/log/auth.log` và `/var/log/syslog` cho Wazuh agent; hoặc dùng localfile journald nếu bản agent hỗ trợ. ⚠️ Cần kiểm.
- Thêm `/var/log/nginx/ssh.access.log` vào localfile của agent trên VM 100 nếu cấu hình hiện tại không dùng wildcard.

**auditd** *(chưa thực hiện — 04/12/2026)* — bật trước cho control plane (VM 100, 101, 102, 103, 104, 401): Wazuh đang sát ngưỡng tài nguyên (mục 6.3 tài liệu bàn giao).

```bash
sudo apt install -y auditd
sudo tee /etc/audit/rules.d/50-tapama-exec.rules >/dev/null <<'EOF'
-a always,exit -F arch=b64 -S execve -F auid>=1000 -F auid!=unset -k audit-wazuh-c
-a always,exit -F arch=b32 -S execve -F auid>=1000 -F auid!=unset -k audit-wazuh-c
EOF
sudo augenrules --load && sudo auditctl -l | grep audit-wazuh-c
```

Wazuh agent (`ossec.conf`):

```xml
<localfile>
  <log_format>audit</log_format>
  <location>/var/log/audit/audit.log</location>
</localfile>
```

- Cần cả `b32` lẫn `b64`; thiếu `b32` thì né được bằng lời gọi hệ thống 32-bit.
- `audit-wazuh-c` là khóa mà bộ rule có sẵn của Wazuh hiểu là "lệnh" (danh sách `audit-keys`); khóa tự đặt phải khai thêm vào danh sách đó.
- `auid` chỉ đúng người khi mỗi người một tài khoản (mục 8.1).
- execve ghi chương trình được chạy; không ghi lệnh có sẵn của shell (builtin) hay nội dung gõ bên trong `mysql`, `vim`.
- Gợi ý rule (kiểm ID cha bằng `wazuh-logtest` như runbook Device CA mục 9): cấp chứng chỉ SSH ngoài giờ; một serial thiết bị chưa từng thấy mở đường hầm; nhiều lần `Permission denied` ở bastion; wstunnel từ chối đích lạ (dấu hiệu dò mạng).

---

## 13. Cập nhật tài liệu bàn giao sau khi xong

| Mục | Nội dung |
|---|---|
| 3.1 / 3.2 | VM 103 dựng mới: `ssh-gw-01` 10.0.10.20 (wstunnel `:8022`, sshd bastion), 1 vCPU / 512 MB / 10 GB; VM 104 `ssh-ca-01` 10.0.10.22 (`step-ca-ssh` `:9002`), 1 vCPU / 512 MB / 10 GB, `allow-ksm 0`; cả hai `onboot = Yes`. Bỏ ghi chú "Teleport Auth + Proxy" của VM 103 |
| 4.3 | Rule pfSense mới (mục 6) |
| 4.4 | `103.fw`, `104.fw` với `policy_out: DROP` (mục 3.1, 4.1); rule máy đích (8.2); bỏ rule Teleport ở `102.fw`; đóng điểm "SSH trên VMID 100 mở cho mọi nguồn" |
| 4.8 | Host Override `ssh` |
| 5.1 / 5.2 | Subdomain `ssh` (mTLS `on`, chỉ `/<PREFIX>/`), file `ssh.conf`, log `ssh.*.log` |
| 7 | Giai đoạn 2: SSH CA + bastion thay Teleport; trụ "Ủy quyền từng request" cho SSH: principal theo nhóm + `PermitOpen` |
| 8 | Rủi ro mới: khóa SSH CA online trên VM 104; cấp chứng chỉ phụ thuộc Authelia; chứng chỉ SSH không có CRL (hạn 8 giờ + KRL) |
| 9 | Checklist: S1–S17; `pve-firewall status` sau mỗi lần khởi động lại host; backup mã hóa `/etc/step-ca-ssh`; ghim Authelia 4.39.20 |
| Phụ lục A / B | Lệnh `ssh-login`, KRL; IP 10.0.10.22 |

---

## 14. Mở rộng sau khi ổn định

- **Chứng chỉ host**: ký khóa host bằng `ssh_host_ca_key` để bỏ bước ghim tay; laptop dùng `@cert-authority` trong `known_hosts.tapama`. Máy DMZ không gọi được CA (VLAN 10), nên ký tập trung trên VM 104 (khóa host là công khai), hạn dài (ví dụ 90 ngày) và đẩy về qua bastion. Cần một provisioner riêng có template chặn chứng chỉ user.
- **Hỏi lại MFA ở mỗi lần cấp**: phiên Authelia còn hạn thì lần cấp không hỏi lại TOTP. Rút ngắn phiên Authelia, hoặc thử tham số xác thực bổ sung của provisioner OIDC (ví dụ `prompt=login`). ⚠️ Cần kiểm hỗ trợ ở cả step-ca lẫn Authelia.
- **Wazuh server 10.0.20.10**: thêm rule pfSense `10.0.10.20 → 10.0.20.10:22`, đưa vào `PermitOpen` của `jump-infra` **và** dòng `OUT ACCEPT … -dport 22` của `103.fw`.
- **Host Proxmox**: chưa đưa vào bastion; vẫn quản trị qua web + console.
- **SSH cho khách thuê thật**: nhánh riêng — IdP, CA, bastion riêng; không đi qua Authelia hay Device CA của nhà cung cấp.

---

## Phụ lục A — Vị trí file

| File | Máy | Ghi chú |
|---|---|---|
| `/etc/pve/firewall/103.fw`, `104.fw` | Host Proxmox | `policy_out: DROP`; dòng cổng 22 của `103.fw` phải khớp `PermitOpen` |
| `/etc/step-ca-ssh/` | VM 104 | `secrets/ssh_user_ca_key`, `secrets/ssh_host_ca_key`, `password.txt` — backup mã hóa |
| `/etc/step-ca-ssh/templates/ssh-user.tpl` | VM 104 | Nhóm → principal, `source-address` |
| `/etc/systemd/system/step-ca-ssh.service` | VM 104 | Thử lại mỗi 30 giây |
| `/usr/local/bin/wstunnel`, `/etc/wstunnel/server.env` | VM 103 | `server.env` chứa `<PREFIX>` |
| `/etc/systemd/system/wstunnel.service` | VM 103 | `--restrict-to` hai đích |
| `/etc/ssh/sshd_config.d/10-tapama-gw.conf` + khối `Match` cuối `sshd_config` | VM 103 | Bastion |
| `/etc/ssh/tapama_revoked.spec`, `/etc/ssh/tapama_revoked.krl` | VM 103 | Spec là nguồn; KRL dựng từ spec |
| `/etc/ssh/tapama_user_ca.pub` | VM 103 + máy đích | Khóa công khai SSH CA |
| `/etc/ssh/auth_principals/` | VM 103 + máy đích | Một file cho mỗi tài khoản |
| `/etc/ssh/sshd_config.d/10-tapama-ca.conf` | Máy đích | |
| `/etc/sudoers.d/90-tapama-infra`, `90-tapama-tenant` | Máy đích | |
| `/etc/audit/rules.d/50-tapama-exec.rules` | Máy đích control plane | |
| `/etc/nginx/sites-available/ssh.conf`, `/var/log/nginx/ssh.*.log` | VM 100 | |
| `/opt/authelia/config/configuration.yml` (khối `identity_providers`), `/opt/authelia/config/secrets/oidc/` | Raspberry Pi | |
| `~/.tapama-device/ws-prefix`, `ws-proxy`, `ssh-login` | Laptop | `ws-prefix` quyền 600; đổi theo 11.6 |
| `~/.config/fish/fish_variables` (`SSH_AUTH_SOCK`) hoặc `~/.bashrc`/`~/.zshrc`; `~/.config/environment.d/ssh-agent.conf` (tùy chọn) | Laptop | Biến trỏ tới ssh-agent của systemd (7.1) |
| `~/.ssh/config`, `~/.ssh/known_hosts.tapama` | Laptop | `known_hosts.tapama` chia sẻ được |

## Phụ lục B — Các điểm ⚠️ Cần kiểm

Các điểm còn lại sau khi đã kiểm trước những gì kiểm được ngoài hệ thống thật (Phụ lục C).

| # | Điểm | Mục | Cách kiểm |
|---|---|---|---|
| 1 | Tên tệp khóa do `authelia crypto pair rsa generate` sinh | 2.1 | `ls /opt/authelia/config/secrets/oidc` |
| 2 | Luồng OIDC thật Authelia ↔ step CLI ↔ step-ca: redirect, `client_secret_post`, `email`/`groups`/`preferred_username` trong ID token | 2.2, 7.4 | `docker logs authelia`, `journalctl -u step-ca-ssh`, `ssh-keygen -L` thấy principal |
| 3 | Template trên step-ca thật (principal, `source-address`, extension) | 3.3 | `ssh-keygen -L` (7.4) |
| 4 | Proxmox FW nhận danh sách đích phân tách bằng dấu phẩy và thực thi `policy_out` như mong đợi | 3.1, 4.1 | `pve-firewall compile` không báo lỗi; S16, S17 |
| 5 | Guacamole vào VM khách bằng mật khẩu hay khóa | 1.5 | Cấu hình kết nối trong Guacamole |
| 6 | Bridge và tag VLAN cho VM 103 mới và VM 104 | 1.1 | `qm config 102` |
| 7 | Proxmox Firewall thật sự chặn cổng 8022 với mọi nguồn trừ Nginx | 4.4 | S8 |
| 8 | Wazuh agent đọc journald | 12 | Tài liệu đúng bản agent, hoặc cài rsyslog |
| 9 | Hỏi lại mật khẩu ở mỗi lần cấp | 14 | Thử với phiên Authelia còn hạn |
| 10 | Bản wstunnel cài khác 11.0.0 | 4.3 | `wstunnel server --help`, chạy lại S9 |

## Phụ lục C — Những gì đã kiểm trước (môi trường giả lập, 19/10/2026)

Chạy trên một máy Linux tạm (Ubuntu 24.04, OpenSSH 9.6p1, nginx 1.24, wstunnel 11.0.0 build từ mã nguồn), dùng chính các khối cấu hình trong runbook — chỉ đổi đường dẫn, IP và cổng. Debian 12 dùng OpenSSH 9.2 và nginx 1.22; các chỉ thị dùng ở đây đều có trong hai bản đó. Đây **không** thay được kiểm thử trên hệ thống thật: Authelia, step-ca, Proxmox Firewall, pfSense và Wazuh chưa chạy trong môi trường này. Các thay đổi của bản 1.1 — `policy_out` cho VM 103/104, `ClientAlive*` trên bastion, quy trình dựng mới VM 103 — **chưa** chạy thử; kiểm bằng 4.4, S16, S17.

| Hạng mục | Kết quả |
|---|---|
| sshd bastion và máy đích (`10-*.conf` + khối `Match` cuối file) | `sshd -t` sạch; `sshd -T -C` cho đúng giá trị theo từng tài khoản và nguồn |
| ProxyJump qua `jump-infra` tới máy đích bằng tài khoản cá nhân | Vào được; `scp` chạy |
| `jump-infra` không có shell | `PTY allocation request failed` |
| Đích ngoài `PermitOpen` (S7) | `stdio forwarding failed`; log bastion `request was denied` |
| Không có chứng chỉ (S2), sai vai trò (S6), sai `source-address` (S10) | Đều `Permission denied (publickey)` |
| KRL theo serial, theo key ID, theo khóa CA (S12, 11.3) | Đều chặn; sshd dùng KRL mới không cần reload |
| Khóa tĩnh chỉ nhận từ `10.0.10.11` (break-glass) | Từ 10.0.10.11 vào được; nguồn khác bị từ chối |
| vhost `ssh.conf` với snippet hiện có | `nginx -t` sạch; không chứng chỉ → 400; có chứng chỉ → `/` 404, đường dẫn prefix 400 (wstunnel) |
| Đường đầy đủ: client → Nginx (mTLS) → wstunnel → bastion → máy đích | Chạy; log Nginx `101` kèm `dev_verify="SUCCESS"` và serial thiết bị |
| wstunnel: đích lạ, reverse tunnel, SOCKS (S9) | Đều bị từ chối: `Rejecting connection with not allowed destination` |
| Tới thẳng cổng 8022, bỏ qua Nginx | Sai prefix: bị từ chối. **Đúng prefix: vào được, không cần chứng chỉ thiết bị** — firewall ở 4.4 là bắt buộc |
| Thu hồi thiết bị phụ (`TAPAMA_CN`), CRL mới, reload Nginx, rồi restart wstunnel (S5, 11.1) | Đường hầm mới bằng thiết bị bị thu hồi: `400`; thiết bị khác vẫn vào. Phiên đang mở sống qua reload Nginx, đứt ngay khi restart wstunnel (`Broken pipe`); kết nối mới chạy lại bình thường |
| Biến môi trường thay cờ prefix (`ws-proxy`, 7.3, 7.4) | Cả `-L stdio://` lẫn `-L tcp://` đều chạy |
| wstunnel client: khóa EC dạng SEC1, kiểm server bằng kho hệ thống | Chạy; biến `SSL_CERT_FILE` thay kho hệ thống (đã gặp trong lab) |
| Template SSH (Go `text/template` + hàm tương đương sprig) | Đúng principal, `source-address`, extension; `fail` khi thiếu nhóm hoặc username |
| YAML Authelia, JSON provisioner, unit systemd | Cú pháp hợp lệ; `systemd-analyze verify` chỉ báo thiếu binary |
| Mã nguồn step-ca và step CLI (10/2026) | Tên trường OIDC; `admins` nhận cả tên nhóm; provisioner tải cấu hình OIDC lúc khởi động; redirect `http://127.0.0.1:10000`; `client_secret_post` + PKCE S256; template nhận `.Token` |

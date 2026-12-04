# Phân tích mật mã luồng SSH: wstunnel + SSH CA + bastion

> **Phiên bản:** 1.0 - 04/12/2026 (tách từ mục 4.1 của bản nháp đầu tiên của kịch bản laptop)
> **Đọc cùng:** [`../runbooks/client-laptop.md`](../runbooks/client-laptop.md) mục 4 (diễn biến theo trình tự gói tin và cách thao tác - trong tài liệu này gọi tắt là *client-laptop*), [`../runbooks/ssh-ca-bastion.md`](../runbooks/ssh-ca-bastion.md) (phía server).
> **Mục đích:** giải thích **vì sao** luồng SSH an toàn - khóa nào nằm ở đâu, khóa phiên sinh ra thế nào, gói tin đi qua những cổng nào, và vì sao người đứng giữa không đọc được, không giả được. Không có lệnh nào bắt buộc phải chạy; mục 10 có vài lệnh để tự quan sát.

## 1. Bốn công cụ mật mã cần biết

Mọi thứ trong mục này ghép từ bốn công cụ sau.

**1. Hàm băm (hash) - SHA-256, SHA-512**

- Biến dữ liệu bất kỳ thành một dãy cố định, ví dụ 32 byte với SHA-256.
- Đổi 1 bit đầu vào là kết quả đổi hoàn toàn. Không suy ngược được đầu vào.
- Dùng để: làm "dấu vân tay" (fingerprint) cho khóa và chứng chỉ, tóm tắt toàn bộ cuộc bắt tay để ký, và trộn ra khóa phiên.

**2. Cặp khóa bất đối xứng và chữ ký số - Ed25519, ECDSA P-256, RSA**

- Một **khóa riêng** (bí mật) và một **khóa công khai** (đưa ai cũng được), sinh cùng nhau.
- Ký bằng khóa riêng: `chữ_ký = Ký(khóa_riêng, dữ_liệu)`.
- Ai có khóa công khai cũng kiểm được: `Kiểm(khóa_công_khai, dữ_liệu, chữ_ký) = đúng/sai`.
- Không có khóa riêng thì không tạo được chữ ký hợp lệ. Biết khóa công khai cũng không suy ra được khóa riêng.
- Dùng để: **chứng minh danh tính** mà không gửi bí mật đi. Bên kia đưa một dữ liệu mới, mình ký, bên kia kiểm.

**3. Trao đổi khóa Diffie-Hellman trên đường cong elliptic - ECDHE, X25519**

Hai bên chưa từng chia sẻ bí mật nào, nói chuyện qua một đường ai cũng nghe được, mà vẫn thống nhất được một bí mật chung `K`:

```
Laptop                                          Máy chủ
 chọn ngẫu nhiên a (bí mật)                      chọn ngẫu nhiên b (bí mật)
 tính A = a * G                                  tính B = b * G
              ---------- gửi A ---------->
              <--------- gửi B -----------
 K = a * B = a * b * G                           K = b * A = b * a * G
                     => hai bên có cùng K
```

- `G` là một điểm cố định trên đường cong, ai cũng biết.
- `a * G` là "nhân" một điểm với một số, dễ tính theo chiều xuôi. Biết `A` và `G` mà tìm lại `a` là bài toán logarit rời rạc trên đường cong elliptic, với khóa 256 bit thì không máy tính hiện nay giải nổi.
- Người nghe lén thấy `A` và `B`, nhưng không có `a` hay `b` nên không tính được `K`.
- `a`, `b` sinh mới mỗi phiên và **xóa ngay sau bắt tay** (chữ "E" trong ECDHE nghĩa là *ephemeral*, dùng một lần). Sau này dù lộ khóa riêng dài hạn (khóa thiết bị, khóa host), các phiên cũ đã ghi lại vẫn không giải mã được. Tính chất này gọi là **forward secrecy**.
- DH **một mình** không chống được người đứng giữa. Kẻ ở giữa có thể làm DH riêng với từng bên. Vì vậy mỗi bắt tay đều kèm **chữ ký** (công cụ 2) lên toàn bộ nội dung trao đổi, để bên kia chắc chắn `B` đến từ đúng máy chủ thật. Phần này nói ở mục 6 và mục 7.

**4. Mã hóa đối xứng có xác thực (AEAD) - AES-GCM, ChaCha20-Poly1305**

- Từ `K`, hai bên dùng hàm băm trộn ra các **khóa phiên**: mỗi chiều một khóa mã hóa riêng.
- Mọi dữ liệu sau bắt tay được mã hóa bằng khóa phiên. Mỗi gói kèm một **thẻ xác thực** (tag): sửa dù 1 bit, bên nhận phát hiện và cắt kết nối.
- Mã hóa đối xứng nhanh, nên dùng cho dữ liệu. Bất đối xứng chậm, chỉ dùng lúc bắt tay.

**Tóm lại:** DH sinh ra `K` bí mật, chữ ký chứng minh đúng người, AEAD bảo vệ dữ liệu bằng khóa trộn từ `K`. TLS và SSH đều theo đúng khuôn này, chỉ khác định dạng.

## 2. Các khóa và chứng chỉ trong hệ thống

**Chứng chỉ** = khóa công khai + thông tin (tên, quyền, thời hạn) + chữ ký của một CA lên toàn bộ phần đó. Chứng chỉ là **công khai**. Nó chỉ nói "CA xác nhận khóa công khai này thuộc về X". Muốn dùng được, phải chứng minh đang giữ khóa riêng tương ứng.

| Thứ | Loại | Nằm ở đâu | Ai ký | Ai kiểm | Dùng ở |
|---|---|---|---|---|---|
| Khóa riêng thiết bị `<username>.key` | EC P-256 | Laptop, `~/.tapama-device/` | - | - | TLS với Nginx |
| Chứng chỉ thiết bị `<username>.crt` | X.509 | Laptop | Device CA (VM 102) | Nginx (kèm CRL) | TLS với Nginx |
| Chứng chỉ TLS `ssh.tapama.cloud` | X.509 | Nginx | Server CA (Tapama Root) | `wstunnel` trên laptop, bằng root trong kho hệ điều hành | TLS với Nginx |
| Chứng chỉ TLS của SSH CA | X.509 | VM 104 | Root riêng của SSH CA | `step-cli`, bằng root đã ghim fingerprint ở client-laptop mục 4.6 | Lúc `ssh-login` |
| Cặp khóa SSH | ECDSA P-256 | **Chỉ trong bộ nhớ ssh-agent**, không ghi ra đĩa | - | - | SSH, sinh mới mỗi lần `ssh-login` |
| Chứng chỉ SSH | OpenSSH cert (`…-cert-v01`) | ssh-agent | SSH CA (`ssh_user_ca_key`, VM 104) | sshd bastion + máy đích, bằng `tapama_user_ca.pub` | SSH |
| Khóa host | Ed25519 | `/etc/ssh/ssh_host_ed25519_key` trên mỗi máy chủ | - (tự ký) | `ssh` trên laptop, so với `known_hosts.tapama` | SSH |
| ID token | JWT, RS256 | Chỉ tồn tại lúc `ssh-login` | Authelia (khóa RSA OIDC) | SSH CA, bằng JWKS của Authelia | Lúc `ssh-login` |

**Nội dung một chứng chỉ SSH** (xem bằng `ssh-keygen -L`, client-laptop mục 4.9):

| Trường | Ví dụ | Ý nghĩa |
|---|---|---|
| `Public key` | `ECDSA-CERT SHA256:…` | Khóa công khai SSH sinh trên laptop |
| `Signing CA` | `ECDSA SHA256:…` | Khóa CA đã ký. sshd so với `tapama_user_ca.pub` |
| `Key ID` | `<email>` | Ghi vào log sshd để truy vết |
| `Serial` | số | Dùng để thu hồi từng chứng chỉ bằng KRL |
| `Valid` | `from … to …` | 8 giờ |
| `Principals` | `infra`, `infra:<username>` | Tính từ nhóm Authelia. Tài khoản nào nhận principal nào ghi ở `/etc/ssh/auth_principals/<tài khoản>` trên máy chủ |
| `Critical Options` | `source-address 127.0.0.1/32,10.0.10.20/32` | sshd từ chối nếu kết nối đến từ địa chỉ khác |
| `Extensions` | `permit-pty`, `permit-port-forwarding` | Không có agent forwarding, X11 |
| Chữ ký của CA | (không hiển thị) | Phủ lên **tất cả** các trường trên. Sửa một trường là chữ ký sai |

Trên máy chủ không còn `authorized_keys` cho từng người, chỉ có hai thứ công khai: `tapama_user_ca.pub` và file principal. Thêm hay bớt quyền làm ở một chỗ là nhóm trong Authelia.

## 3. Giai đoạn 1 - Xin chứng chỉ SSH (`ssh-login`)

```
Laptop                                                        Hệ thống
 (1) wstunnel: 127.0.0.1:9002 --[TLS thiết bị]--> Nginx --> bastion --> SSH CA 10.0.10.22:9002
 (2) step-cli --[TLS tới SSH CA, bên trong đường hầm]--> SSH CA: lấy cấu hình provisioner
 (3) trình duyệt --> Authelia: mật khẩu + TOTP + đồng ý
     Authelia --chuyển hướng trình duyệt--> http://127.0.0.1:10000/?code=...  (step-cli đang nghe)
 (4) step-cli --[code + code_verifier + client secret]--> Authelia: nhận ID token
 (5) step-cli sinh cặp khóa SSH; gửi [khóa công khai + ID token] --> SSH CA
     SSH CA kiểm token, kiểm nhóm, ký --> chứng chỉ SSH
 (6) [khóa riêng SSH + chứng chỉ] --> ssh-agent; đóng đường hầm
```

1. **Đường hầm tạm.** SSH CA nằm trong VLAN 10, không ra Internet. `wstunnel` mở cổng `127.0.0.1:9002` trên laptop. Mọi thứ ghi vào cổng này đi qua TLS thiết bị tới Nginx, rồi tới bastion, rồi tới `10.0.10.22:9002`. Không có chứng chỉ thiết bị hợp lệ thì không tới được SSH CA.
2. **TLS lồng trong TLS.** `step-cli` nói HTTPS với SSH CA *bên trong* đường hầm. Phiên TLS này mã hóa thẳng từ laptop tới VM 104, và `step-cli` kiểm chứng chỉ của CA bằng root đã ghim fingerprint ở client-laptop mục 4.6. Nginx và bastion chỉ chuyển byte đã mã hóa, không đọc được ID token hay chứng chỉ đi qua.
3. **Đăng nhập Authelia.** Theo luồng OIDC *authorization code* có PKCE:
   - `step-cli` sinh một chuỗi ngẫu nhiên `code_verifier`, giữ lại, và chỉ gửi đi bản băm `code_challenge = SHA256(code_verifier)`.
   - Đăng nhập xong, Authelia chuyển hướng trình duyệt về `http://127.0.0.1:10000` kèm một `code` dùng một lần, hạn rất ngắn. Địa chỉ `127.0.0.1` là chính laptop, nên `code` không đi ra mạng.
4. **Đổi code lấy ID token.** `step-cli` gửi `code`, `code_verifier` và client secret cho Authelia (client secret này ai gọi được `/provisioners` của SSH CA cũng đọc được, nên không phải lớp bảo vệ - xem client-laptop mục 4.1.2 Bước 2). Authelia băm `code_verifier`, so với `code_challenge` đã nhận lúc đầu. Kẻ chỉ lấy trộm được `code` (ví dụ qua lịch sử trình duyệt) không có `code_verifier` nên không đổi được.
   - Kết quả là **ID token**: một JWT ghi `email`, `preferred_username`, `groups`, bên phát (`iss`), bên nhận (`aud = step-ca-ssh`), hạn dùng (`exp`), ký bằng khóa RSA của Authelia.
5. **SSH CA ký chứng chỉ.** `step-cli` sinh cặp khóa SSH mới (ECDSA P-256) ngay trong bộ nhớ, gửi **khóa công khai** kèm ID token. SSH CA:
   - Kiểm chữ ký JWT bằng khóa công khai của Authelia (JWKS, tải lúc khởi động), kiểm `iss`, `aud`, `exp`.
   - Kiểm `groups` có `ssh-infra` hoặc `ssh-tenant`.
   - Chạy template: nhóm thành principal, thêm `source-address`, hạn 8 giờ.
   - Ký bằng `ssh_user_ca_key`, trả chứng chỉ về.
6. **Nạp agent.** Khóa riêng SSH và chứng chỉ được đưa vào ssh-agent qua socket cục bộ (`$SSH_AUTH_SOCK`). Khóa riêng SSH không bao giờ rời laptop và không nằm trên đĩa. SSH CA chỉ thấy khóa công khai.

## 4. Giai đoạn 2 - Các tiến trình và cổng khi chạy `ssh`

Ví dụ `ssh step-ca-01` (10.0.10.21). Theo `~/.ssh/config` (client-laptop mục 4.7):

- `step-ca-01` có `ProxyJump tapama-gw-infra`.
- `tapama-gw-infra` có `ProxyCommand ws-proxy`.

**Trên laptop** có ba tiến trình nối nhau bằng ống (pipe). Laptop không mở cổng nghe nào:

```
ssh step-ca-01           (SSH phiên 2: laptop <-> step-ca-01)
   | stdin/stdout
ssh -W 10.0.10.21:22 tapama-gw-infra      (SSH phiên 1: laptop <-> bastion; ssh tự sinh khi gặp ProxyJump)
   | stdin/stdout
wstunnel client  (ws-proxy)              (TLS + WebSocket tới Nginx)
   | TCP
Internet
```

**Trên mạng** có bốn kết nối TCP riêng biệt, mỗi chặng một kết nối:

| # | Từ | Tới | Chở gì | Ai cho phép |
|---|---|---|---|---|
| 1 | Laptop `:<cổng ngẫu nhiên>` | IP WAN `:443` -> pfSense NAT -> `10.0.10.12:443` | TLS (mTLS thiết bị) chứa WebSocket | NAT 443 trên pfSense |
| 2 | `10.0.10.12:<ngẫu nhiên>` | `10.0.10.20:8022` | WebSocket **không TLS** (trong VLAN 10), chứa SSH phiên 1 | `103.fw`: chỉ nguồn 10.0.10.12 vào 8022 |
| 3 | `127.0.0.1:<ngẫu nhiên>` | `127.0.0.1:22` (trong bastion) | SSH phiên 1 | `--restrict-to 127.0.0.1:22` của wstunnel |
| 4 | `10.0.10.20:<ngẫu nhiên>` | `10.0.10.21:22` | SSH phiên 2 (bastion chỉ chuyển byte) | `PermitOpen` của `jump-infra` + `103.fw` chiều ra + firewall máy đích chỉ nhận cổng 22 từ 10.0.10.20 |

Từ bảng này thấy rõ vì sao `source-address` có hai giá trị:

- sshd bastion thấy kết nối 3 đến từ `127.0.0.1`.
- sshd máy đích thấy kết nối 4 đến từ `10.0.10.20`.

Không chặng nào khác có thể là nguồn hợp lệ.

**Gói tin bọc nhiều lớp.** Mỗi lớp chỉ đúng bên nhận mới mở được:

```
[ TLS: laptop <-> Nginx ]                           Nginx mở (chặng 1)
  [ WebSocket: laptop <-> wstunnel trên bastion ]   wstunnel bastion mở (chặng 2)
    [ SSH phiên 1: laptop <-> sshd bastion ]        sshd bastion mở (chặng 3)
      [ SSH phiên 2: laptop <-> sshd máy đích ]     chỉ máy đích mở được (chặng 4)
        lệnh gõ vào, kết quả trả về
```

## 5. Các chốt kiểm

| Chốt | Ở đâu | Kiểm gì | Trượt thì |
|---|---|---|---|
| 1 | Nginx | Chứng chỉ thiết bị: chữ ký Device CA, còn hạn, không có trong CRL. Laptop chứng minh giữ khóa riêng (mục 6). Đường dẫn đúng `<PREFIX>` | `400` / `404` |
| 2 | wstunnel bastion | Đích xin mở phải là `127.0.0.1:22` hoặc `10.0.10.22:9002` | Từ chối |
| 3 | sshd bastion | Chứng chỉ SSH (mục 7) cho tài khoản `jump-infra`/`jump-tenant`; sau đó `PermitOpen` quyết định được đi tiếp tới IP nào | `Permission denied` / `stdio forwarding failed` |
| 4 | sshd máy đích | Chứng chỉ SSH cho tài khoản `<username>`, principal `infra:<username>`, nguồn `10.0.10.20` | `Permission denied` |

## 6. Bắt tay TLS với Nginx (chặng 1)

`wstunnel` và Nginx bắt tay TLS, thường là TLS 1.3 (xem phiên bản thật ở mục 10):

```
Laptop (wstunnel)                                        Nginx
 ClientHello: tên ssh.tapama.cloud, bộ mã hỗ trợ,
              A = a*G (X25519)            ---------->
                                          <----------   ServerHello: B = b*G
            [ hai bên tính K = a*b*G, trộn ra khóa bắt tay; từ đây mọi thứ đã mã hóa ]
                                          <----------   CertificateRequest: "đưa chứng chỉ thiết bị"
                                          <----------   Certificate: chứng chỉ ssh.tapama.cloud
                                          <----------   CertificateVerify: ký(khóa riêng Nginx, băm toàn bộ bắt tay)
                                          <----------   Finished
 kiểm chứng chỉ Nginx bằng Tapama Root, kiểm chữ ký
 Certificate: <username>.crt              ---------->
 CertificateVerify: ký(<username>.key, băm toàn bộ bắt tay) -->
 Finished                                 ---------->   kiểm chứng chỉ thiết bị bằng Device CA + CRL, kiểm chữ ký
            [ trộn ra khóa phiên, mã hóa dữ liệu bằng AES-GCM / ChaCha20-Poly1305 ]
 GET /<PREFIX>/... Upgrade: websocket     ---------->   (đã mã hóa) -> chuyển tới 10.0.10.20:8022
```

- **`K` không bao giờ đi trên mạng.** Trên mạng chỉ có `A` và `B` (mục 1, công cụ 3).
- **Chữ ký lên "băm toàn bộ bắt tay"** gồm cả `A` và `B`. Kẻ đứng giữa muốn tráo `B` của mình vào thì phải ký lại bằng khóa riêng của Nginx, mà nó không có. Laptop kiểm chứng chỉ Nginx bằng Tapama Root, nên chứng chỉ giả do CA khác ký cũng bị loại.
- **Chiều ngược lại cũng vậy.** Nginx chỉ nhận thiết bị ký được bằng khóa riêng ứng với một chứng chỉ do Device CA cấp. Chép được file `.crt` mà không có `.key` thì không ký được. Chữ ký gắn với bắt tay *này*, nên ghi lại rồi phát lại ở phiên sau cũng vô dụng.
- Đường dẫn `<PREFIX>`, header `Host` và yêu cầu WebSocket đi **sau** khi đã mã hóa. Tên miền thì **không**: nó nằm trong trường SNI của ClientHello và được gửi rõ (hệ thống chưa dùng ECH). Người nghe lén trên Internet vì vậy biết laptop đang nói chuyện với `ssh.tapama.cloud:443`, nhưng không thấy gì bên trong.

**Chặng 2 không có TLS:** Nginx -> `10.0.10.20:8022` là WebSocket thường, trong VLAN 10. Ai nghe lén được VLAN 10 sẽ thấy `<PREFIX>` và dữ liệu WebSocket. Nhưng bên trong WebSocket là SSH phiên 1 đã mã hóa (mục 7), nên vẫn không đọc được nội dung. Đây là lý do `<PREFIX>` chỉ là lớp phụ, và firewall `103.fw` (chỉ Nginx vào được 8022) là bắt buộc.

## 7. Bắt tay SSH (phiên 1 với bastion, phiên 2 với máy đích)

Hai phiên SSH bắt tay **giống hệt nhau**, chỉ khác bên kia là ai. Mô tả cho một phiên:

**Bước 1 - Thỏa thuận thuật toán.** Hai bên gửi danh sách thuật toán hỗ trợ, chọn cái đầu tiên cả hai cùng có:

- Trao đổi khóa: với OpenSSH 9.x (máy chủ Debian 12 dùng OpenSSH 9.2) thường là `sntrup761x25519-sha512@openssh.com` - X25519 ghép thêm một thuật toán chống máy tính lượng tử - hoặc `curve25519-sha256`. `mlkem768x25519-sha256` chỉ có từ OpenSSH 9.9, nên không xuất hiện khi một trong hai đầu là Debian 12. ⚠️ Ghi lại giá trị thật đo bằng lệnh ở mục 10.
- Khóa host: `ssh-ed25519`.
- Mã hóa: `chacha20-poly1305` hoặc `aes256-gcm`.

**Bước 2 - Trao đổi khóa (DH) và xác thực máy chủ:**

```
Laptop                                                Máy chủ (sshd)
 gửi A = a*G             ------------------------->
                         <-------------------------   gửi B = b*G
                                                      gửi khóa host công khai (Ed25519)
                                                      gửi chữ_ký = Ký(khóa host riêng, H)
 tính K = a*B
 tính H = băm(phiên bản hai bên, danh sách thuật toán, khóa host, A, B, K)
 kiểm chữ ký bằng khóa host công khai
 kiểm khóa host có trùng vân tay trong known_hosts.tapama  -> trùng mới đi tiếp
```

- `H` (exchange hash) tóm tắt toàn bộ bắt tay. Chữ ký lên `H` chứng minh `B` do đúng máy chủ đang giữ khóa host riêng gửi. Khóa host đó trùng vân tay đã ghim ở client-laptop mục 4.8, nên đó là máy thật.
- **Đây là lý do ghim vân tay quan trọng.** Bỏ qua cảnh báo `REMOTE HOST IDENTIFICATION HAS CHANGED` là chấp nhận một máy có thể là kẻ đứng giữa.
- `H` của lần bắt tay đầu trở thành **session ID**, mã định danh duy nhất của phiên này.

**Bước 3 - Sinh khóa phiên.** Từ `K` và `H`, mỗi bên tự tính, không gửi gì thêm:

```
khóa mã hóa laptop -> máy chủ = băm(K || H || "C" || session_id)
khóa mã hóa máy chủ -> laptop = băm(K || H || "D" || session_id)
(tương tự "A", "B" cho IV; "E", "F" cho khóa toàn vẹn nếu thuật toán cần)
```

Từ đây mọi gói SSH đều được mã hóa và xác thực bằng các khóa này.

**Bước 4 - Xác thực người dùng bằng chứng chỉ SSH** (đã bên trong kênh mã hóa):

```
Laptop                                                sshd
 "đăng nhập jump-infra bằng chứng chỉ này" + chứng chỉ SSH
 + chữ_ký = Ký(khóa riêng SSH, session_id + tên tài khoản + chứng chỉ ...)
    (ssh-agent ký; khóa riêng không rời agent)
                         ------------------------->
                                                      1. chứng chỉ do khóa trong tapama_user_ca.pub ký?
                                                      2. chữ ký CA lên chứng chỉ đúng?
                                                      3. còn trong thời hạn Valid?
                                                      4. serial / khóa không nằm trong KRL?
                                                      5. địa chỉ nguồn khớp source-address?
                                                      6. Principals giao với auth_principals/<tài khoản>?
                                                      7. chữ ký của laptop đúng với khóa công khai trong chứng chỉ?
                         <-------------------------   chấp nhận
```

- Bước 7 là bằng chứng **đang giữ khóa riêng**. Chữ ký phủ lên `session_id`, mà `session_id` mỗi phiên một khác, nên chữ ký ghi lại từ phiên này không dùng được cho phiên khác.
- Trên mạng chỉ có chứng chỉ (công khai) và chữ ký (dùng một lần). Không có mật khẩu, không có khóa riêng.

**Bước 5 - Kênh chuyển tiếp (chỉ ở phiên 1).** `jump-infra` không có shell. Laptop xin mở kênh `direct-tcpip` tới `10.0.10.21:22`. sshd so với `PermitOpen`, rồi tự mở kết nối TCP chặng 4. Byte đi trong kênh này chính là SSH phiên 2.

**Vì sao bastion không đọc được phiên 2?**

- `K` của phiên 2 sinh từ DH giữa **laptop và máy đích**. Bastion chỉ thấy `A`, `B` đi qua, không có `a` hay `b`.
- Bastion cũng không giả làm máy đích được: nó không có khóa host riêng của máy đích, và laptop kiểm khóa host với `known_hosts.tapama`.
- Bastion không mượn được ssh-agent của bạn để ký thay: `ForwardAgent no`, và chứng chỉ không có quyền agent forwarding.

## 8. Vì sao không bị lộ

| Kẻ tấn công ở đâu / làm gì | Thấy gì | Vì sao không làm được gì |
|---|---|---|
| Nghe lén Internet / Wi-Fi quán cà phê | Laptop nói chuyện với `ssh.tapama.cloud:443`, kích thước và thời điểm gói tin | TLS: `K` sinh bằng DH, không đi trên mạng. Đường dẫn và nội dung đã mã hóa |
| Đứng giữa, giả làm Nginx | - | Không có khóa riêng của chứng chỉ do Tapama Root ký, nên không ký được `CertificateVerify` |
| Ghi lại toàn bộ lưu lượng, sau này lấy được khóa riêng thiết bị hoặc khóa host | Bản ghi đã mã hóa | Forward secrecy: `a`, `b` đã xóa, không tính lại được `K` của phiên cũ |
| Nghe lén VLAN 10 (chặng 2) | `<PREFIX>`, khung WebSocket | Bên trong là SSH đã mã hóa |
| Chiếm Nginx | SSH phiên 1 đã mã hóa, `<PREFIX>`, khóa TLS của mọi site | Không đọc được SSH: không có khóa phiên, không có chứng chỉ SSH của người dùng. **Nhưng** Nginx là nơi kiểm chứng chỉ thiết bị, nên chiếm Nginx là mất chốt 1 và có thể đứng giữa các phiên web quản trị (cookie Authelia). Muốn vào máy nào vẫn cần chứng chỉ SSH |
| Chiếm bastion | SSH phiên 2 đã mã hóa, chứng chỉ SSH (công khai) | Không có `K` phiên 2, không có khóa host máy đích, không mượn được agent. Chỉ thấy được ai vào máy nào, lúc nào |
| Sửa gói tin trên đường | - | AEAD: sai thẻ xác thực, bên nhận cắt kết nối |
| Phát lại một bắt tay cũ | - | Chữ ký phủ lên dữ liệu của phiên đó (băm bắt tay TLS, `session_id` SSH), sang phiên mới thì sai |
| Lấy trộm `code` OIDC | - | Không có `code_verifier` (PKCE). `code` chỉ dùng một lần và hết hạn rất nhanh |

## 9. Mất một thứ thì sao

| Bị lộ / mất | Kẻ xấu làm được gì | Vì sao |
|---|---|---|
| Chỉ file chứng chỉ SSH | Không gì | Thiếu khóa riêng SSH thì không ký được ở bước 4 của mục 7 |
| Khóa riêng + chứng chỉ SSH, dùng từ máy khác | Không SSH thẳng vào máy đích được; tối đa 8 giờ | `source-address`; muốn qua bastion phải qua chốt 1, tức cần cả chứng chỉ thiết bị |
| Chỉ chứng chỉ + khóa thiết bị | Mở được đường hầm, nhưng không vào được máy nào | Vẫn cần chứng chỉ SSH, mà chứng chỉ SSH chỉ cấp sau Authelia 2FA |
| `ws-prefix` | Gần như không gì | Vẫn kẹt ở chốt 1 nếu không có chứng chỉ thiết bị |
| Cả laptop đang mở khóa | Dùng được tới khi bị chặn | Báo ngay: thu hồi chứng chỉ thiết bị (chặn chốt 1), đưa chứng chỉ SSH vào KRL, đổi mật khẩu + TOTP Authelia |
| Bị rút khỏi nhóm Authelia | Lần `ssh-login` sau không còn principal đó | Quyền tính lại từ nhóm mỗi lần cấp chứng chỉ |

## 10. Tự quan sát (không bắt buộc)

**TLS với Nginx - xem phiên bản và bộ mã:**

```bash
cd ~/.tapama-device
openssl s_client -connect ssh.tapama.cloud:443 -servername ssh.tapama.cloud \
  -cert <username>.crt -key <username>.key -brief </dev/null
```

*Kết quả:* dòng `Protocol version: TLSv1.3`, `Ciphersuite: …`, `Peer certificate: CN=ssh.tapama.cloud`, và `Verification: OK`.

**SSH - xem thuật toán đã thỏa thuận và cách xác thực:**

```bash
ssh -v step-ca-01 exit 2>&1 | grep -E 'kex: algorithm|host key algorithm|cipher:|Server accepts key|Authenticated to'
```

*Kết quả:* mỗi dòng xuất hiện **hai lần**, lần đầu cho bastion (phiên 1), lần sau cho máy đích (phiên 2). Ví dụ:

- `kex: algorithm: sntrup761x25519-sha512@openssh.com`
- `kex: host key algorithm: ssh-ed25519`
- `Server accepts key: … ECDSA-CERT …`

**Log trên máy đích - ai vào bằng chứng chỉ nào** (người quản trị chạy):

```bash
sudo journalctl -u ssh --since "-10min" | grep 'Accepted publickey'
```

*Kết quả:* `Accepted publickey for <username> from 10.0.10.20 … ECDSA-CERT SHA256:… ID <email> (serial N) CA ECDSA SHA256:…`. Nguồn là `10.0.10.20` (bastion), `ID` và `serial` lấy từ chứng chỉ.

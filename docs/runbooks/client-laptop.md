# Kịch bản thao tác của quản trị viên trên laptop cá nhân (Client Runbook)

> **Phiên bản:** 1.1 - 25/11/2026  
> **Dành cho:** quản trị viên hệ thống Tapama.  
> **Kết quả cuối cùng:** từ một laptop mới tinh → vào được các trang quản trị (pfSense, Proxmox, Wazuh, Guacamole, PnetLab) và SSH bằng terminal tới các máy chủ.  
> **Tài liệu liên quan:** [`../01-ban-giao-he-thong.md`](../01-ban-giao-he-thong.md) (bàn giao hệ thống), [`device-ca-mtls.md`](device-ca-mtls.md) (phía server của chứng chỉ thiết bị), [`ssh-ca-bastion.md`](ssh-ca-bastion.md) (phía server của SSH), [`../kien-truc/ssh-phan-tich-mat-ma.md`](../kien-truc/ssh-phan-tich-mat-ma.md) (vì sao luồng SSH an toàn).

---

## 0. Hiểu hệ thống trước khi làm

### 0.1. Các thành phần cần có

| Thành phần | Là gì | Nằm ở đâu | Bí mật? | Ghi chú |
|---|---|---|---|---|
| Tài khoản Authelia | Username + mật khẩu | Trình quản lý mật khẩu | **Có** | --- |
| MFA (TOTP hoặc FIDO2) | Yếu tố thứ hai khi đăng nhập | App trên điện thoại / khóa bảo mật | **Có** | --- |
| `<username>.key` | Khóa bí mật của laptop. Sinh trên laptop, **không bao giờ rời laptop** | `~/.tapama-device/` | **Có - quan trọng nhất** | Không rời máy. Nếu bắt buộc phải chuyển thì chỉ qua USB (offline), xong thì xóa bản trên USB bằng shred. Lộ khóa này thì phải thu hồi và cấp lại từ đầu. |
| `<username>.csr` | "Đơn xin cấp chứng chỉ", chứa khóa **công khai** | `~/.tapama-device/` | Không | Chứng chỉ công khai chưa được ký bởi CA, lấy được cũng chẳng được gì |
| `<username>.crt` | Chứng chỉ thiết bị do Device CA ký, hạn 90 ngày | `~/.tapama-device/` | Không | Chứng chỉ công khai đã được ký bởi CA, lấy được cũng chẳng được gì |
| `<username>.p12` | Gói key + crt để nạp vào trình duyệt. **Xóa sau khi nạp** | Tạm thời | **Có** (chứa key) | File bundle có cả key lẫn crt, lộ cái này cũng giống lộ key, toang cả lò |
| `root_ca.crt` | Chứng chỉ gốc của server (`Tapama Root CA`) | `~/.tapama-device/`, kho hệ thống, trình duyệt | Không | Vì mấy chứng chỉ trên là chứng chỉ nội bộ tự ký, nên cần lấy chứng chỉ của root CA về để tin tưởng. |
| `ws-prefix` | Chuỗi bí mật của đường hầm SSH (mục 4) | `~/.tapama-device/` | **Có** | --- |
| Chứng chỉ SSH | Sống 8 giờ, lấy mỗi ngày (mục 4) | Trong bộ nhớ ssh-agent | - | --- |

### 0.2. Quy ước tên thiết bị (CN)

- **CN = username Authelia.** Tên file key/crt luôn trùng CN.
- Thiết bị thứ hai trở đi theo mẫu của tiêu chuẩn đặt tên: `<username>-<loại><nn>`, loại là `lap`, `dsk` hoặc `mob`. Ví dụ `vamamurin-lap02`.
- Hiện mỗi quản trị viên có một thiết bị, CN là username. Lần cấp mới tiếp theo sẽ chuyển dần sang mẫu trên (CN không đổi được khi gia hạn).

### 0.3. Cài phần mềm và chỉnh giờ trên laptop

**Chạy trên:** Laptop cá nhân

**Bước 1 - Cài các gói chung**

```bash
sudo pacman -S --needed openssl step-cli openssh libnotify
```

- `openssl`: tạo khóa, tạo CSR, đọc nội dung chứng chỉ.
- `step-cli`: gia hạn chứng chỉ thiết bị, xin chứng chỉ SSH.
- `openssh`: `ssh`, `scp`, `ssh-agent`.
- `libnotify`: cung cấp `notify-send` - lệnh hiện thông báo trên màn hình (Gói này đa phần là có sẵn trên mọi máy linux rồi).
- `--needed`: gói nào có rồi thì bỏ qua, không cài lại.

**Bước 2 - cài nss**

- `nss`: cung cấp `certutil`, `pk12util` - công cụ làm việc với kho chứng chỉ của Firefox - Script gia hạn cần cái này. Đây là lý do tao tách lệnh này riêng, tại vì dùng google hay browser khác thì script này không dùng được, phải tự chỉnh lại script.

```bash
sudo pacman -S --needed nss
```

> **Debian/Ubuntu:** `sudo apt install openssl libnss3-tools openssh-client`, còn `step` cài từ repo của Smallstep. Trên Debian lệnh tên là `step` thay vì là `step-cli` như arch - chỗ nào tài liệu ghi `step-cli` thì tự sửa thành `step`.

Kiểm tra đã cài được:

```bash
openssl version
step-cli version
```

*Kết quả đúng:* mỗi lệnh in ra một dòng số phiên bản, không báo `command not found`.

Kiểm tra đồng hồ:

```bash
timedatectl
```

*Kết quả đúng:* có dòng `System clock synchronized: yes`.  
*Lý do:* mã TOTP và mọi chứng chỉ đều dựa vào giờ. Lệch giờ vài phút là TOTP báo sai mã, chứng chỉ bị coi là "chưa có hiệu lực" hoặc "đã hết hạn". cả client và server phải đồng bộ thời gian.

`wstunnel` chỉ cần cho SSH - cài ở mục 4.3.

---

## 1. Tài khoản Authelia và MFA

### 1.1. Tài khoản

Mọi quản trị viên hiện đều đã có tài khoản. Ai chưa có liên hệ **vamamurin@gmail.com** để tạo tài khoản và gán nhóm (`ssh-infra`, `ssh-tenant`, `admins`, `tenants`,... - tùy theo vai trò).

### 1.2. Đăng ký MFA

1. Mở `https://auth.tapama.cloud` và đăng nhập bằng username + mật khẩu.
   *(Trang này không đòi chứng chỉ thiết bị, nên làm được ngay cả khi chưa có chứng chỉ thiết bị)*
2. Vào **Methods** → **Register device**.
3. Authelia yêu cầu nhập một **mã xác minh** -> liên hệ vamamurin để lấy mã (Cụ thể là lấy ở file /opt/authelia/config/notifications.txt của máy authelia).
4. Nhập mã → màn hình hiện **mã QR** -> quét bằng app TOTP (Apple Passwords, Google Authenticator, Aegis…) hoặc đăng ký khóa FIDO2 (FIDO2 thì dùng google là tương thích nhất, vừa tiện lợi, vừa bảo mật cao).
5. Thử đăng xuất rồi đăng nhập lại bằng mật khẩu + mã TOTP để chắc chắn MFA chạy.

---

## 2. Cấp chứng chỉ thiết bị (làm một lần cho mỗi thiết bị)

Toàn cảnh mục này:

```
Laptop: sinh key + CSR (2.1)
        │
        │  gửi CSR - CSR là file công khai không có tính bí mật
        ▼
VM 102: người ký kiểm CSR, ký ra .crt (2.2) → ghi sổ đăng ký
        │
        │  gửi lại .crt + root_ca.crt - đều là file công khai không có tính bí mật
        ▼
Laptop: đặt file vào đúng vị trí, kiểm tra (2.3) → tin tưởng root CA (2.4) → nạp .p12 vào trình duyệt (2.5) → thử truy cập (2.6)
```

**Khóa `.key` không bao giờ được phép rời laptop.** Thứ duy nhất đi ra ngoài là CSR và chứng chỉ - mấy cái CSR hay CRT lấy cũng không làm gì được. Nếu buộc phải di chuyển giữa 2 máy ví dụ trường hợp A gen key và tạo chứng chỉ để đưa cho B thì chỉ được phép truyền qua USB.

### 2.1. Tạo thư mục, khóa và CSR

**Chạy trên:** Laptop

**Bước 1 - Tạo thư mục chứa mọi thứ của Tapama**

```bash
install -d -m 700 ~/.tapama-device
```

- `install -d`: tạo thư mục (giống `mkdir` nhưng phân quyền ngay, chặt chẽ hơn) và đặt quyền ngay trong một lệnh.
- `-m 700`: chỉ chủ sở hữu (bạn) được đọc, ghi, mở thư mục. User khác trên máy không xem được bên trong.

**Bước 2 - Đi vào thư mục**

```bash
cd ~/.tapama-device
```

Mọi lệnh trong mục 2 đều chạy **bên trong thư mục này**. Mở terminal mới thì nhớ phải `cd` lại.

**Bước 3 - Bật chế độ "file mới chỉ mình tôi đọc được"**

```bash
umask 077
```

- Mọi file tạo ra **sau lệnh này, trong cửa sổ terminal này** sẽ có quyền `600` (chỉ bạn đọc/ghi).
- Đóng terminal là hết tác dụng - không ảnh hưởng gì khác trên máy.
- Mục đích: file khóa được bảo vệ **ngay từ lúc vừa sinh ra**, không có khoảnh khắc nào người khác đọc được.

**Bước 4 - Sinh khóa bí mật**

```bash
openssl ecparam -genkey -name prime256v1 -noout -out <username>.key
```

Ví dụ: `openssl ecparam -genkey -name prime256v1 -noout -out vamamurin.key`

- `ecparam`: làm việc với khóa kiểu đường cong elliptic (EC) - ngắn, nhanh, an toàn.
- `-genkey`: sinh một khóa mới.
- `-name prime256v1`: chọn đường cong P-256 - cùng loại với các CA của Tapama.
- `-noout`: không in tham số đường cong ra màn hình (chỉ cần file khóa).
- `-out <username>.key`: ghi khóa vào file này.

Kiểm tra quyền của file:

```bash
ls -l <username>.key
```

*Kết quả đúng:* đầu dòng là `-rw-------` (chỉ bạn đọc/ghi).

> **Không bao giờ** gửi, chép sang máy khác, đưa lên cloud hay đính kèm file `.key`. Mất hoặc lộ file này = phải thu hồi và cấp lại từ đầu.

**Bước 5 - Tạo CSR (đơn xin cấp chứng chỉ)**

```bash
openssl req -new -key <username>.key -subj "/CN=<username>" -out <username>.csr
```

Ví dụ: `openssl req -new -key vamamurin.key -subj "/CN=vamamurin" -out vamamurin.csr`

- `req -new`: tạo một yêu cầu cấp chứng chỉ mới.
- `-key <username>.key`: dùng khóa vừa sinh. CSR chỉ chứa phần **công khai** của khóa, kèm chữ ký chứng minh bạn đang giữ phần bí mật.
- `-subj "/CN=<username>"`: tên của thiết bị (CN) - theo quy ước 0.2.
- `-out <username>.csr`: ghi ra file CSR.

Kiểm tra CSR:

```bash
openssl req -in <username>.csr -noout -subject -verify
```

*Kết quả đúng:* có chữ `verify OK` và dòng `subject=CN = <username>`.

**Bước 6 - Tính "mã nhận dạng" của khóa**

```bash
openssl req -in <username>.csr -noout -pubkey | openssl sha256
```

- Vế trái lấy khóa công khai ra khỏi CSR; dấu `|` chuyển kết quả sang vế phải; `openssl sha256` tính mã băm của nó.

*Kết quả:* một dòng dạng `SHA2-256(stdin)= 3f9a…`. **Ghi lại dãy này.** Người ký sẽ cần dãy này, để chắc CSR họ nhận được đúng là của bạn, không bị thay đổi trên đường truyền.

### 2.2. Gửi CSR đi ký

Có hai cách:

| Cách | Khi nào dùng |
|---|---|
| **A - Nhờ một quản trị viên khác ký qua SSH** | **Bình thường.** Chỉ cần một người khác đã cấu hình xong mục 4 |
| **B - Tự ký tại host Proxmox bằng USB** | Dự phòng: không còn ai vào được hệ thống (dựng lần đầu, cả nhóm bị khóa) |

> **Lưu ý an ninh:** ai thuộc nhóm `ssh-infra` cũng ký được chứng chỉ thiết bị. Người ký chịu trách nhiệm xác minh người xin - **chỉ ký khi mã ở Bước 6 khớp** và người xin đúng là người mình biết.

#### Cách A - Nhờ quản trị viên khác ký qua SSH

**Phần của người xin cấp** - Laptop cá nhân

1. Gửi file `~/.tapama-device/<username>.csr` cho người ký qua kênh nào cũng được (Zalo, email…) - file này công khai.
2. Gọi điện hoặc gặp trực tiếp, **đọc mã** ở Bước 6 mục 2.1 cho người ký. Lý do gọi điện hoặc gặp trực tiếp là để nhận dạng người thật và khác kênh truyền file csr để tránh bị thay đổi cả csr lẫn mã xác nhận. Có thể gửi CSR qua một kênh và mã qua kênh khác (ví dụ file qua Zalo, mã qua email): kẻ tấn công phải chiếm được cả hai kênh cùng lúc mới qua mặt được.

**Phần của người ký**

**A1 - Lấy chứng chỉ SSH trong ngày** (nếu chưa lấy)

**Chạy trên:** Laptop người ký

```bash
~/.tapama-device/ssh-login
```

**A2 - Chép CSR lên VM 102**

```bash
scp <username>.csr step-ca-01:/tmp/
```

- `step-ca-01`: tên tắt khai trong `~/.ssh/config` (mục 4.7) - tự đi qua bastion tới 10.0.10.21.
- `:/tmp/`: đặt vào thư mục tạm `/tmp` của VM 102 cho gọn gàng, dễ xóa sau này.

**A3 - Vào VM 102**

```bash
ssh step-ca-01
```

**A4 - Kiểm tra CSR trước khi ký**

**Chạy trên:** VM 102

```bash
# Lệnh này để kiểm tra thông tin của file csr, check để xác nhận đúng người.
openssl req -in /tmp/<username>.csr -noout -subject -verify
```

*Kết quả đúng:* `verify OK` và `subject=CN = <username>` - đúng tên người xin.

```bash
openssl req -in /tmp/<username>.csr -noout -pubkey | openssl sha256
```

*Kết quả đúng:* **trùng từng ký tự** với mã người xin gửi qua kênh truyền.
**Không trùng -> DỪNG -> Có dấu hiệu bị can thiệp, chỉnh sửa, kiểm tra kênh truyền.** Xóa file (`rm /tmp/<username>.csr`), báo người xin gửi lại.

**A5 - Ký chứng chỉ**

```bash
sudo step ca sign /tmp/<username>.csr /tmp/<username>.crt --provisioner devices-admin --ca-url https://10.0.10.21:9001 --root /etc/step-ca-device/certs/root_ca.crt --not-after 2160h
```
- `sudo`: cần quyền root vì thư mục `/etc/step-ca-device` chỉ root và user `step` đọc được.
- `step ca sign <csr> <crt>`: Bản chất là dịch vụ step gửi CSR tới dịch vụ chạy server CA để ký, ghi chứng chỉ ra file `.crt`. Nhưng cụ thể ở đây là 2 dịch vụ này chạy trên cùng một máy.
- `--provisioner devices-admin`: "cửa" của CA dành riêng cho chứng chỉ thiết bị.
- `--ca-url https://10.0.10.21:9001`: địa chỉ **Device CA** (cổng 9001). Cổng 9000 là CA của web server - không dùng.
- `--root …/step-ca-device/certs/root_ca.crt`: chứng chỉ gốc của Device CA, để lệnh tin được CA nó đang nói chuyện.
- `--not-after 2160h`: hạn 2160 giờ = **90 ngày**.

Lệnh sẽ hỏi: `Please enter the password to decrypt the provisioner key` -> nhập **mật khẩu provisioner `devices-admin`** (lưu trong trình quản lý mật khẩu của người ký). Đây **không phải** mật khẩu Linux.

**A6 - Kiểm tra chứng chỉ vừa ký và lấy serial**

```bash
openssl x509 -in /tmp/<username>.crt -noout -subject -issuer -serial -enddate -ext extendedKeyUsage
```

*Kết quả đúng:*
- `subject=CN = <username>`
- `issuer=… CN = Tapama Device Intermediate CA`
- `serial=B407…` - dãy hex, ghi lại vào sổ.
- `notAfter=…` - khoảng 90 ngày sau hôm nay
- Phần *Extended Key Usage* **chỉ có** `TLS Web Client Authentication`

Đổi serial sang dạng thập phân (lệnh thu hồi cần dạng này):

```bash
python3 -c "print(int('<SERIAL_HEX>', 16))"
```

Thay `<SERIAL_HEX>` bằng dãy sau `serial=` ở trên. Ghi cả hai dạng vào sổ.

**A7 - Cho phép chép file về**

```bash
sudo chown $USER /tmp/<username>.crt
```

- File do `sudo` tạo ra thuộc về root; `chown $USER` đổi chủ sở hữu thành tài khoản của bạn để `scp` đọc được.

**A8 - Thoát khỏi VM 102**

```bash
exit
```

**A9 - Kéo chứng chỉ về**

**Chạy trên:** Laptop người ký 

```bash
scp step-ca-01:/tmp/<username>.crt .
```

**A10 - Dọn file tạm trên VM 102**

```bash
ssh step-ca-01 'sudo rm -f /tmp/<username>.csr /tmp/<username>.crt'
```

**A11 - Gửi lại cho người xin hai file** (đều công khai, có thể gửi bằng zalo, messenger...)

- `<username>.crt` vừa ký
- `root_ca.crt` - lấy trong `~/.tapama-device/` của người ký

Các bước tiếp theo ở **mục 2.3**.

#### Cách B - Tự ký tại host Proxmox bằng USB (dự phòng, yêu cầu có quyền tương tác với máy chủ vật lý - quyền cao nhất của hệ thống, xác minh giữa người với người)

**Cần chuẩn bị:**
- Có mặt trực tiếp tại máy chủ Proxmox (bàn phím + màn hình).
- USB định dạng FAT32.
- Một tài khoản Linux **có mật khẩu** trên VM 102 để đăng nhập console (tài khoản `admin`).
- Mật khẩu provisioner `devices-admin`.

**B1 - Chép CSR vào USB**

**Chạy trên:** Laptop - cắm USB, rồi:

```bash
# copy vào USB, nếu đường dẫn USB khác thì tự đổi.
cp ~/.tapama-device/<username>.csr /run/media/$USER/<TÊN_USB>/
```

- Trên Arch, USB thường tự gắn ở `/run/media/<tên-bạn>/<tên-USB>/`. Có thể kéo-thả bằng trình quản lý file thay cho lệnh này.

Eject rồi rút USB an toàn, sau đó mang tới host Proxmox.

**B2 - Tìm tên USB trên host**

**Chạy trên:** Host Proxmox - đăng nhập shell bằng `root`, cắm USB, rồi:

```bash
lsblk
```

- Liệt kê các ổ đĩa. Tìm ổ có **dung lượng bằng USB** và cột `RM` = `1` (removable), thường là `sda` với phân vùng `sda1`.
- Shell của host đăng nhập bằng root nên không cần `sudo`.

**B3 - Gắn (mount) USB**

```bash
mkdir -p /mnt/usb
# Từ đây ví dụ là sda1, tự thay bằng phân vùng thực tế
mount /dev/sda1 /mnt/usb
ls /mnt/usb
```

- `mkdir -p /mnt/usb`: tạo thư mục làm "cửa" để truy cập USB (đã có thì thôi).
- `mount /dev/sda1 /mnt/usb`: gắn phân vùng USB vào thư mục đó. Thay `sda1` bằng tên thật ở B2.
- `ls /mnt/usb`: *Kết quả đúng:* thấy file `<username>.csr`.

**B4 - Kiểm tra guest agent của VM 102**

```bash
qm guest cmd 102 ping
```

- Guest agent là chương trình chạy trong VM, cho phép host đọc/ghi file vào VM mà không qua mạng.
- *Kết quả đúng:* không in gì. Nếu báo lỗi `QEMU guest agent is not running` → **dừng** -> Báo lại tình hình qm guest agent bị hỏng. Sau đó dùng Cách A hoặc nhờ người sửa agent.

**B5 - Đẩy CSR vào VM 102**

```bash
NODE=$(hostname)
pvesh create /nodes/$NODE/qemu/102/agent/file-write --file /tmp/<username>.csr --content "$(cat /mnt/usb/<username>.csr)"
```

- `pvesh`: gọi API của Proxmox ngay trên dòng lệnh.
- `…/agent/file-write`: nhờ guest agent ghi một file vào VM 102.
- `--file /tmp/<username>.csr`: đường dẫn file sẽ tạo **bên trong VM**.
- `--content "$(cat …)"`: nội dung file - `$(cat …)` đọc file trên USB rồi đặt nội dung vào đây.

**B6 - Vào console của VM 102 và ký**

```bash
qm terminal 102
```

- Mở màn hình console (cổng serial) của VM 102.
- Ấn **Enter** vài lần để hiện dòng `login:` → nhập tài khoản và mật khẩu console của VM 102.

**Chạy trên:** VM 102 (trong console)

- Ký đúng như **A5**.
- Kiểm tra và lấy serial đúng như **A6**, ghi lại.
- Gõ `exit` để đăng xuất, rồi ấn **Ctrl + O** để thoát console, quay về host.

**B7 - Lấy chứng chỉ ra USB**

**Chạy trên:** Host Proxmox

```bash
pvesh get /nodes/$NODE/qemu/102/agent/file-read --file /tmp/<username>.crt --output-format json | python3 -c 'import sys,json; sys.stdout.write(json.load(sys.stdin)["content"])' > /mnt/usb/<username>.crt
```

- `…/agent/file-read`: nhờ guest agent đọc file trong VM. Kết quả trả về dạng JSON `{"content": "…"}`.
- `| python3 -c …`: lấy riêng phần `content` ra khỏi JSON.
- `> /mnt/usb/<username>.crt`: ghi nội dung đó thành file trên USB.

**B8 - Lấy chứng chỉ gốc của server ra USB**

```bash
pvesh get /nodes/$NODE/qemu/102/agent/file-read --file /etc/step-ca/certs/root_ca.crt --output-format json | python3 -c 'import sys,json; sys.stdout.write(json.load(sys.stdin)["content"])' > /mnt/usb/root_ca.crt
```

> VM 102 có **hai** file cùng tên `root_ca.crt`:
> - `/etc/step-ca/certs/root_ca.crt` → **Tapama Root CA** (gốc của chứng chỉ server) - **lấy file này**.
> - `/etc/step-ca-device/certs/root_ca.crt` → Device Root - **không** dùng cho laptop, không lấy file này.

Kiểm tra đã lấy đúng:

```bash
openssl x509 -in /mnt/usb/root_ca.crt -noout -subject -fingerprint -sha256
```

*Kết quả đúng:* `subject=… CN = Tapama Root CA` và fingerprint khớp giá trị ở mục 2.4.

**B9 - Dọn file tạm trong VM 102**

```bash
qm guest exec 102 -- rm -f /tmp/<username>.csr /tmp/<username>.crt
```

- `qm guest exec 102 -- <lệnh>`: dùng guest agent chạy một lệnh trong VM 102.

**B10 - Tháo USB an toàn**

```bash
sync
umount /mnt/usb
```

- `sync`: ép mọi dữ liệu đang chờ ghi xuống USB. Thiếu bước này, rút USB có thể mất file.
- `umount /mnt/usb`: tháo USB khỏi hệ thống. Sau đó mới rút ra.

**B11 - Ghi sổ đăng ký**, rồi người xin chuyển sang **mục 2.3**.

### 2.3. Đặt file vào đúng chỗ và kiểm tra

**Chạy trên:** Laptop

**Bước 1 - Chép hai file nhận được vào thư mục Tapama**

```bash
cd ~/.tapama-device
cp <đường-dẫn-tới>/<username>.crt .
cp <đường-dẫn-tới>/root_ca.crt .
```

- `<đường-dẫn-tới>`: nơi đang chứa file, ví dụ `~/Downloads` nếu gửi qua zalo, mess,... hoặc `/run/media/$USER/<TÊN_USB>` hoặc tự mount nếu qua USB.

Xóa hai file trên kênh truyền sau khi chép xong, 2 file đấy là file public nên cũng không nguy hiểm nhưng cứ xóa đi cho gọn với nhất quán thông tin.

**Bước 2 - Sửa quyền sở hữu và quyền truy cập**

```bash
sudo chown -R $USER:$USER ~/.tapama-device
```

- Đưa mọi file về đúng chủ là bạn. Chỉ thật sự cần khi có file từng được chép bằng `sudo`; chạy thừa cũng không sao.
- `-R`: áp dụng cho cả thư mục và mọi thứ bên trong.

```bash
chmod 700 ~/.tapama-device
chmod 600 ~/.tapama-device/*
```

- Thư mục `700`: chỉ bạn vào được. File `600`: chỉ bạn đọc/ghi.

```bash
ls -l
```

*Kết quả đúng:* có 4 file `<username>.key`, `<username>.csr`, `<username>.crt`, `root_ca.crt`, tất cả bắt đầu bằng `-rw-------`.

> Giữ lại file `.csr` - nó công khai và có lúc cần ký lại đúng CSR cũ.

**Bước 3 - Kiểm tra chứng chỉ**

```bash
openssl x509 -in <username>.crt -noout -subject -issuer -enddate
```

*Kết quả đúng:* `CN = <username>`, issuer là `Tapama Device Intermediate CA`, hết hạn sau khoảng 90 ngày.

**Bước 4 - Kiểm tra chứng chỉ khớp với khóa của bạn**

```bash
openssl x509 -in <username>.crt -noout -pubkey | openssl sha256
openssl pkey -in <username>.key -pubout | openssl sha256
```

- Dòng 1: mã băm khóa công khai **trong chứng chỉ**.
- Dòng 2: mã băm khóa công khai **tính từ khóa bí mật** của bạn.

*Kết quả đúng:* hai dãy **giống hệt nhau** (và giống mã ở Bước 6 mục 2.1). Khác nhau → chứng chỉ không phải của khóa này, không dùng được - liên hệ người ký.

### 2.4. Tin chứng chỉ gốc của server (làm TRƯỚC khi nạp `.p12`)

**Vì sao:** Tapama tự làm CA nên máy tính chưa biết nó. Chưa tin root thì trình duyệt cảnh báo "kết nối không an toàn". **Đừng tập thói quen bấm bỏ qua cảnh báo** - vì có một số chức năng phải "kết nối an toàn" thì mới được và sau khi tin root, mọi cảnh báo xuất hiện sẽ đều là dấu hiệu bất thường thật. Ngoài ra `wstunnel` và `step-cli` (mục 3, 4) **bắt buộc** root phải nằm trong kho của hệ điều hành nên ae nào không tin chứng chỉ gốc thì sẽ không ssh được.

**Chạy trên:** Laptop, trong `~/.tapama-device`

**Bước 1 - Đối chiếu dấu vân tay trước khi tin**

```bash
openssl x509 -in root_ca.crt -noout -subject -fingerprint -sha256
```

*Kết quả đúng:*
- `subject=… CN = Tapama Root CA`
- Fingerprint: `B7:0E:85:DD:B5:36:C2:99:93:F2:55:12:8D:59:D9:66:D6:FF:E1:CA:B3:38:E9:EE:D8:88:9D:88:3D:06:B0:33`

**Không khớp -> DỪNG**, báo nhóm. Tin nhầm một root giả = ai đó có thể giả mạo mọi trang Tapama.

**Bước 2 - Đưa root vào kho tin cậy của hệ điều hành**

Arch Linux:

```bash
sudo trust anchor --store root_ca.crt
```

- Thêm root vào kho chung của hệ thống. Từ đây `curl`, `wstunnel`, `step-cli` và đa số trình duyệt nhận ra chứng chỉ Tapama (Firefox thì dell nhé ae).

Kiểm tra:

```bash
sudo trust list | grep -i "Tapama Root CA"
```

*Kết quả đúng:* in ra dòng `label: Tapama Root CA`.

**Bước 3 - Thử bằng lệnh kiểm tra hệ điều hành đã nhận chưa**

```bash
curl -sS -o /dev/null -w "%{http_code}\n" https://auth.tapama.cloud/
```

*Kết quả đúng:* in ra `200`.
*Sai:* `SSL certificate problem: unable to get local issuer certificate` -> root chưa vào kho, coi lại Bước 2

**Bước 4 - Trình duyệt**

Mở `https://auth.tapama.cloud` -> thanh địa chỉ có biểu tượng ổ khóa, **không** có cảnh báo.

Vẫn cảnh báo -> trình duyệt đó dùng kho chứng chỉ riêng (thường gặp ở Firefox): vào phần quản lý chứng chỉ của trình duyệt -> mục **Authorities / Cơ quan cấp chứng chỉ** -> **Import** file `root_ca.crt` -> tích ô tin cậy để **xác minh trang web** -> khởi động lại trình duyệt.

> **Không** nạp Device Root (`/etc/step-ca-device/…`) vào trình duyệt hay hệ điều hành. Chỉ Nginx cần nó. Cái đang nạp là chứng chỉ gốc của server, khác với chứng chỉ gốc của thiết bị.

### 2.5. Đóng gói `.p12` và nạp vào trình duyệt

**Chạy trên:** Laptop, trong `~/.tapama-device`

**Bước 1 - Đóng gói**

```bash
openssl pkcs12 -export -inkey <username>.key -in <username>.crt -name "Tapama device <username>" -out <username>.p12
```

- `pkcs12 -export`: gói khóa + chứng chỉ vào một file `.p12` - định dạng mà trình duyệt nhập được.
- `-inkey` / `-in`: khóa và chứng chỉ cần gói.
- `-name "Tapama device <username>"`: tên hiển thị trong trình duyệt. **Giữ đúng mẫu này** - script gia hạn tìm và xóa chứng chỉ cũ theo đúng tên.
- Lệnh hỏi `Enter Export Password` -> đặt một mật khẩu. Mật khẩu này sẽ được hỏi khi nạp vào trình duyệt.

**Bước 2 - Nạp vào trình duyệt**

Vào phần quản lý chứng chỉ của trình duyệt -> mục **Your certificates / Chứng chỉ của bạn** -> **Import** -> chọn file `<username>.p12` -> nhập mật khẩu vừa đặt.

> Đây là mục **Your certificates**, khác với mục Authorities ở 2.4.

**Bước 3 - Xóa file `.p12`**

```bash
shred -u <username>.p12
```

- `shred`: ghi đè nội dung file nhiều lần rồi mới xóa (`-u`), để không khôi phục lại được.
- Lý do: file `.p12` chứa khóa bí mật. Khóa đã nằm trong trình duyệt và trong `<username>.key`, không cần bản thứ ba.

**Bước 4 - Đóng hẳn trình duyệt rồi mở lại.** Trình duyệt nhớ lựa chọn chứng chỉ trong suốt phiên chạy.

### 2.6. Kiểm tra truy cập

**Bằng lệnh** - Laptop, trong `~/.tapama-device`:

```bash
curl -s -o /dev/null -w "%{http_code}\n" https://wazuh.tapama.cloud/
```

*Kết quả đúng:* `400` - không gửi chứng chỉ thiết bị thì Nginx chặn ngay.

```bash
curl -s -o /dev/null -w "%{http_code}\n" --cert <username>.crt --key <username>.key https://wazuh.tapama.cloud/
```

*Kết quả đúng:* `302` - chứng chỉ được chấp nhận, Nginx chuyển sang trang đăng nhập Authelia.

- `-s`: không in thanh tiến trình. `-o /dev/null`: bỏ nội dung trang. `-w "%{http_code}\n"`: chỉ in mã trạng thái HTTP.
- `--cert` / `--key`: gửi chứng chỉ thiết bị kèm theo.

**Bằng trình duyệt:**

1. Mở `https://wazuh.tapama.cloud`.
2. Trình duyệt hỏi chọn chứng chỉ → chọn **Tapama device <username>** → OK.
3. Chuyển sang `auth.tapama.cloud` → mật khẩu + TOTP.
4. Vào được Wazuh. Làm tương tự với `proxmox`, `pfsense`, `portal`; `pnetlab` chỉ mở khi lab đang bật.

**Tới đây là đã dùng được toàn bộ trang quản trị trên web.**

---

## 3. Gia hạn chứng chỉ thiết bị

### 3.1. Vòng đời

- Chứng chỉ thiết bị có hạn **90 ngày**. Gia hạn trong **30 ngày cuối**.
- Gia hạn làm **từ xa ngay trên laptop**, không cần ai ký, không cần ra máy chủ.
- **Chỉ gia hạn được khi chứng chỉ còn hạn.** Để hết hạn (hoặc bị thu hồi) -> phải làm lại toàn bộ mục 2.
- Chứng chỉ mới: **cùng khóa, cùng CN**, serial mới, hạn 90 ngày tính từ lúc gia hạn. Chứng chỉ cũ vẫn hợp lệ tới ngày hết hạn của nó rồi tự mất hiệu lực - không ai thu hồi nó.

### 3.2. Gia hạn bằng tay (để hiểu bản chất)

Script `renew.sh` (mục 3.3) làm đúng các bước dưới đây một cách tự động. Đọc mục này để hiểu script đang làm gì; khi script báo lỗi, đối chiếu xem nó dừng ở bước nào.

**Chạy trên:** Laptop

**Bước 1 - Xem còn bao lâu**

```bash
cd ~/.tapama-device
openssl x509 -in <username>.crt -noout -enddate
```
- `x509`: đọc một chứng chỉ.
- `-noout`: không in nội dung mã hóa của chứng chỉ ra màn hình.
- `-enddate`: chỉ in ngày hết hạn.

*Kết quả:* `notAfter=<ngày hết hạn>`. Giờ in ra là giờ GMT (UTC), chậm hơn giờ Việt Nam 7 tiếng. Nếu còn trên 30 ngày thì không cần làm, nhưng nếu làm thử để biết thì nhắc ae tiếng để tiện tay thu hồi chứng chỉ thừa sớm.

**Bước 2 - Sao lưu chứng chỉ hiện tại**

```bash
cp -p <username>.crt <username>.crt.bak
```

- Lệnh gia hạn ghi đè lên file `.crt`; bản `.bak` là đường lùi nếu có trục trặc.
- `-p`: giữ nguyên quyền (`600`) và thời gian của file.
- Chỉ sao lưu `.crt`. **Không** sao lưu `.key` - khóa không đổi khi gia hạn.

**Bước 3 - Mở cửa sổ gia hạn trên trình duyệt**

1. Mở `https://devca.tapama.cloud/approve`.
2. Trình duyệt hỏi chứng chỉ -> chọn chứng chỉ **hiện tại** (Chứng chỉ này sắp hết hạn nhưng hiện vẫn còn hạn và dùng nó để gia hạn, chứng chỉ này mà cũng hết hạn thì không gia hạn được mà phải cấp lại).
3. Đăng nhập Authelia (mật khẩu + TOTP). Nếu trình duyệt đang có phiên Authelia còn hạn (vừa vào Wazuh, Proxmox…), bước này có thể không hỏi lại -> vẫn hợp lệ.
4. Thấy thông báo `Da mo cua so gia han 10 phut` -> làm Bước 4 **trong vòng 10 phút**. Mỗi lần mở chỉ dùng được **một lần**.

**Bước 4 - Gia hạn**

```bash
step-cli ca renew <username>.crt <username>.key \
  --mtls=false \
  --force \
  --ca-url https://devca.tapama.cloud \
  --root root_ca.crt
```

- `ca renew <crt> <key>`: xin chứng chỉ mới cho đúng khóa này.
- `--mtls=false`: chứng minh quyền sở hữu bằng một "phiếu" ký bằng khóa của bạn gửi trong yêu cầu HTTP - cách dùng khi CA đứng sau Nginx.
- `--force`: ghi đè file `.crt` mà không hỏi lại.
- `--ca-url https://devca.tapama.cloud`: cổng gia hạn công khai (Nginx chỉ mở đúng đường `/renew`).
- `--root root_ca.crt`: dùng **gốc của server** - chính file đã lấy ở mục 2, vì kết nối HTTPS kết thúc ở Nginx. Không dùng Device Root (runbook này không lấy file đó về máy).

**Bước 5 - Kiểm tra chứng chỉ mới**

```bash
openssl x509 -in <username>.crt -noout -serial -enddate
```

*Kết quả đúng:*
- `notAfter` lùi ra khoảng 90 ngày kể từ hôm nay. 
- `serial` khác serial cũ.


Kiểm thêm chứng chỉ mới vẫn khớp khóa (giống mục 2.3 Bước 4):

```bash
openssl x509 -in <username>.crt -noout -pubkey | openssl sha256
openssl pkey -in <username>.key -pubout | openssl sha256
```

Hai dãy phải giống nhau. Gia hạn giữ nguyên khóa nên mã này cũng trùng với mã lúc cấp mới.

**Lưu lại serial mới**

**Bước 6 - Thay chứng chỉ trong trình duyệt**

1. Trong mục **Your certificates** của trình duyệt, **xóa** `Tapama device <username>` cũ.
2. Làm lại **mục 2.5** (đóng gói `.p12` mới -> nạp -> xóa `.p12` -> khởi động lại trình duyệt).

> Nếu không xóa bản cũ trước mà nạp thêm bản mới thì trình duyệt giữ cả hai bản cùng tên, dễ gửi nhầm bản cũ.

**Bước 7 - Kiểm tra lại rồi dọn**

Làm lại **mục 2.6** (`curl` có chứng chỉ phải ra `302`; trình duyệt vào được Wazuh). Mọi thứ chạy tốt thì xóa bản sao lưu:

```bash
shred -u <username>.crt.bak
```

> SSH (mục 4) tự dùng file `.crt` mới - không phải làm gì thêm.

### 3.3. Bộ script gia hạn và nhắc hạn

Mục 3.2 có 7 bước, dễ quên, thao tác dài dòng. Dùng script này cho tiện, nhưng script này chỉ dùng được với firefox, tk nào dùng google hay browser khác thì tự sửa lại file renew.sh.

#### 3.3.1. Các thành phần

| File | Quyền | Vai trò |
|---|---|---|
| `~/.tapama-device/renew.sh` | `700` | **Script gia hạn** - bạn chạy tay khi được nhắc. Làm Bước 1–6 của mục 3.2 |
| `~/.tapama-device/renew-check.sh` | `700` | **Script nhắc hạn** - chỉ đọc ngày hết hạn và hiện thông báo trên màn hình. Không gia hạn, không cần mạng |
| `~/.tapama-device/p12pass` | `600` | Mật khẩu để script đóng gói `.p12` và nạp vào Firefox. **Bí mật** - như file `.key` |
| `~/.config/systemd/user/tapama-cert-notify.service` | `644` | "Việc cần làm" của systemd: chạy `renew-check.sh` |
| `~/.config/systemd/user/tapama-cert-notify.timer` | `644` | "Đồng hồ hẹn giờ" của systemd: định khi nào chạy service trên |

#### 3.3.2. Cài đặt (một lần)
 
**Chạy trên:** Laptop cá nhân. 

**Yêu cầu:** Đã làm xong mục 2 (có `<username>.key`, `<username>.crt`, `root_ca.crt` trong `~/.tapama-device`).

**Bước 1 - Kiểm tra các lệnh script cần**

```bash
command -v certutil pk12util notify-send step-cli firefox openssl
```

*Kết quả đúng:* in ra 6 đường dẫn. Thiếu `certutil`/`pk12util` -> `sudo pacman -S nss`; thiếu `notify-send` -> `sudo pacman -S libnotify`.
 
**Bước 2 - Đặt các file script vào đúng chỗ**
 
Chép các file được bàn giao:
 
```bash
cp <path-to>/renew.sh <path-to>/renew-check.sh ~/.tapama-device/
mkdir -p ~/.config/systemd/user
cp <path-to>/tapama-cert-notify.service <path-to>/tapama-cert-notify.timer ~/.config/systemd/user/
```
 
- 2 File renew.sh và renew-check.sh thì bỏ vào ~/.tapama-device
- 2 File tapama-cert-notify.service và tapama-cert-notify.timer thì bỏ vào ~/.config/systemd/user/

```bash
chmod 700 ~/.tapama-device/renew.sh ~/.tapama-device/renew-check.sh
chmod 644 ~/.config/systemd/user/tapama-cert-notify.service ~/.config/systemd/user/tapama-cert-notify.timer
```
 
**Bước 3 - Kiểm tra và sửa thông tin cá nhân trong script**
 
Mở từng script và tìm các dòng khai báo ở đầu file:
 
```bash
nano ~/.tapama-device/renew.sh
```
 
Kiểm các giá trị sau là **của bạn**:
 
- **`CN=`** (dòng 3 của `renew.sh`) - phải trùng tên file `.crt`, `.key` của bạn. Script bàn giao đang ghi `vamamurin`. Script tìm chứng chỉ trong Firefox theo tên `Tapama device <CN>` - phải đúng tên đã đặt ở mục 2.5 Bước 1.
- **`PROFILE=`** (dòng 4 của `renew.sh`) - đường dẫn profile Firefox, xem Bước 4.

Làm tương tự với `renew-check.sh`: sửa dòng `CN=` (dòng 5)
 
**Bước 4 - Tìm profile Firefox**
 
Firefox lưu chứng chỉ trong thư mục profile. Script cần biết đúng thư mục này để nạp chứng chỉ mới.
 
```bash
find ~/.config/mozilla/firefox/ ~/.mozilla/firefox/ -maxdepth 1 -name "*.default-release" 2>/dev/null
```
 
*Kết quả:* một đường dẫn dạng `/home/<user>/.config/mozilla/firefox/<abc123xy>.default-release`. Đó là profile đang dùng.
 
- In ra **nhiều** dòng, hoặc không có dòng nào: mở Firefox, gõ `about:profiles` vào thanh địa chỉ -> profile có dòng *"This is the profile in use"* -> mục **Root Directory**.
- Dùng trình duyệt khác Firefox: script bàn giao chỉ làm việc với kho chứng chỉ Firefox. Phần nạp vào trình duyệt phải làm tay (mục 3.2 Bước 6), hoặc tự sửa script.

**Bước 5 - Tạo file mật khẩu `.p12`**
 
```bash
cd ~/.tapama-device
umask 077
openssl rand -base64 24 > p12pass
ls -l p12pass
```
 
- `openssl rand -base64 24`: sinh một chuỗi ngẫu nhiên làm mật khẩu. Không cần nhớ - script tự đọc file này.
- `umask 077`: file sinh ra chỉ mình chủ file đọc được.

*Kết quả đúng:* `-rw-------`.
 
> `p12pass` là bí mật: nếu script lỗi giữa chừng để sót file `.p12` trên đĩa, ai có `p12pass` sẽ mở được file đó và lấy khóa. Không gửi, không sao lưu lên cloud. Lỡ lộ `p12pass` thì tạo lại bằng lệnh trên là đủ. Còn lộ cả `<username>.key` thì gia hạn **không** cứu được (gia hạn giữ nguyên khóa - trời cứu) - phải cấp mới theo mục 2 với khóa mới và báo thu hồi chứng chỉ cũ.
 
**Bước 6 - Bật bộ hẹn giờ**
 
```bash
systemctl --user daemon-reload
systemctl --user enable --now tapama-cert-notify.timer
```
 
- `--user`: làm việc với systemd của riêng bạn, không phải của hệ thống - nên **không** dùng `sudo`.
- `daemon-reload`: bảo systemd đọc lại thư mục cấu hình, nhận ra hai file vừa chép.
- `enable`: tự bật mỗi lần bạn đăng nhập. `--now`: bật luôn ngay bây giờ.
- Chỉ bật **timer**. Service do timer kích hoạt, không bật riêng.

**Bước 7 - Kiểm tra đã chạy**
 
```bash
systemctl --user list-timers tapama-cert-notify.timer
```
 
*Kết quả đúng:* một dòng có cột `NEXT` là đầu giờ kế tiếp (ví dụ `09:00:00`), cột `UNIT` là `tapama-cert-notify.timer`.
 
Thử chạy ngay một lần:
 
```bash
systemctl --user start tapama-cert-notify.service
systemctl --user status tapama-cert-notify.service
```
 
*Kết quả đúng:* trạng thái `inactive (dead)` kèm dòng `Finished` / `Deactivated successfully`, không có chữ `failed`. Service chạy xong rồi tắt - đó là bình thường. Chứng chỉ còn trên 30 ngày thì không có thông báo nào hiện lên - cũng là bình thường.
 
**Bước 8 - Thử thông báo**
 
```bash
env TAPAMA_FAKE_DAYS=3 ~/.tapama-device/renew-check.sh
```
 
- `env TAPAMA_FAKE_DAYS=3`: giả lập "chứng chỉ còn 3 ngày" cho riêng lần chạy này. Không đụng tới chứng chỉ thật. Ngày ghi trong thông báo vẫn là ngày hết hạn thật, TAPAMA_FAKE_DAYS=3 để giả lập mức độ cảnh báo thôi.

*Kết quả đúng:* một thông báo mức **critical** hiện trên màn hình. Không thấy gì -> xem mục 3.3.5.

#### 3.3.3. Lịch nhắc

Timer chạy **mỗi giờ một lần** (vào đầu mỗi tiếng, khi phút và giây bằng 0), và chạy thêm một lần **2 phút sau mỗi lần đăng nhập**. Lỡ lịch do máy tắt hoặc ngủ thì systemd chạy bù ngay khi đăng nhập lại, rồi quay về lịch.

Timer chạy mỗi giờ, nhưng script **chỉ hiện thông báo theo lịch dưới đây**, để không làm phiền:

| Còn lại | Tần suất báo | Mức |
|---|---|---|
| ≥ 30 ngày | Không báo | - |
| 20–29 ngày | 1 lần/ngày | normal |
| 10–19 ngày | 2 lần/ngày | normal |
| 5–9 ngày | 3 lần/ngày | critical |
| < 5 ngày | Mỗi giờ | critical |
| Đã hết hạn | Mỗi giờ (báo phải cấp lại - mục 2) | critical |

- Thời điểm báo gần nhất lưu ở `~/.local/state/tapama/cert-notify.last`. Script dựa vào file này để biết "hôm nay đã báo chưa". Xóa file này thì lần chạy kế tiếp sẽ báo lại ngay

#### 3.3.4. Khi nhận được thông báo

**Chạy trên:** Laptop

```bash
~/.tapama-device/renew.sh
```

Script làm lần lượt (tương ứng mục 3.2):

| Script làm | Tương ứng 3.2 | Bạn làm gì |
|---|---|---|
| Kiểm hạn. Còn trên 30 ngày thì dừng, báo chưa cần gia hạn (muốn gia hạn sớm: `renew.sh --now`). Đã hết hạn thì dừng, báo phải cấp mới | Bước 1 | - |
| Kiểm Firefox đang giữ đúng chứng chỉ hiện tại | Chuẩn bị Bước 3, 6 | Nếu script báo lỗi -> làm theo thông báo |
| Mở tab mới trong **Firefox** tới `https://devca.tapama.cloud/approve` rồi chờ | Bước 3 | Chọn chứng chỉ, đăng nhập Authelia, thấy `Da mo cua so gia han` thì quay lại terminal, nhấn **Enter** |
| Sao lưu `.crt` thành `.crt.bak`, gia hạn bằng `step-cli ca renew` , kiểm serial đã đổi | Bước 2, 4, 5 | - |
| Xóa chứng chỉ cũ trong Firefox, đóng gói `.p12` mới bằng `p12pass`, nạp vào Firefox, xóa `.p12` | Bước 6 | - |
| Báo xong | | **Đóng hẳn Firefox rồi mở lại**, thử vào Wazuh (mục 2.6) |

Sau đó cần làm:

- **Lưu serial mới**: script in ra ở dòng cuối `Xong: serial <SERIAL>, notAfter=…`.
- Vào được Wazuh rồi thì xóa bản sao lưu script để lại:

```bash
rm -f ~/.tapama-device/<username>.crt.bak
```

#### 3.3.5. Xử lý sự cố

**Thông báo nhắc hạn (`renew-check.sh`)**

| Hiện tượng | Kiểm tra | Xử lý |
|---|---|---|
| Không bao giờ thấy thông báo | `systemctl --user list-timers tapama-cert-notify.timer` | Không thấy dòng nào -> làm lại 3.3.2 Bước 6 |
| Timer có chạy nhưng không hiện thông báo | `journalctl --user -u tapama-cert-notify.service -n 20` | Lỗi `notify-send: command not found` -> cài `libnotify`. Lỗi kết nối D-Bus -> chạy `systemctl --user import-environment DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS` rồi thử lại 3.3.2 Bước 8 |
| Thông báo `Device certificate unreadable`, service báo `failed` | `ls -l ~/.tapama-device/*.crt` | `CN=` trong `renew-check.sh` không trùng tên file `.crt` -> sửa theo 3.3.2 Bước 3 |

**Thông báo gia hạn (`renew.sh`)**

| Script báo | Nguyên nhân | Xử lý |
|---|---|---|
| `Chua den han: notAfter=…` | Còn hơn 30 ngày | Không cần làm gì. Muốn gia hạn sớm: `renew.sh --now` |
| `Chung chi DA HET HAN` | Quá 90 ngày | Không gia hạn được - cấp mới theo mục 2 |
| `Firefox dang giu N chung chi ten …` | Firefox có nhiều bản cùng tên | Firefox: View Certificates -> Your Certificates -> xóa các bản thừa, chỉ giữ bản có serial trùng file `.crt` |
| `Firefox giu serial 'khong co', file la …` | `PROFILE=` sai, hoặc Firefox chưa có chứng chỉ tên `Tapama device <CN>` | Kiểm đường dẫn bằng lệnh `find` ở 3.3.2 Bước 4; đúng rồi thì nạp lại `.p12` theo mục 2.5 |
| `Firefox giu serial '<A>', file la <B>` | Firefox đang giữ bản khác file trên đĩa | Nạp lại `.p12` theo mục 2.5 rồi chạy lại |
| `Gia han that bai …` | Chưa xác nhận trên trang approve, quá 10 phút, hoặc đã dùng lượt. Lỗi chi tiết nằm ở dòng `step-cli` ngay phía trên | Chạy lại `renew.sh` |
| `Serial khong doi: bat thuong` | CA trả về chứng chỉ cũ | Không tự xử lý - báo người quản trị |
| `Nap vao Firefox that bai …` | Chứng chỉ **đã gia hạn xong**, chỉ Firefox chưa nhận | Nạp tay theo mục 2.5. **Không** chạy lại `renew.sh` trước khi nạp xong - script sẽ dừng ở bước kiểm serial |
| Báo `Xong` nhưng trình duyệt vẫn dùng bản cũ | Firefox chưa khởi động lại | Đóng **hẳn** Firefox rồi mở lại |

Xem nhật ký các lần chạy nhắc hạn:

```bash
journalctl --user -u tapama-cert-notify.service --since today
```

- `journalctl`: đọc nhật ký của systemd. `-u <tên>`: chỉ xem của service này. `--since today`: chỉ xem từ đầu ngày.

#### 3.3.6. Gỡ bộ script

Khi thôi dùng laptop này, hoặc muốn cài lại từ đầu:

```bash
systemctl --user disable --now tapama-cert-notify.timer
rm ~/.config/systemd/user/tapama-cert-notify.service ~/.config/systemd/user/tapama-cert-notify.timer
systemctl --user daemon-reload
shred -u ~/.tapama-device/p12pass
rm ~/.tapama-device/renew.sh ~/.tapama-device/renew-check.sh
rm -rf ~/.local/state/tapama
```

- `disable --now`: tắt ngay và không tự bật khi đăng nhập nữa.
- `p12pass` là file bí mật nên xóa bằng `shred`; các file còn lại không bí mật, `rm` là đủ.
- Gỡ script **không** thu hồi chứng chỉ. Thôi dùng máy hẳn thì báo người quản trị thu hồi (mục 7).

**Tới đây là việc gia hạn đã ổn thỏa rồi. Quy trình thao tác với web đã hoàn tất**

---

## 4. SSH qua terminal

Thay vì thao tác qua Guacamole (không copy-paste được, giao diện khó dùng), bạn SSH thẳng từ terminal của laptop - dùng được `ssh`, `scp`, `sftp`, VS Code Remote-SSH như bình thường.

**Lưu ý:** Không dùng ssh-key cố định nữa, sử dụng chứng chỉ có hạn là 8 tiếng để ssh, hết hạn thì xin lại.

### 4.1. Luồng hoạt động và nền tảng kỹ thuật

Mục này giải thích mô hình ssh ở mức độ kỹ thuật, không phải là nội dung thao tác mà là cách mô hình hoạt động. Vì mô hình ssh này khá phức tạp so với chứng chỉ web hay chứng chỉ thiết bị trước đó nên có thêm phần này.

> Mục này kể diễn biến theo trình tự gói tin. Phần giải thích **vì sao** từng lớp an toàn (trao đổi khóa, chữ ký, các chốt kiểm, bảng mối đe dọa, mất một thứ thì sao) nằm ở [`../kien-truc/ssh-phan-tich-mat-ma.md`](../kien-truc/ssh-phan-tich-mat-ma.md).


#### 4.1.1. Luồng xin chứng chỉ ssh

**Phần 1. Luồng hoạt động tổng quan**

Để thực hiện các bước trao đổi định danh và cấp phát chứng chỉ, hệ thống thiết lập một kênh truyền thông khép kín nối từ tiến trình `step-cli` trên laptop cá nhân tới dịch vụ cấp phát chứng chỉ `step-ca` (SSH CA — VM 104, địa chỉ `10.0.10.22:9002`) đang được cô lập trong VLAN 10 của hệ thống tapama.

**1. Chuỗi các thành phần trên đường đi**

```plaintext
step-cli (laptop)
    └─► 127.0.0.1:9002 [wstunnel (laptop)]
            └─► Internet
                    └─► Pfsense (:443)
                            └─► Nginx (10.0.10.12:443)
                                    └─► Bastion [wstunnel (10.0.10.20:8022)]
                                            └─► ssh-ca [step-ca (10.0.10.22:9002)]
        └─────────────────────┬─────────────────────┘
          Mã hóa TLS (HTTPS) từ wstunnel tới nginx
└────────────────────────────────────────┬────────────────────────────────────────┘
                Step-cli xin chứng chỉ từ ssh-ca phải mã hóa TLS
```

**2. Cơ chế mã hóa**

Mã hóa TLS có 2 lớp: 1 lớp là vì `step-cli` tới ssh-ca cần được bảo mật, lớp thứ 2 là từ wstunnel tới nginx mã hóa lần 2 vì phải bọc mTLS ở ngoài websocket.

- **Lớp 1: step-cli tới ssh-ca**
  - Tiến trình `step-cli` thiết lập một phiên HTTPS/TLS trực tiếp tới địa chỉ cục bộ `https://127.0.0.1:9002`. Về mặt logic, phiên TLS này kéo dài xuyên suốt từ bộ nhớ của `step-cli` tới tận tiến trình `step-ca` trên VM 104.
  - Trong quá trình bắt tay TLS lõi, `step-cli` xác thực danh tính của máy chủ SSH CA bằng cách kiểm chuỗi chứng chỉ máy chủ có nối về đúng `root_ca.crt` đã lưu trong hồ sơ `tapama-ssh` hay không (root này được xác minh bằng mã băm dấu vân tay - fingerprint - khi bootstrap ở mục 4.6).
  - Toàn bộ dữ liệu nghiệp vụ nhạy cảm (cấu hình OIDC provisioner, ID token, khóa công khai SSH và chứng chỉ SSH được ký trả về) đều nằm gọn bên trong **lớp mã hóa này**. Các thành phần trung gian như Nginx và Bastion chỉ chuyển tiếp các dòng byte đã mã hóa và hoàn toàn không có khả năng giải mã hay đọc trộm nội dung bên trong.
- **Lớp 2: wstunnel tới nginx, sau đó nginx tới bastion và bastion gửi tới ssh-ca**
  - `step-cli` kết nối tới địa chỉ cục bộ `https://127.0.0.1:9002`. Đây là địa chỉ đích do wstunnel tạo ra để nhận luồng bytes vốn đã mã hóa TLS của `step-cli`, bọc thêm một lớp mTLS sử dụng cặp khóa và chứng chỉ thiết bị. Khi gói tin tới nginx, nginx giải mã lớp mTLS này ra để kiểm tra chứng chỉ thiết bị có hợp lệ không.
  - nginx -> bastion: Sau khi nginx giải mã lớp mTLS thì đã hết lớp mã hóa thứ 2. Tiếp theo đó nginx chuyển tiếp luồng websocket (đã mất TLS) vào trong bastion (`10.0.10.20:8022`).
  - bastion -> ssh-ca: wstunnel trên bastion gỡ lớp websocket để khôi phục luồng TLS lõi (lớp mã hóa số 1). Sau đó chuyển tiếp tới ssh-ca (`10.0.10.22:9002`).

**3. Giải thích một vài vấn đề**

- `step-cli` giao tiếp bằng https nên hoàn toàn có thể dùng một tên miền phụ (ví dụ `ssh-ca.tapama.cloud`) để `step-cli` giao tiếp thẳng tới ssh-ca thông qua nginx mà không cần wstunnel. Tuy nhiên nếu làm vậy thì nginx sẽ chuyển tiếp mù ở tầng TCP/SNI và không kiểm tra được chứng chỉ thiết bị. Hoặc một cách khác là sẽ cho nginx giải mã gói TLS này ra và kiểm tra chứng chỉ thiết bị, nhưng nếu làm vậy thì nginx cũng sẽ thấy được các thông tin bí mật như `ID token`. Và kể cả `step-cli` có trình được chứng chỉ máy khách thì đó cũng là TLS đầu-cuối với step-ca, nginx đứng giữa vẫn không kiểm được; vì vậy dùng wstunnel ở đây để gửi mTLS. Vì vậy nên từ `step-cli` tới ssh-ca sẽ mã hóa một lớp TLS để phục vụ cho mục đích chính là xin chứng chỉ. Còn lớp mã hóa thứ 2 này nhằm mục đích dùng wstunnel để trình chứng chỉ thiết bị cho nginx.
- Thiết kế dồn việc này về bastion vì 2 lý do:
  - **Một cửa duy nhất.** SSH và việc xin chứng chỉ SSH dùng chung một đường hầm. Bastion giữ một danh sách đích được phép (`--restrict-to`), và danh sách đó chỉ có 2 đích: `127.0.0.1:22` (để ssh) và `10.0.10.22:9002` (để xin chứng chỉ ssh). Quản lý ở một chỗ thì dễ kiểm.
  - **SSH CA chỉ nhận kết nối từ bastion.** Firewall của VM 104 (`104.fw`) chỉ mở cổng 9002 cho nguồn `10.0.10.20`. Kể cả Nginx cũng không gọi thẳng tới đó được. SSH CA là máy nhạy cảm nhất hệ thống, giữ khóa ký quyền vào mọi máy, nên càng ít máy chạm được tới nó càng tốt.

#### 4.1.2. Diễn biến chi tiết từng bước

**Bước 1: Khởi tạo đường hầm vận chuyển mTLS tạm thời (ssh-login -> wstunnel -> ssh-ca)**

- Thành phần tham gia: file script `ssh-login`, file `ws-prefix`, wstunnel trên laptop, nginx (`10.0.10.12`), wstunnel trên bastion `10.0.10.20`, step-ca trên ssh-ca.
- Chuẩn bị biến môi trường và khởi chạy tiến trình:
  - File script `ssh-login` đọc nội dung tệp `ws-prefix` và tạo ra biến môi trường `WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX` (chỉ có trong tiến trình `ssh-login` và các tiến trình con của nó).
  - `ssh-login` gọi wstunnel chạy nền, lắng nghe ở cổng TCP cục bộ `127.0.0.1:9002`, đích là `wss://ssh.tapama.cloud:443` với tham số chuyển tiếp cổng `-L tcp://127.0.0.1:9002:10.0.10.22:9002`.
- Cơ chế thiết lập đường hầm tại nginx:
  - *Lưu ý thứ tự:* lúc khởi chạy wstunnel chỉ mở cổng nghe `127.0.0.1:9002`. Các bước a, b dưới đây thực sự diễn ra khi `step-cli` kết nối vào cổng này ở Bước 2 (mặc định mỗi kết nối TCP của `step-cli` được chở bằng một đường hầm WebSocket riêng).

**a. Thiết lập kết nối TCP và xác thực thiết bị (mTLS)**

- wstunnel mở kết nối TCP tới địa chỉ WAN tại cổng 443 (được pfsense NAT vào port 443 của nginx) và gửi gói tin TLS ClientHello kèm trường định danh tên miền (SNI) `ssh.tapama.cloud` (`ssh.tapama.cloud:443`). Tại tầng TCP và TLS này, chưa tồn tại khái niệm URL nên prefix chưa được dùng ở đây.
- Nginx gửi yêu cầu xác thực máy khách (`CertificateRequest`). wstunnel client xuất trình chứng chỉ thiết bị (`<username>.crt`) và tạo chữ ký xác thực bằng khóa riêng tương ứng (`<username>.key`) trong thông điệp `CertificateVerify`.
- Nginx kiểm tra chữ ký của Device CA và đối chiếu danh sách thu hồi chứng chỉ (CRL). Nếu thiết bị không có chứng chỉ, chứng chỉ không hợp lệ hoặc bị thu hồi, Nginx vẫn hoàn tất bắt tay TLS nhưng ghi nhận kết quả kiểm là thất bại; khi nhận request HTTP đầu tiên thì trả về mã lỗi HTTP 400 Bad Request và đóng kết nối. Nếu hợp lệ thì đi tiếp. Đến đây là kết thúc quá trình bắt tay mTLS.

**b. Gửi yêu cầu nâng cấp giao thức HTTP**

- Ngay sau khi quá trình bắt tay mTLS ở lượt 1 hoàn tất và hình thành đường hầm mã hóa, wstunnel bắt đầu gửi gói tin ứng dụng đầu tiên vào bên trong đường hầm dưới dạng `HTTP/1.1 GET` và tự động chèn biến môi trường `WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX` mà trước đó được `ssh-login` tạo ra vào đường dẫn:

```plaintext
GET /<prefix>/events HTTP/1.1
Host: ssh.tapama.cloud
Connection: Upgrade
Upgrade: websocket
Sec-WebSocket-Version: 13
Sec-WebSocket-Key: <chuỗi ngẫu nhiên>
Sec-WebSocket-Protocol: v1, authorization.bearer.<JWT ghi đích cần nối tới, ở đây 10.0.10.22:9002>
```

- Nginx giải mã lớp mTLS bên ngoài, đọc tiêu đề HTTP và đối chiếu chuỗi `<prefix>`. Nếu sai hoặc thiếu `<prefix>`, Nginx từ chối với mã HTTP 404 Not Found (nhờ nằm sau lớp mTLS nên `<prefix>` không bị lộ trên Internet và không dò quét được từ bên ngoài). Lưu ý: chặng Nginx → bastion (`10.0.10.20:8022`) trong VLAN 10 là WebSocket **không TLS**, nên ai nghe lén được VLAN 10 sẽ thấy `<prefix>`. Vì vậy `<prefix>` chỉ là lớp phụ; lớp chặn chính là `103.fw` - chỉ `10.0.10.12` được vào cổng 8022.

- Khi `<prefix>` khớp, Nginx gỡ bỏ hoàn toàn lớp TLS vỏ ngoài và chuyển tiếp nguyên khối yêu cầu nâng cấp HTTP sang cổng 8022 của Bastion (`10.0.10.20`). Tại đây, wstunnel server kiểm lại `<prefix>`, đọc đích đến `10.0.10.22:9002` trong tiêu đề `Sec-WebSocket-Protocol` và đối chiếu với danh sách trắng `--restrict-to`, sau đó phản hồi mã `HTTP/1.1 101 Switching Protocols`. Từ thời điểm này, kết nối chấm dứt giao tiếp theo mô hình hỏi-đáp HTTP và chính thức chuyển sang đường ống WebSocket song công (full-duplex), sẵn sàng chuyên chở luồng dữ liệu lõi của `step-cli`.

**Bước 2: Thiết lập phiên TLS từ step-cli đến sshca và tải cấu hình OIDC Provisioner (step-cli -> SSH CA)**

- Thành phần tham gia: file script `ssh-login`, wstunnel, dịch vụ step-ca trên ssh-ca.
- Cơ chế vận hành:
  - `ssh-login` gọi `step-cli` trỏ tới địa chỉ cục bộ `https://127.0.0.1:9002` - wstunnel đang lắng nghe.
  - Luồng dữ liệu của `step-cli` đi vào cổng 9002 trên chính máy laptop được wstunnel đóng gói vào websocket, đi qua nginx, giải mã TLS, tới bastion gỡ websocket và đi tới step-ca trên ssh-ca (`10.0.10.22:9002`).
  - `step-cli` và ssh-ca thực hiện phiên bắt tay TLS độc lập (lớp mã hóa số 1). `step-cli` xác minh danh tính máy chủ SSH CA bằng cách kiểm chuỗi chứng chỉ máy chủ trả về có nối về `root_ca.crt` đã lưu cục bộ (root này được xác minh bằng fingerprint ở mục 4.6). Toàn bộ lưu lượng trao đổi từ bước này trở đi đều nằm trong lớp mã hóa lõi, khiến các nút trung gian như Nginx và Bastion hoàn toàn không thể giải mã hay đọc trộm nội dung.
  - Bên trong kênh TLS lõi, `step-cli` gửi yêu cầu `HTTP GET /provisioners` tới step-ca.
  - Máy chủ step-ca trả về cấu trúc JSON chứa thông tin cấu hình của OIDC provisioner đã khai báo trên hệ thống, bao gồm: địa chỉ cấu hình OIDC của Authelia (`configurationEndpoint` = `https://auth.tapama.cloud/.well-known/openid-configuration`), định danh ứng dụng (`client_id = step-ca-ssh`), `client_secret` (giá trị này trả về cho bất kỳ ai gọi được `/provisioners`, nên **không** thực sự bí mật - an toàn của luồng dựa vào PKCE và việc đăng nhập Authelia, không dựa vào nó) và địa chỉ nhận kết quả (`listenAddress = 127.0.0.1:10000`).
  - `step-cli` mở thẳng địa chỉ cấu hình OIDC đó (không đi qua wstunnel) để lấy các endpoint OIDC (`authorization_endpoint`, `token_endpoint`).

**Bước 3: Khởi tạo cơ chế PKCE và điều hướng trình duyệt (step-cli -> trình duyệt -> authelia)**

- Thành phần tham gia: Tiến trình `step-cli` trên laptop cá nhân, trình duyệt web, authelia.
- Xử lý và mở cổng cục bộ trên laptop:
  - Do `step-cli` là công cụ dòng lệnh nên không có giao diện đăng nhập web để hiển thị web authelia. Nên đến bước này, `step-cli` sẽ gọi trình duyệt ra với đường link xác thực authelia. Cụ thể như sau:
  - `step-cli` sinh ngẫu nhiên một chuỗi bí mật gọi là `code_verifier` và lưu giữ trong ram của tiến trình.
  - `step-cli` tính `code_challenge` băm `code_verifier` thành `SHA256(code_verifier)`.
  - Sau đó `step-cli` mở một máy chủ HTTP nhỏ, với socket TCP lắng nghe trên `127.0.0.1:10000` (lấy từ `listenAddress` ở Bước 2) để nhận kết quả từ trình duyệt.
  - `step-cli` kích hoạt trình duyệt web mở kết nối HTTPS đến authelia (không đi qua wstunnel). Bằng request `HTTP GET /api/oidc/authorization` kèm các tham số truy vấn trên URL:

```plaintext
client_id=step-ca-ssh
response_type=code      (yêu cầu cấp mã biên nhận tạm thời)
scope=openid email profile groups      (yêu cầu cung cấp thông tin định danh và nhóm quyền theo chuẩn OIDC)
redirect_uri=http://127.0.0.1:10000
code_challenge=<chuỗi_băm_SHA256> và code_challenge_method=S256
state=<chuỗi_ngẫu_nhiên_chống_CSRF>
nonce=<chuỗi_ngẫu_nhiên, Authelia ghi lại vào ID token>
```

![Firefox tự động mở lên với link authelia](<../img/authelia-oidc-login.png>)

- Authelia tiếp nhận yêu cầu, ghi nhớ giá trị `code_challenge` gắn liền với phiên xác thực hiện tại trên máy chủ và hiển thị giao diện đăng nhập cho người dùng.

**Bước 4: Xác thực đa yếu tố và chuyển hướng về nội bộ**

- Thành phần tham gia: Người dùng, authelia, trình duyệt web và socket lắng nghe của `step-cli` (`127.0.0.1:10000`).
- Xác thực và cấp phát: Người dùng nhập mật khẩu và xác thực 2 yếu tố, sau đó ấn accept để đồng ý cấp quyền.

![Authelia hỏi đồng ý cấp quyền cho ứng dụng Tapama SSH CA](<../img/authelia-oidc-consent.png>)

- Authelia xác minh thông tin đăng nhập và sinh ra code tạm thời (hiệu lực ngắn, mặc định 1 phút, chỉ có giá trị 1 lần). Và liên kết code này với `code_challenge`.
- Sau đó authelia phản hồi lại trình duyệt mã trạng thái 302 và chuyển hướng sang một địa chỉ khác có dạng `Location: http://127.0.0.1:10000/?code=<authorization_code>&state=<state>`. Đại khái rằng ở đây trình duyệt sẽ request tới URL này với gói tin GET, trong gói tin GET đó có chứa code tạm thời mà authelia trả về cho trình duyệt. Code từ authelia tới trình duyệt đi trong HTTPS, còn từ trình duyệt tới `step-cli` là đi trong nội bộ máy.

![Chuyển hướng về 127.0.0.1:10000](<../img/oidc-redirect-localhost.png>)

- Máy chủ HTTP tạm thời của `step-cli` tiếp nhận request GET, đối chiếu tham số `state`, bóc tách giá trị code lưu vào biến trong RAM, trả về cho trình duyệt một trang HTML tĩnh thông báo xác thực thành công (HTTP 200 OK) và đóng ngay lập tức cổng lắng nghe 10000. (Lúc này nếu load lại trang thêm lần nữa sẽ không có trang đó.)

**Bước 5: Trao đổi code để lấy ID token và xác minh đối chiếu PKCE (step-cli -> authelia)**

- Thành phần tham gia: `step-cli` và authelia.
- `step-cli` mở một kết nối HTTPS trực tiếp tới endpoint cấp phát token của Authelia và gửi yêu cầu `HTTP POST /api/oidc/token` (định dạng `application/x-www-form-urlencoded`) với phần thân gói tin chứa:

```plaintext
grant_type=authorization_code
code=<authorization_code>      (vừa tiếp nhận ở Bước 4)
redirect_uri=http://127.0.0.1:10000
client_id=step-ca-ssh
client_secret=<mật_khẩu_client>      (lấy từ cấu hình provisioner ở Bước 2)
code_verifier=<chuỗi_bí_mật_gốc_trong_RAM>      (sinh ra ở Bước 3)
```

- Authelia trích xuất `code_verifier`, thực hiện phép tính `SHA256(code_verifier)` và đối chiếu với `code_challenge` đã lưu ở Bước 3. Cơ chế PKCE này ngăn chặn kịch bản code bị lọt ra ngoài (lịch sử trình duyệt, extension độc, chương trình khác chiếm cổng 10000) rồi bị dùng để chiếm đoạt phiên, do kẻ tấn công không sở hữu `code_verifier` trong vùng nhớ RAM của `step-cli`. PKCE không chống được mã độc đã chiếm quyền tài khoản trên laptop, vì mã độc đó đọc được cả bộ nhớ của `step-cli` và dùng được ssh-agent.
- Khi xác minh trùng khớp, Authelia hủy hiệu lực của mã code đã sử dụng và trả về gói tin JSON chứa ID Token theo chuẩn JWT (JSON Web Token).
- Phần nội dung (Payload) của JWT ghi rõ các thuộc tính định danh: `email`, `preferred_username`, danh sách nhóm quyền `groups` (`ssh-infra` / `ssh-tenant`), bên phát hành `iss` (`https://auth.tapama.cloud`), đối tượng tiếp nhận `aud` (`step-ca-ssh`), thời hạn sống `exp` (mặc định 1 giờ), và được bảo vệ toàn vẹn bằng chữ ký số RSA (RS256) của Authelia.

**Bước 6: Sinh cặp khóa bất đối xứng SSH và cấp phát chứng chỉ (step-cli -> SSH CA)**

- Thành phần tham gia: Tiến trình `step-cli` và ssh-ca.
- `step-cli` tự sinh ngẫu nhiên một cặp khóa bất đối xứng ssh theo thuật toán ECDSA P-256 trong ram.
- `step-cli` gửi yêu cầu `HTTP POST /1.0/ssh/sign` tới `https://127.0.0.1:9002` tới máy chủ ssh-ca. Phần thân gói tin chứa khóa công khai và ID Token.
- step-ca trên ssh-ca sử dụng khóa công khai RSA của authelia (đã tải sẵn qua chuẩn JWKS lúc khởi động dịch vụ) để kiểm tra chữ ký RS256 trên ID Token, đồng thời xác minh `iss` hợp lệ, `aud` khớp chính xác với `step-ca-ssh`, thời điểm `exp` chưa hết hạn và `groups` có `ssh-infra` hoặc `ssh-tenant`. Nếu request của `step-cli` hợp lệ step-ca sẽ lấy khóa công khai mà `step-cli` gửi lên để tạo thành một bản chứng chỉ có cấu trúc chuẩn OpenSSH (`ecdsa-sha2-nistp256-cert-v01@openssh.com`):
  - **public key:** Khóa công khai mà `step-cli` vừa gửi lên.
  - **principals:** phân quyền, tính từ nhóm Authelia (ví dụ `infra`, `infra:<username>`).
  - **valid:** hạn.
  - **critical options:** Giới hạn địa chỉ IP nguồn được phép sử dụng chứng chỉ này. `source-address 127.0.0.1/32,10.0.10.20/32`, bắt buộc mọi kết nối sử dụng chứng chỉ này đều phải đi qua máy chủ Bastion.
  - **key ID và serial:** Các thông tin định danh để lưu audit. Key ID là `<email>`, cấp serial để thu hồi trong trường hợp khẩn cấp.
- Sau đó step-ca sẽ dùng khóa riêng của SSH CA (`ssh_user_ca_key`, khác với khóa TLS của step-ca) để ký số lên toàn bộ cấu trúc này để tạo thành một bản chứng chỉ.
- ssh-ca trả chứng chỉ đã ký về `step-cli` để lưu vào ssh-agent.
- Sau bước này `step-cli` trên máy đã hoàn tất gửi khóa công khai lên, yêu cầu ssh-ca ký số để tạo thành chứng chỉ số.

**Bước 7: Nạp chứng chỉ vào ssh-agent và giải phóng đường hầm từ step-cli qua wstunnel tới ssh-ca**

- Thành phần tham gia: Tiến trình `step-cli`, tiến trình nền ssh-agent, và tiến trình wstunnel.
- `step-cli` giao tiếp với tiến trình ssh-agent thông qua file Unix domain socket cục bộ (xác định bởi biến môi trường `$SSH_AUTH_SOCK`).
- `step-cli` nạp đồng thời Khóa riêng SSH (từ RAM) và Chứng chỉ SSH thời hạn 8 giờ (vừa nhận ở Bước 6) vào bộ nhớ (RAM) của ssh-agent. Không có khóa riêng nào được ghi xuống ổ cứng của laptop cá nhân.
- Khi script `ssh-login` kết thúc (sau khi `step-cli` hoàn tất), cơ chế dọn dẹp (`trap 'kill "$WS" 2>/dev/null' EXIT`) trong file `ssh-login` sẽ ngắt tiến trình nền wstunnel đã khởi chạy ở Bước 1, đóng cổng cục bộ `127.0.0.1:9002` và kết thúc toàn bộ quy trình.

#### 4.1.3. Luồng kết nối ssh tới máy chủ cụ thể

Sau khi hoàn tất quy trình `ssh-login` ở mục 4.1.2, laptop đã có cặp khóa SSH ECDSA P-256 và chứng chỉ ssh có thời hạn 8h trong bộ nhớ của ssh-agent. Khi người dùng thực thi lệnh kết nối tới một máy chủ cụ thể, toàn bộ lưu lượng sẽ vận hành theo mô hình 2 chặng (`ProxyCommand` kết hợp `ProxyJump`) như sau:

**Phần 1:** Khác với quá trình xin chứng chỉ (vốn cần `step-cli` và trình duyệt), quá trình kết nối SSH thực tế chỉ sử dụng trình khách OpenSSH tiêu chuẩn (`ssh`) phối hợp tự động với wstunnel client thông qua tệp cấu hình `~/.ssh/config`.

**1. Luồng hoạt động**

- Khi chạy lệnh `ssh <tên máy>` (ví dụ `ssh ela`), tiến trình ssh trên laptop sẽ khởi chạy và đọc file `~/.ssh/config` và ánh xạ máy đích thành địa chỉ nội bộ (ví dụ `ela` -> `10.0.30.51`), tiến trình ssh cũng sẽ đọc các tham số khác (ví dụ: `ForwardAgent no`, `UserKnownHostsFile ~/.ssh/known_hosts.tapama`,...). Trong file config, tiến trình ssh sẽ nhận diện được cấu hình máy trung gian tương ứng với từng phân vùng mạng (`tapama-gw-tenant` cho VLAN 30 hoặc `tapama-gw-infra` cho VLAN 10/40), nên ssh sẽ thiết lập kết nối tới bastion trước (ssh tự sinh thêm một tiến trình con `ssh -W 10.0.30.51:22 tapama-gw-tenant` cho chặng này).
- Để kết nối tới bastion, tiến trình ssh (tiến trình con ở trên) thực thi tập lệnh `~/.tapama-device/ws-proxy` được khai báo bên trong `ProxyCommand`. Tập lệnh này nạp chuỗi bí mật từ tệp `ws-prefix` vào biến môi trường `WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX` và khởi chạy tiến trình con wstunnel client ở chế độ nhập/xuất chuẩn (`-L stdio://127.0.0.1:22`). Thay vì mở một cổng TCP cục bộ, toàn bộ luồng dữ liệu đầu ra (stdout) của ssh được truyền trực tiếp trong bộ nhớ sang đầu vào (stdin) của wstunnel.
- Tiến trình wstunnel mở kết nối TCP ra internet tới tên miền `ssh.tapama.cloud:443`. Hai bên thực hiện bắt tay mTLS. Cũng như quy trình xin chứng chỉ ssh: wstunnel xuất trình chứng chỉ thiết bị `<username>.crt` và dùng `<username>.key` ký vào dữ liệu bắt tay (`CertificateVerify`). Ngay sau khi thiết lập đường hầm xong wstunnel client gửi yêu cầu nâng cấp giao thức `HTTP/1.1 GET /<prefix>/...` kèm tiêu đề `Upgrade: websocket` để nâng cấp lên thành websocket. Nginx kiểm tra tính hợp lệ của chứng chỉ thiết bị, đối chiếu danh sách thu hồi (CRL), xác minh chuỗi `<prefix>`, sau đó bóc bỏ lớp mTLS bên ngoài và chuyển tiếp nguyên khối luồng WebSocket nội bộ tới cổng 8022 của máy chủ Bastion (`10.0.10.20`).
- Thiết lập phiên ssh chặng 1 (laptop cá nhân -> bastion): Trên máy chủ Bastion, tiến trình wstunnel tiếp nhận luồng WebSocket tại cổng 8022 và đối chiếu đích yêu cầu (`127.0.0.1:22`) với danh sách trắng `--restrict-to`. Khi hợp lệ, wstunnel gỡ bỏ lớp đóng gói khung dữ liệu WebSocket để khôi phục luồng byte TCP nguyên bản, đồng thời mở một kết nối TCP nội bộ qua giao diện loopback `127.0.0.1` vào cổng 22 của dịch vụ sshd đang lắng nghe trên chính máy chủ Bastion.
- Thiết lập phiên ssh chặng 2 (bastion -> máy đích): Trong phiên chặng 1, laptop xin mở kênh chuyển tiếp `direct-tcpip` tới port 22 của máy đích; sshd bastion kiểm `PermitOpen`, rồi mở kết nối TCP tới port 22 của máy đích và nối kênh này vào kết nối đó. ssh trên laptop khởi tạo một phiên bắt tay ssh thứ 2 hoàn toàn độc lập (độc lập với phiên SSH tới bastion) kéo dài thẳng tới dịch vụ sshd của máy đích. ssh-agent ký xác thực bằng khóa riêng SSH, kèm chính chứng chỉ ssh dài 8h cho tài khoản yêu cầu. Dịch vụ sshd trên máy chủ đích xác thực chữ ký CA, xác định nguồn IP kết nối tới là `10.0.10.20` (khớp với `10.0.10.20/32` trong Critical Options), đối chiếu Principal (`tenant:<username>` hoặc `infra:<username>`) và mở shell cho người dùng.
- **Vì sao `source-address` có hai địa chỉ:** ở chặng 1, sshd của bastion thấy kết nối đến từ `127.0.0.1` (do wstunnel trên chính bastion mở); ở chặng 2, sshd máy đích thấy `10.0.10.20`. Chứng chỉ vì thế ghi `127.0.0.1/32,10.0.10.20/32`. Dùng chứng chỉ từ bất kỳ nguồn nào khác thì sshd từ chối.

Các lớp bọc nhau, mỗi lớp chỉ đúng bên nhận mở được:

```
[ TLS: laptop <-> Nginx ]                           Nginx mở
  [ WebSocket: laptop <-> wstunnel trên bastion ]   wstunnel bastion mở
    [ SSH phiên 1: laptop <-> sshd bastion ]        sshd bastion mở
      [ SSH phiên 2: laptop <-> sshd máy đích ]     chỉ máy đích mở được
```

### 4.2. Cần có trước

| Thứ cần có | Lấy ở đâu |
|---|---|
| Đã xong mục 2, **root nằm trong kho hệ điều hành** (2.4 Bước 2) | `wstunnel` và `step-cli` không dùng kho của trình duyệt |
| Nhóm Authelia `ssh-infra` (máy VLAN 10/40) và/hoặc `ssh-tenant` (máy VLAN 30) | Admin gán |
| Tài khoản Linux tên `<username>` trên các máy đích | Admin tạo |
| Chuỗi bí mật `<PREFIX>` | Admin đưa qua kênh riêng - **không** gửi qua nhóm chat |
| Fingerprint của SSH CA | quản trị viên đọc trên VM 104: `step certificate fingerprint /etc/step-ca-ssh/certs/root_ca.crt` |
| File `known_hosts.tapama` của nhóm | Admin / người đã ghim trước |
| Bộ script `ws-proxy`, `ssh-login` | Được bàn giao |

### 4.3. Cài `wstunnel` và bật ssh-agent

**Chạy trên:** Laptop

**Bước 1 - Cài `wstunnel`**

`wstunnel` phải **cùng phiên bản với server**: ⟨điền phiên bản⟩. Xem phiên bản server bằng `ssh ssh-gw-01 'wstunnel --version'`; lần đầu chưa SSH được thì hỏi quản trị viên. Cài từ AUR hoặc bản phát hành trên GitHub. Tải từ GitHub thì **bắt buộc** đối chiếu `sha256sum` với file checksum đi kèm trước khi dùng: `wstunnel` cầm chứng chỉ thiết bị của bạn, bản bị sửa có thể lấy cắp nó.

```bash
wstunnel --version
```

*Kết quả đúng:* in đúng số phiên bản ở trên.

- Cài từ AUR thì **ghim gói lại**, để lần cập nhật hệ thống sau (`yay -Syu`) không tự nâng lên bản mới, lệch với server. Mở `/etc/pacman.conf`, trong mục `[options]` thêm (hoặc bổ sung vào dòng có sẵn):

```
IgnorePkg = wstunnel
```

- Thay `wstunnel` bằng đúng tên gói đã cài (ví dụ `wstunnel-bin`). Xem tên gói bằng `pacman -Qs wstunnel`.
- Khi server nâng phiên bản, nhóm sẽ báo; lúc đó mới cập nhật `wstunnel` trên laptop.

**Bước 2 - Bật ssh-agent của hệ thống**

ssh-agent là chương trình giữ khóa và chứng chỉ SSH trong bộ nhớ. `ssh-login` nạp chứng chỉ vào đây, `ssh` lấy ra dùng.

Gói `openssh` trên Arch có sẵn ssh-agent chạy dưới systemd của người dùng. Bật một lần:

```bash
systemctl --user enable --now ssh-agent.socket
```

- `systemctl --user`: quản lý dịch vụ của **riêng tài khoản bạn**, không cần `sudo`.
- `enable --now`: bật ngay bây giờ và tự bật lại mỗi lần đăng nhập.
- Lúc đăng nhập, systemd mở sẵn file socket `/run/user/<uid>/ssh-agent.socket`. Lần đầu có chương trình kết nối vào (`ssh`, `ssh-add`, `step-cli`), systemd mới khởi động ssh-agent.
- Cả phiên đăng nhập chỉ có **một** agent, mọi cửa sổ terminal dùng chung: chạy `ssh-login` ở cửa sổ này thì `ssh` ở cửa sổ khác vẫn thấy chứng chỉ.

**Bước 3 - Khai báo biến `SSH_AUTH_SOCK`**

systemd mở agent nhưng **không** báo cho shell biết agent nằm ở đâu. Các chương trình tìm agent qua biến `SSH_AUTH_SOCK`, nên phải tự khai một lần.

Xem đang dùng shell nào:

```bash
echo $SHELL
```

- Nếu ra `/usr/bin/fish` - **fish**, chạy:

```fish
set -Ux SSH_AUTH_SOCK "$XDG_RUNTIME_DIR/ssh-agent.socket"
```

  - `set -Ux`: biến *universal* và *export* - fish tự lưu vào `~/.config/fish/fish_variables`, mọi cửa sổ fish (kể cả mở sau này) đều có. Chạy một lần là đủ, **không** cần ghi vào `config.fish`.
  - Kiểm `~/.config/fish/config.fish` **không** có dòng nào khác đặt `SSH_AUTH_SOCK` (ví dụ `set -gx SSH_AUTH_SOCK …`) - dòng đó sẽ che biến vừa khai.

- Nếu ra `/usr/bin/bash` hoặc `/usr/bin/zsh` - thêm dòng sau vào cuối `~/.bashrc` (bash) hoặc `~/.zshrc` (zsh):

```bash
export SSH_AUTH_SOCK="$XDG_RUNTIME_DIR/ssh-agent.socket"
```

**(Tùy chọn) Cho ứng dụng mở từ launcher** - ví dụ VS Code Remote-SSH mở từ menu ứng dụng, không qua terminal:

```bash
mkdir -p ~/.config/environment.d
echo 'SSH_AUTH_SOCK=${XDG_RUNTIME_DIR}/ssh-agent.socket' > ~/.config/environment.d/ssh-agent.conf
```

- Dấu nháy đơn `' '` giữ nguyên `${XDG_RUNTIME_DIR}` để systemd tự thay khi đọc file.
- Có hiệu lực từ **lần đăng nhập sau**. Kiểm: `systemctl --user show-environment | grep SSH_AUTH_SOCK`.

**Bước 4 - Kiểm tra**

Mở **cửa sổ terminal mới**, chạy lần lượt:

```bash
echo "$SSH_AUTH_SOCK"
```

*Kết quả đúng:* `/run/user/<uid>/ssh-agent.socket` (thường là `/run/user/1000/ssh-agent.socket`).

```bash
systemctl --user is-enabled ssh-agent.socket
```

*Kết quả đúng:* `enabled`.

```bash
ssh-add -l
```

*Kết quả đúng:* `The agent has no identities.` (chưa `ssh-login`) hoặc danh sách khóa.

*Sai:* `Could not open a connection to your authentication agent` - biến `SSH_AUTH_SOCK` chưa đúng (làm lại Bước 3, mở terminal mới) hoặc socket chưa bật (làm lại Bước 2).

**Lưu ý:**

- **Không** thêm `eval $(ssh-agent)` vào file cấu hình shell. Mỗi terminal sẽ có một agent riêng, chứng chỉ nạp ở cửa sổ này không dùng được ở cửa sổ khác; và ssh-agent của systemd tự đứng ngoài khi thấy agent khác đang chạy.
- Đã lỡ chạy `eval $(ssh-agent)` trong một terminal thì đóng terminal đó, mở cái mới.
- `gpg-agent-ssh.socket` (gói `gnupg` bật sẵn) có thể cũng đang mở. Không ảnh hưởng, vì `SSH_AUTH_SOCK` trỏ vào ssh-agent của OpenSSH. Không dùng khóa GPG cho SSH thì tắt cho khỏi nhầm:

```bash
systemctl --user disable --now gpg-agent-ssh.socket
```

### 4.4. Lưu chuỗi bí mật của đường hầm

```bash
cd ~/.tapama-device
umask 077
cat > ws-prefix
```

Sau lệnh `cat > ws-prefix`, terminal đứng chờ: **dán chuỗi `<PREFIX>`**, bấm **Enter**, rồi bấm **Ctrl + D** để kết thúc.

```bash
ls -l ws-prefix
```

- `cat > ws-prefix`: ghi những gì bạn dán vào file `ws-prefix`. Không dùng `echo '<PREFIX>' > ws-prefix` vì cả dòng lệnh, kèm chuỗi bí mật, sẽ bị lưu vào lịch sử shell.
- `umask 077`: file tạo ra sau lệnh này chỉ chủ file đọc được.
- *Kết quả đúng của `ls -l`:* `-rw-------`.
- Thiếu hoặc sai chuỗi này, Nginx trả `404` và đường hầm không mở được.

### 4.5. Đặt các script được bàn giao

Chép `ws-proxy` và `ssh-login` vào `~/.tapama-device/`, rồi cho phép chạy:

```bash
cp <đường-dẫn-tới>/ws-proxy <đường-dẫn-tới>/ssh-login ~/.tapama-device/
chmod 700 ~/.tapama-device/ws-proxy ~/.tapama-device/ssh-login
```

- `ws-proxy`: **bạn không bao giờ chạy tay.** Lệnh `ssh` tự gọi nó (qua `~/.ssh/config`) để mở đường hầm bằng chứng chỉ thiết bị.
- `ssh-login`: bạn chạy **mỗi sáng một lần** để lấy chứng chỉ SSH.

Mở hai file ra, sửa các giá trị sau thành **của bạn** (script bàn giao đang để của `vamamurin`):

| File | Giá trị | Sửa thành |
|---|---|---|
| `ws-proxy` | `CN` (hoặc giá trị mặc định của `TAPAMA_CN`) | Tên file chứng chỉ thiết bị của bạn, không có đuôi `.crt` |
| `ssh-login` | `CN` | Như trên |
| `ssh-login` | `EMAIL` | Email tài khoản Authelia của bạn |

Để sai `CN`, script sẽ tìm `vamamurin.crt` trong máy bạn và báo không thấy file.

### 4.6. Kết nối lần đầu với SSH CA (làm một lần)

`step-cli` cần biết địa chỉ SSH CA và tin chứng chỉ gốc của nó. SSH CA chỉ tới được qua đường hầm, nên phải mở đường hầm tạm thời.

**Chạy trên:** Laptop

Các lệnh trong mục này viết theo cú pháp bash. Dùng fish thì gõ `bash` trước để vào bash, làm xong cả 4 bước rồi gõ `exit` để quay lại.

**Bước 1 - Nạp chuỗi bí mật vào biến môi trường**

```bash
cd ~/.tapama-device
export WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX="$(cat ws-prefix)"
```

- `wstunnel` tự đọc biến này. Dùng biến thay vì ghi trên dòng lệnh để chuỗi bí mật không lộ trong danh sách tiến trình.

**Bước 2 - Mở đường hầm tạm tới SSH CA, chạy nền**

```bash
wstunnel client --log-lvl=off \
  --tls-certificate <username>.crt \
  --tls-private-key <username>.key \
  --tls-verify-certificate \
  -L tcp://127.0.0.1:9002:10.0.10.22:9002 \
  wss://ssh.tapama.cloud:443 &
```

- `--tls-certificate` / `--tls-private-key`: trình chứng chỉ thiết bị cho Nginx.
- `--tls-verify-certificate`: **bắt buộc** - kiểm chứng chỉ của server (mặc định `wstunnel` không kiểm).
- `-L tcp://127.0.0.1:9002:10.0.10.22:9002`: cổng 9002 trên laptop sẽ dẫn thẳng tới SSH CA (10.0.10.22:9002).
- `wss://ssh.tapama.cloud:443`: đi qua cổng HTTPS duy nhất của hệ thống.
- `&` ở cuối: chạy nền, trả lại dấu nhắc lệnh cho bạn gõ tiếp.
- `--log-lvl=off`: tắt thông báo của `wstunnel`. Nếu Bước 3 báo lỗi kết nối, đóng đường hầm (Bước 4) rồi chạy lại Bước 2 **bỏ** `--log-lvl=off` để xem lỗi thật (`400`: chứng chỉ thiết bị; `404`: `ws-prefix`; lỗi chứng chỉ: root chưa vào kho hệ điều hành).

**Bước 3 - Lưu thông tin SSH CA**

```bash
step-cli ca bootstrap --ca-url https://127.0.0.1:9002 --fingerprint '<FINGERPRINT_SSH_CA>' --context tapama-ssh
```

- `--fingerprint`: dấu vân tay gốc của SSH CA ⟨cần điền⟩. `step-cli` chỉ tin CA khi khớp.
- `--context tapama-ssh`: lưu thành một "hồ sơ" riêng tên `tapama-ssh`, không lẫn với cấu hình khác. Gốc của SSH CA chỉ nằm trong hồ sơ này - **không** cài vào kho hệ thống.

*Kết quả đúng:* các dòng báo đã lưu, trong đó có `The root certificate has been saved in …` và `The authority configuration has been saved in …`.

**Bước 4 - Đóng đường hầm tạm**

```bash
jobs
kill %1
unset WSTUNNEL_HTTP_UPGRADE_PATH_PREFIX
```

- `jobs`: liệt kê chương trình đang chạy nền. Dòng `[1]` phải là `wstunnel`; nếu `wstunnel` mang số khác thì thay `%1` bằng số đó.
- `kill %1`: dừng chương trình chạy nền số 1 (`wstunnel` ở Bước 2).
- `unset …`: xóa biến chứa chuỗi bí mật khỏi terminal.
- Đã vào bash từ fish thì gõ `exit` **sau** khi `kill` - thoát bash trước có thể để `wstunnel` tiếp tục chạy.

### 4.7. Khai báo các máy trong `~/.ssh/config`

**Chạy trên:** Laptop

**Bước 1 - Tạo thư mục `.ssh` (nếu chưa có) và mở file cấu hình**

```bash
install -d -m 700 ~/.ssh
nano ~/.ssh/config
```

- `nano`: trình soạn thảo trong terminal. Lưu bằng **Ctrl + O** rồi **Enter**, thoát bằng **Ctrl + X**.

**Bước 2 - Dán khối dưới đây vào đầu file**, thay **mọi** `<username>` bằng username Authelia của bạn:

- `ssh` lấy giá trị **gặp đầu tiên**. File đã có khối `Host *` (áp cho mọi máy) thì khối Tapama phải nằm **trên** nó, nếu không các dòng như `ForwardAgent no` sẽ bị khối `Host *` lấn mất.

```
# --- Tapama: cổng SSH (bastion) ---
Host tapama-gw-infra tapama-gw-tenant ssh-gw-01
    HostName 127.0.0.1
    HostKeyAlias ssh-gw-01
    ProxyCommand ~/.tapama-device/ws-proxy
Host tapama-gw-infra
    User jump-infra
Host tapama-gw-tenant
    User jump-tenant
Host ssh-gw-01
    User <username>

# --- VLAN 10 / 40 (cần nhóm ssh-infra) ---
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
    User <username>

# --- VLAN 30 (cần nhóm ssh-tenant) ---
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
    User <username>

# --- Chung cho mọi máy Tapama ---
Host tapama-gw-* ssh-gw-01 nginx-prod-01 guacamole-01 step-ca-01 ssh-ca-01 mariadb-tenant-01 ela flux cms overleaf
    ForwardAgent no
    UserKnownHostsFile ~/.ssh/known_hosts.tapama
    StrictHostKeyChecking ask
```

Ý nghĩa các phần:

| Dòng | Ý nghĩa |
|---|---|
| `Host <tên>` | Tên tắt bạn gõ sau `ssh`, ví dụ `ssh nginx-prod-01` |
| `HostName 10.0.10.12` | Địa chỉ thật. **Phải là IP, không được đổi sang tên miền** - bastion chỉ cho đi tới đúng danh sách IP |
| `ProxyCommand ~/.tapama-device/ws-proxy` | Cách tới bastion: đi trong đường hầm `wstunnel` |
| `HostName 127.0.0.1` + `HostKeyAlias ssh-gw-01` | Bastion được với tới qua đường hầm nên địa chỉ là "chính máy mình"; `HostKeyAlias` để `ssh` nhớ vân tay theo tên `ssh-gw-01` |
| `User jump-infra` / `jump-tenant` | Tài khoản trung chuyển trên bastion - không có shell, chỉ để chuyển tiếp |
| `ProxyJump tapama-gw-infra` | Đi tới máy đích **qua** bastion bằng tài khoản `jump-infra`. Bastion chỉ chuyển dữ liệu đã mã hóa, không đọc được phiên của bạn |
| `User <username>` | Tài khoản của bạn trên máy đích - mỗi người một tài khoản để truy vết |
| `ForwardAgent no` | Không cho máy từ xa mượn ssh-agent của bạn. **Không được bật** |
| `UserKnownHostsFile ~/.ssh/known_hosts.tapama` | Dấu vân tay các máy Tapama lưu riêng một file |

**Bước 3 - Lưu, thoát, khóa quyền file**

```bash
chmod 600 ~/.ssh/config
```

### 4.8. Ghim dấu vân tay các máy chủ

Mục đích: chắc chắn bạn đang nói chuyện với đúng máy chủ thật, không phải máy giả mạo.

**Cách 1 - Có file `known_hosts.tapama` của nhóm (khuyến nghị)**

```bash
cp <đường-dẫn-tới>/known_hosts.tapama ~/.ssh/known_hosts.tapama
chmod 644 ~/.ssh/known_hosts.tapama
```

Rồi mở lại `~/.ssh/config`, đổi `StrictHostKeyChecking ask` thành `StrictHostKeyChecking yes`.

**Cách 2 - Chưa có file**

Lần đầu SSH vào mỗi máy, terminal hiện:

```
ED25519 key fingerprint is SHA256:xxxxxxxx…
Are you sure you want to continue connecting (yes/no)?
```

So dãy `SHA256:…` với giá trị người quản trị đọc **trên console của chính máy đó** (lệnh `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`). **Chỉ gõ `yes` khi trùng.** Không trùng → gõ `no` và báo nhóm.

- Lần đầu vào một máy đích, bạn bị hỏi **hai lần**: lần đầu cho bastion (`ssh-gw-01`), lần sau cho chính máy đích. Phải so cả hai.
- Ghim đủ các máy thì đổi `StrictHostKeyChecking` thành `yes` như Cách 1, và gửi file `known_hosts.tapama` cho nhóm.

### 4.9. Dùng hằng ngày

**Bước 1 - Lấy chứng chỉ SSH (mỗi sáng một lần)**

```bash
~/.tapama-device/ssh-login
```

Trình duyệt tự mở trang Authelia → mật khẩu + TOTP → bấm đồng ý → quay lại terminal, thấy dòng có chữ `CERT`.

**Bước 2 - (Khi cần) xem chứng chỉ SSH đang có**

```bash
ssh-add -L | grep cert-v01 | head -n 1 > /tmp/tapama-cert.pub
ssh-keygen -L -f /tmp/tapama-cert.pub
```

- Dòng 1: lấy chứng chỉ SSH đầu tiên trong agent, ghi ra file tạm.
- Dòng 2: hiển thị nội dung chứng chỉ.

Đọc kết quả:

| Dòng | Ý nghĩa |
|---|---|
| `Key ID: <email>` | Chứng chỉ của bạn |
| `Valid: from … to …` | Hiệu lực khoảng 8 giờ |
| `Principals: infra, infra:<username>` | Quyền vào máy VLAN 10/40. Có thêm `tenant…` nếu bạn thuộc nhóm `ssh-tenant` |

**Bước 3 - SSH**

```bash
ssh nginx-prod-01
```

Các tên dùng được:

| Tên | IP | Nhóm cần có |
|---|---|---|
| `nginx-prod-01` | 10.0.10.12 | ssh-infra |
| `guacamole-01` | 10.0.10.13 | ssh-infra |
| `step-ca-01` | 10.0.10.21 | ssh-infra |
| `ssh-ca-01` | 10.0.10.22 | ssh-infra |
| `mariadb-tenant-01` | 10.0.40.13 | ssh-infra |
| `ssh-gw-01` (bastion) | 10.0.10.20 | ssh-infra |
| `ela`, `flux`, `cms`, `overleaf` | 10.0.30.51 / .52 / .55 / .56 | ssh-tenant |

Chép file:

```bash
scp bao-cao.txt nginx-prod-01:/tmp/
scp nginx-prod-01:/var/log/nginx/error.log .
```

- Dòng 1: chép **lên** máy chủ. Dòng 2: chép **về** thư mục hiện tại trên laptop.

**Ghi chú:**

- Chứng chỉ SSH hết 8 giờ → `Permission denied` → chạy lại `ssh-login`.
- Chạy `ssh-login` khi chứng chỉ cũ còn hạn thì không được cấp mới. Muốn lấy mới (ví dụ vừa được thêm nhóm): chạy `ssh-login -f` - chỉ gỡ chứng chỉ Tapama khỏi agent rồi xin lại, các khóa SSH khác của bạn (GitHub…) giữ nguyên.
- Phiên SSH bỏ không, mất mạng hoặc laptop ngủ quá khoảng 3 phút sẽ bị bastion cắt (`ClientAliveInterval 60` × `ClientAliveCountMax 3`) - mở lại là được.
- Host Proxmox (10.0.10.11) và Wazuh server (10.0.20.10) **chưa** vào được qua đường này - vẫn quản trị qua web.

### 4.10. Cấp quyền SSH cho quản trị viên mới

Mục này dành cho quản trị viên **đã** SSH được (có nhóm `ssh-infra`), làm cho một người mới. Ví dụ: `vamamurin` đã vào được `nginx-prod-01`, giờ cấp cho Tấn.

Người mới phải đã xong trước: tài khoản Authelia (mục 1), chứng chỉ thiết bị (mục 2), và mục 4.3 → 4.8 trên laptop của họ.

| Việc | Ở đâu | Làm một lần cho |
|---|---|---|
| Thêm nhóm `ssh-infra` / `ssh-tenant` | Authelia (Raspberry Pi) | Mỗi người |
| Tạo tài khoản Linux + file principal | Từng máy đích **và** bastion `ssh-gw-01` | Mỗi người × mỗi máy |

Bastion **không** cần sửa gì cho việc đi qua: tài khoản `jump-infra` / `jump-tenant` nhận theo nhóm (principal `infra` / `tenant`), ai có nhóm là đi qua được. Tài khoản cá nhân trên `ssh-gw-01` chỉ để quản trị chính máy bastion.

**Bước 1 - Thêm nhóm trong Authelia**

**Chạy trên:** Raspberry Pi (Authelia)

Tìm file danh sách người dùng:

```bash
sudo grep -nE '^\s+path:' /opt/authelia/config/configuration.yml
```

Mở file đó, thêm nhóm cho người mới (giữ nguyên các trường đang có):

```yaml
users:
  <username-mới>:
    # ... giữ nguyên các trường hiện có
    groups:
      - 'ssh-infra'      # vào máy VLAN 10/40
      - 'ssh-tenant'     # vào máy VLAN 30 - bỏ dòng này nếu không cần
```

Kiểm cấu hình rồi khởi động lại:

```bash
docker exec authelia authelia validate-config --config /config/configuration.yml
docker restart authelia
```

- `validate-config` phải báo hợp lệ **trước** khi restart. Authelia hỏng là không ai đăng nhập được trang quản trị.
- Restart có thể làm mọi người phải đăng nhập lại trang web.

**Bước 2 - Tạo tài khoản trên từng máy**

**Chạy trên:** Từng máy, SSH vào bằng tài khoản của bạn (ví dụ `ssh nginx-prod-01`)

Kiểm máy đã được đưa vào cơ chế SSH CA chưa:

```bash
ls /etc/ssh/auth_principals/
```

*Kết quả đúng:* thấy file mang tên người đã dùng được (ví dụ `vamamurin`). Báo `No such file or directory` → máy chưa đưa vào, làm theo runbook triển khai SSH CA (mục 8) trước.

Tạo tài khoản:

```bash
U=<username-mới>
ROLE=infra
sudo groupadd -f tapama-$ROLE
id "$U" >/dev/null 2>&1 || sudo useradd -m -s /bin/bash "$U"
sudo usermod -aG tapama-$ROLE "$U"
echo "$ROLE:$U" | sudo tee /etc/ssh/auth_principals/$U
```

| Dòng | Ý nghĩa |
|---|---|
| `U=<username-mới>` | Username Authelia của người mới - **phải trùng đúng** username Authelia, vì chứng chỉ mang principal `infra:<username>` lấy từ đó |
| `ROLE=infra` | `infra` cho máy VLAN 10/40 và `ssh-gw-01`; `tenant` cho `ela`, `flux`, `cms`, `overleaf` |
| `groupadd -f tapama-$ROLE` | Tạo nhóm Linux `tapama-infra` nếu chưa có (`-f`: có rồi thì bỏ qua) |
| `id … \|\| useradd -m -s /bin/bash` | Chưa có tài khoản thì tạo, kèm thư mục nhà và shell bash. Tài khoản **không có mật khẩu** - chỉ đăng nhập được bằng chứng chỉ SSH |
| `usermod -aG tapama-$ROLE` | Đưa vào nhóm `tapama-infra` - nhóm này được `sudo` không hỏi mật khẩu |
| `echo "$ROLE:$U" \| sudo tee …` | Tạo file principal: tài khoản `<username-mới>` chỉ nhận chứng chỉ có principal `infra:<username-mới>` |

Kiểm `sudo` cho nhóm đã có trên máy:

```bash
sudo cat /etc/sudoers.d/90-tapama-$ROLE
```

*Kết quả đúng:* `%tapama-infra ALL=(ALL:ALL) NOPASSWD: ALL` (hoặc `tapama-tenant`). Không có file → máy chưa làm đủ runbook mục 8.1.

Lặp lại Bước 2 cho mọi máy người mới cần vào:

| `ROLE=infra` | `ROLE=tenant` |
|---|---|
| `ssh-gw-01`, `nginx-prod-01`, `guacamole-01`, `step-ca-01`, `ssh-ca-01`, `mariadb-tenant-01` | `ela`, `flux`, `cms`, `overleaf` |

**(Tùy chọn) Làm một lượt cho mọi máy `infra` từ laptop** - chạy trong bash (dùng fish thì gõ `bash` trước):

```bash
U=<username-mới>
for h in ssh-gw-01 nginx-prod-01 guacamole-01 step-ca-01 ssh-ca-01 mariadb-tenant-01; do
  echo "== $h"
  ssh "$h" "sudo groupadd -f tapama-infra && \
    { id $U >/dev/null 2>&1 || sudo useradd -m -s /bin/bash $U; } && \
    sudo usermod -aG tapama-infra $U && \
    echo infra:$U | sudo tee /etc/ssh/auth_principals/$U"
done
```

- Mỗi máy in `== <tên>` rồi `infra:<username-mới>`. Máy nào báo lỗi thì vào máy đó làm tay theo Bước 2.
- Với máy `tenant`: đổi danh sách máy thành `ela flux cms overleaf` và đổi cả ba chữ `infra` thành `tenant`.

**Bước 3 - Người mới kiểm tra**

**Chạy trên:** Laptop của người mới

```bash
~/.tapama-device/ssh-login -f
ssh-add -L | grep cert-v01 | head -n 1 > /tmp/tapama-cert.pub
ssh-keygen -L -f /tmp/tapama-cert.pub
```

*Kết quả đúng:* `Principals` có `infra:<username-mới>` (và `tenant:<username-mới>` nếu có nhóm đó). Không thấy → nhóm Authelia chưa có hiệu lực: mở `https://auth.tapama.cloud/logout`, chạy lại lệnh đầu.

```bash
ssh nginx-prod-01 'id; sudo -n true && echo sudo-ok'
```

*Kết quả đúng:* dòng `id` có `tapama-infra`, dòng cuối `sudo-ok`.

Người cấp quyền xem log trên máy đích:

```bash
sudo journalctl -u ssh --since "-10min" | grep 'Accepted publickey'
```

*Kết quả đúng:* `Accepted publickey for <username-mới> from 10.0.10.20 … ID <email> (serial N) …`.

**Gỡ quyền khi một người rời nhóm**

1. Authelia: bỏ các nhóm `ssh-*` của người đó (như Bước 1) → không xin được chứng chỉ mới.
2. Trên từng máy: `sudo rm /etc/ssh/auth_principals/<username>` → chặn **ngay**, kể cả chứng chỉ còn hạn.
3. Giữ tài khoản Linux để còn truy vết log; muốn xóa hẳn thì `sudo userdel <username>` (giữ thư mục nhà) sau khi đã sao lưu những gì cần.
4. Nếu người đó rời hẳn, thu hồi cả chứng chỉ thiết bị (mục 7).

### 4.11. Đưa một máy mới vào cơ chế SSH

Mục 4.10 cấp quyền cho **người** mới trên các máy đã có sẵn. Mục này là chiều ngược lại: một **máy** mới (VM mới dựng, hoặc máy cũ chưa từng đưa vào) cần SSH được qua bastion. Chi tiết đầy đủ ở runbook triển khai SSH CA, mục 8 và 10.

Một kết nối SSH tới máy đích phải lọt qua **5 chỗ**. Thiếu chỗ nào là hỏng ở chỗ đó:

```
laptop --> bastion ssh-gw-01 --> [pfSense] --> máy mới
           (1) PermitOpen         (3) rule      (4) Proxmox FW của máy mới
           (2) 103.fw chiều ra                  (5) sshd tin SSH CA + tài khoản
```

#### 4.11.1. Máy mới thuộc VLAN nào thì sửa gì

| VLAN của máy mới | Vai trò (`ROLE`) | Đi qua tài khoản bastion | pfSense (3) |
|---|---|---|---|
| VLAN 10 (control plane) | `infra` | `jump-infra` | Không cần - cùng VLAN với bastion |
| VLAN 40 (database) | `infra` | `jump-infra` | Thêm rule `10.0.10.20` → `<IP>:22` |
| VLAN 20 (Wazuh) | `infra` | `jump-infra` | Thêm rule `10.0.10.20` → `<IP>:22`. Wazuh là **máy vật lý**: bỏ Bước 4 của 4.11.2 (không có Proxmox FW), lọc nguồn bằng firewall trên chính máy |
| VLAN 30 (VM khách) | `tenant` | `jump-tenant` | Thêm `<IP>` vào alias `TENANT_VMS` |

- VLAN hoàn toàn mới, hoặc cần một **vai trò mới** (không phải `infra`/`tenant`): phải thêm nhóm Authelia, sửa template của SSH CA, thêm tài khoản `jump-*` mới trên bastion. Việc này làm theo runbook triển khai, không làm theo mục này.
- Trong mục này: `<IP>` là IP máy mới, `<tên>` là tên tắt đặt cho máy, `<vmid>` là VMID trên Proxmox.

#### 4.11.2. Mở đường từ bastion tới máy mới

**Bước 1 - `PermitOpen` trên bastion (1)**

**Chạy trên:** `ssh-gw-01` (`ssh ssh-gw-01`)

```bash
sudo nano /etc/ssh/sshd_config
```

Tìm khối `Match User jump-infra` (hoặc `jump-tenant` nếu `ROLE=tenant`) ở **cuối** file, thêm `<IP>:22` vào cuối dòng `PermitOpen`:

```
Match User jump-infra
    AllowTcpForwarding local
    PermitOpen 10.0.10.12:22 10.0.10.13:22 10.0.10.21:22 10.0.10.22:22 10.0.40.13:22 <IP>:22
```

Kiểm rồi nạp lại:

```bash
sudo sshd -t && sudo systemctl reload ssh
sudo sshd -T -C user=jump-infra,addr=127.0.0.1,host=localhost | grep -i '^permitopen'
```

- `sshd -t`: kiểm cú pháp. Không in gì là đúng. Có lỗi thì **không** reload.
- Dòng cuối phải có `<IP>:22`.
- Phải ghi **IP**, không ghi tên miền: `PermitOpen` so đúng chuỗi mà laptop gửi lên.

**Bước 2 - Firewall chiều ra của bastion (2)**

**Chạy trên:** Host Proxmox (`10.0.10.11`)

```bash
nano /etc/pve/firewall/103.fw
```

Thêm `<IP>` vào danh sách `-dest` của đúng dòng:

```
OUT ACCEPT -dest 10.0.10.12,10.0.10.13,10.0.10.21,10.0.10.22,10.0.40.13,<IP> -p tcp -dport 22 # jump-infra - khop PermitOpen
```

- `ROLE=tenant` thì sửa dòng `# jump-tenant`.
- Dòng này là **bản sao ở tầng mạng của `PermitOpen`**: sửa một bên thì phải sửa bên kia.
- Proxmox tự áp dụng file sau vài giây, không cần restart.

**Bước 3 - pfSense (3) - chỉ khi máy mới không ở VLAN 10**

**Chạy trên:** Giao diện web pfSense → *Firewall → Rules → VLAN10*

| `ROLE` | Làm gì |
|---|---|
| `tenant` (VLAN 30) | *Firewall → Aliases* → sửa alias `TENANT_VMS`, thêm `<IP>`. Rule `ssh-gw → VM khách` đã có sẵn |
| `infra` (VLAN 40, 20) | Thêm rule: Proto `TCP`, Nguồn `10.0.10.20`, Đích `<IP>` cổng `22`, mô tả `ssh-gw → <tên> (SSH)` |

Lưu xong: **backup cấu hình pfSense, bật mã hóa** khi backup.

**Bước 4 - Proxmox Firewall của máy mới (4)**

**Chạy trên:** Host Proxmox

```bash
nano /etc/pve/firewall/<vmid>.fw
```

Trong `[RULES]`, thêm:

```
IN ACCEPT -source 10.0.10.20 -p tcp -dport 22 # ssh-gw -> sshd
```

- Máy khách (VLAN 30) **giữ nguyên** rule cho Guacamole (`-source 10.0.10.13`) nếu đang có.
- Có rule cổng 22 **không ghi nguồn** thì sửa thành `-source 10.0.10.11` (chỉ host Proxmox, cho đường break-glass).

**Bước 5 - Kiểm đường mạng**

**Chạy trên:** `ssh-gw-01`

```bash
nc -zv -w 3 <IP> 22
```

*Kết quả đúng:* `succeeded`. Ra `timed out` → xem lại Bước 2, 3, 4.

#### 4.11.3. Cấu hình sshd trên máy mới (5)

**Chạy trên:** Máy mới, vào bằng đường đang có: console noVNC của Proxmox, hoặc SSH từ host Proxmox bằng khóa cloud-init.

Mở sẵn **một phiên dự phòng** (console) trong suốt mục này, để còn sửa nếu `sshd` bị cấu hình sai.

**Bước 1 - Lấy khóa công khai của SSH CA**

Trên laptop của bạn, in khóa từ một máy đã đưa vào:

```bash
ssh nginx-prod-01 cat /etc/ssh/tapama_user_ca.pub
```

Kết quả là một dòng bắt đầu bằng `ecdsa-sha2-nistp256 …`. Khóa này **công khai**, chép qua đâu cũng được.

Trên máy mới:

```bash
echo '<dòng khóa vừa in>' | sudo tee /etc/ssh/tapama_user_ca.pub
sudo chmod 644 /etc/ssh/tapama_user_ca.pub
ssh-keygen -lf /etc/ssh/tapama_user_ca.pub
```

*Kết quả đúng:* dòng `SHA256:…` trùng với kết quả cùng lệnh chạy trên `nginx-prod-01`.

**Bước 2 - Thư mục principal và quyền sudo cho nhóm**

```bash
ROLE=infra
sudo install -d -m 755 /etc/ssh/auth_principals
sudo groupadd -f tapama-$ROLE
echo "%tapama-$ROLE ALL=(ALL:ALL) NOPASSWD: ALL" | sudo tee /etc/sudoers.d/90-tapama-$ROLE >/dev/null
sudo chmod 440 /etc/sudoers.d/90-tapama-$ROLE
sudo visudo -cf /etc/sudoers.d/90-tapama-$ROLE
```

- `ROLE=tenant` cho máy VLAN 30.
- `visudo -cf`: kiểm cú pháp file sudo. *Kết quả đúng:* `parsed OK`. File sudo sai cú pháp có thể khóa luôn quyền `sudo` trên máy.

**Bước 3 - Cho sshd tin chứng chỉ do SSH CA ký**

```bash
sudo nano /etc/ssh/sshd_config.d/10-tapama-ca.conf
```

Nội dung:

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

- `TrustedUserCAKeys`: tin chứng chỉ do SSH CA ký.
- `AuthorizedPrincipalsFile …/%u`: tài khoản nào nhận principal nào đọc trong file mang tên tài khoản đó.
- **Máy khách (VLAN 30):** nếu Guacamole đang đăng nhập vào máy này bằng **mật khẩu**, bỏ dòng `PasswordAuthentication no` - nếu không, khách thuê mất đường vào qua `portal`.

```bash
sudo sshd -t && sudo systemctl reload ssh
```

Ở bước này đường cũ (khóa tĩnh, mật khẩu của Guacamole) **vẫn chạy song song**; chưa tắt gì.

**Bước 4 - Tạo tài khoản cho từng quản trị viên**

Làm theo **mục 4.10, Bước 2** cho từng người cần vào máy này (kể cả chính bạn), với `ROLE` của máy.

#### 4.11.4. Khai báo trên laptop và kiểm thử

**Bước 1 - Thêm máy vào `~/.ssh/config`** (của **mọi** quản trị viên)

Thêm một khối `Host` trong nhóm tương ứng ở mục 4.7, và thêm `<tên>` vào **hai** dòng gom nhóm - dòng có `ProxyJump` và dòng `# --- Chung cho mọi máy Tapama ---`. Ví dụ máy VLAN 40 tên `redis-01`, IP `10.0.40.14`:

```
Host redis-01
    HostName 10.0.40.14
Host nginx-prod-01 guacamole-01 step-ca-01 ssh-ca-01 mariadb-tenant-01 redis-01
    ProxyJump tapama-gw-infra
    User <username>
...
Host tapama-gw-* ssh-gw-01 nginx-prod-01 guacamole-01 step-ca-01 ssh-ca-01 mariadb-tenant-01 redis-01 ela flux cms overleaf
```

Thiếu `<tên>` ở dòng `ProxyJump` thì `ssh` đi thẳng (không qua bastion) và treo; thiếu ở dòng "Chung" thì vân tay lưu sai file.

**Bước 2 - Ghim vân tay**

Trên console máy mới:

```bash
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

So với dãy `SHA256:…` khi SSH lần đầu (mục 4.8). Trùng mới gõ `yes`, rồi gửi lại `known_hosts.tapama` cho nhóm.

**Bước 3 - Kiểm**

```bash
ssh <tên> 'id; sudo -n true && echo sudo-ok'
```

*Kết quả đúng:* dòng `id` có `tapama-infra` (hoặc `tapama-tenant`), dòng cuối `sudo-ok`.

| Lỗi | Hỏng ở |
|---|---|
| `stdio forwarding failed` | (1) `PermitOpen` thiếu `<IP>:22`, hoặc `~/.ssh/config` ghi tên miền thay IP |
| Treo rồi `Connection timed out` | (2), (3) hoặc (4) - chạy lại `nc` ở 4.11.2 Bước 5 |
| `Permission denied (publickey)` | (5) - thiếu `tapama_user_ca.pub`, file `10-tapama-ca.conf`, tài khoản, hoặc file principal |

#### 4.11.5. Tắt đường khóa tĩnh (khi đã chạy ổn)

Chỉ làm khi mọi quản trị viên cần vào máy đều đã SSH được theo 4.11.4. Mở sẵn console trước khi làm.

Thêm vào cuối `/etc/ssh/sshd_config.d/10-tapama-ca.conf`:

```
AuthorizedKeysFile none
```

- Từ đây máy **chỉ** nhận chứng chỉ SSH, không nhận khóa trong `authorized_keys` nữa.

Nếu `<vmid>.fw` có rule SSH từ host Proxmox (`-source 10.0.10.11`), giữ đường break-glass bằng cách thêm vào **cuối** `/etc/ssh/sshd_config` (không phải file trong `sshd_config.d/`):

```
# --- Tapama break-glass: phai nam cuoi file ---
Match Address 10.0.10.11
    AuthorizedKeysFile .ssh/authorized_keys
```

**Máy khách (VLAN 30)** còn dùng Guacamole thì thêm vào **cuối** `/etc/ssh/sshd_config` khối cho đường của khách thuê:

```
# --- Duong cua khach thue qua Guacamole: phai nam cuoi file ---
Match Address 10.0.10.13
    AuthorizedKeysFile .ssh/authorized_keys
    # PasswordAuthentication yes     # chi bat neu Guacamole dang nhap bang mat khau
```

Kiểm rồi nạp lại:

```bash
sudo sshd -t
sudo sshd -T -C user=<username>,addr=10.0.10.20,host=x | grep -i '^authorizedkeysfile'
sudo systemctl reload ssh
```

*Kết quả đúng của dòng giữa:* `authorizedkeysfile none`.

Thử lại từ laptop (`ssh <tên>`), từ host Proxmox (`ssh sysadmin@<IP>` nếu có break-glass), và một phiên qua `portal` với máy khách. Cả ba phải vào được.

---

## 5. Tổng kết: việc định kỳ

| Việc | Chu kỳ | Tự động? | Bạn làm gì |
|---|---|---|---|
| Đăng nhập trang quản trị | Mỗi phiên Authelia | - | Mật khẩu + TOTP |
| Chứng chỉ SSH | 8 giờ | Không | `ssh-login` mỗi sáng |
| Chứng chỉ thiết bị | 90 ngày | Có nhắc khi còn < 30 ngày (timer mỗi giờ, tần suất theo 3.3.3) | Gia hạn theo mục 3.2 (hoặc script) |
| Chứng chỉ HTTPS của server | 30 ngày | **Có** - certbot trên Nginx tự gia hạn | Không cần làm gì |

**Một chu kỳ đầy đủ:**

1. Cấp chứng chỉ thiết bị (mục 2) - một lần cho mỗi laptop.
2. Dùng hằng ngày: web (mục 2.6) và SSH (mục 4.9).
3. Chứng chỉ HTTPS của server do phía server tự gia hạn - laptop không làm gì.
4. Khi chứng chỉ thiết bị còn dưới 30 ngày, máy nhắc theo lịch ở 3.3.3 → gia hạn (mục 3). Chứng chỉ mới có hạn 90 ngày; bản cũ tự hết hiệu lực khi tới hạn của nó.
5. Dùng tiếp - quay lại bước 2.

**Kiểm tra chứng chỉ HTTPS của server (khi nghi ngờ):**

```bash
echo | openssl s_client -connect auth.tapama.cloud:443 -servername auth.tapama.cloud 2>/dev/null | openssl x509 -noout -issuer -enddate
```

- `openssl s_client -connect …`: kết nối HTTPS tới trang và lấy chứng chỉ server gửi về. `echo |` để lệnh kết nối xong thì thoát ngay.
- `2>/dev/null`: ẩn các dòng thông báo kỹ thuật.
- `openssl x509 -noout -issuer -enddate`: chỉ in người cấp và ngày hết hạn.

*Kết quả đúng:* issuer là `Tapama Intermediate CA`, `notAfter` còn ở tương lai. Thay `auth` bằng `wazuh`, `proxmox`… để kiểm trang khác.

> Trình duyệt bỗng báo chứng chỉ server hết hạn hoặc không tin cậy → **sự cố phía server**. Báo nhóm, **không** bấm bỏ qua cảnh báo.

---

## 6. Sự cố thường gặp

| Hiện tượng | Nguyên nhân hay gặp | Cách xử lý |
|---|---|---|
| Trình duyệt cảnh báo "kết nối không an toàn" | Chưa tin root, hoặc trình duyệt dùng kho riêng | Mục 2.4 Bước 2 và 4 |
| `400 No required SSL certificate was sent` | Chưa nạp `.p12`, chọn nhầm chứng chỉ, trình duyệt nhớ lựa chọn cũ | Kiểm mục *Your certificates*; đóng hẳn và mở lại trình duyệt |
| `400 The SSL certificate error` | Chứng chỉ thiết bị hết hạn hoặc bị thu hồi | `openssl x509 -in <username>.crt -noout -enddate`. Còn hạn → báo nhóm |
| Authelia báo sai mã TOTP dù gõ đúng | Đồng hồ laptop / điện thoại lệch | `timedatectl` phải `synchronized: yes` |
| Gia hạn báo `403` | Chưa mở cửa sổ duyệt, quá 10 phút, hoặc đã dùng một lần | Mở lại `https://devca.tapama.cloud/approve` |
| Gia hạn báo chứng chỉ đã hết hạn | Quá 90 ngày | Làm lại mục 2 |
| `ssh` báo lỗi `404` từ wstunnel | Thiếu / sai file `ws-prefix` | Mục 4.4 |
| `ssh` báo lỗi xác minh chứng chỉ (`certificate`, `UnknownIssuer`) | Root chưa vào kho hệ điều hành, hoặc đang đặt biến `SSL_CERT_FILE` | `trust list \| grep -i tapama`; chạy `unset SSL_CERT_FILE` |
| `wstunnel: command not found` | Chưa cài | Mục 4.3 Bước 1 |
| `ssh-login` không mở trình duyệt / báo lỗi context | Chưa làm mục 4.6 | Làm lại mục 4.6 |
| `ssh-login` xong nhưng `Principals` trống, hoặc step báo `invalid group` | Tài khoản Authelia chưa thuộc nhóm `ssh-infra` / `ssh-tenant` | Báo quản trị viên gán nhóm, rồi `ssh-login -f` |
| `Permission denied (publickey)` | Chưa `ssh-login`, chứng chỉ SSH quá 8 giờ, thiếu nhóm | Mục 4.9 Bước 2: xem `Valid` và `Principals` |
| `stdio forwarding failed` | `HostName` bị đổi sang tên miền, đi nhầm cổng (infra ↔ tenant), máy không có trong danh sách | Kiểm `~/.ssh/config` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | Máy chủ được dựng lại - **hoặc bị giả mạo** | **DỪNG.** Báo nhóm. Không tự xóa dòng trong `known_hosts.tapama` khi chưa được xác nhận |

---

## 7. An toàn thiết bị, mất máy, đổi máy

### 7.1. Bảo vệ laptop

- Mã hóa toàn ổ đĩa (LUKS trên Linux, FileVault trên macOS, BitLocker trên Windows).
- Đặt mật khẩu chính (Primary Password) cho trình duyệt nếu trình duyệt hỗ trợ - không có nó, khóa thiết bị trong kho của trình duyệt có thể bị lấy ra.
- Khóa thiết bị chỉ nằm ở `~/.tapama-device/` và trong trình duyệt. Không sao lưu lên cloud, không chép sang máy khác.
- Khóa màn hình khi rời máy.

### 7.2. Mất máy hoặc nghi lộ khóa

**Báo nhóm NGAY**, kèm CN của thiết bị. Phía quản trị sẽ:

1. Thu hồi chứng chỉ thiết bị theo serial trong sổ đăng ký.
2. Khởi động lại Nginx và wstunnel để cắt mọi phiên đang mở.
3. Chặn chứng chỉ SSH đang dùng.
4. Đổi mật khẩu và TOTP Authelia của bạn.

Có laptop mới → làm lại mục 2.

### 7.3. Thôi dùng một laptop

1. Báo nhóm thu hồi chứng chỉ của máy đó.
2. Trên máy cũ:

```bash
shred -u ~/.tapama-device/*
```

3. Xóa chứng chỉ `Tapama device <username>` trong trình duyệt.
4. Tắt bộ hẹn giờ nhắc gia hạn (theo hướng dẫn của script bàn giao).

---

## Phụ lục A - Các file trên laptop

| File | Quyền | Bí mật? |
|---|---|---|
| `~/.tapama-device/` (thư mục) | 700 | - |
| `<username>.key` | 600 | **Có** |
| `ws-prefix` | 600 | **Có** |
| `<username>.crt`, `<username>.csr`, `root_ca.crt` | 600 | Không |
| `ws-proxy`, `ssh-login` (và script gia hạn) | 700 | Không |
| `~/.ssh/config` | 600 | Không |
| `~/.ssh/known_hosts.tapama` | 644 | Không - chia sẻ được trong nhóm |

## Phụ lục B - Giải thích nhanh các ký hiệu trong lệnh

| Ký hiệu | Ý nghĩa | Ví dụ |
|---|---|---|
| `~` | Thư mục nhà của bạn | `~/.tapama-device` = `/home/<tên>/.tapama-device` |
| `.` | Thư mục hiện tại | `cp file.crt .` = chép vào đây |
| `sudo` | Chạy lệnh với quyền quản trị; hỏi mật khẩu **của bạn** trên máy đó | `sudo trust anchor …` |
| `\|` | Đưa kết quả lệnh trái làm đầu vào lệnh phải | `… -pubkey \| openssl sha256` |
| `>` | Ghi kết quả ra file (ghi đè nếu file đã có) | `openssl rand -base64 24 > p12pass` |
| `\` cuối dòng | Lệnh còn tiếp ở dòng dưới - cả khối là một lệnh | Lệnh ký ở A5 |
| `&` cuối lệnh | Chạy nền, trả lại dấu nhắc ngay | `wstunnel … &` |
| `$(lệnh)` | Thay bằng kết quả của lệnh bên trong | `NODE=$(hostname)` |
| `$TÊN` | Giá trị của biến | `$USER` = tên đăng nhập của bạn |
| `'…'` / `"…"` | Nháy đơn giữ nguyên mọi ký tự; nháy kép vẫn thay `$biến` | `'<PREFIX>'` |
| `<…>` | **Chỗ cần thay** bằng giá trị thật - bỏ cả dấu `< >` | `<username>` → `vamamurin` |
| `#` đầu dòng | Chú thích, máy bỏ qua | |
| Quyền `600` / `700` | `600`: chỉ chủ file đọc/ghi. `700`: chỉ chủ thư mục vào được | `-rw-------`, `drwx------` khi `ls -l` |
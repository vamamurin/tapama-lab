# Runbook — PnetLab (VM 1010): dọn dung lượng và commit phiên bản mới của máy

> **Phiên bản:** 1.0 — 03/11/2026 · **Trạng thái (cập nhật 04/12/2026):** đã áp dụng trên hệ thống thật.
> **Liên quan:** [`pnetlab.md`](pnetlab.md) bản 1.6 (mục 0.4 bẫy #1–#2, mục 7.3–7.4); [`../02-ban-giao-bo-sung-v2.3.md`](../02-ban-giao-bo-sung-v2.3.md) (3.2: dọn snapshot `fresh-import`, `pre-501`, `pre-5311`).
> **Quy ước:** như các runbook trước — **⚠️ Cần kiểm** là điểm chưa xác minh được trên bản PNETLab 5.3.11 thật. Script ở [`scripts/pnetlab/`](../../scripts/pnetlab/) đã chạy thử trên cây thư mục `/opt/unetlab` giả lập (qemu-img 8.2) — không phải trên PNETLab.
> **Ký hiệu:** `<pod>` là số POD của user (admin thường là `0`); `<lab-id>` là UUID của lab; `<node-id>` là số node (chuột phải node để xem).

---

## 0. PnetLab hoạt động thế nào

### 0.1 Dòng họ: vì sao mọi thứ nằm trong `/opt/unetlab`

**UNetLab** (Unified Networking Lab, Andrea Dainese) → đổi tên và phát triển tiếp thành **EVE-NG** (bản Community miễn phí, Pro trả phí) → **PNETLab** dựng trên nền EVE-NG Community, thêm Lab Store, quản lý nhiều lab đang chạy, Node Commit trên web, giới hạn RAM/CPU theo user. Vì cùng gốc nên PNETLab vẫn giữ tên thư mục `/opt/unetlab`, wrapper `unl_wrapper` và đuôi file lab `.unl` — tài liệu EVE-NG về đường dẫn và đặt tên image phần lớn dùng được cho PNETLab.

### 0.2 Các tầng

```
 Host Proxmox (tapamanode1)
 └─ VM 1010 pnetlab-01 — Ubuntu 18.04 + kernel PNETLab, đĩa thin 100 GiB trên local-lvm
    ├─ Web (Apache + PHP, phần /store là Laravel)  ── người dùng bấm Start/Stop/Wipe/Commit
    ├─ /opt/unetlab/wrappers/  unl_wrapper, iol_wrapper, qemu_wrapper, dynamips_wrapper
    │      web gọi wrapper → wrapper dựng mạng và chạy tiến trình của node
    └─ Node = một tiến trình Linux trong VM 1010:
         IOL ........ chạy thẳng binary Cisco (i86bi_*.bin) như một chương trình Linux
         Dynamips ... trình giả lập phần cứng router Cisco đời cũ (CPU MIPS) chạy file .image
         QEMU/KVM ... máy ảo thật (ảo hóa lồng — cần nested trên host): Kali, Windows, pfSense...
         Docker ..... container (image tải từ Store)
         VPCS ....... PC giả siêu nhẹ, chỉ ping/ip
    Mạng: mỗi đường nối trong lab = một Linux bridge trong VM 1010; mỗi cổng node = một tap.
          pnet0 = Cloud0 (bridge ra NIC thật — đã khóa bằng macfilter), pnet_nat = mạng NAT 10.0.137.0/24.
```

### 0.3 Các loại node và "addons"

"Addons" là kho image node, chia theo loại — PNETLab chỉ nhìn thấy image đặt đúng thư mục, đúng quy ước tên.

| Loại | Là gì | Image nằm ở | Trạng thái riêng của node (trong `tmp/`) | Lưu "phiên bản mới" bằng |
|---|---|---|---|---|
| **IOL** | IOS on Linux — binary Cisco chạy như tiến trình Linux, rất nhẹ (~256–512 MB) | `addons/iol/bin/*.bin` (+ file license `iourc`) | `nvram_000NN` = cấu hình đã `write memory` | `write mem` + **Export CFG** (lưu cấu hình vào lab). Không có "commit image" |
| **Dynamips** | Giả lập phần cứng router 3725/7200 — ăn CPU, nhớ đặt idle-pc | `addons/dynamips/*.image` | file nvram/config | Như IOL |
| **QEMU** | Máy ảo đầy đủ | `addons/qemu/<tiền-tố>-<tên>/<đĩa>.qcow2` | **overlay** `<đĩa>.qcow2` (mục 0.5) | **Node Commit** (mục 3) |
| **Docker** | Container | trong Docker (`/var/lib/docker`) | lớp ghi của container | Node Commit |
| **VPCS** | PC giả | có sẵn | gần như không có | Không cần |

Quy ước tên QEMU (giống EVE-NG):

- **Tiền tố thư mục** quyết định template — tức thiết bị hiện trong danh sách nào, RAM/CPU/NIC mặc định ra sao: `linux-` (Kali, Metasploitable), `win-` (Windows client), `winserver-` (Windows Server), `pfsense-`, `vios-`… Sau dấu `-` đầu tiên là tên tự đặt: `linux-kali-large-2019.3`. Template là file YAML trong `/opt/unetlab/html/templates/intel/` (máy AMD: `amd/`). ⚠️ kiểm bằng `ls` trên 5.3.11.
- **Tên file đĩa** quyết định bus: `hda.qcow2` (IDE), `virtioa.qcow2` (virtio), `sataa.qcow2`, `scsia.qcow2`; đĩa thứ hai là `hdb`/`virtiob`… Đổi tên file là đổi bus — Windows không có driver virtio sẽ không boot.
- Thêm/sửa image xong luôn chạy `/opt/unetlab/wrappers/unl_wrapper -a fixpermissions`.

### 0.4 Thư mục

```
/opt/unetlab/
├─ addons/
│  ├─ qemu/<tiền-tố>-<tên>/virtioa.qcow2 | hda.qcow2   image gốc QEMU — CHỈ ĐỌC khi node chạy
│  ├─ iol/bin/*.bin, iourc                             image IOL + license
│  └─ dynamips/*.image                                 image Dynamips
├─ labs/…/*.unl            file lab (XML): node, đường nối, node nào dùng image nào — nhỏ
├─ tmp/<pod>/<lab-id>/<node-id>/   trạng thái chạy của từng node — THƯỜNG LÀ CHỖ PHÌNH NHẤT
├─ html/                   giao diện web + templates/
└─ wrappers/               unl_wrapper và các wrapper
/var/lib/docker/           image Docker (nút "Get" trong Store đổ vào đây)
/opt/qemu*/                binary QEMU các phiên bản (qemu-img: /opt/qemu/bin/qemu-img)
```

### 0.5 Image gốc + overlay: Start, Stop, Wipe, Commit

Node QEMU **không bao giờ ghi vào image gốc**. Lần Start đầu tiên, PNETLab tạo một file qcow2 rỗng trong `tmp/<pod>/<lab-id>/<node-id>/` có *backing file* trỏ tới image gốc (copy-on-write):

```
 addons/qemu/linux-kali-large-2019.3/virtioa.qcow2   (gốc, chung cho mọi node Kali)
        ▲ đọc phần chưa đổi          ▲                    ▲
 tmp/0/<lab A>/3/virtioa.qcow2   tmp/0/<lab A>/7/…   tmp/1/<lab B>/2/…   (overlay — chỉ chứa phần đã đổi)
```

| Thao tác | Điều gì xảy ra với file |
|---|---|
| **Start** | Chưa có overlay thì tạo; có rồi thì chạy tiếp từ trạng thái cũ |
| **Stop** | Giết tiến trình QEMU — như rút điện. Overlay giữ nguyên. Muốn sạch: tắt từ bên trong máy trước |
| **Wipe** | Xóa thư mục node trong `tmp/` → node về đúng trạng thái image gốc. Với IOL/Dynamips: mất cấu hình đã `write mem` (trừ khi đã Export CFG) |
| **Node Commit** | Đưa trạng thái overlay thành image — 3 lựa chọn ở mục 3.1 |

Hệ quả cho dung lượng:

- Overlay **chỉ phình, không tự co**: xóa file bên trong Kali/Windows không trả chỗ cho overlay. Cách duy nhất để thu lại là **Wipe** (hoặc commit rồi Wipe).
- Mỗi node một overlay; 3 node Windows từ cùng một gốc = 1 gốc + 3 overlay, không phải 3 bản đầy đủ.
- Image gốc bị sửa (commit vào gốc, đổi tên, xóa) trong khi còn overlay dựa trên nó → các overlay đó **hỏng** (đĩa ảo lẫn dữ liệu cũ/mới).

### 0.6 Chuỗi trả chỗ về Proxmox

```
 Wipe/xóa file trong VM 1010 ──► fstrim trong VM 1010 ──► discard=on trên đĩa VM 1010 ──► thin pool pve/data giảm
                                                              ▲
                                    snapshot Proxmox của VM 1010 còn giữ các khối cũ → pool KHÔNG giảm
```

`df` trong VM 1010 giảm ngay khi xóa; `lvs` trên host chỉ giảm sau `fstrim` **và** khi không còn snapshot Proxmox nào giữ các khối đó (bẫy #1–#2 runbook PnetLab).

---

## 1. Bẫy — đọc trước

1. **Không "Commit to original Image" khi còn node khác dựa trên image đó** (overlay ở bất kỳ lab, bất kỳ user nào, hoặc snapshot-device của PNETLab). Các node đó hỏng. Cột `OVL`/`DEP` của `pnet-audit.py` (mục 3) cho biết; Wipe chúng trước hoặc dùng cách tạo image mới.
2. **Không xóa, đổi tên thư mục image** khi `REF`, `OVL` hoặc `DEP` khác 0. Đổi tên = lab trỏ vào image không tồn tại; overlay mất backing file.
3. **"Take Snapshot" tạo thiết bị phụ thuộc image gốc.** Xóa gốc là snapshot chết theo.
4. **Đổi Image của node không có tác dụng nếu không Wipe.** Overlay cũ vẫn trỏ về gốc cũ.
5. **Stop ≠ tắt máy.** Commit sau khi chỉ bấm Stop = commit một đĩa đang "bẩn" (Windows sẽ chkdsk, Linux có thể hỏng journal). Luôn tắt từ bên trong máy.
6. **Không `rm` thư mục node đang chạy.** QEMU vẫn giữ file mở: chỗ không được trả, node hỏng. Script kiểm `/proc/*/fd`; trên web xem tab Running labs.
7. **Wipe IOL/Dynamips xóa nvram.** `write memory` + Export CFG trước.
8. **Snapshot Proxmox của VM 1010 giữ khối cũ** — dọn xong mà chưa xóa snapshot thì pool không giảm (0.6). Ngược lại, tạo snapshot `pre-don-dep` trước khi dọn là đường lui, chỉ xóa sau khi kiểm xong.
9. **Không `apt autoremove`** trên VM PNETLab — kernel và gói của PNETLab là bản riêng. ⚠️ `apt-get clean` (xóa cache .deb) thì an toàn.
10. **Không bấm Get trong Store** (bẫy cũ, runbook PnetLab 7.5): image Docker vài GB rơi vào `/var/lib/docker`.
11. **Hai Windows Server nhân từ một image có cùng SID máy.** Nếu một máy lên Domain Controller, máy kia sẽ không join được domain. Chạy sysprep trước khi commit image gốc (mục 3.5).

---

## 2. Chuẩn bị

### 2.1 Host Proxmox

```bash
qm listsnapshot 1010                        # ghi lai danh sach snapshot hien co
qm config 1010 | grep -E '^(scsi|sata|virtio|ide)[0-9]'   # dia phai co discard=on; khong con ide2 (o CD chep file)
lvs -o lv_name,lv_size,data_percent pve | grep -E ' data |1010'   # ghi lai Data% TRUOC khi don
ls -lh /var/lib/vz/template/iso/ /var/lib/vz/import/ 2>/dev/null  # ISO/OVA con sot tu dot chep file
qm snapshot 1010 pre-don-dep-$(date +%Y%m%d) --description "truoc khi don dep/commit"
```

Đĩa thiếu `discard=on`: `qm set 1010 --<disk> <volume>,discard=on,ssd=1` (giữ nguyên tên volume trong `qm config`), rồi tắt hẳn và bật lại VM.

### 2.2 Đưa script vào VM 1010

Từ shell host: `ssh root@10.0.30.60` (đường break-glass đã mở), rồi chép hai script [`pnet-audit.py`](../../scripts/pnetlab/pnet-audit.py) (vào `/root/`) và [`pnet-newimage`](../../scripts/pnetlab/pnet-newimage) (vào `/usr/local/sbin/`), `chmod 700`. File nhỏ nên không dính bẫy #16 (chép file lớn qua `ue0`).

### 2.3 Kiểm kê

```bash
python3 /root/pnet-audit.py | tee /root/audit-truoc.txt | less
df -h /
```

Script chỉ đọc. Bảng ra gồm: overlay từng node (thuộc lab/node nào, dựa trên image nào, đang chạy hay không), image QEMU với ba cột `REF` (số node trong lab trỏ tới) / `OVL` (số overlay dựa trên) / `DEP` (snapshot-device dựa trên), IOL/Dynamips không ai dùng, file lạ trong thư mục image (`cdrom.iso`, bản gốc trước khi nén…), file lớn còn sót, Docker. Mục 7 cuối bảng là danh sách ứng viên dọn.

Dòng overlay báo "KHONG TIM THAY LAB": lab đã bị xóa, **hoặc** thư mục mang id của phiên chạy chứ không phải id lab ⚠️ (chưa kiểm cách 5.3.11 đặt tên). Đối chiếu tab Running labs trên web trước khi xóa tay.

### 2.4 Lưu cấu hình node mạng

Với mọi router/switch IOL, Dynamips cần giữ: `write memory` trong console, rồi trên web chọn node → **Export CFG**. Sau đó Wipe không làm mất cấu hình (node boot lại bằng startup-config đã export).

---

## 3. Commit phiên bản mới của máy (node QEMU)

### 3.1 Chọn cách

Chuột phải node → **Node Commit** (có từ PNETLab 2.0.7) cho ba lựa chọn; script `pnet-newimage` là cách thứ tư bằng CLI.

| Cách | Bản chất | Dung lượng | Khi nào dùng |
|---|---|---|---|
| **Commit to original Image** | `qemu-img commit`: đổ overlay vào image gốc | Ít nhất — gốc lớn thêm đúng phần thay đổi | Chỉ khi `OVL` = 1 (đúng node này) và `DEP` = 0. Ví dụ: vừa cài xong Windows Server lần đầu |
| **Take Snapshot from original Image** | Thiết bị mới = một qcow2 nhỏ có backing là image gốc | Nhỏ (Windows thì lớn hơn) | Nhiều biến thể từ một gốc: DC và member server từ cùng một Windows Server 2012 R2. Gốc phải ở lại (bẫy #3) |
| **Create a completely new Image** | Image độc lập (gốc + overlay gộp lại) | Bằng cả image | Muốn phiên bản mới không phụ thuộc gì, xóa được gốc cũ |
| **`pnet-newimage`** | Như trên, nhưng **nén** (`qemu-img convert -c`), kiểm node đã tắt, kiểm tiền tố, kiểm chỗ trống | Thường nhỏ hơn bản không nén đáng kể | Khi mục tiêu là lấy lại dung lượng; hoặc thao tác trên web bị timeout |

⚠️ Image do Node Commit tạo ra nằm ở đâu và tên gì: sau khi làm, kiểm `ls -lt /opt/unetlab/addons/qemu | head` và chạy lại `pnet-audit.py` (snapshot-device sẽ hiện ghi chú "snapshot cua …").

**Đặt tên phiên bản:** `<tiền-tố>-<tên>-<YYYY-MM>`, ví dụ `linux-kali-2026-11`, `winserver-2012r2-base-2026-11`. Giữ đúng tiền tố của image gốc.

### 3.2 Dọn bên trong máy trước khi commit

Phần đã ghi vào overlay rồi xóa vẫn chiếm chỗ trong image commit ra, nên dọn trước:

**Windows** (cmd quyền Administrator):

```
powercfg /h off
Dism.exe /Online /Cleanup-Image /StartComponentCleanup /ResetBase
del /f /s /q %TEMP%\* C:\Windows\Temp\*
shutdown /s /t 0
```

**Linux (Kali…):**

```bash
sudo apt-get clean && sudo journalctl --vacuum-size=50M && sudo rm -rf /tmp/* /var/tmp/*
sudo poweroff
```

Ghi số 0 vào chỗ trống (`dd if=/dev/zero …` hoặc `sdelete -z`) giúp image nén nhỏ hơn nữa nhưng làm overlay phình tới gần cỡ đĩa ảo trước khi commit — chỉ làm khi `df -h /` trong VM 1010 còn trống nhiều hơn cỡ đĩa ảo của node.

Đợi node chuyển xám (đã tắt) trên web. Không bấm Stop khi máy chưa tự tắt (bẫy #5).

### 3.3 Làm

**Trên web:** chuột phải node → Node Commit → chọn cách → đặt tên (nếu là snapshot) → Commit → Yes.

**Bằng CLI (nén, an toàn cho các node khác):**

```bash
python3 /root/pnet-audit.py | sed -n '/== 2/,/== 3/p'      # tim thu muc node: tmp/<pod>/<lab-id>/<node-id>
pnet-newimage /opt/unetlab/tmp/0/<lab-id>/<node-id> linux-kali-2026-11
```

Script dừng nếu: node còn đang chạy; thư mục không có overlay qcow2 (node IOL/Dynamips, hoặc node chưa từng start); tiền tố khác image gốc; tên đã tồn tại; không đủ chỗ (cần tối đa overlay + gốc, cộng 10%). Ghi vào thư mục tạm `addons/.newimage-<tên>` rồi mới đổi tên, nên image dở dang không hiện trên web; lỗi giữa chừng thì thư mục tạm tự xóa. Xong thì tự chạy `fixpermissions`.

Kiểm: thêm một node mới từ image mới vào một lab nháp, Start, đăng nhập, rồi xóa node nháp.

### 3.4 Chuyển node sang phiên bản mới và bỏ bản cũ

1. Ở **mọi** lab đang dùng image cũ (cột `REF`, chi tiết ở mục 2 của audit): Edit node → Image → chọn phiên bản mới → Save → **Wipe** node (bẫy #4).
2. Chạy lại `pnet-audit.py`: image cũ phải có `REF 0  OVL 0  DEP 0`.
3. Xóa image cũ: `rm -rf /opt/unetlab/addons/qemu/<image-cu>` → `fixpermissions`.

Nếu muốn giữ một bản cũ làm đường lui cho tới hết đợt lab, bỏ bước 3 — nhưng khi đó dung lượng tăng chứ không giảm.

### 3.5 Hai Windows Server 2012 R2 (việc còn tồn đọng)

Cách ít tốn đĩa nhất, tránh trùng SID (bẫy #11):

1. Một node `winserver-2012r2-base-…`: cài, cập nhật, dọn theo 3.2.
2. Trong máy: `C:\Windows\System32\Sysprep\sysprep.exe /generalize /oobe /shutdown` — máy tự tắt.
3. Node Commit → **Commit to original Image** (lúc này chỉ có node này dùng gốc).
4. Wipe node base. Thêm hai node từ image đó (`SRV-DC`, `SRV-MEM`), mỗi node 2 GiB RAM. Mỗi node chỉ là một overlay; lần boot đầu Windows tạo SID mới.
5. Cấu hình xong mà muốn giữ làm thiết bị dùng lại: **Take Snapshot** cho từng máy — không xóa image base sau đó.

---

## 4. Dọn dẹp

Làm theo thứ tự — mỗi bước giải phóng thứ mà bước sau cần biết. Sau mỗi nhóm, chạy lại `pnet-audit.py`.

### 4.1 Overlay node (thường lớn nhất)

- **Trên web**, từng lab: Stop mọi node → chọn các node không cần giữ trạng thái → **Wipe**. Node quan trọng thì commit trước (mục 3), IOL/Dynamips thì Export CFG trước (2.4).
- **Overlay mồ côi** (audit mục 7, nhóm thứ hai): xác nhận tab Running labs trống và không còn QEMU nào chạy, rồi xóa đúng các thư mục audit liệt kê:

```bash
pgrep -fc qemu-system                           # phai la 0: khong node QEMU nao dang chay
rm -rf /opt/unetlab/tmp/<pod>/<lab-id>          # tung thu muc trong danh sach "khong khop lab nao"
```

### 4.2 Image và file trong `addons`

```bash
rm -f /opt/unetlab/addons/qemu/<image>/cdrom.iso          # ISO cai dat con sot (audit: "file la")
rm -rf /opt/unetlab/addons/qemu/<image-REF0-OVL0-DEP0>    # image khong lab nao dung - neu khong can cho lab sau
/opt/unetlab/wrappers/unl_wrapper -a fixpermissions
```

Image được cung cấp (bảng 7.0 runbook PnetLab) mà chưa dùng nhưng sẽ cần cho bài sau — giữ lại; file Cisco không tải lại được từ nguồn chính thức.

### 4.3 File còn sót ngoài `addons`

```bash
ls -lh /root/*.zip /root/*.tgz /root/*.iso 2>/dev/null     # goi nang cap 5.0.1/5.3.11, file chep qua o CD
rm -rf /root/upgrade /root/img                             # thu muc giai nen goi nang cap, thu muc trung chuyen
```

### 4.4 Docker, cache, log

```bash
docker system df
docker images                       # image tu Store khong dung -> docker rmi <IMAGE ID>
docker image prune -f               # chi xoa image "dangling" (khong ten) - an toan
apt-get clean
journalctl --vacuum-size=200M
du -sh /opt/unetlab/data/Logs 2>/dev/null   # ⚠️ neu co va lon: truncate -s 0 <file>, khong xoa thu muc
```

### 4.5 Trả chỗ

```bash
/opt/unetlab/wrappers/unl_wrapper -a fixpermissions
fstrim -av                          # phai in so byte da trim cho /
df -h /
python3 /root/pnet-audit.py > /root/audit-sau.txt
```

---

## 5. Host Proxmox — lấy lại chỗ trong thin pool

Khi đã thử các lab chính chạy được sau khi dọn:

```bash
qm listsnapshot 1010
qm delsnapshot 1010 pre-don-dep-<ngay>          # duong lui khong con can
qm delsnapshot 1010 fresh-import                # va cac snapshot cu: pre-501, pre-5311... (ban giao 3.2)
lvs -o lv_name,lv_size,data_percent pve | grep -E ' data |1010'   # so voi so ghi o 2.1
```

Data% của `vm-1010-disk-0` chưa giảm: bật VM, chạy lại `fstrim -av` trong VM 1010 (khối cũ chỉ được trả sau khi snapshot giữ chúng đã xóa).

Tùy chọn — mốc sạch mới: `qm snapshot 1010 base-$(date +%Y%m%d)` ngay sau khi dọn; snapshot vừa tạo gần như không tốn chỗ, chỉ lớn dần khi VM thay đổi. Giữ đúng **một** `base-*`, xóa bản cũ hơn.

Dọn luôn file trung chuyển trên host: `/var/lib/vz/template/iso/*.iso` đã chép vào VM, `/var/lib/vz/import/*`.

---

## 6. Kiểm sau khi dọn

| # | Kiểm | Cách | Kỳ vọng |
|---|---|---|---|
| D1 | Lab chính chạy được | Mở từng lab, Start từng nhóm node | Boot bình thường; IOL nhận đúng cấu hình đã export |
| D2 | Không node nào mất image | Web: không node nào báo thiếu image; audit mục 3 | Mọi image có `REF` > 0 đều tồn tại |
| D3 | Phiên bản mới đúng nội dung | Node mới từ image mới | Có đủ thay đổi đã commit |
| D4 | Dung lượng trong VM | So `audit-truoc.txt` với `audit-sau.txt`, `df -h /` | Giảm |
| D5 | Thin pool | `lvs` trên host | Data% của `vm-1010-disk-0` và `data` giảm |
| D6 | Không còn snapshot thừa | `qm listsnapshot 1010` | Chỉ `current` và tối đa một `base-*` |

Ghi số trước/sau vào tài liệu bàn giao (mục 3.2) và tick việc "Dọn snapshot cũ của VM 1010" ở mục 9.

---

## Phụ lục — Kết quả chạy thử script (03/11/2026, cây `/opt/unetlab` giả lập)

| Tình huống | Kết quả |
|---|---|
| Audit: overlay Kali, overlay node IOL, overlay Win7 đang mở bởi tiến trình, overlay mồ côi (lab không tồn tại), snapshot-device `win-7-snap1` dựa trên `win-7-Ent-main`, `cdrom.iso` trong thư mục image, IOL/Dynamips không lab nào dùng | Phân loại đúng: Win7 `[DANG CHAY]` và không vào danh sách dọn; `win-7-Ent-main` có `DEP 1` nên không bị coi là thừa; `pfsense` có `OVL 1` (overlay mồ côi) nên không bị coi là thừa; `iourc` không bị liệt kê |
| `pnet-newimage` với node đang chạy / sai tiền tố / node IOL / tên đã có | Dừng với thông báo lỗi, không tạo gì |
| `pnet-newimage` với overlay Kali | Image mới không còn backing file; `qemu-img compare` overlay với image mới: **identical**; thư mục tạm đã dọn |

Chưa kiểm trên PNETLab thật: tên thư mục `tmp/` theo lab hay theo phiên chạy ⚠️; vị trí image do Node Commit trên web tạo ra ⚠️; phiên bản `qemu-img` của PNETLab có nhận `-U` không (script tự thử lại không có `-U`).

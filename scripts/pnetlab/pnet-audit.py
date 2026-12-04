#!/usr/bin/env python3
# pnet-audit.py - kiem ke dung luong PNETLab. CHI DOC: khong xoa, khong sua gi.
# Chay trong VM PNETLab bang root:  python3 /root/pnet-audit.py | less
# Chay voi Python 3.6 (Ubuntu 18.04). Bien moi truong UNL doi goc /opt/unetlab (de thu).
# Xem docs/runbooks/pnetlab-don-dep.md.
import glob
import json
import os
import re
import shutil
import subprocess
import xml.etree.ElementTree as ET

ROOT = os.environ.get("UNL", "/opt/unetlab")
ADDONS = os.path.join(ROOT, "addons")
QEMU_DIR = os.path.join(ADDONS, "qemu")
TMP = os.path.join(ROOT, "tmp")
LABS = os.path.join(ROOT, "labs")
BIG = 100 * 1024 ** 2                      # file > 100 MiB ngoai addons/tmp = ung vien
DISK_RE = re.compile(r"^(hd|virtio|sata|scsi|lsi|megasas)[a-z]\.qcow2$")
JUNK_RE = re.compile(r"\.(iso|vmdk|ova|ovf|zip|tgz|tar|gz|7z|rar|img|raw|vdi|vhdx?)$", re.I)


def human(n):
    n = float(n)
    for u in ("B", "K", "M", "G", "T"):
        if n < 1024 or u == "T":
            return ("%.1f%s" % (n, u)) if u != "B" else ("%d%s" % (n, u))
        n /= 1024


def du(path):
    """Dung luong THAT tren dia (block da cap phat), khong theo symlink."""
    if os.path.islink(path):
        return 0
    if os.path.isfile(path):
        return os.lstat(path).st_blocks * 512
    total = 0
    for d, _, files in os.walk(path):
        for f in files:
            try:
                total += os.lstat(os.path.join(d, f)).st_blocks * 512
            except OSError:
                pass
    return total


def find_qemu_img():
    for c in [shutil.which("qemu-img"), "/opt/qemu/bin/qemu-img"] + sorted(glob.glob("/opt/qemu*/bin/qemu-img")):
        if c and os.access(c, os.X_OK):
            return c
    return None


QEMU_IMG = find_qemu_img()


def qinfo(path):
    """qemu-img info; -U de doc duoc ca file dang bi node chay khoa."""
    if not QEMU_IMG:
        return {}
    for args in ([QEMU_IMG, "info", "-U", "--output=json", path], [QEMU_IMG, "info", "--output=json", path]):
        try:
            out = subprocess.check_output(args, stderr=subprocess.DEVNULL, universal_newlines=True)
            return json.loads(out)
        except (subprocess.CalledProcessError, ValueError, OSError):
            continue
    return {}


def backing_of(path):
    info = qinfo(path)
    b = info.get("full-backing-filename") or info.get("backing-filename")
    if not b:
        return None
    if not os.path.isabs(b):
        b = os.path.join(os.path.dirname(path), b)
    return os.path.realpath(b)


def open_files():
    """Moi file dang mo boi tien trinh nao do (doc /proc/*/fd, can root)."""
    s = set()
    for fd in glob.glob("/proc/[0-9]*/fd/*"):
        try:
            s.add(os.path.realpath(os.readlink(fd)))
        except OSError:
            pass
    return s


def parse_labs():
    """Tra ve {lab_id: (duong_dan, ten_lab, {node_id: (ten, type, image)})}."""
    labs = {}
    for f in glob.glob(os.path.join(LABS, "**", "*.unl"), recursive=True):
        lab_id, name, nodes = None, os.path.basename(f), {}
        try:
            r = ET.parse(f).getroot()
            lab_id, name = r.get("id"), r.get("name") or name
            for n in r.iter("node"):
                nodes[n.get("id")] = (n.get("name"), n.get("type"), n.get("image"))
        except (ET.ParseError, OSError):
            try:                                   # file khong phai XML chuan: doc bang regex
                txt = open(f, errors="replace").read()
            except OSError:
                continue
            m = re.search(r'<lab\b[^>]*\bid="([^"]+)"', txt)
            lab_id = m.group(1) if m else None
            for tag in re.findall(r"<node\b[^>]*>", txt):
                a = dict(re.findall(r'(\w+)="([^"]*)"', tag))
                nodes[a.get("id")] = (a.get("name"), a.get("type"), a.get("image"))
        labs[lab_id or ("?" + f)] = (f, name, nodes)
    return labs


def section(t):
    print("\n" + "=" * 78 + "\n== " + t + "\n" + "=" * 78)


def main():
    if os.geteuid() != 0:
        print("!! Nen chay bang root: khong doc duoc /proc/*/fd thi khong biet node nao dang chay.")
    if not QEMU_IMG:
        print("!! Khong tim thay qemu-img: bo qua phan backing file.")

    of = open_files()
    labs = parse_labs()

    # ---- 1. Tong quan ----------------------------------------------------
    section("1. Tong quan dia")
    try:
        print(subprocess.check_output(["df", "-h", "/"], universal_newlines=True).rstrip())
    except (OSError, subprocess.CalledProcessError):
        pass
    rows = [(p, du(p)) for p in [
        QEMU_DIR, os.path.join(ADDONS, "iol"), os.path.join(ADDONS, "dynamips"), TMP, LABS,
        "/var/lib/docker", "/root", "/tmp", "/var/tmp", "/var/log", "/var/cache/apt"] if os.path.exists(p)]
    for p, s in sorted(rows, key=lambda x: -x[1]):
        print("  %8s  %s" % (human(s), p))

    # ---- 2. Tham chieu tu lab --------------------------------------------
    refs = {}                                      # (type, image) -> [lab/node]
    for lid, (f, lname, nodes) in labs.items():
        for nid, (nname, ntype, img) in nodes.items():
            if img:
                refs.setdefault((ntype, img), []).append("%s / %s(id %s)" % (lname, nname, nid))

    # ---- 3. Overlay cua node trong tmp -----------------------------------
    section("2. Overlay cua node (%s/<pod>/<lab-id>/<node-id>/)" % TMP)
    print("  Wipe node = xoa thu muc nay. Lan start sau node tao overlay moi tu image goc.")
    print("  IOL/Dynamips: thu muc chua nvram (cau hinh da write memory) - Export CFG truoc khi Wipe.")
    backed_by = {}                                 # thu muc image goc -> [node dir]
    overlays = []
    for nd in sorted(glob.glob(os.path.join(TMP, "*", "*", "*"))):
        if not os.path.isdir(nd):
            continue
        rel = os.path.relpath(nd, TMP).split(os.sep)
        pod, lid, nid = rel[0], rel[1], rel[2]
        size = du(nd)
        running = any(p == nd or p.startswith(nd + os.sep) for p in of)
        lab = labs.get(lid)
        if lab:
            nname, ntype, nimg = lab[2].get(nid, ("?", "?", "?"))
            where = "%s / %s (%s, image %s)" % (lab[1], nname, ntype, nimg)
        else:
            where = "KHONG TIM THAY LAB co id nay (lab da xoa, hoac id la session - kiem tren web)"
        bases = []
        for q in sorted(glob.glob(os.path.join(nd, "*.qcow2"))):
            b = backing_of(q)
            if b:
                bases.append("%s -> %s" % (os.path.basename(q), b))
                backed_by.setdefault(os.path.dirname(b), []).append(nd)
        overlays.append((nd, size, running, lab is not None))
        print("\n  %8s  %s%s" % (human(size), nd, "   [DANG CHAY]" if running else ""))
        print("            pod %s | %s" % (pod, where))
        for b in bases:
            print("            " + b)

    # ---- 4. Image QEMU ----------------------------------------------------
    section("3. Image QEMU (%s)" % QEMU_DIR)
    print("  REF = so node trong lab tro toi image | OVL = so overlay dang dua tren image")
    print("  DEP = image khac (snapshot cua PNETLab) dung image nay lam goc")
    dirs = sorted(d for d in glob.glob(os.path.join(QEMU_DIR, "*")) if os.path.isdir(d))
    img_backing = {}                               # image dir -> image goc cua no (neu la snapshot)
    for d in dirs:
        for q in glob.glob(os.path.join(d, "*.qcow2")):
            b = backing_of(q)
            if b:
                img_backing[d] = os.path.dirname(b)
    dependents = {}
    for child, parent in img_backing.items():
        dependents.setdefault(os.path.realpath(parent), []).append(os.path.basename(child))
    unused, junk = [], []
    print("\n  %8s %4s %4s %4s  %s" % ("SIZE", "REF", "OVL", "DEP", "IMAGE"))
    for d in dirs:
        name, rd = os.path.basename(d), os.path.realpath(d)
        nref = len(refs.get(("qemu", name), []))
        novl = len(backed_by.get(rd, []))
        deps = dependents.get(rd, [])
        print("  %8s %4d %4d %4d  %s%s" % (human(du(d)), nref, novl, len(deps), name,
                                          ("   (snapshot cua %s)" % os.path.basename(img_backing[d])) if d in img_backing else ""))
        for f in sorted(os.listdir(d)):
            p = os.path.join(d, f)
            if os.path.isfile(p) and (JUNK_RE.search(f) or (f.endswith(".qcow2") and not DISK_RE.match(f))):
                print("  %8s                 ^ file la: %s" % (human(du(p)), f))
                junk.append((p, du(p)))
        if nref == 0 and novl == 0 and not deps:
            unused.append((d, du(d)))

    # ---- 5. IOL / Dynamips -----------------------------------------------
    section("4. IOL va Dynamips")
    for sub, typ in (("iol/bin", "iol"), ("dynamips", "dynamips")):
        p = os.path.join(ADDONS, sub)
        if not os.path.isdir(p):
            continue
        for f in sorted(os.listdir(p)):
            fp = os.path.join(p, f)
            if not os.path.isfile(fp):
                continue
            n = len(refs.get((typ, f), []))
            print("  %8s %4d  %s/%s" % (human(du(fp)), n, sub, f))
            if n == 0 and f not in ("iourc",) and not f.startswith("."):
                unused.append((fp, du(fp)))
    print("  (cot 2 = so node tham chieu; iourc la file license, khong xoa)")

    # ---- 6. File lon ngoai addons/tmp ------------------------------------
    section("5. File > %s ngoai addons/ va tmp/ (trong /opt chi tinh file nen, ISO, dia)" % human(BIG))
    big = []
    skip = (os.path.realpath(ADDONS), os.path.realpath(TMP), "/proc", "/sys", "/var/lib/docker")
    for base in ["/root", "/home", "/tmp", "/var/tmp", "/opt"]:
        for d, subdirs, files in os.walk(base):
            rd = os.path.realpath(d)
            if rd.startswith(skip):
                subdirs[:] = []
                continue
            for f in files:
                p = os.path.join(d, f)
                if base == "/opt" and not JUNK_RE.search(f):
                    continue                       # /opt: chi bao file nen/ISO/dia, khong bao binary (qemu...)
                try:
                    if not os.path.islink(p) and du(p) > BIG:
                        big.append((p, du(p)))
                except OSError:
                    pass
    for p, s in sorted(big, key=lambda x: -x[1]):
        print("  %8s  %s" % (human(s), p))
    for d in sorted(glob.glob("/root/upgrade*") + glob.glob("/root/img")):
        if os.path.isdir(d):
            print("  %8s  %s/   (thu muc con lai sau nang cap/chuyen file)" % (human(du(d)), d))

    # ---- 7. Docker, journal ----------------------------------------------
    section("6. Docker va log he thong")
    if shutil.which("docker"):
        for args in (["docker", "system", "df"], ["docker", "images"]):
            try:
                print(subprocess.check_output(args, universal_newlines=True, stderr=subprocess.STDOUT).rstrip())
            except subprocess.CalledProcessError as e:
                print("  (%s loi: %s)" % (" ".join(args), (e.output or "").strip()))
            except OSError as e:
                print("  (%s loi: %s)" % (" ".join(args), e))
    else:
        print("  khong co docker")
    if shutil.which("journalctl"):
        try:
            print(subprocess.check_output(["journalctl", "--disk-usage"], universal_newlines=True).rstrip())
        except (OSError, subprocess.CalledProcessError):
            pass

    # ---- 8. Tom tat -------------------------------------------------------
    section("7. Ung vien don dep (KIEM TRUOC KHI XOA)")
    idle = [(n, s) for n, s, r, ok in overlays if not r and ok]
    orphan = [(n, s) for n, s, r, ok in overlays if not r and not ok]
    groups = [
        ("Overlay node dang tat, lab con ton tai -> Wipe tren web neu khong can giu", idle),
        ("Overlay khong khop lab nao -> kiem tab Running labs truoc, roi moi rm -rf", orphan),
        ("Image/file khong lab nao dung, khong lam goc cho gi -> xoa neu khong can cho lab sau", unused),
        ("File la trong thu muc image (cdrom.iso, ban goc truoc khi nen...)", junk),
        ("File lon ngoai addons/tmp", big),
    ]
    total = 0
    for title, items in groups:
        s = sum(x[1] for x in items)
        total += s
        print("\n  [%s] %s" % (human(s), title))
        for p, sz in sorted(items, key=lambda x: -x[1]):
            print("     %8s  %s" % (human(sz), p))
    print("\n  Tong toi da co the lay lai: ~%s (truoc khi tru phan ban muon giu)" % human(total))
    print("  Sau khi xoa: fstrim -av trong PNETLab, va xoa snapshot Proxmox cu cua VM 1010 tren host.")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
# renew-gate: chi cho phep /renew khi chu thiet bi vua dang nhap Authelia (MFA) + trinh chung chi thiet bi.
# Khong giu khoa hay mat khau nao. Chi nghe 127.0.0.1. step-ca van tu kiem chu ky token.
# Trien khai: /usr/local/sbin/renew-gate.py, unit configs/systemd/renew-gate.service
# Xem docs/runbooks/device-ca-mtls.md muc 5.8.
import base64, json, logging, os, subprocess, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

WINDOW = int(os.environ.get("RENEW_WINDOW", "600"))              # giay
INVENTORY = os.environ.get("RENEW_INVENTORY", "/etc/renew-gate/devices")  # "<CN> <user Authelia>"
approvals = {}            # serial -> (cn, user, het_han)
lock = threading.Lock()
logging.basicConfig(level=logging.INFO, format="renew-gate %(levelname)s %(message)s")


def inventory():
    inv = {}
    with open(INVENTORY) as f:
        for line in f:
            p = line.split()
            if len(p) == 2 and not p[0].startswith("#"):
                inv[p[0]] = p[1]
    return inv


def cert_info(der):
    out = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-serial",
                          "-subject", "-nameopt", "RFC2253"],
                         input=der, capture_output=True, check=True).stdout.decode()
    serial = subject = ""
    for line in out.splitlines():
        if line.startswith("serial="):
            serial = line.split("=", 1)[1].strip().upper()
        elif line.startswith("subject="):
            subject = line.split("=", 1)[1].strip()
    return serial, (subject[3:] if subject.startswith("CN=") else "")


def b64url(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))


class H(BaseHTTPRequestHandler):
    def reply(self, code, body=""):
        b = body.encode()
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def route(self):
        if self.path == "/approve":
            return self.approve()
        if self.path == "/check":
            return self.check()
        self.reply(404)
    do_GET = do_POST = do_HEAD = route

    def approve(self):
        serial = self.headers.get("X-Device-Serial", "").upper()
        dn = self.headers.get("X-Device-DN", "")
        user = self.headers.get("Remote-User", "")
        cn = dn[3:] if dn.startswith("CN=") else ""
        if not (serial and cn and user):
            logging.warning("TU CHOI approve: thieu serial/CN/user")
            return self.reply(403, "Thieu thong tin thiet bi hoac nguoi dung.\n")
        owner = inventory().get(cn)
        if owner != user:
            logging.warning("TU CHOI approve cn=%s user=%s owner=%s", cn, user, owner)
            return self.reply(403, "Thiet bi khong thuoc nguoi dung nay.\n")
        with lock:
            approvals[serial] = (cn, user, time.time() + WINDOW)
        logging.info("approve cn=%s serial=%s user=%s", cn, serial, user)
        self.reply(200, f"Da mo cua so gia han {WINDOW // 60} phut cho thiet bi {cn} "
                        f"(serial {serial}).\nQuay lai terminal de tiep tuc.\n")

    def check(self):
        try:
            token = self.headers.get("Authorization", "").split()[1]
            header = json.loads(b64url(token.split(".")[0]))
            serial, cn = cert_info(base64.b64decode(header["x5c"][0]))
        except Exception as e:
            logging.warning("TU CHOI renew: khong doc duoc token (%s)", type(e).__name__)
            return self.reply(403)
        with lock:
            a = approvals.pop(serial, None)          # dung mot lan
        if not a or a[2] < time.time():
            logging.warning("TU CHOI renew cn=%s serial=%s: chua approve hoac het cua so", cn, serial)
            return self.reply(403)
        logging.info("cho phep renew cn=%s serial=%s user=%s", cn, serial, a[1])
        self.reply(204)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(os.environ.get("RENEW_PORT", "9100"))), H).serve_forever()

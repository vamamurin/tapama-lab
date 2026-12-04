#!/usr/bin/env python3
# renew-gate: chi cho /renew di qua khi dung serial do vua duoc approve (mTLS + Authelia 2FA) trong WINDOW giay
import base64, json, logging, os, subprocess, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

WINDOW = int(os.environ.get("RENEW_WINDOW", "600"))
INVENTORY = os.environ.get("RENEW_INVENTORY", "/etc/renew-gate/devices")  # moi dong: "<CN> <user Authelia>"
approvals = {}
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

def cn_of(dn):
    # DN dang RFC2253, vd "CN=vamamurin" hoac "CN=vamamurin,O=Tapama"
    for part in dn.split(","):
        part = part.strip()
        if part.upper().startswith("CN="):
            return part[3:]
    return ""

def cert_info(der):
    out = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-serial", "-subject", "-nameopt", "RFC2253"],
                         input=der, capture_output=True, check=True).stdout.decode()
    serial = subject = ""
    for line in out.splitlines():
        if line.startswith("serial="):
            serial = line.split("=", 1)[1].strip().upper()
        elif line.startswith("subject="):
            subject = line.split("=", 1)[1].strip()
    return serial, cn_of(subject)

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
        cn = cn_of(self.headers.get("X-Device-DN", ""))
        user = self.headers.get("Remote-User", "")
        if not (serial and cn and user):
            logging.warning("TU CHOI approve: thieu serial/CN/user (serial=%r cn=%r user=%r)", serial, cn, user)
            return self.reply(403, "Thieu thong tin thiet bi hoac nguoi dung.\n")
        owner = inventory().get(cn)
        if owner != user:
            logging.warning("TU CHOI approve cn=%s user=%s owner=%s", cn, user, owner)
            return self.reply(403, "Thiet bi khong thuoc nguoi dung nay.\n")
        with lock:
            approvals[serial] = (cn, user, time.time() + WINDOW)
        logging.info("approve cn=%s serial=%s user=%s", cn, serial, user)
        self.reply(200, f"Da mo cua so gia han {WINDOW // 60} phut cho thiet bi {cn} (serial {serial}).\n"
                        "Quay lai terminal va nhan Enter.\n")

    def check(self):
        header = {}
        try:
            token = self.headers.get("Authorization", "").split()[1]
            header = json.loads(b64url(token.split(".")[0]))
            chain = header.get("x5c") or header.get("x5cInsecure")   # step-cli gia han dung x5cInsecure
            serial, cn = cert_info(base64.b64decode(chain[0]))
        except Exception as e:
            keys = sorted(header) if isinstance(header, dict) else "?"
            logging.warning("TU CHOI renew: khong doc duoc token (%s, header keys=%s)", type(e).__name__, keys)
            return self.reply(403)
        with lock:
            a = approvals.pop(serial, None)
        if not a or a[2] < time.time():
            logging.warning("TU CHOI renew cn=%s serial=%s: chua approve hoac het cua so", cn, serial)
            return self.reply(403)
        logging.info("cho phep renew cn=%s serial=%s user=%s", cn, serial, a[1])
        self.reply(204)

    def log_message(self, *args):
        pass

if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", int(os.environ.get("RENEW_PORT", "9100"))), H).serve_forever()

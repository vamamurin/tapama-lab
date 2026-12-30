# tapama-lab — Zero Trust hosting & SOC infrastructure

**tapama-lab** is the infrastructure that team **tapama** built and operates for its hosting / VPS business and for security research. It runs real tenant workloads and the team's own services on a single Proxmox node, fronted by pfSense, and is designed around Google's **BeyondCorp** model: no VPN, one HTTPS entry point, and every admin request checked for **device + user + authorization**.

**tapama-lab** is a self-hosted infrastructure that team **tapama** built and operates to learn and practise running real systems securely. It hosts the team's own services and a few small web workloads on a single Proxmox node, fronted by pfSense, and is designed around Google's **BeyondCorp** model: no VPN, one HTTPS entry point, and every admin request checked for **device + user + authorization**.

> Sanitized for publication — see [`SECURITY.md`](SECURITY.md). Internal RFC 1918 addressing is kept because the firewall design cannot be read without it.

---

## Highlights

| | |
|---|---|
| **Scale** | 11 running VMs, 4 physical hosts, 5 network segments (LAN + VLAN 10/20/30/40) |
| **Zero Trust access** | Admin plane (pfSense, Proxmox, Wazuh, Guacamole, PnetLab, SSH) requires a **device certificate (mTLS + CRL)** *and* **Authelia password + TOTP**; a request without a valid device cert is rejected with HTTP 400 before it reaches the IdP or the backend. Device-cert renewal is self-service but MFA-gated: a one-time, 10-minute approval window opened via Authelia |
| **Internal PKI** | Three independent CAs on step-ca: Server CA (ACME, 30-day certs), **Device CA with its own offline root** (client-auth-only certs, hourly CRL distribution), **SSH CA** (8-hour user certs issued via Authelia OIDC, principals mapped from IdP groups) |
| **SSH without VPN or static keys** | SSH wrapped in WebSocket through the mTLS proxy → hardened bastion (`PermitOpen` + egress-deny firewall) → targets accepting only CA-signed certs bound to the bastion's source address |
| **Two-layer micro-segmentation** | pfSense for inter-VLAN, Proxmox firewall for intra-VLAN; egress `DROP` by default on the bastion, SSH CA and lab VM |
| **Detection & response** | Wazuh SIEM + Snort NIDS; custom rules for mTLS failures, CRL health and Authelia brute-force with automatic IP block at the proxy |

### Measured results (30/11/2026)

| Metric | Result | Evidence |
|---|---|---|
| Segmentation | **30/30** network paths behave as designed, **0 unintended** (scripted reachability matrix) | [M1](docs/do-luong/do-luong.md#m1--phân-đoạn-mạng-ma-trận-khả-thông) |
| Certificate automation | **12** TLS certificates auto-renewed by ACME, **0** manual renewals | [M2](docs/do-luong/do-luong.md#m2--tự-động-hóa-chứng-chỉ) |
| Detection coverage | **6/6** simulated attack scenarios detected (scans, decoy scan, dir-fuzzing, mTLS probing, brute force) | [M3](docs/do-luong/do-luong.md#m3--độ-phủ-phát-hiện) |
| Time-to-block | credential brute force auto-blocked at the proxy in a **median 10.65 s** (12 runs, 1.4–2.4 req/s) | [M4](docs/do-luong/do-luong.md#m4--thời-gian-tới-khi-chặn-time-to-block) |
| WAN exposure | `nmap -p-` on WAN: only 80/443 open, **0 admin ports** | M3 · KB1 |
| Operations | **16** policy/config deviations found by auditing the pfSense and Proxmox configs (#1–#8 fixed within 3 days), **20** documented root-cause analyses, **17**-case SSH acceptance suite | [Handover §4.6, §6](docs/01-ban-giao-he-thong.md) |

Limitations found by the measurements are documented too (e.g. slow low-port SYN scans are not detected; decoy scans cannot be attributed from NIDS alone).

---

## Architecture

```mermaid
flowchart LR
    U["Admin laptop<br/>device cert + TOTP"] -->|"HTTPS 443 / WSS"| WAN

    subgraph EDGE["pfSense — NAT 80/443 only · Snort IDS"]
        WAN["WAN"]
    end

    subgraph V10["VLAN 10 · MGMT (control plane)"]
        NGX["Nginx reverse proxy<br/>mTLS + CRL · auth_request"]
        AUTH["Authelia (Raspberry Pi)<br/>IdP · TOTP · OIDC"]
        CA["step-ca<br/>Server CA :9000 · Device CA :9001"]
        SSHCA["SSH CA :9002<br/>OIDC → 8h certs"]
        GW["ssh-gw bastion<br/>wstunnel + sshd"]
        GUAC["Guacamole"]
        PVE["Proxmox VE"]
    end

    subgraph V20["VLAN 20 · SEC"]
        WZ["Wazuh SIEM"]
    end

    subgraph V30["VLAN 30 · DMZ (tenants)"]
        T["Tenant web VMs"]
        LAB["PnetLab (lab-mode only)"]
    end

    subgraph V40["VLAN 40 · DB"]
        DB["MariaDB"]
    end

    WAN --> NGX
    NGX -. "auth_request" .-> AUTH
    NGX -. "CRL hourly" .-> CA
    NGX --> PVE & GUAC & WZ
    NGX --> T & LAB
    NGX -- "WebSocket" --> GW
    GW -- "ProxyJump (PermitOpen)" --> T & DB
    GW --> SSHCA
    SSHCA -. "OIDC" .-> AUTH
    GUAC --> DB
    NGX & GW & AUTH -. "logs" .-> WZ
```

Admin request path: `pfSense NAT 443 → Nginx (device mTLS + CRL) → Authelia (password + TOTP) → backend`. Tenant sites (Overleaf, web hosts) are deliberately **not** behind the provider's IdP — plane separation, see handover §5.1.

**Stack:** Proxmox VE · pfSense · Snort · Wazuh · Nginx · Authelia · Smallstep step-ca · OpenSSH (certificate auth, KRL) · wstunnel · Apache Guacamole · MariaDB · PnetLab · Debian 12 cloud-init · systemd · Bash · Python

---

## Repository layout

```
docs/
  01-ban-giao-he-thong.md        System handover v2.2 — architecture, firewall policy (both layers),
                                 Nginx/PKI design, 14 incident RCAs, roadmap, risk register
  02-ban-giao-bo-sung-v2.3.md    Handover addendum v2.3 — PnetLab lab, pve-firewall incident, 6 RCAs
  runbooks/
    device-ca-mtls.md            Device CA with separate offline root, mTLS rollout, CRL pipeline,
                                 renewal via narrow /renew endpoint gated by MFA (renew-gate)
    ssh-ca-bastion.md            SSH CA + Authelia OIDC + WebSocket tunnel + bastion (S1–S17 tests)
    pnetlab.md                   Nested-virtualization lab isolated in the DMZ, published as an admin site
    pnetlab-don-dep.md           PnetLab storage model, image commit and cleanup (+ audit tooling)
    brute-force-detection.md     3-layer brute-force defence and the Wazuh correlation rules
    client-laptop.md             Client-side runbook: new laptop -> device cert -> web + SSH access
  kien-truc/
    ssh-phan-tich-mat-ma.md      Why the SSH path is secure: keys, TLS/SSH handshakes, threat table
  tieu-chuan-van-hanh.md         Operating standard: zones, VMID scheme, naming, accounts, secret tiers
  do-luong/
    do-luong.md                  Measurements M1–M4 with plaintext evidence
    do-luong-m3.md               Detection-coverage test procedure
evidence/2026-11-29/             Raw measurement output and screenshots (M1, M2)
incidents/                       Post-handover incident reports, one folder per incident (report + evidence)
configs/                         Deployed configuration pulled from the hosts (nginx, step-ca, sshd, systemd, Proxmox FW, Authelia) + review notes
scripts/                         Operational & measurement scripts (CRL refresh, renew-gate, seg-check, ttb, pnet-audit…)
CHANGELOG.md                     Project timeline
SECURITY.md                      What was redacted for publication
```

Start with [`docs/README.md`](docs/README.md) for a reading guide.

---

## Selected engineering problems solved

- **Device CA had to get its own root.** step-ca's default leaf template sets both `serverAuth` and `clientAuth`, so sharing a root with the Server CA would have made every server certificate (keys sitting on the proxy) a valid admin device certificate. Proven with a negative test: the proxy's own server cert presented as a client → `unable to get local issuer certificate`. ([runbook](docs/runbooks/device-ca-mtls.md))
- **Valid devices rejected with `unable to get certificate CRL`.** Root cause: step-ca CRLs carry a critical Issuing Distribution Point; OpenSSL treats such a CRL as out of scope unless the leaf's `crlDistributionPoints` matches byte-for-byte (RFC 5280). Fixed in `idpURL` + leaf template. (handover §6.12)
- **The whole intra-VLAN firewall was silently off.** A lab acceptance test (P11) failed on two independent firewalls at once → traced to `pve-firewall` not running, i.e. every per-VM rule had been paper-only. Lesson baked into every runbook: a rule only counts once it has been tested from the blocked side. (v2.3 §6.20)
- **2 GB uploads looping every 30 s.** The Authelia `auth_request` subrequest inherited the global 64 MB body limit; Nginx returned 413 inside the subrequest, drained for `lingering_time`, and the browser retried. Fixed by moving the limit to the vhost's `server` context. (v2.3 §6.15)
- **Brute-force blocking broke after hardware replacement** and the old rule could never have worked (it fired on the IdP host, which never sees the attacker IP). Rebuilt on the proxy's access log with a frequency rule → active response at the proxy; measured median 10.65 s. ([runbook](docs/runbooks/brute-force-detection.md))

---

## Team

Built and operated by **team tapama** (3 members).

<!-- TODO: thêm GitHub handle của các thành viên và vai trò / phạm vi việc của bạn ở đây. -->

# Security notes for this public repository

This repo documents a **live** system. Before publishing, the following were removed or replaced:

| Removed / replaced | How |
|---|---|
| Public IP address of the site | `<IP-public>` |
| Internet scanner / decoy IPs in alert evidence | `<ip-internet>`, `<decoy-n>` |
| Device-certificate serials (they map to a person's laptop) | omitted / `<SERIAL_HEX>` |
| Single-use OIDC authorization code in a browser screenshot | blurred |
| Tunnel path prefix, provisioner passwords, OIDC secrets, HMAC keys, private keys | never included — only `<PLACEHOLDER>` and the commands that generate them |
| Google Drive file IDs used to download images | `<file-id>` |
| MAC addresses | omitted |
| Personal names | team members appear only by first name or handle; examples use `vamamurin` |
| Raw pfSense config backups (contain WebGUI key, password hashes) | not included |
| Secrets inside configs pulled from the hosts (Authelia keys and secrets, SSH CA `clientSecret`, OIDC signing key) | `<REDACTED>`; the deployed SSH tunnel prefix in `ssh.conf` → `<PREFIX>` |
| Browser profile ID and account email in laptop scripts | `<ma-profile>`, `<email-tai-khoan-authelia>` |

Kept on purpose: server TLS certificate serials in the M2 screenshot (every TLS client sees them), one admin contact email in the client runbook, RFC 1918 addressing (10.0.0.0/8, 192.168.1.0/24), VMIDs, hostnames and the `tapama.cloud` domain — the design cannot be understood without them, and every admin endpoint requires a device certificate plus MFA.

Items marked **⚠️ Cần xác nhận** / open items in the risk register (handover §8–§9, `CHANGELOG.md`) describe known gaps at the time of writing; several were closed later (see the dated update blocks).

If you find something sensitive that slipped through, please open an issue without details and the team will contact you.

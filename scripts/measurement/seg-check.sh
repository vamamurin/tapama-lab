#!/bin/bash
# seg-check.sh v2 — kiem ma tran kha thong, so voi policy.csv (5 cot: src,dst,port,expected,note)
# Chay TU LAPTOP. src = ten host trong ~/.ssh/config (vao duoc qua bastion SSH CA).
# Probe tren host nguon: nc neu co, khong thi bash /dev/tcp. Phan loai theo MA THOAT.
#   succeeded (exit 0)      -> ALLOW
#   timeout / refused / fail-> BLOCK
# Dong bat dau '#' hoac trong -> bo qua. Cot 'note' chi de doc, khong anh huong so sanh.
# Dung:  ./seg-check.sh [policy.csv] [file-ket-qua]
# ssh -n: KHONG cho ssh doc stdin (neu khong, ssh nuot het policy.csv va vong lap dung sau dong 1)
# Xem docs/do-luong/do-luong.md muc M1.
set -u
CSV=${1:-policy.csv}
OUT=${2:-seg-result-$(date +%F).txt}
: > "$OUT"
log(){ printf '%s\n' "$1" | tee -a "$OUT"; }

[ -f "$CSV" ] || { echo "Khong thay $CSV"; exit 1; }

log "# seg-check $(date -u +%FT%TZ)  nguon: $CSV"
log "$(printf '%-16s %-15s %-6s %-7s %-7s %-8s %s' SRC DST PORT EXPECT ACTUAL KQ NOTE)"

declare -A SSHOK
M=0; bad=0; err=0

while IFS=, read -r src dst port exp note || [ -n "${src:-}" ]; do
  src="${src%%[[:space:]]*}"; src="${src##[[:space:]]}"
  case "$src" in ''|\#*|src_host) continue;; esac
  exp="$(echo "$exp" | tr -d '[:space:]')"
  note="$(echo "${note:-}" | sed 's/^ *//')"

  # Kiem SSH toi src mot lan, nho lai
  if [ -z "${SSHOK[$src]+x}" ]; then
    if ssh -n -o ConnectTimeout=8 -o BatchMode=yes "$src" true 2>/dev/null; then SSHOK[$src]=1; else SSHOK[$src]=0; fi
  fi
  if [ "${SSHOK[$src]}" = 0 ]; then
    log "$(printf '%-16s %-15s %-6s %-7s %-7s %-8s %s' "$src" "$dst" "$port" "$exp" "-" "ERR-SSH" "$note")"
    err=$((err+1)); continue
  fi

  # Probe tren host nguon: nc hoac /dev/tcp. $D/$P no ra o remote.
  remote="D='$dst'; P='$port'; if command -v nc >/dev/null 2>&1; then nc -z -w3 \"\$D\" \"\$P\" >/dev/null 2>&1; else timeout 3 bash -c \"echo > /dev/tcp/\$D/\$P\" >/dev/null 2>&1; fi"
  if ssh -n -o ConnectTimeout=8 -o BatchMode=yes "$src" "$remote" 2>/dev/null; then act=ALLOW; else act=BLOCK; fi

  if [ "$act" = "$exp" ]; then kq=OK; else kq="SAI<<"; bad=$((bad+1)); fi
  M=$((M+1))
  log "$(printf '%-16s %-15s %-6s %-7s %-7s %-8s %s' "$src" "$dst" "$port" "$exp" "$act" "$kq" "$note")"
done < "$CSV"

log "--------------------------------------------------------------"
log "M (luong da kiem)      = $M"
log "unintended (SAI<<)     = $bad"
log "ERR-SSH (chua kiem)    = $err"
if [ "$err" -gt 0 ]; then log "  (ERR-SSH: host nguon chua SSH vao duoc qua bastion — xem ghi chu policy.csv)"; fi
exit 0

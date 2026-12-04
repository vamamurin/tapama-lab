# gd.sh — tai file lon tu Google Drive nhu nut "Download anyway".
# Dung:  source gd.sh ; gd <file-id> <file-ra>
# Giu cookie, gui du cac truong cua form xac nhan, in thong bao cua Google neu khong lay duoc file.
# Xem docs/runbooks/pnetlab.md muc 3.1.
gd() {   # gd <file-id> <file-ra> : tai file lon tu Google Drive nhu nut "Download anyway"
  local base=https://drive.usercontent.google.com/download jar form q
  jar=$(mktemp) form=$(mktemp)
  if ! wget -q --save-cookies "$jar" --keep-session-cookies -O "$form" "$base?id=$1&export=download" || [ ! -s "$form" ]; then
    echo "== Google tra loi loi hoac rong. Xem ma loi: wget -S -O /dev/null '$base?id=$1&export=download'"
    rm -f "$jar" "$form"; return 1
  fi
  if ! head -c 300 "$form" | grep -qi '<html'; then          # file nho: Google tra thang file
    mv "$form" "$2"; rm -f "$jar"; ls -lh "$2"; return 0
  fi
  q=$(grep -oP 'name="\K[^"]+" value="[^"]*' "$form" | sed 's/" value="/=/' | paste -sd '&')
  if [ -z "$q" ]; then
    echo "== Khong co form xac nhan. Google tra ve:"
    grep -oP '<title>\K[^<]+|uc-(error|warning)-(caption|subcaption)">\K[^<]+' "$form"
    rm -f "$jar" "$form"; return 1
  fi
  wget -c --load-cookies "$jar" -O "$2" "$base?$q" || { echo "== wget loi"; rm -f "$jar" "$form"; return 1; }
  rm -f "$jar" "$form"
  if [ ! -s "$2" ] || head -c 300 "$2" | grep -qi '<html'; then
    echo "== Google tra ve trang HTML thay vi file:"
    grep -oP '<title>\K[^<]+|uc-(error|warning)-(caption|subcaption)">\K[^<]+' "$2"
    rm -f "$2"; return 1
  fi
  ls -lh "$2"
}

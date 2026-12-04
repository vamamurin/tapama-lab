#!/bin/bash
# Tapama device certificate expiry reminder. Run hourly by a systemd user timer;
# the script decides whether a notification is due.
set -u
CN=vamamurin
CRT="$HOME/.tapama-device/$CN.crt"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/tapama/cert-notify.last"
APP="Tapama"
TAG="tapama-device-cert"          # same tag -> new notification replaces the previous one

notify() {  # notify <urgency> <icon> <title> <body>
  notify-send -u "$1" -a "$APP" -i "$2" \
    -h "string:x-canonical-private-synchronous:$TAG" -h "string:x-dunst-stack-tag:$TAG" \
    "$3" "$4"
}

end=$(openssl x509 -in "$CRT" -noout -enddate 2>/dev/null | cut -d= -f2)
if [ -z "$end" ]; then
  notify critical dialog-error "Device certificate unreadable" "Cannot read $CRT. Check the file before access is lost."
  exit 1
fi
secs=$(( $(date -d "$end" +%s) - $(date +%s) ))
left=$(( secs / 86400 ))
[ "$secs" -lt 0 ] && left=-1
left=${TAPAMA_FAKE_DAYS:-$left}            # test: env TAPAMA_FAKE_DAYS=3
when=$(date -d "$end" '+%a %d %b %Y, %H:%M')

if   [ "$left" -ge 30 ]; then exit 0
elif [ "$left" -ge 20 ]; then gap=86400; urg=normal
elif [ "$left" -ge 10 ]; then gap=43200; urg=normal
elif [ "$left" -ge 5 ];  then gap=28800; urg=critical
else                          gap=3600;  urg=critical
fi

now=$(date +%s); last=$(cat "$STATE" 2>/dev/null || echo 0)
[ "${TAPAMA_FAKE_DAYS:-}" ] || [ $(( now - last )) -ge $(( gap - 300 )) ] || exit 0   # 5 min slack for timer drift

if [ "$left" -lt 0 ]; then
  icon=dialog-error;   title="Device certificate"
  body="Expired on $when. Online renewal is no longer possible. Re-enroll this device cert."
elif [ "$left" -eq 0 ]; then
  icon=dialog-error;   title="Device certificate"
  body="Expires at $when. Renew now: ~/.tapama-device/renew.sh"
else
  [ "$urg" = critical ] && icon=dialog-warning || icon=dialog-information
  title="Device certificate"
  body="Expires on $when. Renew with: ~/.tapama-device/renew.sh"
fi

mkdir -p "$(dirname "$STATE")"
notify "$urg" "$icon" "$title" "$body" && [ -z "${TAPAMA_FAKE_DAYS:-}" ] && echo "$now" > "$STATE"

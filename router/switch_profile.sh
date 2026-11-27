#!/bin/sh
# Switch active VPN profile (and optional outbound tag).
# Usage: switch_profile.sh <1-5> [outbound-tag]
PROFILE="$1"
TAG="$2"
LOCK=/etc/xray/switch.lock
LOG=/etc/xray/vpn.log
ACTIVE=/etc/xray/active_profile
CFG=/etc/xray/config.json
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

case "$PROFILE" in 1|2|3|4|5|6) ;; *) echo "BAD_PROFILE"; exit 1;; esac
if [ -n "$TAG" ]; then
  case "$TAG" in *[!A-Za-z0-9_.-]*) echo "BAD_TAG"; exit 1;; esac
fi

# Only one switch at a time.
if [ -f "$LOCK" ]; then echo "BUSY"; exit 1; fi
echo "$$" > "$LOCK"
trap 'rm -f "$LOCK"' EXIT INT TERM

OLD=/tmp/xray-old.$$.json
cp "$CFG" "$OLD" 2>/dev/null || { echo "NO_OLD_CONFIG"; exit 1; }

if [ "$PROFILE" = "6" ]; then
  BUILD=$(/etc/xray/build_config6.sh "$TAG" 2>&1)
else
  BUILD=$(/etc/xray/build_config.sh "$PROFILE" "$TAG" 2>&1)
fi
case "$BUILD" in
  OK\ *) NEW=${BUILD#OK } ;;
  *) echo "BUILD_FAILED $BUILD"; exit 1 ;;
esac
[ -f "$NEW" ] || { echo "BUILD_MISSING"; exit 1; }

# Take devices off the tunnel while it restarts, so they do not blackhole.
/etc/xray/apply_devices.sh remove >/dev/null 2>&1

kill $(pidof xray) 2>/dev/null
i=0
while pidof xray >/dev/null 2>&1 && [ $i -lt 10 ]; do sleep 1; i=$((i+1)); done
pidof xray >/dev/null 2>&1 && kill -9 $(pidof xray) 2>/dev/null

cp "$NEW" "$CFG" || { echo "COPY_FAILED"; cp "$OLD" "$CFG"; exit 1; }
rm -f "$NEW"
start-stop-daemon -S -b -x /etc/xray/xray -- -c "$CFG" >/dev/null 2>&1

i=0
while [ $i -lt 15 ]; do
  ip link show tun0 >/dev/null 2>&1 && break
  sleep 1
  i=$((i+1))
done

ok=0
i=0
TRIES=4
[ "$PROFILE" = "6" ] && TRIES=8
while [ $i -lt $TRIES ]; do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 --interface tun0 https://www.gstatic.com/generate_204 2>/dev/null)
  if [ "$code" = "204" ] || [ "$code" = "200" ]; then ok=1; break; fi
  sleep 2
  i=$((i+1))
done

if [ "$ok" -eq 1 ]; then
  printf '%s\n%s\n' "$PROFILE" "$TAG" > "$ACTIVE"
  /etc/xray/apply_devices.sh >/dev/null 2>&1
  log "PROFILE_SWITCHED p=$PROFILE tag=$TAG"
  echo "OK profile=$PROFILE tag=$TAG"
  rm -f "$OLD"
  exit 0
fi

# Roll back to the previous config.
log "PROFILE_SWITCH_FAILED p=$PROFILE tag=$TAG"
cp "$OLD" "$CFG" 2>/dev/null
kill $(pidof xray) 2>/dev/null
sleep 1
start-stop-daemon -S -b -x /etc/xray/xray -- -c "$CFG" >/dev/null 2>&1
rm -f "$OLD"
echo "SWITCH_FAILED"
exit 1

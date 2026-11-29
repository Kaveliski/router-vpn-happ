#!/bin/sh
# Watchdog: keep the Xray TUN alive and keep devices from blackholing.
LOG=/etc/xray/vpn.log
PIDFILE=/etc/xray/watchdog.pid
LOCK=/tmp/watchdog.lock
FAILS=0
LAST_CONF=""

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

# One instance only. A stale lock is reused when its PID is gone.
if ! mkdir "$LOCK" 2>/dev/null; then
  old=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$old" ] && kill -0 "$old" 2>/dev/null; then
    exit 0
  fi
  rm -rf "$LOCK"
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
echo $$ > "$LOCK/pid"
echo $$ > "$PIDFILE"
trap 'rm -rf "$LOCK"' EXIT INT TERM

tun_ok() {
  pidof xray >/dev/null 2>&1 || return 1
  ip link show tun0 >/dev/null 2>&1 || return 1
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 --interface tun0 https://www.gstatic.com/generate_204 2>/dev/null)
  [ "$code" = "204" ] || [ "$code" = "200" ] || return 1
  return 0
}

reset_auto() {
  netstat -ln 2>/dev/null | grep -q '127.0.0.1:8080' || return 1
  /etc/xray/xray api bo -s 127.0.0.1:8080 -b auto -r >/dev/null 2>&1
}

log "WATCHDOG_START"
while true; do
  if [ -f /etc/xray/switch.lock ]; then
    sleep 2
    continue
  fi
  if [ -f /etc/xray/disabled ]; then
    if ip rule show | grep -q "lookup vpn_ps5"; then
      /etc/xray/apply_devices.sh remove >/dev/null 2>&1
      log "DISABLED_ALL_DIRECT"
    fi
    FAILS=0
    sleep 10
    continue
  fi
  if tun_ok; then
    FAILS=0
    had=$(ip rule show | grep -c "lookup vpn_ps5")
    conf_sum=$(md5sum /etc/xray/devices.conf 2>/dev/null | awk '{print $1}')
    if [ "$had" -eq 0 ] || [ "$conf_sum" != "$LAST_CONF" ]; then
      /etc/xray/apply_devices.sh >/dev/null 2>&1
      LAST_CONF="$conf_sum"
      [ "$had" -eq 0 ] && log "VPN_DEVICES_ON"
    fi
  else
    FAILS=$((FAILS+1))
    log "TUN_FAIL fails=$FAILS"
    if ! pidof xray >/dev/null 2>&1; then
      start-stop-daemon -S -b -x /etc/xray/xray -- -c /etc/xray/config.json >/dev/null 2>&1
      log "XRAY_RESTART"
    fi
    # A speed-pinned server may have died. Return to leastPing before the
    # third failure so the observatory can pick a live server again.
    if [ "$FAILS" -ge 2 ]; then
      if reset_auto; then
        log "BALANCER_AUTO_RESET"
      fi
    fi
    if [ "$FAILS" -ge 3 ]; then
      if ! ip link show tun0 >/dev/null 2>&1; then
        kill $(pidof xray) 2>/dev/null
        log "XRAY_KILL_NO_TUN"
      fi
      /etc/xray/apply_devices.sh remove >/dev/null 2>&1
      log "ALL_DEVICES_FALLBACK_DIRECT"
      FAILS=0
    fi
  fi
  if [ -f /etc/xray/access.log ]; then
    sz=$(wc -c < /etc/xray/access.log 2>/dev/null)
    if [ "$sz" -gt 2000000 ]; then
      : > /etc/xray/access.log
      log "ACCESS_LOG_ROTATED"
    fi
  fi
  sleep 10
done

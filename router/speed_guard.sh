#!/bin/sh
# Speed guard: keep the active HAPP server fast.
#
# It measures the current server through the active-in SOCKS port, then tests
# a rotating batch of candidates through the speed balancer. If a candidate is
# clearly faster, it pins the auto balancer to it with the Xray API. No Xray
# restart happens, so existing connections keep working.
#
# Config: /etc/xray/speed.conf (optional)
#   MIN_SPEED=1200000   bytes/sec, switch below this
#   GOOD_SPEED=3000000  bytes/sec, stop testing when a candidate is this fast
#   INTERVAL=600        seconds between checks
#   CANDIDATES=6        servers tested per check
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
LOG=/etc/xray/vpn.log
API=127.0.0.1:8080
XRAY=/etc/xray/xray
PROFILE=/etc/xray/profiles/profile6.json
JQ=/etc/xray/jq
STATE=/etc/xray/speed_state
CONF=/etc/xray/speed.conf
LOCK=/tmp/speed_guard.lock
TMPLIST=/tmp/speed_candidates.$$
ACTIVE_PORT=10808
SPEED_PORT=10809
TEST_URL='https://speed.cloudflare.com/__down?bytes=3000000'
CAND_URL='https://speed.cloudflare.com/__down?bytes=2000000'

MIN_SPEED=1200000
GOOD_SPEED=3000000
INTERVAL=600
CANDIDATES=6
START_DELAY=90
[ -f "$CONF" ] && . "$CONF"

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
echo $$ > /etc/xray/speed_guard.pid
trap 'rm -rf "$LOCK"; rm -f "$TMPLIST"' EXIT INT TERM

api_ready() {
  netstat -ln 2>/dev/null | grep -q '127.0.0.1:8080'
}

measure() {
  port="$1"; url="$2"; tmo="$3"
  out=$(curl -s -o /dev/null -w '%{http_code} %{speed_download}' --max-time "$tmo" --socks5-hostname "127.0.0.1:$port" "$url" 2>/dev/null)
  code=$(printf '%s\n' "$out" | awk '{print $1}')
  spd=$(printf '%s\n' "$out" | awk '{print int($2)}')
  case "$code" in
    200|204|206) [ -n "$spd" ] && echo "$spd" || echo 0 ;;
    *) echo 0 ;;
  esac
}

api_bi() { "$XRAY" api bi -s "$API" auto 2>/dev/null; }

override_tag() {
  api_bi | awk '/Selecting Override:/{f=1;next} /Selects:/{f=0} f && NF>=2 {print $2; exit}'
}

selected_tag() {
  api_bi | awk '/Selects:/{f=1;next} f && NF>=2 {print $2; exit}'
}

auto_list() {
  "$JQ" -r '.routing.balancers[]? | select(.tag=="auto") | .selector[]?' "$PROFILE" 2>/dev/null
}

check_once() {
  [ -f /etc/xray/disabled ] && return 0
  [ -f /etc/xray/switch.lock ] && return 0
  pidof xray >/dev/null 2>&1 || return 0
  api_ready || return 0
  [ -f "$PROFILE" ] || return 0

  cur=$(override_tag)
  [ -n "$cur" ] || cur=$(selected_tag)
  active=$(measure "$ACTIVE_PORT" "$TEST_URL" 12)
  log "SPEED_CHECK tag=$cur speed=$active"
  [ "$active" -ge "$MIN_SPEED" ] && return 0

  # Build the candidate ring from the auto selector (24 servers by default).
  auto_list > "$TMPLIST"
  count=$(wc -l < "$TMPLIST" 2>/dev/null | tr -d ' ')
  [ -n "$count" ] || count=0
  [ "$count" -gt 0 ] || { log "SPEED_NO_CANDIDATES"; return 0; }

  idx=0
  [ -f "$STATE" ] && idx=$(cat "$STATE" 2>/dev/null)
  case "$idx" in ''|*[!0-9]*) idx=0 ;; esac
  idx=$((idx % count))

  best=0
  besttag=""
  i=0
  tested=0
  while [ "$i" -lt "$count" ] && [ "$tested" -lt "$CANDIDATES" ]; do
    pos=$(( (idx + i) % count ))
    tag=$(sed -n "$((pos+1))p" "$TMPLIST")
    i=$((i+1))
    [ -z "$tag" ] && continue
    [ "$tag" = "$cur" ] && continue

    "$XRAY" api bo -s "$API" -b speed "$tag" >/dev/null 2>&1 || continue
    s=$(measure "$SPEED_PORT" "$CAND_URL" 8)
    log "SPEED_CAND tag=$tag speed=$s"
    tested=$((tested+1))
    if [ "$s" -gt "$best" ]; then
      best=$s
      besttag=$tag
    fi
    [ "$s" -ge "$GOOD_SPEED" ] && break
  done

  "$XRAY" api bo -s "$API" -b speed -r >/dev/null 2>&1
  echo $(( (idx + tested) % count )) > "$STATE" 2>/dev/null

  if [ -n "$besttag" ] && [ "$best" -ge "$MIN_SPEED" ] && [ "$best" -gt $((active + active / 5)) ]; then
    "$XRAY" api bo -s "$API" -b auto "$besttag" >/dev/null 2>&1
    sleep 2
    verify=$(measure "$ACTIVE_PORT" "$TEST_URL" 12)
    if [ "$verify" -ge "$MIN_SPEED" ]; then
      log "SPEED_SWITCH from=$cur to=$besttag old=$active new=$verify"
    else
      "$XRAY" api bo -s "$API" -b auto -r >/dev/null 2>&1
      log "SPEED_SWITCH_FAILED tag=$besttag old=$active new=$verify"
    fi
  else
    log "SPEED_NO_BETTER active=$active best=$best tag=$besttag"
  fi
}

log "SPEED_GUARD_START"
sleep "$START_DELAY"
while true; do
  check_once
  sleep "$INTERVAL"
done

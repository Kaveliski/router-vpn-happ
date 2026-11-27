#!/bin/sh
LOG=/etc/xray/vpn.log
STATE=/etc/xray/vpn_state
TABLE=vpn_ps5
CONF=/etc/xray/devices.conf
TMP=/tmp/vpn_active.$$
BLOCK=/etc/xray/block_services.sh
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

[ -x "$BLOCK" ] && "$BLOCK" ensure >/dev/null 2>&1

remove_ip() {
  ip=$1
  [ -z "$ip" ] && return
  ip rule del from "$ip" lookup "$TABLE" pref 200 2>/dev/null
  ip rule del from "$ip" to 192.168.0.0/16 lookup main pref 100 2>/dev/null
  iptables -t nat -D POSTROUTING -s "$ip" -o tun0 -j MASQUERADE 2>/dev/null
  iptables -D FORWARD -i br-lan -o tun0 -s "$ip" -j ACCEPT 2>/dev/null
  iptables -D FORWARD -i tun0 -o br-lan -d "$ip" -j ACCEPT 2>/dev/null
}

set_state() {
  cur=$(cat "$STATE" 2>/dev/null)
  [ "$cur" = "$1" ] || { echo "$1" > "$STATE"; log "STATE_$1"; }
}

if [ "$1" = "remove" ]; then
  ip rule show | grep "lookup $TABLE" | while read -r line; do
    rip=$(echo "$line" | awk '{print $3}')
    remove_ip "$rip"
    log "DEVICE_FALLBACK $rip"
  done
  if [ -f "$CONF" ]; then
    while read -r ip mac name state; do
      case "$ip" in ''|\#*) continue;; esac
      remove_ip "$ip"
    done < "$CONF"
  fi
  set_state down
  [ -x "$BLOCK" ] && "$BLOCK" ensure >/dev/null 2>&1
  echo "ALL_DIRECT"
  exit 0
fi

grep -q "$TABLE" /etc/iproute2/rt_tables || echo "100 $TABLE" >> /etc/iproute2/rt_tables
ip route replace default dev tun0 table "$TABLE" 2>/dev/null

: > "$TMP"
if [ -f "$CONF" ]; then
  while read -r ip mac name state; do
    case "$ip" in ''|\#*) continue;; esac
    case "$ip" in *.*.*.*) ;; *) continue;; esac
    [ -z "$state" ] && state=on
    [ "$state" = "on" ] || { remove_ip "$ip"; continue; }
    echo "$ip" >> "$TMP"
  done < "$CONF"
fi

# Drop rules for IPs that are gone or turned off.
ip rule show | grep "lookup $TABLE" | while read -r line; do
  rip=$(echo "$line" | awk '{print $3}')
  [ -z "$rip" ] && continue
  grep -Fxq "$rip" "$TMP" || { remove_ip "$rip"; log "DEVICE_REMOVED $rip"; }
done

count=0
if [ -f "$CONF" ]; then
  while read -r ip mac name state; do
    case "$ip" in ''|\#*) continue;; esac
    case "$ip" in *.*.*.*) ;; *) continue;; esac
    [ -z "$state" ] && state=on
    [ "$state" = "on" ] || continue
    count=$((count+1))
    added=0
    ip rule show | grep -q "from $ip lookup $TABLE" || added=1
    ip rule add from "$ip" to 192.168.0.0/16 lookup main pref 100 2>/dev/null
    ip rule add from "$ip" lookup "$TABLE" pref 200 2>/dev/null
    iptables -t nat -C POSTROUTING -s "$ip" -o tun0 -j MASQUERADE 2>/dev/null || iptables -t nat -A POSTROUTING -s "$ip" -o tun0 -j MASQUERADE
    iptables -C FORWARD -i br-lan -o tun0 -s "$ip" -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i br-lan -o tun0 -s "$ip" -j ACCEPT
    iptables -C FORWARD -i tun0 -o br-lan -d "$ip" -j ACCEPT 2>/dev/null || iptables -I FORWARD 1 -i tun0 -o br-lan -d "$ip" -j ACCEPT
    [ "$added" -eq 1 ] && log "DEVICE_ADDED $ip"
  done < "$CONF"
fi

rm -f "$TMP"
if [ "$count" -gt 0 ]; then set_state up; else set_state down; fi
[ -x "$BLOCK" ] && "$BLOCK" ensure >/dev/null 2>&1

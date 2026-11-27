#!/bin/sh
# Device registry helpers for the VPN panel.
# Usage:
#   devices.sh list
#   devices.sh detect
#   devices.sh add <ip> <mac> <name>
#   devices.sh remove <ip|mac>
#   devices.sh toggle <ip|mac> on|off
CONF=/etc/xray/devices.conf
LEASES=/tmp/dhcp.leases
LOG=/etc/xray/vpn.log
log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

valid_ip() {
  echo "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$' || return 1
  echo "$1" | awk -F. '{for(i=1;i<=4;i++) if($i<0||$i>255) exit 1}'
}
valid_mac() { normalize_mac "$1" >/dev/null 2>&1; }
normalize_mac() {
  m=$(printf '%s' "$1" | tr -d ':.-' | tr 'A-F' 'a-f')
  printf '%s' "$m" | grep -Eq '^[0-9a-f]{12}$' || return 1
  printf '%s' "$m" | sed 's/../&:/g; s/:$//'
}
clean_name() { echo "$1" | tr -cd 'A-Za-z0-9_.-' | cut -c1-24; }

lease_ip_for_mac() { awk -v m="$1" 'tolower($2)==tolower(m){print $3; exit}' "$LEASES" 2>/dev/null; }
lease_name_for_ip() { awk -v ip="$1" '$3==ip{print $4; exit}' "$LEASES" 2>/dev/null; }
is_online() { ip neigh show "$1" 2>/dev/null | grep -Eq 'REACHABLE|STALE|DELAY|PROBE'; }

ensure_static() {
  ip=$1; mac=$2; name=$3
  uci show dhcp 2>/dev/null | grep -qi "mac='$mac'" && return 0
  uci show dhcp 2>/dev/null | grep -q "ip='$ip'" && return 0
  sec=$(uci add dhcp host) || return 1
  uci set "dhcp.$sec.mac=$mac"
  uci set "dhcp.$sec.ip=$ip"
  [ -n "$name" ] && uci set "dhcp.$sec.name=$name"
  uci commit dhcp
  /etc/init.d/dnsmasq reload >/dev/null 2>&1
  log "STATIC_LEASE $ip $mac $name"
}

case "$1" in
  list)
    [ -f "$CONF" ] || exit 0
    while read -r ip mac name state; do
      case "$ip" in ''|\#*) continue;; esac
      [ -z "$state" ] && state=on
      lip=$(lease_ip_for_mac "$mac")
      host=$(lease_name_for_ip "$lip")
      [ -z "$host" ] && host=$(lease_name_for_ip "$ip")
      [ "$host" = "*" ] && host=""
      on=off
      if [ -n "$lip" ]; then on=on; fi
      if [ "$lip" = "$ip" ] && is_online "$ip"; then on=on; fi
      printf '%s|%s|%s|%s|%s|%s|%s\n' "$ip" "$mac" "$name" "$state" "$on" "$host" "$lip"
    done < "$CONF"
    ;;
  detect)
    [ -f "$LEASES" ] || exit 0
    awk 'NF>=4 {print $3"|"$2"|"$4}' "$LEASES" | sort -t'|' -k1,1 | while IFS='|' read -r ip mac host; do
      grep -qi " $mac " "$CONF" 2>/dev/null && continue
      [ "$host" = "*" ] && host=""
      printf '%s|%s|%s\n' "$ip" "$mac" "$host"
    done
    ;;
  add)
    ip=$2; mac=$(normalize_mac "$3"); name=$(clean_name "$4")
    valid_ip "$ip" || { echo "BAD_IP"; exit 1; }
    [ -n "$mac" ] || { echo "BAD_MAC"; exit 1; }
    [ -n "$name" ] || name=$(lease_name_for_ip "$ip")
    [ "$name" = "*" ] && name=""
    [ -n "$name" ] || name="device"
    tmp=/tmp/devices.$$
    awk -v ip="$ip" -v mac="$mac" -v name="$name" '
      BEGIN { done=0 }
      /^#/ { print; next }
      NF>=3 {
        if (tolower($2)==tolower(mac) || $1==ip) {
          if (!done) { print ip, mac, name, "on"; done=1 }
          next
        }
        print
      }
      END { if (!done) print ip, mac, name, "on" }
    ' "$CONF" > "$tmp" 2>/dev/null
    mv "$tmp" "$CONF"
    ensure_static "$ip" "$mac" "$name"
    /etc/xray/apply_devices.sh >/dev/null 2>&1
    log "DEVICE_ADD $ip $mac $name"
    echo "OK"
    ;;
  remove)
    key=$2
    [ -n "$key" ] || { echo "NO_KEY"; exit 1; }
    if ! valid_ip "$key"; then
      key=$(normalize_mac "$key") || { echo "BAD_KEY"; exit 1; }
    fi
    tmp=/tmp/devices.$$
    awk -v key="$key" '
      /^#/ { print; next }
      NF>=3 {
        if ($1==key || tolower($2)==tolower(key)) next
        print
      }
    ' "$CONF" > "$tmp" 2>/dev/null
    mv "$tmp" "$CONF"
    /etc/xray/apply_devices.sh >/dev/null 2>&1
    log "DEVICE_REMOVE $key"
    echo "OK"
    ;;
  toggle)
    key=$2; state=$3
    case "$state" in on|off) ;; *) echo "BAD_STATE"; exit 1;; esac
    [ -n "$key" ] || { echo "NO_KEY"; exit 1; }
    if ! valid_ip "$key"; then
      key=$(normalize_mac "$key") || { echo "BAD_KEY"; exit 1; }
    fi
    tmp=/tmp/devices.$$
    awk -v key="$key" -v st="$state" '
      /^#/ { print; next }
      NF>=3 {
        if ($1==key || tolower($2)==tolower(key)) { $4=st; print; next }
        print
      }
    ' "$CONF" > "$tmp" 2>/dev/null
    mv "$tmp" "$CONF"
    /etc/xray/apply_devices.sh >/dev/null 2>&1
    log "DEVICE_TOGGLE $key $state"
    echo "OK"
    ;;
  *)
    echo "USAGE"
    exit 1
    ;;
esac

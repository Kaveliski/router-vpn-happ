#!/bin/sh
# Ping / TCP-check the VLESS servers of one profile.
# Usage: ping_servers.sh <1-5>
# Output TSV: tag address port network icmp_ms tcp_ok
P="$1"
DIR=/etc/xray/profiles
JQ=/etc/xray/jq
case "$P" in 1|2|3|4|5|6) ;; *) echo "BAD_PROFILE"; exit 1;; esac
F="$DIR/profile$P.json"
[ -f "$F" ] || { echo "NO_PROFILE"; exit 1; }

TMPD=/tmp/vpnping.$$
mkdir -p "$TMPD"
trap 'rm -rf "$TMPD"' EXIT INT TERM
$JQ -r '.outbounds[] | select(.protocol=="vless") | [.tag, .settings.vnext[0].address, (.settings.vnext[0].port|tostring), (.streamSettings.network // "tcp")] | @tsv' "$F" > "$TMPD/list" 2>/dev/null

MAX=${PING_PARALLEL:-12}
running=0
while IFS="$(printf '\t')" read -r tag addr port net; do
  [ -z "$tag" ] && continue
  (
    case "$addr" in
      *[!0-9.]*) ip=$(nslookup "$addr" 2>/dev/null | awk '/^Address: /{a=$2} END{print a}') ;;
      *) ip=$addr ;;
    esac
    [ -z "$ip" ] && ip=$addr
    icmp="-"
    if echo "$ip" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; then
      r=$(ping -c 1 -W 2 "$ip" 2>/dev/null | awk -F'time=' '/time=/{print $2}' | awk '{print $1}')
      [ -n "$r" ] && icmp=$r
    fi
    if timeout 3 nc "$ip" "$port" </dev/null >/dev/null 2>&1; then tcp=OK; else tcp=FAIL; fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$tag" "$addr" "$port" "$net" "$icmp" "$tcp" > "$TMPD/out.$tag"
  ) &
  running=$((running+1))
  if [ "$running" -ge "$MAX" ]; then
    wait
    running=0
  fi
done < "$TMPD/list"
wait
cat "$TMPD"/out.* 2>/dev/null | sort

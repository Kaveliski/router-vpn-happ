#!/bin/sh
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
CONF=/etc/xray/blocks.conf
DNS=/etc/dnsmasq.conf
LOG=/etc/xray/vpn.log
CHAIN=SVC_BLOCK
CHAIN6=SVC_BLOCK6
SERVICES="minecraft youtube tiktok instagram telegram"

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

ensure_conf() {
  [ -s "$CONF" ] && return 0
  umask 077
  cat > "$CONF" <<'EOF'
# service on|off
minecraft on
youtube off
tiktok off
instagram off
telegram off
EOF
}

svc_state() {
  v=$(awk -v s="$1" '$1==s {print $2; exit}' "$CONF" 2>/dev/null)
  [ "$v" = "on" ] && echo on || echo off
}

any_on() {
  for s in $SERVICES; do
    [ "$(svc_state "$s")" = "on" ] && return 0
  done
  return 1
}

domains_for() {
  case "$1" in
    minecraft)
      cat <<'EOF'
minecraft.net
mojang.com
minecraftservices.com
minecraft.azureedge.net
EOF
      ;;
    youtube)
      cat <<'EOF'
youtube.com
youtu.be
ytimg.com
googlevideo.com
youtube-nocookie.com
youtubei.googleapis.com
EOF
      ;;
    tiktok)
      cat <<'EOF'
tiktok.com
tiktokcdn.com
tiktokv.com
byteoversea.com
ibytedtos.com
musical.ly
EOF
      ;;
    instagram)
      cat <<'EOF'
instagram.com
cdninstagram.com
ig.me
EOF
      ;;
    telegram)
      cat <<'EOF'
telegram.org
telegram.me
t.me
tdesktop.com
telesco.pe
telegram-cdn.org
cdn-telegram.org
EOF
      ;;
  esac
}

build_v4() {
  iptables -N "$CHAIN" 2>/dev/null
  iptables -F "$CHAIN" 2>/dev/null
  if [ "$(svc_state minecraft)" = "on" ]; then
    iptables -A "$CHAIN" -p tcp --dport 25565 -j REJECT
    iptables -A "$CHAIN" -p udp --dport 19132:19133 -j REJECT
  fi
}

build_v6() {
  ip6tables -N "$CHAIN6" 2>/dev/null
  ip6tables -F "$CHAIN6" 2>/dev/null
  if [ "$(svc_state minecraft)" = "on" ]; then
    ip6tables -A "$CHAIN6" -p tcp --dport 25565 -j REJECT
    ip6tables -A "$CHAIN6" -p udp --dport 19132:19133 -j REJECT
  fi
}

jump_first() {
  chain="$1"; tool="$2"
  if [ "$("$tool" -S FORWARD 2>/dev/null | grep '^-A' | head -n 1)" = "-A FORWARD -j $chain" ]; then
    return 0
  fi
  while "$tool" -D FORWARD -j "$chain" 2>/dev/null; do :; done
  "$tool" -I FORWARD 1 -j "$chain" 2>/dev/null
}

remove_jump() {
  chain="$1"; tool="$2"
  while "$tool" -D FORWARD -j "$chain" 2>/dev/null; do :; done
}

apply_dns() {
  tmp=/tmp/block_dns.$$
  {
    echo "# BLOCK-SERVICES-START"
    for s in $SERVICES; do
      [ "$(svc_state "$s")" = "on" ] || continue
      domains_for "$s" | while read -r d; do
        [ -n "$d" ] && echo "local=/$d/"
      done
    done
    echo "# BLOCK-SERVICES-END"
  } > "$tmp"
  old=$(sed -n '/^# BLOCK-SERVICES-START$/,/^# BLOCK-SERVICES-END$/p' "$DNS" 2>/dev/null)
  new=$(cat "$tmp")
  if [ "$old" != "$new" ]; then
    sed -i '/^# BLOCK-SERVICES-START$/,/^# BLOCK-SERVICES-END$/d' "$DNS" 2>/dev/null
    cat "$tmp" >> "$DNS"
    chmod 644 "$DNS"
    /etc/init.d/dnsmasq restart >/dev/null 2>&1
    log "BLOCK_DNS_UPDATED"
  fi
  rm -f "$tmp"
}

apply_all() {
  ensure_conf
  build_v4
  build_v6
  if any_on; then
    jump_first "$CHAIN" iptables
    jump_first "$CHAIN6" ip6tables
  else
    remove_jump "$CHAIN" iptables
    remove_jump "$CHAIN6" ip6tables
  fi
  apply_dns
  on=""
  for s in $SERVICES; do
    [ "$(svc_state "$s")" = "on" ] && on="$on $s"
  done
  log "BLOCK_APPLY$on"
}

ensure_all() {
  ensure_conf
  if any_on; then
    iptables -N "$CHAIN" 2>/dev/null
    ip6tables -N "$CHAIN6" 2>/dev/null
    iptables -S "$CHAIN" 2>/dev/null | grep -q '^-A' || build_v4
    ip6tables -S "$CHAIN6" 2>/dev/null | grep -q '^-A' || build_v6
    jump_first "$CHAIN" iptables
    jump_first "$CHAIN6" ip6tables
    grep -q '^# BLOCK-SERVICES-START$' "$DNS" 2>/dev/null || apply_dns
  else
    remove_jump "$CHAIN" iptables
    remove_jump "$CHAIN6" ip6tables
    if grep -q '^# BLOCK-SERVICES-START$' "$DNS" 2>/dev/null; then
      apply_dns
    fi
  fi
}

case "$1" in
  apply)
    apply_all
    echo OK
    ;;
  ensure)
    ensure_all
    ;;
  status)
    ensure_conf
    for s in $SERVICES; do
      echo "$s|$(svc_state "$s")"
    done
    ;;
  set)
    svc="$2"; state="$3"
    case "$svc" in
      minecraft|youtube|tiktok|instagram|telegram) ;;
      *) echo BAD_SERVICE; exit 1 ;;
    esac
    case "$state" in
      on|off) ;;
      *) echo BAD_STATE; exit 1 ;;
    esac
    ensure_conf
    tmp=/tmp/blocks_conf.$$
    awk -v s="$svc" -v st="$state" '
      BEGIN{done=0}
      $1==s {print s, st; done=1; next}
      {print}
      END{if(!done) print s, st}
    ' "$CONF" > "$tmp" && mv "$tmp" "$CONF"
    chmod 600 "$CONF"
    apply_all
    echo OK
    ;;
  *)
    echo "usage: $0 apply|ensure|status|set SERVICE on|off"
    exit 1
    ;;
esac

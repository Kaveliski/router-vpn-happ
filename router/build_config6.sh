#!/bin/sh
# Build the Xray TUN config for the HAPP profile (profile 6).
# Usage: build_config6.sh [outbound-tag]
# With a tag, the auto balancer is pinned to that server (manual choice).
# Without a tag, leastPing chooses among the auto selector.
PROFILE="${PROFILE_DIR:-/etc/xray/profiles}/profile6.json"
TAG="${1:-}"
JQ="${JQ:-/etc/xray/jq}"
OUT="/tmp/xray-config6.$$.json"

[ -f "$PROFILE" ] || { echo "NO_PROFILE"; exit 1; }

if [ -n "$TAG" ]; then
  case "$TAG" in *[!A-Za-z0-9_.-]*) echo "BAD_TAG"; exit 1;; esac
  "$JQ" -e --arg t "$TAG" '.outbounds[] | select(.tag == $t and (.protocol == "vless" or .protocol == "vmess" or .protocol == "trojan" or .protocol == "shadowsocks"))' "$PROFILE" >/dev/null 2>&1 \
    || { echo "NO_TAG"; exit 1; }
fi

"$JQ" -n --slurpfile p "$PROFILE" --arg tag "$TAG" '
  ($p[0]) as $p |
  ($p.outbounds // []) as $outs |
  ($outs | map(.tag)) as $alltags |
  ($outs | map(select(.protocol != "freedom" and .protocol != "blackhole") | .tag)) as $proxytags |
  (($p.routing.balancers // []) | map(select(.tag == "auto"))[0] // {tag:"auto",selector:$proxytags,strategy:{type:"leastPing"}}) as $auto0 |
  (($p.routing.balancers // []) | map(select(.tag == "speed"))[0] // {tag:"speed",selector:$proxytags,strategy:{type:"random"}}) as $speed0 |
  (($auto0.selector // $proxytags) | map(select(. as $s | $alltags | index($s) != null))) as $autoSel0 |
  (if $tag != "" then [$tag] else $autoSel0 end) as $autoSel |
  ($p.observatory // {subjectSelector:$autoSel, probeUrl:"https://www.gstatic.com/generate_204", probeInterval:"5m", enableConcurrency:true}) as $obs0 |
  {
    log: {loglevel:"warning", access:"/etc/xray/access.log", error:"/etc/xray/error.log"},
    api: {tag:"api", services:["RoutingService"]},
    dns: ($p.dns // {queryStrategy:"UseIP", servers:["1.1.1.1","1.0.0.1"]}),
    inbounds: [
      {protocol:"tun", tag:"tun-in", settings:{name:"tun0", mtu:1420, gateway:["10.99.0.1/30"], dns:["1.1.1.1"]}},
      {listen:"127.0.0.1", port:8080, protocol:"dokodemo-door", settings:{address:"127.0.0.1"}, tag:"api"},
      {listen:"127.0.0.1", port:10808, protocol:"socks", settings:{auth:"noauth", udp:true}, tag:"active-in"},
      {listen:"127.0.0.1", port:10809, protocol:"socks", settings:{auth:"noauth", udp:true}, tag:"speedtest-in"}
    ],
    outbounds: $outs,
    routing: {
      rules: [
        {type:"field", inboundTag:["api"], outboundTag:"api"},
        {type:"field", ip:["0.0.0.0/8","10.0.0.0/8","100.64.0.0/10","127.0.0.0/8","169.254.0.0/16","172.16.0.0/12","192.168.0.0/16"], outboundTag:"direct"},
        {type:"field", inboundTag:["active-in"], balancerTag:"auto"},
        {type:"field", inboundTag:["speedtest-in"], balancerTag:"speed"},
        {type:"field", inboundTag:["tun-in"], balancerTag:"auto"}
      ],
      balancers: [
        ($auto0 | .selector = $autoSel | .fallbackTag = ($autoSel[0] // ($proxytags[0] // "direct"))),
        ($speed0 | .selector = $proxytags | .strategy = {type:"random"})
      ]
    },
    observatory: ($obs0 | .subjectSelector = $autoSel)
  }
' > "$OUT" || { rm -f "$OUT"; echo "BUILD_FAIL"; exit 1; }

if ! /etc/xray/xray -test -c "$OUT" >/tmp/xray-test6.log 2>&1; then
  echo "TEST_FAIL"
  tail -8 /tmp/xray-test6.log
  rm -f "$OUT"
  exit 1
fi
echo "OK $OUT"
exit 0

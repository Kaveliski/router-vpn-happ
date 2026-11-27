#!/bin/sh
# Build a TUN Xray config from a stored profile.
# Usage: build_config.sh <profile-number> [outbound-tag]
PROFILE="$1"
TAG="${2:-}"
DIR=/etc/xray/profiles
JQ=/etc/xray/jq
OUT=/tmp/xray-config.$$.json
[ -n "$PROFILE" ] || { echo "NO_PROFILE"; exit 1; }
[ -f "$DIR/profile$PROFILE.json" ] || { echo "NO_PROFILE"; exit 1; }
if [ -n "$TAG" ]; then
  $JQ -e --arg t "$TAG" '.outbounds[] | select(.tag == $t and .protocol == "vless")' "$DIR/profile$PROFILE.json" >/dev/null 2>&1 || { echo "NO_TAG"; exit 1; }
fi
$JQ -n --slurpfile p "$DIR/profile$PROFILE.json" --arg tag "$TAG" '
  ($p[0]) as $p |
  ($p.outbounds | map(select(.protocol != "hysteria"))) as $outs |
  ($outs | map(.tag)) as $tags |
  ($outs | map(select(.protocol == "vless") | .tag)) as $vless |
  ($p.routing // {}) as $r |
  (($r.balancers // [])
    | map(.selector = [.selector[] | select(. as $s | $tags | index($s) != null)])
    | map(if (.selector | length) == 1 and ($vless | length) > 1 then .selector = $vless else . end)
    | map(. as $b | ($b.fallbackTag // "") as $f | if $f != "" and ($tags | index($f) == null) then del(.fallbackTag) else . end)
    | map(if .strategy.settings.costs then .strategy.settings.costs = [.strategy.settings.costs[] | select(.match as $m | $tags | index($m) != null)] else . end)
    | map(select(.selector | length > 0))) as $bals |
  ($bals | map(.tag)) as $btags |
  (($r.rules // [])
    | map(select(((.inboundTag // []) - ["tun-in"]) | length == 0))
    | map(select((.outboundTag // "") as $o | $o == "" or ($tags | index($o) != null)))
    | map(select((.balancerTag // "") as $b | $b == "" or ($btags | index($b) != null)))
    | map(select((((.outboundTag // "") == "block") and ((.network // "") == "udp") and ((.port // "") == "443")) | not))) as $rules |
  {
    log: {loglevel:"warning", access:"/etc/xray/access.log", error:"/etc/xray/error.log"},
    dns: ($p.dns // {queryStrategy:"UseIP", servers:["1.1.1.1","1.0.0.1"]}),
    inbounds: [{protocol:"tun", tag:"tun-in", settings:{name:"tun0", mtu:1420, gateway:["10.99.0.1/30"], dns:["1.1.1.1"]}}],
    outbounds: $outs,
    routing: {
      rules: ([{type:"field", ip:["0.0.0.0/8","10.0.0.0/8","100.64.0.0/10","127.0.0.0/8","169.254.0.0/16","172.16.0.0/12","192.168.0.0/16"], outboundTag:"direct"}] + $rules),
      balancers: $bals
    }
  }
  | if $p.observatory then
      .observatory = ($p.observatory |
        if (.subjectSelector | length) == 1 and ($vless | length) > 1 then .subjectSelector = $vless
        else .subjectSelector = [.subjectSelector[] | select(. as $s | $tags | index($s) != null)] end)
    else . end
  | if $p.burstObservatory then
      .burstObservatory = ($p.burstObservatory |
        if (.subjectSelector | length) == 1 and ($vless | length) > 1 then .subjectSelector = $vless
        else .subjectSelector = [.subjectSelector[] | select(. as $s | $tags | index($s) != null)] end)
    else . end
  | if $tag != "" then
      .routing.balancers = (.routing.balancers | map(.selector = [$tag]))
      | (if .observatory then .observatory.subjectSelector = [$tag] else . end)
      | (if .burstObservatory then .burstObservatory.subjectSelector = [$tag] else . end)
    else . end
' > "$OUT" || { rm -f "$OUT"; echo "BUILD_FAIL"; exit 1; }
if ! /etc/xray/xray -test -c "$OUT" >/tmp/xray-test.log 2>&1; then
  echo "TEST_FAIL"
  tail -5 /tmp/xray-test.log
  rm -f "$OUT"
  exit 1
fi
echo "OK $OUT"
exit 0

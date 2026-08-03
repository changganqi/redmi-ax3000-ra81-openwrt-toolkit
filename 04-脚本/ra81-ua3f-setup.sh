#!/bin/sh
set -u

UA_FIXED='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.1 Safari/537.36 Edg/141.0.0.1'

echo '[1/7] Checking ua3f...'
if ! command -v ua3f >/dev/null 2>&1; then
  echo 'ERROR: ua3f is not installed. Run opkg install /tmp/ua3f_3.6.0-r1_arm_cortex-a7_neon-vfpv4.ipk first.'
  exit 1
fi

echo '[2/7] Configuring UA3F...'
uci set ua3f.enabled.enabled='1'
uci set ua3f.main.server_mode='TPROXY'
uci set ua3f.main.bind='0.0.0.0'
uci set ua3f.main.port='1080'
uci set ua3f.main.rewrite_mode='GLOBAL'
uci set ua3f.main.ua="$UA_FIXED"
uci set ua3f.main.ua_regex=''
uci set ua3f.main.partial_replace='0'
uci set ua3f.main.log_level='WARN'
uci set ua3f.main.l3_rewrite_ttl='1'
uci set ua3f.main.l3_rewrite_tcpts='1'
uci set ua3f.main.l3_rewrite_ipid='0'
uci set ua3f.main.l3_rewrite_tcpwin='0'
uci set ua3f.main.l3_rewrite_block_quic='0'
uci set ua3f.main.l3_rewrite_bpf_offload='0'
uci set ua3f.main.desync_reorder='0'
uci set ua3f.main.desync_inject='0'
uci commit ua3f

echo '[3/7] Disabling firewall flow offloading for transparent rewriting...'
uci set firewall.@defaults[0].flow_offloading='0'
uci set firewall.@defaults[0].flow_offloading_hw='0'
uci commit firewall

echo '[4/7] Adding TTL fallback rule...'
touch /etc/firewall.user
if ! grep -q 'AI-campus-test TTL normalize' /etc/firewall.user; then
  cat >> /etc/firewall.user <<'EOF'
# AI-campus-test TTL normalize
iptables -t mangle -C POSTROUTING -j TTL --ttl-set 64 2>/dev/null || iptables -t mangle -A POSTROUTING -j TTL --ttl-set 64
ip6tables -t mangle -C POSTROUTING -j HL --hl-set 64 2>/dev/null || ip6tables -t mangle -A POSTROUTING -j HL --hl-set 64
EOF
fi

echo '[5/7] Disabling 2.4G if present and keeping 5G stable...'
for dev in $(uci show wireless | sed -n "s/^\(wireless\.radio[0-9][0-9]*\)=wifi-device.*/\1/p"); do
  band="$(uci -q get "$dev.band" || true)"
  channel="$(uci -q get "$dev.channel" || true)"
  hwmode="$(uci -q get "$dev.hwmode" || true)"
  if [ "$band" = "2g" ] || [ "$hwmode" = "11g" ]; then
    uci set "${dev}.disabled=1"
  fi
  if [ "$band" = "5g" ] || [ "$hwmode" = "11a" ]; then
    uci set "${dev}.disabled=0"
    uci set "${dev}.channel=36"
    uci set "${dev}.htmode=HE80"
    uci set "${dev}.country=CN"
  fi
done
uci commit wireless

echo '[6/7] Restarting services...'
/etc/init.d/firewall restart
/etc/init.d/ua3f enable
/etc/init.d/ua3f restart
wifi reload

echo '[7/7] Verification output:'
echo '--- ua3f process ---'
ps | grep '[u]a3f' || true
echo '--- ua3f uci ---'
uci show ua3f | grep -E 'enabled|server_mode|rewrite_mode|ua=|l3_rewrite' || true
echo '--- mangle rules ---'
iptables -t mangle -S | grep -E 'TTL|ua3f|TPROXY|NFQUEUE|1080' || true
echo '--- recent ua3f logs ---'
logread -e ua3f | tail -n 30 || true
echo 'DONE: UA3F base bypass config applied.'

#!/bin/sh
set -e

mkdir -p /usr/libexec /etc/hotplug.d/firewall

cat >/usr/libexec/ra81-ua3f-recover <<'EOF'
#!/bin/sh
set +e
[ "$(uci -q get ua3f.enabled.enabled)" = "1" ] || exit 0
/etc/init.d/ua3f stop >/dev/null 2>&1 || true
sleep 1
iptables -w 10 -t mangle -D PREROUTING -p tcp -j UA3F 2>/dev/null || true
iptables -w 10 -t mangle -D OUTPUT -p tcp -j UA3F_OUTPUT 2>/dev/null || true
iptables -w 10 -t mangle -D POSTROUTING -p tcp -j NFQUEUE --queue-num 10301 --queue-bypass 2>/dev/null || true
iptables -w 10 -t mangle -D POSTROUTING -j TTL --ttl-set 64 2>/dev/null || true
ip6tables -w 10 -t mangle -D POSTROUTING -j HL --hl-set 64 2>/dev/null || true
ip6tables -w 10 -t mangle -C POSTROUTING -j HL --hl-set 64 2>/dev/null || ip6tables -w 10 -t mangle -A POSTROUTING -j HL --hl-set 64
for c in UA3F UA3F_OUTPUT; do
    iptables -w 10 -t mangle -F "$c" 2>/dev/null || true
    iptables -w 10 -t mangle -X "$c" 2>/dev/null || true
done
ipset destroy UA3F_SKIP_IPSET 2>/dev/null || true
ipset destroy UA3F_LAN 2>/dev/null || true
/etc/init.d/ua3f start >/dev/null 2>&1 || exit 1
sleep 2
/etc/init.d/ua3f running >/dev/null 2>&1 || exit 1
iptables -t mangle -S | grep -q '^-A POSTROUTING -j TTL --ttl-set 64' || exit 1
iptables -t mangle -S | grep -q 'NFQUEUE --queue-num 10301' || exit 1
iptables -t mangle -S | grep -q 'TPROXY --on-port 1080' || exit 1
exit 0
EOF
chmod 755 /usr/libexec/ra81-ua3f-recover

cat >/etc/hotplug.d/firewall/99-ra81-ua3f-recover <<'EOF'
#!/bin/sh
[ "$(uci -q get ua3f.enabled.enabled)" = "1" ] || exit 0
(
    lock=/tmp/ra81-ua3f-recover.lock
    mkdir "$lock" 2>/dev/null || exit 0
    trap 'rmdir "$lock" 2>/dev/null' EXIT
    sleep 4
    /usr/libexec/ra81-ua3f-recover >/tmp/ra81-ua3f-recover.log 2>&1
) &
exit 0
EOF
chmod 755 /etc/hotplug.d/firewall/99-ra81-ua3f-recover

/usr/libexec/ra81-ua3f-recover
echo "RA81 UA3F recover hook installed."

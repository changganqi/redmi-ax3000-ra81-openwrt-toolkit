#!/bin/sh
set -e

mkdir -p /usr/lib/lua/luci/controller /usr/lib/lua/luci/view/ra81contest
cp /tmp/ra81contest.lua /usr/lib/lua/luci/controller/ra81contest.lua
cp /tmp/ra81contest-control.htm /usr/lib/lua/luci/view/ra81contest/control.htm
[ -f /tmp/ra81-mwan-mode.sh ] && cp /tmp/ra81-mwan-mode.sh /usr/libexec/ra81-mwan-mode
[ -f /usr/libexec/ra81-mwan-mode ] && chmod 755 /usr/libexec/ra81-mwan-mode

grep -qxF '/usr/lib/lua/luci/controller/ra81contest.lua' /etc/sysupgrade.conf 2>/dev/null || echo '/usr/lib/lua/luci/controller/ra81contest.lua' >> /etc/sysupgrade.conf
grep -qxF '/usr/lib/lua/luci/view/ra81contest/control.htm' /etc/sysupgrade.conf 2>/dev/null || echo '/usr/lib/lua/luci/view/ra81contest/control.htm' >> /etc/sysupgrade.conf
grep -qxF '/usr/libexec/ra81-mwan-mode' /etc/sysupgrade.conf 2>/dev/null || echo '/usr/libexec/ra81-mwan-mode' >> /etc/sysupgrade.conf
grep -qxF '/usr/libexec/ra81-ua3f-recover' /etc/sysupgrade.conf 2>/dev/null || echo '/usr/libexec/ra81-ua3f-recover' >> /etc/sysupgrade.conf
grep -qxF '/etc/hotplug.d/firewall/99-ra81-ua3f-recover' /etc/sysupgrade.conf 2>/dev/null || echo '/etc/hotplug.d/firewall/99-ra81-ua3f-recover' >> /etc/sysupgrade.conf

rm -f /tmp/luci-indexcache
rm -f /tmp/luci-modulecache/* 2>/dev/null || true
/etc/init.d/uhttpd reload 2>/dev/null || true

echo "LuCI page installed: 服务 -> 负载均衡"

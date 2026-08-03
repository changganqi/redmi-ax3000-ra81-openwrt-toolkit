# RA81 比赛 UA3F 配置清单

用途：只用于学校授权的隔离测试网。目标是让 RA81 在 OpenWrt 上完成三项基础检测：

- TTL 归一化
- HTTP User-Agent 重写
- 清除 TCP Timestamp，降低时钟偏移检测风险

结论先说：

- 主方案用 UA3F，不用 UA2F。UA3F 同时覆盖 UA、TTL、TCP Timestamp。
- UA2F 只适合作备用，因为 UA2F 主要处理 User-Agent，不完整覆盖 TCP Timestamp。
- Xiaomi mini 的 `mini v10.5 beta.bin` 不能刷到 RA81。它是 `mipsel_24kc` 架构，RA81 是 `arm_cortex-a7_neon-vfpv4`。
- 5G 无线建议 80 MHz，不建议 160 MHz。2.4G 已知很差，比赛时建议禁用。

## 0. 电脑连接方式

明早配置时：

1. 电脑用网线接 RA81 的 LAN 口。
2. 先关闭电脑 WLAN，避免连错网。
3. 浏览器后台地址是 `http://192.168.1.1`。
4. SSH 地址也是 `root@192.168.1.1`。

Windows 命令提示符里连接：

```bat
ssh root@192.168.1.1
```

## 1. 先检查路由器状态

进入 SSH 后粘贴：

```sh
cat /etc/openwrt_release
uname -a
df -h
opkg print-architecture
```

期望：

- 架构里有 `arm_cortex-a7_neon-vfpv4`
- `/overlay` 至少还有 20 MB 左右，UA3F 3.6 安装后约占 15 MB

再检查 UA3F 需要的模块是否已有：

```sh
opkg list-installed | grep -E 'luci-compat|ipset|iptables|iptables-mod-tproxy|iptables-mod-extra|iptables-mod-ipopt|iptables-mod-nfqueue|iptables-mod-conntrack-extra|kmod-nf-conntrack-netlink|kmod-ipt-nfqueue|kmod-ipt-tproxy'
lsmod | grep -E 'nfnetlink_queue|xt_TPROXY|xt_conntrack|xt_ipopt|nf_conntrack_netlink'
iptables -t mangle -L >/dev/null && echo "iptables mangle OK"
```

如果最后能看到 `iptables mangle OK`，说明基础防火墙表可用。

## 2. 复制 UA3F 到路由器

在 Windows 命令提示符执行，不是在 SSH 里面执行：

```bat
scp -O ".\ua3f\ua3f_3.6.0-r1_arm_cortex-a7_neon-vfpv4.ipk" root@192.168.1.1:/tmp/
scp -O ".\ra81-ua3f-setup.sh" root@192.168.1.1:/tmp/
```

注意必须有 `-O`。OpenWrt 默认没有 sftp-server，不加 `-O` 就会报：

```text
ash: /usr/libexec/sftp-server: not found
scp: Connection closed
```

## 3. 安装 UA3F

回到 SSH，执行：

```sh
opkg install /tmp/ua3f_3.6.0-r1_arm_cortex-a7_neon-vfpv4.ipk
```

如果安装成功，继续第 4 步。

如果报依赖缺失，先看缺的是不是这些：

```text
luci-compat ipset iptables-mod-tproxy iptables-mod-extra iptables-mod-ipopt iptables-mod-nfqueue iptables-mod-conntrack-extra kmod-nf-conntrack-netlink
```

如果路由器能联网，优先：

```sh
opkg update
opkg install luci-compat ipset iptables-mod-tproxy iptables-mod-extra iptables-mod-ipopt iptables-mod-nfqueue iptables-mod-conntrack-extra kmod-nf-conntrack-netlink
opkg install /tmp/ua3f_3.6.0-r1_arm_cortex-a7_neon-vfpv4.ipk
```

如果不能联网，先不要硬装官方 kmod。QSDK 内核模块可能版本不匹配，硬装反而会乱。把报错内容发给我，我再按缺失项处理。

如果 3.6.0 因格式问题安装失败，可以先试 3.3.0：

Windows：

```bat
scp -O ".\ua3f\ua3f_3.3.0-r1_arm_cortex-a7_neon-vfpv4.ipk" root@192.168.1.1:/tmp/
```

路由器 SSH：

```sh
opkg install /tmp/ua3f_3.3.0-r1_arm_cortex-a7_neon-vfpv4.ipk
```

## 4. 一键写入比赛配置

安装成功后，在 SSH 执行：

```sh
sh /tmp/ra81-ua3f-setup.sh
```

脚本会做这些事：

- 启用 UA3F
- UA 固定为 Windows Edge/Chrome
- 开启 TTL 改写
- 开启 TCP Timestamp 删除
- 保持 IPID/TCP Window/QUIC/Desync/eBPF 关闭，优先稳定
- 添加防火墙 TTL 兜底规则
- 关闭 2.4G，无线保留 5G 80 MHz
- 关闭 OpenWrt flow offloading，避免 UA3F 被绕过

## 5. 手动配置命令

如果脚本没传上去，也可以直接在 SSH 粘贴：

```sh
uci set ua3f.enabled.enabled='1'
uci set ua3f.main.server_mode='TPROXY'
uci set ua3f.main.bind='0.0.0.0'
uci set ua3f.main.port='1080'
uci set ua3f.main.rewrite_mode='GLOBAL'
uci set ua3f.main.ua='Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.1 Safari/537.36 Edg/141.0.0.1'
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
/etc/init.d/ua3f enable
/etc/init.d/ua3f restart
```

TTL 兜底规则：

```sh
grep -q 'AI-campus-test TTL normalize' /etc/firewall.user 2>/dev/null || cat >> /etc/firewall.user <<'EOF'
# AI-campus-test TTL normalize
iptables -t mangle -C POSTROUTING -j TTL --ttl-set 64 2>/dev/null || iptables -t mangle -A POSTROUTING -j TTL --ttl-set 64
ip6tables -t mangle -C POSTROUTING -j HL --hl-set 64 2>/dev/null || ip6tables -t mangle -A POSTROUTING -j HL --hl-set 64
EOF
/etc/init.d/firewall restart
```

关闭加速，避免透明改写被绕过：

```sh
uci set firewall.@defaults[0].flow_offloading='0'
uci set firewall.@defaults[0].flow_offloading_hw='0'
uci commit firewall
/etc/init.d/firewall restart
```

## 6. 验证

SSH 执行：

```sh
/etc/init.d/ua3f enabled && echo "ua3f autostart OK"
ps | grep '[u]a3f'
logread -e ua3f | tail -n 30
uci show ua3f | grep -E 'enabled|server_mode|rewrite_mode|ua=|l3_rewrite'
iptables -t mangle -S | grep -E 'TTL|ua3f|TPROXY|NFQUEUE|1080'
```

期望：

- `ps` 能看到 `/usr/bin/ua3f`
- `uci show` 里 `l3_rewrite_ttl='1'` 和 `l3_rewrite_tcpts='1'`
- `iptables -t mangle -S` 能看到 TTL 规则，最好也能看到 UA3F/TPROXY 相关规则

用手机或电脑连 RA81 的 5G WiFi 后，打开普通 HTTP UA 检测网站，看到的 UA 应该类似：

```text
Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 ...
```

注意：HTTPS 网站的 UA 不一定能被基础透明代理改，因为 HTTPS 加密。比赛资料点名的是 HTTP User-Agent 检测，所以这里重点验证 HTTP。

## 7. 比赛当天推荐网络配置

宿舍/比赛现场：

1. 学校网线接 RA81 的 WAN 口。
2. 手机连接 RA81 的 5G WiFi。
3. 2.4G 禁用。
4. 5G 设置：
   - 模式：AX 或 AC/AX
   - 信道：36 或 48
   - 频宽：80 MHz
   - 加密：WPA2-PSK 或 WPA2/WPA3 混合

不要用 160 MHz。你已经验证 iPhone 15 搜不到或不稳定，80 MHz 更稳。

## 8. 回退

如果 UA3F 导致断网，SSH 执行：

```sh
/etc/init.d/ua3f stop
/etc/init.d/ua3f disable
uci set ua3f.enabled.enabled='0'
uci commit ua3f
/etc/init.d/firewall restart
reboot
```

如果要删除 TTL 兜底规则：

```sh
sed -i '/AI-campus-test TTL normalize/,$d' /etc/firewall.user
/etc/init.d/firewall restart
```

## 9. 多账号负载均衡后面再做

基础题先保证通过。附加题要先确认学校认证方式：

- PPPoE
- 网页 Portal
- DHCP 认证
- 802.1X

多账号方案一般需要 `mwan3` 或多个 WAN 接口、多个 MAC、多个认证会话。这个会影响最终测速，但不要在基础检测没过之前先折腾。


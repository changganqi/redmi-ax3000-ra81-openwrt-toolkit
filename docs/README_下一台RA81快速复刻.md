# RA81 / Redmi AX3000 快速复刻包

整理时间：2026-06-21

这个目录用于下一台同型号 Redmi AX3000 / RA81 快速刷入 OpenWrt，并复刻本次比赛用的 UA3F 防检测、NTP 劫持、LuCI 主题、mwan3 负载均衡准备环境。

## 目录说明

- `01-固件刷机/openwrt-hzyitc-ra81`：RA81 OpenWrt 固件。
- `01-固件刷机/stock-recovery`：小米官方固件和救砖工具。
- `01-固件刷机/xmir-patcher`：开启 SSH / 刷机工具。
- `02-离线安装包/ua3f`：UA3F ipk。
- `02-离线安装包/ua3f-deps`：UA3F/LuCI 依赖包。
- `02-离线安装包/hzyitc-core-kmods`：TPROXY、NFQUEUE、IPOPT、macvlan 等内核模块包。
- `02-离线安装包/mwan3-load-balance`：mwan3、LuCI mwan3、ip-full、Material 主题等包。
- `02-离线安装包/luci-zh-cn`：LuCI 中文包。
- `03-配置备份`：未上传；每台路由器的 Wi-Fi、密码和网络接口都应单独配置。
- `04-脚本`：复刻和恢复用脚本，其中 `luci-loadbalance` 是“服务 -> 负载均衡”前端按钮页。
- `05-文档说明`：本次配置清单和最终状态。
- `99-本机专属备份勿混刷`：未上传；本机 MTD 原始备份不能用于其他路由器。

## 最快复刻流程

1. 确认新路由器标签是 RA81 / Redmi AX3000，不是 AX3000T、RA82 或其他型号。
2. 按 `01-固件刷机/xmir-patcher` 和教程开启 SSH。
3. 刷入 `01-固件刷机/openwrt-hzyitc-ra81` 里的 RA81 OpenWrt 固件。
4. 登录新 OpenWrt，默认地址通常是：

```sh
ssh root@192.168.1.1
```

5. 把 `02-离线安装包` 里的包传到路由器并安装。Windows 可用：

```powershell
.\04-脚本\install-ra81-offline-packages.ps1 -Router 192.168.1.1 -Password password
```

如果 Windows OpenSSH 不支持自动输密码，就手动执行脚本里列出的 `scp -O` 和 `opkg install` 命令。

6. 按公开脚本和文档手动设置网络、Wi-Fi 与 UA3F；本仓库不提供任何本机配置备份。

7. 重启后补安装 UA3F 防火墙重载恢复钩子：

```sh
sh /tmp/install-ra81-ua3f-recover-hook.sh
```

8. 如果 LuCI 里没有“服务 -> 负载均衡”，补安装前端按钮页：

```sh
sh /tmp/install-ra81-luci-loadbalance-page.sh
```

9. 最终核验：

```sh
/etc/init.d/ua3f running && echo UA3F_RUNNING || echo UA3F_NOT_RUNNING
iptables -t mangle -S | grep -E 'TTL|NFQUEUE|TPROXY|UA3F|1080|10301'
ip6tables -t mangle -S | grep HL
iptables -t nat -S | grep -E '123|DNAT.*192.168.1.1'
/etc/init.d/mwan3 enabled && echo MWAN3_ENABLED || echo MWAN3_DISABLED
ps w | grep -E '[m]wan3|[m]wan3track|[m]wan3rtmon' || echo NO_MWAN3_PROCESS
```

## 比赛交付推荐状态

基础题优先时：

- UA3F 开启。
- TTL/HL 固定 64。
- TCP 时间戳清除开启。
- IPID 修改开启。
- NTP 本地劫持开启。
- `mwan3` 禁用且无进程运行。

## 端口现状和后台管理口

当前比赛配置不是原厂“1 个 WAN + 3 个 LAN”了，而是为了多账号负载均衡提前改成：

- 原 WAN 口：`wan`，作为上联口。
- LAN 1/2 其中两个物理口：已改成 `wan2`、`wan3`，作为额外上联口。
- 剩下一个 LAN 口：保留为管理 LAN 口，可访问 `192.168.1.1`。

所以如果电脑网线插到 WAN 口、`wan2` 或 `wan3` 对应的 LAN 口，不能进入 OpenWrt 后台是正常现象。它们现在是“上联口”，不是“电脑管理口”。当前这台机器实测只有 3 号 LAN 口能作为有线管理口；也可以通过路由器 Wi-Fi 管理。

## mwan3 是否可以常开

技术上可以常开，但基础题交付时不建议常开。

原因是：只有一个账号/一条上联在线时，`mwan3` 不会让速度变成 1/3，它通常会只用可用的那条链路；但常开会增加策略路由、track 监控、热插拔状态目录和防火墙规则复杂度。基础防检测评分看稳定性时，多一层负载均衡就多一个变量。

推荐策略：

- 基础题、单账号认证、交路由器前：`mwan3` 保持禁用。
- 多账号测速、确认每条 WAN 都认证成功后：再启用 `mwan3`。
- 现场需要边调试边联网：电脑插 3 号 LAN 管理口，比赛/上游网线插 WAN 或 `wan2/wan3`。

冲多账号负载均衡测速时，确认基础题已通过并且每条上联都拿到 IP/完成认证后再启用：

LuCI 前端路径：

```text
服务 -> 负载均衡 -> 开启负载均衡
```

多账号认证推荐流程：

1. 把比赛网络同时接到 `wan`、`wan2`、`wan3` 对应的上联口。
2. 手机或电脑连接 RA81 Wi-Fi，或电脑插 3 号 LAN 管理口。
3. 点 `开启负载均衡`。
4. 点 `认证走 wan`，打开认证页，用账号 1 登录。
5. 点 `认证走 wan2`，打开认证页，用账号 2 登录。
6. 点 `认证走 wan3`，打开认证页，用账号 3 登录。
7. 三个账号都认证成功后，点 `恢复均衡`。
8. 再测速。

不推荐“认证一根线就拔掉换下一根”。拔线可能让对应接口 down，DHCP 和认证会话随之失效。

## 单线多账号模式

如果现场只有一根网线、只能插原 WAN 口，也可以尝试单线多账号：

```text
服务 -> 负载均衡 -> 切换单线多账号模式
```

单线模式会把 `wan2`、`wan3` 改成原 WAN 口 `eth0` 下的虚拟 MAC 接口：

- `wan`：`eth0`
- `wan2`：`macwan2`
- `wan3`：`macwan3`

然后仍按“认证出口”流程登录：

1. 原 WAN 口插一根比赛网线。
2. 点 `切换单线多账号模式`。
3. 点 `开启负载均衡`。
4. 点 `认证走 wan`，账号 1 登录。
5. 点 `认证走 wan2`，账号 2 登录。
6. 点 `认证走 wan3`，账号 3 登录。
7. 点 `恢复均衡`。

这个方案取决于上游锐捷/交换机是否允许同一个物理端口出现多个 MAC。如果学校交换机限制单端口单 MAC，单线模式可能只能成功一个账号；这时要改回多网口模式：

```text
服务 -> 负载均衡 -> 恢复多网口模式
```

命令行等价开启操作：

```sh
/etc/init.d/mwan3 enable
/etc/init.d/mwan3 restart
sleep 5
mwan3 status
```

出问题立刻退回稳定态：

```sh
/etc/init.d/mwan3 stop
/etc/init.d/mwan3 disable
rm -rf /var/run/mwan3 /var/run/mwan3track
/usr/libexec/ra81-ua3f-recover
```

## 重要警告

- `99-本机专属备份勿混刷` 里的 MTD 备份包含当前这台机器的校准、bdata、ART 等数据。只用于当前这台恢复，不要刷到另一台 RA81。
- `mini v10.5 beta` 是小米 mini 参考包，不适用于 RA81，不在本复刻包主流程里。
- 如果换成 OpenWrt 23/24 或 Nwrt/Kwrt，不能直接混用这里的 5.4 内核 kmod 包。

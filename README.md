# Redmi AX3000 / RA81 OpenWrt Toolkit

这份仓库整理了 Redmi AX3000（RA81）刷入 OpenWrt、离线安装组件、配置 UA3F，以及按需启用多 WAN 轻量负载均衡所需的资料。

只适用于机身标签为 `RA81` 或 `Redmi AX3000` 的设备。AX3000T、RA82 和其他型号不要照此刷机。

这些脚本只应在你拥有或获准管理的设备和网络中使用；校园网、运营商网络或比赛网络的认证与多账号策略请先确认规则允许。

## 内容

- `01-固件刷机/xmir-patcher`：用于开启 SSH 的 XMiR-Patcher，保留了 Windows 便携 Python 运行环境；生成的备份和本机配置没有上传。
- `02-离线安装包`：RA81 使用的 UA3F、QSDK 内核模块、LuCI、mwan3 及依赖包。
- `04-脚本`：离线安装、UA3F 配置与恢复钩子、多 WAN 页面和模式切换脚本。
- `05-文档说明`、`docs`：刷机顺序、检查命令和故障回退记录。
- `reference/mini-v10.5-beta`：用于阅读和对照的 Xiaomi mini 参考包，不适用于 RA81，不能直接刷入。
- `01-固件刷机/openwrt-hzyitc-ra81`：固件版本、清单和校验信息；实际镜像放在 GitHub Release。

## 流程概览

1. 确认设备型号是 RA81 / Redmi AX3000，并准备好原厂恢复方式。
2. 在 `01-固件刷机/xmir-patcher` 中运行 XMiR-Patcher，按其界面开启 SSH。
3. 从 Releases 下载 RA81 对应的 `squashfs-nand-factory.ubi`，通过 SSH/SCP 传到路由器后刷入。
4. 按 `05-文档说明/RA81_比赛UA3F配置清单.md` 安装离线包，再运行 `04-脚本/ra81-ua3f-setup.sh`。
5. 先验证单 WAN 和基础规则；只有在每个上联接口都已获取 IPv4 后，才按 `docs` 中的说明启用轻量负载均衡。

固件刷写会改写系统分区，操作前先确认型号和恢复路径。不要把本机的 MTD 备份刷到另一台路由器。

## 公开资料中的占位值

仓库文档把原来的 Wi-Fi/SSH 凭据统一写成 `RA81-5G` 和 `password`，它们只是示例；首次登录后请立刻改成自己的值。脚本里的 MAC 地址是本地管理地址示例，使用多 WAN 或 macvlan 前应按现场网络改写，不能照抄成同一组地址。

仓库没有配置备份、整机 MTD 备份、真实 Wi-Fi 密码、真实 SSH 密码或本机 MAC 地址。

## 固件 Release

Release 中的镜像对应 RA81 / Redmi AX3000：

- 原厂 `1.0.33` 固件和 `MIWIFIRepairTool`，用于救砖或回退。
- OpenWrt `initramfs-fit-uImage.itb`，用于临时启动或检查。
- OpenWrt `squashfs-nand-factory.ubi`，用于正式刷入。

下载后请按 Release 中的 SHA-256 校验值核对文件。不要把 mini 参考包的镜像刷到 RA81，它使用的是不同的架构。

## 来源

XMiR-Patcher 来自 [openwrt-xiaomi/xmir-patcher](https://github.com/openwrt-xiaomi/xmir-patcher)。仓库中的参考 README、固件和软件包仍受各自上游项目的许可约束；本仓库没有把第三方文件重新授权为新的许可证。

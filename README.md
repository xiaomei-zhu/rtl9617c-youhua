# RTL9617C 固件云编译（友华 / 天邑）

基于 [crysister/rtl9617c-immortalwrt](https://github.com/crysister/rtl9617c-immortalwrt)（`master` 分支）源码，用 GitHub Actions 云端编译 **ImmortalWrt（Linux 6.18）** 固件。**不存放源码**，每次从上游拉取；靠缓存工具链和 `dl` 加速。

## 支持的机型

| 机型 | Profile | 网口 | 特性 |
|------|---------|------|------|
| 友华 PT1500-H10 | `youhua_pt1500_h10_2p5g` | 2.5G | 带 FXS 电话口 |
| 友华 PT1500-H01 | `youhua_pt1500_h01_2p5g` | 2.5G | 无电话口精简版 |
| 友华 PT1570-H10-CU | `youhua_pt1570_h10_cu_2p5g` | 2.5G | Wi-Fi 6 硬件加速 |
| 友华 PT1570-R10 | `youhua_pt1570_r10_4ge` | 4GE | Wi-Fi 6 硬件加速 |
| 天邑 TYFCA1 | `tianyi_tyfca1_2p5g` | 2.5G | FTTR 从机，Wi-Fi 6；1G GPON/EPON，无电话口 |

> PT1500 两款固件通用（H10 版多编进电话口驱动）；PT1570 两款网口不同，**固件不通用**，请勿刷错。
>
> **PT1500 网口 LED**：上游 `taurus` 没有 `01_leds`，本仓库已按机型固化千兆 LAN2/3/4 与 Internet 灯的 `netdev` 绑定（2.5G 口灯由 PHY 驱动自动点亮，无需配置）；Internet 灯绑定 `pppoe-wan`，PPPoE 拨号成功后亮。
>
> **天邑 TYFCA1 特别注意**：这是 1G PON（GPON/EPON）机型，首次进 LuCI 须把「ONU → 线路与认证」的线路协议从默认 `epon-d10g` 改为 `gpon` 或 `epon`；刷机时 `factory.bin` 为 64 KiB，用 `rtl9617c-factory --model tianyi-tyfca1-2p5g` 从原厂 `mtd4(ubi_device)` 生成。

## 内置插件

- **RTL9617C 专属**：PON/ONU 管理、PE 协处理器看板、智能硬件流控 v2（含 VPN 硬件加速、流量镜像、防火墙）
- **代理界面**：`luci-app-passwall` + `luci-app-openclash` 的 **LuCI 界面已内置**
- **WireGuard VPN**：`luci-proto-wireguard` + `wireguard-tools` + `kmod-wireguard`（菜单「状态 → WireGuard」），官方源标准包，开箱可用
- **rtp2httpd**：`rtp2httpd` + `luci-app-rtp2httpd`（组播 RTP/RTSP 转 HTTP 单播，菜单「服务 → rtp2httpd」，含简体中文包；可用于 IPTV 单播代理）
- **ZMesh 跨品牌 Mesh**：主控来自 [xxxpush/xxmesh](https://github.com/xxxpush/xxmesh)（`zmeshd` + `zmeshd-ir` + `zmesh-ctl` + `luci-app-zmesh`，含简体中文包 `luci-i18n-zmesh-zh-cn`），受控微代理来自 [xxxpush/xxmesh-agent](https://github.com/xxxpush/xxmesh-agent)（`zmesh-agent`）。菜单「网络 → Mesh 组网」。主控默认 `enabled=0`，不会改动现有 Wi-Fi；刷机后在界面勾选「启用 Mesh」才会启动 `zmeshd`；`zmesh-agent` 与本机主控内置双向互斥退让，不会冲突。

> **注意**：为控制体积，PassWall / OpenClash 的**代理核心（xray、sing-box、clash 等）均未编译进固件**。刷机后需在插件里自行下载/上传核心，否则无法科学上网。这样做固件体积能小 20–40 MB。

## 怎么编译

1. 打开本仓库 **Actions** → 左侧选 **Build RTL9617C 固件（友华 / 天邑）**。
2. 点 **Run workflow**：
   - `device`：选 `all` 一次编全部 5 款，或单独选一个机型（如 `tyfca1-2p5g`）；
   - `ignore_cache`：默认 `false`（用缓存加速），想强制全量重编选 `true`；
   - `upload_release`：默认 `true`，产物发到 Release。
3. 跑完后到 **Releases** 下载对应机型的固件，或在本次 Actions 页面底部下载 Artifacts。

**Release 版本规则**：每次编译生成一条**独立 Release**（tag 带时间戳，如 `rtl9617c-youhua-pt1500-h10-20261207-1745`）。最新那条标记为**正式版**（醒目、带 Latest 标记），7 天内的历史版本自动转为**预发布**保留（灰色标记，仍可下载用于回退）；**超过 7 天的旧 Release 及其 tag 自动删除**，Actions 固件工件也只保留 7 天，以控制存储占用。认准没有 "Pre-release" 标签的那条就是最新固件。

**自动编译**：每天北京时间 **02:00**（GitHub cron 按 UTC 计，即 UTC 每天 18:00）自动全量编一次；修改 `configs/`、`scripts/` 或 workflow 也会触发。

## 缓存机制（为什么这样更快）

- **工具链缓存**：`staging_dir/host*` 和 `staging_dir/tool*`，按「源码+分支+commit」做 key，首次编译后存缓存，后续命中直接跳过工具链（省 20–40 分钟）。
- **ccache**：缓存 C/C++ 编译中间产物。
- **dl 缓存**：缓存下载的源码包，避免重复下载。
- **matrix 并行**：5 个机型同时编，总时长接近单个机型。

命中缓存后单次编译约 10–20 分钟，首次全量约 1 小时。

## 目录结构

```
.github/workflows/build.yml   # 主编译流程（matrix 5 机型 + 缓存 + Release）
scripts/diy-part1.sh           # 拉取可选插件源码到 package/custom（passwall / openclash / zmesh / zmesh-agent）
scripts/prepare-config.sh      # 拼接 .config，只保留一个机型 profile
scripts/defconfig.sh           # defconfig 并校验机型唯一
scripts/diy-part2.sh           # 时区/5G WiFi/版本标记定制
scripts/mark-old-prerelease.sh # 旧版标预发布 + 清理超 7 天的 Release 与 tag
configs/common.config          # 通用配置
configs/<profile>.config       # 各机型配置
```

## 刷机提醒

- 第三方固件有变砖风险，刷机前**务必备份原厂 mtd 分区**。
- 可配合 [rtl9617c-uboot](https://github.com/lyq1996/rtl9617c-uboot)（带 Web 恢复页）和 [rtl9617c-factory](https://github.com/lyq1996/rtl9617c-factory)（生成 Factory 镜像）救砖。
- 确认好自己的硬件版本再刷，H10-CU（2.5G）与 R10（4GE）固件不通用；TYFCA1 与 TYFZA1 一字之差但光口制式完全不同，**固件不可混刷**。

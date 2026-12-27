#!/usr/bin/env bash
# Run make defconfig once, then verify target/subtarget/profile selection
# and that proxy plugin cores are NOT selected (user downloads them himself).
set -euo pipefail

SRC="${1:-$(pwd)}"
cd "$SRC"

make defconfig

grep -q '^CONFIG_TARGET_taurus=y' .config || {
  echo "::error::目标平台未选中 CONFIG_TARGET_taurus"; exit 1; }
grep -q '^CONFIG_TARGET_taurus_generic=y' .config || {
  echo "::error::Subtarget 未选中 CONFIG_TARGET_taurus_generic"; exit 1; }

N=$(grep -c '^CONFIG_TARGET_taurus_generic_DEVICE_.*=y' .config || true)
if [ "$N" -ne 1 ]; then
  echo "::error::应只选中 1 个机型，实际 $N 个"
  grep '^CONFIG_TARGET_taurus_generic_DEVICE_' .config || true
  exit 1
fi

echo "配置校验通过: $(grep '^CONFIG_TARGET_taurus_generic_DEVICE_.*=y' .config)"

# ---- 代理核心检查：这些不该被编进固件，体积大头 ----
# luci-app-openclash 只装界面，clash 核心本来就不在固件里
# passwall 的 INCLUDE_* 若被打开会带入 xray/sing-box 等核心，这里强制校验
CORE_SYMS=(
  "PACKAGE_luci-app-passwall_INCLUDE_Xray"
  "PACKAGE_luci-app-passwall_INCLUDE_SingBox"
  "PACKAGE_luci-app-passwall_INCLUDE_Shadowsocks_Rust_Client"
  "PACKAGE_luci-app-passwall_INCLUDE_ShadowsocksR_Libev_Client"
  "PACKAGE_luci-app-passwall_INCLUDE_V2ray_Plugin"
  "PACKAGE_luci-app-passwall_INCLUDE_Simple_Obfs"
  "PACKAGE_luci-app-passwall_INCLUDE_Geoview"
  "PACKAGE_luci-app-passwall_INCLUDE_SmartDNS"
  "PACKAGE_luci-app-passwall_INCLUDE_Haproxy"
)
BAD=""
for s in "${CORE_SYMS[@]}"; do
  if grep -q "^CONFIG_${s}=y" .config; then
    BAD="${BAD} ${s}"
  fi
done
if [ -n "$BAD" ]; then
  echo "::warning::以下 PassWall 核心被意外选中（会增大固件）:${BAD}"
  echo "::warning::如需精简，请确认 configs/common.config 中对应 INCLUDE_*=n"
else
  echo "代理核心校验通过：passwall/openclash 均未编译核心（用户自行下载）"
fi

# 确认 RTL9617C 专用界面插件已在 defconfig 展开后的 .config 中
# 注意：这里检查的是 make defconfig 之后真实生效的 .config，不是我们写入的那几行，
# 因此任何因依赖不满足被 defconfig 踢掉的包都会在这里暴露。
for p in luci-app-rtl9617c-pe luci-app-rtl9617c-pon; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未在最终 .config 中启用（依赖不满足或 feed 未索引）"
done

# FXS 电话口相关包：仅带电话口的机型要求启用。
# 无电话口机型（上游 DEVICE_PACKAGES 不含 RTL9617C_FXS_PACKAGES）：
#   - PT1500-H01：README 标 FXS 为「—」
#   - PT1570-R10：README 标 FXS 为「—」
#   - TYFCA1：FTTR 从机，无 FXS 电话口
# 这些机型硬件没有 FXS/声卡，依赖天然不满足，defconfig 会剔除这些包，
# 属预期行为，不应报成警告。
if grep -qE '^CONFIG_TARGET_taurus_generic_DEVICE_(youhua_pt1500_h01_2p5g|youhua_pt1570_r10_4ge|tianyi_tyfca1_2p5g)=y' .config; then
  echo "无电话口机型（PT1500-H01 / PT1570-R10 / TYFCA1），跳过 FXS 相关包校验"
else
  for p in luci-app-rtl9617c-fxs kmod-rtl9617c-fxs rtl9617c-fxs-tools kmod-sound-core; do
    grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
      echo "::warning::${p} 未在最终 .config 中启用（依赖不满足或 feed 未索引）"
  done
fi

# 简体中文：luci i18n 包是 HIDDEN，必须靠 LUCI_LANG_zh_Hans 拉入
grep -q "^CONFIG_LUCI_LANG_zh_Hans=y" .config || \
  echo "::warning::简体中文语言未启用（缺少 CONFIG_LUCI_LANG_zh_Hans=y）"
grep -q 'luci-i18n-base-zh-cn' .config && \
  echo "简体中文语言包校验通过：base-zh-cn 已在 .config" || \
  echo "::warning::luci-i18n-base-zh-cn 未进入 .config"

# 确认 QoS v2 面板与 DPI 引擎已启用
for p in luci-app-rtl9617c-qos-v2; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未启用（检查 rtl9617c feed 是否索引）"
done
grep -q "^CONFIG_PACKAGE_luci-app-rtl9617c-qos-v2_WITH_DPI=y" .config || \
  echo "::warning::QoS DPI 引擎未启用"

# 确认 WireGuard VPN 已启用（界面 + 命令行工具 + 内核模块）
# 注意：新版 ImmortalWrt luci 已移除 luci-app-wireguard，
# 界面（状态页 + 接口协议）整合在 luci-proto-wireguard 中。
for p in luci-proto-wireguard wireguard-tools kmod-wireguard; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未启用（检查官方 feeds 是否索引）"
done

# 确认 rtp2httpd 与 LuCI 界面已启用（用户明确要求的功能，缺失直接失败）
for p in rtp2httpd luci-app-rtp2httpd; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || {
    echo "::error::${p} 未在最终 .config 中启用（检查上游 feeds 是否锁定 immortalwrt/packages 与 luci）"
    exit 1
  }
done

# 确认两个界面包本身已启用
grep -q '^CONFIG_PACKAGE_luci-app-passwall=y' .config || \
  echo "::warning::luci-app-passwall 界面未启用"
grep -q '^CONFIG_PACKAGE_luci-app-openclash=y' .config || \
  echo "::warning::luci-app-openclash 界面未启用"

# 确认 autocore（概览页 CPU 频率/温度）已启用
grep -q '^CONFIG_PACKAGE_autocore=y' .config || \
  echo "::warning::autocore 未启用（概览页将不显示 CPU 频率/温度）"

# 确认 ZMesh 主控、LuCI 界面与受控代理均已启用
for p in zmeshd-ir zmeshd zmesh-ctl luci-app-zmesh zmesh-agent; do
  grep -q "^CONFIG_PACKAGE_${p}=y" .config || \
    echo "::warning::${p} 未在最终 .config 中启用（检查 diy-part1.sh 拉取或依赖）"
done

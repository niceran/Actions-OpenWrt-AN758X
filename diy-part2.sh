#!/bin/bash
# ================================================================
# diy-part2.sh —— 默认值定制（.config 加载后运行，cwd = ponwrt 根）
#   1) 时区 CST-8 / Asia/Shanghai   2) 5G WiFi：CN / auto / HE160
#   3) 概览页 CPU 行 USR/SYS + 每核   4) 固件版本追加作者与构建时间
#   5) LAN 默认 IP 192.168.100.1 + LuCI 默认主题 Vantage
#   6) PON 身份（ri 卷：SN / board_mac）与 LOID 默认值
# ================================================================

set -euo pipefail

echo "=========================================="
echo "默认值定制：时区 + 5G WiFi + LAN IP + 主题 + PON 身份 (diy-part2.sh)"
echo "=========================================="

# LAN IP 与 LuCI 默认主题（编译期常量，写进 config_generate 与 uci-defaults）
LAN_IP="${LAN_IP:-192.168.100.1}"
DEFAULT_THEME="${DEFAULT_THEME:-/luci-static/vantage}"
HOSTNAME_VALUE="${HOSTNAME_VALUE:-XG-040G-MF}"     # 默认主机名（ponwrt 默认是 ponwrt）

# PON 身份与认证默认值（首启写进 ri 卷与 /etc/config/pon）
# SN 必须是 4 位厂商码 + 8 位十六进制，共 12 位（nokia-ri-v1 / pon-ascii12）
# VSSN = SN 后 8 位十六进制（A03E3C52）：pon-board-identity 在写 pon_sn 时，
#        由 nokia-ri-v1 codec 自动派生到 ri 卷 vssn_offset=88 的镜像副本，
#        无需单独字段；这里仅作日志/核对展示。
PON_SN="${PON_SN:-SKYWA03E3C52}"
PON_VSSN="${PON_VSSN:-A03E3C52}"             # = SN 后 8 位，自动派生，不单独写
PON_MAC="${PON_MAC:-68:1A:A4:22:7D:BC}"     # PON 物理 MAC（ri 卷 board_mac）
PON_LOID="${PON_LOID:-5922090273829453}"
PON_VENDOR_ID="${PON_VENDOR_ID:-SKYW}"       # OMCI/OAM vendor_id（SN 前 4 位）
LAN_MAC="${LAN_MAC:-68:1A:A4:22:66:66}"     # LAN 口固定 MAC（用户指定）

# 5G 无线参数（编译期常量，写进生成的 uci-defaults 脚本）
WIFI_5G_COUNTRY="${WIFI_5G_COUNTRY:-CN}"       # 国家代码（CN = 中国）
WIFI_5G_CHANNEL="${WIFI_5G_CHANNEL:-auto}"     # 信道（auto = 自动选择）
WIFI_5G_HTMODE="${WIFI_5G_HTMODE:-HE160}"      # 160MHz（WiFi6）；回落 HE80
WIFI_5G_FALLBACK="${WIFI_5G_FALLBACK:-HE80}"   # 硬件不支持 160MHz 时的回落值

# 可由 workflow 的 fw_author 输入项覆盖（经 env 注入）；本地单独跑时默认 qwe
FW_AUTHOR="${FW_AUTHOR:-qwe}"
FW_BUILD_TIME="${FW_BUILD_TIME:-}"
FW_DESC_SUFFIX="${FW_DESC_SUFFIX:-}"

echo "配置：5G country=$WIFI_5G_COUNTRY channel=$WIFI_5G_CHANNEL htmode=$WIFI_5G_HTMODE fallback=$WIFI_5G_FALLBACK"
echo "配置：LAN_IP=$LAN_IP  DEFAULT_THEME=$DEFAULT_THEME  HOSTNAME=$HOSTNAME_VALUE"
echo "配置：PON_SN=$PON_SN  VSSN=$PON_VSSN(自动)  PON_MAC=$PON_MAC  VENDOR=$PON_VENDOR_ID  LOID=$PON_LOID  LAN_MAC=$LAN_MAC"
echo "配置：FW_AUTHOR=$FW_AUTHOR"

# 1. 改 config_generate 默认值（首次开机生成的 /etc/config/system）
CFG="package/base-files/files/bin/config_generate"

if [ -f "$CFG" ]; then
  # 兼容 @system[-1]（旧）与 @system[0]（OpenWrt 21+）
  sed -i "s/option timezone.*/option timezone 'CST-8'/" "$CFG"
  sed -i "s/option zonename.*/option zonename 'Asia\/Shanghai'/" "$CFG"
  echo "✅ config_generate 默认时区 -> CST-8 / Asia/Shanghai"
  # 默认主机名 ponwrt -> XG-040G-MF。兼容两种语法：
  #   旧模板 option hostname 'ponwrt'
  #   ponwrt 新模板 set system.@system[-1].hostname='ponwrt'
  sed -i "s/option hostname '[^']*'/option hostname '$HOSTNAME_VALUE'/" "$CFG"
  sed -i "s/\.hostname='[^']*'/.hostname='$HOSTNAME_VALUE'/g" "$CFG"
  echo "✅ config_generate 默认主机名 -> $HOSTNAME_VALUE"
  # 编译期改 config_generate 的 LAN 默认地址（immortalwrt/openwrt 模板里通常是
  # 192.168.1.1，ponwrt 若改过则一并覆盖成目标地址）
  sed -i "s/192\.168\.[0-9]\+\.1/${LAN_IP}/g" "$CFG"
  echo "✅ config_generate 默认 LAN IP -> $LAN_IP"
else
  echo "::warning::未找到 $CFG，跳过默认值修改"
fi

# 2. uci-defaults：保留旧配置升级时也强制刷成中国时区
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99-timezone-cn <<'EOF'
#!/bin/sh
uci -q batch <<'UCI'
set system.@system[0].zonename='Asia/Shanghai'
set system.@system[0].timezone='CST-8'
commit system
UCI
exit 0
EOF
chmod +x files/etc/uci-defaults/99-timezone-cn
echo "✅ uci-defaults 时区脚本已写入"

# 2a. 首启强制刷主机名（board.json 若带 hostname 会覆盖 config_generate 默认值，
#     故运行期再兜底一层；保留配置升级也生效）
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/99b-hostname <<HNAMEOF
#!/bin/sh
uci -q set system.@system[0].hostname='$HOSTNAME_VALUE'
uci -q commit system
exit 0
HNAMEOF
chmod +x files/etc/uci-defaults/99b-hostname
echo "✅ uci-defaults 主机名脚本已写入 ($HOSTNAME_VALUE)"

# 2b. 首启强制刷 LAN IP 与 LuCI 默认主题
#     编译期已改 config_generate，这里再兜底一层：保留配置升级 / 首次开机
#     都能拿到目标地址。默认主题为 Vantage（7Dollar 已移除）。
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/97-default-lan-theme <<UCEOF
#!/bin/sh
# 由 diy-part2.sh 生成：LAN_IP=${LAN_IP}，DEFAULT_THEME=${DEFAULT_THEME}

uci -q get network.lan >/dev/null 2>&1 || uci -q set network.lan=interface
# 先删后设：清掉 config_generate 可能生成的 CIDR (list ipaddr x/24)，避免与
# option ipaddr 并存产生双地址/掩码冲突。
uci -q delete network.lan.ipaddr
uci -q set network.lan.ipaddr='$LAN_IP'
# 必须显式写 netmask：只写 ipaddr 会丢掩码 -> 掩码变 /32 ->
# dnsmasq 无法生成 dhcp-range -> DHCP 失效（实测根因）。
uci -q delete network.lan.netmask
uci -q set network.lan.netmask='255.255.255.0'
uci -q commit network

uci -q get luci.main >/dev/null 2>&1 || uci -q set luci.main=core
uci -q set luci.main.mediaurlbase='$DEFAULT_THEME'
uci -q commit luci

exit 0
UCEOF
chmod +x files/etc/uci-defaults/97-default-lan-theme
echo "✅ uci-defaults LAN IP + 默认主题脚本已写入 ($LAN_IP / $DEFAULT_THEME)"

# 2b-2. LAN MAC 固定为指定值（用户要求：68:1A:A4:22:66:66）
#     只写 network.lan.macaddr，绝不碰 PON 身份（ri 卷 board_mac 由 98-pon-identity 独占）。
#     marker 保证只在首次应用一次：保留配置升级时不覆盖用户后续自改的 LAN MAC。
mkdir -p files/etc/uci-defaults
rm -f files/etc/uci-defaults/97b-lan-mac-random
cat > files/etc/uci-defaults/97b-lan-mac-fixed <<LMEOF
#!/bin/sh
# 由 diy-part2.sh 生成：LAN 口 MAC 固定为 ${LAN_MAC}（首启写入一次）。
MARK=/etc/.lan-mac-fixed-applied
[ -f "\$MARK" ] && exit 0

uci -q get network.lan >/dev/null 2>&1 || uci -q set network.lan=interface
uci -q set network.lan.macaddr='$LAN_MAC'
uci -q commit network
touch "\$MARK"
logger -t lan-mac "fixed LAN MAC set: $LAN_MAC (PON identity untouched)"
exit 0
LMEOF
chmod +x files/etc/uci-defaults/97b-lan-mac-fixed
echo "✅ uci-defaults LAN MAC 固定脚本已写入 ($LAN_MAC，仅 network.lan.macaddr，首启生效)"

# ---------------------------------------------------------
# 2c. PON 身份默认值：ri 卷（SN / MAC）+ UCI（SN / LOID）
#     ri 卷用 pon-board-identity 写 nokia-ri-v1 的 pon_sn / board_mac，
#     工具会同步 VSSN 副本与两条 128B 记录校验和；失败不阻断启动。
#     UCI 侧写 /etc/config/pon 的 xpon.line0 与 omci.line0_omci。
# ---------------------------------------------------------
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/98-pon-identity <<UCEOF
#!/bin/sh
# 由 diy-part2.sh 生成：SN=$PON_SN  VSSN=$PON_VSSN(SN后8位,自动)  MAC=$PON_MAC
#                       VENDOR=$PON_VENDOR_ID  LOID=$PON_LOID

# 1) ri 卷物理身份：仅在本机首次应用，避免保留配置升级时覆盖用户自改身份
if [ ! -f /etc/.pon-identity-defaults-applied ]; then
	IDENT_BIN=""
	for cand in /usr/libexec/pon-board-identity /usr/sbin/pon-board-identity /usr/bin/pon-board-identity; do
		[ -x "\$cand" ] && { IDENT_BIN="\$cand"; break; }
	done
	[ -n "\$IDENT_BIN" ] || IDENT_BIN="\$(command -v pon-board-identity 2>/dev/null)"

	if [ -n "\$IDENT_BIN" ]; then
		# 写 pon_sn 时 codec 自动从 SN 后 8 位派生 VSSN($PON_VSSN)写入镜像副本，
		# 同时重写两条 128B 记录校验和；board_mac 为 PON 口物理 MAC。
		if "\$IDENT_BIN" write ri pon_sn='$PON_SN' board_mac='$PON_MAC' 2>/dev/null; then
			logger -t pon-identity "ri identity set: SN=$PON_SN VSSN=$PON_VSSN(auto) MAC=$PON_MAC"
			touch /etc/.pon-identity-defaults-applied
		else
			logger -t pon-identity "ri write failed; keeping factory identity"
		fi
	else
		logger -t pon-identity "pon-board-identity not found; skip ri write"
	fi
fi

# 2) UCI：SN 与 LOID
#    配置文件是 /etc/config/pon（airoha-ponctl 装 pon.config 到该路径），
#    段名分别是 line0 (xpon) / line0_omci (omci) / line0_oam (oam)。
#    ⚠ 必须写 pon.<段>，不能写 xpon./omci./oam. —— 后者会被当成独立配置文件，
#      commit pon 时丢弃，导致 UCI 里 SN/LOID/vendor 全空（历史遗留 bug 已修）。
uci -q get pon.line0 >/dev/null 2>&1 || uci -q set pon.line0=xpon
uci -q set pon.line0.device='pon0'
uci -q set pon.line0.serial_number='$PON_SN'

uci -q get pon.line0_omci >/dev/null 2>&1 || uci -q set pon.line0_omci=omci
uci -q set pon.line0_omci.loid='$PON_LOID'
# vendor_id：OMCI 厂商码（4 字符），与 SN 前 4 位一致；oam 侧同步一份
uci -q set pon.line0_omci.vendor_id='$PON_VENDOR_ID'
uci -q get pon.line0_oam >/dev/null 2>&1 || uci -q set pon.line0_oam=oam
uci -q set pon.line0_oam.vendor_id='$PON_VENDOR_ID'

uci -q commit pon
exit 0
UCEOF
chmod +x files/etc/uci-defaults/98-pon-identity
echo "✅ uci-defaults PON 身份脚本已写入 (SN=$PON_SN VSSN=$PON_VSSN MAC=$PON_MAC VENDOR=$PON_VENDOR_ID LOID=$PON_LOID)"

# 3. 亚洲时区数据库（LuCI 显示与时区切换需要）
if [ -f .config ]; then
  sed -i '/^CONFIG_PACKAGE_zoneinfo-asia=/d; /^# CONFIG_PACKAGE_zoneinfo-asia is not set/d' .config
  echo "CONFIG_PACKAGE_zoneinfo-asia=y    # 亚洲时区数据库（中国时区需要）" >> .config
  echo "✅ zoneinfo-asia 已加入 .config"

  # libffi：见 diy-part1.sh。python3 的 _ctypes 要 ffi.h / libffi.pc，
  # 打开 target 版让 Build/InstallDev 把头文件装进 staging_dir。
  sed -i '/^CONFIG_PACKAGE_libffi=/d; /^# CONFIG_PACKAGE_libffi is not set/d' .config
  echo "CONFIG_PACKAGE_libffi=y           # python3 _ctypes 需要 ffi.h / libffi.pc" >> .config
  echo "✅ libffi 已加入 .config"
fi

# ---------------------------------------------------------
# 4. 5G WiFi：CN / auto / HE160
# 两层：编译期改 detect 脚本默认值（best effort，路径各版本不同）；
# 运行期用 uci-defaults 首启强制刷（主要手段，保留配置升级也生效）。
# ---------------------------------------------------------

# ---- 4a. 编译期：改 detect 脚本默认值（best effort） ----
DETECT_SCRIPT=""
for cand in \
  "package/kernel/mac80211/files/lib/wifi/mac80211.sh" \
  "package/kernel/mac80211/files/lib/wifi/mac80211.uc" \
  "package/network/services/hostapd/files/lib/wifi/mac80211.sh"; do
  [ -f "$cand" ] && { DETECT_SCRIPT="$cand"; break; }
done

if [ -n "$DETECT_SCRIPT" ]; then
  # 5G（11a / band 5g）的默认信道改成 auto
  sed -i "s/option channel '36'/option channel 'auto'/g" "$DETECT_SCRIPT"
  sed -i "s/option channel='36'/option channel='auto'/g" "$DETECT_SCRIPT"
  echo "✅ detect 脚本默认信道 -> auto ($DETECT_SCRIPT)"
else
  echo "::warning::未找到无线 detect 脚本，跳过编译期默认值修改（由 uci-defaults 兜底）"
fi

# ---- 4b. 运行期：uci-defaults 首启强制刷 ----
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/96-wifi-5g-cn <<UCEOF
#!/bin/sh
# 5G WiFi 默认值：国家码 CN、信道 auto、频宽 160MHz
# 由 diy-part2.sh 生成（编译期常量注入）

COUNTRY='$WIFI_5G_COUNTRY'
CHANNEL='$WIFI_5G_CHANNEL'
HTMODE='$WIFI_5G_HTMODE'
FALLBACK='$WIFI_5G_FALLBACK'

log() { logger -t wifi-5g "\$@"; }

# uci-defaults 可能在 wifi config 之前执行 —— 没生成就先生成
if [ ! -f /etc/config/wireless ]; then
	command -v wifi >/dev/null 2>&1 && wifi config >/dev/null 2>&1
fi
[ -f /etc/config/wireless ] || { log "未找到 /etc/config/wireless，跳过"; exit 0; }

# 检测该 phy 是否支持 160MHz（兼容 "160 MHz" 与 "80+80 MHz" 两种表述）
support_160() {
	local phy="\$1"
	[ -z "\$phy" ] && return 1
	command -v iw >/dev/null 2>&1 || return 1
	iw phy "\$phy" info 2>/dev/null | grep -qE '160 MHz|80\+80 MHz' || return 1
	return 0
}

changed=0
for dev in \$(uci -q show wireless | sed -n 's/^wireless\.\([A-Za-z0-9_-]*\)=wifi-device\$/\1/p'); do
	band="\$(uci -q get wireless.\$dev.band 2>/dev/null)"
	hwmode="\$(uci -q get wireless.\$dev.hwmode 2>/dev/null)"

	# 只处理 5G：新版用 band='5g'，旧版用 hwmode='11a'
	is5g=0
	[ "\$band" = "5g" ] && is5g=1
	[ -z "\$band" ] && [ "\$hwmode" = "11a" ] && is5g=1
	[ "\$is5g" = "0" ] && continue

	# 频宽：确认不支持 160MHz 才回落
	# 取不到 phy 名时不检测（保持 HTMODE）—— 避免无 phy 选项的 radio 被误判回落
	ht="\$HTMODE"
	phy="\$(uci -q get wireless.\$dev.phy 2>/dev/null)"
	if [ -n "\$phy" ] && ! support_160 "\$phy"; then
		ht="\$FALLBACK"
		log "\$dev：未检测到 160MHz 能力，回落为 \$ht"
	fi

	uci -q set wireless.\$dev.country="\$COUNTRY"
	uci -q set wireless.\$dev.country_ie='1'
	uci -q set wireless.\$dev.channel="\$CHANNEL"
	uci -q set wireless.\$dev.htmode="\$ht"

	log "\$dev：country=\$COUNTRY channel=\$CHANNEL htmode=\$ht"
	changed=1
done

if [ "\$changed" = "1" ]; then
	uci -q commit wireless
	# 重载而非重启：避免首启期间无线中断后不可恢复
	command -v wifi >/dev/null 2>&1 && wifi reload >/dev/null 2>&1 || true
	log "已提交 wireless 配置"
else
	log "未找到 5G radio，未做任何修改"
fi

exit 0
UCEOF
chmod +x files/etc/uci-defaults/96-wifi-5g-cn
echo "✅ uci-defaults 5G WiFi 脚本已写入（country=$WIFI_5G_COUNTRY channel=$WIFI_5G_CHANNEL htmode=$WIFI_5G_HTMODE）"

# ---- 4c. 确保 hostapd 支持 160MHz / 11ax ----
# wpad-openssl 是完整版；wpad-basic / hostapd-basic 精简版 160MHz 可能不生效。
if [ -f .config ]; then
  if grep -qE "^CONFIG_PACKAGE_(wpad-basic|hostapd-basic)=y" .config; then
    echo "::warning::检测到精简版 wpad/hostapd-basic，160MHz 可能不支持"
  fi
  # 无线工具：uci-defaults 里的能力检测需要 iw
  if ! grep -q "^CONFIG_PACKAGE_iw=y" .config; then
    sed -i '/^CONFIG_PACKAGE_iw=/d; /^# CONFIG_PACKAGE_iw is not set/d' .config
    echo "CONFIG_PACKAGE_iw=y                       # 无线命令行工具（160MHz 能力检测需要）" >> .config
    echo "✅ iw 已加入 .config"
  fi
fi

# ---------------------------------------------------------
# 5. 概览页「CPU 使用率」行：USR/SYS + 每核明细
# 只把 popen("top -n1") 改指到 files/sbin/cpuusage，前端与 ACL 不动。
# 纯显示层，找不到目标只 warning，不让它把几小时的构建搞挂。
# ---------------------------------------------------------
PATCH_CPUUSAGE="$(dirname "$0")/scripts/patch-luci-cpuusage.sh"
if [ -f "$PATCH_CPUUSAGE" ]; then
  PONWRT_DIR=. bash "$PATCH_CPUUSAGE" || true
else
  echo "::warning::未找到 $PATCH_CPUUSAGE，跳过概览页 CPU 使用率行定制"
fi

[ -z "$FW_BUILD_TIME" ] && FW_BUILD_TIME="$(TZ="${TZ:-Asia/Shanghai}" date '+%Y-%m-%d %H:%M')"

VER_CODE="$(sed -n 's/^CONFIG_VERSION_CODE="\(.*\)"$/\1/p' .config 2>/dev/null || true)"
if [ -n "$VER_CODE" ]; then
  DESC_BODY='%D %V %C'
else
  DESC_BODY='%D %V'
fi
[ -z "$FW_DESC_SUFFIX" ] && FW_DESC_SUFFIX="· ${FW_AUTHOR} · ${FW_BUILD_TIME}"

RELEASE_TPL="package/base-files/files/etc/openwrt_release"
OSREL_TPL="package/base-files/files/usr/lib/os-release"

# 用 perl + 环境变量传文本：作者名带 / | # & 也不会破坏语法（sed 会炸）
FW_DESC_LINE="DISTRIB_DESCRIPTION='${DESC_BODY} ${FW_DESC_SUFFIX}'"
OSREL_LINE="OPENWRT_RELEASE=\"${DESC_BODY} ${FW_DESC_SUFFIX}\""
export FW_DESC_LINE OSREL_LINE

if [ -f "$RELEASE_TPL" ]; then
  # 只替换 DISTRIB_DESCRIPTION 行，不动 DISTRIB_ID / DISTRIB_RELEASE 等其它行
  perl -i -pe 's/^DISTRIB_DESCRIPTION=.*/$ENV{FW_DESC_LINE}/' "$RELEASE_TPL"
  echo "✅ 固件版本模板 -> $FW_DESC_LINE"
else
  echo "::warning::未找到 $RELEASE_TPL，固件版本不会带构建信息"
fi

# os-release 同步（部分工具/LuCI 版本读它；%B 只是 SOURCE_DATE_EPOCH 时间戳，不好看）
if [ -f "$OSREL_TPL" ]; then
  perl -i -pe 's/^OPENWRT_RELEASE=.*/$ENV{OSREL_LINE}/' "$OSREL_TPL"
  echo "✅ os-release 同步 -> $OSREL_LINE"
fi

# 用 -f 不用 -x：git checkout / Windows 打包会丢可执行位。
# || true：本文件是 set -euo pipefail，子脚本返回非 0 会让整轮构建中断，
# 而加密只是可选增强。
[ -f scripts/diy-part2-crypto.sh ] && . ./scripts/diy-part2-crypto.sh || true

echo "🎉 diy-part2.sh 执行完毕 (author=$FW_AUTHOR)"

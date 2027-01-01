#!/usr/bin/env bash
# ============================================================================
# ZWRT + honk 定制构建脚本（仅 ZTE G7615 V1 NoWiFi · ZX279132）
#
# 在 ZWRT 仓库根目录执行：
#   bash g7615v1-honk/build.sh            # 准备：补丁 + honk 包 + feeds + defconfig
#   bash g7615v1-honk/build.sh build      # 编译（需先 prepare）
#   bash g7615v1-honk/build.sh all        # prepare + build
#
# GitHub Actions（.github/workflows/build-g7615v1-honk.yml）调用同一个脚本。
#
# 本版从 nikki 版回退：honk 透明代理（预编译 honk-core v0.1.0-beta.8），
# 不含 nikki/mihomo/prism-mem/tun_v2；并精减上游 FTTR 全光组网三件套。
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CUSTOM="$ROOT/g7615v1-honk"
cd "$ROOT"

DTS="target/linux/zte/files/arch/arm64/boot/dts/zte/zx279132-zte-g7615.dts"
PON_MK="target/linux/zte/image/pon-onus.mk"

log() { printf '\n[g7615v1-honk] %s\n' "$*"; }
die() { printf '\n[g7615v1-honk] 错误: %s\n' "$*" >&2; exit 1; }

prepare() {
	[ -f "target/linux/zte/image/pon-onus.mk" ] || die "请在 ZWRT 仓库根目录执行"
	[ -f "scripts/feeds" ] || die "未找到 scripts/feeds，请在 ZWRT 仓库根目录执行"

	# ------------------------------------------------------------------
	# 1) DTS：G7615 V1 本地 GPON 支持补丁（上游 master 未包含）
	# ------------------------------------------------------------------
	if grep -q 'zte,supported-pon-modes' "$DTS"; then
		log "DTS 已包含 zte,supported-pon-modes，跳过补丁"
	else
		log "应用 DTS 补丁：G7615 V1 增加 GPON 上行模式"
		patch -p1 --forward < "$CUSTOM/patches/0001-zx279132-zte-g7615-gpon-supported-pon-modes.patch"
	fi
	grep -q 'zte,supported-pon-modes = "xgpon", "gpon", "10gepon_asym";' "$DTS" \
		|| die "DTS 补丁未生效"

	grep -q '^define Device/zte_g7615-nowifi' "$PON_MK" \
		|| die "上游已无 zte_g7615-nowifi 设备定义，请检查"

	# ------------------------------------------------------------------
	# 2) 精减 FTTR 全光组网：从 G7615-nowifi 设备定义移除三件套
	#    （kmod-zte-zx279132-fpga / zte-fttrd / luci-app-zte-fttr）
	#    幂等：上游若已改回则由断言兜底。
	# ------------------------------------------------------------------
	log "精减 G7615-nowifi 的 FTTR 三件套（DEVICE_PACKAGES）"
	awk '
	BEGIN { indev=0 }
	/^define Device\/zte_g7615-nowifi$/ { indev=1; print; next }
	indev && /^endef$/ {
		indev=0; print; next
	}
	indev && /^\t(kmod-zte-zx279132-fpga|zte-fttrd|luci-app-zte-fttr)/ { next }
	indev && /^  DEVICE_PACKAGES \+= \\$/ { next }
	{ print }
	' "$PON_MK" > "$PON_MK.tmp" && mv "$PON_MK.tmp" "$PON_MK"

	sec="$(awk '/^define Device\/zte_g7615-nowifi$/,/^endef$/' "$PON_MK")"
	echo "$sec" | grep -qE '^\t(kmod-zte-zx279132-fpga|zte-fttrd|luci-app-zte-fttr)' \
		&& die "FTTR 三件套仍出现在 G7615-nowifi 设备定义中"
	log "G7615-nowifi 已不含 FTTR 三件套"

	# ------------------------------------------------------------------
	# 3) honk 包（预编译 honk-core v0.1.0-beta.8 + 骨架 config.dae，无订阅 token）
	# ------------------------------------------------------------------
	log "安装 honk 包到 package/honk"
	rm -rf "$ROOT/package/honk"
	cp -a "$CUSTOM/honk-pkg" "$ROOT/package/honk"
	grep -q 'Prebuilt honk-core' "$ROOT/package/honk/Makefile" || die "honk 包 Makefile 异常"
	# 骨架安全断言：仓库内不得出现订阅 token
	if grep -rE 'sub\?token=' "$ROOT/package/honk/" > /dev/null 2>&1; then
		die "honk 包内出现订阅 token，禁止入库"
	fi

	# ------------------------------------------------------------------
	# 4) feeds
	# ------------------------------------------------------------------
	log "feeds update"
	./scripts/feeds update -a
	log "feeds install"
	if ! ./scripts/feeds install -a > /tmp/feeds-install.log 2>&1; then
		tail -40 /tmp/feeds-install.log
		die "feeds install -a 失败"
	fi

	# ------------------------------------------------------------------
	# 5) 配置：config.diffconfig -> .config -> make defconfig
	# ------------------------------------------------------------------
	log "生成 .config（config.diffconfig + make defconfig）"
	cp -f "$CUSTOM/config.diffconfig" .config
	if ! make defconfig > /tmp/defconfig.log 2>&1; then
		tail -50 /tmp/defconfig.log
		die "make defconfig 失败"
	fi

	# ------------------------------------------------------------------
	# 6) 断言：防止上游/feeds 变动导致悄悄编错目标或丢包
	# ------------------------------------------------------------------
	check_on() {
		grep -q "^$1=y" .config || die ".config 缺少 $1"
	}
	check_off() {
		if grep -q "^$1=y" .config; then
			die ".config 不应选中 $1"
		fi
	}
	check_on "CONFIG_TARGET_zte"
	check_on "CONFIG_TARGET_zte_zx279132"
	check_on "CONFIG_TARGET_zte_zx279132_DEVICE_zte_g7615-nowifi"
	for sym in \
		CONFIG_PACKAGE_honk \
		CONFIG_PACKAGE_kmod-tun \
		CONFIG_PACKAGE_kmod-inet-diag \
		CONFIG_PACKAGE_kmod-veth \
		CONFIG_PACKAGE_curl \
		CONFIG_KERNEL_DEBUG_INFO_BTF; do
		check_on "$sym"
	done
	# FTTR 全光组网三件套：不编入（精减）
	for sym in \
		CONFIG_PACKAGE_zte-fttrd \
		CONFIG_PACKAGE_luci-app-zte-fttr \
		CONFIG_PACKAGE_kmod-zte-zx279132-fpga; do
		check_off "$sym"
	done
	# 干净回退：不含 nikki / mihomo / Wi-Fi / iptables / WireGuard
	for sym in \
		CONFIG_PACKAGE_nikki \
		CONFIG_PACKAGE_luci-app-nikki \
		CONFIG_PACKAGE_mihomo-meta \
		CONFIG_PACKAGE_yq \
		CONFIG_PACKAGE_wpad-openssl \
		CONFIG_PACKAGE_wpad-basic-mbedtls \
		CONFIG_PACKAGE_kmod-mt7915e \
		CONFIG_PACKAGE_kmod-mt7916-firmware \
		CONFIG_PACKAGE_iptables-zz-legacy \
		CONFIG_PACKAGE_kmod-ipt-core \
		CONFIG_PACKAGE_kmod-wireguard \
		CONFIG_PACKAGE_wireguard-tools; do
		check_off "$sym"
	done
	# 只应选中 G7615 V1 NoWiFi 这一个设备
	[ "$(grep -c '^CONFIG_TARGET_zte_zx279132_DEVICE_.*=y' .config)" = "1" ] \
		|| die "选中了多个 zx279132 设备，应只有 zte_g7615-nowifi"

	# ------------------------------------------------------------------
	# 7) 内置猫点饭主题与 uci-defaults 到 files/（随固件编入 rootfs）
	# ------------------------------------------------------------------
	log "内置猫点饭主题 1.3.6 与 uci-defaults 到 files/"
	mkdir -p "$ROOT/files"
	rm -rf "$ROOT/files/www/luci-static/maofan" "$ROOT/files/usr/share/ucode/luci/template/themes/maofan"
	cp -a "$CUSTOM/maofan-theme/." "$ROOT/files/"
	cp -a "$CUSTOM/files/." "$ROOT/files/"
	chmod 755 \
		"$ROOT/files/etc/uci-defaults/30-luci-theme-maofan" \
		"$ROOT/files/etc/uci-defaults/20-honk-firewall-lan2"

	log "准备完成：target=zte/zx279132 zte_g7615-nowifi（G7615 V1 NoWiFi），honk v0.1.0-beta.8，FTTR 已精减"

	if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
		{
			echo "## ZWRT + honk · G7615 V1 NoWiFi 构建准备"
			echo ""
			echo "- 目标：\`zte/zx279132\` · \`zte_g7615-nowifi\`（仅此一个设备）"
			echo "- 固件版本：\`$(cat version 2>/dev/null || true)\`"
			echo "- DTS：\`zte,supported-pon-modes = \"xgpon\", \"gpon\", \"10gepon_asym\"\` 已写入"
			echo "- 代理核心：honk-core v0.1.0-beta.8（预编译，BTF 内核）；骨架 config.dae 无订阅，刷机后需恢复生产配置"
			echo "- 内核：\`CONFIG_KERNEL_DEBUG_INFO_BTF=y\`（eBPF CO-RE）"
			echo "- FTTR 全光组网：kmod-zte-zx279132-fpga / zte-fttrd / luci-app-zte-fttr 已从设备定义精减"
			echo "- nikki / mihomo / Wi-Fi / iptables / wireguard：均未选中"
			echo "- 内置资源：MaoFan 1.3.6 主题"
		} >> "$GITHUB_STEP_SUMMARY"
	fi
}

build() {
	[ -f ".config" ] || die "缺少 .config，请先执行 bash g7615v1-honk/build.sh"
	log "开始编译（make -j$(nproc)）"
	make -j"$(nproc)" "$@"
	log "编译完成"
}

case "${1:-prepare}" in
	prepare)
		shift || true
		prepare
		;;
	build)
		shift
		build "$@"
		;;
	all)
		shift
		prepare
		build "$@"
		;;
	*)
		echo "用法: bash g7615v1-honk/build.sh [prepare|build|all]" >&2
		exit 2
		;;
esac

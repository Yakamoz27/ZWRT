#!/usr/bin/env bash
# ============================================================================
# ZWRT + Nikki 定制构建脚本（仅 ZTE G7615 V1 NoWiFi · ZX279132）
#
# 在 ZWRT 仓库根目录执行：
#   bash g7615v1-nikki/build.sh            # 准备：补丁 + Nikki 包 + feeds + defconfig
#   bash g7615v1-nikki/build.sh build      # 编译（需先 prepare）
#   bash g7615v1-nikki/build.sh all        # prepare + build
#
# GitHub Actions（.github/workflows/build-g7615v1-nikki.yml）调用同一个脚本。
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CUSTOM="$ROOT/g7615v1-nikki"
cd "$ROOT"

NIKKI_REPO_ARCHIVE="https://github.com/nikkinikki-org/OpenWrt-nikki/archive"
# 2026-12-12：nikki 2026.12.12 / luci-app-nikki 1.27.0（与本地验证过的包内容完全一致）
NIKKI_COMMIT="2f47af550bc2562f103b4966f494e456b0e0b931"
DTS="target/linux/zte/files/arch/arm64/boot/dts/zte/zx279132-zte-g7615.dts"

log() { printf '\n[g7615v1-nikki] %s\n' "$*"; }
die() { printf '\n[g7615v1-nikki] 错误: %s\n' "$*" >&2; exit 1; }

prepare() {
	[ -f "target/linux/zte/image/pon-onus.mk" ] || die "请在 ZWRT 仓库根目录执行"
	[ -f "scripts/feeds" ] || die "未找到 scripts/feeds，请在 ZWRT 仓库根目录执行"

	# ------------------------------------------------------------------
	# 1) DTS：G7615 V1 本地 GPON 支持补丁（上游 master 未包含）
	#    已存在则跳过，上游若以后自带则无需再处理。
	# ------------------------------------------------------------------
	if grep -q 'zte,supported-pon-modes' "$DTS"; then
		log "DTS 已包含 zte,supported-pon-modes，跳过补丁"
	else
		log "应用 DTS 补丁：G7615 V1 增加 GPON 上行模式"
		patch -p1 --forward < "$CUSTOM/patches/0001-zx279132-zte-g7615-gpon-supported-pon-modes.patch"
	fi
	grep -q 'zte,supported-pon-modes = "xgpon", "gpon", "10gepon_asym";' "$DTS" \
		|| die "DTS 补丁未生效"

	grep -q '^define Device/zte_g7615-nowifi' target/linux/zte/image/pon-onus.mk \
		|| die "上游已无 zte_g7615-nowifi 设备定义，请检查"

	# ------------------------------------------------------------------
	# 1.5) 精减 FTTR 全光组网：从 G7615-nowifi 设备定义移除三件套
	#      （kmod-zte-zx279132-fpga / zte-fttrd / luci-app-zte-fttr）
	#      本机无 FTTR 硬件；幂等剥离 + 断言，上游若改回去会被拦住
	# ------------------------------------------------------------------
	local PON_MK="target/linux/zte/image/pon-onus.mk"
	log "精减 G7615-nowifi 的 FTTR 三件套（DEVICE_PACKAGES）"
	awk '
	BEGIN { indev=0 }
	/^define Device\/zte_g7615-nowifi$/ { indev=1; print; next }
	indev && /^endef$/ {
		indev=0; print; next
	}
	indev && /^\t(kmod-zte-zx279132-fpga|zte-fttrd|luci-app-zte-fttr)/ { next }
	indev && /^  DEVICE_PACKAGES \+\\$/ { next }
	{ print }
	' "$PON_MK" > "$PON_MK.tmp" && mv "$PON_MK.tmp" "$PON_MK"
	sec="$(awk '/^define Device\/zte_g7615-nowifi$/,/^endef$/' "$PON_MK")"
	echo "$sec" | grep -qE '^\t(kmod-zte-zx279132-fpga|zte-fttrd|luci-app-zte-fttr)' \
		&& die "FTTR 三件套仍出现在 G7615-nowifi 设备定义中"

	# ------------------------------------------------------------------
	# 2) Nikki 包（固定上游 commit；mihomo-meta 用预编译 Makefile 覆盖）
	# ------------------------------------------------------------------
	NIKKI_DIR="$ROOT/package/nikki-packages"
	if [ -d "$NIKKI_DIR/nikki" ] && [ -d "$NIKKI_DIR/luci-app-nikki" ] \
		&& [ -f "$NIKKI_DIR/.nikki-commit" ] \
		&& [ "$(cat "$NIKKI_DIR/.nikki-commit")" = "$NIKKI_COMMIT" ]; then
		log "Nikki 包已是固定提交 ${NIKKI_COMMIT}，跳过下载"
	else
		log "下载 Nikki 包 @ ${NIKKI_COMMIT:0:12}"
		tmp="$(mktemp -d)"
		curl -fsSL --retry 3 --retry-delay 2 \
			-o "$tmp/nikki.tar.gz" "${NIKKI_REPO_ARCHIVE}/${NIKKI_COMMIT}.tar.gz"
		tar -xzf "$tmp/nikki.tar.gz" -C "$tmp"
		src="$tmp/OpenWrt-nikki-${NIKKI_COMMIT}"
		[ -d "$src/nikki" ] || die "解压后未找到 nikki 目录"
		rm -rf "$NIKKI_DIR"
		mkdir -p "$NIKKI_DIR"
		cp -a "$src/nikki" "$src/luci-app-nikki" "$src/mihomo-meta" "$NIKKI_DIR/"
		echo "$NIKKI_COMMIT" > "$NIKKI_DIR/.nikki-commit"
		rm -rf "$tmp"
	fi
	cp -f "$CUSTOM/packages/mihomo-meta/Makefile" "$NIKKI_DIR/mihomo-meta/Makefile"
	grep -q 'mihomo-linux-arm64-v\$(PKG_VERSION).gz' "$NIKKI_DIR/mihomo-meta/Makefile" \
		|| die "mihomo-meta 预编译 Makefile 未生效"

	# ------------------------------------------------------------------
	# 3) feeds；yq 在 feeds 内，feeds update 之后覆盖为预编译 Makefile
	# ------------------------------------------------------------------
	log "feeds update"
	./scripts/feeds update -a
	log "feeds install"
	if ! ./scripts/feeds install -a > /tmp/feeds-install.log 2>&1; then
		tail -40 /tmp/feeds-install.log
		die "feeds install -a 失败"
	fi
	YQ_MK="$ROOT/feeds/packages/utils/yq/Makefile"
	[ -f "$YQ_MK" ] || die "未找到 feeds/packages/utils/yq/Makefile"
	cp -f "$CUSTOM/packages/yq/Makefile" "$YQ_MK"
	grep -q 'PKG_SOURCE:=yq_linux_arm64' "$YQ_MK" || die "yq 预编译 Makefile 未生效"

	# ------------------------------------------------------------------
	# 4) 配置：config.diffconfig -> .config -> make defconfig
	# ------------------------------------------------------------------
	log "生成 .config（config.diffconfig + make defconfig）"
	cp -f "$CUSTOM/config.diffconfig" .config
	if ! make defconfig > /tmp/defconfig.log 2>&1; then
		tail -50 /tmp/defconfig.log
		die "make defconfig 失败"
	fi

	# ------------------------------------------------------------------
	# 5) 断言：防止上游/feeds 变动导致悄悄编错目标或丢包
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
		CONFIG_PACKAGE_nikki \
		CONFIG_PACKAGE_luci-app-nikki \
		CONFIG_PACKAGE_luci-i18n-nikki-zh-cn \
		CONFIG_PACKAGE_mihomo-meta \
		CONFIG_PACKAGE_yq \
		CONFIG_PACKAGE_curl \
		CONFIG_PACKAGE_kmod-nft-tproxy \
		CONFIG_PACKAGE_kmod-nft-socket \
		CONFIG_PACKAGE_kmod-nf-tproxy \
		CONFIG_PACKAGE_kmod-nf-socket \
		CONFIG_PACKAGE_kmod-dummy \
		CONFIG_PACKAGE_kmod-tun \
		CONFIG_PACKAGE_kmod-inet-diag; do
		check_on "$sym"
	done
	# 干净替换：不含 honk / Wi-Fi / iptables / WireGuard
	for sym in \
		CONFIG_PACKAGE_honk \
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
	# 6) 内置运行资源到 files/（随固件编入 rootfs）
	#    - MaoFan 猫点饭主题 1.3.6（纯静态资源）
	#    - MaoFan 主页：luci-app-maofan 1.3.6（前端）+ maofan-data（采集器）
	#    - prism-mem（上游 luci-app-prism/src/prism-mem.c 交叉编译的 aarch64 musl 静态二进制）
	#    - nikki-tun-v2（NPU tun_v2 启停脚本，START=99 STOP=9）
	#    - oaf.db（ZTE 智能 SQM 外部应用识别规则库 ZOAF v2）
	# ------------------------------------------------------------------
	log "内置猫点饭主题/主页、prism-mem、nikki-tun-v2、订阅守护、hosts 同步与 oaf.db 到 files/"
	mkdir -p "$ROOT/files/usr/libexec/prism" "$ROOT/files/usr/bin" "$ROOT/files/etc/init.d" "$ROOT/files/etc/sqm-npu" "$ROOT/files/etc/uci-defaults"
	cp -a "$CUSTOM/maofan-theme/." "$ROOT/files/"
	cp -a "$CUSTOM/maofan-app/." "$ROOT/files/"
	cp -f "$CUSTOM/prism-mem/prism-mem" "$ROOT/files/usr/libexec/prism/prism-mem"
	cp -f "$CUSTOM/post-install/nikki-tun-v2" "$ROOT/files/etc/init.d/nikki-tun-v2"
	cp -f "$CUSTOM/post-install/nikki-provider-guard.sh" "$ROOT/files/usr/bin/nikki-provider-guard.sh"
	cp -f "$CUSTOM/post-install/nikki-hosts-sync.sh" "$ROOT/files/usr/bin/nikki-hosts-sync.sh"
	cp -f "$CUSTOM/oaf-db/oaf.db" "$ROOT/files/etc/sqm-npu/oaf.db"
	# 首次启动把订阅守护加入 root cron（/etc/crontabs 会被 sysupgrade 保留，脚本本身随固件提供）
	cat > "$ROOT/files/etc/uci-defaults/61-nikki-provider-guard" <<'GUARD_EOF'
#!/bin/sh
grep -q "nikki-provider-guard.sh" /etc/crontabs/root 2>/dev/null || \
	echo "*/2 * * * * /usr/bin/nikki-provider-guard.sh" >> /etc/crontabs/root
/etc/init.d/cron restart >/dev/null 2>&1 || true
exit 0
GUARD_EOF
	# 首次启动把家用域名 hosts 同步加入 root cron（dns_ipv6=0 下纯 IPv6 域名在 LAN 侧才能解析）
	cat > "$ROOT/files/etc/uci-defaults/62-nikki-hosts-sync" <<'HOSTS_EOF'
#!/bin/sh
grep -q "nikki-hosts-sync.sh" /etc/crontabs/root 2>/dev/null || \
	echo "*/2 * * * * /usr/bin/nikki-hosts-sync.sh" >> /etc/crontabs/root
/etc/init.d/cron restart >/dev/null 2>&1 || true
exit 0
HOSTS_EOF
	chmod 755 \
		"$ROOT/files/usr/libexec/prism/prism-mem" \
		"$ROOT/files/usr/bin/nikki-provider-guard.sh" \
		"$ROOT/files/usr/bin/nikki-hosts-sync.sh" \
		"$ROOT/files/etc/init.d/nikki-tun-v2" \
		"$ROOT/files/etc/init.d/maofan-collector" \
		"$ROOT/files/usr/libexec/maofan-run" \
		"$ROOT/files/usr/libexec/maofan-upgrade.sh" \
		"$ROOT/files/usr/libexec/rpcd/maofan" \
		"$ROOT/files/etc/uci-defaults/30-luci-theme-maofan" \
		"$ROOT/files/etc/uci-defaults/60-maofan-collector" \
		"$ROOT/files/etc/uci-defaults/61-nikki-provider-guard" \
		"$ROOT/files/etc/uci-defaults/62-nikki-hosts-sync"
	chmod 644 "$ROOT/files/etc/sqm-npu/oaf.db"

	log "准备完成：target=zte/zx279132 zte_g7615-nowifi（G7615 V1 NoWiFi），Nikki @ ${NIKKI_COMMIT:0:12}"

	if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
		{
			echo "## ZWRT + Nikki · G7615 V1 NoWiFi 构建准备"
			echo ""
			echo "- 目标：\`zte/zx279132\` · \`zte_g7615-nowifi\`（仅此一个设备）"
			echo "- 固件版本：\`$(cat version 2>/dev/null || true)\` / \`$(git rev-parse --short HEAD 2>/dev/null || true)\`"
			echo "- DTS：\`zte,supported-pon-modes = \"xgpon\", \"gpon\", \"10gepon_asym\"\` 已写入"
			echo "- Nikki 包：nikkinikki-org/OpenWrt-nikki @ \`${NIKKI_COMMIT}\`（nikki 2026.12.12 / luci-app-nikki 1.27.0）"
			echo "- mihomo-meta：官方预编译 linux-arm64 v1.19.35；yq：官方预编译 linux-arm64 v4.54.1"
			echo "- 关键包："
			echo '```'
			grep -E '^CONFIG_PACKAGE_(nikki|luci-app-nikki|luci-i18n-nikki-zh-cn|mihomo-meta|yq|curl|kmod-nft-tproxy|kmod-nft-socket|kmod-nft-socket|kmod-dummy|kmod-tun|kmod-inet-diag)=' .config || true
			echo '```'
			echo "- honk / wpad / mt7915 / mt7916 / iptables / wireguard：均未选中"
			echo "- 内置资源：MaoFan 1.3.6 主题 + 主页（luci-app-maofan/maofan-data 采集器）、prism-mem（aarch64 musl 静态）、nikki-tun-v2（T1 IPv4 tun_v2）、oaf.db（SQM 应用识别规则库 ZOAF v2）"
		} >> "$GITHUB_STEP_SUMMARY"
	fi
}

build() {
	[ -f ".config" ] || die "缺少 .config，请先执行 bash g7615v1-nikki/build.sh"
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
		echo "用法: bash g7615v1-nikki/build.sh [prepare|build|all]" >&2
		exit 2
		;;
esac

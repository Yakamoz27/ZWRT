#!/bin/sh
# ============================================================================
# ZWRT (G7615 V1) 刷入 ZWRT master + nowifi + Nikki 固件后的最终配置脚本
# 对应 2027-01-01 最终版：Nikki tun 模式 + NPU tun_v2（T1 IPv4）+ DNS 方案一
#   + 绕过中国大陆 IPv4/v6 + OES lan2 防火墙 + MaoFan 猫点饭主题
#
# 用法（在光猫上以 root 执行）：
#   sh apply-nikki-uci.sh /tmp/nikki-profile.yaml
# 作用：
#   1) 备份 /etc/config/{nikki,dhcp,firewall,luci}
#   2) 安装 Nikki profile（含机场订阅，不入库）
#   3) 写入 Nikki tun 模式 / DNS 方案一 / bypass CN 的 UCI
#   4) 关闭 dnsmasq dns_redirect（去掉 table inet dnsmasq 全接口劫持）
#   5) 确保防火墙 lan zone 包含 lan2（br-oes / OES）
#   6) 启用 MaoFan 主题，启动 nikki-tun-v2 下发 NPU tun_v2 硬件表
# 注意：mixin.uc 会用 UCI 覆盖 profile 的部分 dns 字段；dns_nameserver /
#       dns_nameserver_policy / fake_ip_filter 保持 0，使 profile 生效。
# ============================================================================
set -e

PROFILE_SRC="${1:-/tmp/nikki-profile.yaml}"
PROFILE_NAME="nikki-profile.yaml"
TS="$(date +%Y%m%d-%H%M%S)"

if [ ! -f "$PROFILE_SRC" ]; then
	echo "找不到 profile 文件：$PROFILE_SRC" >&2
	exit 1
fi

# 1. 备份
for f in nikki dhcp firewall luci; do
	cp -a "/etc/config/$f" "/etc/config/${f}.bak-pre-apply-${TS}"
done
echo "[ok] 已备份 /etc/config/{nikki,dhcp,firewall,luci} (后缀 .bak-pre-apply-${TS})"

# 2. 安装 profile
mkdir -p /etc/nikki/profiles
cp -f "$PROFILE_SRC" "/etc/nikki/profiles/${PROFILE_NAME}"
# 2.1 为每个订阅 provider 增加磁盘缓存 path：启动时先加载上次成功的订阅（重启不再空节点）
if ! grep -q "providers/proxy/H27.yaml" "/etc/nikki/profiles/${PROFILE_NAME}"; then
	sed -i "s|H27: {<<: \*BaseProvider, url:|H27: {\<\<: *BaseProvider, path: './providers/proxy/H27.yaml', url:|" \
		"/etc/nikki/profiles/${PROFILE_NAME}"
	sed -i "s|July: {<<: \*BaseProvider, url:|July: {\<\<: *BaseProvider, path: './providers/proxy/July.yaml', url:|" \
		"/etc/nikki/profiles/${PROFILE_NAME}"
	echo "[ok] profile 已为 H27/July 添加 provider 磁盘缓存 path"
fi
echo "[ok] profile 已安装到 /etc/nikki/profiles/${PROFILE_NAME}"

# 3. UCI 配置（tun 模式 + DNS 方案一 + bypass CN）
uci -q batch <<EOF
set nikki.config.enabled='1'
set nikki.config.profile='file:${PROFILE_NAME}'

# 核心：tun 模式（TCP+UDP），由 mihomo 创建 tun nikki，ip rule 1025 fwmark 0x81 lookup 81
set nikki.mixin.tun_enabled='1'
set nikki.mixin.tun_device='nikki'
set nikki.mixin.tun_stack='mixed'
set nikki.mixin.tun_dns_hijack='0'
set nikki.mixin.dns_enabled='1'
set nikki.mixin.dns_listen='[::]:1053'
# dns_ipv6=0：不向下游返回 fake-ip6（fc00::/18 会命中 reserved_ip6 被误判为内网直连），
# 同时避免无 IPv6 通路时解析/拉订阅超时
set nikki.mixin.dns_ipv6='0'
set nikki.mixin.dns_mode='fake-ip'
set nikki.mixin.fake_ip_range='198.18.0.1/16'
set nikki.mixin.match_process='off'
# 以下三个开关保持 0：让 profile 的 nameserver / nameserver-policy / fake-ip-filter 生效
set nikki.mixin.dns_nameserver='0'
set nikki.mixin.dns_nameserver_policy='0'
set nikki.mixin.fake_ip_filter='0'

# 透明代理范围：只接 br-lan（lan），不接 lan2/br-oes，OES 完全独立
set nikki.proxy.tcp_mode='tun'
set nikki.proxy.udp_mode='tun'
set nikki.proxy.router_proxy='0'
set nikki.proxy.lan_proxy='1'
set nikki.proxy.ipv4_proxy='1'
set nikki.proxy.ipv6_proxy='1'
set nikki.proxy.ipv4_dns_hijack='1'
set nikki.proxy.ipv6_dns_hijack='1'
set nikki.proxy.bypass_china_mainland_ip='1'
set nikki.proxy.bypass_china_mainland_ip6='1'

# 4. 关闭 dnsmasq 劫持表（table inet dnsmasq）；br-lan 的 53 由 Nikki 接管，OES/光猫自身直连 dnsmasq
set dhcp.@dnsmasq[0].dns_redirect='0'

# 5. MaoFan 猫点饭主题（固件已内置静态文件，此处仅激活）
set luci.themes.Maofan='/luci-static/maofan'
set luci.main.mediaurlbase='/luci-static/maofan'
EOF

uci -q delete nikki.proxy.lan_inbound_interface
uci add_list nikki.proxy.lan_inbound_interface='lan'
uci commit nikki
uci commit dhcp
uci commit luci
echo "[ok] Nikki / dnsmasq / LuCI UCI 已写入并提交"

# 6. 确保防火墙 lan zone 包含 lan2（br-oes），否则 OES 的 DHCP DISCOVER 会被 fw4 input 丢弃
LAN_ZONE="$(uci show firewall | sed -n "s/^firewall\.\(@zone\[[0-9]*\]\)\.name='lan'$/\1/p" | head -1)"
CHANGED_FW=0
if [ -n "$LAN_ZONE" ]; then
	if ! uci -q get "firewall.${LAN_ZONE}.network" | tr ' ' '\n' | grep -qx 'lan2'; then
		uci add_list "firewall.${LAN_ZONE}.network=lan2"
		uci commit firewall
		CHANGED_FW=1
		echo "[ok] 防火墙 ${LAN_ZONE} 已加入 lan2"
	fi
else
	echo "[warn] 未找到名为 lan 的 firewall zone，请手动检查 lan2/br-oes" >&2
fi

# 6.1 订阅守护：开机时若订阅拉取失败（PPPoE 未就绪导致超时），provider 为空且 8 小时内不重试；
#     每 2 分钟检查一次，发现空 provider 立即 PUT 刷新。
GUARD_SRC="$(dirname "$0")/nikki-provider-guard.sh"
if [ -f "$GUARD_SRC" ]; then
	cp -f "$GUARD_SRC" /usr/bin/nikki-provider-guard.sh
	chmod +x /usr/bin/nikki-provider-guard.sh
	if ! grep -q "nikki-provider-guard.sh" /etc/crontabs/root 2>/dev/null; then
		echo "*/2 * * * * /usr/bin/nikki-provider-guard.sh" >> /etc/crontabs/root
	fi
	/etc/init.d/cron restart >/dev/null 2>&1 || true
	echo "[ok] 订阅守护脚本已安装并加入 cron（每 2 分钟）"
else
	echo "[warn] 未找到 $GUARD_SRC，跳过订阅守护安装" >&2
fi

# 6.2 家用 IPv6 hosts 同步：dns_ipv6=0 时 mihomo 对所有 AAAA 一律返回空（fake-ip-filter
#     内的域名也一样），宽带无公网 IPv4，只有 AAAA 记录的自建域名（*.19961206.xyz）
#     在 LAN 侧解析不到 → hosts 里给出真实 AAAA，前缀变化时自动跟随更新并重启 nikki。
HOSTS_SYNC_SRC="$(dirname "$0")/nikki-hosts-sync.sh"
if [ -f "$HOSTS_SYNC_SRC" ]; then
	cp -f "$HOSTS_SYNC_SRC" /usr/bin/nikki-hosts-sync.sh
	chmod +x /usr/bin/nikki-hosts-sync.sh
	if ! grep -q "nikki-hosts-sync.sh" /etc/crontabs/root 2>/dev/null; then
		echo "*/2 * * * * /usr/bin/nikki-hosts-sync.sh" >> /etc/crontabs/root
	fi
	/etc/init.d/cron restart >/dev/null 2>&1 || true
	echo "[ok] hosts 同步脚本已安装并加入 cron（每 2 分钟）"
else
	echo "[warn] 未找到 $HOSTS_SYNC_SRC，跳过 hosts 同步安装" >&2
fi

# 7. 生效
rm -f /tmp/luci-indexcache.* /tmp/luci-modulecache/*
/etc/init.d/dnsmasq restart
if [ "$CHANGED_FW" = "1" ]; then
	/etc/init.d/firewall restart
fi
/etc/init.d/rpcd reload >/dev/null 2>&1 || true
/etc/init.d/nikki restart
sleep 8
if [ -x /etc/init.d/nikki-tun-v2 ]; then
	/etc/init.d/nikki-tun-v2 enable
	/etc/init.d/nikki-tun-v2 restart
fi
# 若 profile 还没有家用域名 hosts 映射，这里补上（变化时会自行重启 nikki）
[ -x /usr/bin/nikki-hosts-sync.sh ] && /usr/bin/nikki-hosts-sync.sh

echo "[ok] 完成。验收："
echo "  uci get nikki.proxy.tcp_mode; uci get nikki.mixin.tun_enabled"
echo "  grep '^tun_v2:' /sys/kernel/debug/nnp/status"
echo "  /usr/libexec/prism/prism-mem tun-stat"
echo "  ubus call luci.client-traffic summary"
echo "  nslookup doubleclick.net 192.168.1.1   # 期望 0.0.0.0"
echo "  nslookup google.com 192.168.1.1        # 期望 198.18.x.x"

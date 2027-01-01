#!/bin/sh
# ============================================================================
# ZWRT (G7615 V1) 刷入 ZWRT master + nowifi + Nikki 固件后的配置脚本
# 用法（在光猫上以 root 执行）：
#   sh apply-nikki-uci.sh /tmp/nikki-profile.yaml
# 作用：
#   1) 备份 /etc/config/nikki、/etc/config/dhcp
#   2) 安装 Nikki profile 到 /etc/nikki/profiles/nikki-profile.yaml
#   3) 写入 UCI nikki 配置：tproxy 模式、只代理 br-lan、DNS 方案一（LAN DNS -> mihomo:1053）
#   4) 关闭 dnsmasq 的 dns_redirect（去掉 table inet dnsmasq 的全接口 UDP/53 劫持，避免与 Nikki 叠加）
# 注意：Nikki 的 mixin.uc 会用 UCI 覆盖 profile 的部分 dns 字段；下面把需要与 profile 保持一致的
#       UCI 值显式写出，并把会覆盖 profile 的开关（dns_nameserver / dns_nameserver_policy /
#       fake_ip_filter）保持为 0，使 profile 里的 nameserver / nameserver-policy / fake-ip-filter 生效。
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
cp -a /etc/config/nikki "/etc/config/nikki.bak-pre-apply-${TS}"
cp -a /etc/config/dhcp "/etc/config/dhcp.bak-pre-apply-${TS}"
echo "[ok] 已备份 /etc/config/nikki、/etc/config/dhcp (后缀 .bak-pre-apply-${TS})"

# 2. 安装 profile
mkdir -p /etc/nikki/profiles
cp -f "$PROFILE_SRC" "/etc/nikki/profiles/${PROFILE_NAME}"
echo "[ok] profile 已安装到 /etc/nikki/profiles/${PROFILE_NAME}"

# 3. UCI 配置
uci -q batch <<EOF
set nikki.config.enabled='1'
set nikki.config.profile='file:${PROFILE_NAME}'

# 核心：tproxy（TCP+UDP），不用 TUN
set nikki.mixin.tun_enabled='0'
set nikki.mixin.tproxy_port='7892'
set nikki.mixin.dns_enabled='1'
set nikki.mixin.dns_listen='[::]:1053'
set nikki.mixin.dns_ipv6='1'
set nikki.mixin.dns_mode='fake-ip'
set nikki.mixin.fake_ip_range='198.18.0.1/16'
set nikki.mixin.match_process='off'
# 以下三个开关保持 0：让 profile 的 nameserver / nameserver-policy / fake-ip-filter 生效
set nikki.mixin.dns_nameserver='0'
set nikki.mixin.dns_nameserver_policy='0'
set nikki.mixin.fake_ip_filter='0'

# 透明代理范围：只接 br-lan（lan），不接 lan2/br-oes，OES 完全独立
set nikki.proxy.tcp_mode='tproxy'
set nikki.proxy.udp_mode='tproxy'
set nikki.proxy.router_proxy='0'
set nikki.proxy.lan_proxy='1'
set nikki.proxy.ipv4_proxy='1'
set nikki.proxy.ipv6_proxy='1'
set nikki.proxy.ipv4_dns_hijack='1'
set nikki.proxy.ipv6_dns_hijack='1'
set nikki.proxy.bypass_china_mainland_ip='0'
set nikki.proxy.bypass_china_mainland_ip6='0'

# 4. 关闭 dnsmasq 劫持表（table inet dnsmasq）；br-lan 的 53 由 Nikki 接管，OES/光猫自身直连 dnsmasq
set dhcp.@dnsmasq[0].dns_redirect='0'
EOF

uci -q delete nikki.proxy.lan_inbound_interface
uci add_list nikki.proxy.lan_inbound_interface='lan'
uci commit nikki
uci commit dhcp
echo "[ok] UCI 已写入并提交"

# 5. 让 dnsmasq 立即删除 table inet dnsmasq（dns_redirect=0）
/etc/init.d/dnsmasq restart
echo "[ok] dnsmasq 已重启；当前 nft 表："
nft list tables
echo
echo "完成。接着执行：/etc/init.d/nikki restart ；然后用 nft list table inet nikki / ip rule / logread 验证。"

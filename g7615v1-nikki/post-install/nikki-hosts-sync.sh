#!/bin/sh
# ---------------------------------------------------------------------------
# nikki-hosts-sync.sh — 让家用「仅 IPv6」域名在 LAN 侧可解析
#
# 背景：
#   nikki 设 dns_ipv6=0 后，mihomo 对所有 AAAA 查询统一返回空（即使域名写在
#   fake-ip-filter 里要求真实解析也一样，过滤发生在 withResolver 的 ipv6 门）。
#   家里宽带没有公网 IPv4，自建服务（如 lucky 反代的 memos.19961206.xyz）只有
#   AAAA 记录：手机流量用运营商 DNS 能解析，连 Wi-Fi 走光猫 mihomo 就拿到空
#   应答 → 打不开。
#   解决：把根域名写进 mihomo hosts。withHosts 中间件排在 fake-ip 与 ipv6 门
#   之前，能直接把真实 AAAA 返给客户端，客户端随后直连 OES。
#   宽带重拨导致前缀变化时，这里自动跟随 OES 地址更新并重启 nikki。
#
# 由 cron 每 2 分钟调用；仅当地址变化时才写盘并重启。
# ---------------------------------------------------------------------------

PROFILE=/etc/nikki/profiles/nikki-profile.yaml
ZONE='+.19961206.xyz'
FQDN=memos.19961206.xyz
LOG=/tmp/nikki-hosts-sync.log

[ -f "$PROFILE" ] || exit 0

# 1) 取 OES 当前公网 IPv6：优先用域名当前解析（与 DDNS 一致），失败再查邻居表
ip6=$(nslookup -type=AAAA "$FQDN" 192.168.2.27 2>/dev/null \
	| awk '/^Name:/{f=1} f && /^Address: /{print $2; exit}')
case "$ip6" in
	2*:*) ;;
	*)
		ip6=$(ip -6 neigh show dev br-oes 2>/dev/null | awk '$1 ~ /^2[0-9a-fA-F]{3}:/ {print $1; exit}')
		;;
esac
[ -n "$ip6" ] || exit 0

# 2) 读 profile hosts 里现有的值
cur=$(sed -nE "s/^[[:space:]]*'\+\.19961206\.xyz': *\['([^']+)'\].*/\1/p" "$PROFILE" | head -1)

[ "$cur" = "$ip6" ] && exit 0

if [ -n "$cur" ]; then
	sed -i -E "s/^[[:space:]]*'\+\.19961206\.xyz': *\['[^']*'\].*/  '${ZONE}': ['${ip6}']/" "$PROFILE"
else
	sed -i "/^hosts:/a\\  '${ZONE}': ['${ip6}']" "$PROFILE"
fi

echo "$(date '+%Y-%m-%d %H:%M:%S') ${ZONE}: ${cur:-none} -> ${ip6}" >> "$LOG"
logger -t nikki-hosts-sync "hosts ${ZONE} -> ${ip6}"
/etc/init.d/nikki restart >/dev/null 2>&1

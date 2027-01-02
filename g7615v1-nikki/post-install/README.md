# 刷机后配置（2027-01-01 最终版：Nikki tun + tun_v2 + 猫点饭）

固件已内置 Nikki、内核模块、`prism-mem`、`nikki-tun-v2` 启停脚本与 MaoFan 猫点饭主题；运行配置在刷机后手动应用（订阅链接等敏感信息不入库）。

## 文件

- `apply-nikki-uci.sh`：在光猫上以 root 执行；备份 `/etc/config/{nikki,dhcp,firewall,luci}`，安装 profile 到 `/etc/nikki/profiles/`（并给 `H27`/`July` 两个 provider 补 `path` 磁盘缓存），写 UCI（tun 模式、`router_proxy=0`、只代理 `lan`、DNS 方案一、`dns_ipv6=0`、绕过中国大陆 IPv4/v6、激活 MaoFan 主题），设 `dhcp.@dnsmasq[0].dns_redirect=0`，确保防火墙 `lan` zone 含 `lan2`（br-oes/OES），安装 `/usr/bin/nikki-provider-guard.sh` 与 `/usr/bin/nikki-hosts-sync.sh` + 每 2 分钟 cron，重启 Nikki 并启用/启动 `nikki-tun-v2`。
- `nikki-hosts-sync.sh`：家用「仅 IPv6」域名 hosts 同步。`dns_ipv6=0` 时 mihomo 对所有 AAAA 查询统一返回空（`withResolver` 的 ipv6 门在 `fake-ip-filter` 之后，filter 内的域名一样拿不到 AAAA），家里宽带没有公网 IPv4，只有 AAAA 记录的自建域名（`*.19961206.xyz`、`*.nikkii.cc.cd`，如 `memos.19961206.xyz`、`memos.nikkii.cc.cd`）在 LAN 侧就解析不到：手机流量正常、连 Wi-Fi 打不开。脚本每 2 分钟取域名当前解析（失败退回 `br-oes` 邻居表）写入 profile `hosts` 的 `'+.19961206.xyz': ['<IPv6>']` 与 `'+.nikkii.cc.cd': ['<IPv6>']`（`ZONES` 列表逐项探测各自的 `fqdn`，任一变化即重启一次），`withHosts` 中间件排在 fake-ip 与 ipv6 门之前，客户端因此拿到真实 AAAA 直连 OES；宽带重拨导致前缀变化时自动更新并重启 nikki。日志 `/tmp/nikki-hosts-sync.log`。
- `nikki-provider-guard.sh`：订阅守护。开机时 PPPoE 常比 Nikki 晚就绪（实测可达 3 分钟），mihomo 拉订阅 20 秒超时后 provider 为空、下一次重试要等 `interval`（8 小时），于是全屋代理断网；该脚本每 2 分钟经 9090 API 检查 `H27`/`July` 是否为 0 节点，为空就 `PUT /providers/proxies/<name>` 立即重拉，日志在 `/tmp/nikki-provider-guard.log`。
- `nikki-tun-v2`：NPU tun_v2 启停脚本（`START=99 STOP=9`，等待 `tun nikki` UP 后 `tun-sync`，停机前 `tun-disable`）；`IPV6_HW=0` 表示 T1 仅 IPv4 硬件直通。
- 代理配置（profile）不在本仓库：它包含机场订阅链接，放在本地工作区 `nikki-config/nikki-profile.yaml`（方案一 DNS：`listen [::]:1053`、`nameserver: [udp://127.0.0.1:53]`（本机 dnsmasq，经其 strictorder 上游 AGH `192.168.2.27` 主 + `223.5.5.5` 备，OES 离线自动回退）、`nameserver-policy` 把 `.lan/.local/...` 指回 `127.0.0.1:53`）。profile 中的 `#tun:` 段保持注释，实际 tun 段由 `mixin.uc` 从 `nikki.mixin.tun_*` 生成。

## 应用步骤

```sh
scp nikki-profile.yaml apply-nikki-uci.sh root@192.168.1.1:/tmp/
ssh root@192.168.1.1
sh /tmp/apply-nikki-uci.sh /tmp/nikki-profile.yaml
```

若从旧版固件升级、固件未内置 `prism-mem` / `nikki-tun-v2` / 猫点饭主题，可手动补装：

```sh
scp ../prism-mem/prism-mem nikki-tun-v2 root@192.168.1.1:/tmp/
ssh root@192.168.1.1
mkdir -p /usr/libexec/prism /etc/prism
cp /tmp/prism-mem /usr/libexec/prism/prism-mem && chmod 755 /usr/libexec/prism/prism-mem
cp /tmp/nikki-tun-v2 /etc/init.d/nikki-tun-v2 && chmod 755 /etc/init.d/nikki-tun-v2
```

## 验收要点

- `nft list tables` 有 `table inet nikki`，不再有 `table inet dnsmasq`。
- `nft -a list chain inet nikki dstnat` 含 `iifname @lan_inbound_device jump lan_dns_hijack`（元素 `br-lan`），`lan_dns_hijack` 含 `tcp/udp dport 53 redirect to :1053`。
- `ip rule` 有 `1025: from all fwmark 0x81 lookup 81`，`ip route show table 81` 为 `default dev nikki`。
- `nft -a list chain inet nikki mangle_prerouting_lan` 中 `@china_ip`/`@china_ip6` → `return` 计数增长（国内流量走 flowtable/NPU，不进 tun）。
- `grep '^tun_v2:' /sys/kernel/debug/nnp/status`：`active=1 fwmark=0x81 dport_armed=1`；代理访问时 `route_hits` 与 `fakeip_hits` 同步增长；`/usr/libexec/prism/prism-mem tun-stat` 可见统计。
- `ubus call luci.client-traffic summary`：`sw=0` 且 `hw=connections`（页面 `NPU/SW` 口径，0 为健康）。
- LAN 客户端（br-lan）：`nslookup doubleclick.net 192.168.1.1` → `0.0.0.0`（经 AGH 去广告）；`nslookup google.com` → `198.18.x.x`；`dns_ipv6=0` 下 AAAA 不再返回 fake-ip6（避免 `fc00::/18` 误命中 `reserved_ip6` 被判成内网直连；代价是纯 IPv6 域名 AAAA 为空，靠 `nikki-hosts-sync.sh` 的 hosts 映射补足）；`nslookup ZWRT.lan` → `192.168.1.1`。
- 仅 IPv6 自建域名：`nslookup -type=AAAA memos.19961206.xyz 192.168.1.1` / `nslookup -type=AAAA memos.nikkii.cc.cd 192.168.1.1` → 均返回 OES 当前全局 IPv6（`2408:...`，来自 profile hosts，而非 fake-ip），任意子域（通配 `+.`）同此；LAN 侧直接打开 `https://memos.19961206.xyz:8888/`、`https://memos.nikkii.cc.cd:7777/` 正常；`/etc/crontabs/root` 含 `*/2 * * * * /usr/bin/nikki-hosts-sync.sh`，`cat /tmp/nikki-hosts-sync.log` 仅在地址变化时有记录。
- 普通域名 AAAA 仍为空（`dns_ipv6=0` 的既定行为，例如 `nslookup -type=AAAA google.com 192.168.1.1` 无应答），不影响 A 记录与代理。
- 订阅：`ls -l /etc/nikki/run/providers/proxy/` 应有 `H27.yaml`、`July.yaml`（重启后直接加载缓存，不再空节点）；`cat /tmp/nikki-provider-guard.log` 仅在补拉时有记录；`/etc/crontabs/root` 含 `*/2 * * * * /usr/bin/nikki-provider-guard.sh`。
- OES：`/etc/resolv.conf` 仍为 `192.168.2.1`，`ping 192.168.2.27` 通，自身 AGH/mihomo 不受影响；`firewall` lan zone 含 `lan` 与 `lan2`。
- 光猫自身：`nslookup baidu.com 127.0.0.1` 正常（dnsmasq→AGH）。
- 主题：`uci get luci.main.mediaurlbase` = `/luci-static/maofan`。

## 关键约束

tun_v2 硬件直通只识别 fake-ip 目的地址（`198.18.0.0/15`，`--ipv6 1` 时加 `fc00::/18`），端口位图排除 0 和 53。因此**不要为了对齐旧 Prism 去关 `ipv4_dns_hijack`/`ipv6_dns_hijack`**——关掉后客户端拿真实 IP，`route_hits` 不会增长，硬件直通失效。

## 回退

- 停硬件直通：`/etc/init.d/nikki-tun-v2 stop`（下发 `tun-disable` 清硬件表）。
- 切回 tproxy：`/etc/init.d/nikki-tun-v2 stop`；`uci set nikki.proxy.tcp_mode=tproxy; uci set nikki.proxy.udp_mode=tproxy; uci set nikki.mixin.tun_enabled=0; uci commit nikki; /etc/init.d/nikki restart`。
- 主题回默认：`uci set luci.main.mediaurlbase=/luci-static/design; uci commit luci; rm -f /tmp/luci-indexcache.*`。
- 恢复配置：`/etc/config/{nikki,dhcp,firewall,luci}.bak-pre-apply-<TS>` 覆盖回去后重启相关服务。
- 固件回退：Syzygy 恢复页 `192.168.113.1` 刷回旧固件 `zwrt-zte-zx279132-zte_g7615-squashfs-sysupgrade-gpon-honk.bin`。

后续要让 IPv6 也进 tun_v2，只需把 `nikki-tun-v2` 中 `IPV6_HW=0` 改为 `1` 并重启该脚本，DNS 与绕过设置不变；需实测 `fc00::/18` 与 RFC `fc00::/7` 的硬件匹配优先级，异常即回退 `--ipv6 0`。

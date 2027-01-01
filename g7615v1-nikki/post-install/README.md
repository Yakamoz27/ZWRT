# 刷机后配置（Nikki + 方案一 DNS）

固件只负责装上 Nikki 与内核模块；运行配置在刷机后手动应用（订阅链接等敏感信息不入库）。

## 文件

- `apply-nikki-uci.sh`：在光猫上以 root 执行；安装 profile 到 `/etc/nikki/profiles/`，写 UCI（tproxy、`router_proxy=0`、只代理 `lan`、开启 IPv4/IPv6 DNS 劫持），并设 `dhcp.@dnsmasq[0].dns_redirect=0`（去掉全接口 `table inet dnsmasq` 劫持）。
- 代理配置（profile）不在本仓库：它包含机场订阅链接，放在本地工作区 `nikki-config/nikki-profile.yaml`（方案一 DNS：`listen [::]:1053`、`nameserver: [192.168.2.27]`（AGH）、`nameserver-policy` 把 `.lan/.local/...` 指回 `127.0.0.1:53`）。

## 应用步骤

```sh
scp nikki-profile.yaml apply-nikki-uci.sh root@192.168.1.1:/tmp/
ssh root@192.168.1.1
sh /tmp/apply-nikki-uci.sh /tmp/nikki-profile.yaml
/etc/init.d/nikki enable
/etc/init.d/nikki restart
sleep 5; logread | grep -i nikki | tail -20
```

## 验收要点

- `nft list table inet nikki` 存在；`nft list tables` 不再有 `table inet dnsmasq`。
- `nft list chain inet nikki prerouting` 含 `dstnat + 1` 的 53→1053 重定向，且 `iifname { "br-lan" }`。
- `ip rule` / `ip route show table 80` 有规则。
- LAN 客户端（br-lan）：`nslookup doubleclick.net 192.168.1.1` → `0.0.0.0`（直连域名经 AGH 过滤）；`nslookup google.com` → `198.18.x.x`（fake-ip）；`nslookup wta541.lan` → 192.168.1.10（dnsmasq 本地）。
- OES：`/etc/resolv.conf` 仍为 `192.168.2.1`，自身 AGH/mihomo 不受影响。
- 光猫自身：`nslookup baidu.com 127.0.0.1` 正常（dnsmasq→AGH）。

## 回退

- 停 Nikki：`/etc/init.d/nikki stop`（清理 nft/ip rule，br-lan DNS 回到 dnsmasq→AGH）。
- 恢复配置：`/etc/config/nikki.bak-pre-apply-<TS>`、`/etc/config/dhcp.bak-pre-apply-<TS>` 覆盖回去后重启 dnsmasq/nikki。
- 固件回退：Syzygy 恢复页 `192.168.113.1` 刷回旧固件。

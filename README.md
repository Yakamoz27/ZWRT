# ZWRT · G7615V1 自编译（ZX279132）

基于上游 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) master 同步，两条自编译支线共存于本仓库，
各自独立 workflow（Actions → Run workflow 手动触发，支持 dry_run 校验），可随时生成编译包：

| 支线 | 覆盖层 | Workflow | 说明 |
|---|---|---|---|
| honk 版 | [`g7615v1-honk/`](g7615v1-honk/) | `build-g7615v1-honk` | honk-core（Rust · dae 系）+ eBPF 分流 |
| nikki 版 | [`g7615v1-nikki/`](g7615v1-nikki/) | `build-g7615v1-nikki` | Nikki / mihomo tun 模式 + tun_v2 硬件直通 |

完整编译成功后，工作流会把固件自动发布为 **GitHub Release**（tag 形如 `zwrt-g7615v1-<支线>-<yyyymmdd>-r<run_number>`），
同时保留 Actions Artifact（14 天，便于运行页直接下载）。

上游新增的 FTTR 全光组网（`zte-fttrd` / `luci-app-zte-fttr` / `kmod-zte-zx279132-fpga`）
在两条支线中均已精减，不编入 G7615-nowifi 固件（build.sh 内置断言）。
上游项目原版 README 留档见 [`docs/README-upstream.md`](docs/README-upstream.md)。

## nikki 版网络结构

tun 模式 + tun_v2 硬件直通：DNS 劫持 → mihomo fake-ip，国外流量 mark 0x81 进 tun 由 mihomo 分流，国内流量 bypass CN 匹配后经 flowtable 由 NPU 硬件卸载。

![nikki 版网络结构](docs/images/nikki-network.svg)

## honk 版网络结构

eBPF 内核层分流 + NPU 硬件卸载：无 DNS 劫持全程真实 IP，国内 IP 内核直通，国外流量 TPROXY 进 honk-core（Rust）。

![honk 版网络结构](docs/images/honk-network.svg)

## 两版核心差异

| 维度 | nikki 版（tun_v2） | honk 版 |
|---|---|---|
| DNS | dnsmasq 劫持 → mihomo DNS，**fake-ip**（198.18.0.0/15） | dnsmasq 直接解析，**全程真实 IP** |
| 分流层 | nft `lan_tun` 按目标 IP（@china_ip bypass / mark 0x81） | honk **eBPF TC 钩子**（config.dae geosite/geoip） |
| 硬件直通 | prism-mem 经 `/dev/nnp` 下发 fake-ip 网段 + CN 表（依赖 DNS 劫持） | 国内真实 IP 直接进 flowtable → NPU |
| 代理核心 | mihomo（Go，tun 两趟拷贝） | honk-core（Rust，零拷贝，实测单核效率约 4–5 倍） |

## nikki 版当前流量链路（含 OES 旁路）

在上一节结构基础上补充实际流量走向。OES（192.168.2.27，lan3 → br-oes）为刻意设计的旁路直连：
`nikki.proxy.lan_inbound_interface` 仅含 br-lan，OES 的 DNS 不劫持、数据不进 mihomo——
DNS 经 dnsmasq strictorder 优先交给本机 AdGuard Home 过滤广告并返回真实 IP（备 223.5.5.5），
数据由内核直接转发出 wan，**国外流量同样直连出境，不经 mihomo / 机场节点**；
广告过滤仅由 AGH 负责（mihomo 的 REJECT 兜底只覆盖 br-lan 客户端）。

![nikki 版当前流量链路（含 OES）](docs/images/nikki-flow-oes.svg)

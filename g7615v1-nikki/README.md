# ZWRT + Nikki 自编译（ZTE G7615 V1 NoWiFi）

本目录是 fork 仓库里的**定制层**：不直接改上游跟踪的源码，所有自编译内容由 `build.sh` 在构建前应用/检查，方便随时同步 `fxfall/ZWRT` master。

- 编译目标：**只有** ZTE G7615 V1（ZX279132）的 `zte_g7615-nowifi`（NoWiFi）一个设备。
- 代理栈：**干净替换 honk → Nikki**，不安装 honk / wpad / mt7915e / mt7916-firmware / iptables / WireGuard。
- **双支线结构**：本目录与 `../g7615v1-honk/` 并存于同一 master，各自 workflow 手动触发（`build-g7615v1-nikki.yml` / `build-g7615v1-honk.yml`），互不影响；两线都基于最新上游并同样精减 FTTR 全光组网三件套。
- 基线：2027-01-02 同步的 `fxfall/ZWRT` master（`88db977a`；含 FTTR 精减，见 `build.sh` 步骤 1.5）。

## 包含的定制内容

| 路径 | 说明 |
|---|---|
| `patches/0001-zx279132-zte-g7615-gpon-supported-pon-modes.patch` | G7615 V1 本地 GPON 补丁：给 `&pon_port` 加 `zte,supported-pon-modes = "xgpon", "gpon", "10gepon_asym"`（上游 master 未包含） |
| `packages/mihomo-meta/Makefile` | 用 MetaCubeX 官方预编译 `linux-arm64 v1.19.35`（`PKG_HASH` 校验），覆盖 Nikki 上游的 Go 源码包；x86_64 CI 与 arm64 主机都不依赖 golang feed 的 go-bootstrap |
| `packages/yq/Makefile` | 用 mikefarah 官方预编译 `linux-arm64 v4.54.1`（`PKG_HASH` 校验），覆盖 feeds 里的 Go 源码包 |
| `config.diffconfig` | 在 `make defconfig` 前写入的配置差异：`zte_g7615-nowifi`、`curl`、`yq`、`mihomo-meta`、`nikki`、`luci-app-nikki` + 中文包、`kmod-dummy`、`kmod-nft-socket`、`kmod-nft-tproxy`、`kmod-nf-socket`、`kmod-nf-tproxy` |
| `build.sh` | 准备/编译脚本：打 DTS 补丁 → 固定提交拉取 Nikki 包 → `feeds update/install` → 覆盖 yq Makefile → `defconfig` → 断言关键包与排除项 → 内置最终版资源到 `files/` |
| `prism-mem/` | 上游 `luci-app-prism/src/prism-mem.c` 源码与 aarch64-openwrt-linux-musl 静态编译产物（132KB），用于下发 NPU tun_v2 硬件表 |
| `maofan-theme/` | MaoFan 猫点饭 LuCI 主题 1.3.6（`luci-theme-maofan` 静态资源） |
| `maofan-app/` | MaoFan 主页：`luci-app-maofan` 1.3.6 前端（dashboard/overview）+ `maofan-data` 采集器（ucode，每 3 秒采样写 /tmp），含首次启动自动启用的 `uci-defaults/60-maofan-collector` |
| `oaf-db/oaf.db` | ZTE 智能 SQM 外部应用识别规则库（ZOAF v2，17.9 KB：134 应用 / 831 域名 / 25 特征），安装到 `/etc/sqm-npu/oaf.db` 后启用应用识别与 Q0–Q7 分级队列 |
| `post-install/` | 刷机后配置：`apply-nikki-uci.sh`（最终 tun + tun_v2 + DNS 方案一 + bypass CN + lan2 + 主题）、`nikki-tun-v2` 启停脚本与说明（含订阅的 `nikki-profile.yaml` 不入库，用本地 `nikki-config/` 里的真实文件） |
| `../.github/workflows/build-g7615v1-nikki.yml` | GitHub Actions 云编译工作流 |

Nikki 包固定在上游 `nikkinikki-org/OpenWrt-nikki` 的 commit `2f47af550bc2562f103b4966f494e456b0e0b931`（nikki `2026.12.12`、luci-app-nikki `1.27.0`），由 `build.sh` 从 GitHub archive 拉取并放到 `package/nikki-packages/`。已验证该提交的 `nikki/`、`luci-app-nikki/`、`mihomo-meta/` 与本地验证过的包逐文件一致。

## GitHub Actions 云编译

工作流：`.github/workflows/build-g7615v1-nikki.yml`，名称 **Build G7615V1 (ZWRT + Nikki)**。

- **只支持手动触发**（`workflow_dispatch`）：在仓库 **Actions → Build G7615V1 (ZWRT + Nikki) → Run workflow**。
  - `dry_run` 勾选：只做「补丁 + Nikki 包 + feeds + defconfig + 断言」，约 5–10 分钟，不编译；用于测试流程。
  - `dry_run` 不勾选：完整编译。
  - 工作流**不会**在 push / 修改配置时自动触发，避免无意消耗数小时。
- fork 首次使用：打开 Actions 标签，按提示启用本仓库的 workflows（"I understand my workflows, go ahead and enable them"）。
- 运行环境：`ubuntu-latest`（x86_64，交叉编译 arm64），工作流先清理 Android SDK / .NET 等释放磁盘；`timeout-minutes: 350`（接近 GitHub 6 小时上限）。完整编译（含工具链）预计 2–4 小时。
- 产物：运行结束后在该次运行页面底部 **Artifacts** 下载 `zwrt-g7615v1-nikki-<run_number>`（保留 14 天），包含：
  - `zwrt-zte-zx279132-zte_g7615-nowifi-squashfs-sysupgrade.bin`
  - `zwrt-zte-zx279132-zte_g7615-nowifi.manifest`
  - `sha256sums`、`custom-sha256sums.txt`、`config.buildinfo`、`version.buildinfo`、`feeds.buildinfo`
- 同时自动发布 **GitHub Release**：tag 为 `zwrt-g7615v1-nikki-<yyyymmdd>-r<run_number>`，附件与 Artifact 相同（固件 + 校验文件），不过期；同一 run 重跑时会覆盖上传同名附件（工作流需 `contents: write` 权限，已配置）。
- 失败时：下载 `zwrt-g7615v1-nikki-logs-<run_number>`（`/tmp/download.log`、`/tmp/build.log` 等）。
- 也可以在命令行触发（需要已登录的 `gh`）：

```sh
gh workflow run build-g7615v1-nikki.yml -f dry_run=true   # 只校验流程
gh workflow run build-g7615v1-nikki.yml                    # 完整编译
```

> 公开 fork 的 GitHub-hosted Actions 不扣分钟数；若 fork 设为私有，完整编译一次会消耗数百分钟额度。

## 本地等价构建

在 Linux 构建机（需 `build-essential flex bison gawk gettext libncurses-dev libssl-dev python3 rsync unzip zlib1g-dev file wget patch` 等 OpenWrt 常规依赖）的 ZWRT 仓库根目录：

```sh
bash g7615v1-nikki/build.sh          # prepare：补丁、Nikki 包、feeds、defconfig、断言
make -j"$(nproc)" download
bash g7615v1-nikki/build.sh build    # make -j$(nproc)
```

产物在 `bin/targets/zte/zx279132/`。`build.sh` 失败即退出，不会静默编错目标。

## 更新上游 / 维护说明

- 同步 `fxfall/ZWRT` master 到本 fork 后无需改脚本：DTS 补丁按内容检测，已存在则跳过；上游若自带 `supported-pon-modes` 也会自动跳过。
- 若上游改动了 `zx279132-zte-g7615.dts` 导致补丁上下文不匹配，或 `zte_g7615-nowifi` 设备定义被改名，`prepare` 会直接报错，需检查后更新 `patches/` 或 `build.sh`。
- 升级 Nikki：改 `build.sh` 顶部 `NIKKI_COMMIT`（并同步 `packages/mihomo-meta/Makefile` 的 `PKG_VERSION`/`PKG_HASH`；yq 同理）。
- 断言范围（`build.sh` 第 5 步）：必须选中 `zte_g7615-nowifi` + `nikki`/`luci-app-nikki`/`luci-i18n-nikki-zh-cn`/`mihomo-meta`/`yq`/`curl`/`kmod-{nft-tproxy,nft-socket,nf-tproxy,nf-socket,dummy,tun,inet-diag}`；必须未选中 `honk`/`wpad*`/`kmod-mt7915e`/`kmod-mt7916-firmware`/`iptables-zz-legacy`/`kmod-ipt-core`/`kmod-wireguard`/`wireguard-tools`；且只选中一个 `zx279132` 设备。

## 刷机后

见 `post-install/README.md`。刷机后恢复 PPPoE、PON LOID、`br-oes`/OES 静态地址、`wta541` 固定租约等基础配置，再执行 `apply-nikki-uci.sh` 应用 2027-01-01 最终版：

- Nikki **tun 模式**（`tcp_mode/udp_mode=tun`、`tun_enabled=1`）+ `ip rule 1025 fwmark 0x81 lookup 81`
- **NPU tun_v2 硬件直通（T1，IPv4 fake-ip）**：`prism-mem tun-sync --ipv6 0`，`nikki-tun-v2` 启停自愈
- **DNS 方案一**：`br-lan` 53 → mihomo:1053 fake-ip；`nameserver: [udp://127.0.0.1:53]` → 本机 dnsmasq（strictorder，主 AGH 192.168.2.27 + 备 223.5.5.5，OES 离线自动回退）；`lan_inbound_interface` 只含 `lan`
- **绕过中国大陆 IPv4/v6**：`@china_ip`/`@china_ip6` return → flowtable/NPU 硬件流表（`SW=0`）
- **OES 防火墙**：`lan` zone 含 `lan2`（br-oes）；**MaoFan 猫点饭主题**已内置并激活

## 已构建固件记录（本地）

- 2027-01-01 现场刷入镜像：`nikki-fw/zwrt-zte-zx279132-zte_g7615-nowifi-squashfs-sysupgrade.bin`（36.8 MB，sha256 `25a7bf06…9738`，基于上游 `a8576af`）；当日通过手动部署 `prism-mem` / `nikki-tun-v2` / MaoFan 主题并调 UCI 达到最终状态，现已全部固化进本目录。
- 回退固件：`g7615v1-prep/files/zwrt-zte-zx279132-zte_g7615-squashfs-sysupgrade-gpon-honk.bin`（md5 `7f0250847c33682b7e7c59e94adc1a48`）
- 刷前 honk 备份：`backups/zwrt-pre-nikki-20270101/`；最终版配置备份：`backups/zwrt-nikki-tun-final-20270101/`
- 排查手册：`docs/ZWRT-Nikki-tun-排查手册-2027-01-01.md`；实施实录：`docs/ZWRT-Nikki-tun-实施实录-2027-01-01.md`

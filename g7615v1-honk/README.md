# g7615v1-honk · ZWRT + honk 定制层（G7615 V1 NoWiFi）

> **双支线结构**：本目录与 `../g7615v1-nikki/` 并存于同一 master，各自 workflow
> 手动触发（`build-g7615v1-honk.yml` / `build-g7615v1-nikki.yml`），互不影响；
> 两线都基于最新上游并同样精减 FTTR 全光组网三件套。

> 2027-01-01 从 `g7615v1-nikki` 回退：代理核心从 nikki/mihomo(tun_v2) 换回
> honk（预编译 honk-core v0.1.0-beta.8，dae 系）。基于 fxfall/ZWRT master
> 最新快照，并精减上游新增的 FTTR 全光组网。

## 目录结构

| 路径 | 内容 |
|---|---|
| `build.sh` | 准备/编译入口（DTS 补丁 + FTTR 精减 + honk 包 + feeds + defconfig + 断言） |
| `config.diffconfig` | 顶层 .config 种子（honk + BTF 内核 + kmod-veth + curl） |
| `patches/0001-*.patch` | G7615 V1 GPON 上行模式 DTS 补丁（上游 master 未包含） |
| `honk-pkg/` | honk 包源（预编译 honk-core、init/config、geodata、**骨架 config.dae**） |
| `maofan-theme/` | 猫点饭 LuCI 主题 1.3.6（纯静态资源） |

## 与 nikki 版的差异

- 代理核心：honk（Rust/dae 系，TPROXY+eBPF，单核效率 ~5×mihomo）；无 tun_v2/prism-mem/nikki-tun-v2
- 内核：`CONFIG_KERNEL_DEBUG_INFO_BTF=y`（honk eBPF CO-RE 必需）
- **FTTR 精减**：上游 master 给 `zte_g7615-nowifi` 的 `DEVICE_PACKAGES` 新增了
  `kmod-zte-zx279132-fpga`、`zte-fttrd`、`luci-app-zte-fttr`（FTTR 全光组网）；
  本层在 `pon-onus.mk` 中移除（含构建时断言，上游改回会直接报错）
- nikki/mihomo/yq/prism-mem 相关文件与配置全部移除

## config.dae：骨架 vs 生产

**仓库/固件内置的是骨架**（无订阅、无 token，`fallback: direct`）——订阅地址含
token，禁止进入公开仓库。`build.sh` 内置断言：包内容出现 `sub?token=` 直接失败。

刷机后恢复生产配置（三地区 hk/us/sg + 订阅 h27/july）：

```sh
# 在 Mac 上（备份：backups/zwrt-honk-region3-20261229/）
scp backups/zwrt-honk-region3-20261229/config.dae root@192.168.1.1:/etc/honk/config.dae
scp backups/zwrt-honk-region3-20261229/honk.db root@192.168.1.1:/etc/honk/data/honk.db  # 如有
ssh root@192.168.1.1 '/etc/init.d/honk restart'
# 验证：光猫 curl generate_204 走代理、LuCI honk 面板节点就绪
```

> 注意：从 nikki 固件刷回 honk 固件建议**不保留配置**（clean sysupgrade），
> nikki 的 UCI/init 文件不要残留；刷完后按上文恢复 honk 配置。
> `keep.d-honk`（/etc/honk/data/）保证后续 honk→honk 升级时节点数据跨刷保留。

## 回退到 nikki（备用）

git 历史中 `g7615v1-nikki` 覆盖层与工作流
`build-g7615v1-nikki.yml` 仍在（提交 60be044 及之前的 master）；恢复时
revert 本提交即可，两套覆盖层互不冲突。

## 本机 LAN2（OES）防火墙

固件已内置 `files/etc/uci-defaults/20-honk-firewall-lan2`：首次开机自动把
`lan2` 加入 firewall lan zone（幂等），无需手工处理。手工核查：

```sh
uci get firewall.@zone[0].network   # 应包含 'lan' 'lan2'
```

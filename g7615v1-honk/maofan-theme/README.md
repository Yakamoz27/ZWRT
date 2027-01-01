# MaoFan（猫点饭）LuCI 主题 1.3.6

来源：`https://github.com/huladabang/luci-theme-maofan` 的 `packages/luci-theme-maofan` 包（Apache-2.0）。

只含主题本身（`htdocs/`、`root/`、`ucode/template/` 按 OpenWrt Makefile 映射为当前根路径），**不含 `luci-app-maofan` / `maofan-data` / `maofan-stun`**，因此没有 dashboard 采集器进程与额外内存占用；缺少 dashboard 时登录页自动降级为默认首页。

由 `build.sh prepare` 复制到 `$ROOT/files/`，随固件编译进 rootfs。对应 `luci.main.mediaurlbase='/luci-static/maofan'` 可在刷机后由 `post-install/apply-nikki-uci.sh` 设置。

include $(TOPDIR)/rules.mk

PKG_NAME:=mihomo-meta
PKG_VERSION:=1.19.35
PKG_RELEASE:=1

PKG_LICENSE:=GPL-3.0-or-later
PKGARCH:=all

PKG_SOURCE:=mihomo-linux-arm64-v$(PKG_VERSION).gz
PKG_SOURCE_URL:=https://github.com/MetaCubeX/mihomo/releases/download/v$(PKG_VERSION)/
PKG_HASH:=c905e5b269be631c0b0335ea23e26693d168f01ffc6bedcd818f6e7fa86fcf94

include $(INCLUDE_DIR)/package.mk

define Package/mihomo-meta
  SECTION:=net
  CATEGORY:=Network
  TITLE:=A rule based proxy in Go. (prebuilt linux-arm64)
  URL:=https://wiki.metacubex.one
  DEPENDS:=+ca-bundle +ip-full +kmod-inet-diag +kmod-tun
  PROVIDES:=mihomo
  CONFLICTS:=mihomo-alpha
  VARIANT:=meta
  DEFAULT_VARIANT:=1
endef

define Package/mihomo-meta/description
  Mihomo Meta v$(PKG_VERSION) official linux-arm64 release binary (with_gvisor).
  Prebuilt package: no golang feed bootstrap needed (works on arm64 hosts and x86_64 CI).
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	gzip -dc $(DL_DIR)/$(PKG_SOURCE) > $(PKG_BUILD_DIR)/mihomo
	chmod 0755 $(PKG_BUILD_DIR)/mihomo
endef

define Build/Compile
endef

define Package/mihomo-meta/install
	$(INSTALL_DIR) $(1)/usr/libexec
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/mihomo $(1)/usr/libexec/mihomo
	$(INSTALL_DIR) $(1)/usr/bin
	ln -sf ../libexec/mihomo $(1)/usr/bin/mihomo
endef

$(eval $(call BuildPackage,mihomo-meta))

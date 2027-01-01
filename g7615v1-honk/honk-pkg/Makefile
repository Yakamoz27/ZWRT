include $(TOPDIR)/rules.mk

PKG_NAME:=honk
PKG_VERSION:=0.1.0_beta8
PKG_RELEASE:=1
PKG_LICENSE:=GPL-3.0-or-later
PKGARCH:=all

include $(INCLUDE_DIR)/package.mk

define Package/honk
  SECTION:=net
  CATEGORY:=Network
  TITLE:=honk transparent proxy (prebuilt honk-core)
  URL:=https://github.com/daeuniverse/honk
  DEPENDS:=+kmod-tun +kmod-inet-diag
endef

define Package/honk/description
  Prebuilt honk-core v0.1.0-beta.8 with ZWRT init script, profile and
  geodata. BTF and veth are built into the kernel on this target.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/honk/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/honk-core $(1)/usr/bin/honk-core
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/honk.init $(1)/etc/init.d/honk
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/honk.config $(1)/etc/config/honk
	$(INSTALL_DIR) $(1)/etc/honk/data
	$(INSTALL_CONF) ./files/config.dae $(1)/etc/honk/config.dae
	$(INSTALL_DATA) ./files/geosite.dat $(1)/etc/honk/data/geosite.dat
	$(INSTALL_DATA) ./files/geoip.dat $(1)/etc/honk/data/geoip.dat
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./files/keep.d-honk $(1)/lib/upgrade/keep.d/honk
	$(INSTALL_DIR) $(1)/etc/rc.d
	ln -sf ../init.d/honk $(1)/etc/rc.d/S99honk
	ln -sf ../init.d/honk $(1)/etc/rc.d/K01honk
endef

$(eval $(call BuildPackage,honk))

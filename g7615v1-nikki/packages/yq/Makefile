include $(TOPDIR)/rules.mk

PKG_NAME:=yq
PKG_VERSION:=4.54.1
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKGARCH:=all

PKG_SOURCE:=yq_linux_arm64
PKG_SOURCE_URL:=https://github.com/mikefarah/yq/releases/download/v$(PKG_VERSION)/
PKG_HASH:=189088da0c6429ec5178dfaab1a114805f6cab0b61b165ab236efedf1d57a71b

include $(INCLUDE_DIR)/package.mk

define Package/yq
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Portable command-line YAML processor (prebuilt linux-arm64)
  URL:=https://mikefarah.gitbook.io/yq/
  DEPENDS:=
endef

define Package/yq/description
  yq v$(PKG_VERSION) official linux-arm64 release binary (prebuilt: no golang feed bootstrap needed).
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	cp $(DL_DIR)/$(PKG_SOURCE) $(PKG_BUILD_DIR)/yq
	chmod 0755 $(PKG_BUILD_DIR)/yq
endef

define Build/Compile
endef

define Package/yq/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/yq $(1)/usr/bin/yq
endef

$(eval $(call BuildPackage,yq))

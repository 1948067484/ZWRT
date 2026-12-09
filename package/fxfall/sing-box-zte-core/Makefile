include $(TOPDIR)/rules.mk

PKG_NAME:=sing-box-zte-core
PKG_VERSION:=1.14.8
PKG_RELEASE:=1
PKG_LICENSE:=GPL-3.0-only
PKG_LICENSE_FILES:=LICENSE

include $(INCLUDE_DIR)/package.mk

define Package/sing-box-zte-core
  SECTION:=net
  CATEGORY:=Network
  TITLE:=sing-box ZTE stream-borrow core (aarch64)
  DEPENDS:=@TARGET_zte
  DEFAULT:=n
endef

define Package/sing-box-zte-core/description
  Prebuilt sing-box 1.14.8 core with ZTE stream-borrow/NPU SEC extensions,
  used by luci-app-prism-sb. Statically linked for aarch64 (ZX279133).
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/sing-box-zte-core/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) ./files/sing-box-zte $(1)/usr/bin/sing-box-zte
endef

$(eval $(call BuildPackage,sing-box-zte-core))

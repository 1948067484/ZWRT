# SPDX-License-Identifier: GPL-2.0-only
include $(TOPDIR)/rules.mk
include $(INCLUDE_DIR)/kernel.mk

PKG_NAME:=zte-core
PKG_VERSION:=2.0
PKG_RELEASE:=1
PKG_FILE_DEPENDS:=$(CURDIR)/src $(CURDIR)/files
PKG_LICENSE:=GPL-2.0-only

include $(INCLUDE_DIR)/package.mk

define Package/zte-core
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=ZTE ZX279133/ZX279132 lean NPU core runtime, static SDK & PPU selftest
  DEPENDS:=@TARGET_zte_zx279133 +kmod-zte-npu +kmod-zte-fnoffload
endef

define Package/zte-core/description
  Decoupled v2.0 C11 core runtime (/usr/sbin/zte-core) and static foundation
  library (libztecore.a) for ZTE ZX279133/ZX279132: provides zero-libm hotplug
  WAN topology sync (/usr/libexec/zx279133-wan-ports), stateless MAC client
  policer control (client-limits), transparent execv compatibility forwarding,
  and automated onboard PPU v2.0 self-test (/usr/sbin/zwrt-ppu-selftest).
endef

TARGET_CPPFLAGS += -I$(PKG_BUILD_DIR)/include

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)/include/linux
	$(CP) ./src/* $(PKG_BUILD_DIR)/
	$(CP) $(LINUX_DIR)/include/uapi/linux/zte_npu_ctl.h $(PKG_BUILD_DIR)/include/linux/zte_npu_ctl.h
	$(CP) $(LINUX_DIR)/include/uapi/linux/zte_pon.h $(PKG_BUILD_DIR)/include/linux/zte_pon.h
endef

define Build/Configure
	rm -f $(PKG_BUILD_DIR)/*.o $(PKG_BUILD_DIR)/libztecore.a $(PKG_BUILD_DIR)/zte-core
endef

define Build/Compile
	$(MAKE) -C $(PKG_BUILD_DIR) \
		CC="$(TARGET_CC)" \
		LD_CC="$(TARGET_CC)" \
		AR="$(TARGET_AR)" \
		CFLAGS="$(TARGET_CFLAGS)" \
		CPPFLAGS="$(TARGET_CPPFLAGS)" \
		LDFLAGS="$(TARGET_LDFLAGS)"
endef

define Build/InstallDev
	$(INSTALL_DIR) $(1)/usr/include/linux $(1)/usr/lib
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/zte_core.h $(1)/usr/include/zte_core.h
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/include/linux/zte_npu_ctl.h $(1)/usr/include/linux/zte_npu_ctl.h
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/include/linux/zte_pon.h $(1)/usr/include/linux/zte_pon.h
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/libztecore.a $(1)/usr/lib/libztecore.a
endef

define Package/zte-core/install
	$(INSTALL_DIR) $(1)/usr/sbin $(1)/usr/libexec
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/zte-core $(1)/usr/sbin/zte-core
	$(INSTALL_BIN) ./files/usr/sbin/zwrt-ppu-selftest $(1)/usr/sbin/zwrt-ppu-selftest
	$(LN) ../sbin/zte-core $(1)/usr/libexec/zx279133-wan-ports
	$(LN) zte-core $(1)/usr/sbin/zte-client-limits
endef

$(eval $(call BuildPackage,zte-core))

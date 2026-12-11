# SPDX-License-Identifier: GPL-3.0-only
#
# sing-box 1.14.8-zxsec.2 —— ZTE ZX279133 硬件加密（ZXSEC）分支，源码编译
# 上游：https://github.com/v62p7w24s9-pixel/sing-box-zte  tag: v1.14.8-zxsec.2
# 装出 /usr/bin/sing-box（双核面板 luci-app-prism 按这个名字找核），
# 同时保留 /usr/bin/sing-box-zte 兼容旧脚本。
#
include $(TOPDIR)/rules.mk

PKG_NAME:=sing-box-zte-core
PKG_VERSION:=1.14.8-zxsec.2
PKG_RELEASE:=1

PKG_SOURCE:=sing-box-zte-$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/v62p7w24s9-pixel/sing-box-zte/tar.gz/refs/tags/v$(PKG_VERSION)?
PKG_HASH:=c8a7d443e2af6dba6d151fa0e12cbee60a8d0effa7a091850f4a6ebd455a9982

PKG_LICENSE:=GPL-3.0-or-later
PKG_LICENSE_FILES:=LICENSE

PKG_BUILD_DEPENDS:=golang/host
PKG_BUILD_PARALLEL:=1
PKG_BUILD_FLAGS:=no-mips16

GO_PKG:=github.com/sagernet/sing-box
GO_PKG_BUILD_PKG:=$(GO_PKG)/cmd/sing-box
GO_PKG_LDFLAGS_X:=$(GO_PKG)/constant.Version=$(PKG_VERSION)
GO_PKG_TAGS:=with_gvisor,with_quic,with_dhcp,with_wireguard,with_utls,with_acme,with_clash_api,with_tailscale,badlinkname,tfogo_checklinkname0

include $(INCLUDE_DIR)/package.mk
include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk

define Package/sing-box-zte-core
  SECTION:=net
  CATEGORY:=Network
  TITLE:=sing-box 1.14.8 ZXSEC (source build, ZTE ZX279133)
  DEPENDS:=@TARGET_zte
  DEFAULT:=n
endef

define Package/sing-box-zte-core/description
  sing-box 1.14.8 built from the zte-zxsec branch, which carries the
  /dev/zx279133-sec hardware crypto (AES/SHA/kTLS) support. Installed as
  /usr/bin/sing-box for luci-app-prism, with a /usr/bin/sing-box-zte alias.
endef

define Package/sing-box-zte-core/install
	$(call GoPackage/Package/Install/Bin,$(1))
	$(INSTALL_DIR) $(1)/usr/bin
	$(MV) $(1)/usr/bin/sing-box $(1)/usr/bin/sing-box-zte
	$(LN) sing-box-zte $(1)/usr/bin/sing-box
endef

$(eval $(call BuildPackage,sing-box-zte-core))

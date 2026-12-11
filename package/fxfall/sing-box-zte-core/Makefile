# SPDX-License-Identifier: GPL-3.0-only
#
# sing-box 1.14.8 —— 源码编译版（替代原来的 43MB 预编译二进制）
# 安装路径保持 /usr/bin/sing-box-zte，luci-app-prism-sb 无需改动
#
include $(TOPDIR)/rules.mk

PKG_NAME:=sing-box-zte-core
PKG_VERSION:=1.14.8
PKG_RELEASE:=2

PKG_SOURCE:=sing-box-$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/SagerNet/sing-box/tar.gz/refs/tags/v$(PKG_VERSION)
PKG_HASH:=253d963ad2a3faca734a0fdb83eaa4fcb56b904617f2da40a52a1b05123a03b2

PKG_LICENSE:=GPL-3.0-or-later
PKG_LICENSE_FILES:=LICENSE

PKG_BUILD_DEPENDS:=golang/host
PKG_BUILD_PARALLEL:=1
PKG_BUILD_FLAGS:=no-mips16

GO_PKG:=github.com/sagernet/sing-box
GO_PKG_BUILD_PKG:=$(GO_PKG)/cmd/sing-box
GO_PKG_LDFLAGS_X:=$(GO_PKG)/constant.Version=$(PKG_VERSION)
GO_PKG_TAGS:=with_acme,with_clash_api,with_dhcp,with_gvisor,with_quic,with_tailscale,with_utls,with_wireguard

include $(INCLUDE_DIR)/package.mk
include $(TOPDIR)/feeds/packages/lang/golang/golang-package.mk

define Package/sing-box-zte-core
  SECTION:=net
  CATEGORY:=Network
  TITLE:=sing-box 1.14.8 (source build for ZTE ZX279133)
  DEPENDS:=@TARGET_zte
  DEFAULT:=n
endef

define Package/sing-box-zte-core/description
  sing-box 1.14.8 built from upstream source, installed as /usr/bin/sing-box-zte
  for luci-app-prism-sb. ZTE proprietary stream-borrow / NPU SEC extensions are
  NOT included; the panel's npu_offload / quic_stream_borrow switches become no-ops.
endef

define Package/sing-box-zte-core/install
	$(call GoPackage/Package/Install/Bin,$(1))
	$(INSTALL_DIR) $(1)/usr/bin
	$(MV) $(1)/usr/bin/sing-box $(1)/usr/bin/sing-box-zte
endef

$(eval $(call BuildPackage,sing-box-zte-core))

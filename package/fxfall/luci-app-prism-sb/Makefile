include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-prism-sb
PKG_VERSION:=2.0.0
PKG_RELEASE:=4
PKG_LICENSE:=MIT
PKG_LICENSE_FILES:=LICENSE

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-prism-sb
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI Prism SB (sing-box) routing controller
  DEPENDS:=+luci-base +rpcd +jshn +ucode +ucode-mod-fs +ucode-mod-uci \
	+nftables-json +ip-full +ca-bundle +uclient-fetch +kmod-nft-core \
	+kmod-nft-tproxy +kmod-nft-socket \
	+TARGET_zte:kmod-npu-tun +!TARGET_zte:kmod-tun +sing-box-zte-core
  DEFAULT:=n
endef

define Package/luci-app-prism-sb/description
  Prism SB is the sing-box edition of Prism. It provides profile and
  subscription management, FW4/nftables access control, NPU direct-TUN
  offload, SEC telemetry and reserved-RAM persistence. The bundled
  sing-box-zte core is shipped by the separate sing-box-zte-core package.
  The subscription converter filters advertisement/placeholder nodes
  (官网 / 没网更新订阅使用 / 电报群 / ----- / CN- prefixes) before building
  the profile.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/luci-app-prism-sb/conffiles
/etc/config/prism_sb
/etc/prism-sb/cn_ipv4.txt
/etc/prism-sb/cn_ipv6.txt
endef

define Package/luci-app-prism-sb/install
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./root/etc/config/prism_sb $(1)/etc/config/prism_sb

	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./root/etc/init.d/prism-sb $(1)/etc/init.d/prism-sb

	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./root/etc/uci-defaults/99-prism-sb-ucitrack $(1)/etc/uci-defaults/99-prism-sb-ucitrack

	$(INSTALL_DIR) $(1)/etc/hotplug.d/net
	$(INSTALL_DATA) ./root/etc/hotplug.d/net/96-prism-sb $(1)/etc/hotplug.d/net/96-prism-sb

	$(INSTALL_DIR) $(1)/etc/prism-sb/core $(1)/etc/prism-sb/profiles \
		$(1)/etc/prism-sb/store $(1)/etc/prism-sb/ui $(1)/etc/prism-sb/geodata
	$(INSTALL_DATA) ./root/etc/prism-sb/cn_ipv4.txt $(1)/etc/prism-sb/cn_ipv4.txt
	$(INSTALL_DATA) ./root/etc/prism-sb/cn_ipv6.txt $(1)/etc/prism-sb/cn_ipv6.txt

	$(INSTALL_DIR) $(1)/usr/libexec/prism-sb
	$(INSTALL_BIN) ./root/usr/libexec/prism-sb/fw4-include.sh $(1)/usr/libexec/prism-sb/fw4-include.sh
	$(INSTALL_BIN) ./root/usr/libexec/prism-sb/prism-sb-ctl $(1)/usr/libexec/prism-sb/prism-sb-ctl
	$(INSTALL_BIN) ./root/usr/libexec/prism-sb/prism-sb-mem $(1)/usr/libexec/prism-sb/prism-sb-mem
	$(INSTALL_DATA) ./root/usr/libexec/prism-sb/prism-sb-gen.uc $(1)/usr/libexec/prism-sb/prism-sb-gen.uc

	$(INSTALL_DIR) $(1)/usr/libexec/rpcd
	$(INSTALL_BIN) ./root/usr/libexec/rpcd/luci.prism_sb $(1)/usr/libexec/rpcd/luci.prism_sb

	$(INSTALL_DIR) $(1)/usr/share/luci/menu.d
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-prism-sb.json $(1)/usr/share/luci/menu.d/luci-app-prism-sb.json

	$(INSTALL_DIR) $(1)/usr/share/rpcd/acl.d
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-prism-sb.json $(1)/usr/share/rpcd/acl.d/luci-app-prism-sb.json

	$(INSTALL_DIR) $(1)/usr/share/licenses/luci-app-prism-sb
	$(INSTALL_DATA) ./root/usr/share/licenses/luci-app-prism-sb/LICENSE $(1)/usr/share/licenses/luci-app-prism-sb/LICENSE

	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/input
	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/forward
	$(INSTALL_DIR) $(1)/usr/share/nftables.d/chain-pre/output
	$(LN) /var/run/prism-sb/fw4-input.nft $(1)/usr/share/nftables.d/chain-pre/input/96-prism-sb.nft
	$(LN) /var/run/prism-sb/fw4-forward.nft $(1)/usr/share/nftables.d/chain-pre/forward/96-prism-sb.nft
	$(LN) /var/run/prism-sb/fw4-output.nft $(1)/usr/share/nftables.d/chain-pre/output/96-prism-sb.nft

	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./root/lib/upgrade/prism-sb.sh $(1)/lib/upgrade/prism-sb.sh
	$(INSTALL_DATA) ./root/lib/upgrade/keep.d/prism-sb $(1)/lib/upgrade/keep.d/prism-sb

	$(INSTALL_DIR) $(1)/www/luci-static/resources/prism_sb
	$(INSTALL_DATA) ./htdocs/luci-static/resources/prism_sb/api.js $(1)/www/luci-static/resources/prism_sb/api.js

	$(INSTALL_DIR) $(1)/www/luci-static/resources/view/prism_sb
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/prism_sb/acl.js $(1)/www/luci-static/resources/view/prism_sb/acl.js
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/prism_sb/diag.js $(1)/www/luci-static/resources/view/prism_sb/diag.js
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/prism_sb/profile.js $(1)/www/luci-static/resources/view/prism_sb/profile.js
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/prism_sb/routing.js $(1)/www/luci-static/resources/view/prism_sb/routing.js
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/prism_sb/sec.js $(1)/www/luci-static/resources/view/prism_sb/sec.js
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/prism_sb/service.js $(1)/www/luci-static/resources/view/prism_sb/service.js
endef

define Package/luci-app-prism-sb/postinst
#!/bin/sh
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true
[ -x /etc/init.d/rpcd ] && /etc/init.d/rpcd reload >/dev/null 2>&1 || true
exit 0
endef

define Package/luci-app-prism-sb/prerm
#!/bin/sh
[ -x /etc/init.d/prism-sb ] && /etc/init.d/prism-sb stop >/dev/null 2>&1 || true
exit 0
endef

$(eval $(call BuildPackage,luci-app-prism-sb))

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-prism-rs
PKG_VERSION:=2.0.0
PKG_RELEASE:=123
PKG_LICENSE:=GPL-2.0

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-prism-rs
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=LuCI Prism RS (concord core) routing controller
  DEPENDS:=+luci-base +rpcd +jshn +ucode +ucode-mod-fs +ucode-mod-uci \
	+nftables-json +ip-full +ca-bundle +curl +kmod-nft-core \
	+kmod-nft-tproxy +kmod-nft-socket \
	+kmod-tun +TARGET_zte:kmod-nnp
  DEFAULT:=n
endef

define Package/luci-app-prism-rs/description
  Prism RS (luci-app-prism-rs 2.0.0-r123, WZFX build): LuCI front-end and
  routing controller for the bundled concord core (aarch64 musl). Ships as a
  prebuilt OpenWrt apk v3 package; the APK payload is unpacked at build
  time and repackaged as a normal OpenWrt package.
endef

# 预编译 APK 是 Alpine/OpenWrt apk-tools v3 (ADB) 格式，宿主 apk-tools 版本
# 不一定能直接解包；用随包的 python 脚本展开成普通文件树再打包。
define Build/Prepare
	rm -rf $(PKG_BUILD_DIR)
	mkdir -p $(PKG_BUILD_DIR)
	python3 ./unpack-apk-v3.py ./files/Prism-RS-WZFX-2.0.0-r123.apk $(PKG_BUILD_DIR)/root
endef

define Build/Compile
endef

define Package/luci-app-prism-rs/conffiles
/etc/config/rs_selfproxy_detect
endef

define Package/luci-app-prism-rs/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0
rm -f /tmp/luci-indexcache* 2>/dev/null
rm -rf /tmp/luci-modulecache/* 2>/dev/null
/etc/init.d/rpcd reload >/dev/null 2>&1
exit 0
endef

define Package/luci-app-prism-rs/install
	$(INSTALL_DIR) $(1)
	$(CP) $(PKG_BUILD_DIR)/root/. $(1)/
	# 原 APK 里 lib/apk/packages/* 是它的包数据库清单，由本构建的 apk 自己生成
	rm -rf $(1)/lib/apk
	# ToDesk 域名直连默认规则（首次启动追加到 Prism-RS direct_entries）
	$(INSTALL_BIN) ./files/99-prism-rs-todesk-direct $(1)/etc/uci-defaults/99-prism-rs-todesk-direct
	# 原包从 Windows 打包，个别脚本丢了执行位（0666），这里统一修正
	chmod 0755 \
		$(1)/etc/init.d/* \
		$(1)/etc/hotplug.d/net/96-prism-rs \
		$(1)/etc/uci-defaults/99-prism-rs-defaults \
		$(1)/usr/bin/rs-selfproxy-detect.sh \
		$(1)/usr/libexec/prism-rs/* \
		$(1)/usr/libexec/rpcd/* \
		$(1)/lib/upgrade/prism-rs.sh \
		$(1)/www/cgi-bin/* \
		$(1)/etc/prism-rs/core/concord \
		$(1)/etc/prism-rs/core/libconcord_tsnet.so \
		$(1)/etc/prism-rs/core/mihomo
	chmod 0644 $(1)/etc/prism-rs/core/concord.version
endef

$(eval $(call BuildPackage,luci-app-prism-rs))
# SPDX-License-Identifier: GPL-2.0-only
#
# iboot-payload installs the main OpenWrt kernel and DTB into /boot.
# The iBoot initramfs carries a compressed copy so it can kexec the main
# kernel without depending on a mounted UBI rootfs.  The same files are
# also placed in the normal rootfs for recovery/fallback.

include $(TOPDIR)/rules.mk

PKG_NAME:=iboot-payload
PKG_VERSION:=1.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-only

include $(INCLUDE_DIR)/package.mk

define Package/iboot-payload
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=G7615AV5 iBoot main-kernel payload
endef

define Package/iboot-payload/description
  Compressed main OpenWrt kernel and DTB used by the G7615AV5 second-stage
  iBoot.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
	[ -s "$(KDIR)/Image" ] || { echo "iboot-payload: $(KDIR)/Image missing"; exit 1; }
	[ -s "$(KDIR)/image-zx279133-zte-g7615av5.dtb" ] || { echo "iboot-payload: DTB missing"; exit 1; }
	gzip -9 -n -c "$(KDIR)/Image" > "$(PKG_BUILD_DIR)/Image.gz"
	cp "$(KDIR)/image-zx279133-zte-g7615av5.dtb" "$(PKG_BUILD_DIR)/fdt"
endef

define Package/iboot-payload/install
	$(INSTALL_DIR) $(1)/boot
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/Image.gz $(1)/boot/Image.gz
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/fdt $(1)/boot/fdt
endef

$(eval $(call BuildPackage,iboot-payload))

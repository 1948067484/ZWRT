# SPDX-License-Identifier: GPL-2.0-only
#
# zte-iboot: second-stage iBoot for ZTE G7615AV5.
#
# The vendor U-Boot chainloader loads this initramfs from the OEM kernel1
# slot (mtd "kernel" @ 0x0170000).  It provides a serial menu and a small
# web recovery UI, then kexecs the main OpenWrt kernel stored in /boot of
# its own initramfs (and also in the UBI rootfs as a fallback).
#
# This package deliberately does NOT touch the vendor u-boot partition.

include $(TOPDIR)/rules.mk

PKG_NAME:=zte-iboot
PKG_VERSION:=1.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-only

include $(INCLUDE_DIR)/package.mk

define Package/zte-iboot
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=ZTE G7615AV5 second-stage iBoot
  DEPENDS:=+kexec +uhttpd +mtd +ubi-utils +nand-utils +ip-full
endef

define Package/zte-iboot/description
  Second-stage initramfs boot menu and web recovery environment for the
  ZTE G7615AV5.  Loaded by the vendor U-Boot chainloader; never writes the
  u-boot partition.
endef

define Package/zte-iboot/conffiles
/etc/config/uhttpd
/etc/udhcpd.conf
endef

define Package/zte-iboot/install
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/iboot-common $(1)/usr/sbin/iboot-common
	$(INSTALL_BIN) ./files/iboot-boot $(1)/usr/sbin/iboot-boot
	$(INSTALL_BIN) ./files/iboot-menu $(1)/usr/sbin/iboot-menu
	$(INSTALL_BIN) ./files/iboot-netup $(1)/usr/sbin/iboot-netup
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/iboot.init $(1)/etc/init.d/iboot
	$(INSTALL_DIR) $(1)/etc
	$(INSTALL_DATA) ./files/inittab $(1)/etc/inittab
	$(INSTALL_DATA) ./files/uhttpd.config $(1)/etc/config/uhttpd
	$(INSTALL_DATA) ./files/udhcpd.conf $(1)/etc/udhcpd.conf
	$(INSTALL_DIR) $(1)/www/cgi-bin
	$(INSTALL_DATA) ./files/index.html $(1)/www/index.html
	$(INSTALL_BIN) ./files/upload.cgi $(1)/www/cgi-bin/upload
	$(INSTALL_BIN) ./files/status.cgi $(1)/www/cgi-bin/status
	$(INSTALL_BIN) ./files/reboot.cgi $(1)/www/cgi-bin/reboot
	$(INSTALL_BIN) ./files/boot.cgi $(1)/www/cgi-bin/boot
endef

$(eval $(call BuildPackage,zte-iboot))

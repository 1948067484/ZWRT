# SPDX-License-Identifier: GPL-2.0-only
#
# Star-Net Ruijie T60G (ZX279131, 512 MiB DDR3, 256 MiB NAND, 4GE + XG-PON)
# Initial bring-up profile: initramfs FIT image for RAM boot over UART.
# NAND flashing is intentionally not enabled until the Denali NAND driver
# and stock partition layout have been validated on hardware.

define Device/ruijie_t60g
  $(Device/zte-xgpon-onu)
  DEVICE_VENDOR := Ruijie
  DEVICE_MODEL := T60G
  DEVICE_DTS := zx279131-ruijie-t60g
  DEVICE_DTS_CONFIG := config-1
  KERNEL_INITRAMFS = kernel-bin | gzip | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd
  KERNEL = kernel-bin | gzip | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb
  DEVICE_PACKAGES := ip-full ethtool mdio-tools mtd ubi-utils nand-utils \
	kmod-zte-zx279131-pon luci-app-t60g-pon \
	luci-base luci-mod-admin-full luci-theme-design luci-theme-bootstrap \
	luci-i18n-base-zh-cn luci-app-firewall luci-i18n-firewall-zh-cn \
	luci-app-package-manager luci-i18n-package-manager-zh-cn \
	luci-proto-ipv6 luci-proto-ppp ppp ppp-mod-pppoe odhcp6c odhcpd-ipv6only \
	rpcd rpcd-mod-luci rpcd-mod-ucode rpcd-mod-file rpcd-mod-iwinfo \
	uhttpd uhttpd-mod-ubus dropbear firewall4 nftables-json dnsmasq
  IMAGES :=
  SUPPORTED_DEVICES += ruijie,t60g
endef
TARGET_DEVICES += ruijie_t60g
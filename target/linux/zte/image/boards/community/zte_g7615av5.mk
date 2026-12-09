# SPDX-License-Identifier: GPL-2.0-only
#
# ZTE ZXHN G7615AV5 (FTTR Wi-Fi 6 master gateway, HW V2.0, vid=104):
#  - ZX279133 (133s, dual Cortex-A53), 512 MiB DDR3L (uniform 32 MiB PON NPU
#    SE-DDR @ 0x91000000 + dedicated 32 MiB Wi-Fi WOE offload @ 0x93000000),
#    256 MiB SPI-NAND (16 MiB raw FIT kernel @ 0x01700000 + 217 MiB shared
#    dynamic UBI @ 0x02700000, preserving u-boot/others/parameter tags/wlan/
#    usercfg/middle read-only).
#  - 1x 2.5G RTL8226B (MDIO0 PHY1, reset gpio1.0) attached via ZX279201A
#    companion switch (SSP0 spi-cpha + 10GBASE-R UNI57 PPU D-19/D-20 offload)
#    + 3x 1G + dual USB xHCI + 16-bit front-panel shift-register LEDs.
#  - Upstream Combo PON (XG-PON/GPON/10G-EPON, GN28L95 BOSA on SoC I2C0).
#  - MediaTek MT7916 DBDC Wi-Fi 6 (192 KiB JFFS2 0x7916 caldata in "wlan")
#    enabled by default via mtwifi (kmod-zte-mt7916-mtwifi + 0-CPU WOE +
#    luci-app-zte-mtwifi); users wishing to switch to open-source mt76
#    (kmod-mt7915e) may deselect kmod-zte-mt7916-mtwifi in menuconfig.

define Device/zte_g7615av5
  $(Device/zte-xgpon-onu-nand-ubi)
  DEVICE_VENDOR := ZTE
  DEVICE_MODEL := ZXHN G7615AV5
  DEVICE_DTS := zx279133-zte-g7615av5
  KERNEL_SIZE := 16384k
  DEVICE_PACKAGES += \
	kmod-zte-zx279201 \
	kmod-leds-zx279133-sr \
	kmod-zte-npu \
	kmod-zte-mt7916-mtwifi \
	luci-app-zte-mtwifi \
	luci-i18n-zte-mtwifi-zh-cn \
	zte-mtwifi-support \
	sing-box-zte-core \
	luci-app-prism-sb \
	etherwake \
	luci-app-wol \
	luci-i18n-wol-zh-cn \
	ddns-go \
	luci-app-ddns-go \
	luci-i18n-ddns-go-zh-cn \
	iboot-payload
  SUPPORTED_DEVICES := zte,g7615av5 zte,zxhn-g7615av5
endef
TARGET_DEVICES += zte_g7615av5

# Second-stage iBoot image.  The vendor U-Boot chainloader loads the FIT in
# the OEM kernel1 slot (0x0170000); iBoot then kexecs the main kernel that
# iboot-payload carries in /boot.  This image deliberately uses a minimal
# package set so the FIT stays below the 16 MiB kernel slot.
define Device/zte_g7615av5_iboot
  DEVICE_VENDOR := ZTE
  DEVICE_MODEL := ZXHN G7615AV5 (iBoot)
  DEVICE_DTS := zx279133-zte-g7615av5
  DEVICE_DTS_DIR := $(DTS_DIR)/zte
  DEVICE_DTS_CONFIG := config-1
  KERNEL_SIZE := 16384k
  KERNEL_INITRAMFS = kernel-bin | gzip | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd
  KERNEL = kernel-bin | gzip | fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb
  DEVICE_PACKAGES := \
	kmod-zte-zx279201 \
	kmod-leds-zx279133-sr \
	zte-iboot \
	iboot-payload
  IMAGES := sysupgrade.bin
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
  SUPPORTED_DEVICES := zte,g7615av5 zte,zxhn-g7615av5
endef
TARGET_DEVICES += zte_g7615av5_iboot

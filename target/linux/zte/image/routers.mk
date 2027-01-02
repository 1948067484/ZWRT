# SPDX-License-Identifier: GPL-2.0-only
#
# ZTE ZX279133 Ethernet / DSA Router Devices
# (SoC-level NPU offload, unified NPU Smart SQM v5 + 16 MiB se-hash, BTTL SEC/TRNG,
# and CPUFreq are enabled across SR1010, SR1010 Max, and PON ONUs)

ZTE_SR1010_COMMON_PACKAGES := \
	zte-fwslot \
	npu-qos luci-app-zte-sqm luci-i18n-zte-sqm-zh-cn \
	kmod-gpio-button-hotplug kmod-zte-rtl8372n \
	kmod-usb-storage-uas kmod-loop \
	dnsmasq-full ip-full firewall4 iperf3 \
	luci-theme-design \
	ppp ppp-mod-pppoe \
	odhcp6c odhcpd-ipv6only \
	openssh-sftp-server \
	f2fsck mkf2fs losetup automount

define Device/zte_zxslc-sr1010
  DEVICE_VENDOR := ZTE
  DEVICE_MODEL := ZXSLC SR1010
  DEVICE_DTS := zx279133-sr1010
  SUPPORTED_DEVICES := zte,zx279133-sr1010
  DEVICE_PACKAGES := $(ZTE_SR1010_COMMON_PACKAGES) \
	zte-sr1010-shared-overlay \
	luci-app-zte-fwslot luci-i18n-zte-fwslot-zh-cn
  IMAGES := $(if $(SR1010_HAS_COMPONENTS),sysupgrade.bin)
  IMAGE/sysupgrade.bin := sr1010-firmware
endef
TARGET_DEVICES += zte_zxslc-sr1010

# Single-system 122 MiB big-UBI layout:
#  - kernel (16 MiB @ 0x600000): self-contained stage-2 + encrypted FIT + 512B
#    version header (H_FS_SIZE=0) built via sr1010-kernel-slot from the backup
#    firmware configured in CONFIG_ZTE_SR1010_BACKUP_BIN (or legacy env vars)
#  - ubi    (106 MiB @ 0x1600000): shared dynamic ubi0:rootfs + ubi0:rootfs_data
define Device/zte_zxslc-sr1010-max
  DEVICE_VENDOR := ZTE
  DEVICE_MODEL := ZXSLC SR1010
  DEVICE_VARIANT := Max
  DEVICE_DTS := zx279133-sr1010-max
  BOARD_NAME := zte_zx279133-sr1010-max
  SUPPORTED_DEVICES := zte,zx279133-sr1010-max
  KERNEL = kernel-bin | lzma | fit lzma $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb \
	$(if $(SR1010_HAS_COMPONENTS),| sr1010-kernel-slot 0x1000000)
  KERNEL_INITRAMFS = kernel-bin | lzma | fit lzma $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd
  KERNEL_SIZE := 16384k
  DEVICE_PACKAGES := $(ZTE_SR1010_COMMON_PACKAGES) \
	mtd ubi-utils nand-utils
  IMAGES := $(if $(SR1010_HAS_COMPONENTS),sysupgrade.bin)
  IMAGE/sysupgrade.bin := sysupgrade-tar | append-metadata
endef
TARGET_DEVICES += zte_zxslc-sr1010-max

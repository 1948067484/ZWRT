ARCH:=aarch64
SUBTARGET:=zx279131
BOARDNAME:=ZX279131 based boards
CPU_TYPE:=cortex-a53
KERNELNAME:=Image dtbs

DEFAULT_PACKAGES += ip-full ethtool mdio-tools mtd ubi-utils nand-utils

define Target/Description
	Build initramfs FIT images for ZTE ZX279131 based GPON/XG-PON ONUs.
endef

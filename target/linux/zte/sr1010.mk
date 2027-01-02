# SPDX-License-Identifier: GPL-2.0-only
# External single backup firmware (default: $(TOPDIR)/sr1010.bin via menuconfig)
# or legacy split stage-2/header templates supplied from user device backup.
# When absent, zte_zxslc-sr1010 and zte_zxslc-sr1010-max degrade gracefully to initramfs.itb only.
SR1010_UBOOT_BIN ?=
SR1010_HEADER_BIN ?=
SR1010_BACKUP_BIN ?=
_SR1010_BACKUP_CFG := $(if $(SR1010_BACKUP_BIN),$(SR1010_BACKUP_BIN),$(if $(filter undefined,$(origin CONFIG_ZTE_SR1010_BACKUP_BIN)),sr1010.bin,$(call qstrip,$(CONFIG_ZTE_SR1010_BACKUP_BIN))))
SR1010_BACKUP_PATH := $(if $(_SR1010_BACKUP_CFG),$(if $(filter /%,$(_SR1010_BACKUP_CFG)),$(_SR1010_BACKUP_CFG),$(TOPDIR)/$(_SR1010_BACKUP_CFG)))
SR1010_HAS_SPLIT := $(if $(and $(wildcard $(SR1010_UBOOT_BIN)),$(wildcard $(SR1010_HEADER_BIN))),1)
SR1010_HAS_BACKUP := $(if $(and $(SR1010_BACKUP_PATH),$(wildcard $(SR1010_BACKUP_PATH))),1)
SR1010_HAS_COMPONENTS := $(or $(SR1010_HAS_SPLIT),$(SR1010_HAS_BACKUP))
SR1010_MKFW_ARGS := $(if $(SR1010_HAS_SPLIT),--header "$(SR1010_HEADER_BIN)" --uboot "$(SR1010_UBOOT_BIN)",--backup "$(SR1010_BACKUP_PATH)")
SR1010_OPENSSL := $(if $(wildcard $(STAGING_DIR_HOST)/bin/openssl),$(STAGING_DIR_HOST)/bin/openssl,openssl)

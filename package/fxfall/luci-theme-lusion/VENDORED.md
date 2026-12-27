# Vendored: luci-theme-lusion

Lusion — glass-style LuCI theme for OpenWrt / ImmortalWrt.

- Upstream: https://github.com/cheneylaw/luci-theme-lusion (Apache-2.0, see `LICENSE`)
- Commit: `6da45e93b67d3b59c87936ce96013d84f65bb9c8` (2026-12-27, "fix(lusion): contain zte-sqm mobile width and wrap IPv6 addresses")
- Version: `0.2.19`
- Taken: 2026-12-27

## Changes against upstream

1. `root/etc/uci-defaults/85_luci-theme-lusion` only registers Lusion and selects it
   when no theme is configured or the legacy Bootstrap default is still active.
   It does not overwrite an existing valid theme choice on upgrade.
2. Removed documentation screenshots, `install.sh`, `scripts/` and upstream Git metadata;
   the firmware build only uses the package Makefile and theme runtime files.

## Notes

- The theme is included in the ZX279133 / SG350H build through
  `.github/workflows/build-sg350h.yml` (`CONFIG_PACKAGE_luci-theme-lusion=y`).
- Fresh installs default to `/luci-static/lusion`; installations that already
  have Design or another valid theme keep their current selection.

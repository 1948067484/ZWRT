# SPDX-License-Identifier: MIT
# Sysupgrade / backup conffiles guard for luci-app-prism-sb.
# Sourced automatically by /sbin/sysupgrade via `include /lib/upgrade`.
# Derived from luci-app-prism's /lib/upgrade/prism.sh (fxfall / lecheng2018).
# Keeps profiles, the font-stripped UI, *.srs rule-sets and a custom core that
# fits on flash, while dropping caches, temp files, embedded fonts and any
# core that the package (singbox-zte-core) or ROM already provides.

prism_sb_upgrade_file_size() {
	local f="${1:-}" sz=""
	[ -f "$f" ] || { printf '0\n'; return 0; }
	if command -v stat >/dev/null 2>&1; then
		sz="$(stat -L -c %s -- "$f" 2>/dev/null || true)"
	fi
	case "$sz" in
		''|*[!0-9]*)
			sz="$(LC_ALL=C ls -Lln -- "$f" 2>/dev/null | awk 'NR == 1 { print $5; exit }' || true)"
			;;
	esac
	case "$sz" in ''|*[!0-9]*) sz=0 ;; esac
	printf '%s\n' "$sz"
}

prism_sb_filter_conffiles() {
	local conffiles="$1"
	[ -n "$conffiles" ] && [ -f "$conffiles" ] || return 0

	local root_pfx="${PRISM_SB_UPGRADE_ROOT:-}"
	local rom_core="${PRISM_SB_UPGRADE_ROM_CORE:-/rom/usr/bin/sing-box-zte}"
	local proc_mtd="${PRISM_SB_UPGRADE_PROC_MTD:-/proc/mtd}"
	local max_core_bytes="${PRISM_SB_UPGRADE_MAX_CORE_BYTES:-20971520}"
	local max_srs_bytes=8388608

	local storage_dir="${PRISM_SB_UPGRADE_STORAGE:-}"
	local core_path="${PRISM_SB_UPGRADE_CORE_PATH:-}"
	local core_mode="${PRISM_SB_UPGRADE_CORE_MODE:-}"
	local active_profile="${PRISM_SB_UPGRADE_ACTIVE_PROFILE:-}"

	if command -v uci >/dev/null 2>&1; then
		[ -n "$storage_dir" ] || storage_dir="$(uci -q get prism_sb.config.storage_dir 2>/dev/null || true)"
		[ -n "$core_path" ] || core_path="$(uci -q get prism_sb.config.core_path 2>/dev/null || true)"
		[ -n "$core_mode" ] || core_mode="$(uci -q get prism_sb.config.core_mode 2>/dev/null || true)"
		[ -n "$active_profile" ] || active_profile="$(uci -q get prism_sb.config.active_profile 2>/dev/null || true)"
	fi

	storage_dir="${storage_dir:-/etc/prism-sb}"
	storage_dir="/${storage_dir#/}"
	storage_dir="${storage_dir%/}"
	[ -n "$storage_dir" ] || storage_dir="/etc/prism-sb"

	core_path="${core_path:-${storage_dir}/core/sing-box}"
	core_path="/${core_path#/}"

	if [ -n "$active_profile" ]; then
		active_profile="/${active_profile#/}"
		if [ -f "${root_pfx}${active_profile}" ] || [ -L "${root_pfx}${active_profile}" ]; then
			printf '%s\n' "$active_profile" >> "$conffiles"
		fi
	fi

	local has_rom_core=0 has_small_plugin_mtd=0 keep_core=1
	[ -x "$rom_core" ] && has_rom_core=1
	grep -q '"Plugin"' "$proc_mtd" 2>/dev/null && has_small_plugin_mtd=1
	[ "$core_mode" = "bundled" ] && keep_core=0

	local tmp="${conffiles}.prism-sb.$$"
	local line norm rel rel_lc base_lc real_f link_tgt sz
	: > "$tmp"

	sort -u "$conffiles" | while IFS= read -r line; do
		[ -n "$line" ] || continue
		norm="/${line#/}"
		real_f="${root_pfx}${norm}"

		case "$norm" in
			"${core_path}"|"${storage_dir}/core/"*)
				[ "$norm" = "$core_path" ] || continue
				[ "$keep_core" -eq 1 ] || continue
				[ "$has_rom_core" -eq 0 ] || continue
				[ "$has_small_plugin_mtd" -eq 0 ] || continue
				if [ -L "$real_f" ]; then
					link_tgt="$(readlink "$real_f" 2>/dev/null || true)"
					case "$link_tgt" in
						/tmp/*|/var/*) continue ;;
					esac
				fi
				sz="$(prism_sb_upgrade_file_size "$real_f")"
				[ "$sz" -gt 0 ] && [ "$sz" -le "$max_core_bytes" ] || continue
				printf '%s\n' "$line" >> "$tmp"
				continue
				;;
		esac

		case "$norm" in
			"${storage_dir}/"*)
				rel="${norm#"${storage_dir}"/}"
				rel_lc="$(printf '%s' "$rel" | tr 'A-Z' 'a-z')"
				base_lc="${rel_lc##*/}"

				case "$rel_lc" in
					store/*|*/cache.db|*/cache.db-*|cache.db|cache.db-*)
						continue
						;;
				esac

				case "$base_lc" in
					*.tmp|*.tmp.*|*.bak|*.old|*.part|.prism_sb_core*|.ds_store)
						continue
						;;
				esac

				case "$rel_lc" in
					ui/*)
						case "$base_lc" in
							*.woff2|*.woff|*.ttf|*.otf) continue ;;
						esac
						;;
					geodata/*)
						case "$base_lc" in
							*.srs)
								sz="$(prism_sb_upgrade_file_size "$real_f")"
								[ "$sz" -gt 0 ] && [ "$sz" -le "$max_srs_bytes" ] || continue
								;;
							*)
								continue
								;;
						esac
						;;
				esac
				;;
		esac

		printf '%s\n' "$line" >> "$tmp"
	done

	mv -f "$tmp" "$conffiles"
}

append sysupgrade_init_conffiles prism_sb_filter_conffiles

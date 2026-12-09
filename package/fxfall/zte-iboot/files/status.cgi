#!/bin/sh
# Lightweight JSON status for the iBoot web UI.

json_header() {
	printf 'Content-Type: application/json\r\n'
	printf 'Cache-Control: no-store\r\n'
	printf '\r\n'
}

esc() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n\r\t' '   '
}

board="$(cat /tmp/sysinfo/board_name 2>/dev/null || cat /proc/device-tree/model 2>/dev/null || echo unknown)"
main=""
if [ -s /boot/Image.gz ]; then
	main="$(wc -c < /boot/Image.gz | tr -d ' ') bytes"
elif [ -s /mnt/rootfs/boot/Image.gz ]; then
	main="$(wc -c < /mnt/rootfs/boot/Image.gz | tr -d ' ') bytes (UBI)"
fi
kmtd="$(grep '"kernel"' /proc/mtd 2>/dev/null | head -n1 | tr '\n' ' ')"
ubi="$(ubinfo -a 2>/dev/null | tr '\n' '|' | cut -c1-300)"
uptime="$(cut -d' ' -f1 /proc/uptime 2>/dev/null)"
log="$(tail -n 12 /tmp/iboot-upgrade.log 2>/dev/null | tr '\n' '|')"

json_header
printf '{"ok":true,"board":"%s","iboot":"1.0","main_kernel":"%s","kernel_mtd":"%s","ubi_volumes":"%s","uptime":"%s","log_tail":"%s"}\n' \
	"$(esc "$board")" "$(esc "$main")" "$(esc "$kmtd")" "$(esc "$ubi")" "$(esc "$uptime")" "$(esc "$log")"

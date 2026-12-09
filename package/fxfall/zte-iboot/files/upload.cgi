#!/bin/sh
# Raw-body firmware upload for the iBoot web UI.
# The browser sends application/octet-stream, not multipart, so this stays
# dependency-free and works with BusyBox tools.

FILE=/tmp/iboot-firmware.tar
LIST=/tmp/iboot-firmware.list
LOG=/tmp/iboot-upgrade.log

json_header() {
	printf 'Content-Type: application/json\r\n'
	printf 'Cache-Control: no-store\r\n'
	printf '\r\n'
}

fail() {
	json_header
	printf '{"ok":false,"error":"%s"}\n' "$1"
	exit 0
}

[ "$REQUEST_METHOD" = "POST" ] || fail "POST required"

len="${CONTENT_LENGTH:-0}"
case "$len" in
	''|*[!0-9]*) fail "bad Content-Length" ;;
esac
[ "$len" -gt 1048576 ] || fail "file too small"
[ "$len" -lt 104857600 ] || fail "file too large"

cat > "$FILE" || fail "cannot write $FILE"
size="$(wc -c < "$FILE" | tr -d ' ')"
[ "$size" -ge "$len" ] || fail "short upload ($size/$len)"

# Accept both plain sysupgrade tar and .tar.gz.
if ! tar tf "$FILE" > "$LIST" 2>/dev/null; then
	tar tzf "$FILE" > "$LIST" 2>/dev/null || fail "not a tar/tar.gz image"
fi
grep -q '^sysupgrade-' "$LIST" || fail "missing sysupgrade-* directory"
grep -q '/kernel$' "$LIST" || fail "missing kernel in image"
grep -q '/root$' "$LIST" || fail "missing root in image"

json_header
printf '{"ok":true,"message":"uploaded %s bytes, starting sysupgrade"}\n' "$size"

# Run sysupgrade after the response has a chance to flush.  sysupgrade
# writes the iBoot FIT to the kernel slot and the rootfs to UBI.
(
	sleep 1
	sysupgrade -n -v "$FILE" > "$LOG" 2>&1
) &
exit 0

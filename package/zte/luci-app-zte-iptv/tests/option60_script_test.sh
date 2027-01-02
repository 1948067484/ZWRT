#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Regression test for PR #1001 script_option60() validation & BusyBox kill compatibility.
set -eu

HERE="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)"
CTL="$HERE/../root/usr/sbin/zte-iptv-ctl"

sh -n "$CTL"

# 1. BusyBox kill parses only one -SIG option and fails on "--" with "invalid number '--'".
if grep -n 'kill -KILL --' "$CTL"; then
	echo "FAIL: BusyBox-incompatible 'kill -KILL --' found in zte-iptv-ctl" >&2
	exit 1
fi

# 2. Verify script_option60() hex/size/newline/timeout behavior using extracted function.
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

mkdir -p "$TMP/bin" "$TMP/etc/zte-iptv"
chmod 700 "$TMP/etc/zte-iptv"

# Mock ls -nd to return root (uid 0) and preserve real mode string from chmod;
# mock setsid for macOS hosts lacking util-linux setsid.
cat > "$TMP/bin/setsid" <<'EOF'
#!/bin/sh
exec "$@"
EOF
cat > "$TMP/bin/ls" <<'EOF'
#!/bin/sh
/bin/ls "$@" | awk '{sub(/[@+.]$/, "", $1); $3=0; print}'
EOF
chmod +x "$TMP/bin/setsid" "$TMP/bin/ls"

awk '/^script_option60\(\) \(/,/^\)/ { print }' "$CTL" \
	| sed -e "s|dir=/etc/zte-iptv|dir='$TMP/etc/zte-iptv'|" \
	      -e "s|sleep 5;|sleep 1;|" > "$TMP/fn.sh"

run_case() {
	local body="$1" mode="${2:-700}"
	printf '#!/bin/sh\n%s\n' "$body" > "$TMP/etc/zte-iptv/option60.sh"
	chmod "$mode" "$TMP/etc/zte-iptv/option60.sh"
	PATH="$TMP/bin:$PATH" sh -c ". '$TMP/fn.sh'; script_option60"
}

# Valid hex with optional single trailing newline
out="$(run_case "printf '43544349505456\n'")"
[ "$out" = "43544349505456" ] || { echo "FAIL valid trailing NL: got '$out'" >&2; exit 1; }

out="$(run_case "printf 'deadbeef'")"
[ "$out" = "deadbeef" ] || { echo "FAIL valid no NL: got '$out'" >&2; exit 1; }

# 255-byte (510 hex chars) max RFC 2132 Option 60 payload + trailing NL
hex255="$(awk 'BEGIN{for(i=0;i<255;i++) printf "ab"}')"
out="$(run_case "printf '%s\n' '$hex255'")"
[ "$out" = "$hex255" ] || { echo "FAIL max 255B payload" >&2; exit 1; }

# Reject 256-byte (512 hex chars) payload
hex256="${hex255}cd"
if run_case "printf '%s' '$hex256'" >/dev/null 2>&1; then
	echo "FAIL 256B payload must be rejected" >&2; exit 1
fi

# Reject odd hex length, non-hex, empty, double trailing newline, embedded newline, bad mode
for bad in \
	"printf 'abc'" \
	"printf '0x3c:4354'" \
	"printf ''" \
	"printf 'abcd\n\n'" \
	"printf 'ab\ncd'" \
	"exit 1"
do
	if run_case "$bad" >/dev/null 2>&1; then
		echo "FAIL bad input accepted: $bad" >&2; exit 1
	fi
done

if run_case "printf 'abcd'" 755 >/dev/null 2>&1; then
	echo "FAIL mode 0755 must be rejected" >&2; exit 1
fi

# Timeout watchdog must terminate hung script
if run_case "sleep 10; printf 'abcd'" >/dev/null 2>&1; then
	echo "FAIL hung script must time out" >&2; exit 1
fi

echo "PASS option60_script_test: BusyBox kill guard, validation & timeout verified"

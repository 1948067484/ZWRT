#!/bin/sh
printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n'
printf '{"ok":true,"message":"booting main kernel"}\n'
( sleep 1; /usr/sbin/iboot-boot > /tmp/iboot-boot.log 2>&1 ) &
exit 0

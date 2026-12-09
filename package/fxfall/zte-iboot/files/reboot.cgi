#!/bin/sh
printf 'Content-Type: application/json\r\nCache-Control: no-store\r\n\r\n'
printf '{"ok":true,"message":"rebooting"}\n'
( sleep 1; reboot ) &
exit 0

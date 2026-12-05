#!/bin/sh
# SPDX-License-Identifier: MIT
# tuned [script] hook (balanced: NetworkManager policy): Wi-Fi power save for this profile.
# tuned only runs scripts that live inside a profile directory, so each
# gts9 profile carries this two-line shim around the shared helper.
case $1 in
start) exec /usr/libexec/gts9-wifi-powersave nm ;;
stop) exec /usr/libexec/gts9-wifi-powersave nm ;;
esac
exit 0

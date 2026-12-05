#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Shrink the tablet's UFS swapfile (/swapfile, 9 GiB) to 4 GiB.  zram (9.7 GiB
# uncompressed, priority 100) is the swap tier that is actually used; the
# swapfile (priority -1) is the backstop below it.  Runs on the tablet as
# root over ssh; the fstab line (/swapfile none swap sw 0 0) is not changed.
#
# Method: swapoff; truncate the dd-written file to the new size (keeps the
# already-allocated, hole-free blocks, so nothing is rewritten); fall back to
# dd from /dev/zero if the result is not fully allocated; chmod 600; mkswap
# with the old UUID; swapon -a (fstab options).  If anything fails after
# swapoff, the old file is re-enabled when it is still intact.
#
# Usage: scripts/gts9-resize-swapfile.sh [-n|--dry-run] [SIZE_MIB]   (default 4096)
#
# systemd-oomd's SwapUsedLimit=85% (overlay-systemd/etc/systemd/oomd.conf.d/
# 20-gts9.conf) is a share of total swap: with 9.7 + 4 GiB it acts after
# ~11.6 GiB of swap use (was ~16.3 GiB with 9.7 + 9 GiB).
#
# Environment (same as scripts/push-overlay.sh; no credentials live here):
#   GTS9_HOST         ssh destination        (default: x716b@172.16.42.1)
#   GTS9_KNOWN_HOSTS  UserKnownHostsFile     (default: ssh's own)
#   GTS9_SSH_OPTS     extra ssh options, word-split
#   GTS9_SUDO_PASS    if set, fed to "sudo -S" on the tablet; otherwise sudo
#                     must be passwordless or ssh -t lets sudo prompt
set -euo pipefail

host=${GTS9_HOST:-x716b@172.16.42.1}
ssh_opts=(-o BatchMode=yes)
[ -n "${GTS9_KNOWN_HOSTS:-}" ] && ssh_opts+=(-o "UserKnownHostsFile=$GTS9_KNOWN_HOSTS")
# shellcheck disable=SC2206 # intentional word splitting of user-supplied options
[ -n "${GTS9_SSH_OPTS:-}" ] && ssh_opts+=($GTS9_SSH_OPTS)

# shellcheck disable=SC2029 # $cmd is quoted with %q for the remote shell on purpose
as_root() {
	local cmd=$1
	if [ -n "${GTS9_SUDO_PASS:-}" ]; then
		printf '%s\n' "$GTS9_SUDO_PASS" |
			ssh "${ssh_opts[@]}" "$host" "sudo -S -p '' sh -c $(printf %q "$cmd")"
	elif ssh "${ssh_opts[@]}" "$host" 'sudo -n true' 2>/dev/null; then
		ssh "${ssh_opts[@]}" "$host" "sudo sh -c $(printf %q "$cmd")"
	else
		ssh -t "${ssh_opts[@]/BatchMode=yes/BatchMode=no}" "$host" "sudo sh -c $(printf %q "$cmd")"
	fi
}

dry=0 size_mib=4096
while [ $# -gt 0 ]; do
	case $1 in
	-n|--dry-run) dry=1 ;;
	-h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	''|*[!0-9]*) echo "unknown argument: $1" >&2; exit 2 ;;
	*) size_mib=$1 ;;
	esac
	shift
done
[ "$size_mib" -ge 1024 ] || { echo "refusing a swapfile under 1 GiB" >&2; exit 2; }

remote=$(cat <<'EOF'
set -eu
DRY=@DRY@ SIZE_MIB=@SIZE@
f=/swapfile
want=$((SIZE_MIB * 1024 * 1024))

grep -qE '^/swapfile[[:space:]]+[^[:space:]]+[[:space:]]+swap[[:space:]]' /etc/fstab ||
	{ echo "no /swapfile swap line in /etc/fstab; not touching it" >&2; exit 1; }
echo "fstab: $(grep -E '^/swapfile[[:space:]]' /etc/fstab)"
[ -f "$f" ] || { echo "$f does not exist" >&2; exit 1; }
fstype=$(findmnt -no FSTYPE -T "$f")
[ "$fstype" = ext4 ] || { echo "$f is on $fstype, expected ext4" >&2; exit 1; }

cur=$(stat -c %s "$f")
echo "current: $((cur / 1048576)) MiB, target: $SIZE_MIB MiB"
if [ "$cur" -eq "$want" ]; then
	echo "already $SIZE_MIB MiB; nothing to do"
	exit 0
fi
[ "$cur" -gt "$want" ] || { echo "only shrinking is supported here" >&2; exit 1; }

used=$(swapon --show=NAME,USED --bytes --noheadings | awk -v f="$f" '$1 == f { print $2 }')
used=${used:-0}
avail=$(awk '/^MemAvailable:/ { print $2 * 1024 }' /proc/meminfo)
echo "in use on $f: $((used / 1048576)) MiB, MemAvailable: $((avail / 1048576)) MiB"
if [ "$used" -gt $((avail / 2)) ]; then
	echo "too much swapped out to $f to swapoff safely now; close apps and retry" >&2
	exit 1
fi
uuid=$(blkid -o value -s UUID "$f" 2>/dev/null || true)

if [ "$DRY" = 1 ]; then
	echo "would run: swapoff $f; truncate -s $want $f (dd fallback); chmod 600 $f;"
	echo "           mkswap ${uuid:+-U $uuid }$f; swapon -a"
	exit 0
fi

active=0
swapon --show=NAME --noheadings | grep -qx "$f" && active=1
shrunk=0
restore() {
	if [ "$active" = 1 ] && [ "$shrunk" = 0 ] &&
	   ! swapon --show=NAME --noheadings | grep -qx "$f"; then
		echo "re-enabling the untouched old swapfile" >&2
		swapon "$f" || true
	fi
}
trap restore EXIT

if [ "$active" = 1 ]; then
	echo "swapoff $f"
	swapoff "$f"
fi
shrunk=1
truncate -s "$want" "$f"
alloc=$(( $(stat -c %b "$f") * $(stat -c %B "$f") ))
if [ "$alloc" -lt "$want" ]; then
	echo "file is sparse after truncate ($((alloc / 1048576)) MiB allocated); rewriting with dd"
	rm -f "$f"
	dd if=/dev/zero of="$f" bs=1M count="$SIZE_MIB" conv=fsync status=none
fi
chown root:root "$f"
chmod 600 "$f"
if [ -n "$uuid" ]; then mkswap -U "$uuid" "$f" >/dev/null; else mkswap "$f" >/dev/null; fi
swapon -a
trap - EXIT
echo "done:"
swapon --show
echo "filefrag: $(filefrag "$f" | sed 's/.*: //')"
echo "revert (9 GiB): sudo swapoff $f && sudo rm $f && sudo dd if=/dev/zero of=$f bs=1M count=9216 conv=fsync && sudo chmod 600 $f && sudo mkswap ${uuid:+-U $uuid }$f && sudo swapon -a"
EOF
)
remote=${remote//@DRY@/$dry}
remote=${remote//@SIZE@/$size_mib}

echo "== $host$([ "$dry" = 1 ] && echo ' (dry run)')"
as_root "$remote"

#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Push the device overlays to a running tablet over SSH and reload what
# reads them.  Overlays are applied in the same order the rootfs builders
# use, later ones winning on conflicting paths:
#   overlay-common  overlay-systemd  overlay-internal  overlay-kde
#
# Usage: scripts/push-overlay.sh [-n|--dry-run] [--no-reload] [OVERLAY...]
#   -n, --dry-run  stage, then list what would change on the tablet
#                  (rsync --checksum --itemize-changes); nothing is written
#                  outside the staging dir in the remote user's /tmp
#   --no-reload    install files but skip daemon-reload/udev/sysctl/tmpfiles
#   OVERLAY        overlay names (default: the four above), e.g. overlay-kde
#
# Environment (no credentials live in this file):
#   GTS9_HOST         ssh destination        (default: x716b@172.16.42.1)
#   GTS9_KNOWN_HOSTS  UserKnownHostsFile     (default: ssh's own)
#   GTS9_SSH_OPTS     extra ssh options, word-split (e.g. "-i ~/.ssh/tab")
#   GTS9_SUDO_PASS    if set, fed to "sudo -S" on the tablet; otherwise sudo
#                     must be passwordless or the command is run with ssh -t
#                     so sudo can prompt on your terminal
#
# Files are installed root-owned (rsync runs as root without -o/-g) and only
# the executable bit is carried over (--executability); existing directories
# keep their owner, mode and mtime.  Symlinks (e.g. /dev/null masks) are
# copied as symlinks.  Nothing is deleted on the tablet: removing a file from
# an overlay does not remove it live.
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
host=${GTS9_HOST:-x716b@172.16.42.1}
dry_run=0
reload=1
overlays=()

while [ $# -gt 0 ]; do
	case $1 in
	-n|--dry-run) dry_run=1 ;;
	--no-reload) reload=0 ;;
	-h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	-*) echo "unknown option: $1" >&2; exit 2 ;;
	*) overlays+=("${1#rootfs/}") ;;
	esac
	shift
done
[ ${#overlays[@]} -gt 0 ] ||
	overlays=(overlay-common overlay-systemd overlay-internal overlay-kde)

for o in "${overlays[@]}"; do
	[ -d "$repo_root/rootfs/$o" ] || { echo "no such overlay: rootfs/$o" >&2; exit 1; }
done

ssh_opts=(-o BatchMode=yes)
[ -n "${GTS9_KNOWN_HOSTS:-}" ] && ssh_opts+=(-o "UserKnownHostsFile=$GTS9_KNOWN_HOSTS")
# shellcheck disable=SC2206 # intentional word splitting of user-supplied options
[ -n "${GTS9_SSH_OPTS:-}" ] && ssh_opts+=($GTS9_SSH_OPTS)
rsh="ssh ${ssh_opts[*]}"

# Merge the overlays locally so later overlays override earlier ones exactly
# like the builders' successive "cp -a overlay/. rootfs/".
merged=$(mktemp -d)
trap 'rm -rf "$merged"' EXIT
chmod 755 "$merged"
for o in "${overlays[@]}"; do
	cp -a "$repo_root/rootfs/$o/." "$merged/"
done
# overlay-internal replaces some overlay-common/overlay-systemd files with
# the internal-storage variants (read-only persist/dsp mounts, no boot-DTB
# writes in gts9wifi-bt-provision, no repartitioning in grow-rootfs).  When
# only a subset of overlays is pushed, re-apply those overrides so the
# microSD variants never land on the internal install (it happened once:
# persist was mounted rw again for two boots).
case " ${overlays[*]} " in
*" overlay-internal "*) ;;
*)
	(cd "$repo_root/rootfs/overlay-internal" && find . ! -type d) |
	while IFS= read -r f; do
		[ -e "$merged/$f" ] || [ -L "$merged/$f" ] || continue
		echo "== keeping the overlay-internal variant of /${f#./}"
		cp -a "$repo_root/rootfs/overlay-internal/$f" "$merged/$f"
	done
	;;
esac
# Repo-only notes are not installed.
find "$merged" -name 'README.gts9' -delete

remote_stage=/tmp/gts9-overlay-stage
echo "== staging ${overlays[*]} -> $host:$remote_stage"
rsync -rlpt --delete -e "$rsh" "$merged/" "$host:$remote_stage/"

# Root-side command runner.  The script text goes over ssh's stdin-free
# argument; with GTS9_SUDO_PASS the password is piped to sudo -S.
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

# No -p/-t: never rewrite the mode or mtime of /, /etc, /usr ... themselves.
sync_flags="-rl --checksum --executability --omit-dir-times --itemize-changes"
if [ "$dry_run" = 1 ]; then
	echo "== dry run: changes that would be made on $host (nothing written)"
	as_root "rsync $sync_flags --dry-run $remote_stage/ /"
	exit 0
fi

echo "== installing onto /"
as_root "rsync $sync_flags $remote_stage/ /"

[ "$reload" = 1 ] || exit 0
echo "== reloading systemd, udev, sysctl, tmpfiles"
# shellcheck disable=SC2016 # expanded by the remote root shell
as_root 'systemctl daemon-reload
udevadm control --reload
sysctl --system >/dev/null
systemd-tmpfiles --create 2>/dev/null || true
for u in $(loginctl list-users --no-legend | cut -d" " -f1); do
	systemctl --user -M "$(id -nu "$u")@" daemon-reload 2>/dev/null || true
done
echo reloaded'
echo "Done. Units/rules are reloaded but not restarted; restart what you changed, or reboot."

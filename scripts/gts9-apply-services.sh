#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
#
# Apply the Wave 2 service trim to a running tablet (the live-system
# counterpart of rootfs/overlay-systemd/usr/lib/systemd/system-preset/
# 80-gts9-trim.preset, which only takes effect on a fresh rootfs's first
# boot).  Idempotent: units already disabled are left alone.  Disables, never
# uninstalls or masks.  Prints every change and the command that reverts it.
#
# Run scripts/push-overlay.sh first (THP tmpfiles, tuned profiles, PPD
# mapping, Waydroid notes, KDE autostart masks).
#
# Usage: scripts/gts9-apply-services.sh [-n|--dry-run] [--power-profiles] [--video]
#   -n, --dry-run      only report what would change
#   --power-profiles   also dnf-install tuned + tuned-ppd and enable them
#                      (KDE battery applet power profiles; needs network)
#   --video            also dnf-install mpv, haruna and clapper
#
# Kept on purpose (user decisions 2026-12-05): tailscaled, cups, avahi-daemon
# (CUPS printer discovery), KDE Connect, zapret, firewalld, chronyd, sshd.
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

dry=0 power=0 video=0
while [ $# -gt 0 ]; do
	case $1 in
	-n|--dry-run) dry=1 ;;
	--power-profiles) power=1 ;;
	--video) video=1 ;;
	-h|--help) sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit 0 ;;
	*) echo "unknown argument: $1" >&2; exit 2 ;;
	esac
	shift
done

# The remote part is plain POSIX sh run as root.  DRY/POWER/VIDEO are
# substituted in; everything else is literal.
remote=$(cat <<'EOF'
set -u
DRY=@DRY@ POWER=@POWER@ VIDEO=@VIDEO@
run() { if [ "$DRY" = 1 ]; then echo "  would run: $*"; else "$@"; fi; }
revert_enable=""
revert_other=""

echo "== services"
for u in ModemManager.service rsyslog.service atd.service nfs-client.target \
	lvm2-monitor.service lvm2-lvmpolld.socket dm-event.socket \
	mdmonitor.service raid-check.timer iscsi-onboot.service \
	iscsi-starter.service iscsid.socket iscsiuio.socket \
	switcheroo-control.service; do
	if ! systemctl cat "$u" >/dev/null 2>&1; then
		echo "  $u: not installed"
		continue
	fi
	st=$(systemctl is-enabled "$u" 2>/dev/null || true)
	act=$(systemctl is-active "$u" 2>/dev/null || true)
	case $st in
	enabled|enabled-runtime)
		echo "  $u: $st/$act -> disabled, stopped"
		run systemctl disable --now --quiet "$u"
		revert_enable="$revert_enable $u"
		;;
	*)
		echo "  $u: already $st/$act"
		;;
	esac
done
# Pulled in by nfs-client.target (auth-rpcgss-module); not enabled itself.
for u in gssproxy.service rpc-statd-notify.service; do
	if [ "$(systemctl is-active "$u" 2>/dev/null)" = active ]; then
		echo "  $u: active (pulled in by nfs-client.target) -> stopped"
		run systemctl stop "$u"
	fi
done

echo "== waydroid (on demand through D-Bus activation)"
if systemctl cat waydroid-container.service >/dev/null 2>&1; then
	act=/usr/share/dbus-1/system-services/id.waydro.Container.service
	if ! grep -qs '^SystemdService=waydroid-container.service' "$act"; then
		echo "  $act missing or changed: NOT disabling waydroid-container (nothing would start it on demand)"
	elif [ "$(systemctl is-enabled waydroid-container.service 2>/dev/null)" = enabled ]; then
		if pgrep -x lxc-start >/dev/null 2>&1; then
			echo "  waydroid-container: an Android session is running -> disabled only (stops at next boot)"
			run systemctl disable --quiet waydroid-container.service
		else
			echo "  waydroid-container: enabled -> disabled, stopped"
			run systemctl disable --now --quiet waydroid-container.service
		fi
		revert_enable="$revert_enable waydroid-container.service"
	else
		echo "  waydroid-container: already $(systemctl is-enabled waydroid-container.service 2>/dev/null)"
	fi
	if [ ! -e /var/lib/waydroid/waydroid.cfg ]; then
		echo "  NOTE: Waydroid is not initialised (/var/lib/waydroid is empty): Android apps"
		echo "        cannot start until 'sudo waydroid init' has downloaded the images"
	fi
fi

echo "== transparent huge pages"
thp=/sys/kernel/mm/transparent_hugepage/enabled
cur=$(sed 's/.*\[\(.*\)\].*/\1/' "$thp")
if [ "$cur" = madvise ]; then
	echo "  already madvise"
else
	echo "  $cur -> madvise (boot setting: /usr/lib/tmpfiles.d/gts9-thp.conf)"
	if [ "$DRY" = 1 ]; then echo "  would write madvise to $thp"; else echo madvise > "$thp"; fi
	revert_other="$revert_other
  echo $cur | sudo tee $thp; sudo rm /usr/lib/tmpfiles.d/gts9-thp.conf"
fi
[ -e /usr/lib/tmpfiles.d/gts9-thp.conf ] ||
	echo "  WARN: gts9-thp.conf not installed; run scripts/push-overlay.sh"

if [ "$POWER" = 1 ]; then
	echo "== power profiles (tuned + tuned-ppd)"
	if [ ! -e /usr/lib/tuned/profiles/gts9-balanced/tuned.conf ]; then
		echo "  gts9 tuned profiles missing: run scripts/push-overlay.sh first" >&2
		[ "$DRY" = 1 ] || exit 1
	fi
	if rpm -q power-profiles-daemon >/dev/null 2>&1; then
		echo "  power-profiles-daemon is installed and conflicts with tuned-ppd; remove it by hand first" >&2
		exit 1
	fi
	if rpm -q tuned tuned-ppd >/dev/null 2>&1; then
		echo "  tuned, tuned-ppd already installed"
	else
		echo "  installing tuned tuned-ppd"
		run dnf -y -q install tuned tuned-ppd
		revert_other="$revert_other
  sudo dnf remove tuned tuned-ppd   (or just: sudo systemctl disable --now tuned-ppd tuned)"
	fi
	# A pre-existing (overlay) %config(noreplace) file wins over the package
	# copy, which rpm then writes as .rpmnew; check that ours is in place.
	if ! grep -qs '^balanced=gts9-balanced' /etc/tuned/ppd.conf ||
	   ! grep -qs '^sleep_interval = 30' /etc/tuned/tuned-main.conf; then
		echo "  WARN: /etc/tuned/ppd.conf or tuned-main.conf is not the gts9 one; re-run scripts/push-overlay.sh" >&2
	fi
	for u in tuned.service tuned-ppd.service; do
		if [ "$(systemctl is-enabled "$u" 2>/dev/null)" != enabled ] ||
		   [ "$(systemctl is-active "$u" 2>/dev/null)" != active ]; then
			echo "  $u -> enabled, started"
			run systemctl enable --now --quiet "$u"
		else
			echo "  $u: already enabled/active"
		fi
	done
	[ "$DRY" = 1 ] || { sleep 2; echo "  active tuned profile: $(tuned-adm active 2>&1 | sed -n 's/^Current active profile: //p')"; }
fi

if [ "$VIDEO" = 1 ]; then
	echo "== video players"
	if rpm -q mpv haruna clapper >/dev/null 2>&1; then
		echo "  mpv haruna clapper already installed"
	else
		echo "  installing mpv haruna clapper"
		run dnf -y -q install mpv haruna clapper
	fi
fi

echo "== revert"
if [ -n "$revert_enable" ]; then
	echo "  sudo systemctl enable --now$revert_enable"
fi
[ -z "$revert_other" ] || printf '%s\n' "$revert_other" | sed '/^$/d'
[ -n "$revert_enable$revert_other" ] || echo "  nothing changed"
EOF
)
remote=${remote//@DRY@/$dry}
remote=${remote//@POWER@/$power}
remote=${remote//@VIDEO@/$video}

echo "== $host$([ "$dry" = 1 ] && echo ' (dry run)')"
as_root "$remote"

#!/usr/bin/env bash
# gts9-perf-snapshot.sh - reproducible performance/power baseline for the
# SM-X716B (Fedora KDE), driven from the HOST over ssh.
#
# Usage: scripts/gts9-perf-snapshot.sh OUTDIR [--sections a,b,c] [--host user@ip]
# Sections (default: all, in this order):
#   meta memory boot psi wakeups idle_power gpu video storage net
#
# Environment:
#   GTS9_SUDO_PASS   sudo password on the tablet (sent over ssh stdin, never
#                    written anywhere). Unset: prompt on a tty, else sudo -n.
#   GTS9_HOST        default x716b@172.16.42.1
#   GTS9_SETTLE=180 GTS9_SAMPLE=300 GTS9_BRIGHT_PCT=50   idle_power timing/brightness
#   GTS9_IDLE_PHASES="on off"   idle_power phases; "off" = screen-off only
#                    (A/B runs of one setting, e.g. Wi-Fi power save)
#   GTS9_FIO_RUNTIME=15   seconds per fio job
#   GTS9_UNLOCK=1    gpu/video may unlock a locked Plasma session (loginctl
#                    unlock-session) so windows are visible; it is re-locked after.
#
# Every setting the script changes (charger input_disable, brightness, DPMS,
# lock state, inhibitors, the processes it starts, the fio file) is restored by
# a trap on the tablet side and once more from the host on exit. idle_power also
# arms a transient systemd timer that writes input_disable=0 even if the ssh link
# dies. Output: one directory per section plus SUMMARY.txt. MAC addresses are
# redacted from every saved file; SSIDs are never saved.
set -euo pipefail

ALL_SECTIONS="meta memory boot psi wakeups idle_power gpu video storage net"
usage() { sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; exit "${1:-0}"; }

OUT=""; SECTIONS="$ALL_SECTIONS"; HOST="${GTS9_HOST:-x716b@172.16.42.1}"
while [ $# -gt 0 ]; do
	case "$1" in
	--sections) SECTIONS="${2//,/ }"; shift 2 ;;
	--sections=*) SECTIONS="${1#*=}"; SECTIONS="${SECTIONS//,/ }"; shift ;;
	--host) HOST="$2"; shift 2 ;;
	-h|--help) usage 0 ;;
	-*) echo "unknown option $1" >&2; usage 2 ;;
	*) [ -z "$OUT" ] || usage 2; OUT="$1"; shift ;;
	esac
done
[ -n "$OUT" ] || usage 2
for s in $SECTIONS; do
	case " $ALL_SECTIONS " in *" $s "*) ;; *) echo "unknown section: $s" >&2; exit 2 ;; esac
done
mkdir -p "$OUT"

if [ -z "${GTS9_SUDO_PASS+x}" ] && [ -t 0 ]; then
	read -r -s -p "tablet sudo password (empty = sudo -n): " GTS9_SUDO_PASS; echo
fi
PASS="${GTS9_SUDO_PASS:-}"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=4 "$HOST")
RW=/var/tmp/gts9-perf
ENVFWD=""
for v in GTS9_SETTLE GTS9_SAMPLE GTS9_BRIGHT_PCT GTS9_IDLE_PHASES GTS9_FIO_RUNTIME GTS9_UNLOCK GTS9_WLAN; do
	if [ -n "${!v:-}" ]; then ENVFWD+="$v=$(printf %q "${!v}") "; fi
done

remote() { printf '%s\n' "$PASS" | "${SSH[@]}" "${ENVFWD}bash $RW/remote.sh $1"; }

host_restore() {
	local rc=$?
	trap - EXIT INT TERM
	echo "[host] restoring tablet state" >&2
	remote restore >&2 || echo "[host] WARNING: remote restore failed - check input_disable/brightness by hand" >&2
	exit "$rc"
}

"${SSH[@]}" "mkdir -p $RW && cat > $RW/remote.sh" < <(sed -n '/^#__REMOTE_BEGIN__$/,$p' "$0")
trap host_restore EXIT
trap 'exit 130' INT TERM

redact() { # MAC/BSSID-shaped strings, in every saved text file
	grep -rIlE '([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}' "$1" 2>/dev/null | while read -r f; do
		sed -i -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/xx:xx:xx:xx:xx:xx/g' "$f"
	done || true
}

FAILED=""
for s in $SECTIONS; do
	echo "[host] === $s ($(date +%T))" >&2
	rc=0; remote "$s" > "$OUT/$s.log" 2>&1 || rc=$?
	rm -rf "${OUT:?}/$s"
	"${SSH[@]}" "tar -C $RW/out -cf - $s 2>/dev/null; rm -rf $RW/out/$s" | tar -C "$OUT" -xf - || true
	if [ -d "$OUT/$s" ]; then mv "$OUT/$s.log" "$OUT/$s/run.log"; fi
	redact "$OUT"
	if [ "$rc" != 0 ]; then FAILED+="$s(rc=$rc) "; echo "[host] $s failed rc=$rc" >&2; fi
done

{
	echo "gts9-perf-snapshot $(date -Is) host=$HOST sections: $SECTIONS"
	if [ -n "$FAILED" ]; then echo "FAILED: $FAILED"; fi
	for s in $ALL_SECTIONS; do   # every section present in OUT, also from earlier runs
		[ -d "$OUT/$s" ] || continue
		echo; echo "## $s"
		cat "$OUT/$s/summary.txt" 2>/dev/null || echo "(no summary)"
	done
} > "$OUT/SUMMARY.txt"
redact "$OUT"
cat "$OUT/SUMMARY.txt"
exit 0

#__REMOTE_BEGIN__
#!/bin/bash
# Tablet-side half of gts9-perf-snapshot.sh (copied to /var/tmp/gts9-perf).
# Usage: remote.sh SECTION|restore ; first stdin line = sudo password.
set -u
IFS= read -r SUDOPW || SUDOPW=
exec </dev/null
SEC=${1:?section}
W=/var/tmp/gts9-perf; ST=$W/state; C=$W/cache; O=$W/out/$SEC
mkdir -p "$ST" "$C"
if [ "$SEC" != restore ]; then rm -rf "$O"; mkdir -p "$O"; cd "$O"; fi
KNOB=/sys/bus/i2c/devices/2-0049/input_disable
BAT=/sys/class/power_supply/sm5714-battery
USBPSY=/sys/class/power_supply/sm5714-usb
GPU=/sys/class/devfreq/3d00000.gpu
BL=$(ls -d /sys/class/backlight/* 2>/dev/null | head -1)
WLAN=${GTS9_WLAN:-wlp1s0}
FIOF=/var/tmp/gts9-perf-fio.bin

S() { if [ -n "$SUDOPW" ]; then printf '%s\n' "$SUDOPW" | sudo -S -p '' "$@"; else sudo -n "$@"; fi; }
export XDG_RUNTIME_DIR=/run/user/$(id -u)
export DBUS_SESSION_BUS_ADDRESS=unix:path=$XDG_RUNTIME_DIR/bus
WAYLAND_DISPLAY=$(cd "$XDG_RUNTIME_DIR" && ls -1 2>/dev/null | grep -E '^wayland-[0-9]+$' | head -1)
export WAYLAND_DISPLAY
kd() { timeout 20 kscreen-doctor "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
OUTPUT=$(kd -o | awk '/^Output:/{print $3; exit}')
bright_pct() { kd -o | sed -n 's/.*set to \([0-9]*\)%.*/\1/p' | head -1; }
dpms_state() { kd --dpms show | awk '{print $NF; exit}'; }
ss_call() { busctl --user call org.freedesktop.ScreenSaver /org/freedesktop/ScreenSaver org.freedesktop.ScreenSaver "$@" >/dev/null 2>&1; }
session_id() { loginctl show-user "$(id -u)" -p Display --value 2>/dev/null; }
locked() { loginctl show-session "$(session_id)" -p LockedHint --value 2>/dev/null; }
log() { echo "[$(date +%T)] $*" >&2; }
sumline() { echo "$*" >> "$O/summary.txt"; }
maxtemp() { cat /sys/class/thermal/thermal_zone*/temp 2>/dev/null | sort -n | tail -1 | awk '{print $1/1000}'; }

restore() {
	if [ -r "$KNOB" ] && [ "$(cat "$KNOB")" != 0 ]; then
		S sh -c "echo 0 > $KNOB" && log "restore: input_disable -> 0"
	fi
	S systemctl stop gts9-perf-failsafe.timer gts9-perf-failsafe.service >/dev/null 2>&1 || true
	systemctl --user stop gts9-perf-firefox.scope >/dev/null 2>&1 || true
	for f in "$ST"/*.pid; do
		[ -f "$f" ] || continue
		p=$(cat "$f"); kill -- "-$p" 2>/dev/null || kill "$p" 2>/dev/null || true
		rm -f "$f"
	done
	if [ -f "$ST/brightness_pct" ]; then
		kd "output.$OUTPUT.brightness.$(cat "$ST/brightness_pct")" >/dev/null
		log "restore: brightness -> $(cat "$ST/brightness_pct")%"; rm -f "$ST/brightness_pct"
	fi
	if [ -f "$ST/relock" ]; then
		S loginctl lock-session "$(session_id)" && log "restore: session re-locked"; rm -f "$ST/relock"
	fi
	if [ -f "$ST/dpms" ]; then
		sleep 1; kd --dpms "$(cat "$ST/dpms")" >/dev/null; log "restore: dpms -> $(cat "$ST/dpms")"; rm -f "$ST/dpms"
	fi
	rm -f "$FIOF" "$C/upload.bin"
	return 0
}
trap 'rc=$?; restore; exit $rc' EXIT
trap 'exit 130' INT TERM HUP

# Screen on, idle inhibited (PowerDevil dim/DPMS/suspend), original state saved.
screen_on() { # seconds-to-hold  brightness-pct
	[ -f "$ST/dpms" ] || dpms_state > "$ST/dpms"
	[ -f "$ST/brightness_pct" ] || bright_pct > "$ST/brightness_pct"
	setsid kde-inhibit --power --screenSaver sleep "$1" >/dev/null 2>&1 &
	echo $! > "$ST/inhibit.pid"
	kd --dpms on >/dev/null; ss_call SimulateUserActivity; sleep 2
	kd "output.$OUTPUT.brightness.$2" >/dev/null; sleep 2
}
unlock_session() {
	if [ "$(locked)" = yes ] && [ "${GTS9_UNLOCK:-1}" = 1 ]; then
		S loginctl unlock-session "$(session_id)" && touch "$ST/relock" && log "session unlocked for the test"
		sleep 3
	fi
}

# Refuse GPU/compositor tests on a wedged GPU (msm hangcheck since boot, or
# kwin_wayland stuck in D state): they would only hang on kscreen-doctor/KWin.
gpu_ok() {
	if S dmesg 2>/dev/null | grep -q 'hangcheck detected gpu lockup'; then
		sumline "SKIPPED: msm hangcheck/GPU lockup already in dmesg this boot - reboot first"; log "GPU lockup in dmesg"; return 1
	fi
	if ps -C kwin_wayland -o stat= | grep -q D; then
		sumline "SKIPPED: kwin_wayland in D state"; log "kwin_wayland in D state"; return 1
	fi
	return 0
}

# trans_stat -> "freq_hz ms" lines
ts_read() { awk '/^[ *]*[0-9]+:/{gsub(/\*/,""); f=$1; sub(":","",f); print f, $NF}' "$GPU/trans_stat"; }
ts_delta() { # before after label -> CSV + summary line
	awk -v L="$3" 'NR==FNR{a[$1]=$2; next} {d=$2-a[$1]; f[FNR]=$1; t[FNR]=d; T+=d; n=FNR}
	END{out=L "_gpu_residency.csv"; print "freq_mhz,ms,pct" > out;
	    for(i=1;i<=n;i++){ if(t[i]<0)t[i]=0; p=(T>0)?100*t[i]/T:0; printf "%d,%d,%.1f\n", f[i]/1e6, t[i], p >> out; avg+=f[i]/1e6*t[i]; if(p>=1) s=s sprintf("%d:%.0f%% ", f[i]/1e6, p)}
	    printf "gpu_%s: avg %.0f MHz over %d ms; residency %s\n", L, (T>0)?avg/T:0, T, s}' "$1" "$2"
}

# ---------------------------------------------------------------- sections
sec_meta() {
	{
		echo "date=$(date -Is)"; echo "uname=$(uname -a)"
		echo "os=$(. /etc/os-release; echo "$PRETTY_NAME")"
		echo "cmdline=$(cat /proc/cmdline)"
		echo "kconfig_sha256=$(zcat /proc/config.gz 2>/dev/null | sha256sum | cut -d' ' -f1)"
		echo "uptime_s=$(cut -d' ' -f1 /proc/uptime)"; echo "loadavg=$(cat /proc/loadavg)"
		echo "backlight_raw=$(cat "$BL/brightness")/$(cat "$BL/max_brightness")"
		echo "kwin_brightness=$(kd -o | grep -a 'Brightness control' | sed 's/^[[:space:]]*//')"
		echo "dpms=$(dpms_state)"; echo "session_locked=$(locked)"
		for k in status capacity current_now current_avg voltage_now voltage_ocv temp; do
			echo "bat_$k=$(cat "$BAT/$k" 2>/dev/null)"; done
		echo "usb_online=$(cat "$USBPSY/online" 2>/dev/null) usb_type=$(cat "$USBPSY/usb_type" 2>/dev/null)"
		echo "input_disable=$(cat "$KNOB" 2>/dev/null) fast_charge=$(cat /sys/bus/i2c/devices/2-0049/fast_charge 2>/dev/null)"
		echo "power_profile=$(powerprofilesctl get 2>/dev/null || tuned-adm active 2>/dev/null || echo none)"
		for p in /sys/devices/system/cpu/cpufreq/policy*; do
			echo "cpufreq_$(basename "$p")=cpus:$(tr ' ' , < "$p/related_cpus") gov:$(cat "$p/scaling_governor") cur:$(cat "$p/scaling_cur_freq") min:$(cat "$p/scaling_min_freq") max:$(cat "$p/scaling_max_freq")"
		done
		for d in /sys/class/devfreq/*; do
			echo "devfreq_$(basename "$d")=gov:$(cat "$d/governor") cur:$(cat "$d/cur_freq") min:$(cat "$d/min_freq") max:$(cat "$d/max_freq")"
		done
		echo "zram=$(cat /sys/block/zram0/comp_algorithm 2>/dev/null) disksize=$(cat /sys/block/zram0/disksize 2>/dev/null)"
		for k in vm.swappiness vm.page-cluster vm.watermark_scale_factor vm.dirty_ratio kernel.sched_autogroup_enabled; do
			echo "$k=$(sysctl -n "$k" 2>/dev/null)"; done
		echo "wlan_power_save=$(iw dev "$WLAN" get power_save 2>/dev/null | awk '{print $NF}')"
	} > meta.txt
	{ echo "zone,type,temp_mC"; for z in /sys/class/thermal/thermal_zone*; do
		echo "$(basename "$z"),$(cat "$z/type"),$(cat "$z/temp" 2>/dev/null)"; done; } > thermal.csv
	rpm -q kernel-core mesa-dri-drivers mesa-vulkan-drivers kwin plasma-workspace firefox systemd > packages.txt 2>&1
	systemctl --failed --no-legend > failed_units.txt 2>&1
	grep -E '^(uname|kconfig_sha256|uptime_s|backlight_raw|dpms|session_locked|bat_status|bat_capacity|bat_temp|power_profile|zram)=' meta.txt >> summary.txt
	sumline "thermal_max_C=$(awk -F, 'NR>1&&$3!=""{if($3>m){m=$3;t=$2}}END{printf "%.1f (%s)", m/1000, t}' thermal.csv)"
	sumline "failed_units=$(wc -l < failed_units.txt)"
}

sec_psi() {
	for r in cpu memory io irq; do
		[ -r /proc/pressure/$r ] || continue
		echo "== $r"; cat /proc/pressure/$r
	done > pressure.txt
	cat /sys/fs/cgroup/user.slice/memory.pressure > user_slice_memory.pressure 2>/dev/null || true
	awk '/^==/{r=$2} /^some/{print "psi_" r "_some: " $2, $3, $4}' pressure.txt >> summary.txt
}

sec_memory() {
	free -m > free.txt; cat /proc/meminfo > meminfo.txt; swapon --show > swapon.txt; zramctl > zramctl.txt 2>&1
	for z in /sys/block/zram*; do
		[ -r "$z/mm_stat" ] || continue
		echo "$(basename "$z") algo=$(cat "$z/comp_algorithm") disksize=$(cat "$z/disksize")"
		echo "orig_data_size compr_data_size mem_used_total mem_limit mem_used_max same_pages pages_compacted huge_pages huge_pages_since"
		cat "$z/mm_stat"
	done > zram_mm_stat.txt
	systemd-cgtop -m -b -n 1 --depth=5 > cgtop.txt 2>&1 || true
	python3 - <<'PY' > units_memory.csv
import os
root = "/sys/fs/cgroup"
rows = []
for base in ("system.slice", "user.slice"):
    for dp, dns, fns in os.walk(os.path.join(root, base)):
        name = os.path.basename(dp)
        if not name.endswith((".service", ".scope", ".slice")) or "memory.current" not in fns:
            continue
        def rd(f):
            try:
                return int(open(os.path.join(dp, f)).read().split()[0])
            except Exception:
                return 0
        st = {}
        try:
            for l in open(os.path.join(dp, "memory.stat")):
                k, v = l.split(); st[k] = int(v)
        except Exception:
            pass
        leaf = not any(d.endswith((".service", ".scope", ".slice")) for d in dns)
        rows.append((rd("memory.current"), rd("memory.swap.current"), st.get("anon", 0), st.get("file", 0),
                     int(leaf), os.path.relpath(dp, root)))
print("mem_mib,swap_mib,anon_mib,file_mib,leaf,cgroup")
for r in sorted(rows, reverse=True):
    print("%.1f,%.1f,%.1f,%.1f,%d,%s" % (r[0]/2**20, r[1]/2**20, r[2]/2**20, r[3]/2**20, r[4], r[5]))
PY
	ps -eo pid,user,rss,vsz,comm --sort=-rss | head -21 > top_rss.txt
	{ echo "pid,comm,rss_kb,pss_kb,swap_kb,swap_pss_kb"
	  for pid in $(awk 'NR>1{print $1}' top_rss.txt); do
		r=$(S cat /proc/$pid/smaps_rollup 2>/dev/null | awk '/^Rss:/{r=$2}/^Pss:/{p=$2}/^Swap:/{s=$2}/^SwapPss:/{sp=$2}END{print r","p","s","sp}')
		echo "$pid,$(cat /proc/$pid/comm 2>/dev/null),$r"
	  done; } > top_rss_pss.csv
	awk '/^Mem:/{print "mem_MiB: total " $2 " used " $3 " avail " $7} /^Swap:/{print "swap_MiB: total " $2 " used " $3}' free.txt >> summary.txt
	awk 'NR==3{printf "zram0: orig %.0f MiB -> compr %.0f MiB, mem_used %.0f MiB (ratio %.2f)\n", $1/2^20, $2/2^20, $3/2^20, ($2>0)?$1/$2:0}' zram_mm_stat.txt >> summary.txt
	sumline "top_rss_MiB: $(awk 'NR>1&&NR<=11{printf "%s=%d ", $5, $3/1024}' top_rss.txt)"
	sumline "top_leaf_cgroups_MiB(mem/swap): $(awk -F, 'NR>1&&$5==1{n2=split($6,p,"/"); printf "%s=%.0f/%.0f ", p[n2], $1, $2; if(++n==10) exit}' units_memory.csv)"
}

sec_boot() {
	systemd-analyze > analyze.txt 2>&1 || true
	systemd-analyze blame 2>/dev/null | head -20 > blame_top20.txt
	systemd-analyze critical-chain graphical.target > critical_chain.txt 2>&1 || true
	echo "boot_id=$(cat /proc/sys/kernel/random/boot_id) uptime_s=$(cut -d' ' -f1 /proc/uptime)" > bootinfo.txt
	sumline "$(head -1 analyze.txt)"; sumline "$(grep -a graphical analyze.txt | head -1)"
	sumline "blame_top5: $(head -5 blame_top20.txt | awk '{printf "%s %s; ", $2, $1}')"
}

sec_wakeups() {
	sumline "dpms_during=$(dpms_state) locked=$(locked)"
	S powertop --csv="$O/powertop.csv" --time=60 > powertop.log 2>&1 || log "powertop failed"
	S chown "$(id -u)" "$O/powertop.csv" 2>/dev/null || true
	cp /proc/interrupts interrupts.before
	S perf record -q -a -e sched:sched_wakeup -o "$C/wake.data" -- sleep 60 > perf.log 2>&1 || log "perf record failed"
	cp /proc/interrupts interrupts.after
	{ echo "wakeups_per_s,comm"
	  S perf script -i "$C/wake.data" -F trace 2>/dev/null | sed -E 's/^[[:space:]]*//; s/.*comm=(.*) pid=[0-9]+ .*/\1/; s/:[0-9]+ \[.*$//; s#^kworker/.*#kworker/*#' \
		| sort | uniq -c | sort -rn | awk '{c=$1; $1=""; sub(/^ /,""); printf "%.2f,%s\n", c/60, $0}'; } > sched_wakeups_per_s.csv
	S rm -f "$C/wake.data"
	{ echo "irq_per_s,irq,desc"
	  awk 'NR==FNR{ if(FNR==1){n=NF; next} k=$1; s=0; for(i=2;i<=n+1;i++) s+=$i; b[k]=s; next}
	     FNR==1{next} {k=$1; s=0; for(i=2;i<=n+1;i++) s+=$i; d=""; for(i=n+2;i<=NF;i++) d=d" "$i; if(s-b[k]>0) printf "%.1f,%s,%s\n", (s-b[k])/60, k, d}' \
		interrupts.before interrupts.after | sort -t, -k1 -gr; } > irq_per_s.csv
	# powertop software consumers (wakeups/s is column 2)
	awk -F';' '/Overview of Software Power Consumers/{f=1; next} f&&/^_+/{if(h) exit; next} f&&/Wakeups/{h=1; next} f&&h&&NF>=7{print}' powertop.csv 2>/dev/null \
		| sort -t';' -k2 -gr | head -15 > powertop_top15.txt || true
	sumline "irq_total_per_s: $(awk -F, 'NR>1{s+=$1}END{printf "%.0f", s}' irq_per_s.csv)"
	sumline "irq_top8: $(awk -F, 'NR>1&&NR<=9{printf "%s(%s)=%s ", $2, $3, $1}' irq_per_s.csv | tr -s ' ')"
	sumline "sched_wakeups_total_per_s: $(awk -F, 'NR>1{s+=$1}END{printf "%.0f", s}' sched_wakeups_per_s.csv)"
	sumline "sched_wakeups_top15: $(awk -F, 'NR>1&&NR<=16{printf "%s=%s ", $2, $1}' sched_wakeups_per_s.csv)"
	if [ -s powertop_top15.txt ]; then
		sumline "powertop_top15 (usage;wakeups/s;gpu;disk;gfx;category;desc):"
		sed 's/^/  /' powertop_top15.txt | cut -c1-160 >> summary.txt
	fi
	return 0
}

sec_idle_power() {
	local SETTLE=${GTS9_SETTLE:-180} SAMPLE=${GTS9_SAMPLE:-300} PCT=${GTS9_BRIGHT_PCT:-50}
	local PHASES=${GTS9_IDLE_PHASES:-on off} nph=0 ph
	for ph in $PHASES; do
		case $ph in on|off) nph=$((nph + 1)) ;; *) log "bad GTS9_IDLE_PHASES: $PHASES"; return 1 ;; esac
	done
	local total=$((nph * (SETTLE + SAMPLE) + 120))
	[ -e "$KNOB" ] || { log "no $KNOB"; return 1; }
	S systemd-run --quiet --unit=gts9-perf-failsafe --on-active=$((total + 300)) /bin/sh -c "echo 0 > $KNOB" \
		|| log "WARNING: failsafe timer not armed"
	screen_on $((total + 60)) "$PCT"
	want_bl=$(cat "$BL/brightness")
	sumline "brightness: kwin $PCT% -> backlight raw $want_bl/$(cat "$BL/max_brightness"); session_locked=$(locked) (screen-on phase shows whatever is on screen)"
	S sh -c "echo 1 > $KNOB" || { log "input_disable write failed"; return 1; }
	sleep 5
	sumline "after input_disable=1: status=$(cat "$BAT/status") current_now=$(cat "$BAT/current_now") usb_online=$(cat "$USBPSY/online")"

	sample() { # file seconds dpms-wanted
		local f=$1 end=$((SECONDS + $2)) n=0 c v cap b st d=?
		echo "t,current_ua,voltage_uv,capacity,backlight,status,dpms" > "$f"
		while [ $SECONDS -lt $end ]; do
			if (( n % 20 == 0 )); then
				d=$(dpms_state)
				if [ "$d" != "$3" ]; then echo "$(date +%T) $f: dpms $d, forcing $3" >> events.log; kd --dpms "$3" >/dev/null; fi
				# the lock screen blanks itself after ~60 s despite the inhibitor
				[ "$3" = on ] && ss_call SimulateUserActivity
				if [ "$3" = on ] && [ "$(cat "$BL/brightness")" != "$want_bl" ]; then
					echo "$(date +%T) $f: backlight $(cat "$BL/brightness") != $want_bl, re-setting" >> events.log
					ss_call SimulateUserActivity; kd "output.$OUTPUT.brightness.$PCT" >/dev/null
				fi
			fi
			read -r c < "$BAT/current_now"; read -r v < "$BAT/voltage_now"; read -r cap < "$BAT/capacity"
			read -r b < "$BL/brightness"; read -r st < "$BAT/status"
			echo "$EPOCHREALTIME,$c,$v,$cap,$b,$st,$d" >> "$f"
			n=$((n + 1)); sleep 1
		done
	}
	stats() { # file label ; draw = -current (positive current = into the pack)
		awk -F, -v L="$2" 'NR>1{i=-$2/1000; p=-$2*$3/1e9; n++; si+=i; sp+=p; sp2+=p*p; sv+=$3/1000; if(n==1)c0=$4; c1=$4; if($6=="Charging")ch++}
		END{m=sp/n; v=(sp2/n)-m*m; sd=(v>0)?sqrt(v):0; printf "%s: n=%d mean_draw %.0f mA, %.0f mW (sd %.0f mW), mean V %.0f mV, capacity %s->%s%%%s\n", L, n, si/n, m, sd, sv/n, c0, c1, ch?" WARNING: "ch" samples Charging":""}' "$1"
	}
	sumline "wifi_power_save: $(iw dev "$WLAN" get power_save 2>&1 | sed 's/^Power save: //'); phases: $PHASES"
	case " $PHASES " in *" on "*)
		log "screen ON: settle $SETTLE s"; sample idle_screen_on_settle.csv "$SETTLE" on
		log "screen ON: sample $SAMPLE s"; sample idle_screen_on.csv "$SAMPLE" on ;;
	esac
	case " $PHASES " in *" off "*)
		kd --dpms off >/dev/null; sleep 2
		log "screen OFF: settle $SETTLE s"; sample idle_screen_off_settle.csv "$SETTLE" off
		log "screen OFF: sample $SAMPLE s"; sample idle_screen_off.csv "$SAMPLE" off ;;
	esac
	S sh -c "echo 0 > $KNOB"
	[ ! -f idle_screen_on.csv ] || stats idle_screen_on.csv "screen_on_$PCT""pct" >> summary.txt
	[ ! -f idle_screen_off.csv ] || stats idle_screen_off.csv screen_off_dpms >> summary.txt
	sumline "events: $(cat events.log 2>/dev/null | wc -l) (events.log); thermal_max_C=$(maxtemp)"
	sleep 3; sumline "after restore: input_disable=$(cat "$KNOB") status=$(cat "$BAT/status")"
}

sec_gpu() {
	sumline "governor=$(cat "$GPU/governor") range $(($(cat "$GPU/min_freq") / 1000000))-$(($(cat "$GPU/max_freq") / 1000000)) MHz; dpms_during_idle=$(dpms_state)"
	ts_read > ts0; sleep 60; ts_read > ts1
	ts_delta ts0 ts1 idle60s >> summary.txt
	sumline "  (0 ms = devfreq accounted no time: GPU runtime-suspended; runtime_status now $(cat "$GPU/device/power/runtime_status" 2>/dev/null))"
	gpu_ok || return 1
	unlock_session
	screen_on 1500 "${GTS9_BRIGHT_PCT:-50}"
	glmark2-es2-wayland --off-screen --run-forever > glmark2_60s.log 2>&1 &
	echo $! > "$ST/glmark.pid"; sleep 3
	ts_read > ts2; sleep 60; ts_read > ts3
	local gpid; gpid=$(cat "$ST/glmark.pid")
	kill "$gpid" 2>/dev/null; wait "$gpid" 2>/dev/null; rm -f "$ST/glmark.pid"   # not a bare wait: kde-inhibit is a child too
	ts_delta ts2 ts3 glmark60s >> summary.txt
	sumline "thermal_max_after_60s_load_C=$(maxtemp)"
	sleep 20
	timeout 900 glmark2-es2-wayland --off-screen > glmark2_offscreen.txt 2>&1 || log "glmark2 rc=$?"
	sumline "glmark2-es2-wayland --off-screen: $(grep -a 'glmark2 Score' glmark2_offscreen.txt | tail -1 | sed 's/^[ =]*//')"
	sumline "renderer: $(grep -a 'GL_RENDERER' glmark2_offscreen.txt | head -1 | sed 's/^ *//')"
	if command -v vkmark >/dev/null; then
		sleep 20
		timeout 900 vkmark --winsys wayland > vkmark.txt 2>&1 || log "vkmark rc=$?"
		sumline "vkmark (wayland 800x600, mailbox): $(grep -a 'vkmark Score' vkmark.txt | tail -1 | sed 's/^[ =]*//')"
		sumline "vk device: $(grep -a 'Device Name' vkmark.txt | head -1 | sed 's/^ *//')"
	fi
	sumline "thermal_max_end_C=$(maxtemp)"
	rm -f ts0 ts1 ts2 ts3
}

sec_video() {
	gpu_ok || return 1
	local clip=$C/clip-1080p30-h264.mp4
	if [ ! -s "$clip" ]; then
		log "generating 60 s 1080p30 H.264 clip"
		gst-launch-1.0 -q videotestsrc num-buffers=1800 pattern=smpte horizontal-speed=4 \
			! video/x-raw,width=1920,height=1080,framerate=30/1,format=I420 \
			! openh264enc bitrate=8000000 ! h264parse ! mp4mux ! filesink location="$clip.part" \
			&& mv "$clip.part" "$clip" || { log "clip generation failed"; return 1; }
	fi
	sumline "clip: $(basename "$clip") $(du -m "$clip" | cut -f1) MiB; $(gst-discoverer-1.0 "$clip" 2>/dev/null | grep -aiE 'video:|width|height|frame rate' | tr -s ' ' | tr '\n' ' ')"
	cat > "$C/play.html" <<'HTML'
<!doctype html><html><body style="margin:0;background:#000">
<video id="v" src="clip-1080p30-h264.mp4" autoplay muted loop playsinline style="width:100vw;height:100vh"></video>
<script>
const v = document.getElementById('v');
function rep(ev) {
  const q = v.getVideoPlaybackQuality ? v.getVideoPlaybackQuality() : {};
  fetch('/beacon?ev=' + ev + '&t=' + v.currentTime.toFixed(2) + '&total=' + q.totalVideoFrames +
        '&dropped=' + q.droppedVideoFrames + '&paused=' + v.paused + '&err=' + (v.error ? v.error.code : 0) +
        '&w=' + v.videoWidth + '&h=' + v.videoHeight).catch(() => {});
}
setInterval(() => rep('tick'), 5000);
v.addEventListener('playing', () => rep('playing'));
v.addEventListener('error', () => rep('error'));
</script></body></html>
HTML
	local prof=$C/ffprofile; rm -rf "$prof"; mkdir -p "$prof"
	cat > "$prof/user.js" <<'JS'
user_pref("media.autoplay.default", 0);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);
user_pref("browser.sessionstore.resume_from_crash", false);
user_pref("app.update.enabled", false);
JS
	local port=8765
	setsid python3 -m http.server "$port" --bind 127.0.0.1 --directory "$C" > http.log 2>&1 &
	echo $! > "$ST/http.pid"
	unlock_session
	screen_on 600 "${GTS9_BRIGHT_PCT:-50}"
	systemd-run --user --scope --quiet --unit=gts9-perf-firefox -- \
		firefox --new-instance --no-remote --kiosk --profile "$prof" "http://127.0.0.1:$port/play.html" > firefox.log 2>&1 &
	log "firefox started, warming up 20 s"; sleep 20
	local cg u0 u1
	cg=/sys/fs/cgroup$(systemctl --user show -p ControlGroup --value gts9-perf-firefox.scope)
	u0=$(awk '/^usage_usec/{print $2}' "$cg/cpu.stat"); head -1 /proc/stat > stat0; ts_read > ts0
	( for i in 1 2 3; do sleep 15; echo "== t+$((i*15))s"; S fuser -v /dev/video0 /dev/video1 2>&1; done ) > video_dev_users.txt &
	local fpid=$!
	top -b -d 60 -n 2 -w 200 > top.txt
	wait "$fpid" 2>/dev/null
	u1=$(awk '/^usage_usec/{print $2}' "$cg/cpu.stat"); head -1 /proc/stat > stat1; ts_read > ts1
	for p in $(cat "$cg/cgroup.procs"); do
		echo "== $p $(tr '\0' ' ' < /proc/$p/cmdline | cut -c1-150)"
		grep -aoE '[^ ]*(libavcodec|openh264|libva|libv4l|libdav1d)[^ ]*' /proc/$p/maps 2>/dev/null | sort -u
		ls -l /proc/$p/fd 2>/dev/null | grep -a /dev/video
	done > firefox_procs_libs.txt
	systemctl --user stop gts9-perf-firefox.scope; sleep 1
	kill -- "-$(cat "$ST/http.pid")" 2>/dev/null; rm -f "$ST/http.pid"
	sumline "firefox scope CPU: $(awk -v a="$u0" -v b="$u1" 'BEGIN{printf "%.1f%% of one core (60 s)", (b-a)/600000}')"
	sumline "system CPU busy: $(cat stat0 stat1 | awk -v n="$(nproc)" 'NR==1{for(i=2;i<=NF;i++)t0+=$i; i0=$5+$6} NR==2{for(i=2;i<=NF;i++)t1+=$i; i1=$5+$6} END{printf "%.1f%% of all %d CPUs", 100*(1-(i1-i0)/(t1-t0)), n}')"
	sumline "top procs (60 s avg %CPU of one core): $(awk '/^top -/{blk++} blk==2&&/^ *[0-9]+ /&&$9+0>=1{printf "%s=%s ", $12, $9}' top.txt | cut -c1-300)"
	ts_delta ts0 ts1 video60s >> summary.txt
	sumline "playback beacons: $(grep -ac beacon http.log); last: $(grep -a beacon http.log | tail -1 | grep -oE 'ev=[^ ]*' | cut -c1-160)"
	sumline "/dev/video0 (iris decoder) in fuser polls: $(grep -ac 'video0' video_dev_users.txt) of 3 (headers excluded); firefox fds on /dev/video*: $(grep -ac '/dev/video' firefox_procs_libs.txt)"
	sumline "decoder libs mapped: $(grep -aoE '(libavcodec|openh264|libva|libdav1d)[^/ ]*' firefox_procs_libs.txt | sort -u | tr '\n' ' ')"
	rm -f stat0 stat1 ts0 ts1
}

sec_storage() {
	df -hT -x tmpfs -x devtmpfs > df.txt
	for d in /sys/block/sd* /sys/block/mmcblk* /sys/block/zram*; do
		[ -r "$d/queue/scheduler" ] && echo "$(basename "$d") $(cat "$d/queue/scheduler") nr_requests=$(cat "$d/queue/nr_requests") read_ahead_kb=$(cat "$d/queue/read_ahead_kb")"
	done > scheduler.txt 2>/dev/null
	local avail; avail=$(df --output=avail -B1M /var/tmp | tail -1)
	[ "$avail" -gt 3072 ] || { log "only $avail MiB free in /var/tmp"; return 1; }
	local rt=${GTS9_FIO_RUNTIME:-15}
	echo "job,iops,bw_MBps,clat_mean_us,clat_p99_us" > fio.csv
	while read -r name rw bs qd; do
		fio --name="$name" --filename="$FIOF" --size=1G --rw="$rw" --bs="$bs" --iodepth="$qd" \
			--ioengine=libaio --direct=1 --runtime="$rt" --time_based --ramp_time=2 \
			--output-format=json --output="fio_$name.json" > /dev/null 2>"fio_$name.err" || log "fio $name failed"
		python3 - "$name" "fio_$name.json" >> fio.csv <<'PY'
import json, sys
j = json.load(open(sys.argv[2]))["jobs"][0]
d = j["read"] if j["read"]["io_bytes"] > 0 else j["write"]
cl = d.get("clat_ns", {})
p99 = cl.get("percentile", {}).get("99.000000", 0)
print("%s,%.0f,%.1f,%.0f,%.0f" % (sys.argv[1], d["iops"], d["bw_bytes"] / 1e6, cl.get("mean", 0) / 1e3, p99 / 1e3))
PY
	done <<'JOBS'
randread_4k_qd1 randread 4k 1
randread_4k_qd32 randread 4k 32
randwrite_4k_qd1 randwrite 4k 1
randwrite_4k_qd32 randwrite 4k 32
seqread_1m_qd8 read 1M 8
seqwrite_1m_qd8 write 1M 8
JOBS
	rm -f "$FIOF"
	sumline "root: $(awk '$7=="/"{print $1, $2, "size", $3, "used", $4, "avail", $5}' df.txt)"
	sumline "scheduler: $(grep -E '^sda ' scheduler.txt)"
	awk -F, 'NR>1{printf "fio %-17s %7s IOPS %8s MB/s  clat mean %s us p99 %s us\n", $1, $2, $3, $4, $5}' fio.csv >> summary.txt
}

sec_net() {
	red() { sed -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/xx:xx:xx:xx:xx:xx/g; s/^([[:space:]]*SSID:).*/\1 <redacted>/; s/^([[:space:]]*ssid ).*/\1<redacted>/'; }
	iw dev "$WLAN" link 2>&1 | red > wifi_link.txt
	iw dev "$WLAN" info 2>&1 | red > wifi_info.txt
	iw dev "$WLAN" get power_save > wifi_power_save.txt 2>&1
	for f in /sys/bus/pci/devices/*; do
		if [ -d "$f/net" ]; then echo "$(basename "$f") link_speed=$(cat "$f/current_link_speed" 2>/dev/null) width=x$(cat "$f/current_link_width" 2>/dev/null) l1_aspm=$(cat "$f/link/l1_aspm" 2>/dev/null) l0s_aspm=$(cat "$f/link/l0s_aspm" 2>/dev/null)"; fi
	done > wlan_pcie.txt
	local gw; gw=$(ip -4 route show default dev "$WLAN" | awk '{print $3; exit}')
	ping -c 50 -i 0.2 -I "$WLAN" "$gw" > ping_gateway.txt 2>&1
	ping -c 50 -i 0.2 -I "$WLAN" 1.1.1.1 > ping_1.1.1.1.txt 2>&1
	# __down refuses (403) anything >= ~100 MB per request: 8 x 25 MB back to back
	for i in 1 2 3 4 5 6 7 8; do
		curl --interface "$WLAN" -sS -o /dev/null --max-time 120 \
			-w 'bytes=%{size_download} time_s=%{time_total} speed_Bps=%{speed_download} http=%{http_code}\n' \
			'https://speed.cloudflare.com/__down?bytes=25000000'
	done > download_runs.txt 2>&1
	awk '{split($1,b,"="); split($2,t,"="); B+=b[2]; T+=t[2]; h=h (h==""?"":",") substr($4,6)} END{printf "bytes=%d time_s=%.2f speed_Bps=%.0f http=%s\n", B, T, (T>0)?B/T:0, h}' download_runs.txt > download.txt
	head -c 50000000 /dev/urandom > "$C/upload.bin"
	curl --interface "$WLAN" -sS -o /dev/null --max-time 120 --data-binary @"$C/upload.bin" \
		-w 'bytes=%{size_upload} time_s=%{time_total} speed_Bps=%{speed_upload} http=%{http_code}\n' \
		'https://speed.cloudflare.com/__up' > upload.txt 2>&1
	rm -f "$C/upload.bin"
	sumline "link: $(grep -aE 'freq|signal|tx bitrate|rx bitrate' wifi_link.txt | sed 's/^[[:space:]]*//' | tr '\n' ';')"
	sumline "power_save: $(cat wifi_power_save.txt); pcie: $(head -1 wlan_pcie.txt)"
	sumline "ping gateway: $(tail -1 ping_gateway.txt) loss $(grep -oE '[0-9.]+% packet loss' ping_gateway.txt)"
	sumline "ping 1.1.1.1: $(tail -1 ping_1.1.1.1.txt) loss $(grep -oE '[0-9.]+% packet loss' ping_1.1.1.1.txt)"
	sumline "download: $(awk '{split($3,a,"="); printf "%.1f Mbit/s (%s %s %s)", a[2]*8/1e6, $1, $2, $4}' download.txt)"
	sumline "upload: $(awk '{split($3,a,"="); printf "%.1f Mbit/s (%s %s %s)", a[2]*8/1e6, $1, $2, $4}' upload.txt)"
}

case "$SEC" in
restore) exit 0 ;;   # the EXIT trap does the work
meta|psi|memory|boot|wakeups|idle_power|gpu|video|storage|net) "sec_$SEC" ;;
*) echo "unknown section $SEC" >&2; exit 2 ;;
esac

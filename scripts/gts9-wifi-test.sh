#!/usr/bin/env bash
# gts9-wifi-test.sh - Wi-Fi validation for the SM-X716B (Fedora KDE), driven
# from the HOST over ssh.  The ssh link is the USB gadget network, so taking
# Wi-Fi down never cuts access.
#
# Usage: scripts/gts9-wifi-test.sh [options] SECTION[:ARG] ...
# Sections (run in the order given):
#   info           read-only: band/channel/width, MCS/NSS/bitrate, signal, tx
#                  power, regdomain, power save, BSS security from the RSN/WPA
#                  IEs (Open/OWE/WPA2/WPA3/transition, PMF required/capable),
#                  negotiated AKM, MFP in use, profile settings, PCIe link
#   connect        disconnect, then time one activation of the profile:
#                  scan / auth (+retries) / assoc / 4-way / DHCP / first ping,
#                  from wpa_supplicant + NetworkManager + kernel journal stamps
#   reconnect:N    N x connect (default 10); success rate, median/p95/max
#   throughput     iperf3 down/up, 1 and 4 streams.  Home LAN (the host has an
#                  address in the tablet's Wi-Fi subnet): iperf3 SERVER ON THE
#                  TABLET, client on the host via nix (the host firewall drops
#                  inbound).  Elsewhere (hotspot): speed.cloudflare.com
#                  4 x 25 MB down + 25 MB up from the tablet
#   ping           gateway + 1.1.1.1: RTT avg/p50/p95/max, jitter, loss
#   idle_power     screen-off idle draw with Wi-Fi power save on and off: runs
#                  scripts/gts9-perf-snapshot.sh --sections idle_power once per
#                  PS state (its input_disable trap + systemd failsafe), and
#                  re-asserts the PS state every 30 s (tuned switches to the
#                  battery profile, which forces PS on, once input_disable=1)
#   suspend:N      N x rtcwake -m mem -s 20 (default 3); from "PM: suspend
#                  exit" to link / NM activated + default route / gateway ping
#   radio_storm:N  N x nmcli radio wifi off/on (default 10); time to reconnect
#   soak:MIN       MIN minutes (default 60): ping gateway at 1 Hz, throughput
#                  burst every 5 min, station counters every minute, beacon
#                  loss / disconnect / deauth / ath11k error counts
# Options:
#   -p, --profile NAME   NetworkManager profile under test (default home).
#                        Its name and SSID never reach the output.
#   -l, --label LABEL    output subdirectory (default: the profile name for
#                        home/home-2g, else net-<hash>: pass e.g. hotspot-wpa3-5g)
#   -o, --out DIR        output root (default out/wifi-YYYYMMDD) -> DIR/LABEL/
#   --restore NAME|none  profile to (re)connect at the end (default home)
#   --host USER@IP       ssh destination (default $GTS9_HOST or x716b@172.16.42.1)
# Environment:
#   GTS9_SUDO_PASS   tablet sudo password (sent over ssh stdin, never written)
#   GTS9_TP_MODE=lan|internet  force the throughput mode
#   GTS9_IPERF3      host iperf3 command (default "nix shell nixpkgs#iperf3 -c iperf3")
#   GTS9_IPERF_TIME=10 GTS9_IPERF_PORT=5201 GTS9_PING_COUNT=100
#   GTS9_SUSPEND_S=20 GTS9_SUSPEND_GAP=10 GTS9_STORM_OFF=3 GTS9_SOAK_BURST_MIN=5
#   GTS9_WIFI_PS_PHASES="on off"; GTS9_SETTLE=120 GTS9_SAMPLE=300
#   GTS9_IDLE_PHASES=off (idle_power, passed to gts9-perf-snapshot.sh)
#
# Output: DIR/LABEL/<section>[-ARG]/ with CSVs, result.json, summary.txt,
# events.log (gts9-wifi-event/state, ath11k, mac80211 lines of the run),
# plus DIR/LABEL/SUMMARY.txt and summary.jsonl.  MAC addresses, SSIDs and
# saved profile names (4+ characters) are scrubbed from every saved file.
# On exit (also Ctrl-C) the tablet is restored: test processes killed, power
# save and input_disable put back, radio on, and the --restore profile
# connected.
set -euo pipefail

ALL_SECTIONS="info connect reconnect throughput ping idle_power suspend radio_storm soak"
SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO=$(dirname "$SCRIPT_DIR")
usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; exit "${1:-0}"; }

PROFILE=home LABEL="" OUTROOT="" RESTORE=home HOST=${GTS9_HOST:-x716b@172.16.42.1}
SECS=()
while [ $# -gt 0 ]; do
	case $1 in
	-p|--profile) PROFILE=$2; shift 2 ;;
	-l|--label) LABEL=$2; shift 2 ;;
	-o|--out) OUTROOT=$2; shift 2 ;;
	--restore) RESTORE=$2; shift 2 ;;
	--host) HOST=$2; shift 2 ;;
	-h|--help) usage 0 ;;
	-*) echo "unknown option $1" >&2; usage 2 ;;
	*) SECS+=("$1"); shift ;;
	esac
done
[ ${#SECS[@]} -gt 0 ] || usage 2
for s in "${SECS[@]}"; do
	n=${s%%:*} a=""; [ "$n" = "$s" ] || a=${s#*:}
	case " $ALL_SECTIONS " in *" $n "*) ;; *) echo "unknown section: $n" >&2; exit 2 ;; esac
	case $a in ''|[0-9]|[0-9][0-9]|[0-9][0-9][0-9]) ;; *) echo "bad argument in $s" >&2; exit 2 ;; esac
done
if [ -z "$LABEL" ]; then
	case $PROFILE in
	home|home-2g) LABEL=$PROFILE ;;
	*) LABEL=net-$(printf %s "$PROFILE" | sha256sum | cut -c1-8)
	   echo "[host] label $LABEL (pass --label to name this network type)" >&2 ;;
	esac
fi
case $LABEL in *[!A-Za-z0-9._-]*|'') echo "label must be [A-Za-z0-9._-]" >&2; exit 2 ;; esac
OUTROOT=${OUTROOT:-$REPO/out/wifi-$(date +%Y%m%d)}
OUT=$OUTROOT/$LABEL
mkdir -p "$OUT"

if [ -z "${GTS9_SUDO_PASS+x}" ] && [ -t 0 ]; then
	read -r -s -p "tablet sudo password (empty = sudo -n): " GTS9_SUDO_PASS; echo
fi
PASS="${GTS9_SUDO_PASS:-}"

SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=10 -o ServerAliveCountMax=6 "$HOST")
RW=/var/tmp/gts9-wifi
export GTS9_WIFI_PROFILE="$PROFILE" GTS9_RESTORE_PROFILE="$RESTORE"
ENVFWD=""
for v in GTS9_WIFI_PROFILE GTS9_RESTORE_PROFILE GTS9_WLAN GTS9_PING_COUNT GTS9_SUSPEND_S \
	GTS9_SUSPEND_GAP GTS9_STORM_OFF GTS9_STORM_GAP GTS9_RECONNECT_GAP GTS9_SOAK_BURST_MIN \
	GTS9_TP_MODE GTS9_DL_CHUNKS; do
	if [ -n "${!v:-}" ]; then ENVFWD+="$v=$(printf %q "${!v}") "; fi
done
read -r -a IPERF <<<"${GTS9_IPERF3:-nix shell nixpkgs#iperf3 -c iperf3}"
IPERF_T=${GTS9_IPERF_TIME:-10}
PORT=${GTS9_IPERF_PORT:-5201}

# shellcheck disable=SC2029 # remote command line is built on purpose
rq() { printf '%s\n' "$PASS" | "${SSH[@]}" "${ENVFWD}bash $RW/remote.sh $*"; }
log() { echo "[host $(date +%T)] $*" >&2; }

TERMS=$(mktemp "${XDG_RUNTIME_DIR:-/tmp}/gts9-wifi-terms.XXXXXX")
chmod 600 "$TERMS"
# shellcheck disable=SC2329 # used by trap
host_restore() {
	local rc=$?
	trap - EXIT INT TERM
	log "restoring tablet (restore profile: $([ "$RESTORE" = none ] && echo none || echo given))"
	rq restore >&2 || log "WARNING: remote restore failed - check Wi-Fi, power save and input_disable by hand"
	rm -f "$TERMS"
	exit "$rc"
}

"${SSH[@]}" "mkdir -p $RW && cat > $RW/remote.sh" < <(sed -n '/^#__REMOTE_BEGIN__$/,$p' "$0")
trap host_restore EXIT
trap 'exit 130' INT TERM
rq check >&2 || { log "tablet check failed (profile missing?)"; exit 1; }
rq scrubterms > "$TERMS" || true

# Scrub MAC addresses and every SSID / saved profile name (4+ chars, except
# the home/home-2g profile names) from all text files under $1.
scrub() {
	local f
	grep -rIl . "$1" 2>/dev/null | while IFS= read -r f; do
		sed -i -E 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/xx:xx:xx:xx:xx:xx/g' "$f"
		[ -s "$TERMS" ] || continue
		awk -v T="$TERMS" '
		BEGIN { while ((getline t < T) > 0) if (length(t) >= 4 && t != "home" && t != "home-2g") term[++n] = t }
		{ for (i = 1; i <= n; i++) { s = $0; o = ""
			while ((p = index(s, term[i])) > 0) { o = o substr(s, 1, p - 1) "<ssid>"; s = substr(s, p + length(term[i])) }
			$0 = o s }
		  print }' "$f" > "$f.scrub" && mv "$f.scrub" "$f"
	done
}
kv2json() { jq -Rn '[inputs | select(test("^[A-Za-z0-9_.]+=")) | capture("^(?<k>[^=]*)=(?<v>.*)$")] | map({(.k): (.v | (tonumber? // .))}) | add // {}' "$1"; }
ip2int() { local IFS=.; read -r a b c d <<<"$1"; echo $(( (a << 24) | (b << 16) | (c << 8) | d )); }
# Host interface with an address in the tablet's Wi-Fi subnet, if any.
host_lan_if() { # tablet_ip prefix
	local t m hif hip hp
	t=$(ip2int "$1"); m=$(( (0xffffffff << (32 - $2)) & 0xffffffff ))
	while read -r hif hip; do
		hp=${hip#*/}; hip=${hip%/*}
		[ "$hp" = "$2" ] || continue
		if [ $(( $(ip2int "$hip") & m )) = $(( t & m )) ]; then echo "$hif $hip"; return 0; fi
	done < <(ip -4 -o addr show | awk '{ print $2, $4 }')
	return 1
}

# Run a section detached on the tablet (survives ssh drops, e.g. across
# suspend), stream its log, fetch its output.  $4 = optional hook called
# every poll (soak bursts).
run_detached() { # sec arg limit_s dir [hook]
	local sec=$1 arg=$2 limit=$3 d=$4 hook=${5:-} off=0 t0=$SECONDS rc="" fails=0 st size
	rq start "$sec" "$arg" || return 1
	while :; do
		sleep 5
		# shellcheck disable=SC2029
		if st=$("${SSH[@]}" "f=$RW/out/$sec; stat -c %s \$f/run.log 2>/dev/null || echo 0; cat \$f/.rc 2>/dev/null; true" 2>/dev/null); then
			fails=0
			size=$(sed -n 1p <<<"$st"); rc=$(sed -n 2p <<<"$st")
			if [ "${size:-0}" -gt "$off" ]; then
				# shellcheck disable=SC2029
				"${SSH[@]}" "tail -c +$((off + 1)) $RW/out/$sec/run.log | head -c $((size - off))" 2>/dev/null |
					sed "s/^/  [$sec] /" >&2 || true
				off=$size
			fi
			[ -z "$rc" ] || break
		else
			fails=$((fails + 1))
			[ "$fails" -lt 120 ] || { log "$sec: tablet unreachable for 10 min"; rc=255; break; }
		fi
		[ -z "$hook" ] || "$hook"
		if [ $((SECONDS - t0)) -gt "$limit" ]; then
			log "$sec: timeout after $limit s, stopping it"; rq kill >&2 || true; sleep 3; rc=124; break
		fi
	done
	mkdir -p "$d"
	# shellcheck disable=SC2029
	"${SSH[@]}" "tar -C $RW/out/$sec -cf - . 2>/dev/null; rm -rf $RW/out/$sec" | tar -C "$d" -xf - || true
	rm -f "$d/.rc"
	return "$rc"
}

# iperf3 against the tablet's server; down = host -> tablet (tablet RX).
TIP="" HOSTIF=""
iperf_one() { # dir streams secs csv
	local dir=$1 p=$2 t=$3 csv=$4 f mbps retr args
	f=$D/iperf_${dir}_P$p.json
	args=(-c "$TIP" -p "$PORT" -t "$t" -P "$p" -J --connect-timeout 5000)
	[ "$dir" = down ] || args+=(-R)
	timeout $((t + 60)) "${IPERF[@]}" "${args[@]}" > "$f" 2> "$f.err" || true
	mbps=$(jq -r '((.end.sum_received.bits_per_second // 0) / 1e6 * 10 | round) / 10' "$f" 2>/dev/null || echo NA)
	retr=$(jq -r '.end.sum_sent.retransmits // "NA"' "$f" 2>/dev/null || echo NA)
	[ -s "$f.err" ] || rm -f "$f.err"
	echo "$(date +%s),$dir,$p,$t,${mbps:-NA},${retr:-NA}" >> "$csv"
	echo "$mbps"
}
tp_prepare() { # -> sets MODE TIP HOSTIF; starts the tablet server in lan mode
	local net pfx hl
	net=$(rq netinfo)
	TIP=$(sed -n 's/^ip=//p' <<<"$net"); pfx=$(sed -n 's/^prefix=//p' <<<"$net")
	MODE=${GTS9_TP_MODE:-}
	if [ -z "$MODE" ]; then
		if [ -n "$TIP" ] && hl=$(host_lan_if "$TIP" "$pfx"); then MODE=lan; HOSTIF=${hl%% *}; else MODE=internet; fi
	fi
	if [ "$MODE" = lan ]; then
		[ -n "$TIP" ] || { log "no tablet IPv4 on Wi-Fi"; return 1; }
		"${IPERF[@]}" --version >/dev/null 2>&1 || { log "host iperf3 (${IPERF[*]}) not usable"; return 1; }
		rq iperf_srv "$PORT" "$TIP" >&2 || return 1
	fi
}

sec_throughput() {
	local csv=$D/throughput.csv kvf=$D/summary.kv spec dir p v line=""
	tp_prepare || return 1
	rq linkinfo > "$D/link_before.kv" || true
	{ echo "mode=$MODE"; [ -z "$HOSTIF" ] || echo "host_if_wireless=$([ -d "/sys/class/net/$HOSTIF/wireless" ] && echo yes || echo no)"; } > "$kvf"
	if [ "$MODE" = lan ]; then
		echo "epoch,direction,streams,seconds,mbps,retransmits" > "$csv"
		for spec in "down 1" "up 1" "down 4" "up 4"; do
			read -r dir p <<<"$spec"
			v=$(iperf_one "$dir" "$p" "$IPERF_T" "$csv")
			echo "${dir}_P${p}_mbps=$v" >> "$kvf"; line+="$dir/P$p=$v "
			log "iperf $dir P$p: $v Mbit/s"
		done
		rq iperf_stop >&2 || true
	else
		rq internet_tp | tee "$D/internet.kv" >> "$kvf"
		line="down=$(sed -n 's/^down_mbps=//p' "$D/internet.kv") up=$(sed -n 's/^up_mbps=//p' "$D/internet.kv") "
	fi
	rq linkinfo > "$D/link_after.kv" || true
	sed 's/^/after_/' "$D/link_after.kv" >> "$kvf"
	echo "throughput ($MODE, Mbit/s): $line$([ "$(sed -n 's/^host_if_wireless=//p' "$kvf")" = yes ] && echo "(host is on Wi-Fi too: shared airtime)") link: $(tr '\n' ' ' < "$D/link_after.kv")" > "$D/summary.txt"
	kv2json "$kvf" > "$D/result.json"
}

sec_idle_power() {
	local ph secs=$(( (${GTS9_SETTLE:-120} + ${GTS9_SAMPLE:-300}) * 2 + 300 )) kvf=$D/summary.kv line=""
	rq ensure >&2 || { log "profile not connected"; return 1; }
	rq ps_save >&2
	: > "$kvf"
	for ph in ${GTS9_WIFI_PS_PHASES:-on off}; do
		log "idle_power: Wi-Fi power save $ph"
		rq ps_set "$ph" >&2
		rq ps_hold "$ph" "$secs" >&2
		GTS9_IDLE_PHASES=${GTS9_IDLE_PHASES:-off} GTS9_SETTLE=${GTS9_SETTLE:-120} GTS9_SAMPLE=${GTS9_SAMPLE:-300} \
			GTS9_SUDO_PASS="$PASS" GTS9_HOST="$HOST" "$SCRIPT_DIR/gts9-perf-snapshot.sh" "$D/ps_$ph" --sections idle_power ||
			log "idle_power ($ph) failed"
		rq ps_hold_stop > "$D/ps_hold_$ph.log" 2>&1 || true
		v=$(grep -h 'screen_off_dpms:' "$D/ps_$ph/idle_power/summary.txt" 2>/dev/null | sed -n 's/.* \([0-9-]*\) mW (sd.*/\1/p' | head -1)
		echo "ps_${ph}_screen_off_mW=${v:-NA}" >> "$kvf"
		echo "ps_${ph}_reasserts=$(grep -c reassert "$D/ps_hold_$ph.log" 2>/dev/null || true)" >> "$kvf"
		line+="ps=$ph: ${v:-NA} mW; "
	done
	rq ps_restore >&2
	echo "idle_power screen-off: $line(details: ps_*/idle_power/summary.txt)" > "$D/summary.txt"
	kv2json "$kvf" > "$D/result.json"
}

# soak: the tablet pings/samples; the host adds a throughput burst every N min.
SOAK_NEXT=0 SOAK_CSV=""
# shellcheck disable=SC2329 # called through run_detached's hook argument
soak_hook() {
	[ "$MODE" = lan ] || return 0
	[ "$SECONDS" -ge "$SOAK_NEXT" ] || return 0
	SOAK_NEXT=$((SECONDS + ${GTS9_SOAK_BURST_MIN:-5} * 60))
	local a b
	a=$(iperf_one down 1 5 "$SOAK_CSV"); b=$(iperf_one up 1 5 "$SOAK_CSV")
	log "soak burst: down $a up $b Mbit/s"
}
sec_soak() { # minutes
	local min=$1 rc=0
	tp_prepare || return 1
	SOAK_CSV=$D.bursts.csv
	echo "epoch,direction,streams,seconds,mbps,retransmits" > "$SOAK_CSV"
	SOAK_NEXT=$((SECONDS + 60))
	ENVFWD+="GTS9_TP_MODE=$MODE "
	run_detached soak "$min" $((min * 60 + 900)) "$D" soak_hook || rc=$?
	[ "$MODE" != lan ] || rq iperf_stop >&2 || true
	if [ "$MODE" = lan ]; then
		mv "$SOAK_CSV" "$D/bursts.csv"
		awk -F, 'NR > 1 && $5 != "NA" { s[$2] += $5; n[$2]++; if (!($2 in mn) || $5 < mn[$2]) mn[$2] = $5 }
			END { for (k in s) printf "burst_%s_mean_mbps=%.1f\nburst_%s_min_mbps=%s\nbursts_%s=%d\n", k, s[k] / n[k], k, mn[k], k, n[k] }' \
			"$D/bursts.csv" >> "$D/summary.kv"
		echo "  bursts: $(grep '^burst_' "$D/summary.kv" | tr '\n' ' ')" >> "$D/summary.txt"
		kv2json "$D/summary.kv" > "$D/result.json"
	fi
	return "$rc"
}

limit_for() { # sec arg
	case $1 in
	info) echo 180 ;; connect) echo 300 ;; ping) echo 600 ;;
	reconnect) echo $(( $2 * 110 + 120 )) ;;
	suspend) echo $(( $2 * (${GTS9_SUSPEND_S:-20} + 110) + 120 )) ;;
	radio_storm) echo $(( $2 * 110 + 120 )) ;;
	esac
}

FAILED=""
for s in "${SECS[@]}"; do
	sec=${s%%:*} arg=""; [ "$sec" = "$s" ] || arg=${s#*:}
	case $sec in
	reconnect) arg=${arg:-10} ;; suspend) arg=${arg:-3} ;; radio_storm) arg=${arg:-10} ;; soak) arg=${arg:-60} ;;
	esac
	D=$OUT/$sec${arg:+-$arg}
	[ ! -e "$D" ] || D=$D-$(date +%H%M%S)
	mkdir -p "$D"
	log "=== $sec${arg:+ $arg} -> $D"
	rc=0
	case $sec in
	throughput) sec_throughput 2>&1 | tee "$D/run.log" >&2 || rc=$? ;;
	idle_power) sec_idle_power 2>&1 | tee "$D/run.log" >&2 || rc=$? ;;
	soak) sec_soak "$arg" || rc=$? ;;
	*) run_detached "$sec" "$arg" "$(limit_for "$sec" "$arg")" "$D" || rc=$? ;;
	esac
	scrub "$D"
	if [ "$rc" != 0 ]; then FAILED+="$sec(rc=$rc) "; log "$sec failed rc=$rc"; fi
	{
		echo "## $(date -Is) $LABEL $sec${arg:+ $arg} rc=$rc"
		cat "$D/summary.txt" 2>/dev/null || echo "(no summary)"
	} >> "$OUT/SUMMARY.txt"
	if [ -s "$D/result.json" ]; then
		jq -c --arg s "$sec" --arg a "$arg" --arg l "$LABEL" --arg t "$(date -Is)" --argjson rc "$rc" \
			'. + {section: $s, arg: $a, label: $l, time: $t, rc: $rc}' "$D/result.json" >> "$OUT/summary.jsonl" || true
	fi
	sed 's/^/  /' "$D/summary.txt" 2>/dev/null >&2 || true
done
scrub "$OUT"
[ -z "$FAILED" ] || log "FAILED: $FAILED"
log "output: $OUT"
exit 0

#__REMOTE_BEGIN__
#!/bin/bash
# Tablet-side half of gts9-wifi-test.sh (copied to /var/tmp/gts9-wifi/remote.sh).
# remote.sh start SECTION [ARG]  start a section detached (setsid), output in
#                                $W/out/SECTION/, exit code in .rc
# remote.sh run SECTION [ARG]    (internal) the detached section itself
# remote.sh COMMAND ...          quick commands: check ensure netinfo linkinfo
#                                scrubterms ps_save ps_set ps_hold ps_hold_stop
#                                ps_restore iperf_srv iperf_stop internet_tp kill restore
# The first stdin line is the sudo password ("run" gets it in its environment).
# shellcheck disable=SC2086 # "set -- $st" splits stats on purpose
set -u
export LC_ALL=C
if [ "${1:-}" != run ]; then IFS= read -r SUDOPW || SUDOPW=; exec </dev/null; fi
SUDOPW=${SUDOPW:-}
W=/var/tmp/gts9-wifi; ST=$W/state; C=$W/cache
mkdir -p "$ST" "$C" "$W/out"
IF=${GTS9_WLAN:-wlp1s0}
PROFILE=${GTS9_WIFI_PROFILE:-home}
RESTORE=${GTS9_RESTORE_PROFILE:-home}
KNOB=/sys/bus/i2c/devices/2-0049/input_disable
HELPER=/usr/libexec/gts9-wifi-state

S() { if [ -n "$SUDOPW" ]; then printf '%s\n' "$SUDOPW" | sudo -S -p '' "$@"; else sudo -n "$@"; fi; }
# nmcli as root: over ssh the user has no active logind session, so polkit
# denies connection up/down and radio changes ("Not authorized to control
# networking").
nmcli() { S nmcli "$@"; }
log() { echo "[$(date +%T)] $*" >&2; }
kv() { printf '%s=%s\n' "$1" "$2" >> summary.kv; }
sumline() { echo "$*" >> summary.txt; }
rel() { awk -v a="$1" -v b="$2" 'BEGIN { if (a == "" || b == "") print "NA"; else printf "%.3f", b - a }'; }
cursor() { journalctl -n 1 -o export 2>/dev/null | sed -n 's/^__CURSOR=//p'; }
jsince() { # cursor -> wpa_supplicant + NetworkManager + kernel lines after it
	journalctl --after-cursor "$1" -o short-unix -q --no-pager \
		SYSLOG_IDENTIFIER=wpa_supplicant SYSLOG_IDENTIFIER=NetworkManager + _TRANSPORT=kernel 2>/dev/null
}
red() {
	sed -E -e 's/([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}/xx:xx:xx:xx:xx:xx/g' \
		-e "s/(SSID|ssid)=('[^']*'|\"[^\"]*\"|[^ ]*)/\1=<ssid>/g" \
		-e "s/reason '([^']*)'/reason <\1>/g" -e "s/'[^']*'/'<redacted>'/g" \
		-e 's/^([[:space:]]*(SSID|ssid):?).*/\1 <ssid>/'
}
uuid_of() { nmcli -g connection.uuid connection show id "$1" 2>/dev/null | head -1; }
PUUID=$(uuid_of "$PROFILE")
nm_state() { nmcli -g GENERAL.STATE device show "$IF" 2>/dev/null | cut -d' ' -f1; }
active_uuid() { nmcli -g GENERAL.CON-UUID device show "$IF" 2>/dev/null; }
gw() { ip -4 route show default dev "$IF" 2>/dev/null | awk '{ print $3; exit }'; }
ready() { [ "$(nm_state)" = 100 ] && [ -n "$(gw)" ]; }
on_uuid() { [ -n "$1" ] && ready && [ "$(active_uuid)" = "$1" ]; }
up_uuid() { S timeout 80 nmcli --wait 60 connection up uuid "$1" ifname "$IF" >/dev/null 2>"$C/nmcli.err"; }
ensure_profile() {
	on_uuid "$PUUID" && return 0
	nmcli radio wifi on >/dev/null 2>&1
	local i
	for i in 1 2 3; do
		up_uuid "$PUUID" && on_uuid "$PUUID" && return 0
		log "ensure: activation attempt $i failed"; sleep 5
	done
	return 1
}
ping_ok() { local g; g=$(gw); [ -n "$g" ] && ping -c 1 -W 1 -n -I "$IF" "$g" >/dev/null 2>&1; }
wait_ping() { local end=$((SECONDS + $1)); while [ $SECONDS -lt $end ]; do ping_ok && return 0; sleep 0.2; done; return 1; }
link_kv() { # current link -> key=value lines
	iw dev "$IF" link 2>/dev/null | awk '
	function br(x, p,   n, a, i, mode, mcs, nss, w, gi) {
		n = split(x, a, " "); mode = "legacy"; mcs = "NA"; nss = 1; w = 20; gi = "long"
		for (i = 1; i <= n; i++) {
			if (a[i] == "HE-MCS") { mode = "HE"; mcs = a[i + 1] }
			else if (a[i] == "EHT-MCS") { mode = "EHT"; mcs = a[i + 1] }
			else if (a[i] == "VHT-MCS") { mode = "VHT"; mcs = a[i + 1] }
			else if (a[i] == "MCS") { mode = "HT"; mcs = a[i + 1]; nss = int(mcs / 8) + 1 }
			else if (a[i] ~ /-NSS$/) nss = a[i + 1]
			else if (a[i] ~ /^[0-9]+MHz$/) { w = a[i]; sub(/MHz/, "", w) }
			else if (a[i] == "short" && a[i + 1] == "GI") gi = "short"
			else if (a[i] == "HE-GI") gi = "he" a[i + 1]
		}
		printf "%s_mbps=%s\n%s_mode=%s\n%s_mcs=%s\n%s_nss=%s\n%s_width_mhz=%s\n%s_gi=%s\n", p, a[1], p, mode, p, mcs, p, nss, p, w, p, gi
	}
	/^Not connected/ { print "connected=no"; exit }
	/^Connected to/ { print "connected=yes" }
	/freq:/ { f = $2 + 0; printf "freq=%d\nband=%s\n", f, (f < 3000 ? "2g" : (f < 5925 ? "5g" : "6g")) }
	/signal:/ { print "signal_dbm=" $2 }
	/tx bitrate:/ { x = $0; sub(/.*tx bitrate: */, "", x); br(x, "tx") }
	/rx bitrate:/ { x = $0; sub(/.*rx bitrate: */, "", x); br(x, "rx") }
	/dtim period:/ { print "dtim=" $3 }
	/beacon int:/ { print "beacon_int=" $3 }'
}

# ------------------------------------------------------------ connect timing
parse_conn() { # T0 < journal lines -> key=value
	awk -v T0="$1" -v IF="$IF" '
	function r(t) { return (t == "" ? "NA" : sprintf("%.3f", t - T0)) }
	function d(a, b) { return (a == "" || b == "" ? "NA" : sprintf("%.3f", b - a)) }
	{ ts = $1 }
	index($0, "device (" IF "): supplicant interface state:") && / -> scanning/ && scan == "" && conn == "" { scan = ts }
	/SME: Trying to authenticate with / && conn == "" {
		if (a1 == "") a1 = ts; al = ts; tries++
		if (match($0, /freq=[0-9]+/)) freq = substr($0, RSTART + 5, RLENGTH - 5) }
	/: Trying to associate with / && conn == "" { as = ts }
	/: Associated with / && conn == "" { ad = ts }
	/CTRL-EVENT-CONNECTED/ && conn == "" { conn = ts }
	index($0, "dhcp4 (" IF "): state changed new lease") && conn != "" && lease == "" { lease = ts }
	index($0, "device (" IF "): Activation: successful") && act == "" { act = ts }
	/send auth to .*\(try / { kt++ }
	/Authentication with .* timed out/ { ato++ }
	/CTRL-EVENT-AUTH-REJECT/ { aur++; if (match($0, /status_code=[0-9]+/)) aus = aus (aus == "" ? "" : "/") substr($0, RSTART + 12, RLENGTH - 12) }
	/CTRL-EVENT-ASSOC-REJECT/ { asr++; if (match($0, /status_code=[0-9]+/)) ass = ass (ass == "" ? "" : "/") substr($0, RSTART + 12, RLENGTH - 12) }
	/CTRL-EVENT-SSID-TEMP-DISABLED/ { tdis++; if (match($0, /reason=[A-Z_]+/)) tdr = substr($0, RSTART + 7, RLENGTH - 7) }
	/CTRL-EVENT-DISCONNECTED/ && conn == "" { dis++; if (match($0, /reason=[0-9]+/)) dr = dr (dr == "" ? "" : "/") substr($0, RSTART + 7, RLENGTH - 7) }
	/4-Way Handshake failed/ { fwf++ }
	index($0, "device (" IF "): state change:") && / -> failed/ { if (match($0, /reason .[a-z0-9-]+/)) nmr = substr($0, RSTART + 8, RLENGTH - 8) }
	END {
		print "t_scan_start=" r(scan); print "t_first_auth=" r(a1); print "t_connected=" r(conn)
		print "t_lease=" r(lease); print "t_activated=" r(act)
		print "scan_s=" d(T0, a1)
		print "auth_retry_s=" d(a1, al); print "auth_s=" d(al, as); print "assoc_s=" d(as, ad)
		print "fourway_s=" d(ad, conn); print "dhcp_s=" d(conn, lease); print "total_s=" d(T0, (act != "" ? act : lease))
		print "auth_tries=" tries + 0; print "kernel_auth_frames=" kt + 0; print "auth_timeouts=" ato + 0
		print "auth_rejects=" aur + 0; print "auth_reject_status=" (aus == "" ? "-" : aus)
		print "assoc_rejects=" asr + 0; print "assoc_reject_status=" (ass == "" ? "-" : ass)
		print "temp_disabled=" tdis + 0; print "temp_disabled_reason=" (tdr == "" ? "-" : tdr)
		print "disconnects=" dis + 0; print "disconnect_reasons=" (dr == "" ? "-" : dr)
		print "fourway_failed=" fwf + 0; print "nm_fail_reason=" (nmr == "" ? "-" : nmr)
		print "freq=" (freq == "" ? "NA" : freq)
	}'
}
CONN_COLS="i,ok,nm_rc,total_s,ping_s,scan_s,auth_s,auth_retry_s,assoc_s,fourway_s,dhcp_s,auth_tries,kernel_auth_frames,auth_timeouts,auth_rejects,auth_reject_status,assoc_rejects,assoc_reject_status,temp_disabled,temp_disabled_reason,disconnects,disconnect_reasons,fourway_failed,nm_fail_reason,freq,signal_dbm,tx_mbps"
connect_once() { # i -> one CSV row in connect.csv
	local i=$1 cur t0 rc=0 tp=NA ok=0 p lk row c end
	nmcli device disconnect "$IF" >/dev/null 2>&1 || true
	end=$((SECONDS + 15))
	while [ $SECONDS -lt $end ] && [ "$(nm_state)" = 100 ]; do sleep 0.2; done
	sleep "${GTS9_DISC_SETTLE:-2}"
	cur=$(cursor); t0=$EPOCHREALTIME
	up_uuid "$PUUID" || rc=$?
	if [ "$rc" = 0 ] && wait_ping 15; then tp=$(rel "$t0" "$EPOCHREALTIME"); ok=1; fi
	sleep 1
	jsince "$cur" > "$C/conn.log"
	p=$(parse_conn "$t0" < "$C/conn.log")
	lk=$(link_kv)
	row="$i,$ok,$rc"
	row+=",$(sed -n "s/^total_s=//p" <<<"$p")"
	row+=",$tp"
	for c in scan_s auth_s auth_retry_s assoc_s fourway_s dhcp_s auth_tries kernel_auth_frames auth_timeouts \
		auth_rejects auth_reject_status assoc_rejects assoc_reject_status temp_disabled temp_disabled_reason \
		disconnects disconnect_reasons fourway_failed nm_fail_reason freq; do
		row+=",$(sed -n "s/^$c=//p" <<<"$p")"
	done
	row+=",$(sed -n 's/^signal_dbm=//p' <<<"$lk"),$(sed -n 's/^tx_mbps=//p' <<<"$lk")"
	echo "$row" >> connect.csv
	if [ "$ok" = 0 ]; then
		red < "$C/conn.log" > "fail_$i.log"
		red < "$C/nmcli.err" >> "fail_$i.log" 2>/dev/null
		log "connect $i FAILED (nmcli rc=$rc, $(grep -E '^(auth_tries|auth_timeouts|assoc_reject_status|nm_fail_reason)=' <<<"$p" | tr '\n' ' '))"
	else
		log "connect $i ok: total $(sed -n 's/^total_s=//p' <<<"$p") s, ping $tp s, auth tries $(sed -n 's/^auth_tries=//p' <<<"$p")"
	fi
	return $((1 - ok))
}
colstats() { # csv column -> "n mean p50 p95 max"
	awk -F, -v c="$2" 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == c) k = i; next }
		k && $k != "NA" && $k != "" { print $k }' "$1" | sort -g |
	awk '{ v[NR] = $1; s += $1 }
		END { if (!NR) { print "0 NA NA NA NA"; exit }
		i5 = int((NR + 1) / 2); i9 = int(0.95 * NR + 0.999); if (i9 > NR) i9 = NR
		printf "%d %.3f %.3f %.3f %.3f\n", NR, s / NR, v[i5], v[i9], v[NR] }'
}
conn_summary() { # N
	local n ok c st
	n=$1; ok=$(awk -F, 'NR > 1 && $2 == 1' connect.csv | wc -l)
	kv attempts "$n"; kv ok "$ok"; kv success_pct "$(awk -v a="$ok" -v b="$n" 'BEGIN { printf "%.1f", b ? 100 * a / b : 0 }')"
	for c in total_s ping_s scan_s auth_s auth_retry_s assoc_s fourway_s dhcp_s auth_tries; do
		read -r st <<<"$(colstats connect.csv "$c")"
		set -- $st
		kv "${c}_n" "$1"; kv "${c}_mean" "$2"; kv "${c}_p50" "$3"; kv "${c}_p95" "$4"; kv "${c}_max" "$5"
	done
	sumline "connect $ok/$n ok; total_s p50 $(sed -n 's/^total_s_p50=//p' summary.kv) p95 $(sed -n 's/^total_s_p95=//p' summary.kv) max $(sed -n 's/^total_s_max=//p' summary.kv); ping_s p50 $(sed -n 's/^ping_s_p50=//p' summary.kv); mean phases scan $(sed -n 's/^scan_s_mean=//p' summary.kv) auth $(sed -n 's/^auth_s_mean=//p' summary.kv) assoc $(sed -n 's/^assoc_s_mean=//p' summary.kv) 4way $(sed -n 's/^fourway_s_mean=//p' summary.kv) dhcp $(sed -n 's/^dhcp_s_mean=//p' summary.kv) s; auth tries max $(sed -n 's/^auth_tries_max=//p' summary.kv)"
}

# ------------------------------------------------------------------ sections
sec_info() {
	local b bi ifp akm g
	link_kv > link.kv; cat link.kv >> summary.kv
	iw dev "$IF" link 2>&1 | red > iw_link.txt
	iw dev "$IF" info 2>&1 | red > iw_info.txt
	iw reg get > iw_reg.txt 2>&1
	kv channel "$(awk '/channel/ { print $2; exit }' iw_info.txt)"
	kv width_mhz "$(awk '/channel/ { print $6; exit }' iw_info.txt)"
	kv txpower_dbm "$(awk '/txpower/ { print $2; exit }' iw_info.txt)"
	kv reg_phy "$(sed -n '/^phy#/{n;s/^country \([A-Z0-9]*\).*/\1/p;q}' iw_reg.txt)"
	kv reg_global "$(sed -n '/^global/{n;s/^country \([A-Z0-9]*\).*/\1/p;q}' iw_reg.txt)"
	kv power_save "$(iw dev "$IF" get power_save 2>/dev/null | sed 's/.*: //')"
	kv nm_state "$(nm_state)"
	kv profile_active "$([ -n "$PUUID" ] && [ "$(active_uuid)" = "$PUUID" ] && echo yes || echo no)"
	nmcli -g 802-11-wireless-security.key-mgmt,802-11-wireless-security.pmf,802-11-wireless.cloned-mac-address,802-11-wireless.powersave,802-11-wireless.band,connection.autoconnect,802-11-wireless-security.wps-method \
		connection show uuid "$PUUID" 2>/dev/null > "$C/prof.txt"
	kv profile_key_mgmt "$(sed -n 1p "$C/prof.txt")"
	kv profile_pmf "$(sed -n 2p "$C/prof.txt")"
	kv profile_cloned_mac "$(sed -n 3p "$C/prof.txt" | red)"
	kv profile_powersave "$(sed -n 4p "$C/prof.txt")"
	kv profile_band "$(sed -n 5p "$C/prof.txt")"
	kv profile_autoconnect "$(sed -n 6p "$C/prof.txt")"
	b=$(iw dev "$IF" link 2>/dev/null | awk '/^Connected to/ { print $3; exit }')
	if [ -n "$b" ]; then
		if [ -x "$HELPER" ]; then bi=$(S "$HELPER" --bss "$IF" "$b"); else bi="sec=unknown(no $HELPER)"; fi
		for f in $bi; do kv "bss_${f%%=*}" "${f#*=}"; done
		S iw dev "$IF" station dump 2>/dev/null | red > station.txt
		kv mfp_in_use "$(awk '/MFP:/ { print $2; exit }' station.txt)"
		kv beacon_loss "$(awk -F'\t+' '/beacon loss:/ { print $3; exit }' station.txt | tr -d ' ')"
		kv tx_failed "$(awk -F'\t+' '/tx failed:/ { print $3; exit }' station.txt | tr -d ' ')"
		kv tx_retries "$(awk -F'\t+' '/tx retries:/ { print $3; exit }' station.txt | tr -d ' ')"
		kv connected_time_s "$(awk -F'\t+' '/connected time:/ { print $3 + 0; exit }' station.txt)"
		ifp=$(S busctl call fi.w1.wpa_supplicant1 /fi/w1/wpa_supplicant1 fi.w1.wpa_supplicant1 GetInterface s "$IF" 2>/dev/null | awk '{ gsub(/"/, "", $2); print $2 }')
		akm=$([ -n "$ifp" ] && S busctl get-property fi.w1.wpa_supplicant1 "$ifp" fi.w1.wpa_supplicant1.Interface CurrentAuthMode 2>/dev/null | awk '{ gsub(/"/, "", $2); print $2 }')
		kv akm_negotiated "${akm:-NA}"
	fi
	g=$(gw); kv gateway "${g:-none}"
	kv ip "$(ip -4 -o addr show dev "$IF" 2>/dev/null | awk '{ print $4; exit }')"
	for f in /sys/bus/pci/devices/*; do
		[ -d "$f/net/$IF" ] || continue
		kv pcie_speed "$(cat "$f/current_link_speed" 2>/dev/null | tr ' ' _)"
		kv pcie_width "x$(cat "$f/current_link_width" 2>/dev/null)"
		kv aspm_l1 "$(cat "$f/link/l1_aspm" 2>/dev/null)"; kv aspm_l0s "$(cat "$f/link/l0s_aspm" 2>/dev/null)"
		kv aspm_l1_2 "$(cat "$f/link/l1_2_aspm" 2>/dev/null)"
	done
	kv fw_version "$(S journalctl -k -b -q -o cat 2>/dev/null | grep -o 'fw_build_id [^ ]*' | tail -1 | cut -d' ' -f2)"
	kv kernel "$(uname -r)"
	kv eventlog_active "$(systemctl is-active gts9-wifi-eventlog.service 2>/dev/null)"
	kvg() { sed -n "s/^$1=//p" summary.kv | head -1; }
	sumline "info: $(kvg connected)/$(kvg band) ch $(kvg channel)/$(kvg width_mhz)MHz sig $(kvg signal_dbm) dBm tx $(kvg tx_mbps) Mbit/s $(kvg tx_mode) MCS$(kvg tx_mcs) NSS$(kvg tx_nss) rx $(kvg rx_mbps) txpower $(kvg txpower_dbm) dBm reg $(kvg reg_phy)/$(kvg reg_global) ps $(kvg power_save); BSS sec $(kvg bss_sec) pmf $(kvg bss_pmf) akm $(kvg bss_akm) ap $(kvg bss_ap) country_ie $(kvg bss_country_ie); negotiated $(kvg akm_negotiated) mfp $(kvg mfp_in_use); profile key-mgmt $(kvg profile_key_mgmt) pmf $(kvg profile_pmf) active $(kvg profile_active); pcie $(kvg pcie_speed) $(kvg pcie_width) l1 $(kvg aspm_l1) l0s $(kvg aspm_l0s); fw $(kvg fw_version)"
}

sec_connect() {
	echo "$CONN_COLS" > connect.csv
	connect_once 1 || true
	conn_summary 1
	ensure_profile >/dev/null || true
}
sec_reconnect() { # N
	local n=${1:-10} i
	echo "$CONN_COLS" > connect.csv
	ensure_profile || log "profile not up before the first reconnect"
	for i in $(seq 1 "$n"); do
		connect_once "$i" || true
		sleep "${GTS9_RECONNECT_GAP:-3}"
	done
	conn_summary "$n"
	ensure_profile >/dev/null || true
}

ping_stats() { # target label -> kv + summary fragment
	awk -F, -v T="$1" '$1 == T && $4 != "" { print $2, $4 }' ping.csv | sort -n > "$C/rtt.txt"
	local sent recv loss st jit
	sent=$(awk -F, -v T="$1" '$1 == T' ping.csv | wc -l)
	recv=$(wc -l < "$C/rtt.txt")
	loss=$(awk -v s="$sent" -v r="$recv" 'BEGIN { printf "%.1f", s ? 100 * (s - r) / s : 100 }')
	jit=$(awk 'NR > 1 { d = $2 - p; j += (d < 0 ? -d : d); n++ } { p = $2 } END { printf "%.2f", n ? j / n : 0 }' "$C/rtt.txt")
	st=$(awk '{ print $2 }' "$C/rtt.txt" | sort -g | awk '{ v[NR] = $1; s += $1 }
		END { if (!NR) { print "NA NA NA NA"; exit } i5 = int((NR + 1) / 2); i9 = int(0.95 * NR + 0.999); if (i9 > NR) i9 = NR
		printf "%.2f %.2f %.2f %.2f\n", s / NR, v[i5], v[i9], v[NR] }')
	set -- $st
	kv "${2}_sent" "$sent"; kv "${2}_loss_pct" "$loss"; kv "${2}_avg_ms" "$1"; kv "${2}_p50_ms" "$2"
	kv "${2}_p95_ms" "$3"; kv "${2}_max_ms" "$4"; kv "${2}_jitter_ms" "$jit"
	echo "loss $loss% avg $1 p50 $2 p95 $3 max $4 jitter $jit ms"
}
ping_parse() { # raw target-label -> rows
	awk -v T="$2" '/icmp_seq=/ {
		ep = ""; if (match($0, /^\[[0-9.]+\]/)) ep = substr($0, 2, RLENGTH - 2)
		match($0, /icmp_seq=[0-9]+/); s = substr($0, RSTART + 9, RLENGTH - 9) + 0
		rtt = ""; if (match($0, /time=[0-9.]+/)) rtt = substr($0, RSTART + 5, RLENGTH - 5)
		if (!(s in row) || rtt != "") row[s] = T "," s "," ep "," rtt }
		END { for (s in row) print row[s] }' "$1" | sort -t, -k2,2n
}
sec_ping() {
	local n=${GTS9_PING_COUNT:-100} g a b
	ensure_profile || { log "profile not up"; return 1; }
	g=$(gw)
	ping -D -O -n -c "$n" -i 0.2 -W 1 -I "$IF" "$g" > ping_gateway.txt 2>&1 || true
	ping -D -O -n -c "$n" -i 0.2 -W 1 -I "$IF" 1.1.1.1 > ping_1.1.1.1.txt 2>&1 || true
	echo "target,seq,epoch,rtt_ms" > ping.csv
	ping_parse ping_gateway.txt gateway >> ping.csv
	ping_parse ping_1.1.1.1.txt 1.1.1.1 >> ping.csv
	# count requests that never got a line at all (ping -O prints most of them)
	a=$(ping_stats gateway gw); b=$(ping_stats 1.1.1.1 inet)
	sumline "ping gateway: $a; 1.1.1.1: $b"
}

sec_suspend() { # N
	local n=${1:-3} i s0 s1 cur rc tb tl ti tp end ref kx wc na errs fw okp
	echo "i,suspended,rtcwake_rc,exit_to_userspace_s,link_s,ip_ready_s,ping_s,wpa_connected_s,nm_activated_s,profile_ok,ath11k_errors,fw_boots" > suspend.csv
	for i in $(seq 1 "$n"); do
		ensure_profile || log "cycle $i: profile not up before suspend"
		s0=$(cat /sys/power/suspend_stats/success 2>/dev/null || echo 0)
		cur=$(cursor); rc=0
		log "cycle $i: rtcwake -m mem -s ${GTS9_SUSPEND_S:-20}"
		S rtcwake -m mem -s "${GTS9_SUSPEND_S:-20}" >/dev/null 2>&1 || rc=$?
		tb=$EPOCHREALTIME; tl="" ti="" tp=""
		end=$((SECONDS + 60))
		while [ $SECONDS -lt $end ]; do
			[ -n "$tl" ] || { iw dev "$IF" link 2>/dev/null | grep -q '^Connected' && tl=$EPOCHREALTIME; }
			[ -n "$ti" ] || { ready && ti=$EPOCHREALTIME; }
			[ -z "$ti" ] || [ -n "$tp" ] || { ping_ok && tp=$EPOCHREALTIME; }
			[ -z "$tp" ] || [ -z "$tl" ] || break
			sleep 0.1
		done
		s1=$(cat /sys/power/suspend_stats/success 2>/dev/null || echo 0)
		sleep 1
		jsince "$cur" > "$C/susp.log"
		kx=$(awk '/PM: suspend exit/ { print $1; exit }' "$C/susp.log")
		ref=${kx:-$tb}
		wc=$(awk '/CTRL-EVENT-CONNECTED/ { print $1; exit }' "$C/susp.log")
		na=$(awk -v IF="$IF" 'index($0, "device (" IF "): Activation: successful") { print $1; exit }' "$C/susp.log")
		errs=$(grep -ciE 'ath11k.*(timeout|fail|crash|error|restart)' "$C/susp.log" || true)
		fw=$(grep -c 'fw_version' "$C/susp.log" || true)
		okp=$(on_uuid "$PUUID" && echo 1 || echo 0)
		echo "$i,$([ "$s1" -gt "$s0" ] && echo 1 || echo 0),$rc,$(rel "$ref" "$tb"),$(rel "$ref" "$tl"),$(rel "$ref" "$ti"),$(rel "$ref" "$tp"),$(rel "$ref" "$wc"),$(rel "$ref" "$na"),$okp,$errs,$fw" >> suspend.csv
		if [ -z "$tp" ]; then
			red < "$C/susp.log" > "fail_$i.log"
			log "cycle $i: NO gateway ping within 60 s of resume; recovering"
			ensure_profile || log "cycle $i: recovery failed"
		else
			log "cycle $i: ping ok $(rel "$ref" "$tp") s after suspend exit"
		fi
		sleep "${GTS9_SUSPEND_GAP:-10}"
	done
	local ok st
	ok=$(awk -F, 'NR > 1 && $7 != "NA"' suspend.csv | wc -l)
	kv cycles "$n"; kv recovered "$ok"
	kv suspended "$(awk -F, 'NR > 1 && $2 == 1' suspend.csv | wc -l)"
	for c in link_s ip_ready_s ping_s; do
		st=$(colstats suspend.csv "$c"); set -- $st
		kv "${c}_p50" "$2"; kv "${c}_p95" "$4"; kv "${c}_max" "$5"
	done
	kv within_10s "$(awk -F, 'NR > 1 && $7 != "NA" && $7 <= 10' suspend.csv | wc -l)"
	kv ath11k_errors "$(awk -F, 'NR > 1 { s += $11 } END { print s + 0 }' suspend.csv)"
	sumline "suspend: $(sed -n 's/^suspended=//p' summary.kv)/$n suspended, $ok/$n back (ping), $(sed -n 's/^within_10s=//p' summary.kv) within 10 s; ping_s p50 $(sed -n 's/^ping_s_p50=//p' summary.kv) max $(sed -n 's/^ping_s_max=//p' summary.kv); link_s p50 $(sed -n 's/^link_s_p50=//p' summary.kv); ath11k errors $(sed -n 's/^ath11k_errors=//p' summary.kv)"
}

sec_radio_storm() { # N
	local n=${1:-10} i cur t0 tc tp end same manual errs
	echo "i,connected_s,ping_s,autoconnected_to_profile,manual_up,ath11k_errors,ok" > storm.csv
	for i in $(seq 1 "$n"); do
		ensure_profile || log "storm $i: profile not up before"
		cur=$(cursor)
		nmcli radio wifi off; sleep "${GTS9_STORM_OFF:-3}"
		t0=$EPOCHREALTIME; nmcli radio wifi on
		tc="" tp="" manual=0 same=0
		end=$((SECONDS + 60))
		while [ $SECONDS -lt $end ]; do ready && { tc=$EPOCHREALTIME; break; }; sleep 0.2; done
		if [ -n "$tc" ] && [ "$(active_uuid)" = "$PUUID" ]; then same=1; else manual=1; up_uuid "$PUUID" || true; fi
		wait_ping 15 && tp=$EPOCHREALTIME
		sleep 1
		errs=$(jsince "$cur" | grep -ciE 'ath11k.*(timeout|fail|crash|error|restart)' || true)
		echo "$i,$(rel "$t0" "$tc"),$(rel "$t0" "$tp"),$same,$manual,$errs,$([ -n "$tp" ] && echo 1 || echo 0)" >> storm.csv
		log "storm $i: connected $(rel "$t0" "$tc") s, ping $(rel "$t0" "$tp") s, autoconnect-to-profile=$same"
		sleep "${GTS9_STORM_GAP:-5}"
	done
	local ok st
	ok=$(awk -F, 'NR > 1 && $7 == 1' storm.csv | wc -l)
	kv cycles "$n"; kv ok "$ok"
	st=$(colstats storm.csv ping_s); set -- $st
	kv ping_s_p50 "$2"; kv ping_s_p95 "$4"; kv ping_s_max "$5"
	kv autoconnected_to_profile "$(awk -F, 'NR > 1 && $4 == 1' storm.csv | wc -l)"
	kv ath11k_errors "$(awk -F, 'NR > 1 { s += $6 } END { print s + 0 }' storm.csv)"
	sumline "radio_storm: $ok/$n back; ping_s p50 $2 p95 $4 max $5; autoconnect to this profile $(sed -n 's/^autoconnected_to_profile=//p' summary.kv)/$n; ath11k errors $(sed -n 's/^ath11k_errors=//p' summary.kv)"
	ensure_profile >/dev/null || true
}

sec_soak() { # minutes
	local min=${1:-60} g cur pp end nb ts
	ensure_profile || { log "profile not up"; return 1; }
	g=$(gw); cur=$(cursor)
	ping -D -O -n -i 1 -W 1 -w $((min * 60)) -I "$IF" "$g" > ping_raw.txt 2>&1 &
	pp=$!; echo "$pp" > "$ST/soak_ping.pid"
	echo "epoch,signal_dbm,beacon_signal_avg,tx_mbps,rx_mbps,beacon_loss,tx_failed,tx_retries,connected" > station.csv
	end=$((SECONDS + min * 60)); nb=$((SECONDS + ${GTS9_SOAK_BURST_MIN:-5} * 60))
	[ "${GTS9_TP_MODE:-lan}" = internet ] && echo "epoch,bytes,seconds,mbps,http" > bursts.csv
	while [ $SECONDS -lt $end ]; do
		S iw dev "$IF" station dump 2>/dev/null | awk -F'\t+' -v ts="$(date +%s)" '
			/^Station/ { c = 1 } /signal avg:/ && !/beacon/ { s = $3 } /beacon signal avg:/ { bs = $3 }
			/tx bitrate:/ { split($3, a, " "); tx = a[1] } /rx bitrate:/ { split($3, b, " "); rx = b[1] }
			/beacon loss:/ { bl = $3 } /tx failed:/ { tf = $3 } /tx retries:/ { tr = $3 }
			END { gsub(/[^0-9.-]/, "", s); gsub(/[^0-9.-]/, "", bs)
			printf "%s,%s,%s,%s,%s,%s,%s,%s,%d\n", ts, s, bs, tx, rx, bl + 0, tf + 0, tr + 0, c }' >> station.csv
		if [ "${GTS9_TP_MODE:-lan}" = internet ] && [ $SECONDS -ge $nb ]; then
			nb=$((SECONDS + ${GTS9_SOAK_BURST_MIN:-5} * 60))
			curl --interface "$IF" -sS -o /dev/null --max-time 60 -w "$(date +%s),%{size_download},%{time_total},%{speed_download},%{http_code}\n" \
				'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null |
				awk -F, '{ printf "%s,%s,%s,%.1f,%s\n", $1, $2, $3, $4 * 8 / 1e6, $5 }' >> bursts.csv
		fi
		ts=$((end - SECONDS)); [ "$ts" -gt 60 ] && ts=60; [ "$ts" -gt 0 ] && sleep "$ts"
	done
	wait "$pp" 2>/dev/null; rm -f "$ST/soak_ping.pid"
	echo "target,seq,epoch,rtt_ms" > ping.csv
	ping_parse ping_raw.txt gateway >> ping.csv
	local pst outs
	pst=$(ping_stats gateway gw)
	outs=$(awk -F, 'NR > 1 { if ($4 == "") { run++ } else { if (run >= 3) { n++; if (run > mx) mx = run } run = 0 } }
		END { if (run >= 3) { n++; if (run > mx) mx = run } printf "%d %d", n, mx }' ping.csv)
	kv outages_ge3s "${outs% *}"; kv longest_outage_s "${outs#* }"
	jsince "$cur" > "$C/soak.log"
	kv beacon_loss_events "$(grep -c 'CTRL-EVENT-BEACON-LOSS' "$C/soak.log" || true)"
	kv disconnects "$(grep -c 'CTRL-EVENT-DISCONNECTED' "$C/soak.log" || true)"
	kv deauth_disassoc "$(grep -cE "$IF: (deauthenticated from|disassociated from|deauthenticating from)" "$C/soak.log" || true)"
	kv conn_lost "$(grep -c "$IF: Connection to AP" "$C/soak.log" || true)"
	kv ath11k_errors "$(grep -ciE 'ath11k.*(timeout|fail|crash|error|restart)' "$C/soak.log" || true)"
	kv fw_boots "$(grep -c 'fw_version' "$C/soak.log" || true)"
	kv sta_beacon_loss_delta "$(awk -F, 'NR == 2 { a = $6 } NR > 1 { b = $6 } END { print b - a }' station.csv)"
	kv signal_min_dbm "$(awk -F, 'NR > 1 && $2 != "" { if (m == "" || $2 < m) m = $2 } END { print m }' station.csv)"
	kv still_on_profile "$(on_uuid "$PUUID" && echo yes || echo no)"
	if [ -f bursts.csv ]; then
		kv burst_down_mean_mbps "$(awk -F, 'NR > 1 { s += $4; n++ } END { printf "%.1f", n ? s / n : 0 }' bursts.csv)"
	fi
	grep -E 'CTRL-EVENT-(BEACON-LOSS|DISCONNECTED)|deauthenticat|disassociated|Connection to AP|ath11k' "$C/soak.log" | red > soak_events.log
	sumline "soak ${min} min: ping gw $pst; outages>=3s $(sed -n 's/^outages_ge3s=//p' summary.kv) (longest $(sed -n 's/^longest_outage_s=//p' summary.kv) s); beacon-loss $(sed -n 's/^beacon_loss_events=//p' summary.kv) disconnects $(sed -n 's/^disconnects=//p' summary.kv) deauth/disassoc $(sed -n 's/^deauth_disassoc=//p' summary.kv) ath11k errors $(sed -n 's/^ath11k_errors=//p' summary.kv) fw boots $(sed -n 's/^fw_boots=//p' summary.kv); min signal $(sed -n 's/^signal_min_dbm=//p' summary.kv) dBm; on profile at end: $(sed -n 's/^still_on_profile=//p' summary.kv)"
}

kv2json() {
	python3 - <<'PY'
import json
d = {}
for l in open("summary.kv"):
    k, _, v = l.rstrip("\n").partition("=")
    if not k:
        continue
    s = v.lstrip("-")
    if s.isdigit():
        v = int(v)
    elif s.replace(".", "", 1).isdigit():
        v = float(v)
    d[k] = v
json.dump(d, open("result.json", "w"), indent=1, sort_keys=True)
PY
}

# ------------------------------------------------------------ quick commands
kill_pidfile() {
	local f=$1 p
	[ -f "$f" ] || return 0
	p=$(cat "$f"); kill -- "-$p" 2>/dev/null || kill "$p" 2>/dev/null || true
	rm -f "$f"
}
do_restore() {
	local f ru
	for f in "$ST"/*.pid; do kill_pidfile "$f"; done
	if [ -f "$ST/ps_orig" ]; then S iw dev "$IF" set power_save "$(cat "$ST/ps_orig")" && rm -f "$ST/ps_orig"; fi
	if [ -r "$KNOB" ] && [ "$(cat "$KNOB")" != 0 ]; then S sh -c "echo 0 > $KNOB" && log "restore: input_disable -> 0"; fi
	nmcli radio wifi on >/dev/null 2>&1 || true
	if [ "$RESTORE" != none ]; then
		ru=$(uuid_of "$RESTORE")
		if [ -z "$ru" ]; then log "restore: no profile named like the --restore argument"
		elif ! on_uuid "$ru"; then
			up_uuid "$ru" || { sleep 5; up_uuid "$ru"; } || log "restore: could not activate the restore profile"
		fi
		log "restore: state=$(nm_state) on_restore_profile=$(on_uuid "$ru" && echo yes || echo no) ps=$(iw dev "$IF" get power_save 2>/dev/null | sed 's/.*: //')"
	fi
}

case ${1:-} in
start)
	SEC=$2; ARG=${3:-}; O=$W/out/$SEC
	[ -n "$PUUID" ] || { log "no NM profile with that name"; exit 1; }
	rm -rf "$O"; mkdir -p "$O"
	export SUDOPW
	setsid bash "$0" run "$SEC" "$ARG" </dev/null >"$O/run.log" 2>&1 &
	echo $! > "$ST/section.pid"
	exit 0 ;;
run)
	SEC=$2; ARG=${3:-}; O=$W/out/$SEC
	cd "$O" || exit 1
	trap 'rc=$?; echo "$rc" > "$O/.rc"; rm -f "$ST/section.pid"' EXIT
	trap 'exit 143' TERM INT HUP
	cur0=$(cursor)
	log "section $SEC${ARG:+ $ARG} start (kernel $(uname -r))"
	rc=0; "sec_$SEC" ${ARG:+"$ARG"} || rc=$?
	journalctl --after-cursor "$cur0" -o short-precise -q --no-pager \
		SYSLOG_IDENTIFIER=gts9-wifi-state SYSLOG_IDENTIFIER=gts9-wifi-event SYSLOG_IDENTIFIER=wpa_supplicant + _TRANSPORT=kernel 2>/dev/null |
		grep -aE 'gts9-wifi|ath11k|wlp1s0: (deauth|disassoc|authentication|association|Connection to AP|Limiting)|PM: suspend (entry|exit)|CTRL-EVENT-(DISCONNECTED|BEACON-LOSS|ASSOC-REJECT|AUTH-REJECT|SSID-TEMP-DISABLED|SCAN-FAILED)|timed out' |
		red > events.log
	kv fw_error_lines "$(grep -ciE 'ath11k.*(wmi command .* timeout|firmware crashed|stopped responding|failed to|RDDM|Hardware restart)' events.log || true)"
	kv event_lines "$(wc -l < events.log)"
	[ -f summary.kv ] && kv2json
	log "section $SEC done rc=$rc"
	exit "$rc" ;;
check)
	[ -n "$PUUID" ] || { log "no NM profile with the given name on the tablet"; exit 1; }
	command -v iperf3 >/dev/null || log "note: no iperf3 on the tablet"
	[ -x "$HELPER" ] || log "note: $HELPER missing (push the overlay) - BSS security will be unknown"
	S true || { log "sudo failed"; exit 1; }
	log "tablet ok: kernel $(uname -r), Wi-Fi state $(nm_state), profile active: $(on_uuid "$PUUID" && echo yes || echo no)" ;;
ensure) ensure_profile ;;
netinfo)
	a=$(ip -4 -o addr show dev "$IF" 2>/dev/null | awk '{ print $4; exit }')
	echo "ip=${a%/*}"; echo "prefix=${a#*/}"; echo "gw=$(gw)"; echo "state=$(nm_state)" ;;
linkinfo) link_kv ;;
scrubterms)
	nmcli -t -f UUID,TYPE connection show 2>/dev/null | awk -F: '$2 == "802-11-wireless" { print $1 }' |
	while read -r u; do
		nmcli -g connection.id,802-11-wireless.ssid connection show uuid "$u" 2>/dev/null
	done | sed 's/\\:/:/g; s/\\\\/\\/g'
	nmcli -g SSID device wifi list --rescan no 2>/dev/null | sed 's/\\:/:/g' ;;
ps_save) [ -f "$ST/ps_orig" ] || iw dev "$IF" get power_save | sed 's/.*: //' > "$ST/ps_orig"; log "power save was $(cat "$ST/ps_orig")" ;;
ps_set) S iw dev "$IF" set power_save "$2"; log "power save now $(iw dev "$IF" get power_save | sed 's/.*: //')" ;;
ps_hold)
	kill_pidfile "$ST/pshold.pid"
	want=$2 secs=$3
	export SUDOPW
	# shellcheck disable=SC2016 # expanded by the inner shell
	setsid bash -c '
		end=$((SECONDS + $3))
		while [ $SECONDS -lt $end ]; do
			sleep 30
			cur=$(iw dev "$1" get power_save | sed "s/.*: //")
			if [ "$cur" != "$2" ]; then
				printf "%s\n" "$SUDOPW" | sudo -S -p "" iw dev "$1" set power_save "$2"
				echo "$(date +%T) reassert: power save was $cur, set $2"
			fi
		done' _ "$IF" "$want" "$secs" </dev/null >"$W/pshold.log" 2>&1 &
	echo $! > "$ST/pshold.pid"
	log "holding power save $want for up to $secs s" ;;
ps_hold_stop) kill_pidfile "$ST/pshold.pid"; cat "$W/pshold.log" 2>/dev/null; rm -f "$W/pshold.log" ;;
ps_restore)
	if [ -f "$ST/ps_orig" ]; then S iw dev "$IF" set power_save "$(cat "$ST/ps_orig")"; rm -f "$ST/ps_orig"; fi
	log "power save restored: $(iw dev "$IF" get power_save | sed 's/.*: //')" ;;
iperf_srv)
	kill_pidfile "$ST/iperf.pid"
	setsid iperf3 -s -p "$2" -B "$3" </dev/null >"$W/iperf_srv.log" 2>&1 &
	echo $! > "$ST/iperf.pid"; sleep 1
	kill -0 "$(cat "$ST/iperf.pid")" 2>/dev/null || { log "iperf3 server failed: $(cat "$W/iperf_srv.log")"; exit 1; }
	log "iperf3 server on the tablet's Wi-Fi address, port $2" ;;
iperf_stop) kill_pidfile "$ST/iperf.pid" ;;
internet_tp)
	n=${GTS9_DL_CHUNKS:-4}
	for i in $(seq 1 "$n"); do
		curl --interface "$IF" -sS -o /dev/null --max-time 120 -w '%{size_download} %{time_total} %{http_code}\n' \
			'https://speed.cloudflare.com/__down?bytes=25000000' 2>/dev/null || echo "0 0 000"
	done > "$C/dl.txt"
	head -c 25000000 /dev/urandom > "$C/up.bin"
	curl --interface "$IF" -sS -o /dev/null --max-time 120 --data-binary @"$C/up.bin" -w '%{size_upload} %{time_total} %{http_code}\n' \
		'https://speed.cloudflare.com/__up' > "$C/ul.txt" 2>/dev/null || echo "0 0 000" > "$C/ul.txt"
	rm -f "$C/up.bin"
	awk '{ b += $1; t += $2; h = h (h == "" ? "" : "/") $3 } END { printf "down_bytes=%d\ndown_s=%.2f\ndown_mbps=%.1f\ndown_http=%s\n", b, t, t ? b * 8 / t / 1e6 : 0, h }' "$C/dl.txt"
	awk '{ printf "up_bytes=%d\nup_s=%.2f\nup_mbps=%.1f\nup_http=%s\n", $1, $2, $2 ? $1 * 8 / $2 / 1e6 : 0, $3 }' "$C/ul.txt" ;;
kill) kill_pidfile "$ST/section.pid"; kill_pidfile "$ST/soak_ping.pid" ;;
restore) do_restore ;;
*) echo "unknown command ${1:-}" >&2; exit 2 ;;
esac

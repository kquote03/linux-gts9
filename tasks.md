# Tasks

Tracker for the 2026-11-30 autonomous work plan. Evidence goes in `docs/porting-log.md`;
this file only tracks status. `[ ]` open, `[~]` in progress, `[x]` verified on hardware,
`[-]` closed without success (reason given).

Hard limits: no writes to firmware partitions, no newer Samsung firmware, no repartitioning.

## 0. Setup
- [x] Commit pending Session 28/29 work, ignore kbuild artifacts
- [x] `scripts/push-overlay.sh` (push overlays to the live tablet)
- [x] `GTS9_DESKTOP=kde` path in `scripts/build-fedora-rootfs.sh`, `rootfs/overlay-kde/`
- [x] Fresh verified boot-set backup before the first flash (`backups/boot-set-20261205-twrp-pre-session31/`, identical to the Fedora-side capture)

## A. Accelerated Windows ARM VM (top priority)
- [-] A1 Research: SM8550/Gunyah devices with EL2 or unsigned guests — CLOSED: none exist; vendor-confirmed protected-only, floor SM8650+
- [-] A1 Research: post-CYD9 advisories — one SM8550 hyp CVE (CVE-2025-21476, no PoC); policy is config not vuln
- [x] A1 Research: Windows ARM guest stack documented (ready if the firmware gate ever opens)
- [-] A2 Signed-VM reuse — CLOSED: no VM image partition; PIL signature covers kernel+DTB+ramdisk
- [-] A3 Unexplored RM surface — hypervisor-core ELF + EL2-exit SMC analysed and probed; nothing reachable
- [-] A4 EL2-exit SMC 0x02000121 — CLOSED: probe run on hardware, available=0 (controls validate the negative)
- [-] A5 Guest execution — no hardware-accelerated route exists on this firmware (user bars firmware flashing); all avenues closed

## B. Sleep drain and charging
- [x] Bundle-script cmdline defaults match deployed cmdline-A; lowpower profile added
- [~] lowpower cmdline profile ready (stepwise drop) — needs flash
- [x] qcrypto disabled (kernel #7: no qce driver bound); PCIe diagnostic live (WLAN link kept up in suspend, ath11k D3hot); new lead: xo.lvl never written
- [x] geni_i2c -13 on resume — fixed by touch PM callbacks (337 per boot on #6 → 0 on #7)
- [ ] cxsd/aosd/ddr counters non-zero across suspend (WLAN link/PCIe votes ruled out on #9: still 0)
- [ ] Multi-hour battery-only drain measurement (charger-input disable knob + rtcwake)
- [x] Idle dim/screen-off/suspend and idle auto-lock left at KDE defaults for the user to configure (user choice 2026-12-05); only power key, lid and lock-on-resume are set
- [~] Charging: input_disable knob (/sys/bus/i2c/devices/2-0049/input_disable), watchdog service, AICL, pump gate — flashed (#7), rate on a real charger not yet measured; AFC deferred (needs MUIC irqs)

- [x] Wi-Fi firmware (WLAN.HSP.2.0) wedge: not caused by suspend (also hits while awake; suspend cleared it). ath11k now restarts the firmware on a lost scan abort / WMI credit stall (test hook verified on #9); the trigger itself was not reproduced locally; stock Gen2/no-L0s link config left as a lead
- [x] WLAN PCIe link now goes to L2 with controller/PHY/ICC off in every suspend (Root Port no longer advertises hotplug; endpoint power kept for BT): 27/27 cycles on #9, Wi-Fi + BT fine; aosd/cxsd/ddr still 0

- [x] Clock: NTP was never running (gts9wifi-chronyd alias collided with chronyd.service) — stock chronyd enabled and syncing; read-only PMIC RTC + saved offset restores the time at boot (gts9-rtc-offset; real reboot verified 2026-12-05: correct at 6.8 s, NTP correction 7.9 ms)

- [x] BLE keyboard did not reconnect after sleep: it hops to address+1 after the reconnect lost during suspend; `gts9-bt-trust --aliases N` accepts its pairing on the next N addresses (user-confirmed 2026-12-05)

## C. Responsiveness
- [x] zram zstd 1.5x + swappiness 150 + page-cluster 0, swappiness=1 removed (applied live; 9.7G zram confirmed after reboot)
- [x] systemd-oomd policy applied; MGLRU min_ttl_ms left 0 (higher values OOM-killed with swap free)
- [x] Background services trimmed (applied live)
- [x] gts9wifi-audio-init moved to sound.target; boot 45.7->22.1 s
- [x] CPU policy7 idle reading is cosmetic (schedutil); GPU/UFS devfreq sane
- [x] Before/after measured (out/perf-20261130/); re-measure after clean reboot

## D. Camera
- [x] Boot-time focus udev rule removed (also moved off the live rootfs — push-overlay never deletes); click-gone confirmation pending by ear
- [~] dw9808 soft landing + deferred init — module installed on device (#7), click by ear pending
- [x] Rear eeprom@58 node — at24 11-0058 32 KiB read-only detected on #7; dump + calibration analysis pending
- [~] DPC libcamera patch 0009 (ASan-tested offline) — needs flash + dark-frame test

## E. Pick-up-and-use
- [x] Power button = sleep (verified live); lock-on-resume config applied, return-locked UNVERIFIED
- [x] Autologin verified live; numeric PIN set. Lock-screen number pad worked (digits hint patched into MainBlock.qml) but was removed at the user's request (2026-12-05): the hint is static, so an alphanumeric password could not be typed on screen. Waiting for an upstream KDE option; the greeter shows the full keyboard
- [x] Hall SW_LID gpio107 — works on #7 (LidClosed=false with cover open); logind ignores the lid (boot-time suspend hang) and PowerDevil LidAction=0: the cover never sleeps the tablet for now (user choice)
- [~] Auto-rotate root-caused (SSC QMI never publishes + wrong iio-sensor-proxy build); KDE branch rebuilds libssc; not fixed
- [ ] Iris hardware video decode — not started
- [~] Touch env/scale defaults in overlay-kde — partially verified

## F. Optimization run (Session 32, 2026-12-05)
- [~] Baseline: scripts/gts9-perf-snapshot.sh, out/perf-20261205/baseline/
- [x] Power profiles in the KDE battery applet (power-saver / balanced / performance): tuned + tuned-ppd, all three verified over D-Bus (sysfs values applied and reverted); persisted across reboot
- [ ] GPU devfreq tuning, KWin/Firefox/Vulkan on hardware paths
- [~] Hardware video decode (iris): GStreamer v4l2h264dec/h265dec/vp9dec verified (playbin3 picks them); mpv only VP9 (Fedora ffmpeg-free has no h264/hevc v4l2m2m); Firefox not yet tested
- [x] Services trimmed (Waydroid on demand via D-Bus activation verified; ModemManager, rsyslog, atd, ...), THP madvise (applied, survives reboot)
- [~] Storage: swapfile 9 GB -> 4 GB done (20 GB free); UFS I/O scheduler not yet compared
- [x] Wi-Fi power save re-measured (out/perf-20261205/wifi-ps/: -230 mW screen-off idle, +~70 ms inbound latency): on only in balanced-on-battery and power-saver
- [ ] Boot critical path (panel-coldboot-recover, wait-sensor-proxy)
- [ ] Kernel #10 optimized (ThinLTO, PREEMPT_DYNAMIC/LAZY, RCU_LAZY, TEO, sched_ext) A/B measured
- [ ] Lowpower cmdline flashed
- [ ] Before/after summary in out/perf-20261205/summary.md
- [~] Flatpak-install hang (boot -2, #10): no capture survived (ramoops region loses contents across reboots); ICE clock 201.5 -> 100 MHz (201.5 is out of spec at the LOW_SVS CX the HLOS votes) in out/kernel-opt10b (superseded by #10d: override removed); not reproduced in 13 min of synthetic I/O + memory stress
- [x] Kernel #10d (2026-12-05, flashed vendor_boot only): ICE clock override removed entirely (DTB byte-identical to #9's; ICE 19.2 MHz); #10b (100 MHz) superseded, never flashed. Regression + 3x rtcwake OK; fio seqread back to 303 MB/s (#10: 414), out/perf-20261205/k10d/
- [-] Kernel #10c crash capture: ramoops region decays across the cold PSCI reset (DBGC header + bit-flipped text, ecc 0); a warm reset test (reboot mode warm) left the tablet unresponsive, needs a force-restart; #10c not built

## G. Wi-Fi (Session 33, 2026-12-06)
- [x] Baseline on #10/#10d: home 5 GHz + 2.4 GHz, reconnect/suspend/storm/soak/throughput (out/wifi-20261206/)
- [x] Country from the timezone at boot (kernel #11b: user reg hints + ath11k-s33-0301 + gts9-wifi-country): phy AE from boot, no US phase, no 11d switch, kept across resume
- [x] Ch12/13 disabled: ath11k intersected every country with the board's US regd (firmware already gives 2402-2482); #11c ath11k-s33-0302 gts9_all_channels: country table unclipped + every other supported channel passive (NO_IR). Ch13 home AP visible and joinable (HT40, ~250/190 Mbit/s)
- [ ] Joining an AP on a passive out-of-country channel (ch14, ch144, upper 6 GHz): firmware scans them, join unverified (no such AP)
- [x] Radio on -> connected 8.7 s -> ~4.9 s: skip re-applying an unchanged regd (#11d ath11k-s33-0303; wpa_supplicant 6 GHz "crossed domain" rescan)
- [ ] tailscaled restarts systemd-resolved on every Wi-Fi link change; hits the start limit after radio-toggle storms

## Still needs the user
- Listen for the camera click across a few cold boots

# Tasks

Tracker for the 2026-11-30 autonomous work plan. Evidence goes in `docs/porting-log.md`;
this file only tracks status. `[ ]` open, `[~]` in progress, `[x]` verified on hardware,
`[-]` closed without success (reason given).

Hard limits: no writes to firmware partitions, no newer Samsung firmware, no repartitioning.

## 0. Setup
- [x] Commit pending Session 28/29 work, ignore kbuild artifacts
- [x] `scripts/push-overlay.sh` (push overlays to the live tablet)
- [x] `GTS9_DESKTOP=kde` path in `scripts/build-fedora-rootfs.sh`, `rootfs/overlay-kde/`
- [ ] Fresh verified boot-set backup before the first flash (BLOCKED: tablet asleep/unreachable)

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
- [~] qcrypto disabled, PCIe diagnostic patch, touch PM (geni_i2c -13) — in source, needs flash; new lead: xo.lvl never written
- [~] geni_i2c -13 on resume — touch PM callbacks added, needs flash
- [ ] cxsd/aosd/ddr counters non-zero across suspend
- [ ] Multi-hour battery-only drain measurement (charger-input disable knob + rtcwake)
- [x] KDE idle policy applied (Wi-Fi powersave left off; no SoC driver for PPD/tuned)
- [~] Charging: input_disable knob, watchdog service, AICL, pump gate relaxed — in source, needs flash; AFC deferred (needs MUIC irqs)

## C. Responsiveness
- [x] zram zstd 1.5x + swappiness 150 + page-cluster 0, swappiness=1 removed (applied live)
- [x] systemd-oomd policy applied; MGLRU min_ttl_ms left 0 (higher values OOM-killed with swap free)
- [x] Background services trimmed (applied live)
- [x] gts9wifi-audio-init moved to sound.target; boot 45.7->22.1 s
- [x] CPU policy7 idle reading is cosmetic (schedutil); GPU/UFS devfreq sane
- [x] Before/after measured (out/perf-20261130/); re-measure after clean reboot

## D. Camera
- [x] Boot-time focus udev rule removed (needs flash to confirm click gone)
- [~] dw9808 soft landing + deferred init — in source, needs flash
- [~] Rear eeprom@58 node + dump-camera-eeprom.py — in source, needs flash
- [~] DPC libcamera patch 0009 (ASan-tested offline) — needs flash + dark-frame test

## E. Pick-up-and-use
- [x] Power button = sleep (verified live); lock-on-resume config applied, return-locked UNVERIFIED
- [~] Autologin verified live; PIN not set (user runs `sudo passwd x716b`); on-screen keypad unverified
- [~] Hall SW_LID gpio107 in DTS — needs flash
- [~] Auto-rotate root-caused (SSC QMI never publishes + wrong iio-sensor-proxy build); KDE branch rebuilds libssc; not fixed
- [ ] Iris hardware video decode — not started
- [~] Touch env/scale defaults in overlay-kde — partially verified

## Blocked on hardware (tablet asleep, USB link down on resume — press side key)
- Flash a test kernel (sleep/charging/camera/hall) after the `docs/boot-strategy.md` backup
- Run the EL2-exit probe (A4) once reachable
- Set the numeric PIN: `sudo passwd x716b`
- Reboot to apply zram 1.5x; confirm lock-on-resume and the lock-screen keypad

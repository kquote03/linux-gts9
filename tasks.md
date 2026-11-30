# Tasks

Tracker for the 2026-11-30 autonomous work plan. Evidence goes in `docs/porting-log.md`;
this file only tracks status. `[ ]` open, `[~]` in progress, `[x]` verified on hardware,
`[-]` closed without success (reason given).

Hard limits: no writes to firmware partitions, no newer Samsung firmware, no repartitioning.

## 0. Setup
- [~] Commit pending Session 28/29 work, ignore kbuild artifacts
- [ ] `scripts/push-overlay.sh` (push overlays to the live tablet)
- [ ] `GTS9_DESKTOP=kde` path in `scripts/build-fedora-rootfs.sh`, `rootfs/overlay-kde/`
- [ ] Fresh verified boot-set backup before the first flash

## A. Accelerated Windows ARM VM (top priority)
- [~] A1 Research: SM8550/Gunyah devices with EL2 or unsigned guests (2025-2026)
- [~] A1 Research: hypervisor/RM/TZ bugs fixed after this firmware's patch level (CYD9)
- [~] A1 Research: Windows ARM guest requirements under Gunyah vs KVM
- [ ] A2 Inventory signed VM images on the device; test the PIL-auth launch path
- [ ] A3 Unexplored RM surface (DONATE, cross-VM parcels, hypervisor core ELF, raw hypercalls)
- [ ] A4 Boot-chain EL2 hand-off analysis (abl/xbl/hyp, read-only)
- [ ] A5 Guest execution: bare-metal -> Linux -> Windows 11 ARM

## B. Sleep drain and charging
- [ ] Bundle-script cmdline defaults match the deployed vendor_boot
- [ ] Drop clk_ignore_unused / regulator_ignore_unused / earlycon / loglevel=8 (stepwise)
- [ ] Sleep-set capture; qcrypto ebi vote; pcie MEM vote; dwc3; UART; GMU sync_state; bi_tcxo
- [ ] geni_i2c -13 on resume
- [ ] cxsd/aosd/ddr counters non-zero across suspend
- [ ] Multi-hour battery-only drain measurement (charger-input disable knob + rtcwake)
- [ ] Awake idle: Wi-Fi powersave, power profile, KDE idle policy
- [ ] Charging: measure 0-20 %; precharge/low-voltage; pump start gate; AFC 9 V; PPS validation

## C. Responsiveness
- [ ] zram zstd + swappiness + page-cluster, remove swappiness=1, swapfile priority
- [ ] systemd-oomd policy, MGLRU min_ttl_ms
- [ ] Trim background services (baloo, akonadi, discover notifier, abrt, plocate, fwupd, NM-wait-online)
- [ ] gts9wifi-audio-init 29 s boot delay
- [ ] CPU policy7 idle frequency, GPU devfreq, compositor uclamp
- [ ] Before/after PSI and app-switch measurement

## D. Camera
- [ ] Remove boot-time focus write (udev rule)
- [ ] dw9808 soft landing + ramp from rest + deferred init
- [ ] EEPROM nodes, calibration dump
- [ ] Defect-pixel correction in the software ISP; dark-frame before/after

## E. Pick-up-and-use
- [ ] Power button = lock + sleep (powerdevil + logind)
- [ ] Autologin at boot, PIN unlock on wake with on-screen keypad
- [ ] Hall sensor as SW_LID (gpio107): cover open wakes, close sleeps
- [ ] Auto-rotate (SSC / iio-sensor-proxy boot failure)
- [ ] Iris hardware video decode verified and enabled in browser/mpv
- [ ] Touch-friendly Plasma defaults

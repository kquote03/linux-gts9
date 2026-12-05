# Hardware facts — Samsung Galaxy Tab S9 5G (SM-X716B)

Ground-truth reference for this project. Every fact below is tagged with a
confidence level:

- **measured** — verified directly against this exact physical tablet or a
  backup taken from it.
- **inherited** — taken from the `ubuntu-galaxy-tab-s9ultra` reference port
  for the sibling SM-X910, not yet re-verified on X716 hardware. Treat as a
  hypothesis, not a fact, until confirmed.
- **assumed** — a reasonable guess with no direct verification either way.

Update this file as facts are confirmed or invalidated — later phases should
cite this document instead of re-deriving these details.

## Device identity

- Model: `SM-X716B`, chipset Qualcomm Snapdragon 8 Gen 2 (SM8550, codename
  "kalama"), Adreno 740 GPU. **measured** (`ro.product.model`, DTS compatible
  strings in stock kernel source).
- Stock OS: Android 15, build `AP3A.240905.015.A2X716BXXU5CYD9`. **measured**
  (`ro.build.fingerprint`).
- Stock kernel: Linux 5.15.153, GKI `android13-8` branch, Google ACK + Qualcomm
  msm-kernel downstream. **measured** (kernel version string in `boot.emmc.win`
  and `/proc/version` on-device).
- Devicetree model string: `"Samsung GTS9 PROJECT (board-id,04)"`. **measured**
  (`/proc/device-tree/model` while booted to stock Android — board-id 04 is
  this specific unit's board revision).

## Last verified rollback point

**Current internal-install backup (2026-09-26):**
`backups/2026-09-26-internal-excluding-userdata/`. At the user's explicit
request during capture, userdata was excluded to finish sooner. All exposed
UFS sectors outside userdata were captured and verified against independent
device and saved-file hashes. `manifest.json` records the excluded range and
verified ranges. The sparse `sda.img` is **not a complete disk image** and
must never be restored wholesale. Android userdata has no complete rollback
image; the abandoned capture in `backups/2026-09-26-full-internal/` is partial.

Fedora now runs from `/dev/sda34`, label `X716B_INTERNAL`, partition size
112,682,037,248 bytes. Its ext4 filesystem grew to 27,510,263 4096-byte
blocks within that unchanged partition. All 85 partition starts/sizes and
all six pairs of GPT regions were verified unchanged after boot.
Only userdata, init_boot and vendor_boot were intentionally written.
All bytes outside those three partitions matched the backup immediately
before the first boot. See Session 26 and `docs/internal-storage.md`.

Historical boot-only rollback points follow.

Fresh TWRP backup on 2026-09-19, stored at
`backups/2026-09-19-wifi-hotspot/`, using `scripts/backup-boot-set.sh`
before the hotspot-fix flash. Each image has the exact measured partition
size and matches both the pre-read and post-read device SHA256. All four
are byte-identical to the earlier SSH backup at
`backups/2026-09-16-camera-power-ssh/`. This preserves the deployed Fedora
kernel #89 and its existing DTB/ramdisks. No partition was written while
taking this backup.

| Partition | Size (bytes) | sha256 |
|---|---|---|
| `boot` | 100,663,296 | `1576195bd0cc6e9bafbf549bcd893b4a10edc4086f351ec92a3675a07a41377c` |
| `init_boot` | 8,388,608 | `0517e8be3ec2adeb2e0f62a1fc131b67f9e9abe56b8a177fb0a091cc7375d7b3` |
| `vendor_boot` | 100,663,296 | `256039eec1b2fb7567713e427c436ef221ddb4f4ebf544d48f900515df9b8ad5` |
| `dtbo` | 16,777,216 | `bd7149dbc4c606da7510d5a65af4a7244b011f151282f52b8f513d5f7d984624` |

### 2026-09-16 second-flash capture (superseded; contaminated stream)

Fresh `boot`/`init_boot`/`vendor_boot`/`dtbo` backup taken directly via
TWRP `adb exec-out dd` on 2026-09-16, immediately before this session's
flash of the `dev_info_ratelimited`-corrected CSI2-IRQ-logging kernel
(the camera-bringup-continuation session, second flash of the day).
Pulled off-device and hash-verified to match the on-device partitions
exactly. Stored at `backups/2026-09-16-camera-bringup-2/` (gitignored —
binary artifacts aren't committed). Supersedes the same-day
`backups/2026-09-16-camera-bringup/` rollback point below (this one
reflects the device's actual current state — the CSI2-logging kernel
whose real-hardware `dev_dbg` output was found to be silent, one flash
later than the previous rollback point's underlying content).

| Partition | Size (bytes) | sha256 |
|---|---|---|
| `boot` | 100,663,387 | `e2e3b9e322e3ff14bfcffe5c1d4c95fb3a76395cb9e4be51515acf49038680cd` |
| `init_boot` | 8,388,696 | `58f6884941321f5e51d9aa30735f927df3f8820bbfcc0acd062964ee15a49a4f` |
| `vendor_boot` | 100,663,387 | `079e63475e17b9b3b2e39a3e1cdd62489cbcb0cf6d67853499cb71b6f00bce4a` |
| `dtbo` | 16,777,304 | `13786dd7b9ae8f5a53b7b699d929908deea9d9a0bc1f7fc8d0a50a69745004d8` |

Correction discovered during camera implementation: the extra 88–91 bytes
are ASCII `dd` record counts and throughput appended by `adb exec-out`, not
larger partitions. The actual sizes are 100,663,296 / 8,388,608 /
100,663,296 / 16,777,216 bytes. The oversized originals are retained as
historical evidence and must not be flashed directly. Their published hashes
include diagnostic text and do not establish equality with raw partitions.
The exact-sized, independently verified SSH backup above supersedes them.

### 2026-09-16 rollback point, first flash of the day (superseded, kept for history)

Fresh `boot`/`init_boot`/`vendor_boot`/`dtbo` backup taken directly via
TWRP `adb exec-out dd` on 2026-09-16, immediately before this session's
flash of the CSI2-IRQ-logging kernel + throttled-relay rootfs (the
camera-bringup-continuation session). Pulled off-device and hash-verified
to match the on-device partitions exactly. Stored at
`backups/2026-09-16-camera-bringup/` (gitignored — binary artifacts
aren't committed). Supersedes the 2026-09-15 rollback point below.

| Partition | Size (bytes) | sha256 |
|---|---|---|
| `boot` | 100,663,296 | `e2915a58484096c028f35d0f7d5d3172f4992e4c313df123ec1c361ac4eddea5` |
| `init_boot` | 8,388,608 | `0517e8be3ec2adeb2e0f62a1fc131b67f9e9abe56b8a177fb0a091cc7375d7b3` |
| `vendor_boot` | 100,663,296 | `b377d9e8185a9b2458fa242ba30765f246a667a66b594e1183e5c8e725061848` |
| `dtbo` | 16,777,216 | `bd7149dbc4c606da7510d5a65af4a7244b011f151282f52b8f513d5f7d984624` |

### 2026-09-26 rollback point (before the Session 25 charging image)

Raw backup taken in TWRP with `scripts/backup-boot-set.sh` to
`backups/2026-09-26-pre-charging-session25/` (untracked). Restore with
`scripts/flash-boot-set.sh` using those four files.

| Partition | sha256 |
|---|---|
| `boot` | `23bf6a2b14092bd2b673b4883017854f79ba46feb8b68c421e0df5f2913bc426` |
| `init_boot` | `c3b346f46c787de066eaba32e9af69416d8c64e164ec00775a5f833a4c2f41be` |
| `vendor_boot` | `e145c5d224d1ba34a8879c650cb113038c1c72160828db0587f1f2e7b9995823` |
| `dtbo` | `f98acb7d0de343fde3134c7e50b9ae6c70dc1cae6622031e3976037c97883f67` |

### 2026-09-15 rollback point (superseded, kept for history)

Fresh `boot`/`init_boot`/`vendor_boot`/`dtbo` backup taken directly via
TWRP `adb exec-out dd` (not TWRP's own nandroid UI) on 2026-09-15,
immediately before the camera bring-up session's first flash of this
branch's boot images. Pulled off-device and hash-verified to match the
on-device partitions exactly. Stored at
`backups/2026-09-15-camera-bringup/` (gitignored — binary artifacts
aren't committed). Superseded the 2026-09-05 rollback point below, which
was already stale by then (the device had been reflashed multiple times,
including the same-day 2026-09-15 reliability session's own boot-only
backup at `backups/2026-09-15-reliability/`).

| Partition | Size (bytes) | sha256 |
|---|---|---|
| `boot` | 100,663,296 | `63e5936e7bae4dc4ae388c7015f1b0275999634eeed38ab4c95cd1b590706df4` |
| `init_boot` | 8,388,608 | `b3b3ae6c38719a133b1abe57d0bc87fee84635022f845352d90ce831e3806f14` |
| `vendor_boot` | 100,663,296 | `3cc5c6efae1f9bfebe62b7ca7d090d6fd1ebece5f4b3cd3be2183b2c61be7b5f` |
| `dtbo` | 16,777,216 | `c3d5dbce86a6829891a226573693c76424b527f7dc7af2479a8351b08b0aa97a` |

### 2026-09-05 rollback point (superseded, kept for history)

Fresh `boot`/`init_boot`/`vendor_boot`/`dtbo` backup taken directly via
TWRP `dd` (not TWRP's own nandroid UI) on 2026-09-05, immediately before
the first custom flash attempt. Pulled off-device and hash-verified to
match the on-device dump exactly before the on-device tmpfs copy was
deleted. Stored at `backups/2026-09-05/` (gitignored — binary artifacts
aren't committed).

| Partition | Size (bytes) | sha256 |
|---|---|---|
| `boot` | 100,663,296 | `a8cd8194a3b5e091ffcc25f26785eafe3aef44af5dee05e02074abbc5ca71874` |
| `init_boot` | 8,388,608 | `2c5311c7f64dc474697ac9ef0ae2c199830fe2679f5a3774fa017b9f67af7bc3` |
| `vendor_boot` | 100,663,296 | `2deb5fe49d2af14023a02bf36efa0c51faf7ce875f43321bcf000aa6adc35ae4` |
| `dtbo` | 16,777,216 | `d86cd898016ef2c1819532f22904ba3ae542b1fb99795edfeb1d6f376fb3768d` |

All four sizes match this device's confirmed stock partition sizes exactly
(see the partition table below) — no surprises going into the first flash.

## Bootloader / verified boot state

- `ro.boot.flash.locked=0`, `ro.boot.verifiedbootstate=orange`,
  `ro.boot.warranty_bit=1` — bootloader unlocked. **measured**.
- `ro.secure=1`, `ro.debuggable=0` — production build, but rooted via Magisk
  (`su` returns `context=u:r:magisk:s0`). **measured**.
- `fastboot` is present as a host tool but is **not a usable flashing path**
  on this device family — Samsung devices use Download Mode/Odin instead.
  Flashing for this project goes through TWRP + `dd` to raw block devices.
  **inherited** (confirmed true for X910; not yet independently tested on
  X716, but consistent with Samsung's standard behavior across the line).
- **vbmeta already has AVB flags=2 (verification disabled).** Confirmed by
  manually parsing the AVB header at `/dev/block/by-name/vbmeta`
  (`/dev/block/sde15`): magic `"AVB0"` at offset 0, `flags` field (u32,
  big-endian) at offset `0x78` = `0x00000002`, and the `avbtool 1.1.0` release
  string lands exactly at the expected offset `0x80`, confirming the header
  layout was parsed correctly. **measured**. This means a custom-signed (or
  unsigned) boot chain should already be accepted without needing to touch
  vbmeta — a major risk reduction versus the X910 reference, which needed to
  actively ensure this state.
- No A/B slots on this device. **measured** (by-name partition map has single
  `boot`/`vendor_boot`/etc., no `_a`/`_b` suffixes).

## Partition table (by-name, from stock Android boot, root shell)

All on the main UFS LU (`sda`, ~124,141,568 KiB ≈ 118.4 GB) unless noted.

| Name | Device | Size (measured, blocks or bytes) | Confidence |
|---|---|---|---|
| `boot` | sda21 | 100,663,296 B | measured (backup + live partition) |
| `init_boot` | sda22 | 8,388,608 B | measured |
| `vendor_boot` | sda24 | 100,663,296 B | measured |
| `dtbo` | sda30 | 16,777,216 B | measured |
| `recovery` | sda23 | 107,008 KiB | measured |
| `super` (dynamic: system/vendor/product/etc.) | sda25 | 11,370,496 KiB ≈ 10.8 GB | measured |
| `userdata`/`/data` | sda34 | 110,041,052 KiB ≈ 107.5 GB, **93% full, 7.9 GB free** | measured |
| `modem` | sda20 | 197,132,288 B, FAT16 container (Samsung CP RAM-dump format) | measured (from TWRP backup) |
| `vbmeta` | **sde15** (separate LUN from `sda`) | 131,072 B | measured |

Summing all `sda` partition sizes accounts for all but ~1 MiB of the disk
(GPT header/backup overhead) — **there is no free unallocated space on the
main LU**. Any internal-storage rootfs plan requires shrinking an existing
partition; this is explicitly deferred (see README non-goals).

microSD card: `/dev/block/mmcblk1` → `mmcblk1p1`, exFAT, label `External`,
~238 GB (249,872,384 KiB), mounted at `/storage/79F9-FD08` when Android is
booted. **measured**. This is the MVP rootfs target (Phase 4).

## Boot image formats (parsed from the 2026-09-04 TWRP backup)

- `boot.emmc.win`: Android boot image header **v4**, magic `"ANDROID!"`,
  `header_size=0x630`, page size 4096 (implicit for v3/v4), `kernel_size=
  0x02b31a00` (~43.2 MiB), `ramdisk_size=0`. Kernel string: `Linux version
  5.15.153-android13-8-ab`. **measured**.
- `init_boot.emmc.win`: header v4, `kernel_size=0`, `ramdisk_size=0x0016aed3`
  (~1.42 MiB) — GKI 2.0 generic-ramdisk-only image. **measured**.
- `vendor_boot.emmc.win`: magic `"VNDRBOOT"`, header v4, `page_size=4096`,
  `kernel_addr=0x00008000`, `ramdisk_addr=0x02000000`,
  `vendor_ramdisk_size≈12.75 MiB`. Vendor cmdline captured verbatim:
  ```
  video=vfb:640x400,bpp=32,memsize=3072000 printk.devkmsg=on
  firmware_class.path=/vendor/firmware_mnt/image bootconfig loop.max_part=7
  ```
  **measured**.
- `dtbo.emmc.win`: DTBO magic `0xd7b7ab1e`, `header_size=32`,
  `dt_entry_size=32`, `dt_entries_offset=32`, `page_size=4096`,
  `dt_entry_count=4` — four ~805 KB DT overlay blobs, tightly packed, total
  real data ~3.07 MiB of the 16 MiB partition. `id`/`rev` fields all 0 (board
  selection is presumably driven by ABL board-detection, not DTBO id
  matching). **measured**.
- All four images (`boot`/`init_boot`/`vendor_boot`/`dtbo`) carry a real
  64-byte AVB hash footer (`AVBf` magic) at `size - 64`. **measured**.

## Devicetree facts (from `android_kernel_samsung_gts9` stock source)

- `qcom,msm-id = <0x207 0x10000 0x218 0x10000 0x207 0x20000 0x218 0x20000>;`
  — **identical across all four board-revision DTS files**
  (`gts9_eur_openx_w00_r0{0,1,2,4}.dts`). `0x207`=519=SM8550, `0x218`=536=
  SM8550-P (premium bin). **measured** (grepped directly, all 4 files).
- `qcom,board-id = <0x10008 NN>;` where `NN` = `0x00`/`0x01`/`0x02`/`0x04`
  for `_r00`/`_r01`/`_r02`/`_r04` respectively — this tablet reports board-id
  `04` live (`/proc/device-tree/model`). **measured**.
- `sec_log_buf_region@880200000` — 2 MiB persistent log carveout
  (`reg = <0x08 0x80200000 0x00 0x200000>`), also referenced via
  `ramoops_mem = "/fragment@104:target:0"`. Confirmed present in the X716
  downstream DTS. **measured**. This is the planned console-less debug
  channel: TWRP is a known consumer of this same region for
  `/proc/last_kmsg`-style readback after a hang/panic — **inherited**
  assumption from the X910 reference that this readback mechanism actually
  works on X716; must be validated with the *stock* kernel first (Phase 2)
  before relying on it to debug a mainline kernel.
- Console UART candidate: `qup_hsuart@a9c000` (GENI QUPv3_1 SE,
  `hsuart5` alias). **measured** (present in stock DTS), but its use as a
  *console* (vs. its stock role, likely Bluetooth HCI) is **assumed** — needs
  verification. No UART cable is available to confirm output regardless.
- UFS host controller supplies: `vcc-supply` → `pm_humu_l17`,
  `vccq-supply`/`qcom,vccq-shutdown-supply` → `pm_v6g_l1`. **measured**
  (resolved via the DTS's `__symbols__`/fragment overlay table). These are
  **different rail names from the X910 reference** (`vreg_l17b_2p5`,
  `vreg_l1g_1p2`) — same PM8550-family silicon, different board wiring/
  naming; must not be copied from the X910 DTS.
- Panel: `samsung,disp-model = "AMSA10FA01"` — **different from X910's**
  `"AMSA46AS02"`/ANA38407 (same DDIC family, different physical part). No
  mainline driver existed for this panel; one was written from scratch for
  Session 5 (`kernel/drivers/panel-samsung-ana38407-x716.c`), forked from
  the X910 Ultra port's own ANA38407-family driver but with the actual DCS
  init/exit byte sequences re-derived from this panel's own downstream
  source rather than assumed transferable. **measured and confirmed
  working on real hardware** (Session 5, same day): panel lights up, DPU/
  DSI/panel driver bind cleanly with zero errors, panel ID reads back
  `80 00 04` matching ABL's own independently-read `lcd_id=800004` for
  this exact unit — see `docs/porting-log.md`'s "Real-hardware validation"
  entry for the full `dmesg` evidence.
  - Reset GPIO 125, TE GPIO 86 — cross-confirmed two ways: X716's own
    stock DTS (`qcom,platform-reset-gpio`/`qcom,platform-te-gpio`) *and*
    independently matching the exact same GPIO numbers the X910 Ultra
    port uses for its own (different-part) ANA38407-family panel.
  - Resolution 2560×1600, DSC 1.1, 2 slices 1280×100, 8bpc/8bpp — decoded
    byte-for-byte from the panel's own 88-byte PPS payload in Samsung's
    downstream panel data file, cross-checked against the stock DTS's
    display-timings block (both agree exactly).
  - Physical size 236mm×148mm (`qcom,mdss-pan-physical-{width,height}-dimension`).
  - Panel supply rails vddio (1.8V)/vdd (1.2V)/vci (3.0V) — voltages
    measured from the stock DTS's `dsi_panel_pwr_supply` table; which
    RPMh LDO *index* they're actually wired to is **not independently
    measured**, only copied by analogy from the X910 Ultra port's own
    panel rails (same SoC generation) — see the DTS comment above these
    regulators for the exact caveat. **Confirmed working in practice**
    (Session 5, same day): the panel powers on and responds correctly
    with these rails as wired, real-hardware evidence the analogy held.
  - AVDD (~5.5V AMOLED ELVDD, GPIO load switch): was **the least confident
    value in the whole display subtree** — the stock DTS's decompiled form
    lost the resolved GPIO for this regulator (proxy-supply/phandle
    indirection that didn't survive decompilation, the same class of gap
    already seen with the UFS PHY rails). GPIO 187 was a first guess
    (reused from the stock tree's differently-named `panel_ldo_en` fixed
    regulator). **Confirmed good enough in practice** (Session 5, same
    day): the panel powers on and the ID reads back correctly with this
    wiring — not independently proven this is the *exact* real AVDD GPIO
    (a wrong-but-harmless GPIO, or one already high from boot, could in
    principle produce the same result), but no evidence it's wrong either.
  - Optical/under-display fingerprint: the stock DTS node *does* carry
    `samsung,support-optical-fingerprint` and real vsync-relative HBM
    timing code in the common downstream driver — but the Tab S9 series
    ships a side-mounted capacitive fingerprint sensor (a separate SPI
    device, see the `gpio-reserved-ranges` comment in
    `kernel/dts/sm8550-samsung-x716b.dts`), so this flag is presumed inert
    boilerplate inherited from a phone panel definition; deliberately not
    ported into the new driver. **assumed** (a reasonable inference from
    the tablet's known hardware, not independently disproven).
- Touchscreen: `compatible = "stm,fts_touch"` (STMicroelectronics
  `fts1ba90a`) — **different from X910's** Goodix `gt9916`. I2C addr
  `0x49` on `qupv3_se4_i2c` (`&i2c4`; not yet wired in our board DTS, but
  its GPI-DMA prerequisite (`&gpi_dma1`) already is). IRQ gpio 25, no
  dedicated reset-gpio (regulator power-cycle + in-band SW reset instead),
  `tsp_io_ldo`/`tsp_avdd_ldo` = PM8550-b LDO12/LDO14. **Correction (Session
  7):** the "3.3V" figure previously given here for `tsp_avdd_ldo` was a
  misread — the stock DTS only carries a phandle fixup for this rail
  (`pm_humu_l14`/`L14B`), never a literal voltage; it inherits Qualcomm's
  reference value for this rail unmodified. The real value is **3.2 V**
  (see the Session 7 entry in `docs/porting-log.md`). **Correction (was
  wrong above):** the pinned mainline tree (v7.2) has **no**
  `drivers/input/touchscreen/st/fts` at all. The only in-tree candidate is
  `stmfts.c` (`compatible = "st,stmfts"`), which targets an older
  Galaxy-S6/S7-era ST "FingerTip" chip with a disjoint opcode set from the
  real `fts1ba90a` silicon (confirmed against the ~10k-line downstream
  `fts_ts.c`/`fts_sec.c`/`fts_fwu.c`) — a compatible-string rename would
  probe but very likely misbehave. This is **not** a DTS-only bring-up:
  it needs either a from-scratch mainline driver for the fts1ba90a
  protocol or a cleaned-up port of the downstream one, plus extracting
  `tsp_stm/fts1ba90a_gts8p.bin` from the stock vendor image (not in
  linux-firmware, but pulled from the real device's `/vendor/firmware` and
  kept at `vendor-firmware-dump/`, gitignored/proprietary). **measured**
  (DTS/GPIO/regulator facts), driver gap **measured**. A minimal from-scratch
  driver now exists (`kernel/drivers/touchscreen-fts1ba90a-x716.c`) and is
  compiled in. Session 6 first wired up its DTS node with the AVDD rail
  (`vreg_l14b_3p3`, PM8550-b LDO14) at 3.3V and hit a real-hardware boot
  regression (silent hard reset, zero kernel console output) — the
  TrustZone-restriction theory written here at the time turned out to be
  wrong. Session 7's four-agent investigation (kernel-source tracing, the
  X910 Ultra sibling port, the downstream driver, and public/upstream SM8550
  boards) found the real cause: **3.3V (3300000 uV) is not a value this
  LDO's hardware can produce.** PM8550-b LDO14 is a `pmic5_pldo` with an
  8mV-step ladder from 1.504V (`1504000 + N*8000`, N=0..255); 3300000 falls
  exactly between two selectors (3296000/3304000). `regulator-min-microvolt
  == regulator-max-microvolt` sets `apply_uV`
  (`drivers/regulator/of_regulator.c`), so this gets checked unconditionally
  at PMIC registration time; the clamp to the achievable range makes
  `max_uV < min_uV` and `machine_constraints_voltage()`
  (`drivers/regulator/core.c`) fails with a clean `-EINVAL` — before any
  RPMH command is ever sent for this rail, so cmd-db/TrustZone restriction
  was never actually involved. Because this LDO14 node was the last child
  in its `regulators-0` block, that one failure aborted
  `rpmh_regulator_probe()`'s child loop, and the resulting `devm` teardown
  unregistered every already-registered sibling regulator from the same
  probe call too (including `vreg_l17b_2p5`, UFS vcc) — which is why the
  whole board went dark rather than just touch failing to probe. **The
  correct value is 3.2V** (`vreg_l14b_3p2`, exact selector N=212): it
  matches Qualcomm's own reference tree for this exact rail
  (`kalama-regulators.dtsi`'s `pm_humu_l14`, which our stock DTS inherits
  unmodified), it's what the sibling X910 Ultra port uses for the identical
  physical LDO14 index powering its own touch chip's AVDD, and it's what
  mainline's own upstream Samsung SM8550 board
  (`sm8550-samsung-q5q.dts`, Galaxy Z Fold5) uses for this same node. Fixed
  in Session 7 (re-enabled `&i2c4`, restored `avdd-supply`, corrected the
  voltage) — **confirmed on real hardware**, display/USB unaffected.

  Two more bugs surfaced (and were fixed) the same session before touch was
  fully working: (1) `&i2c4`'s controller was stuck in permanent deferred
  probe (`geni_i2c: Failed to get tx DMA ch`) because mainline's defconfig
  ships `CONFIG_QCOM_GPI_DMA=m` and this board's rootfs never loads kernel
  modules — fixed by forcing it `=y` in `kernel/config/config-x716.fragment`
  (this also unblocks any other QUP bus depending on `gpi_dma1`/`gpi_dma2`,
  not just i2c4); and (2) `touchscreen-size-x/y` had been copied from the
  wrong stock board revision (`gts9_eur_openx_w00_r00.dts`'s pre-production,
  Tab-S8+-firmware-era `sec,max_coords`, `1752`/`2800`) instead of this
  board's real one (`r04`'s `1600`/`2560`, independently confirmed to equal
  the ANA38407 panel's own native pixel resolution exactly) — causing a
  consistent ~3/4cm touch offset. Also added `touchscreen-swapped-x-y` +
  `touchscreen-inverted-x` (the sensor's native axes don't match the
  panel's mounted orientation; derived algebraically from two measured
  reference points, not by trial). **Touch is now fully working on real
  hardware**, confirmed by the user, chip ID validated + resident firmware
  read + input device registered + correct coordinates. See
  `docs/porting-log.md`'s Session 6 and 7 entries for the full
  investigation.
- Radio: this is the 5G SKU (unlike the Wi-Fi-only X910 reference) — has a
  `modem` partition (188 MiB, FAT16 container). Permanently out of scope; no
  mainline story exists for Samsung's Shannon modem IPC on this platform.

## Speakers (individual verification, 2026-09-21)

**Measured** on Fedora with kernel #94: each CS35L45 independently produces
sound, confirmed by the user while Elisa played a looping track and only
one amplifier's `AMP Enable Switch` was enabled at a time. Positions below
refer to the user's unchanged tablet orientation during that test; they
are not an orientation-sensor mapping.

| I²C address (bus 1) | ALSA prefix | Physical grille in test | PCM source |
|---|---|---|---|
| `0x30` | Rear Left | Upper left | ASP_RX1 |
| `0x31` | Front Left | Lower left | ASP_RX1 |
| `0x32` | Rear Right | Upper right | ASP_RX2 |
| `0x33` | Front Right | Lower right | ASP_RX2 |

After restoring all four enable switches, the user confirmed all four
speakers audible together at equal volume. They remained equally audible
after PipeWire was fully stopped, all four amplifiers reached runtime
suspend, the audio services restarted, and Elisa opened a fresh stream.
No gain, channel-routing, firmware, or kernel changes were required. The
initial report of silent upper speakers was not reproduced after isolation;
its cause is unproven. Do not infer a permanent fix or an initialization
workaround from this test. See Session 23 in `docs/porting-log.md` for
diagnostics and retesting.

## Toolchain

- Stock kernel's own `shell.nix` builds successfully with `llvmPackages_18`
  from nixpkgs (used to supply a modern Clang/lld for the GKI kernel's own
  Kleaf/Bazel build, replacing Samsung's prebuilt `clang-r450784e`).
  **measured** (read directly from `android_kernel_samsung_gts9/shell.nix`).
  Confirms a modern-enough Clang (≥17, needed for the mainline kernel target)
  is readily available via nix on this dev machine.
- This project's `shell.nix` (repo root) uses `llvmPackages_19` (Clang 19.1.7,
  confirmed available in the local nixpkgs snapshot `26.05pre-git`) plus an
  `aarch64-unknown-linux-gnu` GNU cross toolchain (GCC 15.2.0, via
  `pkgsCross.aarch64-multiplatform.stdenv.cc`) for uniLoader's
  `CROSS_COMPILE=` build path. `mmdebstrap` is **not packaged** in this
  nixpkgs snapshot (confirmed via `nix eval nixpkgs#mmdebstrap` — no such
  attribute); `debootstrap` is used instead. `kpartx` is provided by the
  `multipath-tools` package (confirmed: builds, `bin/kpartx` present), not a
  standalone `kpartx` attribute (also confirmed absent). **measured** — every
  tool in `shell.nix` was verified to actually run inside the shell, not just
  that the derivation evaluates.

## Mainline reference: an existing Samsung SM8550 board already exists upstream

Discovered while starting Phase 1 (checking kernel tag `v7.2` for SM8550 DT
support): `arch/arm64/boot/dts/qcom/sm8550-samsung-q5q.dts` in mainline Linux
is a **real, accepted, working devicetree for the Samsung Galaxy Z Fold5**
(`compatible = "samsung,q5q", "qcom,sm8550"`) — a second real-world Samsung
SM8550 device, independent of the X910 Ultra reference, and unlike it this
one is genuinely upstream (`BSD-3-Clause`, Linaro + community authors). Used
alongside the X716 downstream tree and the X910 reference as a third
cross-check. Notable, directly load-bearing findings:

- **Console UART confirmed, not just inherited.** `sm8550.dtsi` defines
  `uart7: serial@a9c000` — the exact same MMIO address as X716 downstream's
  `qup_hsuart@a9c000` (`hsuart5` alias). The Z Fold5 also uses `serial0 =
  &uart7` as its console. This resolves what was previously an "assumed"
  console-node identification to **measured/cross-confirmed** — `&uart7` is
  the console node for `kernel/dts/sm8550-samsung-x716b.dts`.
- **UFS regulators confirmed via a second independent device.** The Z Fold5
  uses `vcc-supply = <&vreg_l17b_2p5>; vccq-supply = <&vreg_l1g_1p2>;` on
  `&ufs_mem_hc` — the **same rail index numbers** (l17, l1) as X716
  downstream's `pm_humu_l17`/`pm_v6g_l1` and the X910 Ultra reference's
  identical `vreg_l17b_2p5`/`vreg_l1g_1p2`. Three independent Samsung SM8550
  devices agree on l17/l1 for UFS vcc/vccq — high confidence this is the
  Qualcomm reference-design assignment that Samsung boards inherit, not
  something to re-derive. X716's downstream label prefixes (`pm_humu_`,
  `pm_v6g_`) are almost certainly just Samsung's internal PMIC-die codenames
  for the same physical rails mainline calls `l17b`/`l1g` — use the mainline
  names (`vreg_l17b_2p5`, `vreg_l1g_1p2`) directly.
- **`sm8550.dtsi` already ships a full, correct `reserved-memory` tree** for
  the standard Qualcomm kalama reference design (hyp, xbl, aop, smem, adsp,
  mpss/modem, spss, camera, video, cdsp — all in the sub-4GB range, e.g.
  `mpss_mem` at `0x8a800000`). This is presumably the same physical layout
  Samsung's downstream tree builds on top of. **Board DTS work does not need
  to hand-copy this whole tree from the X716 downstream source** — only add
  Samsung-specific extras on top. The `sec_log_buf_region@880200000` carveout
  (address `0x8_80200000`, i.e. high 32 bits = `0x8`) sits far outside every
  address `sm8550.dtsi` reserves (all under `0x1_00000000`) — no conflict, in
  a distinct high-memory DRAM region.
- The Z Fold5 DTS `/delete-node/`s `&adspslpi_mem`, `&cdsp_mem`,
  `&mpss_dsm_mem`, `&mpss_mem`, `&rmtfs_mem` — i.e. its mainline port doesn't
  support cellular or ADSP/CDSP remoteproc firmware loading either, matching
  this project's own non-goals. Following the same deletion pattern for
  `kernel/dts/sm8550-samsung-x716b.dts` avoids declaring remoteproc nodes
  that would otherwise attempt to probe/load firmware we don't have and
  potentially hang — a concrete, precedented way to reduce Phase 2/3 risk.
- The Z Fold5 DTS wires a `simple-framebuffer` node continuing from an
  address ABL's own splash screen already set up (`chosen/framebuffer@...`,
  format `a8r8g8b8`) — a way to get *some* display output without a real
  mainline panel driver. Not pursued for the X716 MVP (display is explicitly
  deferred), but worth revisiting in future work given no mainline
  `AMSA10FA01` panel driver exists.

## Pinned upstream sources

- **uniLoader**: `https://github.com/ivoszbg/uniLoader`, pinned commit
  `2418e06635e931e31c74833b8809415fa9695b79` (2026-08-24, "board: Add support
  for HTC Desire 628 Dual (v36bml_dugl)"), fetched via
  `scripts/fetch-uniloader.sh` into `uniloader/upstream/` (gitignored).
  **measured** (`git ls-remote` + `git rev-parse HEAD` after fetch).
- **mkbootimg**: `https://android.googlesource.com/platform/system/tools/mkbootimg`,
  pinned commit `d2bb0af5ba6d3198a3e99529c97eda1be0b5a093` (2025-03-02),
  vendored (not fetched at build time) into `third_party/android-tools/mkbootimg/`
  — see that directory's `PROVENANCE.md`.
- **avb**: `https://android.googlesource.com/platform/external/avb`, pinned
  commit `c5066a96caa7bf4150c0a8cc8cc14ab81733fdc7` (2026-08-19), vendored
  into `third_party/android-tools/avb/` — see that directory's `PROVENANCE.md`.
- **Mainline Linux kernel**: `https://github.com/torvalds/linux.git`, pinned
  tag `v7.2` (full stable release, newer than the X910 reference's
  `v7.2-rc3` pin), commit `8d3ae59288f1e7d58d76558a6ee96d533bc5019f`, fetched
  via `scripts/fetch-mainline.sh` into `kernel/linux/` (gitignored).
  **measured** — confirmed `sm8550.dtsi`/`pm8550.dtsi`/`pm8550vs.dtsi`/
  `pmk8550.dtsi` all present at this tag before pinning, and
  `kernel/dts/sm8550-samsung-x716b.dts` compiles cleanly against it
  (`cpp`+`dtc`, zero errors, produces a 115,635-byte DTB with `uart7`/UFS
  host/UFS PHY all resolving to `status = "okay"` with regulator phandles
  correctly resolved).

## Phase 1 build artifacts (all builds succeeded; nothing flashed yet)

Superseded by the sec-log driver addition below (kept for the record; the
"current" row in each case is what a fresh build now produces):

- Kernel `Image` (uncompressed, 42,002,944 B): now sha256
  `33d034040df4d113c42c0ebec8f09d6e5c4a5bd7f6a6356d45fdee9c5d0a1dcd`
  (previously `df61df1ce9...` before `CONFIG_X716_SEC_LOG` was added),
  release string `7.2.0-dirty` (the `-dirty` suffix is expected — our board
  DTS + Makefile line are installed into the working tree, not committed to
  `kernel/linux/`, which is gitignored).
- Board DTB (`sm8550-samsung-x716b.dtb`, 115,719 B): now sha256
  `1a58401f9011326c020641b222b7434427092afa06878176d440d1879f123cdc`
  (previously 115,635 B / `23dbee66...` before the `log-buf` consumer node
  was added) — identical output whether built standalone via `cpp`+`dtc` or
  via the full kernel build, a useful cross-check that the build
  integration didn't silently change anything.
- uniLoader binary (43,536,384 B — kernel Image + DTB + bring-up ramdisk +
  uniLoader's own code, all embedded in one flat file): now sha256
  `60964b66d25193e25960897010f8d401c81705713b6b5c93d6dcb73765b776b9`
  (previously `4397750d...`). A gzip-compressed variant (`uniLoader.gz`,
  16,334,271 B, sha256
  `86876e3534a7b15a614326a98f3f90b52eb930374a25ab04b66958f4a04c1d1e`) is
  also produced by uniLoader's own default `CONFIG_COMPRESS_GZIP=y` —
  **which of the two to package as the `boot` partition's kernel slot in
  Phase 2 is an open question** (mainline `Image.gz` is a common
  ABL-compatible convention, which favors the compressed variant, but this
  needs to be decided/tested in Phase 2, not assumed here).
- Bring-up ramdisk (`bringup-ramdisk.cpio.gz`, 851,804 B), sha256
  `053a971233cbc0824700a5b479ada5c1c92d5b92ed432c14f5a0a49d5b3397f5` — static
  aarch64 busybox + an `/init` that prints a proof-of-life line then loops
  forever. Unchanged by the sec-log driver addition.

## sec-log driver (`kernel/drivers/samsung-x716-sec-log.c`)

Primary Phase 2/3 console-less debug channel. Confirmed by reading (not
copying) Samsung's actual downstream driver source
(`drivers/samsung/debug/log_buf/{sec_log_buf_main.c,sec_log_buf.h}` in
`android_kernel_samsung_gts9`) rather than guessing the format:

- On-disk header: `struct { u32 boot_cnt; u32 magic; u32 idx; u32
  prev_idx; char buf[]; }`, magic `0x4d474f4c` ("LOGM"). **measured**
  (read directly from Samsung's GPL source).
- Devicetree wiring: a **separate consumer node** with
  `compatible = "samsung,kernel_log_buf"` and a `memory-region` phandle to
  the carveout — not the reserved-memory node itself. **measured**, and
  now added to `kernel/dts/sm8550-samsung-x716b.dts` as `log-buf`.
- Write algorithm: modulo-wrapping ring buffer over `buf[]` (size = region
  size minus header), `idx` monotonically increasing across boots (never
  reset except on first-ever init when the magic is invalid). **measured**
  from `__log_buf_write()`. TWRP's own recovery kernel is presumed to
  already contain Samsung's stock reader for this same format (it's a
  Samsung-derived recovery build) — **not independently confirmed that
  TWRP on this specific unit actually does this**, which is exactly why
  `docs/boot-strategy.md` calls for validating the capture path with the
  *stock* kernel before relying on it to debug a mainline one.
- Our driver probes as a normal `of_platform` device (roughly
  `arch_initcall` time) — **known limitation, not a confirmed-safe
  assumption**: if a hang happens earlier than that (plausible, given the
  UFS/regulator/pinctrl probe-hang risk this project already anticipates),
  this channel captures nothing. An earlycon-based capture would be the
  fallback if this proves insufficient in practice.

**End-to-end validation, done directly on this tablet (2026-09-05, read-only
— no flashing):**

1. On stock Android (currently booted, root via Magisk): `/proc/last_kmsg`
   exists, `-r--r----- 1 system log`, **exactly 2,097,136 bytes** — this
   equals `0x200000 (region size) − 16 (header size)` precisely, an exact
   independent confirmation that our driver's `rmem->size -
   offsetof(struct sec_log_buf_head, buf)` size calculation is correct.
   Content was real early-boot kernel log text from the previous boot.
2. `adb reboot recovery` → TWRP came up (`product:twrp_gts9`,
   `model:SM_X716B`). **`/proc/last_kmsg` exists there too, same exact size
   (2,097,136 bytes)**, and its content was stock Android's *late*-session
   log (service restarts, ~13.8h uptime) — i.e. **TWRP successfully read
   back sec_log_buf content written by a completely different kernel
   (stock Android) from the immediately preceding boot.** This is the
   actual mechanism this project's whole console-less debug strategy
   depends on, and it now has direct positive evidence on this exact unit,
   not just an assumption inherited from the X910 reference.
3. `adb reboot` back to stock Android — came up normally.

**This resolves the "sec-log capture path" item from the open-risks list
below** (previously listed as needing stock-kernel validation before
trusting it to debug a mainline kernel) — it's now **measured, confirmed
working**, not assumed. What remains open is only whether *our own* driver
(probing later, at `arch_initcall`, versus whatever point Samsung's stock
driver initializes) reaches that point before a mainline boot might hang —
see the limitation noted just above.

## Toolchain gotchas found while getting Phase 1 to actually build

All confirmed by reproducing the failure in isolation and testing the fix
directly, not guessed. Baked into `shell.nix`/the build scripts; recorded
here so a future session doesn't have to rediscover them:

1. Kbuild's `LLVM=1` (and uniLoader's own copy of the same kbuild-derived
   host-tool machinery) points `HOSTCC`/`HOSTCXX` at bare
   `clang-unwrapped`, which has no default header search paths on NixOS
   ("`sys/types.h` file not found" building `scripts/basic/fixdep`). Only a
   **command-line-supplied** `HOSTCC=cc HOSTCXX=c++` fixes it —
   environment-exported values alone are not honored, for both the kernel
   build and uniLoader's build.
2. Bare `clang-unwrapped` also doesn't auto-find its own resource-dir
   (builtin headers like `arm_neon.h`) on NixOS — nixpkgs splits it into a
   separate `.lib` output. Needs `-resource-dir=<path>` **and** an explicit
   `-isystem <path>/include` (the kernel's `-nostdinc` flag drops
   resource-dir from the search path entirely, not just normal system
   dirs) via `KCFLAGS`, again only effective when passed on the `make`
   command line, not merely exported.
3. `qemu_full` in nixpkgs pulls in a large unrelated dependency tree
   (ceph/arrow/glusterfs/azure-sdk); `qemu-user` is the correct, much
   leaner package for binfmt-based cross-arch emulation.
4. `mmdebstrap` and standalone `kpartx` are absent from this nixpkgs
   snapshot; `debootstrap` and `multipath-tools` (which provides `kpartx`)
   are the respective substitutes.
5. The default dynamically-linked `busybox` package references a Nix store
   path as its ELF interpreter and won't run standalone on-device; use
   `pkgsCross.aarch64-multiplatform.pkgsStatic.busybox` instead.
6. defconfig's default `CONFIG_DEBUG_INFO=y` (DWARF, "reduced") makes the
   kernel's single, unparallelizable final `LD vmlinux.o` link step memory
   hungry enough to get OOM-killed on this shared 14 GB dev machine,
   independent of `-j` parallelism (compiles succeeded cleanly at `-j4`;
   only the serial link step failed, twice, before this was found).
   `CONFIG_DEBUG_INFO_NONE=y` fixes it.
7. Shell-exported build variables meant for one project's build (`ARCH`,
   `LLVM` in `shell.nix`, set for the Linux kernel) leak into other
   projects sharing the same shell (uniLoader) that use conflicting
   conventions for the same variable names (`ARCH=arm64` vs uniLoader's own
   `ARCH=aarch64`) — each build script must pass its own required values
   explicitly on the `make` command line rather than relying on the shared
   shell environment.

## First flash attempt (2026-09-05): Download Mode fallback, diagnosed

Flashed `boot`(uniLoader)/`init_boot`/`vendor_boot`/`dtbo` per the bundle
described above, rebooted — ABL fell back to Download Mode almost
immediately (recoverable via button combo, not a brick). Full sec-log
capture saved at `work/bringup-2026-09-05/last_kmsg-attempt1.txt`.

**Root cause, confirmed from the log, not guessed:**

- The log shows `LinuxLoader Load Address to debug ABL: 0xC44C9000` /
  `LinuxLoaderEntry Address: 0xC44C9B3C` — ABL loaded uniLoader
  *dynamically* at `0xC44C9000`, completely independent of the
  vendor_boot header's legacy `kernel_addr` field (which our build set to
  `0x80008000` — nowhere close). **This confirms ABL ignores that legacy
  field for physical placement on this device** — resolves what would
  otherwise still be an open question about vendor_boot v4 addressing.
- uniLoader's own `arch/aarch64/reloc.S` "position independent" mode is
  not true PIC: at entry it compares its actual runtime address against
  the Kconfig-compiled-in `TEXT_BASE`, and if they differ, does a
  **forward, non-overlap-safe `memcpy` of its entire ~43 MiB self** from
  the real load address to `TEXT_BASE` before jumping there.
- The original `TEXT_BASE=0xa8000000` (borrowed from `pong_defconfig`,
  Nothing Phone 2/SM8450 — a different device, never verified against this
  hardware) forced that self-copy to run needlessly. The log's last
  meaningful line before the Download Mode fallback is ABL's own `Exit
  Boot Services` — i.e. ABL completed its side of the handoff and jumped
  into uniLoader; nothing is logged after that (uniLoader has no logging
  hooked into this shared buffer either way), consistent with a crash
  during or immediately after that self-copy.
- **Fix applied**: `uniloader-overlay/gts9-5g_defconfig`'s `TEXT_BASE` is
  now `0xC44C9000` — the exact measured load address — making the
  relocation comparison succeed (source == destination) and skipping the
  copy entirely. Confirmed by inspecting the rebuilt ELF directly:
  `readelf -h uniLoader.o` shows `Entry point address: 0xC44C9000`,
  matching exactly. `PAYLOAD_ENTRY`/`RAMDISK_ENTRY` (unchanged) were
  manually checked against this new range and against the ABL's own
  logged "Add Base" available-memory regions from the same capture — no
  overlap, generous margins on both sides.
- **Caveat, since CONFIRMED true**: the second flash attempt (with
  `TEXT_BASE` set to exactly match attempt 1's measured address) *also*
  fell back to Download Mode, and its own sec-log capture
  (`last_kmsg-attempt2.txt`) shows ABL logging **two different**
  "LinuxLoader Load Address" values within that single power-on session
  (`0xC44C6000`, then `0xC44D0000` after what looks like an automatic ABL
  retry — a fresh "Loader Build Info"/"ONEUI VER" banner reprints in
  between), neither matching attempt 1's address or the `TEXT_BASE` we'd
  just set to match it. **The load address is not stable — matching one
  observed value is not a viable fix on its own.** uniLoader's self-copy
  relocation mechanism must actually work correctly (or the real bug lies
  elsewhere) rather than being avoidable by lucky guessing. See the
  bring-up checkpoint diagnostic added in `uniloader-overlay/board-gts9-5g.c`
  (writes progress markers directly into this same sec-log region from
  within uniLoader's `early_init`/`late_init` hooks) for the next step
  toward actual visibility into where execution stops.
- **Attempt 3 result: neither checkpoint fired.** Since `early_init` is
  only reached after `main()` is called, which only happens after
  uniLoader's own self-relocation code (`arch/aarch64/reloc.S`) finishes
  and jumps there, this means **execution never reaches `main()` at
  all** — narrowing the failure to the relocation copy itself or earlier.
  Patched `reloc.S` directly (`uniloader-overlay/reloc.S`, full-file
  replacement) with two raw-assembly checkpoints (magic+idx set
  explicitly, not just a byte poke, since `/proc/last_kmsg` only exposes
  `buf[0..idx)` — a poke without updating `idx` would be invisible even if
  it executed, caught and fixed before flashing) at `_reloc_entry`'s start
  and right before the final jump to `_start`. See `docs/porting-log.md`
  for the attempt-4 plan.
- **Attempt 4 result: still zero checkpoint signal**, even from raw
  assembly at the very first instruction of `_reloc_entry`. Verified via
  `objdump` that the compiled/linked instructions exactly match intent (no
  encoding bug) — the address computation and `str` instructions are
  correct. Also noticed something new: **every single attempt's ABL log
  shows `LinuxLoaderEntry Address` = `Load Address + 0xB3C`, exactly,
  regardless of the (varying) load address** — a suspiciously constant
  offset. Two hypotheses tested and both refuted:
  - Guessed it might reflect a gzip-wrapper convention (Samsung's ABL
    expecting `Image.gz` rather than a raw binary, matching uniLoader's
    own `CONFIG_COMPRESS_GZIP=y` default producing `uniLoader.gz` as an
    alternative artifact). **Tested attempt 5 with `uniLoader.gz` instead
    of the plain binary — the `+0xB3C` offset was identical, and the
    result was identical (Download Mode).** Rules this out.
  - Confirmed `text_offset` is `0` in both source
    (`linux-kernel-image-header.h`) and the linked binary's disassembly —
    a compliant bootloader jumping to `Load + text_offset` should land at
    `_head` (offset 0) exactly, not offset `0xB3C`. Since `0xB3C` is
    constant regardless of file content (plain vs. gzip, different
    addresses), it's most likely a fixed value ABL's own logging computes
    for display purposes, not necessarily reflecting the true jump target.
  - Separately confirmed (a genuine positive result): `AUTHENTICATE fail
    but allow` now confirmed logged for **all four** custom partitions
    (`boot`/`dtbo`/`vendor_boot`/`init_boot`), not just `vbmeta`/`recovery`
    — the AVB bypass is fully validated across the whole boot chain.
- **Open methodological concern, not yet resolved**: every failed attempt
  has been diagnosed via a TWRP → [crash] → Download Mode → [user exits] →
  TWRP round trip. `/proc/iomem` shows the sec_log region is tagged
  `System RAM`, which `STRICT_DEVMEM` policy (near-universal on production
  kernels) blocks from direct `/dev/mem` access even as root — confirmed
  by creating `/dev/mem` and trying `devmem`, which failed with "No such
  device or address" (the standard `devmem_is_allowed()` rejection for
  RAM-typed regions). **This means there is currently no way to directly
  verify whether entering/exiting Download Mode preserves or clears this
  DRAM region** — if it clears it, every "zero signal" conclusion above
  could be an artifact of the diagnostic path itself, not proof that our
  code never ran. No smoking-gun evidence either way yet.
- Also confirmed independently from this same log: the vbmeta
  flags=2/AVB-verification-disabled bypass works exactly as expected
  (`AUTHENTICATE fail but allow ... binary: vbmeta` /
  `verifystatus(2)` — logged explicitly for `vbmeta` and `recovery`).
- Unexplained/unconfirmed noise also present in the log (`SPSS Failed to
  load metadata`, `HdmAppSendCmd ... status=37`, `sec_update_cmdline:
  QUEST TOKEN FAIL`) — no stock-boot baseline log exists yet to compare
  against, so it's unknown whether these are new (caused by our changes)
  or present on every boot of this device regardless. Worth capturing a
  stock-boot log for comparison if they recur and start to look load-bearing.

### Root cause found (2026-09-05, attempt 6): the "Exit Boot Services"
diagnosis above was a misattribution — real failure is much earlier

After dropping uniLoader and testing a raw mainline kernel `Image`
(attempt 6), the result was superficially identical (Download Mode again)
— but this time the full `/proc/last_kmsg` capture was read carefully
line-by-line instead of just grepped for expected markers, and it
revealed the actual failure point directly, identically present **in all
six attempts including the five uniLoader ones**:

```
[ ABL ] No Valid Dtb
[ ABL ] Unable to find the Board Dtb
[ ABL ] Error: Board Dtbo blob not found
[ ABL ] Launching odin -927639495
```

Confirmed by grepping every saved capture
(`work/bringup-2026-09-05/last_kmsg-attempt{1,2,3,4,5-gzip,6-rawkernel}.txt`)
— this exact sequence is present in **all six**, at the point right after
ABL sets `SetDdiKernelType: init_boot` and before any kernel/payload code
could possibly run. **ABL never executed uniLoader or the mainline kernel
in any of the six attempts** — it fails its own DTB/DTBO validation step
and launches Odin (Download Mode) directly as an error path, before ever
reaching kernel decompression or jump. This also resolves the earlier
"every attempt ends at XBL `Exit Boot Services`/`+0xB3C`" observation from
attempts 1–4: that log content actually belongs to the **subsequent
automatic-fallback boot into `recovery` (TWRP)** after a warm reset
following the Odin launch, not to our own boot attempt — `SetDdiKernelType:
recovery` and a second `SetDdiKernelType: vbmeta` pass are visible
immediately before it in every capture. All of the uniLoader-specific
debugging (checkpoints, `TEXT_BASE`, gzip-vs-plain) was chasing a problem
that was never in uniLoader's code — the boot chain died at DTB/DTBO
validation, upstream of the kernel slot entirely, every single time.

**Concrete bug found and fixed**: `scripts/build-android-v4-bundle.sh`'s
`dtbo.img` fallback builder (used because `mkdtboimg.py` isn't vendored)
packed only **7** `uint32` header fields (28 bytes) while declaring
`header_size=32` and `dt_entries_offset=32` — Android's real
`dt_table_header` struct has **8** fields (adds a trailing `version`
field), confirmed directly against `backups/2026-09-05/dtbo.img`'s actual
header bytes (`d7b7ab1e 0031192e 00000020 00000020 00000004 00000020
00001000 00000000`). The missing field misaligned every subsequent byte
by 4, so ABL was parsing garbage for the (single, no-op) DTBO entry — a
plausible direct explanation for the exact "no valid/unable to find"
errors observed. Fixed by adding the `version=0` field to the struct pack
call. Rebuilt bundle's `dtbo.img` verified by unpacking the new header:
`entries_offset=32` now correctly lines up with the entry's actual byte
position (previously off by 4), entry `size=140, offset=64` are sane
relative to the embedded no-op blob.

**Attempt 7**: reflashed all four partitions with only `dtbo.img` content
changed (same raw-kernel `boot.img`/`init_boot.img`/`vendor_boot.img` as
attempt 6) to isolate this one variable. See `docs/porting-log.md` for the
result.

Open question if attempt 7 still fails the same way: whether ABL further
requires the DTBO table's single entry to carry non-zero `id`/`rev` fields
matching this board's actual board-id/soc-id (rather than accepting an
`id=0, rev=0` no-op/wildcard entry) — the stock `dtbo.img`'s entry 0 also
has `id=0, rev=0` though, which is at least suggestive that 0/0 is an
accepted default/always-match entry, not something ABL requires to be
board-specific.

## WiFi/BT combo chip (Networking bring-up session)

- **Stock DTS identity**: `compatible = "qcom,qca6490"` (BT node,
  `fragment@143`) / `"qcom,cnss-qca6490"` (WLAN node, `fragment@147`) in
  this device's own stock `gts9_eur_openx_w00_r04.dts`. **measured**
  (earlier docs wrongly named this chip WCN7850, the sibling X910 Ultra
  port's different chip — corrected).
- **Shared GPIOs** (both WLAN and BT nodes agree): `wlan-en`/`bt-en` =
  `&tlmm 80`/`81`, `sw-ctrl` = `&tlmm 82`, `xo-clk` = `&tlmm 204`.
  **measured**.
- **Shared regulator rails**: `vddaon`→S2G, `vddpmu`/`vddrfa0p95`→S4E,
  `vddio`→L15B, `vddrfa1p3`/`vddpcie1p3`→S4G, `vddrfa1p9`/`vddpcie1p9`→S6G.
  **measured** (from stock DTS).
- **BT UART is QUP SE14** (`&uart14`, `serial@898000`) — resolved by
  stock-DTS fragment adjacency (`bt_qca6490` at `fragment@143` is
  immediately followed by `fragment@144` enabling `&qupv3_se14_4uart`).
  This is a **different QUP instance** from `&uart7`/`serial0` (our own
  debug console) — no conflict. **measured**.
- **Real-hardware chip identity is subsystem-specific, not one label**
  (2026-09-06, full-fix boot test, `dmesg` over USB serial console — see
  `docs/porting-log.md`'s Session 8 for full citations):
  - WLAN, via `ath11k_pci`'s MHI SoC-ID readback over PCIe: identifies as
    **`wcn6855 hw2.1`**, PCI ID `[17cb:1103]` at `0000:01:00.0`.
    **measured**.
  - BT, via `hci_qca`'s live HCI vendor-command version readback over
    UART14: identifies as **`ROME/QCA6390`** (`QCA SOC Version
    0x400c0210`, `QCA ROM Version 0x00000201` i.e. rom_ver `0x21`,
    `QCA Patch Version 0x000038e6`). **measured**.
  - These are two independent, real hardware reads from two different
    subsystems on the same physical chip package — not a contradiction,
    and not derived from the stock DTS `compatible` string above.
- **Firmware paths** (see `scripts/fetch-ath11k-firmware.sh` and
  `docs/porting-log.md`'s Session 8 for full detail): WiFi needs
  `ath11k/WCN6855/hw2.1/{amss.bin,board-2.bin,m3.bin}` — linux-firmware
  upstream only ships the content under `hw2.0`; real-world practice
  (confirmed via GitHub's `linux-surface/aarch64-firmware`) is to stage
  the same files under the `hw2.1` path since it's a symlink there.
  BT: `hci_qca.c`'s `QCA_QCA6390` firmware-naming path
  (`qca/htbtfw21.tlv`+`qca/htnv21.bin`, no fallback) has no match
  anywhere — neither upstream linux-firmware nor this device's own
  pulled `vendor-firmware-dump`. **Fixed**, not by finding those exact
  files, but by changing the BT DTS node's `compatible` from
  `"qcom,qca6390-bt"` to `"qcom,wcn6855-bt"`, which makes `hci_qca.c` use
  `QCA_WCN6855`'s naming path instead: it tries
  `qca/wcnhpbtfw21.tlv`+`qca/wcnhpnv21.bin` first, then falls back to
  plain `qca/hpbtfw21.tlv`+`qca/hpnv21.bin` — landing exactly on real
  files this device's own `/vendor/firmware` has (extracted via
  `scripts/extract-vendor-firmware.sh`, staged by
  `scripts/fetch-ath11k-firmware.sh`). Confirmed safe because
  `qca_serdev_probe()` only consults `qca_soc_data_wcn6855`'s own
  regulator list when the BT node has an `enable-gpios` property (ours
  doesn't — power comes from the shared `wcn_pmu` pwrseq device
  instead). **measured** (dmesg shows the exact fallback chain
  succeeding, `QCA setup on UART is completed`).
- **BT has no persistent factory BD_ADDR visible to mainline**: this
  chip stores no BD_ADDR mainline's `hci_qca`/`btqca` can read (Samsung's
  stock system reads it from its own EFS partition at runtime, not yet
  extracted here). Per `net/bluetooth/hci_sync.c`'s `hci_power_on()`: no
  BD_ADDR → `invalid_bdaddr` stays true → `HCI_UNCONFIGURED` gets set →
  `mgmt.c`'s `read_index_list()` excludes the device from BlueZ's
  visible controller list entirely — `hci0` probed and loaded real
  firmware, but `bluetoothctl`/kernel `mgmt` reported zero controllers.
  **Fixed** with a locally-administered placeholder,
  `local-bd-address = [1A 2B 3C 4D 5E 02];` (displays as
  `02:5E:4D:3C:2B:1A`, LSB-first storage confirmed via
  `hci_sync.c`/`bdaddr_t.b[6]`), added to the BT DTS node — **not** the
  device's real factory address. Same gotcha the sibling X910 Ultra
  port's own bring-up already flagged as a known risk for this chip
  family. **measured** (`bluetoothctl show` now reports `Controller
  02:5E:4D:3C:2B:1A ... Powered: yes`; a real scan over this adapter
  found three real nearby devices with real RSSI — see
  `docs/porting-log.md`'s Session 8).
- **`wcn-pmu` regulator voltage gotcha**: this board's `pm8550vs` PMIC's
  `smps4`/`smps6` (S4G/S6G) only accept voltages landing exactly on
  `drivers/regulator/qcom-rpmh-regulator.c`'s real RPMH step table
  (`pmic5_ftsmps525`: `300000-1368000µV`/`4000µV` steps, then
  `1376000-2736000µV`/`8000µV` steps) — `1352000`/`1904000` are valid
  on-grid steps, `1350000`/`1900000` (matching the AOP PDC `upval` mV
  figures exactly) are not, and setting a fixed (`min==max`) regulator to
  an off-grid value fails outright. **measured** (see
  `docs/porting-log.md`'s Session 8 bisection).

- **WLAN PCIe link, stock vs mainline** (2026-12-05, Session 31 addendum):
  this unit's stock DTBO `fragment@125` (`&pcie0`) sets
  `qcom,target-link-speed = <2>` (Gen2) and `qcom,no-l0s-supported`.
  **measured** (dtbo.emmc.win from the 2026-09-04 backup). Mainline trains
  Gen3 x1 and enables L0s, L1, L1.1, L1.2. Not known to matter.
- **PCIe0 Root Port advertises a hotplug slot** (`SltCap: HotPlug+
  Surprise+`, DWC default). Without `CONFIG_HOTPLUG_PCI_PCIE` the PCI core
  then keeps the Root Port in D0 in suspend and the WLAN link can never
  reach L2; `pcie-qcom-soldered-root-port-no-hotplug.patch` clears it.
  **measured**. WLAN endpoint PM cap: `PME(D0+,D3hot+,D3cold+)`.
- **After ath11k's suspend_late SoC reset the WLAN endpoint does not ack
  PME_Turn_Off** (`Timeout waiting for L2 entry! LTSSM: 0x12` every
  suspend, non-fatal). **measured**.
- **Toggling WLAN_EN across suspend while BT is up lost Bluetooth once in
  38 cycles** (kernel #8; `hci0` unrecoverable until reboot), so the
  endpoint stays powered across suspend. **measured**, single occurrence.

## Camera (Camera bring-up session)

Real-hardware bring-up happened 2026-09-15 (kernel v7.2.0-dirty #85, this
branch's own build). Genuine progress and one specific, real blocker were
found -- not the "entirely unverified" state this section described before
that session. See `docs/porting-log.md`'s Camera bring-up session entry for
the full narrative; this section is the current state of the facts.

### Rear camera: sensor identity CONFIRMED, streaming BLOCKED; module power incomplete

- **Sensor identity: CONFIRMED on real silicon.** `hi1337-gts9 10-0021:
  rear-main model=0x1337 vendor=0x2000` -- an exact register-level match
  against `HI1337_MODEL_ID`/`HI1337_VENDOR_ID`
  (`kernel/drivers/hi1337_gts9.c`). The hypothesis that this device's rear
  module is the same physical Hynix HI1337 part as the Ultra sibling's
  rear-main slot is no longer a guess.
- **CCI/I2C control plane: working.** Power sequencing, MCLK, and the CCI0
  I2C transaction to read the chip-ID registers all succeed cleanly, with
  no GPIO/regulator errors in `dmesg`. The `vreg_l1c_1p1`/`vreg_l4b_1p8`
  regulator selections and rear reset-GPIO (70) are sufficient for
  register access. This does **not** establish that every module rail is
  powered for streaming: Session 19 found a missing downstream GPIO15
  `RCAM_LDO_EN` control and distinct front/rear VDIG rails.
- **Actuator (assumed DW9808 VCM): probes and binds** (`dw9808-vcm 11-000c`,
  previously logged PM runtime suspend/resume success). The driver does
  not read a chip-ID at probe, so binding does not prove actuator
  identity. `/dev/v4l-subdev31` fails to open with `EINVAL` (confirmed
  with both `cam` and direct `v4l2-ctl --info`) -- libcamera
  logs "Lens initialisation failed, lens disabled" and falls back to no AF
  control. Pinned `v4l2-subdev.c` explicitly supports zero-pad state
  allocation, so the earlier zero-pad ABI hypothesis is unsupported.
  `dw9808_open()` calls `pm_runtime_resume_and_get()`; distinguish
  actual `open(2)` failure from an ioctl error, then trace runtime
  resume, supply enable, initialization and position/status I2C calls.
  The lens currently shares the un-gated VIO supply; the stock rear
  module-enable supply correction also applies to the lens. Live
  autofocus validation remains outstanding.
- **Media graph link: only completes with the front sensor disabled.**
  `media-ctl -p` initially showed the rear sensor registered but with
  **0 links** to `msm_csiphy1`, even though its own chip-ID read had
  already succeeded. Root cause: mainline qcom-camss's async fwnode
  notifier only finalizes media links once *every* sensor endpoint
  referenced in the devicetree has bound -- since the front sensor's probe
  failed outright (see below), the notifier never completed, which blocked
  the rear sensor's link too. Fixed by dropping `&camss`'s `port@4`
  (front/csiphy4) and setting `hi1337_front`'s `status = "disabled"` in
  `kernel/dts/sm8550-samsung-x716b.dts` -- confirmed on a reflash: the rear
  sensor then showed a real, enabled link to `msm_csiphy1` at
  `SGRBG10_1X10/4128x3096`, and got a working `/dev/v4l-subdev30` node.
- **libcamera enumerates it correctly**: `cam -l` lists "Internal back
  camera", loads `/usr/share/libcamera/ipa/simple/hi1337-gts9.yaml`
  automatically (confirming the sensor-model-string-to-tuning-file lookup
  this port depends on actually works), and configures the SoftISP input
  path (`Input 4128x3096-GRBG-10-CSI2P stride 5168`).
- **Historical zero-frame failure, resolved in a bounded GPIO15 test.** Receiver silence
  is measured; its cause remains unproven (see Session 19 correction below). `cam -c 1
  --capture=1` (and a raw `v4l2-ctl --stream-mmap` directly on
  `/dev/video0`, bypassing libcamera entirely) both hang indefinitely with
  no data, confirmed repeatedly.

  **2026-09-16 diagnostic session (`dev_info_ratelimited` CSID patch,
  `46158ee`, plus live `ftrace` function-graph tracing across the whole
  streaming call chain) established the following receiver silence:**
  - `csid_isr`'s own new `CSID_CSI2_RX_IRQ_STATUS` log line **never
    printed once** during any real capture attempt, at any point from
    stream-on through the eventual timeout/teardown.
  - `ftrace function_graph` on `csid_set_power`, `csid_set_stream`,
    `csid_isr`, `csiphy_set_power`, `csiphy_set_stream`, `csiphy_isr`,
    `vfe_set_power`, `vfe_set_stream`, `vfe_isr`, `vfe_isr_sof`,
    `vfe_isr_reg_update`, `vfe_isr_wm_done`, and the sensor's own
    `hi1337_set_stream`/`hi1337_power_on`/`hi1337_set_ctrl` confirms the
    **entire software-side pipeline runs and reports success**: CSIPHY1
    and CSID0 power on, the sensor's `hi1337_set_stream(1)` completes
    (power-on sequencing plus the full `hi1337_global_regs` +
    per-mode register table write over CCI, ~287 ms total -- large but
    consistent with a real multi-hundred-entry I2C register table, not a
    stall) and returns 0, CSID/CSIPHY are told to stream. **Then, for the
    entire streaming window (12 s+, repeatedly), zero interrupts fire from
    any of CSID, CSIPHY, or VFE.** `csid_isr` fired exactly once across
    the whole test, during the earlier power-on reset-done sequence, not
    during actual streaming.
  - IRQ registration itself was independently verified correct:
    `camss-csid.c`/`camss-csiphy.c` register both IRQs with
    `IRQF_NO_AUTOEN` but `csid_set_power(true)`/`csiphy_set_power(true)`
    correctly call `enable_irq()` and leave it enabled for the whole
    session -- ruled out as a cause.
  - `vfe_isr` for this driver generation (`camss-vfe-gen3.c`) is a
    documented no-op stub by design ("bus done and RUP IRQ have been moved
    to CSID from VFE" for Titan Gen3) -- its silence is expected, not
    evidence of anything.
  - **Session 19 correction:** no IRQ activity establishes that no data
    reached the observed receiver path; it does not establish a C-PHY
    mismatch or exclude incomplete module power, incorrect mode tables,
    or receiver configuration. Device stock DTS explicitly includes
    GPIO15 `RCAM_LDO_EN`, absent from the tested mainline rear power
    path. The sibling models it as a GPIO-enabled rear VIO supply for
    sensor and lens. Register identity alone did not validate that path.
  - Device-specific CRC-valid descriptors decoded in Session 19 specify
    D-PHY (`is3Phase=0`), four lanes and 28ns settle time. Rear mode 0's
    93 register writes match the existing rear mode table exactly.
    Restore the missing enable/supply path first, then compare bounded
    raw capture and sensor stream/status readbacks. A C-PHY backport
    is not supported as the next step by this device's stock mode data.

### 2026-09-17 capture and desktop-discovery update

Holding main-TLMM GPIO15 high with a bounded diagnostic restores rear
capture on the existing kernel: both RAW and 640x480 processed streams
return frames at approximately 30 fps. Increasing scene lighting produces
brighter images, but they remain blurred/noisy and lens initialization
still fails with `EINVAL`. The permanent regulator correction has been
built but not flashed; normal camera power is not yet fixed on-device.

The default libcamera SPA plugin and relay service remain disabled. This
explains GNOME reporting no camera after reboot. Temporarily loading the
rebuilt Fedora-matched plugin publishes `gts9-camera-rear` (`X716B Rear`)
and makes the desktop camera portal's `IsCameraPresent` property true.
This establishes discovery, not working GNOME capture. The short bounded
check does not replace the required 30-minute memory and streaming tests.

### Front camera: I2C communication fails outright, no chip-ID guess to make

- Probe completes a full, error-free power-on sequence (~30 ms, matching
  the driver's own sequencing delays) but **both chip-ID register reads
  fail with `-ENXIO`** (`hi1337-gts9 12-0020: identity reads failed:
  model=-6 vendor=-6`) -- a plain I2C bus communication failure, not a
  "wrong chip responded" mismatch. No GPIO/regulator/CCI-level error
  accompanies it.
- **Offline source correction (Session 19): front VDIG is not the rear
  rail.** In this device's `gts9_eur_openx_w00_r04.dts`, `__fixups__`
  resolves rear `cam_vdig-supply` to `pm_v6c_l1`, but front sensor and
  EEPROM `cam_vdig-supply` to `pm_humu_l11`. Fragments 138 and 140
  independently vote 1,100,000 uV. The disabled mainline front node now references the actual shared
  L11B rail; the sibling's hardware-validated front node
  instead uses `vreg_l11b_1p1` (1,104,000 uV). A successful regulator API
  call cannot establish correct physical front power.
- **Panel compatibility remains unresolved.** X716 mainline panel VDD
  currently uses L11B at 1,200,000 uV, based on a stock panel supply
  declaration. The original stock vendor_boot base DTB's symbols
  `L11B` and `pm_humu_l11` resolve to the **same** regulator node,
  `/soc/apps_rsc@17a00000/drv@2/rpmh-regulator-ldob11/regulator-pm-humu-l11`
  (RPMh resource `ldob11`). The r04 overlay maps panel VDD to `L11B`
  and front VDIG to `pm_humu_l11`; its fragment 140 sets regulator
  min/max to 1.1V while the panel supply table still requests exactly
  1.2V. Shared-rail identity is established, but stock runtime voting
  and the panel's compatibility with 1.104V remain unresolved. Do not
  lower the working panel voltage by analogy.
- **Device-specific descriptor address: 0x21, not sibling 0x20.**
  Read-only extraction of the tablet's stock `super` vendor extent on
  2026-09-16 recovered `com.samsung.sensormodule.1_hynix_hi1337_front.bin`
  and `.12_hynix_hi1337_front_full.bin`. Both CRC32-valid V3.5.1
  descriptors declare sensorName `hi1337`, eight-bit write address
  `0x42` (Linux `0x21`), word register address/data types, identity
  register `0x0714` value `0x2000`, and mask `0xffffffff`. The rear
  descriptor declares the same slave fields. `scripts/decode-stock-camera.py`
  reports bounded, source-substantiated slave and mode fields plus
  extracted register tables; it does **not** establish the front's
  silicon identity. The previous EEPROM address
  `0x40` and Ultra sensor address were insufficient to choose the sensor
  address for this device.
- Device-specific stock routing independently confirms CCI1 master 1,
  MCLK4/GPIO104 at 19.2 MHz, reset GPIO117, and enable GPIO17. The
  descriptor power-up triples also confirm 1.8V/1ms, 1.1V/1ms,
  module enable/1ms, 19.2MHz/10ms and reset release/12ms; numeric
  configuration enums remain raw in the decoder report.
- The device's `.1` front descriptor mode 0 is 2032x1524; `.12`
  front-full mode 0 is 4000x3000. Both use D-PHY, four lanes, and
  28ns settle time. The inherited Ultra 3408x2556 table is therefore
  not this device's selected stock front mode. The driver now uses the exact
  2032x1524 mode-0 writes and frame length 1621; capture remains unverified.
- A diagnostic I2C read must hold the sensor's power, enable and reset
  state for the transaction. The driver powers back off after failed
  probe, so an ordinary scan afterwards cannot resolve addressing.
  Prefer the descriptor's exact combined register-read transactions
  over a blanket SMBus scan. Main TLMM GPIO17 and DMIC GPIO17 are on
  distinct controllers (`&tlmm` versus `&lpass_tlmm`); equal GPIO
  numbers do not establish an ownership conflict.
- Currently disabled in DT (`status = "disabled"` on `hi1337_front`,
  `&camss`'s `port@4` dropped) specifically so it doesn't block the rear
  camera's own media graph completion (see above) -- re-enabling is a
  coordinated restoration of sensor and CAMSS reciprocal endpoints plus
  sensor enablement once the real wiring and panel compatibility are found.

### PipeWire/WirePlumber memory leak: confirmed, root cause narrowed, mitigated

**Confirmed and reproduced twice on real hardware** (2026-09-15 and
2026-09-16): `wireplumber` gets OOM-killed at **5.4 GB anon-rss** within
minutes of the ported PipeWire libcamera SPA plugin
(`/usr/lib64/spa-0.2/libcamera/libspa-libcamera.so`) becoming loadable.

2026-09-16 session narrowed this decisively: the leak is **not** caused by
`gts9-camera-relays.service`'s restart loop (that was throttled this same
session, and was confirmed `inactive (dead)` -- not even running -- both
times the leak reproduced) and **not** dependent on any application
actively using the camera (it reproduced a second time with no camera app
running at all, purely from WirePlumber's own background `monitor.libcamera`
component). The real trigger is simpler and more severe than first
suspected: **stock, unmodified Fedora WirePlumber config**
(`/usr/share/wireplumber/wireplumber.conf`'s own default
`wants = [ monitor.v4l2, monitor.libcamera ]` for the `hardware.video-capture`
feature) loads this plugin unconditionally the moment it exists on disk --
this project's own `rootfs/overlay-common/.../51-gts9-camera-backends.lua`
only adds cosmetic node naming on top, it is not what enables the monitor.

**Confirmed fix (live-tested)**: renaming the plugin file away
(`libspa-libcamera.so` → `libspa-libcamera.so.disabled`) and restarting
WirePlumber immediately and completely stops the leak -- memory stayed flat
for the remainder of the session. `scripts/build-fedora-rootfs.sh` now
installs the plugin pre-disabled (same `.so.disabled` suffix) by default,
so future builds ship stable; the plugin is still built (so the work isn't
wasted) and re-enabling is a one-line change once the underlying bug is
actually fixed.

**Session 19 source diagnosis:** the historical PipeWire 1.0.5-era
plugin omits upstream `PropInfo` pagination fixes
[`e5afc939e8d053e3331e401f29bdc9913bf200f0`](https://gitlab.freedesktop.org/pipewire/pipewire/-/commit/e5afc939e8d053e3331e401f29bdc9913bf200f0)
and [`e770ed42c37f25ae1fa640f44ae109988131100a`](https://gitlab.freedesktop.org/pipewire/pipewire/-/commit/e770ed42c37f25ae1fa640f44ae109988131100a).
The enumeration path lacks the node's built-in-property offset and an
end-of-control-map iterator bound. Repeated property queries can return
non-advancing pagination or iterate past the map, a concrete source bug
that can reproduce independently of streaming. The earlier borrowed-FD
teardown explanation remains unproven; it is not the leading diagnosis.

`scripts/build-fedora-camera-spa.sh` now builds the native plugin from
the exact source RPM corresponding to installed Fedora `pipewire-libs`,
including Fedora patches, with version/hash provenance. The actual-source
pagination regression exercises finite iteration, unsupported controls,
filters, empty maps and out-of-range offsets. Native compilation against
Fedora `pipewire-1.6.8-1.fc44.src.rpm` and libcamera 0.7.2 passed on the
tablet; the isolated artifact was retained without replacing the active
plugin. Build success and source regression do not establish runtime
OOM resolution: bounded idle-memory and streaming validation remain
required before enabling the plugin by default.

**Update 2026-09-26 (Session 24):** the leak above belonged to the old
PipeWire 1.0.5-era plugin. The plugin built from the exact Fedora PipeWire
SRPM (1.6.9) with libcamera 0.7.2 was enabled on the tablet: WirePlumber stays
at ~56-76 MB idle and while streaming, and after libcamera patches 0005/0006
(`docs/downstream-patches.md`) 80 rapid rear/front switches did not crash it.
The image now ships the plugin **enabled** (`libspa-libcamera.so`) with a
WirePlumber memory cap (`MemoryHigh=900M`, `MemoryMax=1500M`); the relay
service (`gts9-camera-relays`) remains disabled because GNOME Camera and
Firefox use the PipeWire portal directly. Only minutes of memory observation
exist so far; a long soak is still to do.

### Stock camera evidence retained from Session 19

Read-only extraction used `super`'s single linear `vendor` extent:
start sector 17,643,520, length 4,858,416 sectors (512-byte units).
Both LP geometry copies and all four metadata header/table SHA256
checksums verified. Exactly 2,487,508,992 bytes were pulled to host
`work/camera-stock-2026-09-16/vendor.img`; offline `debugfs` extracted
`/lib64/camera`. No device mapping, mount, reboot or partition write was
needed. The device descriptors' own CRC32 trailers verify independently.
Host scratch image/blobs are evidence, not build-time inputs.

| Device stock descriptor | SHA256 |
|---|---|
| `0_hynix_hi1337.bin` | `696a444f78cdfa5f4556d3cb5dd030cdb8ff32b0a043e14bd7bf09b26a055209` |
| `1_hynix_hi1337_front.bin` | `7be8cd9cf9e1ca4804c0c3e09b6bc7f882144720412419f1218a0644bbe38151` |
| `12_hynix_hi1337_front_full.bin` | `c646608d67dd52ae2ae4bf9bbf23bb5b748d31c588e25e08aaa094893a18d7fb` |

The bounded decoder uses slave field ordering from Qualcomm's
[`camxsensordriver.xsd`](https://github.com/comprehensive9/vendor_qcom_proprietary/blob/master/chi-cdk/api/sensor/camxsensordriver.xsd)
and rejects unsupported versions/layouts, corrupt CRC32 and invalid
section/node bounds. Its successful decode is configuration evidence;
front chip-ID and actual capture are still hardware acceptance gates.

### Devicetree topology (measured from this device's own stock downstream source)

`android_kernel_samsung_gts9/.../gts9_eur_openx_w00_r04.dts` shows exactly
one rear camera (autofocus, generic `qcom,cam-sensor` on
`csiphy-sd-index = 1`, CCI0, actuator+EEPROM on CCI1) and one front camera
(fixed-focus, same compatible on `csiphy-sd-index = 4`, CCI1) -- no
ultra-wide rear, no dual front, matching Samsung's published spec for the
non-Ultra Tab S9.

## Open risks / unverified assumptions (carried into later phases)

1. ~~Whether X716's ABL has the same DTB-append-to-kernel /
   DTBO-fallback-to-inert-stub behavior the X910 reference relies on.~~ —
   **RESOLVED**, but not the way originally assumed: the working recipe is
   *not* "append DTB to boot, real dtbo table with fallback" — it's
   "`vendor_boot` carries the real DTB, `dtbo.img` is a **4096-byte
   all-zero blob** (not a DT table at all, not even an empty one), `boot`'s
   kernel is gzip'd with the DTB *also* appended after it." Adopted
   verbatim from `ubuntu-galaxy-tab-s9ultra` (same SM8550 generation,
   proven on real hardware) after six consecutive attempts all failed
   identically at ABL's own DTB/DTBO validation (`"No Valid Dtb"`) — see
   `docs/porting-log.md`'s "Session 4" entry for the full story and
   `docs/boot-strategy.md` for the current, validated boot chain.
2. ~~Whether ABL reads the boot DTB from `vendor_boot` or from `boot`~~ —
   **RESOLVED**: `vendor_boot`'s DTB is what's actually applied (confirmed
   by attempt 8's kernel correctly parsing this board's regulators/UFS/
   sec-log reserved-memory node); `boot`'s appended copy matches the X910
   recipe's structure but isn't the one in effect.
3. Whether the 5G SKU's ABL has board-id/partition-selection differences
   from the Wi-Fi-only X910 (e.g. due to the modem partition's presence).
   **Still unknown** — nothing found so far suggests a difference, but
   nothing has specifically tested for one either.
4. ~~Whether the `sec_log_buf_region` readback-via-TWRP debug channel
   actually works on this unit~~ — confirmed working for *early-to-mid*
   boot content (attempt 8 captured our own kernel's boot banner and
   sec-log driver registration cleanly), but **a real, hard capacity limit
   was found**: reaching TWRP at all requires a boot cycle whose own
   XBL/PBL/ABL preamble is verbose enough to overwrite our kernel's late-
   boot/userspace-stage output almost every time. Not useful for
   diagnosing anything past roughly the point attempt 8 reached. See
   `docs/porting-log.md`'s "the diagnostic channel hits a hard capacity
   wall" for the full investigation, and `docs/boot-strategy.md` for the
   two channels added to work around it (`simple-framebuffer`, persistent
   microSD logging) — as of this writing, both came back with no signal
   on the current (post-attempt-8) build, not yet root-caused. Superseded
   in practice: a working USB serial shell (see `docs/boot-strategy.md`'s
   item 8) now gives direct `dmesg` access, which is what later iteration
   actually used instead of chasing either of these two channels further.
5. ~~Display/panel bring-up (Session 5, 2026-09-05) is written but not yet
   flashed/validated on real hardware.~~ — **RESOLVED, first attempt**:
   flashed and confirmed working the same session. The panel shows real
   content (boot-logo Tux array, then a genuine fbcon text console), the
   DPU/DSI/panel driver stack bound with zero errors, and the panel ID
   read back `80 00 04` — matching, independently, the `lcd_id=800004`
   ABL's own stock firmware had already read from this exact physical
   panel (visible in the kernel cmdline). See `docs/porting-log.md`'s
   Session 5 entry ("Real-hardware validation") for the full `dmesg`
   evidence. One assumption was actively disproven in the process: the
   cold-boot suspend/resume DDIC-recovery quirk (needed on the X910
   Ultra's sibling panel) turned out to be unnecessary here — this
   panel's ID read correctly before that quirk ever ran.

## SM-X710 fork port: camera, sensor, video decode (Session 24)

Values below are **inherited from the SM-X710 (Wi-Fi) fork, not measured on
the X716B**; see `docs/porting-log.md` Session 24.

- **Iris:** `&iris` enabled, `firmware-name = qcom/vpu/vpu30_4v.mbn`
  (downstream `vidc,firmware-name`). The blob is this device's own dump
  (sha256 `422207b8…12fe`); the X710's is different (`431e976f…3787`) and
  will not authenticate here. On the X710 it registers `iris_driver`
  (VP9, H.264, HEVC to NV12) and cut 1080p VP9 decode from 3.20 s to
  0.15 s CPU.
- **Camera rotation:** both sensors use `rotation = <0>`; stock
  `sensor-position-roll` (rear 90, front 270) does not map onto the V4L2
  property (X710 measurement in GNOME Snapshot: value applied clockwise
  as-is).
- **Front camera:** re-enabled at 7-bit `0x21` (the fork's full
  `0x08..0x77` sweep answered only there; `0x20` is the module EEPROM),
  MCLK4, GPIO17 enable, GPIO117 reset. VDIG comes from the panel's shared
  L11B rail, which stays at **1.2 V** here (the X710 uses 1.104 V, its
  stock vote); the sensor's 1.1 V request is therefore not honoured.
  **Verified 2026-09-26: front probes and captures at ~15 fps on the X716B.** If the rear camera drops out of `media-ctl -p`, set
  `hi1337_front` to `status = "disabled"` and remove `&camss` `port@4`
  and the front `port {}`. Front and rear share csid0/vfe0/video0, so
  only one can stream at a time.
- **Lens:** the DW9808 answers I2C only while the sensor holds the shared
  `rear_cam_vio` rail; init is deferred until then. Default
  `focus_absolute=384` (X710 plateau 307-409) is set by udev; the X716B
  plateau is unmeasured.
- **Accelerometer:** needs the `ssc-accel` tag on `fastrpc-adsp` for
  iio-sensor-proxy to look it up; the mount matrix in
  `61-gts9wifi-sensor-mount-matrix.rules` is unchanged from before.

## Optimized kernel, Gunyah/binderfs (measured 2026-09-27, Session 27)

- **Running kernel**: `7.2.0-x716-opt-baseline-dirty` boots and is stable
  on the internal Fedora root (`/dev/sda34`). MGLRU active
  (`/sys/kernel/mm/lru_gen/enabled` = `0x0003`). UFS root (`sda`) scheduler
  unchanged from the pre-optimization baseline: BFQ, `low_latency=1`.
- **Binderfs measured working**: `CONFIG_ANDROID_BINDERFS=y` mounts
  `/dev/binderfs` with `binder`, `binder-control`, `hwbinder`, `vndbinder`
  all present. Not yet measured: an actual cross-process Binder
  transaction (`scripts/waydroid-kernel-smoke.c` exists but hasn't been
  run against this kernel).
- **Gunyah host fully working on real X716B hardware (measured
  2026-09-27, Session 28)**: the Session 27 `-EINVAL` was a locally-
  authored validator bug (`gunyah-x716-validation.patch` required every
  child of the firmware's `/hypervisor` DT node to be
  `qcom,resource-manager-1-0`-compatible; real firmware also ships
  `qcom,gunyah-vm` and `qcom,gh-watchdog` siblings). Fixed to require
  exactly one matching child. After the fix: `dmesg` shows `Gunyah:
  applied Qualcomm runtime RM overlay id=1` and `Running under Gunyah
  hypervisor 51/v1`; `/dev/gunyah` present;
  `/sys/firmware/devicetree/base/hypervisor/` shows all three real
  children (`qcom,gunyah-vm` reports HLOS is VMID 3). Non-destructive
  smoke tests (`gts9-gunyah-check`, `gunyah-smoke.c` manager-only and
  full run) all pass on hardware.
- **KVM confirmed dead, as predicted architecturally**: `dmesg` —
  `kvm [1]: HYP mode not available`, `kvm_arm_init` returns `-19`
  (`ENODEV`). Gunyah owns EL2; not revisited further.
- **Guest execution confirmed blocked by firmware policy (measured +
  independently statically verified, not assumed from the Ultra)**:
  `scripts/gunyah-vm-start-smoke.c`'s `GH_VM_START` attempt (a 16-byte
  bare AArch64 payload, no OS) fails at the memory-donation stage —
  `dmesg`: `RM rejected message 51000012/51000013. Error: 3`
  (`GH_RM_ERROR_DENIED`) on both `GH_VM_ANDROID_LEND_USER_MEM` and
  `GH_VM_SET_USER_MEM_REGION` — before `gh_rm_vm_configure`/
  `gh_rm_vm_init` are ever reached. (An initial attempt at GPA
  `0x80000000` was a self-inflicted bug — that exact range is
  `80000000-80dfffff : reserved` in `/proc/iomem`, the SoC's own
  `hyp_mem` carveout; retrying at a confirmed-free GPA `0xc0000000`
  reproduced the identical RM denial, ruling out the address collision.)
  Read-only extraction of this device's own `hyp` partition (sha256
  `1e6e87c78342474f10d97e47b59378caf522bd46ec76c2355d2ac98bc80ac6ff`,
  pulled directly from `/dev/disk/by-partlabel/hyp` in the running
  Fedora session — no TWRP needed) and independent `llvm-objdump`
  disassembly of the embedded Resource Manager ELF (file offset
  `0x1145c0`) found the generic VMID allocator capped at 63
  (`cmp w0, #0x3f` at offset `0x39288`) and a privilege gate requiring
  VMID ≥ 64 (`cmp w8, #0x40` at offset `0x47100`) — file offsets matching
  the Ultra's own documented findings for their (differently-hashed)
  firmware almost exactly. Conclusion: this firmware enforces the same
  self-contradictory policy the Ultra found (generic allocation can
  never grant a privileged VMID), confirmed independently on X716B's own
  extracted firmware rather than assumed transferable. No unsigned/
  owner-supplied guest (including a future Windows ARM64 attempt) can
  execute on this specific `hyp` build via any Linux-side change. See
  Session 28, `docs/porting-log.md`, for the full evidence chain.

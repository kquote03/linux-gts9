# Porting the device overlay to a new distro / init system

This project's kernel, DTS, and firmware-staging pipeline are shared across
every rootfs target. The *userspace device overlay* — the systemd units,
udev rules, ALSA UCM configs, and small hardware-workaround scripts this
port has accumulated — used to live entirely under `rootfs/overlay/` and
was, in practice, only ever applied by `scripts/build-fedora-rootfs.sh`.
That meant real, hard-won fixes (pd-mapper's PDR registry files, the
AudioReach topology reuse, per-amp channel routing) were only reachable
from Fedora, even though nothing about them is Fedora-specific. This repo
carries five rootfs builders (`build-fedora-rootfs.sh`, `-alpine-`,
`-buildroot-`, `-ubuntu-`, plus the bring-up ramdisk); the split below
exists so the next one doesn't silently miss this work.

> **Downstream patches.** The userland components this port builds from source
> (libssc, pd-mapper, hexagonrpcd, iio-sensor-proxy, libcamera, v4l2-relayd) are
> patched, and none of the patches can be left to a distro's own packaging.
> Their versions, patch order and build flags live in one place
> (`specs/sources.lock`, `specs/<component>/series`) and are built by the shared
> `scripts/build-downstream-userland.sh`, which every rootfs builder calls. What
> each patch does, why it is not upstream and what each distro still lacks:
> `docs/downstream-patches.md`.

## The split

**`rootfs/overlay-common/`** — apply this from *every* rootfs builder,
unconditionally. Nothing in it assumes systemd (or any other specific init
system):

- `usr/share/alsa/ucm2/**` — ALSA UCM2 configs. Standard `alsa-lib`/
  `alsa-ucm-conf` tree, same path on every distro that ships ALSA.
  *Something* still needs to trigger UCM's `BootSequence` for a card
  (PipeWire's ALSA-UCM integration, PulseAudio's `module-alsa-card`, or a
  manual `alsaucm` call) — this project hasn't confirmed that happens
  automatically on a minimal rootfs, which is why `gts9wifi-audio-init`
  (below) exists as a belt-and-suspenders fallback.
- `usr/lib/udev/rules.d/**` — udev rules. udev (or a fork like Alpine's
  eudev) runs independently of the init system.
- `usr/share/dbus-1/system-services/**` — D-Bus service activation files.
  Same reasoning: D-Bus doesn't care what PID 1 is.
- `usr/libexec/gts9wifi-*` (most of them) — plain POSIX `/bin/sh` scripts
  with no `systemctl`/`journalctl` calls baked in. Safe to invoke from any
  init system's own hook mechanism.
- `etc/locale.conf`, `etc/machine-info` — plain key=value files; harmless
  even where nothing reads them (`localed`/`hostnamed` are systemd
  components, but these aren't systemd-*only* file formats).

**`rootfs/overlay-systemd/`** — Fedora's own layer, and the reference
implementation for what a new init system's equivalent layer needs to
cover:

- `usr/lib/systemd/system/**`, `usr/lib/systemd/system-preset/**` — unit
  files and the enablement preset.
- `etc/systemd/**` — drop-ins (`*.service.d/`), `journald.conf.d`,
  `logind.conf.d`. Suspend recovery is expressed as the ordered
  `gts9wifi-resume.service` stop action on `sleep.target`; the old
  `system-sleep/` wrappers are intentionally absent because Fedora does not
  search that source-tree path for this overlay.
- `etc/tmpfiles.d/**` — `systemd-tmpfiles`' own convention.
- Memory policy: `etc/systemd/zram-generator.conf` (zstd, 1.5x RAM, in
  `/etc` so it overrides Fedora's zram-generator-defaults), systemd-oomd
  drop-ins (`etc/systemd/oomd.conf.d/`, `user@.service.d/`, `-.slice.d/`)
  and `usr/lib/systemd/system-preset/80-gts9-trim.preset`; the matching
  sysctls are in `overlay-common/etc/sysctl.d/91-gts9-memory.conf`.
- The `usr/libexec/gts9wifi-*` scripts that call `systemctl` directly
  (`gts9wifi-bt-revive`, `gts9wifi-wait-sensor-proxy`,
  `gts9wifi-sensors-resume`, and the resume helper) — these encode systemd-specific *behavior*
  (restarting a named unit), not just systemd-specific *placement*, so
  they don't belong in the common layer even though they're plain shell.

**`rootfs/overlay-kde/`** — optional desktop layer for KDE Plasma 6
(plasmalogin), applied after the init-system layer (and after
`overlay-internal/` on internal installs). System-wide defaults only, no
per-user dotfiles: `etc/xdg/{powerdevilrc,kscreenlockerrc,kwinrc,baloofilerc}`
(power key = suspend, lock on resume, battery: dim 30 s / screen off 60 s /
suspend 5 min, AC: screen off 5 min / never suspend; plasma-keyboard as the
KWin input method so it also shows on the lock screen; touch edges; file
indexing off), `etc/systemd/user/app-*@autostart.service -> /dev/null`
masks for background autostart entries (Discover notifier, ABRT applet,
kalendarac/Akonadi, sealert), `etc/environment.d/60-gts9-touch.conf`
(native-Wayland Firefox/Zen) and `etc/plasmalogin.conf.d/20-gts9-autologin.conf`
(the Fedora builder rewrites `User=` to `$GTS9_USER`). Built by
`GTS9_DESKTOP=kde scripts/build-fedora-rootfs.sh`. Unlock is the account
password; for a short numeric PIN set it as root (`sudo passwd <user>`, root
bypasses pwquality's length check) — that also becomes the sudo password.

**Pushing overlays to a running tablet:** `scripts/push-overlay.sh` merges
`overlay-common`, `overlay-systemd`, `overlay-internal` and `overlay-kde`
(or the overlays named on the command line) in builder order, stages them
over SSH, installs them root-owned with `rsync --checksum` (only the
executable bit is carried; existing directories are left alone; nothing is
deleted), then runs `daemon-reload`, `udevadm control --reload`,
`sysctl --system` and `systemd-tmpfiles --create`. Run with `--dry-run`
first: it lists every file that would change. Host, known_hosts and extra ssh
options come from `GTS9_HOST`, `GTS9_KNOWN_HOSTS`, `GTS9_SSH_OPTS`; sudo
prompts on the terminal unless `GTS9_SUDO_PASS` is exported (never write it
into a file). Units are reloaded, not restarted; zram size/algorithm changes
need a reboot.

## Porting checklist for a new distro/init system

1. Apply `rootfs/overlay-common/` as-is — no adaptation needed.
2. Write your own `rootfs/overlay-<initsystem>/`, using
   `rootfs/overlay-systemd/` as the thing to translate *from*, not copy:
   - Each `.service`/`.mount`/`.path` unit needs an equivalent start/stop
     hook in your init system (an OpenRC init script, a runit `run` file,
     a BusyBox `inittab`/`rcS` entry, etc.), preserving the same
     `After=`/`Requires=` ordering intent documented in that unit's own
     comments — several of these encode real, hard-won hardware
     workarounds (e.g. `gts9wifi-adsp-boot.service`'s ordering after
     `gts9wifi-panel-coldboot-recover.service`: starting the ADSP
     concurrently with that suspend cycle froze the board outright on
     real hardware).
   - The 3 `systemctl`-calling scripts need their `systemctl restart
     <unit>` calls translated to your init system's own service-restart
     command.
   - Preserve the suspend ordering encoded by `gts9wifi-resume.service`:
     stop the USB host helper only after the kernel resumes, then queue the
     bounded sensor recovery outside the suspend transaction. An init system
     without systemd needs its own equivalent post-resume hook.
   - The system-preset's enable/disable list documents *why* each unit
     is or isn't auto-started (some are deliberately manual-start-only —
     read those comments before blindly enabling everything).
3. Confirm your rootfs builder copies
   `vendor-firmware-dump/firmware/qcom-sm8550/*` (produced by
   `scripts/extract-vendor-firmware.sh`, which also stages the
   AudioReach topology binary — see that script and
   `scripts/stage-audioreach-topology.sh`) into `/lib/firmware/qcom/
   sm8550/` the same way `build-fedora-rootfs.sh` does. This is pure data,
   not distro-specific at all, but a builder that doesn't know to look
   there will silently ship a device with no ADSP and no sound.
   Also stage `vendor-firmware-dump/firmware/vpu30_4v.mbn` at
   `/lib/firmware/qcom/vpu/vpu30_4v.mbn`: the DTS's `&iris` node names it,
   and it is this device's Samsung-signed VPU image (an X710 copy will not
   authenticate). Without it the iris driver fails to probe and there is no
   hardware video decode (`build-fedora-rootfs.sh` fails the build if it is
   missing; the other builders have not been updated yet).
4. Confirm *something* triggers ALSA UCM's `BootSequence` for the sound
   card (see the `overlay-common` note above), or otherwise apply the
   equivalent `amixer cset` calls some other way -- without this the
   card instantiates and streams cleanly but produces no audible sound.

## Current status of the other builders

`build-alpine-rootfs.sh` (OpenRC) and `build-ubuntu-rootfs.sh` (systemd,
same init system as Fedora) predate the ADSP/audio/sensor work entirely
and haven't been revisited since the Fedora pivot — likely stale against
the current kernel config regardless of this split. `build-buildroot-
rootfs.sh` is deliberately minimal (Weston-only, no Mesa/GPU, no attempt
at ADSP/audio/sensors) and isn't a target for this checklist at all. This
split is preparatory, not a claim that any of the three currently work.

## NixOS — the reference non-Fedora port

`nixos/` (a standalone flake) is the worked example of this checklist for
a non-Fedora target. NixOS is also systemd, so step 2's *translation* is
mostly mechanical — each `gts9wifi-*.service` becomes a
`systemd.services.<name>` in `nixos/hardware.nix` with the same
`After=/Before=` intent, `85-gts9wifi.preset` drives `wantedBy` (so the
ADSP chain stays manual-start), and the sleep hooks land in
`/etc/systemd/system-sleep/`. `nixos/hardware.nix` carries all of this
device-specific plumbing; `nixos/configuration.nix` is the separate,
user-facing desktop/package layer (see `nixos/README.md`) — worth
keeping that split for a third distro too, if its packaging supports it.
What's genuinely different and worth copying if you do a third distro:

- The Qualcomm sensor/ADSP stack (`libssc`, `pd-mapper`, `hexagonrpcd`,
  `iio-sensor-proxy`-with-SSC) is packaged from the **same source pins**
  the Fedora builder uses (`nixos/packages/*.nix`) — reuse those pins.
- Firmware (step 3) is one merged `/lib/firmware` derivation
  (`nixos/packages/x716b-firmware.nix`) fed to `hardware.firmware`; the
  HexagonFS `-R` payload is a separate package at
  `/usr/share/qcom/sm8550/Samsung/gts9-5g`.
- The kernel module tree is the prebuilt `out/kernel/modules-out`,
  wrapped as a kernel package so it matches the boot bundle's `Image`
  vermagic — do **not** let the distro build its own kernel.
- Root is found by filesystem **label `X716B_ROOT`**
  (`scripts/build-real-root-initramfs.sh`), so a rootfs image works on
  the microSD or on `userdata` unchanged.

See `nixos/README.md`.

**Internal Fedora deployment (Session 26):** apply `rootfs/overlay-internal/`
last, after the normal Fedora layers. This switches growth to filesystem-only,
mounts stock persist/DSP with `ro,noload`, stores the writable sensor registry
under `/var/lib/gts9/` on userdata, and disables automatic boot-image Bluetooth
provisioning (the retained deployed DTBs already contain the device address).
The internal image uses `X716B_INTERNAL` in both fstab and the label-only
initramfs; it must never fall back to an inserted `X716B_ROOT` microSD.
See `docs/internal-storage.md`.

## Debian — the reference apt/dpkg port

**Status: complete, real-hardware-validated** (feature parity with the
Fedora/NixOS targets — WiFi/BT/audio/S Pen/charging/touch, minimal
Plasma 6 Wayland desktop with SDDM, USB debug console, root-partition
autogrow — every fix this log documents was re-verified live on this
build too; see the Session 14 addenda in `docs/porting-log.md`).

`scripts/build-debian-rootfs.sh` builds a Debian **unstable (sid)**
aarch64 rootfs with a minimal Plasma 6 Wayland desktop: the packages are
named explicitly (`kde-baseapps plasma-desktop plasma-workspace udisks2
upower konsole`, plus `sddm`/GPU/input/audio/network/bluetooth/tablet
packages), not pulled in via `task-kde-desktop`/`kde-standard` (confirmed
live that pulls ~1500 packages, far more than this device needs) or even
Debian's own `kde-plasma-desktop` metapackage (same resulting closure
either way, but naming the packages directly keeps the install line
itself the legible source of truth instead of a pointer into whatever
the metapackage resolves to today). Debian is systemd + merged-`/usr` by
sid, same as Fedora, so step 2's overlay application needs **no
translation at all** — `cp -a rootfs/overlay-common/.` and `cp -a
rootfs/overlay-systemd/.` verbatim, exactly like the Fedora builder.

**Reproducibility, split from upgradability**: both debootstrap and every
`apt-get install` **during the build** point at a fixed-timestamp
`snapshot.debian.org` URL (`$DEBIAN_SNAPSHOT`), not the live rolling
archive — re-running the script resolves the identical package set every
time, a *stronger* guarantee than the Fedora builder's own (honestly
non-pinned) live dnf mirror. But that pin is a build-time-only mechanism:
right before the final `apt-get clean`, the script rewrites the
**shipped** image's `/etc/apt/sources.list` to the live `deb.debian.org`
archive and deletes the snapshot-only `apt.conf.d` file (`Check-Valid-
Until=false`/`Install-Recommends=false`, both pin-only knobs), so a real
device running this image gets normal, upgradable `apt update`/`upgrade`
behavior instead of staying frozen at the build's snapshot forever.

What's genuinely new here, not just a copy of the Fedora/NixOS work:

- **This build environment's `chroot(2)` is unconditionally blocked**
  (confirmed live: even `chroot dir /bin/true` returns exit 255 with zero
  output) — debootstrap's `--second-stage` and every later `apt-get
  install` run under **`proot`** instead (`run_in_chroot_once`), a pure
  ptrace-based path-translation layer needing neither `chroot(2)` nor
  `mount(2)`, combined with the root flake's `$QEMU_AARCH64_STATIC`
  (genuinely static, not the plain dynamically-linked `qemu-user`
  package, which pulls in an easy-to-break host `.so` closure). A
  real host's `chroot()` would work fine too; proot is a strict
  superset, so it's used unconditionally rather than branching per
  environment.
- **`systemd-tmpfiles --create` cannot run under this proot build at
  all** — a confirmed-live, deterministic upstream proot bug
  (`path.c:547: compare_paths2: Assertion length2 > 0 failed`,
  unconditional, not just on first-create) that pre-seeding cannot work
  around (unlike `systemd-sysusers`, which only crashes when actually
  creating something new, and so IS fixed by pre-seeding). The real fix:
  divert `/usr/bin/systemd-tmpfiles` to a no-op stub for the whole
  package-install phase (the same `policy-rc.d`-style technique
  container pipelines use to block service *starts* during installs),
  then run the real thing exactly once from the **host** (no qemu/proot,
  `$SYSTEMD_TMPFILES_HOST`) after every package is installed.
- **Two Debian packaging quirks any meson-based source build here will
  hit**: `dependency('udev')`/`dependency('systemd')` look for the OLD
  pkg-config names — Debian's `libudev-dev`/`libsystemd-dev` ship
  `libudev.pc`/`libsystemd.pc` instead, with no compatibility alias.
  Symlink `udev.pc -> libudev.pc` and `systemd.pc -> libsystemd.pc`
  before building anything. hexagonrpcd's own `meson.build` also
  installs its `.service` units under `get_option(libdir)/systemd/system`
  directly (not via the systemd dependency's `systemdsystemunitdir`
  variable), which resolves to the multiarch triplet directory
  (`/usr/lib/aarch64-linux-gnu/systemd/system`) on Debian, not systemd's
  real search path — relocate them after install.
- Same sensor/ADSP stack, same source pins as Fedora/NixOS (`libssc`,
  `pd-mapper`, `hexagonrpcd` + Samsung patches, `iio-sensor-proxy` +
  SSC). apt package names differ from dnf's (see the script's own
  build-deps comment) — `libqrtr-dev` (plain C reference library) is
  a real, separate dependency from `libqrtr-glib-dev` (GLib bindings),
  easy to miss since Fedora's single `qrtr-devel` covers both.
- Root found by filesystem label **`X716B_ROOT`**, same as every other
  builder — `scripts/deploy-rootfs.sh`'s `sd`/`twrp-sd`/`userdata`
  targets and the already-flashed boot bundle work unchanged.

See `scripts/build-debian-rootfs.sh`'s own header for the full reasoning
behind each of the above, and `docs/porting-log.md` for the live
debugging session that found them.

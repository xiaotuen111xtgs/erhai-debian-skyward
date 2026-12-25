# Changelog

## v1.1.1 — 2026-12-25 (Debian forky)

### Added

- **Media**: forky `qcom-va-driver` 1.1.0 + tests, FFmpeg 9.1, GStreamer 1.28
  VA/VPX/dav1d; AV1-capable patched `qcom-iris.ko` (NOSHOW/POC/tier) with stock
  backup + `erhai-media-av1` toggle; `erhai-media-diag`; env ranks; docs/MEDIA.md.
  AV1 experimental/device-qualification pending; VP8 de/en and VP9 encode are
  software-only (no Iris hardware codec); H264/HEVC de/en + VP9 decode + AV1
  decode hardware path; dav1d/libvpx fallbacks.
- **Camera/flashlight log receivers**: `erhai-camera-diag` (`--target
  rear|front|flashlight|all`, `--launch snapshot|focus|front`), wrapper
  `erhai-flashlight-diag`, `erhai-torch-state`; root cause of Debian 13 Snapshot
  failure (0.7/0.8 IPA split) fixed by forky; XDP/WirePlumber ordering workaround
  documented; GNOME 51 extensions metadata 48–52 + kimpanel patches.
- **Skyward auto-detect**: `skyward-to-android` resolves the saved Android boot
  set from raw userdata (no `/dev/block/by-name`); validates AREA/extents/SHA;
  fails closed if a saved set is advertised but unusable; `--allow-bundled`,
  `--no-store`, `--from`; legacy store support; `--dry-run` source.
  `skyward-store-extract` rewritten. Tests: 133 auto-detect + 21 store extract.
- Update pack `1.1.0→1.1.1` (scripts + overlay + AV1 module + stock backup;
  `erhai-media-av1`), packages `qcom-va-driver-tests`/`lz4`.
- AV1 kernel patches 0001..0003 + build record under `build/media/`.

### Verification

- 1.1.1 rootfs 88/88, GNOME 51 18/18, package 21/21, QEMU login 41 s (erhai
  7.4 kernel, image unchanged); image `f2552f9a…`, zip `436ba8fb…`.
- Update pack offline install/dry-run; 1.0.0 pack scripts-only/convert-only/dry-run.
- Skyward tests 133+21, existing suite 920; camera/media syntax and host smoke.
- **Device tests still required**: AV1/media decode/encode, camera front/Snapshot,
  flashlight, Skyward real-store round trip, 1.0.0 full in-place upgrade.


## v1.1.0 — 2026-12-25 (Debian forky)

First **Debian forky (testing, Debian 14)** release, replacing Debian 13 trixie +
backports.

### Changed / added

- Builder targets forky (`SUITE`/`UPDATE_SUITE`/`SECURITY_SUITE`, default forky);
  standard forky/-updates/-security only, no backports/pins/Default-Release.
- Forky native stack: GNOME 51, Mesa 26.3.2 (A830 native, no binary patch),
  libcamera 0.8 only, PipeWire 1.6.12, WirePlumber 0.5.21, iio-sensor-proxy 3.9 +
  libssc2, qcom-va-driver 1.1.0, FFmpeg 9.1, GStreamer 1.28, Python 3.14.
- `OBSOLETE/`: trixie rootfs-work/pins/logs, Mesa 26.1.6 A830 patch, private
  iio-sensor-proxy backport, custom erhai-iris-vaapi driver, old verifiers.
- GNOME 51 extensions: metadata 48–52, erhai-torch/charge-indicator verified,
  kimpanel patched; dynamic GNOME verifier (`verify_gnome_extensions.py`).
- Version-agnostic verifiers: rootfs 88/88, package 21/21, GNOME 18/18; no exact
  package versions; capability floors only (Mesa ≥26.3, GNOME ≥50).
- Camera root cause identified: Debian 13 PipeWire/libcamera 0.7 vs IPA 0.8 split
  (forky 0.8-only); XDP/WirePlumber ordering remains a log-receiver target.
- forky GDM 51 `XorgEnable=false` alongside legacy `WaylandEnable=true`.
- Update pack 1.0.0→1.1.0 (`--scripts-only` default, opt-in
  `--dist-upgrade-forky --yes` with apt-state backup, source conversion and
  fail-closed handling).
- 1.1.0 rootfs image `d1575cc2…`, zip `c40f94b5…` (2,388,368,599 B), QEMU boot
  to login in 40 s (erhai 7.4 kernel), image byte-identical after boot.
- 1.1.0 does **not** yet include media matrix/AV1 kernel module, camera/flashlight
  log receivers or Skyward auto-detect; those are v1.1.1.

### Known issues

- **Pogo keyboard/touchpad and touch pen: unknown/untested**.
- Sensors use distro iio 3.9 + stock libssc2 (stream-delivery tuning no-op); verify.
- Camera front / Snapshot portal, media hardware, and forky hardware re-test are
  pending on-device verification.
- `erhai-physical-platform.service` still fails (early-initramfs VM identity).
- Ubuntu-only: snapd/Snap, GunyahVM, qcom NPU, Resources, erhai APT/apps/kernel/
  firefox.


## v1.0.0 — 2026-12-24

First public release: Debian 13 (trixie) arm64 + Skyward dual boot for the
OnePlus Pad 2 Pro (`erhai` / OPD2413), using the unchanged Ubuntu erhai kernel /
`boot` / `vendor_boot` and stock LOS24 `dtbo`.

### Added

- Debian 13 rootfs (GNOME 48, PipeWire, libcamera 0.7/0.8, tuned/tuned-ppd,
  iio-sensor-proxy, etc.) and Skyward second-system package.
- Vendor_boot-aware Skyward recovery (`skyward-vendor-boot.patch`,
  `build/skyward-ours`), and return-to-Android tooling (`skyward-to-android`,
  `skyward-status`, `skyward-request-debian`, `skyward-backup-android`,
  `skyward-store-extract`).
- Mesa A830 speedbin wildcard fix (`0xffff44050001`, pre-applied; originals
  kept for `--revert`).
- Bluetooth `erhai-bt-address` Python 3.13 HCI bind fallback.
- Hardened first-boot SSC sensor registry import (persist fallbacks, `--force`,
  in-tree symlinks, tolerant socinfo, `/run` log, unit ordering).
- 40-feature compatibility scanner (`erhai-hw-diag`, `erhai-compat-report`,
  `build/compat/matrix.json`) and static Ubuntu-vs-Debian gap study.
- `skyward-to-android` default `--force` zero-padding; `--no-force` exact size.
- GitHub guides: build, flash, recovery, status, custom Android, compatibility.
- Release asset tooling and split-zip release (`<2 GiB` parts).

### Fixed

- First-run lookups: GPU1 llvmpipe fallback no longer fails GPU; display
  `connected\n`; Bluetooth address from `bluetoothctl`; battery `Battery\n`;
  Debian by-name absence; USB keyboard mistaken for Pogo keyboard.
- Custom 64 MiB boot images no longer require `--force` manually.
- Sensor import no longer fails on persist path/symlink/socinfo/race cases.

### Known issues

- **Pogo keyboard/touchpad and touch pen: unknown/untested** (tester report).
- SSC sensors: import path hardened; tester reports the patched hardware works; record final state with `erhai-hw-diag`.
- Camera preview unverified (`csiphy 4 init fail`); nodes and Snapshot present.
- `erhai-physical-platform.service` fails: Ubuntu early-initramfs VM-identity
  correction not ported (outside the 40-row table).
- GNOME 48 vs Ubuntu GNOME 50: auto-brightness curve, brightness persistence,
  power-key lock, external-touch mapping and tablet OSK are Ubuntu GNOME 50
  patches; approximations only.
- Ubuntu-only: snapd/Snap, GunyahVM, qcom NPU, Resources, erhai APT/apps/kernel/
  firefox. Waydroid optional.

### Verification

rootfs 68/68; package 19/19; QEMU boot to login; 826 script checks / 9 files;
sensor-import 15; BT bind on Python 3.13.5 and 3.14.4; original release manifest
77/77 (the four Android backup images ship in `android-backup.tar.zst`); release
assets verified via `SHA256SUMS.assets`.

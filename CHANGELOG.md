# Changelog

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

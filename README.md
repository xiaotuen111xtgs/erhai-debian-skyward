# erhai Debian 13 + Skyward dual boot

Debian 13 (trixie) arm64 on the **OnePlus Pad 2 Pro** (`erhai` / OPD2413 / SM8750P),
packaged as a **Skyward second-system zip** that dual-boots alongside LineageOS 24.

The Debian rootfs runs the **unchanged Ubuntu erhai kernel + `vendor_boot`/DTB**
from the [yzddmr6/onepluspad-2pro-mainline](https://github.com/yzddmr6/onepluspad-2pro-mainline)
port, with a custom Skyward-compatible `init_boot` ramdisk and a vendor_boot-aware
Skyward recovery. The port adds GPU/Bluetooth/sensor compatibility work for Debian 13,
a 40-feature compatibility scanner, and return-to-Android tooling.

> **Status (2026-12-24):** The tester reports the patched hardware (GPU, Bluetooth,
> display, battery, video, sensor import, etc.) working; **the Pogo keyboard and the
> touch pen are still unknown/untested**. Record the final per-feature state with a
> fresh `erhai-hw-diag` run. See [docs/STATUS.md](docs/STATUS.md).

## Release

**v1.0.0** (published 2026-12-24) — see the
[v1.0.0 release](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.0.0)
for the ready-to-flash images and checksums. Because GitHub limits a release asset
to 2 GiB, the 2.34 GB Skyward zip is split into two parts:

```sh
# after downloading debian13-skyward-erhai.zip.part-00 and .part-01:
cat debian13-skyward-erhai.zip.part-0* > debian13-skyward-erhai.zip
sha256sum debian13-skyward-erhai.zip
# 95465d672706f04568a7963e88a71c0d01cfd655196a4fcc9710e0f85dacbb7b
```

Asset list, hashes and split instructions: [release/ASSETS.md](release/ASSETS.md) and
[release-notes/v1.0.0.md](release-notes/v1.0.0.md). The release includes:

- `debian13-skyward-erhai.zip.part-00/01` — Skyward second-system package (rootfs +
  unchanged Ubuntu `boot`/`vendor_boot` + custom `init_boot`); the 8 GB rootfs image is
  inside it and is not uploaded separately.
- `skyward_erhai_los24_vendor.img` — vendor_boot-aware Skyward recovery.
- `android-backup.tar.zst` — stock LineageOS 24 `boot`/`init_boot`/`vendor_boot`/`dtbo`
  restore set + `SHA256SUMS` (for fastboot recovery).
- `init_boot.img` — **raw template only**; never fastboot-flash it (Skyward wraps it
  with `skyward/map` + a per-install `system.toml` at install/switch; see
  [docs/RECOVERY.md](docs/RECOVERY.md)).
- `erhai-dualboot-scripts.tar.gz`, `erhai-tools.tar.gz`, manifest, patch and checksums.

## Quick start

1. **Read [docs/FLASHING.md](docs/FLASHING.md)** and back up your Android boot set. Especially for your boot.img, init_boot.img, dtbo.img, and vendor_boot.img so that you can reboot back to your Android.
2. Flash the Skyward recovery (if not already on the vendor_boot-aware build):
   ```sh
   fastboot flash recovery skyward_erhai_los24_vendor.img
   fastboot reboot recovery
   ```
3. In Skyward: **Install → `debian13-skyward-erhai.zip`** → choose a 16 GB+ root area
   → wait for write/read-back → **Dual boot → Debian 13**.
4. Login: user `erhai`, password `erhai` (root password `erhai`).
5. Import your backup Android boot.img, init_boot.img, dtbo.img, vendor_boot.img to /usr/share/erhai-dualboot/android-custom in Debian so that you can reboot back to your Android.
6. Return to Android from Debian:
   ```sh
   sudo skyward-to-android --dry-run
   sudo skyward-to-android
   ```
   `--force` (zero-pad shorter images) is the **default**; use `--no-force` to require
   exact partition sizes. Custom kernels can be preserved via Skyward's saved store or
   `/usr/share/erhai-dualboot/android-custom/` — see
   [docs/CUSTOM-ANDROID.md](docs/CUSTOM-ANDROID.md).
7. If Debian does not boot, recover with fastboot; see [docs/RECOVERY.md](docs/RECOVERY.md).

## Documentation

| Guide | Contents |
|---|---|
| [docs/STATUS.md](docs/STATUS.md) | Per-feature status, tester report, known issues, manual checklist |
| [docs/FLASHING.md](docs/FLASHING.md) | Requirements, backup, Skyward install, return to Android, custom kernel |
| [docs/RECOVERY.md](docs/RECOVERY.md) | `/skyward/map is missing`, raw init_boot, fastboot restore, wrap tool |
| [docs/BUILDING.md](docs/BUILDING.md) | Rebuilding rootfs/init_boot/package/recovery and verification |
| [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) | 40-feature Ubuntu-parity scanner, first-run results, gap analysis |
| [docs/CUSTOM-ANDROID.md](docs/CUSTOM-ANDROID.md) | Preserving a custom Android boot image / kernel |
| [docs/DETAILED-GUIDE.md](docs/DETAILED-GUIDE.md) | Full engineering guide (boot design, validation, provenance) |
| [BUILD_REPORT.md](BUILD_REPORT.md) | Detailed build/provenance evidence |
| [release/evidence/](release/evidence/) | Logs, analysis and verification reports |

## Repository layout

```
build/            source: rootfs assembly, scripts, tests, overlay delta, initramfs,
                  compatibility matrix, upstream kernel source, Skyward source, verifiers
release/          user-facing scripts, tools, evidence, manifest and asset docs
docs/             GitHub guides (build/flash/recovery/status/compatibility)
.github/          CI workflows
tools/            release asset assembly/upload helpers
release-notes/    per-release notes
```

Large binaries (Ubuntu/Debian base trees, kernel/firmware/module sets, the rootfs
image, the ready Skyward zip and the recovery image) are **not committed**. They are
published in the release; the binary overlay/firmware/module inputs can be extracted
from the upstream Ubuntu image as described in [docs/BUILDING.md](docs/BUILDING.md).

## What is in this port

- **Debian 13 rootfs** (GNOME 48, PipeWire, libcamera, tuned/tuned-ppd, PipeWire,
  NetworkManager, iio-sensor-proxy, etc.) built with `mmdebstrap`; no Debian kernel
  package — the Ubuntu kernel is booted unchanged.
- **Skyward integration**: `vendor_boot` is part of each system's boot set;
  `dtbo` stays stock because the mainline DTB's `__symbols__` resolves all LOS24
  fixups. Return-to-Android writes boot/init_boot/vendor_boot/dtbo, verifies SHA-256,
  clears Skyward state and reboots.
- **Compatibility fixes on top of the Ubuntu port**:
  - Mesa 26.1.6 missing the Adreno 830 speedbin wildcard (`0xffff44050001`); the
    rebuild pre-applies the 8-byte ID fix (originals kept for `--revert`).
  - `erhai-bt-address` Python 3.13 HCI bind fallback (`bind(): wrong format` on
    Debian vs Python 3.14 on Ubuntu).
  - First-boot SSC sensor registry import hardened (`--force`, persist path/mount
    fallbacks, in-tree symlinks, tolerant socinfo, `/run` log).
  - Default `--force` zero-padding for shorter Android images (`--no-force` for exact).
- **40-feature compatibility scanner** (`erhai-hw-diag` + `erhai-compat-report`):
  classifies Ubuntu-table features into FAIL / PARTIAL / MANUAL / OK / UBUNTU-ONLY /
  EXPECTED-LIMIT / OPTIONAL.
- **Evidence**: QEMU boot, rootfs 68/68, package 19/19, 826 script checks / 9 files,
  15 sensor-import checks, real-device logs and corrected analysis.

## Known issues / out of scope

- **Pogo keyboard and touch pen are unknown/untested** on Debian (see STATUS).
- **SSC sensor import** was failing on the first report; the import path was hardened;
  confirm with `erhai-sensors-rpcd`, `erhai-sensors-gate`, `iio-sensor-proxy` after
  the one-time import + reboot.
- **Camera preview** is unverified (`csiphy 4 init fail` in dmesg); video nodes and
  `gnome-snapshot` are present.
- **`erhai-physical-platform.service`** fails because the Ubuntu port's early-initramfs
  VM-identity correction is not in the Debian initramfs. Outside the support table.
- **GNOME 48 vs Ubuntu GNOME 50**: automatic-brightness curve, brightness persistence,
  power-key lock and external-touch mapping are Ubuntu GNOME 50 patches; Debian can
  approximate some but not all.
- **Ubuntu-only, intentionally not ported**: snapd/Snap, Ubuntu-patched GNOME/mutter,
  GunyahVM, qcom NPU runtime, Resources, erhai apps/APT repository/kernel/firefox.
  Waydroid is optional and not preinstalled.
- **Data loss / bootloader**: unlocking, flashing and switching can wipe data. Keep
  backups; never fastboot the raw `init_boot.img`.

## Provenance and credits

Derived from the Ubuntu 26.04 port by **yzddmr6**:
[onepluspad-2pro-mainline](https://github.com/yzddmr6/onepluspad-2pro-mainline)
(GPL-2.0-only integration code; kernel and third-party components keep their own
licenses). Skyward recovery is based on **AHin16/Skyward** `0.6.1_Hinser`, extended
with our `vendor_boot` support (`skyward-vendor-boot.patch`). Kernel, firmware and
vendor blobs come from the upstream port and the OnePlus/LineageOS sources; see
[NOTICE](NOTICE) and [BUILD_REPORT.md](BUILD_REPORT.md). Original integration work
in this repository is GPL-2.0-only unless a file says otherwise.

## License

[GPL-2.0-only](LICENSE), except third-party components which retain their own licenses
(see [NOTICE](NOTICE)). Firmware is not relicensed.

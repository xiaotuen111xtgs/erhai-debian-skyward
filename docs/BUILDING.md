# Building

The release is built from the delta in this repository plus the upstream Ubuntu
erhai inputs. This page documents the pipeline and what is intentionally not
committed. The full engineering record is in
[BUILD_REPORT.md](../BUILD_REPORT.md) and
[../release/evidence/](../release/evidence/).

## Inputs

| Input | Where to get it | Committed? |
|---|---|---|
| Ubuntu 26.04 erhai port (setup boot image, rootfs, kernel, `vendor_boot`, firmware/modules, upstream scripts) | <https://github.com/yzddmr6/onepluspad-2pro-mainline> (v1.0.2 inputs) | Kernel source `build/linux-sm8750` is included; the Ubuntu base tree/firmware/modules are not |
| Debian 13 arm64 base rootfs | `mmdebstrap` (`build/rootfs-work/build-rootfs.sh`, package list in `build/rootfs-work/packages-installed.tsv`) | No (recreate with `mmdebstrap`) |
| LineageOS 24 stock boot/init/vendor/dtbo | `android-backup/` in release or your own backup | No; release `android-backup.tar.zst` |
| Skyward source | AHin16/Skyward `0.6.1_Hinser` + `build/skyward-ours` (fork) + `skyward-vendor-boot.patch` | Fork source included (minus `target/` and `slides/`) |
| Android kernel/source | `build/linux-sm8750` | Yes (51 MB source; unmodified Ubuntu kernel source) |
| Release binaries (zip/rootfs/recovery) | GitHub release assets | No; release assets |

`build/overlay` in git contains the **configuration/scripts/units/udev/sysfs
delta**, but the large firmware tree (`overlay/usr/lib/firmware`, ~763 MiB) and
kernel modules (`overlay/usr/lib/modules`, ~98 MiB) are excluded. Populate them
from the upstream Ubuntu rootfs before running `install-overlay.sh`; otherwise use
the prebuilt release.

## Pipeline

1. **Debian base** (on a Debian 13 host/arm64 chroot):
   ```sh
   # see build/rootfs-work/build-rootfs.sh, hooks/, packages-installed.tsv
   build/rootfs-work/build-rootfs.sh
   ```
   Installs Debian trixie + backports (Mesa 26.1.6, PipeWire/WirePlumber,
   libcamera 0.7/0.8, tuned/tuned-ppd, GNOME 48, etc.). No Debian kernel is
   installed; the Ubuntu kernel is booted unchanged.
2. **Overlay**:
   ```sh
   # copy firmware/modules from the Ubuntu rootfs into build/overlay if absent
   sudo build/overlay/install-overlay.sh --root build/debian-rootfs
   ```
   Applies the erhai userspace stack (sensors, audio UCM, camera, display power,
   Pogo/pen udev/hwdb, tuned profiles, unit enablement), chooses the camera IPA
   variant, creates state dirs, sysusers/tmpfiles, schemas/hwdb.
3. **Build image**:
   ```sh
   sudo build/build-rootfs-image.sh
   ```
   Installs switch/diagnostic scripts, Android backup set, compat matrix,
   first-boot helpers, and **pre-applies the Mesa A830 chip-ID patch** (originals
   kept under `/var/lib/erhai/mesa-a830-backup/`). Creates `build/rootfs.img`
   (8,000,000,000 bytes; ext4 label `erhai-debian`).
   Verify:
   ```sh
   python3 build/verify/verify_rootfs.py     # expect 68/68
   sudo build/verify/test-debian-qemu.sh     # expects result=ok + login prompt
   ```
4. **init_boot**: `build/initramfs/root` is the custom BusyBox `/init` plus
   `mknewc.py`; raw template `build/initramfs/init_boot.img` (3.6 MiB) and
   Skyward-wrapped `init_boot-with-skyward.img` are included. Rebuild with the
   AOSP `build/tools/mkbootimg/mkbootimg.py` (v4, ramdisk-only, LZ4 legacy) and/or
   `magiskboot`; verify with `build/verify/verify_boot.py`. **Never
   fastboot-flash the raw template for Debian** — Skyward wraps it with
   `skyward/map` + per-install `system.toml`.
5. **Package**:
   ```sh
   build/pack/build-skyward-pack.sh build/rootfs.img
   python3 build/verify/verify_package.py    # expect 19/19
   ```
   The zip contains `system.toml`, Ubuntu `boot.img`/`vendor_boot.img`, custom
   `init_boot.img`, `rootfs.img` and a manifest.
6. **Skyward recovery**: `build/skyward-ours` is the vendor_boot-aware fork;
   `skyward-vendor-boot.patch` is the delta against AHin16 `0.6.1_Hinser`. Build
   the Rust recovery with its own toolchain/README; the tested binary is the
   release `skyward_erhai_los24_vendor.img`.
7. **Tests**:
   ```sh
   sh build/scripts/tests/run-tests.sh        # 826 checks / 9 files
   build/verify/test-sensor-import.sh         # 15 checks
   build/verify/test-bt-address-bind.sh       # Python 3.13/3.14 bind check
   ```
   `test-real-images.sh` needs the big Android images (release
   `android-backup.tar.zst` or upstream payload); they are not committed.
8. **Release assets**:
   ```sh
   tools/release-assets.sh prepare            # splits the zip, archives, checksums
   GH_TOKEN=... tools/release-assets.sh upload v1.0.0
   ```
   See [release/ASSETS.md](../release/ASSETS.md) and
   [release-notes/v1.0.0.md](../release-notes/v1.0.0.md).

## Not fully turnkey from git alone

The 8 GB rootfs, the 2.34 GB zip, Ubuntu base tree/firmware/modules, the
LineageOS payload and the per-device SSC registry are too large or
machine-specific to commit. The repo contains all **our** source, configs,
scripts, tests, patches and the unmodified kernel source; binary inputs come from
the upstream release and the published assets. For most users, use the release
images rather than rebuilding.

## Reproducibility notes

- Rootfs `build/rootfs.img`: `c7462de3…` was the 19:09 build; the 19:36 release
  image is `f9a04f77…6ef7` (force default, probe fixes, sensor hardening). Exact
  hashes are in `release/SHA256SUMS` and `release/evidence/rootfs-report.md`.
- Package `build/pack/debian13-skyward-erhai.zip`: `95465d67…bb7b`, 2,342,268,661 B.
- Rootfs verify 68/68; package 19/19; QEMU to login with image unchanged; tests
  826/9; sensor import 15; BT bind test both Python versions.
- Timestamps/UIDs in the ext4 image are deterministic from the build host; use
  the release hashes for the published artifact.

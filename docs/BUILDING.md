# Building — Debian forky (1.1.x)

The 1.1.x rootfs targets **Debian forky (testing, Debian 14)** using standard
`forky` / `forky-updates` / `forky-security` suites only. There are **no
backports and no package-version pins** in the active builder. The old Debian 13
pipeline is preserved in `OBSOLETE/debian13-backports/`.

## Inputs

| Input | Where | Committed? |
|---|---|---|
| Ubuntu erhai kernel/boot/vendor_boot/DTB | upstream [onepluspad-2pro-mainline](https://github.com/yzddmr6/onepluspad-2pro-mainline); `build/boot-assets/` locally | No (release zip / upstream) |
| Debian forky base | `mmdebstrap` (`build/rootfs-work/`) | No (rebuild) |
| erhai overlay (firmware/modules/userspace) | `build/overlay` (modules/firmware excluded from git; config/scripts included) | Delta only |
| Android restore set | `android-backup.tar.zst` release asset / `build/scripts/android-backup/` | No |
| Skyward fork | `build/skyward-ours` + `skyward-vendor-boot.patch` | Yes (source) |
| Kernel media patches (1.1.1) | `build/media/patches/` + `build/media/kernel/` | Yes |
| Release binaries | GitHub release assets | No |

## Build steps

1. **Base rootfs**:
   ```sh
   cd build/rootfs-work
   echo dsh | sudo -S ./build-rootfs.sh
   # default SUITE=forky; output build/forky-rootfs (override with ROOTFS=DIR)
   ```
   - `SUITE` selects the Debian suite; `UPDATE_SUITE`/`SECURITY_SUITE` default to
     `${SUITE}-updates`/`${SUITE}-security` (sid: empty; stable: **stable-updates /
     stable-security** — the future Debian 14 stable switch). No backports.
   - 1209 packages in the 1.1.0 build (4.62 GB tree); qcom-va-driver, ffmpeg,
     gstreamer1.0-dav1d, lz4, gnome-terminal, gnome-shell, ptyxis were installed
     after the base for the 1.1.0 image (add them to `packages.list` for future
     builds; the active list now has them).
   - Note: mmdebstrap's forky customize hook hit read-only `/proc`/`/sys`; the
     hook now uses `mkdir -p` for those and was re-run on the 1.1.0 tree. A fresh
     build with the fixed hook should complete in one pass.
2. **Overlay**: `sudo build/overlay/install-overlay.sh --root <rootfs>` is
   invoked by `build/build-rootfs-image.sh`. It installs sensors/audio/camera/
   GNOME 51 extensions/tuned/units and compiles schemas/hwdb. No private
   iio-sensor-proxy or custom Iris VA driver: forky provides both natively
   (`iio-sensor-proxy` 3.9 + libssc2, `qcom-va-driver` 1.1.0).
3. **Image**:
   ```sh
   echo dsh | sudo -S env ROOTFS=$PWD/build/forky-rootfs IMG=$PWD/build/rootfs-forky.img \
     bash build/build-rootfs-image.sh
   ```
   Creates an 8,000,000,000-byte ext4 image (`erhai-debian`, UUID
   `8f43c5a2-…`), installs scripts/matrix/first-boot helpers/Android backup set.
   No Mesa binary patch is applied (forky native).
4. **Verify**:
   ```sh
   echo dsh | sudo -S python3 build/verify/verify_rootfs.py --root build/forky-rootfs --img build/rootfs-forky.img
   python3 build/verify/verify_gnome_extensions.py --rootfs build/forky-rootfs
   # optional QEMU userspace boot (needs erhai kernel + virtio):
   echo dsh | sudo -S env KERNEL=build/boot-assets/kernel-7.4.0-rc2-erhai \
     IMG=build/rootfs-forky.img VENDOR_RAMDISK=build/vendor_ramdisk/ramdisk.cpio \
     bash build/verify/test-debian-qemu.sh
   ```
   1.1.0 results: **rootfs 88/88**, **GNOME 51 extensions 18/18**, package
   **21/21**, e2fsck clean. The QEMU log uses the *erhai* kernel from the Ubuntu
   boot image (`build/boot-assets/kernel-7.4.0-rc2-erhai`), not the stock
   Android `build/kernel`.
5. **Package**:
   ```sh
   PACKAGE_NAME=debian14-forky-skyward-erhai-1.1.0 DISTRO_NAME='Debian 14 (forky)' \
   DISTRO_VERSION='14 (forky)' DISTRO_CODENAME=forky \
   OUT=$PWD/build/pack/debian14-forky-skyward-erhai-1.1.0.zip \
   MANIFEST=$PWD/build/pack/debian14-forky-skyward-erhai-1.1.0.manifest.json \
   build/pack/build-skyward-pack.sh build/rootfs-forky.img
   python3 build/verify/verify_package.py --zip ... --manifest ... --rootfs ...
   ```
   `system.toml` id `debian`, name `Debian 14 (forky)`, version `14 (forky)`.
6. **Update packs** (see `update-packs/README.md`):
   ```sh
   cd update-packs
   ./build-update-pack.sh 1.0.0 1.1.0   # scripts + forky overlay + dist-upgrade helper
   ./build-update-pack.sh 1.1.0 1.1.1   # scripts + forky overlay (media/camera/Skyward)
   ```
7. **1.1.1 media/kernel**:
   - `build/media/REPORT.md` has the codec matrix and exact changes.
   - `qcom-va-driver` 1.1.0 + `qcom-va-driver-tests` + FFmpeg + GStreamer dav1d;
     `erhai-media-diag` probe.
   - AV1 kernel patches `build/media/patches/0001..0003` apply to the pinned
     erhai kernel `e87020348141086978e542fcd9661fbf4359e82a`. A patched
     `qcom-iris.ko` (262 KB stripped; same vermagic; same 149 undefined symbols
     as stock; no MODVERSIONS/module signing) is built in `build/media/kernel/`;
     the stock module is kept for `erhai-media-av1 disable`.
   - `build/media/kernel/REPORT.md`/logs record the build; hardware AV1
     qualification needs `qcom-va-driver-tests`/`erhai-media-diag` on device.
8. **Camera/flashlight/Skyward** (1.1.1): `build/camera/REPORT.md`,
   `build/skyward-detect/REPORT.md`; scripts in `build/scripts/`.

## Release assets

1.1.x release assets are assembled from `build/pack/` (zip/manifest),
`update-packs/dist/` (update packs), `release-1.1.x/assets` (split at 1800 MiB
into `<2 GiB` parts, scripts/media tarballs, shared recovery/backup/tools assets)
and recorded in `release/ASSETS-1.1.0.md` / `release/ASSETS-1.1.1.md`.
`tools/release-assets.sh` is the 1.0.0-era helper kept for history.

## OBSOLETE

Debian 13 (trixie) backports are not built anymore. Old builder, pins, Mesa
26.1.6 patch, private iio backport, custom erhai-iris-vaapi, old verifiers and
studies live in `OBSOLETE/debian13-backports/`; the 1.0.0 release stays online.

## Reproducibility notes

- 1.1.0 rootfs: `d1575cc2105d5ec2eab9c2520300b4662ba64a37644b0b1a0f41e0a88e15725e`
  (8,000,000,000 B); zip: `c40f94b59a261c52e98397f2afcc7999a047e10cf207a51aefb9150665181401`.
- 1.1.1 adds media/camera/Skyward changes and rebuilds the image/zip; hashes are
  in its release notes.
- Build timestamps/UIDs are deterministic from the build host; verify against the
  published hashes.

> **Historical 1.0.0 guide (Debian 13 / GNOME 48 / Mesa 26.1.6).** For 1.1.x forky see [STATUS.md](STATUS.md), [BUILDING.md](BUILDING.md), [FLASHING.md](FLASHING.md), [MEDIA.md](MEDIA.md), [CAMERA.md](CAMERA.md), [SKYWARD-IMAGES.md](SKYWARD-IMAGES.md), [UPDATE-PACKS.md](UPDATE-PACKS.md).

# Debian 13 + Skyward dual boot for OnePlus Pad 2 Pro (`erhai`)

This project builds a **Debian 13 (trixie) arm64 rootfs** for the OnePlus Pad 2
Pro (OPD2413, `erhai`, SM8750P) that runs with the **provided Ubuntu 7.4.0-rc2
erhai kernel without rebuilding or changing a single kernel byte**, and packages
it as a **Skyward second-system pack** for dual boot beside LineageOS 24 /
RestlessOS.

Status: **built and statically/QEMU-validated; post-release setuid/GPU and
raw-init_boot recovery fixes applied after on-device feedback.** Hardware
validation remains for the device owner. See [Validation](#validation) and [Untested / risks](#untested--risks).

---

## 1. Deliverables

| File | What it is |
|---|---|
| `release/skyward_erhai_los24_vendor.img` | Skyward recovery for the LOS24 vendor stack, rebuilt from AHin16's `0.6.1_Hinser` source with **vendor_boot-aware dual boot**. Flash to `recovery`. |
| `release/debian13-skyward-erhai.zip` | Skyward second-system package: `system.toml`, unchanged Ubuntu `boot.img`/`vendor_boot.img`, custom `init_boot.img`, Debian `rootfs.img`. Install from Skyward's **Install** page. |
| `release/debian13-erhai-rootfs.img` | The Debian 13 ext4 rootfs image (same bytes as `rootfs.img` inside the zip). 8,000,000,000 bytes, grows to the Skyward area on first boot. |
| `release/erhai-dualboot-scripts/` | `skyward-to-android` (custom-folder + Skyward-store aware), `skyward-to-android-via-recovery`, `skyward-status`, `skyward-request-debian`, `skyward-backup-android`, `skyward-store-extract`, `erhai-gpu-diag`, `erhai-mesa-a830-fix` (pre-applied), `erhai-bt-diag`, fixed `erhai-bt-address` hotfix, `erhai-hw-diag`, `erhai-compat-report`, `compat/matrix.json`, sensor-import hotfix (`erhai-import-sensors-from-persist`, `erhai-sensors-import-registry`, unit), shared `skyward-switch-common.sh`, tests and Android restore set. |
| `release/skyward-vendor-boot.patch` | Source diff against AHin16/skyward `0.6.1_Hinser` (`build/skyward-ours`) that makes Skyward rotate `vendor_boot` with each system. |
| `release/init_boot.img` | **Raw template only — never fastboot-flash it for Debian.** Same bytes as inside the zip before Skyward appends `skyward/map` + `skyward/system.toml`. |
| `release/evidence/` | Verification reports/logs: boot 52/52, rootfs 68/68, package 19/19, QEMU Debian boot, script tests, overlay/rootfs/scripts reports, `INCIDENT-setuid-gpu.md` (setuid/root/GPU fix), `RECOVERY-map-missing.md` (raw init_boot recovery/dump), `CUSTOM-ANDROID-GPU.md` (custom kernel/store fetch/GPU logs), `GPU-ANALYSIS-A830.md` (GPU log analysis + Mesa A830 patch), `BT-DIAG.md` (Bluetooth root cause + Python 3.13 fix), `bt-address-bind-test.log`, `COMPAT-DIAG.md` (40-feature parity collector/analyzer), `FIRST-RUN-ANALYSIS.md` + `first-run-report.md` (corrected analysis of `erhjaidiag_1`), `SENSORS-FIX.md` (first-run sensor import failure + hardening), `sensor-import-test.log`, and `ubuntu-vs-debian-gap.md` + `ubuntu-debian-package-diff.txt` (static Ubuntu/Debian gap study). |
| `release/tools/` | `wrap_init_boot` (+ source), `system-init`, `README.md`: rebuild the per-install wrapped init_boot from `systems.toml`, and dump/inspect instructions. |
| `release/SHA256SUMS` | SHA-256 of every release artifact. |
| `release/README.md` | This guide (paths adjusted for the release directory). |
| `release/BUILD_REPORT.md` | Detailed provenance, design, driver-port notes and validation evidence. |

### Post-release fix (2026-12-24, supersedes the first upload)

The first image accidentally had all setuid/setgid bits stripped by a
`chown -R` in the image assembly script. That made `sudo` fail with
"must be owned by uid 0 and have the setuid bit set", broke `su`/`passwd`/
`pkexec`, and looked like a wrong root password. **The root password was always
`erhai`** (hash verified); GDM also does not allow root login. This package is
the fixed build: `restore-setuid.sh` restores the Debian setuid set, and
`/etc/modules-load.d/erhai-gpu.conf` preloads `gpucc-eliza`/`dispcc-eliza` so
the built-in `msm` GPU driver's deferred probe can bind. `getty@tty2` is
enabled as a root rescue console. Details and on-device recovery commands:
[`release/evidence/INCIDENT-setuid-gpu.md`](release/evidence/INCIDENT-setuid-gpu.md). The old
zip/rootfs (`a043b0ea…`, `9e91e4d9…`) should not be used.

### Artifact hashes

| Artifact | Size | SHA-256 |
|---|---:|---|
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` |
| `debian13-skyward-erhai.zip` | 2,342,268,661 | `95465d672706f04568a7963e88a71c0d01cfd655196a4fcc9710e0f85dacbb7b` |
| `debian13-erhai-rootfs.img` | 8,000,000,000 | `f9a04f7713f974a73aee78eceba4d1ab3ec2c0ab415bfacd00a5e0252be06ef7` |
| `init_boot.img` (unwrapped) | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| `boot.img` inside zip | 100,663,296 | `784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1` |
| `vendor_boot.img` inside zip | 100,663,296 | `76898966f15294106a01eb00aaa3ad4aafef2a5910fac6a42b6fc27a2e836931` |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` |
| rebuilt Skyward `system/bin/recovery` | 11,970,240 | `700443d4d56e36b3f02749054a1ff956d71d81ab11ad1acc55207d852dd77c56` |
| `erhai-dualboot-scripts/erhai-mesa-a830-fix` | 5,036 | `566dbe6a18f8f01b78a948e0463a6cda2009f2458ad1e29b120fff4bbb2390be` |
| `erhai-dualboot-scripts/erhai-bt-diag` | 5,083 | `425bbb8aaedfc80d5b01e9cf44bfb0d0324836d323a6fce7bc9e5f562a2358c2` |
| `erhai-dualboot-scripts/erhai-bt-address` | 17,062 | `ce75cecae3701dabde942005dbe2065af1150acbb86151e58d026bd0329c8ec7` |
| `erhai-dualboot-scripts/erhai-hw-diag` | 58,262 | `bde0b6d8e8bfd7399393bfb7f7b7684be3670955bf43a82e4b1611ddc2c1fcae` |
| `erhai-dualboot-scripts/erhai-compat-report` | 11,880 | `91e55b90c150f12ccd14d0dff982af149d8db5635920a518a0a5950a5a0e14c8` |
| `erhai-dualboot-scripts/skyward-to-android` | 29,168 | `a468e89c13830ec4644fbf3335142f8289d090d24e4b0bcb3f41c8a60bed6505` |
| `erhai-dualboot-scripts/compat/matrix.json` | 17,182 | `34fcf24b524bd275bff10a46ee78136b15b6ee3a65da37509ef39f37328f6c21` |
| `erhai-dualboot-scripts/erhai-import-sensors-from-persist` | 2,768 | `e6d3a95678cab66cf70977bd3d46b1d3003cbd22e92fbd3b3dc546f829f05690` |
| `erhai-dualboot-scripts/erhai-sensors-import-registry` | 9,223 | `a84a3e816548a87950a23dad0523aed2572b2b3f5ecdb12be71dc96b1d6cdd01` |
| `erhai-dualboot-scripts/erhai-sensors-import-persist.service` | 650 | `296b0cf512e023ededdef0cadc38c218dfb382f3bca40e49b60fe56acf9b6f30` |
| `tools/wrap_init_boot` | 865,888 | `b413ac62d9950c7a2dc1f372b4e89b988acdb11ddfc45b2f428b21b65dc780ff` |
| `tools/system-init` | 1,078,040 | `59a2b720f0a3de985cd4d4dca02f84d9bff25234be4a7e548aea3ca74b1fe68e` |

The full workspace under `build/` also holds the extracted Ubuntu rootfs, the
Debian base tree, the overlay, the Skyward source/build, the QEMU logs and all
verification reports.

**Short version:** flash `skyward_erhai_los24_vendor.img` to recovery, install
`debian13-skyward-erhai.zip` from Skyward, select **Dual boot → Debian 13**.
To return to Android from Debian run `sudo skyward-to-android`.

---

## 2. Why this boot design

The erhai ABL boots a **v4 GKI stack**: `boot` carries the kernel, `init_boot`
the generic ramdisk, `vendor_boot` the mainline **erhai DTB** (and early
firmware), `dtbo` the stock overlays. Stock Skyward's second-system feature only
rotates `boot` + `init_boot` and leaves `vendor_boot` and `dtbo` of the installed
Android system in place. That is fine for two Android systems, but **not** for a
mainline Linux kernel:

* The installed Android `vendor_boot` has a downstream `qcom,kera` DTB and
  Android modules; the Ubuntu mainline kernel needs its `oneplus,erhai` DTB
  (ABL overlay sink included) and the early erhai firmware carried in the Ubuntu
  `vendor_boot` ramdisk.
* Therefore `vendor_boot` is a **required part of the second system's boot
  set**, exactly as in the Ubuntu port's `erhai-switch` triplet.

The recovery is patched so the boot set kept in Skyward's store is
`boot + init_boot + vendor_boot` per system. `dtbo` remains the installed stock
image: the Ubuntu mainline DTB's `__symbols__` sink was checked to resolve all
205 fixups of the provided LineageOS 24 `dtbo.img`, and the Ubuntu port's own
`erhai-switch` also leaves `dtbo` untouched.

The kernel, boot image, vendor_boot image, DTB and dtbo are **not rebuilt**:

| Piece | Source | Identity |
|---|---|---|
| Kernel | `ubuntu-pad2pro-v1.0.2-setup-boot (1).img` / Ubuntu rootfs `boot.img` | SHA-256 `ff04c30d0612921b7e588c7cfcd9ab80f10223b52780b5b43ff06ea19ae018f8`; 66,433,536 bytes |
| `boot.img` | Ubuntu signed triplet, untouched | SHA-256 `784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1`; v4, kernel-only, AVB footer |
| `vendor_boot.img` | Ubuntu signed triplet, untouched | SHA-256 `76898966f15294106a01eb00aaa3ad4aafef2a5910fac6a42b6fc27a2e836931`; mainline DTB SHA-256 `589c53702c3e15bef08a018f46ac177aa5f84331dab1a917c2d285a52f7c4668`; carries 94 early firmware files |
| `dtbo` | LineageOS 24 payload, untouched | SHA-256 `23c5b7868cb1151e5281698f52af567f6a74c4d2807be6e85a990ba69cab0bb8` |
| `init_boot.img` | Built here | custom Skyward/Debian first ramdisk (see below) |

### How Debian boots

Skyward writes the Debian set into the active slot and reboots:

1. ABL loads the **Ubuntu kernel** from `boot`, the **Ubuntu `vendor_boot`
   ramdisk** (early firmware) followed by the **custom `init_boot` ramdisk**,
   the mainline DTB and the stock `dtbo`.
2. The kernel executes `/init` from the custom init_boot ramdisk (generic
   ramdisk comes after vendor ramdisk, so it wins).
3. The initramfs loads `dm-mod.ko` (the kernel builds device-mapper as a
   module), runs Skyward's `/skyward/map` program, which maps the Debian ext4
   image stored in the userdata area as `/dev/skyward-root`.
4. It mounts the ext4 root, moves `/dev`, `/proc`, `/sys` into it and
   `switch_root`s to `/sbin/init` (systemd).
5. `/usr/sbin/resize2fs` (via `erhai-growroot.service`) grows the ext4
   filesystem to the Skyward area size on first boot.

`init_boot.img` is 3.6 MiB; Skyward appends its `map` program and system record
(4,419,584 bytes total / ~4.2 MiB, inside the 8 MiB partition). The initramfs also carries BusyBox,
a dynamic e2fsck for maintenance, and the exact kernel module `dm-mod.ko`.

The original `boot.img` command line (`rdinit=/init ... erhai.root=PARTLABEL=linux_rootfs`)
is left untouched. Its `erhai.root=...` is ignored by this init; the kernel bytes
and the image hash therefore remain exactly those of the Ubuntu release.

### How the Android return works

Skyward's own recovery cannot be assumed to start under the mainline kernel (the
LOS24 port is an Android recovery running against the installed Android kernel).
So the primary Debian→Android path is a direct restore, not a recovery round-trip:

* `sudo skyward-to-android` writes the saved Android `boot`, `init_boot`,
  `vendor_boot` and `dtbo` images into the active-slot partitions, reads them
  back and verifies SHA-256, clears Skyward's "other system occupies the slot"
  state in `/metadata/skyward/systems.toml` (keeping `[system]`, `[saved]`,
  `[store]`, including the new `vendor_boot` keys), and reboots.
* `skyward-to-android-via-recovery` is the native Skyward BCB route
  (`boot-recovery` + `--switch_system=installed` in `misc`); it is provided for
  completeness and only works where Skyward recovery can run under the current
  kernel.
* Android→Debian is best done in **Skyward → Dual boot → Debian 13**, which now
  rotates all three partitions. `skyward-request-debian` is a CLI/BCB alternative
  for an Android root shell; it writes `boot-recovery` +
  `--switch_system=debian` to `misc` and reboots into Skyward.

The Android restore set shipped in the rootfs is the **stock LineageOS 24**
`boot/init_boot/vendor_boot/dtbo` from the provided payload (hashes in
`/usr/share/erhai-dualboot/android/SHA256SUMS`). If your Android boot image was
modified in a way you want to preserve (for example a patched KernelSU boot
image), capture it while Android is running with the Android-side helper
`skyward-backup-android` (it copies the active slot's four partitions and writes
`SHA256SUMS` to `/sdcard/Download/skyward-android-backup`), copy that directory to
a location Debian can read (a USB drive or an ext4 partition), and run
`skyward-to-android --from DIR`. You can also replace
`/usr/share/erhai-dualboot/android` with those files. With the bundled stock set,
Android boots normally; KernelSU may need to be reinstalled.

---

## 3. Installation

### 3.1 Requirements

* OnePlus Pad 2 Pro (OPD2413 / `erhai`), unlocked bootloader.
* The **LineageOS 24 vendor/boot stack** currently installed (the system the
  provided Skyward port targets): `boot`, `init_boot`, `vendor_boot`, `dtbo`,
  `vbmeta`, LineageOS/ColorOS vendor partitions, RestlessOS or another Android
  17 GSI on `/system`. Slot A is the usable slot.
* Working KernelSU root on Android for the initial package transfer (optional
  if you push from Skyward's own ADB, which is root).
* A backup of anything important. Installing and switching rewrites boot
  partitions and **Skyward's old second-system state layout is not
  backward-compatible**: if an older Skyward second system is installed, remove
  it in Skyward first.
* Do **not** flash the previous `skyward_erhai_los24.img` after this pack. It
  does not know about `vendor_boot` in the boot set. Reflash
  `skyward_erhai_los24_vendor.img` if you ever replace recovery, and disable
  Skyward's online self-update (or reflash this image after updating), since an
  upstream Hinser build would revert the vendor_boot support.
* Remove or disable the old `erhai dual boot switch` KernelSU module from the
  Ubuntu port if it is still installed; it manages a different A/B triplet store
  and is not used here.

### 3.2 Flash the Skyward recovery and install Debian

From Android (or fastboot) with the tablet in fastboot mode:

```sh
fastboot flash recovery release/skyward_erhai_los24_vendor.img
fastboot reboot recovery
```

In Skyward:

1. Ensure `adb`/internal storage works and copy
   `release/debian13-skyward-erhai.zip` to the tablet (`adb push ... /sdcard/Download/`).
2. **Install** → choose `debian13-skyward-erhai.zip` → wait for it to parse.
3. Choose the root area size. The image is 8,000,000,000 bytes; the first
   offered size is **8 GB** (the image alone). **16 GB or larger is recommended**
   so the ext4 filesystem can grow on first boot.
4. Wait for the write + read-back. **Do not interrupt power.**
5. **Dual boot** → **Debian 13** → Skyward saves Android's full boot set
   (`boot` + `init_boot` + `vendor_boot`) and writes Debian's set.

On first boot, Debian starts systemd and GDM on the internal panel. Log in as:

* user `erhai`, password `erhai` (uid 1000, groups sudo/audio/video/render/input/bluetooth/netdev/dialout)
* root, password `erhai` (for console/recovery)

Serial console: `ttyMSM0` / `ttyS0` gettys are enabled; QEMU also gets
`ttyAMA0` (inert on hardware). The hostname is `erhai-debian`.

### 3.3 Return to Android

From a Debian terminal:

```sh
sudo skyward-to-android --dry-run     # show what would be written
sudo skyward-to-android              # write, verify, clear Skyward state, reboot
```

Useful options: `--from DIR` (image directory with `boot.img`, `init_boot.img`,
`vendor_boot.img`, optional `dtbo.img` and `SHA256SUMS`), `--no-reboot`,
`--no-state`, `--force` (default; zero-pad shorter images), `--no-force` (exact sizes), `--slot a|b`.
`skyward-status` is read-only and shows active slot, boot markers, Skyward state
and backup availability. `skyward-to-android-via-recovery` writes the native
BCB; try it only if Skyward recovery is known to start in your current state.

To go back to Debian from Android: open **Skyward → Dual boot → Debian 13**, or
from a root shell:

```sh
adb push release/erhai-dualboot-scripts/skyward-request-debian /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/skyward-request-debian --no-reboot'
adb shell su -c 'sh /data/local/tmp/skyward-request-debian'   # reboots to recovery
```

### 3.4 If Debian does not boot / recovery does not start

The safest recovery is fastboot. Boot the tablet to fastboot (power + volume
down, or `adb reboot bootloader` while Android still works) and write the
Android set from `release/erhai-dualboot-scripts/android-backup/`:

```sh
# The device runs slot A. Check first: fastboot getvar current-slot
fastboot flash boot_a        release/erhai-dualboot-scripts/android-backup/boot.img
fastboot flash init_boot_a   release/erhai-dualboot-scripts/android-backup/init_boot.img
fastboot flash vendor_boot_a release/erhai-dualboot-scripts/android-backup/vendor_boot.img
fastboot flash dtbo_a        release/erhai-dualboot-scripts/android-backup/dtbo.img
fastboot reboot
```

If you need to reinstall Skyward or restore the LOS recovery, flash the respective
`recovery` image in fastboot. After a fastboot restore, Skyward's metadata may
still say Debian occupies the slot; either run `skyward-to-android` before
rebooting (when it still runs) or ignore the stale warning and use **Dual boot**
to restore Android once, or reinstall Debian. The images written by fastboot are
the stock LOS24 set; if your current Android boot was customised, use your own
images.

### 3.5 If `/skyward/map is missing; cannot map the Debian root`

That message means the **raw** `init_boot.img` from the zip was fastboot-flashed
in place of Skyward's wrapped one. `boot.img` is unchanged by Skyward and is
harmless; only `init_boot` carries the appended `skyward/map` + per-install
`skyward/system.toml`.

1. Boot **Skyward recovery**. On **Dual boot** the rewritten-boot warning
   appears. Choose the **main system (Android)** and slide to confirm; Skyward
   restores the saved Android boot set. Do not install/remove while the warning
   is shown.
2. Choose **Debian 13** and slide to switch; Skyward writes the Debian boot set
   again, including the wrapped init_boot.
3. Reboot into Debian. Do not fastboot the raw `init_boot.img` again.

If Skyward recovery will not start, fastboot the stock Android backup set
(`erhai-dualboot-scripts/android-backup/`) to `boot_a`/`init_boot_a`/
`vendor_boot_a`/`dtbo_a`, boot Android, then do steps 1–2 (or reinstall the
fixed zip). If the state is lost (`Unrecorded`), fastboot Android and reinstall.

If Skyward cannot switch but the Debian root area is intact, read
`/metadata/skyward/systems.toml` and rebuild the wrapped image on the host:

```sh
./release/tools/wrap_init_boot release/init_boot.img release/tools/system-init systems.toml init_boot-wrapped.img
fastboot flash init_boot_a init_boot-wrapped.img
fastboot reboot
```

Full details, dump commands and what Skyward modifies:
[release/evidence/RECOVERY-map-missing.md](release/evidence/RECOVERY-map-missing.md) and
[release/tools/README.md](release/tools/README.md).

### 3.6 Custom Android kernel / preserving the Android boot set

`skyward-to-android` no longer assumes the bundled stock LineageOS 24 images.
Its default resolution order is:

1. **`--from DIR`** — use that directory as-is (must contain `boot.img`,
   `init_boot.img`, `vendor_boot.img`; `dtbo.img` optional; `SHA256SUMS` is
   checked if present).
2. **`--from-store`** — extract the Android boot set Skyward saved in its
   userdata store (`[saved]` in `/metadata/skyward/systems.toml`), verify it
   against the saved SHA-256, then restore that.
3. **`/usr/share/erhai-dualboot/android-custom/`** — an **overlay folder**. Put
   your custom `boot.img` (and optionally `init_boot.img`, `vendor_boot.img`,
   `dtbo.img`) there; missing images come from the bundled stock set. A custom
   `boot.img` alone is enough for a custom kernel if the rest stays stock.
   `skyward-to-android` logs `custom Android set: using boot ...` when it uses
   this folder. If the folder has its own `SHA256SUMS`, listed custom files
   are verified; the script writes a fresh manifest for the merged set.
4. **Skyward's saved store automatically** — if state has `[saved]` and
   `[store]`, the script tries the saved Android boot set first and falls back
   to the bundled set on error. `--no-store` disables this attempt.
5. **Bundled stock set** — `/usr/share/erhai-dualboot/android/`.

**Why your custom kernel disappeared:** a direct restore used the bundled
stock `boot.img` (the set shipped in the zip), overwriting the custom kernel.
Skyward's own UI saves the installed Android boot set when switching to
Debian; if you return with the script instead, the saved set is now used
automatically (or via `--from-store`). If you installed the custom kernel
after that saved set was last written, or the state was lost, use the custom
folder.

**Recommended ways to carry a custom kernel:**

* **Capture the real set in Android** (works for any custom kernel/modules):
  boot Android with the custom kernel, run as root:
  `skyward-backup-android` (writes all four images + `SHA256SUMS` to
  `/sdcard/Download/skyward-android-backup`), copy that directory to Debian
  (`/usr/share/erhai-dualboot/android-custom/` or pass it with `--from DIR`).
* **Switch to Debian through Skyward's UI** after installing the custom kernel:
  Skyward saves the custom boot set; the script's auto store fetch restores it.
* **Only have a custom `boot.img`?** Put it at
  `/usr/share/erhai-dualboot/android-custom/boot.img`; the rest comes from the
  bundled set. Ensure the kernel is compatible with the stock
  `init_boot`/`vendor_boot`; put custom `vendor_boot.img`/`init_boot.img` in
  the same folder if your kernel needs them.

Notes:

* **Shorter images are zero-padded by default** (`--force` is the default as
  of the 2026-12-24 update); use `--no-force` to require exact partition sizes
  (the old behaviour). Images from `skyward-backup-android` are already whole
  partitions. A `boot.img` extracted from a kernel zip may be smaller (custom
  kernels are often **64 MiB = 67,108,864 bytes** while the erhai `boot`
  partition is **96 MiB = 100,663,296 bytes**); it is padded to the partition
  automatically. `sudo skyward-to-android --dry-run` shows
  `[zero-padded to 100663296 bytes]`; `--no-force` refuses instead. The state
  hash advisory may warn that Skyward's saved hash differs — that is expected
  for a padded custom image. A too-large image is always refused; `--force`
  never overrides a SHA mismatch. For no padding, capture the active partition
  with `skyward-backup-android` or use `--from-store` if Skyward saved the
  custom set.
* Skyward's store does **not** contain `dtbo` (and does not manage
  `vendor_dlkm`); a store or partial-folder restore leaves the installed
  `dtbo` untouched.
* **Debian cannot read Android's live `/sdcard`/`/data` while Debian is
  running**: Android is not running and userdata is FBE-encrypted. The only
  automatic source is Skyward's unencrypted saved store; otherwise use the
  manual folder/`--from`.
* A stale custom folder always wins over the store; clear it when you change
  the kernel. `--from-store` bypasses the custom folder; `--no-store` skips
  the store attempt.

### 3.7 GPU diagnostics (send logs for analysis)

Run on Debian as root:

```sh
sudo erhai-gpu-diag                    # writes /home/erhai/erhai-gpu-diag.txt
# on an older rootfs, copy release/erhai-dualboot-scripts/erhai-gpu-diag and:
sudo sh ./erhai-gpu-diag /home/erhai/erhai-gpu-diag.txt
```

The collector writes one text file with: `uname`, `/proc/cmdline`, DTB
model/compatible, `/dev/dri` and `/sys/class/drm`, `msm`/`gpucc-eliza`/
`dispcc-eliza` driver binding, `lsmod`, `/etc/modules-load.d/erhai-gpu.conf`,
`/proc/config.gz` (DRM/MSM/firmware options), filtered + full `dmesg`,
`journalctl -b -k`, `/sys/kernel/debug/devices_deferred`, debugfs DRM/clk/
genpd summaries, GPU firmware files/hashes, GDM/udev/erhai service logs,
user-session journal, Mesa/Freedreno files, `vainfo`, GStreamer VA plugins,
`glxinfo`/`eglinfo`/`vulkaninfo` when a user session exists, and packages.

Also run these **in a desktop terminal as `erhai`** (they need the user
session; the root collector's copies may fail without `XDG_RUNTIME_DIR`):

```sh
glxinfo -B > ~/gpu-glx.txt 2>&1
eglinfo > ~/gpu-egl.txt 2>&1
journalctl --user -b > ~/gpu-user-journal.txt 2>&1
```

If `/dev/dri` is missing, also collect a second sample after manually loading
the clock modules:

```sh
sudo modprobe gpucc-eliza
sudo modprobe dispcc-eliza
sudo erhai-gpu-diag /home/erhai/erhai-gpu-diag-after-modprobe.txt
```

Send `erhai-gpu-diag*.txt` (plus the user `gpu-*.txt` if present). The script
does not modify the system except mounting debugfs read/write (for deferred
device and clock summaries). It is also in `release/erhai-dualboot-scripts/`.

### 3.8 GPU finding from the first log and A830 Mesa fix

`gpudebugging.txt` showed the kernel GPU stack is **fully up**: `msm_dpu`
1.13.0, `3d00000.gpu` bound to `adreno`, `3d6c000.gmu` bound to `adreno_gmu`,
`/dev/dri/card0` + `renderD128`, `gpucc_eliza`/`dispcc_eliza` loaded, and
`gen80000_sqe/gmu/aqe` firmware loaded with no GPU probe errors. The failure
is user-space Mesa: **26.1.6 lacks the Adreno 830 speedbin wildcard chip ID**
`0xffff44050001` (Mesa main added it in 26.3.0). The kernel reports
`0xE844050001`; Mesa 26.1.6's entries `0xffff44050000`/`0x44050001` do not
match, so GL/EGL fall back to `llvmpipe`/`kms_swrast` and Turnip returns
`VK_ERROR_INCOMPATIBLE_DRIVER`.

The rebuilt rootfs **pre-applies** this 8-byte patch in `libvulkan_freedreno.so`
and `libgallium-26.1.6-1~bpo13+1.so`, so a fresh install has working GL/Vulkan
without an extra step (originals are kept in `/var/lib/erhai/mesa-a830-backup/`;
on-device confirmation of the patch was obtained with `glxinfo -B` showing
Adreno 830). For an older rootfs, copy `release/erhai-dualboot-scripts/
erhai-mesa-a830-fix` and run:

```sh
sudo erhai-mesa-a830-fix --check   # already patched in the new rootfs
sudo erhai-mesa-a830-fix           # only if NEEDS PATCH
sudo reboot
glxinfo -B                         # expect Adreno (TM) 830, not llvmpipe
eglinfo | grep -i 'driver name'    # expect msm/freedreno
vulkaninfo --summary               # expect Adreno 830
sudo erhai-mesa-a830-fix --revert  # restore originals if needed
```

It patches only the single 8-byte A830 ID in `libvulkan_freedreno.so` and
`libgallium-26.1.6-1~bpo13+1.so`, backs up originals under
`/var/lib/erhai/mesa-a830-backup/`, and refuses unexpected layouts. Full
analysis and hashes: [`release/evidence/GPU-ANALYSIS-A830.md`](release/evidence/GPU-ANALYSIS-A830.md).
If `glxinfo -B` still says llvmpipe, send the new output; the next step is a
Mesa 26.3 stack (Debian sid/forky 26.3.3 needs newer libc/libdrm/LLVM).

### 3.9 Bluetooth: Python 3.13 HCI bind format, fixed

The kernel Bluetooth stack and WCN7860 firmware are working (`hci0: setting up
wcn7860`, `qca/gngbtfw20.mbn` + `gngbtnv20.bin`, `QCA setup on UART is
completed`; `BT_QCA`/`BT_HCIUART` built-in; rfkill unblocked). **Do not dump the
Ubuntu BT driver** — there is no missing module/firmware.

The real failure is in `erhai-bt-address`, the helper that gives hci0 its
per-unit address before `bluetooth.service`:

```
erhai-bt-address: the Bluetooth management interface is unreachable: bind(): wrong format
```

`erhai-bt-address` binds the HCI management **control channel** with
`socket.bind((0xffff, 3))`. Ubuntu 26.04 ships Python **3.14**, which accepts
the `(hci_dev, hci_channel)` tuple; Debian 13 ships Python **3.13**, where
`BTPROTO_HCI` bind accepts only `(hci_dev,)` (the raw channel) and rejects the
two-element tuple with `bind(): wrong format` (errno `None`). That is why the
service failed even though the address file was valid
(`AA:BB:CC:DD:EE:FF`, derived from the UFS serial), rfkill was unblocked,
BlueZ 5.82 was active and hci0 existed.

**Fix:** the helper still tries the normal tuple bind (Ubuntu 3.14 keeps
working), catches only the 3.13 "wrong format" error, and falls back to
`libc.bind()` with `struct sockaddr_hci` (`AF_BLUETOOTH`, `HCI_DEV_NONE`,
`HCI_CHANNEL_CONTROL`). `build/verify/test-bt-address-bind.sh` confirms both
rootfs Pythons (3.13.5 and 3.14.4) can bind and talk to mgmt.

The rebuilt rootfs has the fixed `/usr/sbin/erhai-bt-address` and
`erhai-bt-diag`. For the currently installed Debian, copy the hotfix
`release/erhai-dualboot-scripts/erhai-bt-address` to `/usr/sbin` and restart:

```sh
sudo install -m 0755 erhai-bt-address /usr/sbin/erhai-bt-address
sudo systemctl start erhai-bt-address.service
sudo erhai-bt-address --show           # expect: hci0 answers to AA:BB:CC:DD:EE:FF
sudo systemctl restart bluetooth
bluetoothctl list                      # expect hci0 / AA:BB:CC:DD:EE:FF
bluetoothctl show
```

Or reboot; the enabled service runs before BlueZ and applies the stored
address. Do **not** run `--generate --force`: the stored address is valid and
the generator is correctly skipped because the file exists. If a new error
appears, run `sudo erhai-bt-diag` (`/home/erhai/erhai-bt-diag.txt`) and send it.
Full notes: [`release/evidence/BT-DIAG.md`](release/evidence/BT-DIAG.md).

### 3.10 First compatibility run: what the logs showed and what was fixed

The first `erhai-hw-diag` run (`erhjaidiag_1/`, 2026-12-24) found that the
kernel/GPU/Bluetooth/display/battery/video/camera stacks were mostly at parity
or better than the first probe suggested; several "failures" were collector
bugs and were fixed:

- **GPU false FAIL**: `glxinfo -B` showed `Adreno (TM) 830`,
  `Accelerated: yes`; Vulkan had GPU0 Adreno/Turnip and GPU1 llvmpipe
  fallback. The probe treated the GPU1 fallback as software rendering; it now
  judges the renderer and GPU0 only. **GPU is OK.**
- **Display false missing**: sysfs `connected
` was compared without
  stripping; DSI is connected 3392x2400 at 120 Hz with backlight. Fixed.
- **Bluetooth false PARTIAL**: the probe only read
  `/sys/class/bluetooth/hci0/address` (absent); it now parses
  `bluetoothctl` (`Controller AA:BB:CC:DD:EE:FF`, Powered yes) and
  `erhai-bt-address --show`. **Bluetooth is OK** (a BT mouse was already
  connected).
- **Battery false FAIL**: `qcom-battmgr-bat` type is `Battery
`; fixed.
- **Boot false missing**: Debian has no `/dev/block/by-name`; root is
  `/dev/skyward-root`; by-name is not a gap. Fixed.
- **Pogo false PARTIAL**: the only keyboard was a USB `HOLDCHIP` keyboard, not
  the pogo cover. Without pogo/touchpad devices the probe now reports
  `unknown` (attach the cover and rerun), not a gap.
- **Video/camera**: after the Mesa A830 fix, `vah264dec`, `vah265dec`,
  `vavp9dec` all register; `vainfo` has H.264/HEVC/VP9 VLD + encode;
  `gnome-snapshot`, 22 `/dev/video*` nodes and libcamera 0.7/0.8 are present.
  Camera remains a manual preview test (dmesg has `csiphy 4 init fail`).
- **Matrix missing**: the analyzer failed because only the two scripts were
  copied, not `compat/matrix.json`; install the matrix too (or use the new
  rootfs). `--facts` now also looks for `matrix.json` next to `facts.json`.

The real gap is **SSC sensors**: `erhai-sensors-import-persist.service` and
`erhai-sensors-gate.service` failed, `iio-sensor-proxy` was inactive, and only
the `spmi-adc5-gen3` IIO device existed, so auto-rotate / auto-brightness /
compass / gyro failed. The import path was hardened:

- `erhai-import-sensors-from-persist` tries
  `/dev/disk/by-partlabel/persist` and `/dev/block/by-name/persist`, mounts
  ext4/f2fs read-only, accepts `sensors/`, `mnt/vendor/persist/sensors/` and
  `persist/sensors/`, calls `erhai-sensors-import-registry --force` (handles
  the case where the sensor domain already attached), and logs to
  `/run/erhai-sensors-persist.log` (also in the unit journal).
- `erhai-sensors-import-registry` follows registry/socinfo symlinks that stay
  inside the persist source, accepts the alternate one-level registry layout,
  and skips bad/non-text socinfo attributes instead of failing the whole
  import (the registry is the part the sensor domain needs).
- The import unit now orders after the persist device; the collector gathers
  the sensor unit journals, `/run/erhai-sensors-persist.log`, `persist`
  registry state and `/dev/disk/by-partlabel` for the next run.

On the current install, install the fixed helper/tool and run it once, then
reboot:

```sh
sudo install -m 0755 erhai-import-sensors-from-persist /usr/local/sbin/
sudo install -m 0755 erhai-sensors-import-registry /usr/sbin/
sudo /usr/local/sbin/erhai-import-sensors-from-persist
# expect: "import completed; registry takes effect at the next boot"
sudo reboot
```

After reboot check `systemctl status erhai-sensors-rpcd erhai-sensors-gate
iio-sensor-proxy`, `/usr/lib/erhai/sensors/bin/ssccli --sensor=accelerometer
--timeout=5`, and `monitor-sensor`. If the import fails, send
`/run/erhai-sensors-persist.log` and
`journalctl -b -u erhai-sensors-import-persist.service -u erhai-sensors-gate.service`.

Still open / separate: `erhai-physical-platform.service` fails because the
early-initramfs VM-identity correction from the Ubuntu port is not in the
Debian initramfs yet (not part of the 40-row table; systemd still believes the
device is a VM). `power-key` lock vs suspend and the GNOME 50 brightness
curve/persistence remain Ubuntu GNOME 50-only approximations. Waydroid is
optional; snapd/GunyahVM/Resources/erhai APT are Ubuntu-only.

### 3.11 Compatibility diagnostics: 40-feature Debian vs Ubuntu parity scan

To find the remaining differences from the Ubuntu port's hardware support
table (and to keep Ubuntu-only features out of scope), two scripts are
installed in the new rootfs and shipped in `release/erhai-dualboot-scripts/`:

- **`erhai-hw-diag`** (root): read-only collector for 40 table features across
  platform/display/input, wireless/USB, audio/video/sensors and power/time/apps.
  It records kernel/firmware/user-space evidence, `/dev`/sysfs/input/IIO/DRM/
  audio/camera/BlueZ/NetworkManager/UPower/tuned state, invokes the existing
  `erhai-gpu-diag`/`erhai-bt-diag`, and writes `/home/erhai/erhai-hw-diag/`
  (`facts.json`, `raw.log`, `report.md`, `report.json`) plus
  `/home/erhai/erhai-hw-diag.tar.gz`. It never suspends, reboots, changes
  rfkill/charging/brightness or reloads firmware.
- **`erhai-compat-report`**: compares `facts.json` with
  `/usr/share/erhai-dualboot/compat/matrix.json` and classifies every feature:
  `FAIL`/`PARTIAL` (generic gaps to patch), `EXPECTED-PARTIAL` (Ubuntu also
  limited), `MANUAL` (physical test needed), `OK` (auto evidence), `UBUNTU-ONLY`,
  `EXPECTED-LIMIT` (Ubuntu also unsupported) and `OPTIONAL` (Waydroid).
  `--fail-on-incompatible` returns 2 if a generic `FAIL` remains.

```sh
sudo erhai-hw-diag
# then send /home/erhai/erhai-hw-diag.tar.gz
# faster scan:
sudo erhai-hw-diag --quick
```

The report has a generic-gap section (with `missing` and patch hints), a manual
checklist, auto-OK, Ubuntu-only/excluded, expected limits, full table and
next-step commands. The matrix encodes the Ubuntu table's ✅/🟡/❌ and marks
**Ubuntu-only**: signed erhai APT source (`system-update`), snapd/Snap apps,
GunyahVM, Resources; expected limits: USB-C analog audio and proximity;
optional: Waydroid.

Static Ubuntu-vs-Debian analysis (no device needed) is in
[`release/evidence/ubuntu-vs-debian-gap.md`](release/evidence/ubuntu-vs-debian-gap.md)
and [`ubuntu-debian-package-diff.txt`](release/evidence/ubuntu-debian-package-diff.txt).
Headline from that study: kernel/DTB/boot images/1560 modules/all erhai firmware
are at parity; 369/404 erhai payload paths are hand-ported; the real gaps are
userspace — **Mesa A830 ID (now pre-applied)**, camera IPA (Snapshot portal
needs libcamera 0.7 IPA; `erhai-focus-camera` is the fallback), GStreamer VA
decode (`vah264dec`/`vah265dec` missing), GNOME 48 vs 50 patches (auto-brightness
curve, brightness persistence, power-key lock, external touch mapping, tablet
OSK), and optional Waydroid. Run `erhai-hw-diag` on the tablet to confirm the
actual state and produce the patch list.

Tooling tests: `test-erhai-compat-report.sh` (39 checks: synthetic 40-feature
facts, all verdict classes, exact counts, `--fail-on-incompatible`, errors, CLI,
quick host collection). Full notes:
[`release/evidence/COMPAT-DIAG.md`](release/evidence/COMPAT-DIAG.md).

---

## 4. Debian 13 rootfs and driver port

The rootfs is **Debian 13 (trixie) arm64**, built with `mmdebstrap`, not Ubuntu:

* GNOME 48 desktop (`gnome-core`, GDM, Firefox ESR, NetworkManager, PipeWire
  1.6.9 / WirePlumber 0.5.12 / libcamera 0.7+0.8 from `trixie-backports`,
  tuned/tuned-ppd, systemd-zram-generator, iio-sensor-proxy, chrony NTS,
  camera, audio, printing, etc.).
* Mesa **26.1.6** from `trixie-backports` (Adreno 830 / Freedreno A8xx support);
  the Ubuntu port's Mesa 26.2.6 is linked against glibc 2.43 and cannot be used
  on Debian 13 (glibc 2.41).
* Exact Ubuntu kernel module tree `/usr/lib/modules/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31`
  (1,560 modules, byte-identical) and the full erhai firmware tree (763 MiB,
  4,131 files + 2,527 links).
* Ported userspace driver implementations from `yzddmr6/onepluspad-2pro-mainline`:
  * sensors (`erhai-sensors`: hexagonrpcd, libssc, ssccli, private
    iio-sensor-proxy, umsens/gate units, configs);
  * audio (AudioReach topology `OnePlus-Pad-2-Pro-tplg.bin`, UCM2, speaker
    policy/rotation, PipeWire/WirePlumber fragments);
  * device support (BT/WiFi identity, cover/pen/chassis, physical-platform,
    charging/power modes via TuneD, udev/hwdb/libinput quirks, GDM dconf,
    camera IPA/`erhai-focus-camera`, torch and charging GNOME extensions);
  * video defaults (GStreamer VA-API env, Firefox ESR prefs, Iris VA driver with
    libva 2.22 compatibility alias).
* First-boot helpers: `erhai-growroot.service`, `erhai-sensors-import-persist.service`
  (imports the per-unit sensor registry from Android `persist` read-only), and a
  "Switch to Android" desktop entry.

Full component-by-component details, compatibility decisions and on-device
checks are in [BUILD_REPORT.md](BUILD_REPORT.md) and the workspace file
`build/overlay-report.md`.

### Known Debian-13 deviations from the Ubuntu port

* GNOME 50-only pieces are not used: `osk-tablet` extension, GNOME 50 power
  button `lock` action, GSD ambient-brightness curve, Ubuntu session mode and
  Ubuntu-specific GNOME patches. `erhai-torch` was patched for GNOME 48;
  `charge-indicator` metadata was extended to 48.
* WirePlumber 0.5.13's `alsa.card_name` rule is adapted to node-name matching for
  0.5.12.
* Camera: GStreamer `libcamerasrc` 0.8 + IPA 0.8 is the supported path
  (`erhai-focus-camera`); PipeWire's libcamera 0.7.1 has no matching 0.7 IPA in
  Debian, so the GNOME camera portal may not work. Documented gap.
* Iris VA-API driver is included and statically verified; hardware decode is
  untested here. Mesa 26.1.6 is slightly older than the Ubuntu port's 26.2.6.
* Sensors need a one-time per-unit registry import; the first-boot service
  tries it from the Android `persist` partition read-only. If the sensor domain
  attached before the import, reboot once.
* NPU runtime/demo, snapd/app-center, Ubuntu-specific settings patches are not
  ported; NPU firmware is present but inert.
* KernelSU/boot image: the bundled Android restore set is stock LOS24; custom
  boot images need `--from`.

---

## 5. Validation

All checks are offline or QEMU; no physical tablet was available in this build
session.

* **Boot artifacts** (`build/verify/verify_boot.py`): **52/52 checks passed** —
  kernel hash identical to the setup image, boot/vendor_boot hashes unchanged,
  DTB hash and all 205 LOS24 dtbo fixup symbols covered, custom init_boot
  contents, Skyward recovery binary and ramdisk integrity, rebuilt binary carries
  the LOS24 fstab/VINTF patches and the new vendor_boot strings.
* **Skyward package**: `build/verify/verify_package.py` **19/19** (zip entries,
  sizes, SHA-256 deep-read of all 8.2 GB uncompressed content, `system.toml`,
  manifest cross-check, rootfs == `build/rootfs.img`); `unzip -t` clean;
  Skyward's own `skyward_systems::package::read` (example `check_package`) reads
  the real zip: `id=debian boot=100663296 init_boot=true vendor_boot=100663296
  root=8000000000 least=8000000000`. `build/verify/package_verify.log`,
  `skyward-parser-check.log`.
* **Skyward changes** (`cargo test -p skyward-systems`): 27 tests, including
  save/restore/switch of a boot set with `vendor_boot`, and the wrapped
  init_boot; `skyward-install` + `skyward-config`: 136 tests passed.
* **Skyward wrapping** (`check_init_boot` example): real 3.6 MiB init_boot +
  system-init = 4,419,584-byte wrapped image (~4.2 MiB), fits 8 MiB; re-wrapping preserves the
  own ramdisk.
* **QEMU init tests** (Ubuntu erhai kernel):
  * vendor gzip ramdisk + generic LZ4 initramfs + appended Skyward map archive
    unpacked in order, our `/init` won, `dm-mod` initialised, root mounted and
    `switch_root` reached a test PID 1;
  * real Skyward `system-init map` + a GPT `userdata` disk with a Skyward area
    header mapped ext4 through device-mapper (`/dev/skyward-root`), proving the
    real map path (not a stub) works with `dm-mod`;
  * the assembled Debian rootfs image booted under QEMU `virt` with the unchanged
    Ubuntu kernel and our initramfs: systemd reached `multi-user.target` and the
    serial login prompt (`erhai-debian login:`) in ~38 s under TCG (snapshot
    drive; the image stayed byte-identical). `erhai-growroot` ran; two erhai
    services expectedly fail without the tablet's hardware
    (`erhai-physical-platform`, `erhai-bt-address`). See
    `build/qemu-debian.log` and `BUILD_REPORT.md` §6.5.
* **Switch scripts** (`build/scripts/tests/run-tests.sh`): **826 checks passed,
  0 failed** across 9 test files. They cover slot detection, writes/readback,
  SHA mismatches, dry-run, BCB layout, state patch (including preserving the new
  vendor_boot keys), idempotence, a full restore of the real 100 MiB/8 MiB/
  100 MiB/24 MiB images, the custom Android overlay (boot-only, fallback, bad
  SHA, `--from` precedence), and Skyward store extraction + `--from-store`
  with a synthetic userdata store, plus `test-erhai-compat-report.sh`
  (synthetic 40-feature matrix verdicts and quick host collector), and default
  `--force` zero-padding vs `--no-force` exact size. No real partition is
  touched. Log: `build/scripts/tests-run.log`. `verify/test-sensor-import.sh`
  adds 15 sensor-import checks.
* **Post-release fixes**: setuid/setgid bits restored (68/68 rootfs checks after
  adding them), `gpucc-eliza`/`dispcc-eliza` preload added, `getty@tty2` rescue
  console enabled; image rebuilt and package re-verified (19/19); QEMU boot
  re-run to login with the image unchanged. See
  `evidence/INCIDENT-setuid-gpu.md`. A later on-device report of
  `/skyward/map is missing` was traced to fastboot-flashing the raw package
  `init_boot.img` (Skyward appends `map` + a per-install Start record at
  install/switch). Recovery and dump procedure:
  `evidence/RECOVERY-map-missing.md`; host rewrap tool `tools/wrap_init_boot`
  tested to produce the same 4,419,584-byte wrapped image as Skyward's
  `check_init_boot` (`0fd7a2ab…2c252`).
* **Rootfs**: `build/verify/verify_rootfs.py` — **68/68 checks passed** on the
  assembled tree/image (Debian 13 identity, credentials, no Debian kernel,
  modules/firmware counts, overlay payload, scripts/backup, enabled units,
  ext4 label/UUID/block count, clean `e2fsck`, key files readable from the
  image). Base `verify-rootfs.sh`: 314 PASS / 0 FAIL after merge; overlay merged
  verification: 0 failures / 0 warnings / 10 checks; 6/6 ELF binaries resolve
  against the arm64 rootfs; `systemd-analyze verify` accepted all 14 erhai units;
  hwdb queried successfully; Iris VA init reached under libva 2.22. Full
  evidence in `build/rootfs-report.md`, `build/overlay-report.md` and
  `BUILD_REPORT.md`.

### Untested / risks

* **No hardware boot test**: display, touch, GPU, WiFi, Bluetooth, audio,
  sensors, charging, suspend and GDM on the actual erhai are not exercised here.
  The Ubuntu port's hardware evidence is the reference; Debian userspace
  differences (GNOME 48, Mesa 26.1.6, WirePlumber 0.5.12) are the main risks.
* **AVB / unlocked bootloader**: boot and vendor_boot are the original Ubuntu
  signed images; init_boot is rewritten by Skyward; recovery is the stock-based
  Skyward image. An unlocked bootloader is required. Unknown AVB keys and the
  modified init_boot are tolerated only while unlocked.
* **Skyward recovery under the mainline kernel** is not assumed; use
  `skyward-to-android` for the return trip. The BCB path is optional.
* **Skyward store layout is new**: old Skyward images/builds cannot read it.
  Disable Skyward auto-update or reflash `skyward_erhai_los24_vendor.img`.
* **Future dtbo updates** could reference new symbols absent from the mainline
  DTB; current LOS24 dtbo is fully covered.
* **Sensor registry** is per-unit and must come from this tablet's persist;
  the shipped first-boot importer handles the common case.
* **Android boot images**: bundled set is stock LOS24; custom boot/KernelSU
  images require `--from`.
* **No `linux_rootfs`/`linux_data` partitions are required**: this pack uses
  Skyward's root-in-userdata design. The provided `erhai-switch-v1.0.2.zip`
  (A/B triplet switcher) is not used; its role is superseded by Skyward + these
  scripts.

---

### Release verification quick check

```sh
cd release && sha256sum -c SHA256SUMS
```

All 77 checksummed files pass; the package's 8.2 GB of entries were
deep-hashed, `unzip -t` reports no errors, and the image is clean under
`e2fsck -fn`.

---

## 6. Rebuilding

Everything under `build/` is reproducible from the provided inputs and the
scripts there. The major steps:

1. `build/rootfs-work/build-rootfs.sh` — Debian 13 base (mmdebstrap; see
   `rootfs-work/README`/report for exact commands).
2. `build/overlay/install-overlay.sh --root build/debian-rootfs` — apply the
   erhai driver/device-support overlay (modules, firmware, sensor/audio/UI).
3. `build/build-rootfs-image.sh` — install switch scripts, Android backup set,
   first-boot helpers, and create `build/rootfs.img` (ext4, 8,000,000,000 bytes).
4. `build/pack/build-skyward-pack.sh build/rootfs.img` — build
   `build/pack/debian13-skyward-erhai.zip`.
5. `build/skyward-recovery/` — rebuilt Skyward binary/recovery image; see
   `skyward-vendor-boot.patch`.
6. `build/verify/verify_boot.py`, `build/scripts/tests/`, `build/verify/test-debian-qemu.sh`
   — verification.

See `BUILD_REPORT.md` for commands, exact hashes, QEMU invocations and the full
list of design decisions.

---

## 7. Provenance

* Ubuntu erhai port: <https://github.com/yzddmr6/onepluspad-2pro-mainline>
  (release v1.0.2 inputs: setup boot image, 3-part Ubuntu rootfs squashfs,
  `erhai-switch-v1.0.2.zip`, `lineage24forerhai_payload.bin`).
* Provided LOS24 Skyward port: `skywarderhai_los24/skyward_erhai_los24.img`
  (ported from AHin16/skyward `0.6.1_Hinser`, based on kirklin/skyward).
* Rebuilt against `AHin16/skyward` `0.6.1_Hinser` source plus the vendor_boot
  extension patch in `release/skyward-vendor-boot.patch`.
* Skyward design and dual-boot documentation:
  <https://github.com/kirklin/skyward> and
  <https://github.com/kirklin/skyward#how-dual-boot-works>.
* Debian packages: trixie + trixie-backports (Mesa 26.1.6, PipeWire 1.6.9,
  WirePlumber 0.5.12, libcamera 0.7.1/0.8.0).

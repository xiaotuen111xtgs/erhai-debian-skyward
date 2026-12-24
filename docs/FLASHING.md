# Flashing and installing

This describes the **v1.0.0 release** (2026-12-24). Read the whole page before
flashing; unlocking/flashing/partitioning can wipe data. Keep a backup of
Android and of important files.

## 1. Requirements and suggestions

- OnePlus Pad 2 Pro (`erhai` / OPD2413), unlocked bootloader.
- A **LineageOS 24 vendor/boot stack** as the installed Android system is ***suggested***. The
  Skyward recovery in this release is built for that stack. For ColorOS or other custom ROM users, use it carefully since no test was implemented beyond LineageOS 24.
- `adb`/`fastboot` on a host; KernelSU root on Android for copying files
  (optional if Skyward's own ADB is root).
- The release assets from the [Releases page](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases):
  - `debian13-skyward-erhai.zip.part-00` + `part-01`
  - `skyward_erhai_los24_vendor.img`
  - `android-backup.tar.zst` (stock LOS24 boot/init/vendor/dtbo restore set)
  - `init_boot.img` (**template only — never fastboot-flash it**)
  - `erhai-dualboot-scripts.tar.gz`, `erhai-tools.tar.gz`
  - `SHA256SUMS.assets` (verify the downloads)
- **Remove/disable the old Ubuntu-port `erhai dual boot switch` KernelSU module**
  if installed: it manages a different A/B triplet store and is not used here.
- **Do not flash the old `skyward_erhai_los24.img`** (pre-vendor_boot). Use the
  vendor_boot-aware recovery from this release; disable Skyward self-update or
  reflash if an upstream Hinser build replaces them.

## 2. Verify and reassemble the download

```sh
sha256sum -c SHA256SUMS.assets
cat debian13-skyward-erhai.zip.part-00 debian13-skyward-erhai.zip.part-01 > debian13-skyward-erhai.zip
sha256sum debian13-skyward-erhai.zip
# 95465d672706f04568a7963e88a71c0d01cfd655196a4fcc9710e0f85dacbb7b

zstd -dc android-backup.tar.zst | tar -xf -
sha256sum -c android-backup/SHA256SUMS
```

The 8 GB rootfs image is inside the zip; there is no separate rootfs download.

## 3. Back up Android and know your slot

Use the Android-side helper (root), or copy the four active-slot partitions (boot.img, init_boot.img, dtbo.img, and vendor_boot.img):

```sh
adb push erhai-dualboot-scripts/skyward-backup-android /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/skyward-backup-android'
# writes /sdcard/Download/skyward-android-backup/{boot,init_boot,vendor_boot,dtbo}.img + SHA256SUMS
```

The release's `android-backup.tar.zst` contains the **stock** LOS24 set; if you
installed a custom kernel, keep your own backup as well (see
[CUSTOM-ANDROID.md](CUSTOM-ANDROID.md)).

Check the active slot before any fastboot write:

```sh
adb reboot bootloader
fastboot getvar current-slot
# example: current-slot: b
```

Use the reported suffix in every fastboot command (`boot_a` or `boot_b`).
Our switch script detects the slot automatically and supports both.




## 4. Flash the Skyward recovery and install Debian

```sh
fastboot flash recovery skyward_erhai_los24_vendor.img
fastboot reboot recovery
```

In Skyward:

1. Copy `debian13-skyward-erhai.zip` to the tablet:
   `adb push debian13-skyward-erhai.zip /sdcard/Download/`.
2. **Install** → select the zip → wait for parsing.
3. Choose the root area size. The image is 8,000,000,000 bytes; **16 GB or
   larger is recommended** so `erhai-growroot` can grow the ext4 filesystem.
4. Wait for write + read-back; do not interrupt power.
5. **Dual boot → Debian 13**. Skyward saves Android's full boot set
   (`boot` + `init_boot` + `vendor_boot`) and writes Debian's set.

First boot: Debian starts systemd + GDM. Login:

- user `erhai`, password `erhai`
- root, password `erhai` (console/recovery)
- hostname `erhai-debian`; serial gettys on `ttyMSM0`/`ttyS0` are enabled.

## 5. First-boot sensor import (one time)

The SSC sensor registry is per-unit data from Android persist. The first boot
attempts to import it; if the sensors are not up:

```sh
sudo install -m 0755 erhai-import-sensors-from-persist /usr/local/sbin/
sudo install -m 0755 erhai-sensors-import-registry /usr/sbin/
sudo install -m 0644 erhai-sensors-import-persist.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo /usr/local/sbin/erhai-import-sensors-from-persist
# expect: "import completed; registry takes effect at the next boot"
sudo reboot
```

Check after reboot:

```sh
systemctl status erhai-sensors-rpcd erhai-sensors-gate iio-sensor-proxy
/usr/lib/erhai/sensors/bin/ssccli --sensor=accelerometer --timeout=5
monitor-sensor
```

If the import fails, send `/run/erhai-sensors-persist.log` and
`journalctl -b -u erhai-sensors-import-persist.service -u erhai-sensors-gate.service`.

## 6. Return to Android
Import your boot.img, init_boot.img, dtbo.img, vendor_boot.img to /usr/share/erhai-dualboot/android-custom in Debian so that you can reboot back to your Android.
```sh
sudo skyward-to-android --dry-run     # plan only, writes nothing
sudo skyward-to-android               # write + verify + clear Skyward state + reboot
```

- **`--force` is the default**: shorter images (e.g. a 64 MiB custom `boot.img`
  on the 96 MiB `boot` partition) are zero-padded automatically. A too-large
  image or a SHA mismatch is always refused.
- **`--no-force`** requires exact partition sizes.
- `--from DIR`, `--from-store`, `--no-store`, `--no-reboot`, `--no-state`,
  `--slot _a|_b`, `--clear-bcb` are documented in
  `erhai-dualboot-scripts/README.md` and `--help`.
- The state hash advisory can warn that Skyward's saved hash differs after
  padding; that is expected for a padded image.

To go back to Debian from Android: **Skyward → Dual boot → Debian 13**, or from
a root shell use `skyward-request-debian`:

```sh
adb push erhai-dualboot-scripts/skyward-request-debian /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/skyward-request-debian'
```

## 7. If something goes wrong

See [RECOVERY.md](RECOVERY.md). The fastest route is fastboot restore of the
active slot from your own backup or the stock `android-backup/` set. Never
fastboot raw `init_boot.img` — it is only a template; Skyward wraps it on
install/switch.

## 8. Recommended post-install verification

```sh
sudo erhai-hw-diag                    # full, ~1-2 min; needs matrix installed
erhai-compat-report --facts /home/erhai/erhai-hw-diag/facts.json
cat /home/erhai/erhai-hw-diag/report.md
```

The new rootfs has `erhai-hw-diag`, `erhai-compat-report` and
`/usr/share/erhai-dualboot/compat/matrix.json`. If you copied only the scripts
into an older install, also copy `compat/matrix.json` (see
[COMPATIBILITY.md](COMPATIBILITY.md)).

## 9. Current known issues

- Pogo keyboard/touchpad and touch pen are **unknown/untested**.
- SSC sensors: import path hardened; tester reports the patched hardware works; confirm with `monitor-sensor`/`erhai-hw-diag`.
- Camera preview is unverified (`csiphy 4 init fail`); `gnome-snapshot` and
  libcamera are installed.
- `erhai-physical-platform.service` fails (early-initramfs VM identity correction
  not ported); it is outside the 40-row hardware table.
- GNOME 48 vs Ubuntu GNOME 50 behaviour gaps (auto-brightness curve, brightness
  persistence, power-key lock, external touch mapping, tablet OSK).

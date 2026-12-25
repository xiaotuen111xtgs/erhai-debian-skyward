> **1.1.1:** the auto-detect path resolves the Skyward store from raw userdata instead of the hard-coded `/dev/block/by-name/userdata` (Debian has no by-name links). If Skyward advertises a saved Android set and it cannot be read/verified, `skyward-to-android` refuses instead of overwriting it with stock images; use `--allow-bundled` or `--no-store` deliberately. See [SKYWARD-IMAGES.md](SKYWARD-IMAGES.md).

# Recovery

## A. `/skyward/map is missing; cannot map the Debian root`

This means the **raw template** `init_boot.img` was fastboot-flashed. Skyward
appends its `/skyward/map` program and a per-install `skyward/system.toml`
Start record when it installs/switches a second system. The raw file in the
release is only a template (3.6 MiB); a wrapped init_boot is ~4.2 MiB.

**Fix (fastboot, active slot):**

1. Boot Android or Skyward recovery; get the active slot:
   `fastboot getvar current-slot` (for example `b`).
2. Flash the stock Android set to that slot (or your custom backup):
   ```sh
   SLOT=b   # replace with current-slot
   fastboot flash boot_${SLOT}        android-backup/boot.img
   fastboot flash init_boot_${SLOT}   android-backup/init_boot.img
   fastboot flash vendor_boot_${SLOT} android-backup/vendor_boot.img
   fastboot flash dtbo_${SLOT}        android-backup/dtbo.img
   fastboot reboot
   ```
   (Only flash what you need; all four are in `android-backup.tar.zst`.)
3. Reinstall the Skyward zip from Skyward (which wraps init_boot), or use the
   next install/switch path. **Never fastboot the raw `init_boot.img` for
   Debian.**
4. If you have a Skyward-wrapped init_boot and know its `systems.toml`, it can be
   rebuilt on the host (requires the binary tools):
   ```sh
   ./tools/wrap_init_boot init_boot.img tools/system-init systems.toml wrapped.img
   ```
   The release also provides `tools/wrap_init_boot` + `tools/system-init`; see
   `release/tools/README.md`. This is for advanced recovery; the normal route is
   Skyward Install.

The first-release incident and evidence: `release/evidence/RECOVERY-map-missing.md`.

## B. Debian does not boot / Skyward recovery does not start

Boot to fastboot (power + volume down from Android/off, or `adb reboot
bootloader`). Restore the active slot from your own backup or stock
`android-backup/` as above. If you need LOS recovery, flash your own
`recovery` image; the Skyward recovery from this release is only for the
vendor_boot-aware Skyward layout.

After a fastboot restore, Skyward's metadata may still say Debian occupies the
slot. Either run `skyward-to-android` while it can still run, ignore the stale
warning and use **Dual boot**, or reinstall Skyward/Android.

## C. Switch script fails

- **Size mismatch** (`boot.img is 67108864 bytes but partition boot_b is
  100663296`): the default since 2026-12-24 zero-pads shorter images. Run
  `sudo skyward-to-android --dry-run` and look for
  `[zero-padded to 100663296 bytes]`; then run without `--dry-run`.
  `--no-force` restores exact-size refusal. An oversized image is always refused.
- **State/slot mismatch**: `skyward-status` is read-only; `--dry-run` prints
  the target; `--slot _a|_b` asserts a slot. Active slot is detected from GPT.
- **`/metadata` mount/state issues**: `--no-reboot` writes and verifies without
  rebooting; inspect output before restarting. `--no-state` skips state patching.
- **Custom kernel not loaded**: see [CUSTOM-ANDROID.md](CUSTOM-ANDROID.md).
- **A custom boot image is 64 MiB**: normal; zero-padded by default.

## D. Files in the rootfs for recovery

| Path | Purpose |
|---|---|
| `/usr/share/erhai-dualboot/android/{boot,init_boot,vendor_boot,dtbo}.img` + `SHA256SUMS` | bundled stock LOS24 restore set |
| `/usr/share/erhai-dualboot/android-custom/` | optional custom overlay (put `boot.img` etc. here) |
| `/usr/share/erhai-dualboot/compat/matrix.json` | compatibility matrix for `erhai-compat-report` |
| `/usr/sbin/skyward-to-android`, `/usr/sbin/skyward-status`, `/usr/sbin/erhai-*` | switch and diagnostic tools |

## E. Before asking for help

Collect:

```sh
skyward-status
sudo skyward-to-android --dry-run
sudo erhai-hw-diag
sudo journalctl -b -u erhai-bt-address.service -u erhai-sensors-import-persist.service --no-pager
```

`erhai-hw-diag` bundle: `/home/erhai/erhai-hw-diag.tar.gz`. **It contains the
device serial from `/proc/cmdline` and MAC-like hardware data; sanitize before
posting publicly.**

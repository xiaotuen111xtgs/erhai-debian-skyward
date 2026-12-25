> **1.1.1:** `skyward-to-android` now auto-detects the Android boot set Skyward saved in its userdata store (resolving userdata via `/dev/disk/by-partlabel`, `/dev/block/by-name`, `/dev/block/bootdevice/by-name` or sysfs `PARTNAME=`), verifies the saved SHA-256 and **fails closed** if Skyward advertises a saved set that cannot be used (`--allow-bundled`/`--no-store`/`--from` are explicit overrides). Bundled fixed images are only the last resort when Skyward has no saved set. See [SKYWARD-IMAGES.md](SKYWARD-IMAGES.md).

# Preserving a custom Android kernel / boot set

Skyward's direct return used to restore only the bundled stock LOS24 boot set,
which overwrote a custom kernel on the way back to Android. The current
`skyward-to-android` resolves the Android boot set in this order:

1. `--from DIR` — explicit directory, used as-is.
2. `--from-store` — extract + SHA-verify the Android boot set Skyward saved in
   its userdata store (`[saved]` in `/metadata/skyward/systems.toml`).
3. `/usr/share/erhai-dualboot/android-custom/` — an **overlay folder**. Put only
   a custom `boot.img` there (and optionally `init_boot.img`, `vendor_boot.img`,
   `dtbo.img`); missing images come from the bundled set. A custom `boot.img`
   alone is enough for a custom kernel when the rest stays stock.
4. Skyward's saved store automatically (unless `--no-store`), falling back to
   the bundled set on error.
5. Bundled `/usr/share/erhai-dualboot/android/`.

## Can Debian fetch the image from Android automatically?

- **Yes, from Skyward's saved store.** Skyward saves the installed Android boot
  set when switching to Debian; the custom `boot.img` is included. If you
  installed the custom kernel, then switched to Debian through Skyward's UI, the
  next return can use it automatically.
- **No, from Android's live `/sdcard`/`/data`.** Android is not running while
  Debian is; userdata is FBE-encrypted and not mounted. Only the Skyward store is
  readable.
- **If the custom kernel was installed after the last Skyward switch** (or the
  store is stale), use the manual folder or `--from`.

## Manual capture from Android

```sh
# In Android (root):
skyward-backup-android
# copies active-slot boot/init_boot/vendor_boot/dtbo + SHA256SUMS to
# /sdcard/Download/skyward-android-backup
```

Copy that folder to Debian (USB drive or another readable partition) and either:

```sh
sudo mkdir -p /usr/share/erhai-dualboot/android-custom
sudo cp /path/to/skyward-android-backup/boot.img \
        /path/to/skyward-android-backup/init_boot.img \
        /path/to/skyward-android-backup/vendor_boot.img \
        /usr/share/erhai-dualboot/android-custom/
# or:
sudo skyward-to-android --from /path/to/skyward-android-backup
```

where `skyward-backup-android` is available from
`erhai-dualboot-scripts/skyward-backup-android` (push to Android, run as root).

## Custom boot image is 64 MiB, partition is 96 MiB

`skyward-to-android` **now zero-pads by default** (`--force` is the default):

```sh
sudo skyward-to-android --dry-run    # [zero-padded to 100663296 bytes]
sudo skyward-to-android             # write + verify + state patch + reboot
```

`--no-force` restores exact-size enforcement. An image larger than the partition
is always refused. The state hash advisory that appears after padding is
expected (Skyward's saved hash is for the unpadded image; the state is cleared).
`skyward-backup-android` produces whole-partition images, avoiding padding.

## Limits

- The Skyward store has no `dtbo` and no `vendor_dlkm`. A store/partial restore
  does not touch the installed `dtbo`/`vendor_dlkm`.
- A stale custom folder overrides the store. Clear it when changing kernels.
- `--from-store` bypasses the custom folder; `--no-store` disables the auto store.
- If you use Skyward's UI to return to Android instead of the script, it uses
  its saved store; the custom folder is only read by `skyward-to-android`.
- Full details and incident history:
  `release/evidence/CUSTOM-ANDROID-GPU.md`.

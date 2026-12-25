# Skyward automatic Android image detection (1.1.1)

`skyward-to-android` no longer relies on fixed bundled images to return to
Android when Skyward has saved the installed Android boot set in its recovery
store.

## What was wrong in 1.0.0

The 1.0.0 script had an auto-store branch, but it hardcoded
`--userdata /dev/block/by-name/userdata`. Debian has no `/dev/block/by-name`
links (the Skyward initramfs deliberately creates an empty directory there), so
the extractor failed and the script **silently fell back to the bundled stock
images** — exactly “uses fixed images”. The auto path was also disabled under
`--dev-dir`/`--metadata-dir`, so it was never tested on fixtures.

## 1.1.1 detection order

1. `--from DIR` — explicit directory, used as-is.
2. `--from-store` — force Skyward's saved store; refuses if unusable.
3. **Custom overlay** `/usr/share/erhai-dualboot/android-custom/`: files present
   win; missing files come from the **auto-detected Skyward saved set** when
   available, otherwise bundled stock (put only `boot.img` for a custom kernel).
4. **Skyward recovery store** (`[saved]` + `[store.area]` in
   `/metadata/skyward/systems.toml`): resolves the userdata partition from the
   state's `[store.area].partition` (normally `userdata`) through
   `/dev/disk/by-partlabel`, `/dev/block/by-name`,
   `/dev/block/bootdevice/by-name`, then sysfs `PARTNAME=`. Reads the raw
   `SKYWARD AREA` header/id/size/extents, extracts `boot`/`init_boot` (and
   `vendor_boot` for our fork) with streaming reads, verifies every saved
   SHA-256, supports legacy pre-vendor_boot stores (leaves installed
   `vendor_boot` untouched), and never uses the store for `dtbo`.
5. **Bundled stock set** only as the last resort when Skyward advertises **no**
   saved Android set (no metadata/state/`[saved]`). If Skyward advertises a
   saved set that cannot be read/verified, the script **fails closed** (exit 3)
   instead of overwriting the installed Android with stock images. Escape
   hatches: `--allow-bundled`, `--no-store`, `--from DIR`.

`--dry-run` shows the selected source and actions; `--from-store`,
`--userdata PATH`, `--no-state` and `--no-store` remain available. Metadata is
mounted read-only during preflight. `dtbo` is not in Skyward's store (bundled or
custom `dtbo.img` is used; the installed dtbo is left untouched if absent).
Skyward's backup folders (`Skyward/backups` in Android internal storage/USB) are
not readable from Debian (FBE / not mounted); the saved store is the automatic
source. Use `skyward-backup-android` + the custom folder for backups.

## Verify

```sh
sudo skyward-to-android --dry-run          # shows custom/store/bundled source
sudo skyward-to-android                     # restore + verify + clear state + reboot
sudo skyward-to-android --from-store        # force saved store
sudo skyward-to-android --allow-bundled     # deliberate stock fallback
```

On-device checklist (no need to corrupt state): after switching Debian↔Android
through Skyward at least once, `--dry-run` must report the saved store as the
source; `--from-store` must extract the same boot/init/vendor images and verify
their saved SHA-256; an Android custom kernel saved by Skyward must survive a
Debian round trip; `--dev-dir` fixtures validate the extractor without touching
real partitions. **Do not** use `--from` raw `init_boot.img`; never fastboot the
raw template.

## Tests

`build/scripts/tests/test-skyward-auto-detect.sh` — 133 checks: saved-store auto
detection, userdata resolution, legacy layout, custom-overlay base, failure
policy (refuse vs `--allow-bundled`/`--no-store`), AREA/extent/SHA corruption;
`test-skyward-store-extract.sh` — 21 checks; existing script fixtures — 920
checks total. See `build/skyward-detect/REPORT.md` and `tests-run.log`.

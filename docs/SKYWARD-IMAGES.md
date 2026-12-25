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


## 1.1.2 — stale “recovery still says Debian” fix

**Symptom (field report):** `skyward-to-android` restores Android and Android
boots, but rebooting straight into Skyward recovery still shows **Debian** as
the system that starts.

**Cause:** Skyward recovery reads “which system starts” from
`occupied` in `/metadata/skyward/systems.toml` (`overview.other_starts`). The
boot images were written and verified first; the state was patched afterwards.
In 1.1.1 `/metadata` was mounted **read-only** during preflight and then
remounted read-write best-effort (`mount -o remount,rw /metadata || true`)
before the state edit. If that remount or the replace failed, the script only
warned, still rebooted Android, and `occupied = "_b"` stayed behind — so Android
booted from the restored partitions while recovery kept naming the other
system. The user's `--dry-run` confirms the state was patchable
(`system 'debian'; occupied=_b, written=yes, switching=no`, misc BCB empty), so
the state patch is the step to verify in the real run's terminal output
(`cleared Skyward state in ...` vs `could not replace Skyward state`).

**1.1.2 fix:**

- A real restore mounts `/metadata` **read-write from the start** (the dry-run
  still uses read-only); the state is cleared after the images are verified.
- `metadata_ensure_rw` now remounts with verification (`mount -o remount,rw`,
  `-t f2fs`, and an unmount/remount fallback for our own mount) and reports
  failure instead of ignoring it.
- If a **patchable** state still cannot be cleared, the script now **stops
  before rebooting with exit 6** (images are verified in the slot, BCB
  untouched) and prints the reason; it no longer reboots into a stale recovery
  view. `--allow-stale-state` restores the old boot-anyway behaviour for users
  who accept the stale UI and will fix it later. Other state cases
  (`--system-id` mismatch, no `[system].id`, no metadata) keep their documented
  non-fatal warning behaviour.
- Tests: `test-skyward-to-android.sh` now covers stop-at-exit-6 and the
  `--allow-stale-state` override (238 checks); auto-detect 133, store 21,
  status 122, via-recovery 99 still pass.

**Check it on the tablet:**

```sh
# Before rebooting, a successful real run must print:
#   cleared Skyward state in /metadata/skyward/systems.toml (...)
# and NOT "Skyward state was not updated".
sudo skyward-to-android --no-reboot
sudo skyward-status | grep -E 'state-vs-slot|state-vs-partitions|occupied|misc'
#   state-vs-partitions should say consistent / Android set with occupied unset.
```

If recovery is **already** showing the stale Debian entry: boot back into
Debian, run `sudo skyward-to-android` again (images are re-verified and the state
is cleared; add `--clear-bcb` if `skyward-status` shows a stale BCB), then
reboot. If it still stops at exit 6, save its output and
`sudo skyward-status`; the state file and `/proc/mounts` (`/metadata ro`?) are
the evidence needed. `skyward-to-android-via-recovery` is not a reliable
fallback while Debian occupies the active slot (recovery boots the active
kernel); do not use it as the first remedy.

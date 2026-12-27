# Automatic detection of Skyward-recovery-provided Android images for `skyward-to-android`

**Scope:** request 1.1.1 for the erhai (OnePlus Pad 2 Pro) Debian port:
"Rather than the skyward-to-android uses fixed images to turn back to android,
please make the scripts to automatically detect for the android images provided
by skyward recovery."

**Deliverables in this directory**

| File | Purpose |
| --- | --- |
| `REPORT.md` | Findings, source-level evidence, design, safety analysis and test results |
| `skyward-auto-detect.patch` | Unified diff against the current `build/scripts/` (applies with `git apply` or `patch -p1`) |
| `proposed/skyward-store-extract` | Draft improved Python helper (auto-resolves userdata, verifies store) |
| `proposed/skyward-to-android` | Draft patched main script |
| `proposed/skyward-switch-common.sh` | Shared metadata helpers patch |
| `proposed/README.md`, `proposed/run-tests.sh`, `proposed/test-skyward-store-extract.sh` | Documentation/test updates in the patch |
| `tests/test-skyward-auto-detect.sh` | New 133-check fixture test for auto-detection (also added by the patch) |

**Nothing under `build/scripts/`, `release/` or the git repository was modified.**
All testing used unprivileged fixture copies in `/tmp`; no device, block device,
`/metadata`, reboot or sudo was used.

---

## 1. TL;DR

1. **Skyward recovery provides exactly one automatic, readable source of the
   installed Android boot set from Debian: its saved store in raw userdata.**
   `/metadata/skyward/systems.toml` records `[saved]` (entry + whole-partition
   SHA-256 hashes of `boot`, `init_boot`, and for our fork `vendor_boot`) and
   `[store.area]` (the physical userdata extents). The raw store is unencrypted
   and readable from Debian as root; Android's live `/data`/`/sdcard` and
   Skyward's backup folders are not.
2. **The v1.0.0 script already had an auto-store branch, but on a real Debian
   boot it always failed and silently restored the bundled fixed stock images.**
   The branch hard-coded `--userdata /dev/block/by-name/userdata`
   (`build/scripts/skyward-to-android:361`,
   `skyward-store-extract:64`). Debian has no `/dev/block/by-name` links: the
   Skyward init_boot initramfs deliberately creates an *empty* directory there
   (`build/initramfs/root/init:29`), and the tester diagnostic recorded
   `by-name nodes: 0` / an empty directory. The extractor therefore failed
   `cannot open /dev/block/by-name/userdata`, the script warned and fell back
   to `/usr/share/erhai-dualboot/android/` fixed images
   (`skyward-to-android:374`). This exactly matches the request.
3. A second blind spot: the auto branch was **disabled under `--dev-dir` and
   `--metadata-dir`** (`skyward-to-android:345`), so the existing 21-check
   store test only exercised `--from-store`; the auto path was never tested on
   fixtures or on a device (`release/evidence/CUSTOM-ANDROID-GPU.md:124-125`).
4. The patch makes the saved store the default source, resolves userdata
   robustly from the state's `[store.area].partition` (by-partlabel →
   by-name → bootdevice/by-name → sysfs `PARTNAME=`), validates the AREA
   header/id/size/extents/saved-entry/hashes, supports legacy stores, uses the
   saved store as the base for a partial custom overlay, mounts metadata
   read-only during preflight, and **fails closed instead of silently falling
   back to fixed images when Skyward advertises a saved set that cannot be
   used** (`--allow-bundled`, `--no-store`, `--from` remain explicit escape
   hatches). Bundled images remain shipped only as the last resort when
   Skyward has no saved set to lose.
5. Verified on fixture copies: new `test-skyward-auto-detect.sh` **133/133**;
   existing script tests **920 checks, 0 failures** across the nine script test
   files (details in §5). Device testing (real f2fs metadata mount, UFS store
   read, boot) is still required; a checklist is in §6.

---

## 2. What Skyward recovery actually provides

Sources inspected: `build/skyward-ours` (our vendor_boot-aware fork of
`AHin16/skyward 0.6.1_Hinser`), `build/skyward-hinser-src` (unmodified
0.6.1_Hinser), `build/skyward-src` (upstream `kirklin/skyward 0.6.1`),
`build/skyward-mzqs`, `build/skyward-recovery` (ramdisk/recovery), and
`release/skyward-vendor-boot.patch`.

### 2.1 State file and store location

| Fact | Evidence |
| --- | --- |
| State path is `/metadata/skyward/systems.toml` | `build/skyward-ours/crates/skyward-systems/src/state.rs:15` |
| `[store.area]` is a `SKYWARD AREA` in the `userdata` partition, represented by a file `/data/skyward/systems/store` pinned/immutable in f2fs and read/written through raw userdata extents | `skyward-block/src/area.rs:14-15, 19-34, 37-64, 203-328`; `skyward-systems/src/install.rs:264-313` |
| AREA header is 4096 bytes: magic `SKYWARD AREA\0\0\0\x01`, 16-byte random id, little-endian `size` at offset 32 | `skyward-block/src/area.rs:14-15, 66-88` |
| State records physical extents (byte offset/length in raw userdata), the area id/size and partition name | `state.rs:56-67`; `area.rs:19-34`; `install.rs:276-284` |
| Store has 3 entries; entries 0 and 1 alternate for the installed (Android) system; entry 2 is the second system (Debian) | `store.rs:15-17, 26-42` (`ENTRIES=3`, `OTHER=2`, `next_save`) |
| Entry layout in our fork is `boot` (whole partition), `init_boot`, `vendor_boot`; old layout is `boot` + `init_boot` only | `store.rs:26-33, 89-98, 202-221` |
| `[saved]` holds `entry` and SHA-256 of the whole partition bytes for `boot`, `init_boot`, `vendor_boot` | `state.rs:69-78`; `store.rs:102-122` |
| `[system]` holds the Debian system, `[system.set]` entry 2, and the installed Android `vendor_boot`/`dtbo` hashes recorded at install | `state.rs:80-99`; `install.rs:320-325` |
| `[occupied]` = slot holding the second system; `[written]` = hashes Skyward wrote; `[switching]` = interrupted switch record | `state.rs:18-50`; `switch.rs:84-103` |

**How the installed Android set gets into `[saved]`**: when switching from the
installed Android system to Debian, `switch::finish` first saves the installed
system's slot partitions into the next store entry (the one `[saved]` is not
currently using), reads them back, updates `state.saved`, and only then writes
Debian's set over the slot; `[occupied]`/`[written]` are recorded
(`switch.rs:84-103`, `store.rs:102-137`). Thus the previous whole save survives
until the new one is verified, and `[saved]` is authoritative for the installed
Android boot set as of the last Skyward switch.

**How to read it from Debian**: the recovery fstab mounts `metadata` as f2fs and
`userdata` is a raw GPT partition (`build/skyward-recovery/ramdisk/etc/recovery.fstab:62-63`).
Debian runs root from `/dev/skyward-root` mapped over raw userdata, does not
mount `/metadata` by default, and has no `/dev/block/by-name` symlinks
(`build/initramfs/root/init:29` creates an empty dir; tester diag
`erhjaidiag_1/raw.log:53-55`; `release/evidence/first-run-report.md:54`).
As root, Debian can read `/dev/disk/by-partlabel/userdata` (or `/dev/sdaN`) and
mount `metadata` read-only; the store bytes are not encrypted (they are outside
the Android FBE filesystem).

### 2.2 What else is (and is not) available

| Candidate source | Readable from Debian? | Verdict |
| --- | --- | --- |
| Skyward `[saved]` store in userdata | Yes (root, raw extents; no FBE key needed) | **Primary automatic source** |
| Android `/data`/`/sdcard` live files and `/sdcard/Skyward/backups/...` | No (Android not running; userdata FBE encrypted/not mounted) | Not usable |
| Skyward backup boot part on external USB | Potentially, if mounted manually | Backup data is split files and possibly LZ4-framed (`skyward-backup/src/store.rs`, `skyward/src/backup.rs:40,412-420`); manual, not automatic. Could later be a `--from-backup` parser |
| Other/older store entries 0/1 not referenced by `[saved]` | Yes | Possible stale Android sets, no authoritative hashes; not safe to auto-select |
| Inactive A/B slot partitions | Yes | Skyward writes both systems into the active/next slot (`occupied`); inactive slot is stale/unused; not authoritative |
| Store entry 2 (`[system.set]`) | Yes | Debian's own set, not Android |
| `recovery` partition / Skyward itself | Yes | Recovery image, not Android boot set |
| `/metadata/skyward/systems.toml` | Yes | Metadata/hashes only, no image bytes |

`dtbo` and `vendor_dlkm` are not stored. On erhai, `dtbo` stays stock and
Skyward does not rotate it (`README.en-US.md` "How dual boot works";
`release/skyward-vendor-boot.patch`); Debian does not write `dtbo` while
running, so a store restore must leave the installed `dtbo` untouched (the
current script already does when `dtbo.img` is absent from the store). A legacy
store (stock Skyward layout) has no `vendor_boot` key: Skyward never rotated or
saved `vendor_boot`, so while Debian runs the slot still holds the installed
Android `vendor_boot`; `[system].vendor_boot` records its hash at install. Our
patch verifies that hash and leaves it untouched rather than writing a stock
image over it.

Upstream status: `AHin16/skyward` latest release is `0.6.1_Hinser` (2026-12-12);
`kirklin/skyward` 0.6.1 and `mzqs233` have the same store design; no newer
automatic export/detection feature was found. Our fork only adds `vendor_boot`
to `Store`/`Saved`/`Written`/switch behaviour. No Skyward-side change is
required for detection; the store already exposes everything needed.

---

## 3. Why `skyward-to-android` still used fixed images

Current resolution order (`build/scripts/skyward-to-android:331-388`):

1. `--from DIR`
2. `--from-store`
3. `/usr/share/erhai-dualboot/android-custom/` overlay, based on bundled images
4. auto Skyward store (only when no `--dev-dir`/`--metadata-dir`)
5. bundled `/usr/share/erhai-dualboot/android/` or `android-backup/`

Defects found:

1. **Wrong userdata path (root cause).** `skyward-to-android:361` falls back to
   `/dev/block/by-name/userdata`, and `skyward-store-extract:64` defaults to the
   same path. Debian has no by-name links; the initramfs creates an empty
   `/dev/block/by-name` dir; the tester diag shows empty output for
   `ls -l /dev/block/by-name` (`erhjaidiag_1/raw.log:53-55`) and
   `by-name nodes: 0` (`release/evidence/first-run-report.md:54`). Therefore
   the helper always exited with `cannot open /dev/block/by-name/userdata`.
2. **Silent fallback to fixed images.** On any helper error the auto branch
   warned and left `FROM` empty, then fell through to bundled stock images
   (`skyward-to-android:374, 383-387`). The custom kernel/OTA saved by Skyward
   was overwritten even though it was present in the store.
3. **Auto path untestable.** Auto-store was gated on
   `[ -z "$DEV_DIR" ] && [ -z "$METADATA_DIR" ]` (`:345`), so `--dev-dir`
   fixtures only tested `--from-store`; no test covered auto-detection. The
   evidence explicitly says the store extractor was only tested on synthetic
   userdata, not a device (`release/evidence/CUSTOM-ANDROID-GPU.md:124-125`).
4. **Helper validation gaps** (`skyward-store-extract` current):
   - no AREA id check (only magic and size at `:100-104`), so a stale state
     pointing at another same-size Skyward area could be misread;
   - no device-size/extent-bounds or overlap validation;
   - no check that `[saved].entry` is not `[system.set].entry` (entry 2);
   - hard-required `[store].vendor_boot` (`:82`), so legacy stores died with an
     internal `KeyError`/exit 2;
   - loaded each whole image into memory (`:111`), wrote files in place, and
     could leave partial output / stale `SHA256SUMS` on failure;
   - did not validate image sizes against the partition or `[store]` sizes;
     the main script could zero-pad a short "store" image.
5. **Custom overlay always used bundled base.** `android_custom_merge` based
   missing images only on `SKYWARD_ANDROID_BASE_DIR` or the bundled set
   (`:139-166`), so a custom `boot.img` alone still brought fixed
   `init_boot`/`vendor_boot`/`dtbo` from the bundled set instead of the
   installed Android set; base manifests were not verified.
6. **Metadata mounted rw during preflight.** Only dry-run set
   `METADATA_MOUNT_OPTS=ro` (`:349-351`); a failed preflight could have mounted
   metadata read-write. Metadata failure categories were not distinguished
   (no partition vs unreadable/mount failure), preventing safe policy.
7. **Docs/state fixture drift.** `release/erhai-dualboot-scripts/README.md:530`
   documents `/dev/block/by-name/userdata`; docs claim auto store falls back to
   bundled on any error; the existing test fixture used `saved.entry=2` with
   `system.set.entry=0`, unlike real Skyward state (`system.set.entry=2`).

The user-visible symptom in v1.0.0 is therefore expected: auto-detection was
attempted, failed on the hard-coded path, and silently restored fixed images.

---

## 4. Design and patch

The applied design is in `skyward-auto-detect.patch`; full files are in
`proposed/`. Summary:

### 4.1 Source resolution order and policy

With no `--from`/`--from-store`:

1. **Custom overlay** (`/usr/share/erhai-dualboot/android-custom/`, env
   `SKYWARD_CUSTOM_ANDROID_DIR`): files present win. Missing files come from:
   - `SKYWARD_ANDROID_BASE_DIR` if set;
   - else the **auto-detected Skyward saved set** if valid;
   - else bundled stock, **only** if Skyward has no saved set (or
     `--no-store`/`--allow-bundled`).
   If the custom folder already has `boot.img`+`init_boot.img`+`vendor_boot.img`,
   no base is needed at all (a broken store does not block a fully manual set).
2. **Skyward saved Android set** (`[saved]` + `[store]`), extracted and
   SHA-verified.
3. **Bundled stock set** as the last resort, only when Skyward has no saved
   set (no metadata partition, no state file, or no `[saved]`).

Explicit controls keep their meaning: `--from` wins; `--from-store` forces the
store and fails if unavailable; `--no-store` skips detection (`--from-store` and
`--no-store` together are now a usage error); `--allow-bundled` permits bundled
fallback when Skyward *advertises* a saved set that cannot be used.

| Situation | Default action | Escape hatch |
| --- | --- | --- |
| Saved set advertised and verified | Restore store images | — |
| Saved set advertised, store corrupt/stale/unreadable, or metadata cannot be read | **Exit 3, write nothing** | `--allow-bundled`, `--no-store`, `--from DIR`; `--from-store` always strict |
| No metadata partition, no state file, or `[saved]` absent | Warn, restore bundled stock set | `--from DIR`/`--from-store` for a specific set |
| `--no-store` | Skip store; custom over bundled / bundled | — |
| `--from DIR` | Use directory as-is | — |

**Should bundled images be removed?** Recommendation: **keep them shipped, but
only as a last resort** (no saved set) and require an explicit opt-in when a
saved set exists but is unusable. Removing them entirely would strand users
whose `/metadata` was erased/reinstalled while the Android boot stack is still
needed, and would remove the fastboot-equivalent recovery set. If a stricter
"never fixed images by default" policy is desired, the same policy hook can
make bundled fallback require `--allow-bundled` even when no `[saved]` exists;
the patch keeps the pragmatic last-resort behaviour for state-lost cases.

### 4.2 Userdata and metadata resolution

- Preflight mounts `/metadata` **read-only** (`METADATA_MOUNT_OPTS=ro`) and only
  remounts read-write when patching state after images verify
  (`metadata_ensure_rw` already existed). F2fs is tried first, then a generic
  mount probe for non-f2fs metadata.
- `skyward-store-extract` no longer has a hard-coded userdata path. With no
  `--userdata`, it resolves the label from `[store.area].partition` (normally
  `userdata`) in this order:
  1. `$DEV_ROOT/disk/by-partlabel/<label>` (udev on Debian)
  2. `$DEV_ROOT/block/by-name/<label>`
  3. `$DEV_ROOT/block/bootdevice/by-name/<label>`
  4. sysfs `$SYS_ROOT/class/block/*/uevent` with `PARTNAME=<label>` and
     `DEVTYPE=partition`
  This is the same precedence as the shell `resolve_part`, and works when
  `/dev/block/by-name` is absent/empty. `--dev-root`/`--sys-root` are test and
  host-inspection hooks; `--userdata` and `SKYWARD_USERDATA` still work.
- `skyward-to-android` never lets the helper fall back to host `/dev` during a
  `--dev-dir` fixture run: it passes `$DEV_DIR/userdata`, and treats a missing
  fixture as a store failure when a saved set is advertised.
- Metadata helper now distinguishes `no-partition` from mount/read failures
  (`METADATA_FOUND`/`METADATA_FAILURE` in `skyward-switch-common.sh`), so a
  device with no Skyward metadata can fall back, while a metadata partition
  that exists but cannot be read fails closed.

### 4.3 Validation and safety

`skyward-store-extract` v2 validates before writing:

- TOML parse; `[store]`, `[saved]`, `[store.area]`; partition label characters;
  area id (32 lowercase hex), size, extents (positive, 512-byte aligned,
  non-overlapping, cover the area).
- Saved entry range, and that it is not `[system.set].entry`.
- Sizes: `boot` required; `init_boot`/`vendor_boot` optional for legacy layout;
  `[saved]` hashes must be 64 lowercase hex for every extracted image.
- Opens userdata read-only; checks extents end within the block device/image
  size (ioctl `BLKGETSIZE64` for block devices, `fstat` for image files).
- Verifies AREA magic, **id**, and size against the state; computes image
  SHA-256 while streaming extents into a staging directory; compares each to
  `[saved]`; installs atomically with a manifest.
- Legacy layout: if `[store].vendor_boot` is absent/0, extracts boot+init_boot
  and reports the legacy layout. In `skyward-to-android`, if a legacy store
  base yields no `vendor_boot.img`, it verifies
  `sha256(vendor_boot<slot>) == [system].vendor_boot`, leaves that partition
  untouched, and refuses if the hash is missing/mismatched (state stale).
- Store-backed images must be whole-partition: if an image hash equals
  `[saved]`, the partition size must equal `[store]` size and image size; short
  store images are refused rather than zero-padded. Custom/`--from` images keep
  the existing `--force` padding behaviour.
- `dtbo`: a store restore leaves the installed `dtbo` untouched. A custom
  overlay may supply `dtbo.img`; a bundled base still supplies bundled `dtbo`
  for a partial custom set (existing behaviour). If desired later, omit the
  bundled `dtbo` fallback so installed dtbo is always preserved unless custom
  explicitly supplies it.
- State advisory now also checks `[saved].vendor_boot`.
- Logging: source is logged (`using the Android boot set Skyward saved in its
  store (entry N)`, custom base source, fallback reasons, or refusal details).
  `--dry-run` prints the source/plan and writes nothing; metadata is read-only.

### 4.4 Files changed in the patch

| File | Change |
| --- | --- |
| `build/scripts/skyward-store-extract` | Rewritten: auto partition resolution, strict AREA/state/device validation, streaming extraction, legacy support, atomic output, `--partition`/`--dev-root`/`--sys-root` |
| `build/scripts/skyward-to-android` | Auto source policy, fail-closed advertised-store handling, `--allow-bundled`, robust userdata setting, legacy store verify/leave-untouched, store-vs-partition size checks, custom overlay base from store, read-only metadata preflight, updated help/logging |
| `build/scripts/skyward-switch-common.sh` | `METADATA_FOUND`/`METADATA_FAILURE`/`METADATA_DEVICE` classification; metadata fallback mount probe |
| `build/scripts/README.md` | Updated resolution order, options, store path/legacy/fallback policy, tests/limitations |
| `build/scripts/tests/test-skyward-store-extract.sh` | Realistic `saved.entry=1` / `system.set.entry=2` fixture |
| `build/scripts/tests/test-skyward-auto-detect.sh` | New 133-check auto-detect/legacy/custom/failure-policy test |
| `build/scripts/tests/run-tests.sh` | Runs the new test |

Apply from the workspace root with either:

```sh
git apply build/skyward-detect/skyward-auto-detect.patch
# or
patch -p1 < build/skyward-detect/skyward-auto-detect.patch
```

Both `git apply --check` and `patch -p1 --dry-run` succeed against the current
`build/scripts` baseline. After applying, rebuild the rootfs
(`build/build-rootfs-image.sh`) and repackage/refresh the release assets so
`/usr/sbin/skyward-to-android` and `/usr/sbin/skyward-store-extract` are the new
versions.

---

## 5. Verification

Everything ran unprivileged on temporary copies; no device or host block device
was touched. The patch was applied to a clean copy of `build/scripts` plus real
`android-backup`/`los-images` copies, then `tests/run-tests.sh` was run.

| Test file | Result |
| --- | --- |
| `test-skyward-to-android.sh` | 232 passed, 0 failed |
| `test-skyward-to-android-via-recovery.sh` | 99 passed, 0 failed |
| `test-skyward-request-debian.sh` | 164 passed, 0 failed |
| `test-skyward-backup-android.sh` | 87 passed, 0 failed |
| `test-skyward-status.sh` | 122 passed, 0 failed |
| `test-skyward-store-extract.sh` | 21 passed, 0 failed |
| `test-skyward-auto-detect.sh` (new) | **133 passed, 0 failed** |
| `test-backup-set.sh` | 27 passed, 0 failed |
| `test-real-images.sh` | 35 passed, 0 failed |

`test-erhai-compat-report.sh` in the same copy reported 1 failure
(`bt-address fallback missing`) because the isolated temp copy did not include
`build/overlay/usr/sbin/erhai-bt-address`, which that test's static check
expects; it is unrelated to these scripts and was not used for the counts
above.

New coverage in `test-skyward-auto-detect.sh`:

- Store extraction success, manifest, SHA/AREA-id/truncated-device/saved-entry
  refusals; realistic entry 1; legacy extraction with no vendor_boot.
- Userdata resolution via fake `/dev` + `/sys` trees: by-partlabel with no
  `/dev/block/by-name`, and sysfs `PARTNAME=userdata`-only.
- Auto source under `--dev-dir`: store chosen over bundled; dry-run writes
  nothing; fragmented two-extent store and entry 1; dtbo untouched; state
  cleared with `[saved]`/`[store]` preserved.
- Advertised-store failures (bad magic, bad area id, bad saved hash, missing
  userdata fixture, store size smaller than partition): exit 3, nothing
  written, no host-mutating calls; `--allow-bundled`/`--no-store`/`--from` and
  `--from-store` behaviour; no `[saved]`/no metadata falls back to bundled.
- Legacy store: boot/init restored, vendor_boot verified+untouched, mismatch
  refused.
- Custom overlay: base from auto store, legacy base, fully custom set with no
  base, partial custom over unusable store refused/default vs
  `--allow-bundled`.
- All fixture runs assert no host-mutating commands via the stubbed PATH.

Not tested and not claimed: real UFS block reads, f2fs metadata mount on the
device kernel, GPT/partition visibility, reboot, AVB verification, or whether
Android boots. These require the on-device checklist below.

---

## 6. On-device validation checklist (no need to corrupt state)

Run as root on Debian. First confirm the paths this patch relies on:

```sh
ls -l /dev/disk/by-partlabel/userdata /dev/block/by-name/userdata 2>&1
grep -H '^PARTNAME=userdata$' /sys/class/block/*/uevent 2>/dev/null
# Expect at least one of by-partlabel or sysfs to resolve userdata.
```

1. **Standalone store extraction** (auto-resolves userdata from state):
   ```sh
   sudo skyward-store-extract --out /tmp/skyward-saved
   (cd /tmp/skyward-saved && sha256sum -c SHA256SUMS && ls -l)
   ```
   Expected: `extracted ...` for boot/init_boot/vendor_boot, SHA digests equal
   `/metadata/skyward/systems.toml` `[saved]`, legacy states list only
   boot/init_boot. Try also `sudo skyward-store-extract --userdata /dev/sdaN ...`
   if auto-resolution fails.
2. **Dry-run with the saved store**:
   ```sh
   sudo skyward-to-android --dry-run
   ```
   Expected lines: `using the Android boot set Skyward saved in its store
   (entry N)`, `Android image directory: /tmp/skyward-to-android.*/store-android`,
   `plan: boot_a <- boot.img ...` with digests matching `[saved]`, `dtbo.img is
   not in ...; dtbo partition will be left untouched`, and no writes/reboot.
   Compare with `sudo skyward-status` (`saved-vs-backup` will show `DIFFERS` if
   the installed Android set differs from the bundled stock set — expected for
   custom kernels/OTA).
3. **Custom kernel preservation**: install a custom Android `boot.img`, boot
   Android, switch to Debian through Skyward **Dual boot**, then
   `sudo skyward-to-android --dry-run`; `plan: boot_a` must show the custom
   boot hash (not the bundled stock hash). Restore and confirm the custom kernel
   boots. Also test a custom kernel installed *after* the last switch: expected
   result is the older saved set or refusal if state is stale; capture manually
   with `skyward-backup-android` / custom folder.
4. **Fallback behaviour**: don't corrupt live state; test with `--no-store` and
   `--allow-bundled`/`--from` on a copy or fixtures. On device, verify only with
   `--dry-run` that an intentionally unreadable state (e.g. a test
   `--metadata-dir` or `--from-store` against a temporary path) refuses rather
   than restoring stock.
5. **dtbo untouched**: hash `dtbo_a` before and after a store restore; it must
   not change.
6. **OTA refresh**: after an Android OTA and a Skyward switch to Debian,
   `--dry-run` must pick the new saved set (no stock fallback).
7. **Metadata/f2fs sanity**: confirm `/metadata/skyward/systems.toml` is
   readable (the script mounts metadata read-only preflight). If mount fails,
   the error now states why; `--from`/`--allow-bundled` remain usable.
8. **Legacy state**: only if a device has a stock-Skyward store without
   `vendor_boot`; verify `vendor_boot<slot>` matches `[system].vendor_boot` and
   the dry-run reports leaving it untouched.

---

## 7. Risks, limitations and recommendations

- **Device validation is essential.** The fix targets the documented Debian
  environment (no `/dev/block/by-name`, f2fs metadata, raw userdata), but f2fs
  mount and `/dev/disk/by-partlabel`/sysfs `PARTNAME` resolution were exercised
  only on fixtures/fake trees here. The first on-device run should be
  `--dry-run`.
- **Stale saved sets are unavoidable only if Android changed after the last
  Skyward switch.** The store is updated when switching to Debian. If Android
  updates its boot set, the user must enter Debian through Skyward (or update
  the custom folder/backup) for the store to reflect it. The script can only
  detect/verify what Skyward saved; it cannot read live Android `/data`.
- **Bundled fixed images remain shipped** as the no-saved-set last resort and
  for fastboot/recovery. If the project wants "never fixed images by default",
  make bundled fallback require `--allow-bundled` even when `[saved]` is absent;
  the policy hook is already localized. Removing the bundled set is not
  recommended for state-lost recovery.
- **dtbo**: store restores leave installed dtbo untouched. A partial custom
  set based on bundled images still inherits bundled dtbo; if preserving a
  custom Android dtbo matters, omit the bundled dtbo fallback or require
  explicit custom dtbo.
- **Legacy store**: handled for the stock Skyward layout (`boot`+`init_boot`);
  if `[system].vendor_boot` is absent or does not match, the script refuses
  rather than mixing sets. An old store should normally be upgraded by
  reinstalling through the patched recovery/package.
- **State ID and switching**: auto-detection reads `[saved]` even if
  `[system].id` differs; the state patch still only clears state for the
  expected `--system-id` (unchanged). A pending `[switching]` record does not
  block extraction (hashes verify) but should be mentioned by `skyward-status`.
- **Metadata mount failure**: auto-detection fails closed when a metadata
  partition exists but cannot be read; `--from`/`--allow-bundled` are explicit
  alternatives. This avoids silently overwriting a custom kernel, at the cost
  of needing an escape hatch if f2fs mounting breaks.
- **Rootfs/release**: the patch must be applied to `build/scripts` and the
  rootfs rebuilt; update `release/erhai-dualboot-scripts/`,
  `release/README.md` (§3.6 resolution order/fallback), `release/evidence/`
  (`CUSTOM-ANDROID-GPU.md` notes), `github/erhai-debian-skyward/docs/CUSTOM-ANDROID.md`
  and release notes/assets. Those paths were intentionally not modified here.
- **Optional follow-ups**: make Skyward save the installed Android set at
  install time (so `[saved]` exists before the first switch); add a read-only
  `--check`/JSON mode to `skyward-store-extract`; support a Skyward backup on
  mounted USB as an explicit `--from-backup`; leave installed dtbo untouched in
  bundled-based custom overlays.

## 12. 1.1.2 stale-recovery state fix (2026-12-25)

Field report: after switching back to Android, Android boots, but rebooting
straight into Skyward recovery still names **Debian** as the system that
starts. Root cause in the restore path: Skyward recovery's `overview` uses
`state.occupied.is_some()` for `other_starts`; 1.1.1 mounted `/metadata`
read-only for preflight and only best-effort remounted rw before patching the
state. If the remount or state replace failed, the script warned and rebooted
anyway, leaving `occupied = "_b"` behind. The user's dry-run shows a patchable
state, misc BCB empty, so the state step is where the inconsistency arises.

1.1.2: actual restores mount `/metadata` rw from the start (dry-run stays ro);
`metadata_ensure_rw` verifies remounts with a f2fs + unmount/remount fallback;
a failed patchable-state clear stops with exit 6 before rebooting;
`--allow-stale-state` restores boot-anyway. `test-skyward-to-android.sh` now
covers exit 6 and the override (238 checks). Other state cases (id mismatch,
missing id, no metadata) remain non-fatal warnings. See
`docs/SKYWARD-IMAGES.md` for the verification commands.

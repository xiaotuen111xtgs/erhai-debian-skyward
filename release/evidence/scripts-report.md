# Skyward dual-boot switch scripts — build report

Task: `task-3` (Debian-to-Android switch scripts and Android boot backup set)
for the OnePlus Pad 2 Pro (`erhai`, OPD2413) Debian 13 + Skyward dual boot.
Date: 2026-12-24. Status: **complete and host-verified; not yet run on the
tablet** (no real partition, `/metadata` or reboot was touched from this
host).

Deliverables are under `build/scripts/`, with this report at
`build/scripts-report.md`; working evidence is in `build/script-work/` and
the Android restore set is staged in `build/scripts/android-backup/`.
`build/los-images/` was used read-only.

## 1. Deliverables

All modes are conventional for packaging: executables `0755`, sourced
libraries and data `0644`.

| Path | Mode | Role |
| --- | --- | --- |
| `build/scripts/skyward-to-android` | 0755 | **Primary** Debian → Android: restore the boot set, verify, patch Skyward state, reboot |
| `build/scripts/skyward-to-android-via-recovery` | 0755 | Alternative Debian → Android through a `boot-recovery` BCB request to Skyward |
| `build/scripts/skyward-status` | 0755 | Read-only report: slot, partition hashes/markers, Skyward state, backup set, misc BCB |
| `build/scripts/skyward-request-debian` | 0755 | **Android-side helper** (adb root / KernelSU): BCB `--switch_system=debian` (or `--id`) and reboot into recovery |
| `build/scripts/skyward-backup-android` | 0755 | **Android-side helper** (adb root / KernelSU): refresh the Android restore set from the active slot with `SHA256SUMS` |
| `build/scripts/skyward-switch-common.sh` | 0644 | Shared library sourced by the three Debian scripts (install next to them, e.g. `/usr/sbin`) |
| `build/scripts/android-backup/` | 0755 dir | `boot.img`, `init_boot.img`, `vendor_boot.img`, `dtbo.img`, `SHA256SUMS` (all `0644`) |
| `build/scripts/tests/run-tests.sh` | 0755 | Runs the whole self-test suite unprivileged with `--dev-dir` fixtures |
| `build/scripts/tests/lib.sh` | 0644 | Fixture/test helpers (slot/state/misc/backup builders, stub PATH) |
| `build/scripts/tests/test-*.sh` | 0755 | Seven self-test files (see §6) |
| `build/scripts/README.md` | 0644 | User/operator documentation, safety warnings, state semantics, recovery |
| `build/scripts-report.md` | 0644 | This report |

The Android-side helpers use `#!/system/bin/sh` and are meant to be pushed to
Android (`adb push … /data/local/tmp/`) or shipped in an Android KernelSU
module. Debian packaging can install them under `/usr/sbin` as the source for
that push; they are not executed on Debian. Their tests invoke them with
`sh`.

Checksums of every deliverable are recorded in
`build/script-work/deliverables.txt`; the current script/library/README
hashes are:

| File | Size | SHA-256 |
| --- | --- | --- |
| `skyward-to-android` | 22669 | `09823b9335d8cbd37985c558ea2c16f5e8c4b7b2c9729537fdee0c2a193676c3` |
| `skyward-to-android-via-recovery` | 10585 | `ade153d3f4c442c2e17c2e7291cb7392d227a8724699e809a511e6d54886d0c0` |
| `skyward-status` | 19386 | `ea24ff61b17a276728c769af07afe21393e9570094de9b84df8e693de5163c4e` |
| `skyward-request-debian` | 13123 | `7cb09097e767b82545819b3ac2196d55744a6e40f42e9421b9f35b243e29d0ac` |
| `skyward-backup-android` | 10934 | `b7205425b87c479843051b2440ae4dd14579f5982a65204d0fd63702f81f7cfe` |
| `skyward-switch-common.sh` | 27847 | `5d5013603f71bd3764faec347f791a3a98f13cb51531be72698bcea855af8b75` |
| `README.md` | 28917 | `da03d0f2450ef9f8f1d87652d19e6cc1fffee9d9169bb525bbece2236f62934c` |
| `tests/run-tests.sh` | 901 | `7810f53f36c2055fa84cfd0c55fb7807aebb615ae5c04cf440d7e9f5c57d2440` |
| `tests/lib.sh` | 13413 | `c77f6fc2f395b59d1a79fe44952aa6abbbe9bc65224a810d803d21af84cb8162` |

`build/script-work/` also holds `test-output.txt` (complete suite output),
`tests-run.log` equivalent (`build/scripts/tests-run.log` is the lead's own
run, byte-identical), `payload-verification.txt`, `deliverables.txt`, and the
`verify-payload-manifest.py` provenance checker.

## 2. Design

Assumed erhai layout (from the lead's design and the `skyward-ours` work):
Android is the installed system in the active slot; Debian is Skyward's
second ("other") system in userdata with `id = "debian"`
(`build/pack/system.toml`); the erhai Skyward build rotates `boot`,
`init_boot` and `vendor_boot` (mainline erhai DTB in `vendor_boot`), with
`dtbo` stock. The Android restore set therefore contains all four images, and
`dtbo.img` is optional when absent. The Android images are the LineageOS 24
erhai `boot`/`init_boot`/`vendor_boot`/`dtbo`.

### 2.1 Shared library (`skyward-switch-common.sh`)

POSIX `sh`, no Python/jq/TOML library, only base Debian tools. Contains:

* logging (`stdout` progress, `stderr` warnings/errors, optional timestamped
  file; default `/var/log/skyward-switch.log` only for root real runs,
  overridable with `--log-file` or `SKYWARD_SWITCH_LOG`; `--dev-dir` and a
  default `--dry-run` write no log file);
* clear exit helpers and cleanup hooks, an advisory `flock`
  (`/run/lock/skyward-dualboot.lock`) only for real mutating runs, and a root
  check that is skipped for `--dev-dir`;
* slot evidence collection and resolution;
* partition resolution and whole-partition size/digest helpers;
* `SHA256SUMS` parsing/validation;
* minimal TOML section/key reading and a text-preserving state transformer;
* `/metadata` f2fs mount/remount/cleanup (with configurable mountpoint and
  captured mount error);
* BCB field/build helpers;
* reboot helper (`systemctl reboot`, optional
  `--reboot-argument=ARG`, fallback `reboot -f`, and `SKYWARD_REBOOT_CMD` for
  tests/advanced override; `--dev-dir` suppresses reboots unless the override
  is explicitly set);
* default Android image directory resolution.

**Active slot detection** mirrors `erhai-switch`, with agreement enforced:

* GPT attribute bit 50 (`0x0004000000000000`, active; bit 55
  `0x0080000000000000` skipped as unbootable) on `boot_a`/`boot_b` is primary
  — the mainline kernel on erhai gets no `androidboot.slot_suffix`.
* Fallback: `androidboot.slot_suffix` from `/proc/bootconfig`,
  `/proc/cmdline`, `/proc/device-tree/chosen/bootargs`; for `--dev-dir`:
  `DIR/slot`, `DIR/bootconfig`, `DIR/cmdline`, `DIR/boot_*.flags`.
* `--slot` is an assertion: it fills in when nothing else is readable and is
  refused when it disagrees. Two active slots, malformed values, or any
  conflict between evidence sources are refused with exit code 2 and nothing
  written.

**Partitions** resolve as `$DEV_DIR/<label>` for `--dev-dir`, else
`/dev/disk/by-partlabel/<label>`, `/dev/block/by-name/<label>`,
`/dev/block/bootdevice/by-name/<label>`, then `PARTNAME` from
`/sys/class/block/*/uevent`. Sizes come from `stat` (files), `blockdev
--getsize64`, `lsblk --bytes`, or sysfs. Prefix hashing uses `sha256sum`
over the whole file/partition.

### 2.2 `skyward-to-android` (primary return path)

1. **Slot** — as above.
2. **Image set** — `--from`, else `/usr/share/erhai-dualboot/android`, else
   `android-backup/` next to the script. Requires `boot.img`,
   `init_boot.img`, `vendor_boot.img`; `dtbo.img` is included only if present.
   If `SHA256SUMS` exists, every image written must be listed and match; no
   manifest is allowed with a warning (the image files are then the only
   reference). World-writable image directories are warned about.
3. **Sizes** — exact partition size is required by default. An image larger
   than its partition is always refused. `--force` permits a smaller image,
   zero-padded to the whole partition; the expected read-back digest is the
   digest of image followed by zero padding.
4. **Preflight** — all partitions, sizes, SHA-256s and current partition
   digests are checked before any write. A preflight failure writes nothing
   (exit 3).
5. **Write + read-back** — `dd … bs=1048576 conv=notrunc,fsync` (whole
   partition; for `--force`, the image then a zero tail written with
   `head -c pad /dev/zero | dd … seek=src_size oflag=seek_bytes …`), sync,
   then whole-partition SHA-256 read-back of **every** image and comparison
   with the expected digest. A mismatch stops without rebooting (exit 4).
   Partitions already matching are skipped, so reruns are cheap and
   idempotent.
6. **Skyward state** — see §2.6. Non-fatal: missing/unmountable metadata, a
   read-only directory, another system id, or a failed sanity check produce a
   warning and the restore still completes (and reboots unless
   `--no-reboot`). `--dry-run` never mounts rw and writes nothing; `--no-state`
   skips the state entirely.
7. **BCB (optional)** — `--clear-bcb` zeroes the first 2048 bytes of `misc`
   after images/state and verifies the read-back; without it a pending BCB
   command is only reported.
8. **Reboot** — plain `systemctl reboot` (fallback `reboot -f`); suppressed by
   `--no-reboot`, `--dry-run`, or `--dev-dir`.

Exit codes: `0` success (incl. requested no-reboot/dry-run); `1` usage/setup;
`2` slot ambiguous/conflicting; `3` preflight refused (nothing written); `4`
write/read-back/BCB failure (do not reboot); `5` verified but reboot failed.

### 2.3 `skyward-to-android-via-recovery`

Builds the 2048-byte Android `bootloader_message` from the current misc bytes
(so status at 32..63, stage at 832..863, reserved at 864..2047 are preserved),
setting command bytes 0..31 to `boot-recovery` and recovery bytes 64..831 to
`recovery\n--switch_system=installed\n`, both NUL padded. The resulting
2048-byte buffer is written at offset 0 with `dd conv=notrunc,fsync`, synced,
read back and compared byte-for-byte with the expected buffer. Bytes beyond
2048 (wipe package at 16–32 KiB, memory-tagging message at 32 KiB+64) are not
touched. `--dry-run` shows current and planned BCB without writing;
`--no-reboot` stops after verification. Default reboot is plain `systemctl
reboot`; `--reboot-argument=recovery` is behind an explicit option (lead's
preference: ABL reads the BCB; avoid changing the reboot reason unless asked).

Documented caveat: erhai recovery boots the active slot's kernel with the
recovery ramdisk; while Debian occupies the slot that is mainline kernel +
Skyward ramdisk, which may not start. This path is only for cases where
Skyward recovery can run under the current kernel.

### 2.4 `skyward-status`

Read-only. No log file, no lock, no partition/state/BCB writes. For a real
root run it may mount `/metadata` **ro** when `/metadata` is not already
mounted, onto `/run/skyward-status-metadata.$$`, unmounting and removing that
temporary mountpoint afterwards; `--dev-dir` never touches host metadata.
Outputs: slot evidence and active slot; per-partition whole-partition SHA-256,
size, marker (`android-boot` / `vendor-boot` / `dtbo` / `unknown`), header
version, cmdline and `linux_hint=yes` for `erhai.boot=`/`erhai.root=`/`erhai.rootfs=`,
backup comparison (`MATCH`/`DIFFERS`/`MISSING`/`absent(optional)`/
`unknown(backup-too-large)`/`no-backup-set`); `android-boot-set:
MATCH|DIFFERS|UNKNOWN`; backup listing with sizes, digests and SHA256SUMS
status; the state file's `occupied`, `[system]` (all scalar keys, so new
vendor_boot extension keys are shown automatically), `[system.set]`,
`[saved]`, `[written]`, `[switching]`, `[store]`, and consistency verdicts:

* `written: matches active-slot partitions (N hashes)` or `does NOT match …`;
* `saved-vs-backup: matches Android backup set (N hashes)` / `DIFFERS …` /
  `backup set unavailable (missing or incomplete)`;
* `state-vs-slot` (other system vs installed system, and switches in
  progress);
* `state-vs-partitions`: `consistent` (other system in slot, or Android set
  in slot with `occupied` unset), `STALE` (state says the other system
  occupies the slot, but `boot`/`init_boot`/`vendor_boot` match the Android
  backup; points at `skyward-to-android`), or `cannot compare`;
* the `misc` BCB command/recovery message, `empty`, or `unavailable`.

Exit codes: `0` report produced; `1` usage; `2` slot ambiguous/conflicting;
`3` a required boot partition is missing/unreadable (report still printed).

### 2.5 Android-side helpers

`skyward-request-debian` (standalone POSIX sh, `/system/bin/sh`, works under
adb root or KernelSU): resolves `misc` from `/dev/block/by-name/misc`,
`/dev/block/bootdevice/by-name/misc` or sysfs; reads the current 2048-byte
BCB; builds the expected buffer preserving status/stage/reserved; writes
`boot-recovery` + `recovery\n--switch_system=<id>\n` (default id `debian`,
validated: letters/digits/`.`/`_`/`-`, at most 64 chars, `installed` refused);
reads back and compares the full 2048 bytes; syncs; reboots. Reboot modes:
default `svc power reboot recovery`, with `setprop sys.powerctl
reboot,recovery` and `svc power reboot` fallbacks; `--reboot-mode normal`
uses `svc power reboot` / `setprop sys.powerctl reboot` and lets the ABL read
the pending BCB. `--no-reboot` stops after verification; `--dry-run` shows the
current/planned BCB without writing; `--misc PATH` and `--dev-dir DIR` give
fixture access; `--help`. Root is required unless a fixture option is used.
It documents that current AOSP init preserves an existing BCB command/args on
reboot-recovery, and that older init versions may rewrite them (fallback:
`--no-reboot` + `fastboot reboot recovery`, or `--reboot-mode normal`).

`skyward-backup-android` (same Android constraints): determines the active
slot from `--slot`, a `--dev-dir` slot fixture, `ro.boot.slot_suffix`,
`bootctl get-current-slot`/`get-suffix`, or `/proc/bootconfig`/`/proc/cmdline`/
bootargs — all readable evidence must agree. Copies `boot`, `init_boot`,
`vendor_boot` and (when present) `dtbo` of the active slot to a temporary
directory next to `--out` (default `/sdcard/Download/skyward-android-backup`),
verifies each copy against the source partition's SHA-256, writes
`SHA256SUMS`, and installs the directory (refusing an existing output unless
`--force`; replacing is remove + move, with a copy fallback). It never writes
a partition and never reboots. `--dry-run` prints the plan. Root is required
unless `--dev-dir` is used. Default `--out` can be overridden (e.g.
`/data/local/tmp/...`) if `/sdcard` is not writable from the root context.

### 2.6 Skyward state patch semantics (aligned with the lead's vendor_boot extension)

The erhai extension adds `vendor_boot` to `Store`, `Saved` and `Written`
(`build/skyward-ours` diff, and `build/pack/system.toml` sets `id = "debian"`).
A real state therefore looks like:

```toml
occupied = "_a"
[store] boot=… init_boot=… vendor_boot=…
[saved] entry=1 boot=… init_boot=… vendor_boot=…
[system] id="debian" … vendor_boot=… dtbo=…
[system.root] … [system.set] entry=2 boot=… init_boot=… vendor_boot=…
[written] boot=… init_boot=… vendor_boot=…
[switching] to="installed" slot="_a" saved=false
```

`skyward-to-android` only patches when the file exists and
`[system].id == "debian"` (override `--system-id`, env `SKYWARD_SYSTEM_ID`).
It removes the top-level `occupied` scalars and the whole `[written]` and
`[switching]` tables (including their `vendor_boot` keys), keeping
`[system]`, `[system.set]`, `[system.root]`, `[saved]`, `[store]` (with their
vendor_boot keys), comments and anything unknown. Implementation is a
text-preserving `awk` pass, not a TOML reserialization, so new fields and
formatting survive; only top-level scalars before the first table are
considered, and sections are matched exactly.

Before replacing the original, the edited text is sanity-checked: non-empty,
`[system].id` still the expected id, `occupied` absent, no `[written]`/
`[switching]` sections, and every previously present `store`/`saved`/`system`
section still present. The new file is created in the state directory with
`umask 077`, ownership/mode copied from the original (`chown`/`chmod
--reference`), synced, renamed over `systems.toml`, and synced; the result is
re-read and verified. If the state is already clear it is not rewritten.
Missing metadata, f2fs mount failure, a read-only directory, another/missing
system id, or any sanity failure is a warning; images are still restored and
the reboot proceeds (the README explains the `STALE` state this leaves and
how to reconcile it). `--no-state` skips everything; `--dry-run` never mounts
rw. A target whose `[saved]` boot/init_boot hashes differ from the restore
set triggers an advisory warning: Skyward's next switch to Android would
write the saved set, not this backup.

The BCB/recovery path does not patch state from Debian: Skyward performs the
switch and updates `occupied`/`written`/`switching` itself.

### 2.7 Writing mechanics and idempotence

* Exact-size images: `dd if=<image> of=<partition> bs=1048576 conv=notrunc,fsync`.
* `--force` shorter image: write the image at 0, then
  `head -c <pad> /dev/zero | dd of=<partition> bs=1048576 seek=<image-size>
  oflag=seek_bytes conv=notrunc,fsync` — the stream length is exactly the
  padding, so nothing spills past the partition end. Expected digest is
  computed by hashing `<image>` followed by `<pad>` zero bytes.
* Every partition is read back whole (`sha256sum <partition>`) and compared.
* A partition whose current whole-partition digest already equals the
  expected digest is skipped (reported in the plan and log).
* A real run takes `/run/lock/skyward-dualboot.lock` with `flock -n`;
  `--dry-run` and `--dev-dir` do not create or take the lock or touch any
  host path.

### 2.8 Security / failure hygiene

* Preflight before write; never writes on slot ambiguity, SHA mismatch,
  missing image, oversized image, size mismatch without `--force`, or missing
  partition.
* No automatic rollback on write failure; it stops without rebooting and
  tells the operator to retry or use fastboot. (The Android restore set is
  itself the backup; the Debian boot set remains in Skyward's store.)
* State edits are atomic, sanity-checked and non-fatal; original left
  untouched on any failure.
* BCB writes are full 2048-byte read-back compared before rebooting; misc is
  only touched by the recovery-request script and explicit `--clear-bcb`.
* `--dev-dir` never calls `mount`, `umount`, `blockdev`, `lsblk`, `blkid`,
  `systemctl`, `reboot`, `flock`, `svc`, `setprop` or `fastboot`; tests prove
  this with failing PATH stubs.
* Image directory world-writable warning; SHA256SUMS is trusted only as a
  local root-owned manifest (documented).

## 3. Alignment with the Skyward `erhai` vendor_boot extension and packaging

* `build/pack/system.toml` uses `id = "debian"`; the state patch default is
  `debian` and only patches that id (warn + skip otherwise).
* The erhai extension (`skyward-ours`): `Store.vendor_boot`,
  `Saved.vendor_boot`, `Written.vendor_boot`; our patch removes `[written]`
  entirely (so its `vendor_boot` goes with it), preserves `[saved]`/`[store]`
  with their `vendor_boot` keys, and `skyward-status` compares `saved`/
  `written` entries for `boot`, `init_boot`, `vendor_boot` and `dtbo` when
  present. Test fixtures were updated to include these keys.
* Install layout requested by the lead: all scripts + common in `/usr/sbin/`,
  images in `/usr/share/erhai-dualboot/android/`; the staging directory is
  `build/scripts/android-backup/` and is what `build/scripts` ships.
* `skyward-backup-android` is included as the Android-side helper for
  refreshing the restore set after an OTA (the lead's optional ask).
* Reboot defaults: plain `systemctl reboot` for both Debian scripts; the BCB
  script exposes `--reboot-argument` only as an optional flag; the Android
  request helper defaults to recovery reboot with fallbacks, and
  `SKYWARD_REBOOT_CMD` overrides reboot for tests in all four scripts.
* Failure to mount metadata does not block the direct restore; images are
  written/verified and the script warns and reboots.

No changes are required to the lead's Skyward pack or Debian package beyond
copying the files/modes listed in §1 and placing the image set at the default
path. If the packaging chooses a different image path, pass `--from` or set
`SKYWARD_SYSTEM_ID` only if the system id changes.

## 4. Android restore set provenance

`build/los-images/` was extracted from `lineage24forerhai_payload.bin` (the
provided LineageOS 24 erhai payload) with `payload-dumper-go`. The payload
manifest (`DeltaArchiveManifest` protobuf) was parsed directly:
`magic=CrAU`, `version=2`, `manifest_len=163749`, `signature_len=267`,
`block_size=4096`, 45 partitions. For each of the four restore partitions the
manifest's `new_partition_info.size` and SHA-256 were compared with the
`build/los-images` file and the staged `android-backup` copy, and with the
staged `SHA256SUMS`:

| Partition | Manifest size | SHA-256 (manifest = los-images = staged) | Staged `SHA256SUMS` |
| --- | --- | --- | --- |
| `boot` | 100663296 | `b487848dcec2d901a131db660fd8838f7d076c02e6861570478fb3dbe945f850` | ok |
| `init_boot` | 8388608 | `5a8ee6f034228482586c89d6753d4881070cb15af9788f41b7d0cccfca6f5ced` | ok |
| `vendor_boot` | 100663296 | `5fdc2e9a0ef3289baa875b1d3fc76ff1c9816958e9629971c28a1e0eaeade7c6` | ok |
| `dtbo` | 25165824 | `23c5b7868cb1151e5281698f52af567f6a74c4d2807be6e85a990ba69cab0bb8` | ok |

`build/script-work/payload-verification.txt` (Appendix A) is the output of
`build/script-work/verify-payload-manifest.py`; `build/scripts/tests/test-backup-set.sh`
asserts the same sizes/digests, image magics, manifest shape and byte identity
with `build/los-images`. `build/los-images/` also holds `abl.img` and
`vbmeta*.img`; those are not in the restore set and are never written.

The images are whole-partition dumps from LineageOS 24, including the AVB
hash footers that `vbmeta`'s chain-partition description expects. They are
not re-signed; the bootloader is assumed unlocked (per project setup).
`dtbo` is the LineageOS 24 dtbo; Skyward keeps dtbo stock on erhai, so
restoring it is normally a no-op and it is optional.

## 5. Test evidence

Command (unprivileged, from the checkout):

```sh
cd build/scripts/tests
./run-tests.sh
```

Result: **748 checks, 0 failures**, seven suites, ~8 s wall clock on this
host. The lead independently ran the same suite and recorded the identical
859-line output at `build/scripts/tests-run.log`; our copy is
`build/script-work/test-output.txt` (byte-identical). Full output is
Appendix B.

| Suite | Checks | Focus |
| --- | --- | --- |
| `test-skyward-to-android.sh` | 214 | slot detection/refusal, dry-run, write+read-back, SHA refusal, sizes/`--force`, optional dtbo, state patch cases + new keys/comments, idempotence, reboot suppression/override, `--clear-bcb`, fallback image dir, logging, usage |
| `test-skyward-to-android-via-recovery.sh` | 99 | exact 2048-byte BCB layout and preservation, replacing requests, dry-run, idempotence, no-reboot, reboot-argument, reboot override/failure, missing/short misc, usage |
| `test-skyward-request-debian.sh` | 164 | Android helper BCB layout, ids, invalid input, dry-run, idempotence, replacing requests, `--reboot-mode`/override, `--misc`, root/usage |
| `test-skyward-backup-android.sh` | 87 | active-slot backup, per-copy SHA verify, SHA256SUMS, dry-run, `--force`, nested paths, slot variants, missing required/optional dtbo, round trip into restore |
| `test-skyward-status.sh` | 122 | Debian-in-slot vs Android-in-slot, stale/clear/saved-mismatch states, empty/bad/no backup set, slot variants, missing partitions, unavailable state, `--metadata-dir`, read-only tree hash, usage |
| `test-backup-set.sh` | 27 | payload-manifest sizes/digests, `sha256sum -c`, manifest shape, image magics, identity with `build/los-images` |
| `test-real-images.sh` | 35 | full restore/status/idempotence with the real 96/8/96/24 MiB images in real-size `--dev-dir` fixtures |

How the tests stay host-safe: every test uses `--dev-dir`/`--out` fixtures in
`mktemp` directories; `PATH` is prefixed with stubs for `systemctl`, `reboot`,
`mount`, `umount`, `blockdev`, `lsblk`, `blkid`, `flock`, `svc`, `setprop`
and `fastboot` that record any call and exit 99, and tests assert no calls.
Status tests hash the whole fixture tree before/after to prove read-only
behaviour. State patch failure is tested with an unwritable metadata
directory when unprivileged. Real-image tests use real-size temp fixtures and
the real staged images, then remove them.

Not covered (requires the tablet): UFS write behaviour, GPT `PARTFLAGS`
visibility under the mainline kernel, AVB/bootloader acceptance and actual
boot, mounting the real f2fs `metadata` partition, `/sdcard` access for the
backup helper, Android init's BCB handling on the installed ROM, Skyward's
own switch/state code, and whether the tablet boots Android afterwards.

## 6. Scope and safety compliance

* Writes were confined to `build/scripts/`, `build/scripts-report.md` and
  `build/script-work/`; `build/los-images/` was read-only (copied from, not
  modified). No files were written to `/dev`, `/metadata`, `/var/log`, `/run`
  or any real block device from this host.
* Every test ran against `--dev-dir`/`--out` fixtures with stubbed
  host-mutating commands; no test invoked `mount`, `umount`, `systemctl`,
  `reboot`, `blockdev`, `lsblk`, `blkid`, `flock`, `svc`, `setprop` or
  `fastboot`.
* Real-image restore tests wrote only temporary fixture files of the real
  sizes and removed them.
* The scripts' real-device paths (mounting `/metadata`, writing block
  devices, rebooting) are implemented and reviewed but not exercised here.

## 7. Integration checklist for packaging / device bring-up

Packaging (Debian rootfs):

1. Install `skyward-to-android`, `skyward-to-android-via-recovery`,
   `skyward-status`, `skyward-request-debian`, `skyward-backup-android` as
   `0755` in `/usr/sbin/`, and `skyward-switch-common.sh` as `0644` there.
2. Install `build/scripts/android-backup/*` (four images + `SHA256SUMS`) as
   `0644` in `/usr/share/erhai-dualboot/android/`, root-owned, directory not
   world-writable.
3. Confirm the Skyward Debian package's `system.toml` id is `debian` (it is)
   and that the installed Skyward rotates `vendor_boot` with `boot`/
   `init_boot` (the `skyward-ours` work does).
4. Optional: carry the two Android-side helpers to Android (KernelSU module
   or push from `/usr/sbin/`).

Device validation still needed before relying on it:

1. `skyward-status` on Debian: confirm `lsblk -dno PARTFLAGS`/`blkid` expose
   GPT bit 50 on `boot_a`/`boot_b`; otherwise use `--slot _a` (after
   verifying which slot the bootloader starts).
2. Compare real partition sizes with the restore images (expected: boot
   100663296, init_boot 8388608, vendor_boot 100663296, dtbo 25165824).
3. `skyward-to-android --dry-run` on Debian; then a real run; check read-back,
   reboot into Android, and `skyward-status` from Android/recovery showing
   consistent state (Skyward UI should show Android as installed and Debian
   available).
4. Confirm `/metadata` is f2fs-mountable read-write under the Debian kernel
   and that state is cleared; if not, check the warning path and the `STALE`
   status report.
5. Switch back to Debian through Skyward recovery (UI or
   `skyward-request-debian`) to confirm the round trip and that
   `saved`/`store` vendor_boot keys work with Skyward's switch.
6. If the BCB path is to be used, test under the mainline kernel and while
   Android is running; verify BCB preservation on the installed ROM's init,
   and the fallbacks (`--no-reboot` + `fastboot reboot recovery`,
   `--reboot-mode normal`).
7. Run `skyward-backup-android` on Android and verify `SHA256SUMS` and the
   copy to `/usr/share/erhai-dualboot/android/`; check `/sdcard` writability.
8. After any Android OTA, refresh the restore set; if `saved` hashes and the
   backup set disagree, `skyward-to-android` warns and Skyward's next switch
   to Android would use `saved` rather than the backup.

## 8. Caveats and residual risks

* **Not device-tested.** Everything here was verified on the host against
  fixtures and the real image bytes. Device behaviour (UFS, GPT flags,
  AVB/bootloader, f2fs, module loading, recovery) is not claimed.
* **Reliance on GPT bit 50 on mainline.** If the mainline kernel/udev does
  not expose `PARTFLAGS`/`blkid` flags, slot resolution needs `--slot`; the
  script never guesses.
* **State format evolution.** The patch is a text edit of Skyward's current
  toml layout, verified against toml 0.9.x serialization and the erhai
  vendor_boot extension (`Store`/`Saved`/`Written`). It preserves unknown
  keys, comments and sections, and refuses/skips rather than damaging a state
  it cannot sanity-check. A radical serialization change (e.g. inline tables
  for `written`/`switching` — already handled for top-level inline/dotted
  keys) or a `system` inline table would make it skip with a warning.
* **Metadata mount.** State patching requires f2fs support in the running
  Debian kernel. If the mount fails, boot restore still works; state may be
  stale until reconciled. `skyward-status` reports `STALE` and the script
  warns; do not hand-edit metadata blindly.
* **`saved` vs backup set.** If Skyward's saved Android set differs from the
  restore set (e.g. after an OTA without refreshing the backup), a later
  Skyward switch to Android can write the saved set. Refresh the backup after
  OTA; the warning appears during restore and `skyward-status` shows
  `saved-vs-backup: DIFFERS`.
* **BCB path under mainline.** May not work if Skyward recovery cannot start
  under the current kernel; it is deliberately secondary. Its default reboot
  is plain `systemctl reboot`; `--reboot-argument=recovery` is opt-in.
* **Android reboot-recovery BCB behaviour.** Current AOSP init preserves an
  existing BCB command/args on `reboot recovery`; older init may rewrite
  them. Fallbacks are documented (`--no-reboot` + `fastboot reboot recovery`,
  or `--reboot-mode normal`).
* **Images are not re-signed.** They are the LineageOS 24 payload's whole
  partitions, including AVB footers. Only restore a trusted backup set;
  `--force` never bypasses a SHA mismatch or an oversized image.
* **dtbo.** Restored from the backup set when present; stock on erhai, so
  normally a no-op. If you want dtbo never written, remove `dtbo.img` from the
  image directory (it is optional).
* **Inactive slot.** Scripts write only the only active slot (slot B on the
  reference device carries an older firmware chain and is not usable); they
  never change slot attributes or boot into B.
* **No Debian boot-set backup from Debian.** The Debian boot set stays in
  Skyward's store (`system.set`); the return path is Skyward recovery from
  Android (UI or `skyward-request-debian`), not these Debian scripts.
* **`--force`**, `--clear-bcb`, and `SKYWARD_REBOOT_CMD` are powerful; see the
  safety warnings in `README.md`.
* **Locking** is advisory (`flock` on `/run/lock/skyward-dualboot.lock`), and
  is skipped for `--dev-dir`; a host reboot clears `/run/lock`.
* **Host tests use GNU tools** (`sha256sum -c`, `truncate`, `od`, `find
  -print0`, `cmp -s` etc.); the shipped scripts themselves use base Debian
  tools and the Android helpers use toybox/BusyBox-compatible applets.

## Appendix A: payload provenance verification output

```text
payload:      /home/deepseekharness/debianforerhai/lineage24forerhai_payload.bin
header:       magic=b'CrAU' version=2 manifest_len=163749 signature_len=267
manifest:     block_size=4096 partitions=45

partition    manifest size manifest sha256      los size  staged size staged sha256    SHA256SUMS result
boot             100663296 b487848dcec2d901    100663296    100663296 b487848dcec2d901 ok         MATCH
init_boot          8388608 5a8ee6f034228482      8388608      8388608 5a8ee6f034228482 ok         MATCH
vendor_boot      100663296 5fdc2e9a0ef3289b    100663296    100663296 5fdc2e9a0ef3289b ok         MATCH
dtbo              25165824 23c5b7868cb1151e     25165824     25165824 23c5b7868cb1151e ok         MATCH

all four restore images match the payload manifest, build/los-images and SHA256SUMS: YES
```

## Appendix B: full test output (`tests/run-tests.sh`)

Command: `cd build/scripts/tests && ./run-tests.sh` (unprivileged; --dev-dir fixtures).
Runtime ~8 s; 748 checks, 0 failures. Byte-identical to `build/scripts/tests-run.log`.

```text

===== test-skyward-to-android.sh =====

== slot detection ==
ok   slot B: restore succeeds exit code
ok   slot B: boot_b gets backup boot
ok   slot B: init_boot_b gets backup init_boot
ok   slot B: vendor_boot_b gets backup vendor_boot
ok   slot B: dtbo_b gets backup dtbo
ok   slot B: boot_a untouched
ok   slot B: evidence is the slot fixture
ok   slot B: no host-mutating commands
ok   no slot evidence: refused exit code
ok   no slot evidence: explains why
ok   no slot evidence: nothing written
ok   no slot evidence: no host-mutating commands
ok   two active GPT slots: refused exit code
ok   two active GPT slots: explains ambiguity
ok   two active GPT slots: nothing written
ok   GPT vs slot file conflict: refused exit code
ok   GPT vs slot file conflict: explains conflict
ok   GPT vs slot file conflict: nothing written
ok   --slot disagreement: refused exit code
ok   --slot disagreement: explains conflict
ok   --slot disagreement: nothing written
ok   --slot fallback: restore succeeds exit code
ok   --slot fallback: writes slot B
ok   --slot fallback: evidence is --slot
ok   cmdline fallback: restore succeeds exit code
ok   cmdline fallback: writes slot B
ok   cmdline fallback: evidence is cmdline
ok   bootconfig fallback: restore succeeds exit code
ok   bootconfig fallback: writes slot A
ok   bootconfig fallback: evidence is cmdline
ok   malformed slot file: refused exit code
ok   malformed slot file: explains
ok   malformed slot file: nothing written
ok   malformed cmdline suffix: refused exit code
ok   malformed cmdline suffix: explains
ok   malformed cmdline suffix: nothing written
ok   unbootable other slot: restore succeeds exit code
ok   unbootable other slot: writes slot A
ok   unbootable other slot: reports state

== dry-run ==
ok   dry-run: succeeds exit code
ok   dry-run: no host-mutating commands
ok   dry-run: plans the boot write
ok   dry-run: plans the state patch
ok   dry-run: says nothing was written
ok   dry-run: partitions unchanged
ok   dry-run: state unchanged
ok   dry-run: no leftover temp state

== write, read-back and state patch ==
ok   restore: succeeds exit code
ok   restore: no host-mutating commands
ok   restore: boot_a equals backup boot.img
ok   restore: init_boot_a equals backup init_boot.img
ok   restore: vendor_boot_a equals backup vendor_boot.img
ok   restore: dtbo_a equals backup dtbo.img
ok   restore: slot B untouched
ok   restore: read-back verified before success
ok   restore: boot_a read-back matches backup digest
ok   restore: vendor_boot read-back verified
ok   restore: dtbo read-back verified
ok   restore: reports completion
ok   restore: state cleared message
ok   restore: state file mode preserved
ok   restore: occupied removed
ok   restore: [written] removed
ok   restore: [switching] removed
ok   restore: old written boot hash removed
ok   restore: old written vendor_boot hash removed
ok   restore: [system] id preserved
ok   restore: new vendor_boot key preserved
ok   restore: [system] vendor_boot hash preserved
ok   restore: [saved] preserved
ok   restore: saved boot hash preserved
ok   restore: saved vendor_boot hash preserved
ok   restore: [store] preserved
ok   restore: store vendor_boot size preserved
ok   restore: [store.area] preserved
ok   restore: [system.root] preserved
ok   restore: [system.set] preserved
ok   restore: comment preserved
ok   restore: no temp state left behind
ok   restore: log records the slot
ok   restore: log records the state patch
ok   idempotence: second run succeeds exit code
ok   idempotence: no host-mutating commands
ok   idempotence: reports boot already matches
ok   idempotence: skips the write
ok   idempotence: reports state already clear
ok   idempotence: partitions unchanged
ok   idempotence: state unchanged
ok   idempotence: log has both runs

== reboot handling (host-safe) ==
ok   dev-dir reboot: succeeds exit code
ok   dev-dir reboot: suppressed
ok   dev-dir reboot: no host-mutating commands
ok   reboot override: succeeds exit code
ok   reboot override: command ran
ok   reboot override: logs the command
ok   reboot override: no host-mutating commands
ok   reboot override failure: exit 5 exit code
ok   reboot override failure: explains images are safe
ok   reboot override failure: no host-mutating commands

== SHA256SUMS preflight ==
ok   SHA manifest mismatch: refused exit code
ok   SHA manifest mismatch: explains
ok   SHA manifest mismatch: nothing written
ok   SHA manifest missing entry: refused exit code
ok   SHA manifest missing entry: explains
ok   SHA manifest missing entry: nothing written
ok   corrupted image: refused exit code
ok   corrupted image: explains SHA mismatch
ok   corrupted image: nothing written
ok   missing SHA256SUMS: allowed exit code
ok   missing SHA256SUMS: warns
ok   missing SHA256SUMS: still writes and verifies
ok   missing image directory: refused exit code
ok   missing image directory: explains

== size handling and --force zero padding ==
ok   short image without --force: refused exit code
ok   short image without --force: explains size mismatch
ok   short image without --force: mentions --force
ok   short image without --force: nothing written
ok   short image with --force: succeeds exit code
ok   short image with --force: reports zero padding
ok   short image with --force: reports zero-padded read-back
ok   short image with --force: boot_a is image + zeros
ok   short image with --force: padding bytes are zero
ok   short image with --force: init_boot exact write
ok   short image with --force: vendor_boot exact write
ok   short image with --force: dtbo exact write
ok   padded second run: succeeds exit code
ok   padded second run: skips the write
ok   padded second run: mentions padding in plan
ok   padded second run: digest unchanged
ok   oversized image: refused even with --force exit code
ok   oversized image: explains
ok   oversized image: nothing written
ok   dtbo absent: restore succeeds exit code
ok   dtbo absent: says it is optional
ok   dtbo absent: says partition untouched
ok   dtbo absent: dtbo_a untouched
ok   dtbo absent: boot_a still restored
ok   dtbo absent: no dtbo read-back

== Skyward state handling ==
ok   other-id state: restore still succeeds exit code
ok   other-id state: warns about the id
ok   other-id state: notes state not updated
ok   other-id state: state untouched
ok   other-id state: occupied still present
ok   other-id state: [written] still present
ok   other-id state: [switching] still present
ok   other-id state: partitions restored
ok   --system-id override: succeeds exit code
ok   --system-id override: clears the state
ok   --system-id override: occupied cleared
ok   --system-id override: id preserved
ok   --system-id override: new key preserved
ok   no-id state: restore succeeds exit code
ok   no-id state: warns
ok   no-id state: state untouched
ok   no-id state: partitions restored
ok   already-clear state: succeeds exit code
ok   already-clear state: reported
ok   already-clear state: unchanged
ok   already-clear state: partitions restored
ok   --no-state: succeeds exit code
ok   --no-state: reports skip
ok   --no-state: state untouched
ok   --no-state: partitions restored
ok   absent metadata: succeeds exit code
ok   absent metadata: says nothing to patch
ok   absent metadata: partitions restored
ok   occupied-slot mismatch: succeeds exit code
ok   occupied-slot mismatch: warns
ok   occupied-slot mismatch: cleared
ok   saved-hash mismatch: succeeds exit code
ok   saved-hash mismatch: warns
ok   saved-hash mismatch: still clears state
ok   switching-only state: succeeds exit code
ok   switching-only state: plan notes switching
ok   switching-only state: [switching] removed
ok   switching-only state: [saved] preserved
ok   state patch failure: restore still succeeds exit code
ok   state patch failure: warns
ok   state patch failure: notes state not updated
ok   state patch failure: state untouched
ok   state patch failure: partitions restored
ok   state patch failure: no temp file left

== stale BCB handling and --clear-bcb ==
ok   stale BCB: restore succeeds exit code
ok   stale BCB: warns about pending command
ok   stale BCB: suggests --clear-bcb
ok   stale BCB: misc untouched without the flag
ok   --clear-bcb: restore succeeds exit code
ok   --clear-bcb: reports clear and verify
ok   --clear-bcb: verification message
ok   --clear-bcb: first 2048 bytes all zero
ok   --clear-bcb: bytes after 2048 preserved
ok   --clear-bcb: partitions restored
ok   --clear-bcb missing misc: refused exit code
ok   --clear-bcb missing misc: explains
ok   --clear-bcb missing misc: nothing written
ok   --clear-bcb dry-run: succeeds exit code
ok   --clear-bcb dry-run: plans the clear
ok   --clear-bcb dry-run: misc unchanged
ok   --clear-bcb dry-run: no host-mutating commands

== defaults, logging and usage ==
ok   installed fallback: succeeds exit code
ok   installed fallback: finds script-adjacent android-backup
ok   installed fallback: uses the fallback directory
ok   installed fallback: partitions restored
ok   installed fallback: no host-mutating commands
ok   env log file: succeeds exit code
ok   env log file: created
ok   env log file: records the slot
ok   usage: unknown option -> 1 exit code
ok   usage: mentions --help
ok   usage: bad --slot -> 1 exit code
ok   usage: explains bad slot
ok   usage: missing --dev-dir -> 1 exit code
ok   usage: --help -> 0 exit code
ok   usage: --help prints usage

test-skyward-to-android: 214 passed, 0 failed

===== test-skyward-to-android-via-recovery.sh =====

== write, layout and read-back ==
ok   BCB write: succeeds exit code
ok   BCB write: no host-mutating commands
ok   BCB write: reports writing
ok   BCB write: reports read-back verification
ok   BCB write: reports preserved fields
ok   BCB write: reports no reboot
ok   BCB write: command field starts with boot-recovery
ok   BCB write: command field NUL-padded through byte 31
ok   BCB write: recovery message begins at offset 64
ok   BCB write: recovery field NUL-padded through byte 831
ok   BCB write: status field (32..63) preserved
ok   BCB write: stage field (832..863) preserved
ok   BCB write: reserved field (864..2047) preserved
ok   BCB write: bytes after the 2048-byte BCB preserved
ok   BCB write: misc size unchanged
ok   BCB write: command field has no data past byte 32
ok   BCB write: log records the request

== dry-run ==
ok   dry-run: succeeds exit code
ok   dry-run: no host-mutating commands
ok   dry-run: shows the current empty BCB
ok   dry-run: plans the write
ok   dry-run: says misc was not written
ok   dry-run: misc unchanged
ok   dry-run: no write happened

== idempotence ==
ok   idempotence: second run succeeds exit code
ok   idempotence: reports already set
ok   idempotence: reports verified
ok   idempotence: misc unchanged
ok   idempotence: no host-mutating commands
ok   idempotence: command field starts with boot-recovery
ok   idempotence: command field NUL-padded through byte 31
ok   idempotence: recovery message begins at offset 64
ok   idempotence: recovery field NUL-padded through byte 831
ok   idempotence: status field (32..63) preserved
ok   idempotence: stage field (832..863) preserved
ok   idempotence: reserved field (864..2047) preserved
ok   idempotence: bytes after the 2048-byte BCB preserved
ok   dry-run on set BCB: succeeds exit code
ok   dry-run on set BCB: reports already set
ok   dry-run on set BCB: no reboot
ok   dry-run on set BCB: misc unchanged

== replacing another request ==
ok   replace other request: succeeds exit code
ok   replace other request: shows the old command
ok   replace other request: warns about replacement
ok   replace other request: command field starts with boot-recovery
ok   replace other request: command field NUL-padded through byte 31
ok   replace other request: recovery message begins at offset 64
ok   replace other request: recovery field NUL-padded through byte 831
ok   replace other request: status field (32..63) preserved
ok   replace other request: stage field (832..863) preserved
ok   replace other request: reserved field (864..2047) preserved
ok   replace other request: bytes after the 2048-byte BCB preserved
ok   replace other request: no host-mutating commands
ok   replace other args: succeeds exit code
ok   replace other args: no wrong-command warning
ok   replace other args: command field starts with boot-recovery
ok   replace other args: command field NUL-padded through byte 31
ok   replace other args: recovery message begins at offset 64
ok   replace other args: recovery field NUL-padded through byte 831
ok   replace other args: status field (32..63) preserved
ok   replace other args: stage field (832..863) preserved
ok   replace other args: reserved field (864..2047) preserved
ok   replace other args: bytes after the 2048-byte BCB preserved
ok   replace other args: shows old recovery message

== reboot handling ==
ok   dev-dir reboot: succeeds exit code
ok   dev-dir reboot: suppressed
ok   dev-dir reboot: no host-mutating commands
ok   --reboot-argument accepted: succeeds exit code
ok   --reboot-argument accepted: dev-dir suppresses reboot
ok   --reboot-argument accepted: no host-mutating commands
ok   reboot override: succeeds exit code
ok   reboot override: command ran
ok   reboot override: logs the command
ok   reboot override: no host-mutating commands
ok   reboot failure: exit 5 exit code
ok   reboot failure: explains BCB is safe
ok   reboot failure: command field starts with boot-recovery
ok   reboot failure: command field NUL-padded through byte 31
ok   reboot failure: recovery message begins at offset 64
ok   reboot failure: recovery field NUL-padded through byte 831
ok   reboot failure: status field (32..63) preserved
ok   reboot failure: stage field (832..863) preserved
ok   reboot failure: reserved field (864..2047) preserved
ok   reboot failure: bytes after the 2048-byte BCB preserved
ok   reboot failure: no host-mutating commands

== refusal paths and usage ==
ok   too-small misc: refused exit code
ok   too-small misc: explains
ok   too-small misc: misc unchanged
ok   too-small misc: no host-mutating commands
ok   missing misc: refused exit code
ok   missing misc: explains
ok   missing --dev-dir: usage error exit code
ok   missing --dev-dir: explains
ok   unknown option: usage error exit code
ok   unknown option: mentions --help
ok   unexpected argument: usage error exit code
ok   --help: exit 0 exit code
ok   --help: prints usage
ok   --help: documents the caveat

test-skyward-to-android-via-recovery: 99 passed, 0 failed

===== test-skyward-request-debian.sh =====

== default id and BCB layout ==
ok   request: succeeds exit code
ok   request: no host-mutating commands
ok   request: reports the misc node
ok   request: reports old empty BCB
ok   request: reports write
ok   request: reports verified write
ok   request: reports preserved fields
ok   request: reports no reboot
ok   request: prints manual reboot options
ok   request: command field starts with boot-recovery
ok   request: command field NUL-padded through byte 31
ok   request: recovery message begins at offset 64
ok   request: recovery field NUL-padded through byte 831
ok   request: status field (32..63) preserved
ok   request: stage field (832..863) preserved
ok   request: reserved field (864..2047) preserved
ok   request: bytes after the 2048-byte BCB preserved
ok   request: misc size unchanged

== --id ==
ok   --id custom: succeeds exit code
ok   --id custom: plans the custom request
ok   --id custom: command field starts with boot-recovery
ok   --id custom: command field NUL-padded through byte 31
ok   --id custom: recovery message begins at offset 64
ok   --id custom: recovery field NUL-padded through byte 831
ok   --id custom: status field (32..63) preserved
ok   --id custom: stage field (832..863) preserved
ok   --id custom: reserved field (864..2047) preserved
ok   --id custom: bytes after the 2048-byte BCB preserved
ok   --id custom: no host-mutating commands
ok   --id with allowed punctuation: succeeds exit code
ok   --id with allowed punctuation: command field starts with boot-recovery
ok   --id with allowed punctuation: command field NUL-padded through byte 31
ok   --id with allowed punctuation: recovery message begins at offset 64
ok   --id with allowed punctuation: recovery field NUL-padded through byte 831
ok   --id with allowed punctuation: status field (32..63) preserved
ok   --id with allowed punctuation: stage field (832..863) preserved
ok   --id with allowed punctuation: reserved field (864..2047) preserved
ok   --id with allowed punctuation: bytes after the 2048-byte BCB preserved
ok   invalid --id 'installed': refused exit code
ok   invalid --id 'installed': misc unchanged
ok   invalid --id 'bad id': refused exit code
ok   invalid --id 'bad id': misc unchanged
ok   invalid --id 'semi;colon': refused exit code
ok   invalid --id 'semi;colon': misc unchanged
ok   invalid --id 'slash/id': refused exit code
ok   invalid --id 'slash/id': misc unchanged
ok   invalid --id '': refused exit code
ok   invalid --id '': misc unchanged
ok   --id without value: refused exit code
ok   --id without value: explains
ok   --id without value: no host-mutating commands

== dry-run ==
ok   dry-run: succeeds exit code
ok   dry-run: no host-mutating commands
ok   dry-run: shows current empty BCB
ok   dry-run: plans the write
ok   dry-run: says no write or reboot
ok   dry-run: misc unchanged
ok   dry-run: command field still empty

== idempotence ==
ok   idempotence: second run succeeds exit code
ok   idempotence: reports already set
ok   idempotence: reports verified
ok   idempotence: reports already set and verified
ok   idempotence: misc unchanged
ok   idempotence: no host-mutating commands
ok   idempotence: command field starts with boot-recovery
ok   idempotence: command field NUL-padded through byte 31
ok   idempotence: recovery message begins at offset 64
ok   idempotence: recovery field NUL-padded through byte 831
ok   idempotence: status field (32..63) preserved
ok   idempotence: stage field (832..863) preserved
ok   idempotence: reserved field (864..2047) preserved
ok   idempotence: bytes after the 2048-byte BCB preserved
ok   dry-run on set BCB: succeeds exit code
ok   dry-run on set BCB: reports already set
ok   dry-run on set BCB: no reboot
ok   dry-run on set BCB: misc unchanged

== replacing an existing request ==
ok   replace old command: succeeds exit code
ok   replace old command: shows the old request
ok   replace old command: says it replaces it
ok   replace old command: command field starts with boot-recovery
ok   replace old command: command field NUL-padded through byte 31
ok   replace old command: recovery message begins at offset 64
ok   replace old command: recovery field NUL-padded through byte 831
ok   replace old command: status field (32..63) preserved
ok   replace old command: stage field (832..863) preserved
ok   replace old command: reserved field (864..2047) preserved
ok   replace old command: bytes after the 2048-byte BCB preserved
ok   replace old command: no host-mutating commands
ok   replace old args: succeeds exit code
ok   replace old args: shows old recovery message
ok   replace old args: no wrong-command note
ok   replace old args: command field starts with boot-recovery
ok   replace old args: command field NUL-padded through byte 31
ok   replace old args: recovery message begins at offset 64
ok   replace old args: recovery field NUL-padded through byte 831
ok   replace old args: status field (32..63) preserved
ok   replace old args: stage field (832..863) preserved
ok   replace old args: reserved field (864..2047) preserved
ok   replace old args: bytes after the 2048-byte BCB preserved

== reboot handling ==
ok   dev-dir reboot: succeeds exit code
ok   dev-dir reboot: suppressed
ok   dev-dir reboot: no host-mutating commands
ok   dev-dir reboot: command field starts with boot-recovery
ok   dev-dir reboot: command field NUL-padded through byte 31
ok   dev-dir reboot: recovery message begins at offset 64
ok   dev-dir reboot: recovery field NUL-padded through byte 831
ok   dev-dir reboot: status field (32..63) preserved
ok   dev-dir reboot: stage field (832..863) preserved
ok   dev-dir reboot: reserved field (864..2047) preserved
ok   dev-dir reboot: bytes after the 2048-byte BCB preserved
ok   reboot override: succeeds exit code
ok   reboot override: command ran
ok   reboot override: logs the command
ok   reboot override: no host-mutating commands
ok   --reboot-mode normal: succeeds exit code
ok   --reboot-mode normal: command ran
ok   --reboot-mode normal: command field starts with boot-recovery
ok   --reboot-mode normal: command field NUL-padded through byte 31
ok   --reboot-mode normal: recovery message begins at offset 64
ok   --reboot-mode normal: recovery field NUL-padded through byte 831
ok   --reboot-mode normal: status field (32..63) preserved
ok   --reboot-mode normal: stage field (832..863) preserved
ok   --reboot-mode normal: reserved field (864..2047) preserved
ok   --reboot-mode normal: bytes after the 2048-byte BCB preserved
ok   --reboot-mode sideways: refused exit code
ok   --reboot-mode sideways: explains
ok   --reboot-mode sideways: misc unchanged
ok   reboot failure: exit 5 exit code
ok   reboot failure: explains BCB is safe
ok   reboot failure: command field starts with boot-recovery
ok   reboot failure: command field NUL-padded through byte 31
ok   reboot failure: recovery message begins at offset 64
ok   reboot failure: recovery field NUL-padded through byte 831
ok   reboot failure: status field (32..63) preserved
ok   reboot failure: stage field (832..863) preserved
ok   reboot failure: reserved field (864..2047) preserved
ok   reboot failure: bytes after the 2048-byte BCB preserved
ok   reboot failure: no host-mutating commands

== fixtures, refusal paths and usage ==
ok   --misc override: succeeds exit code
ok   --misc override: command field starts with boot-recovery
ok   --misc override: command field NUL-padded through byte 31
ok   --misc override: recovery message begins at offset 64
ok   --misc override: recovery field NUL-padded through byte 831
ok   --misc override: status field (32..63) preserved
ok   --misc override: stage field (832..863) preserved
ok   --misc override: reserved field (864..2047) preserved
ok   --misc override: bytes after the 2048-byte BCB preserved
ok   --misc override: dev-dir misc not created
ok   missing misc: refused exit code
ok   missing misc: explains
ok   too-small misc: refused exit code
ok   too-small misc: explains short read
ok   too-small misc: misc unchanged
ok   missing --dev-dir: usage error exit code
ok   missing --dev-dir: explains
ok   non-root without fixtures: refused exit code
ok   non-root without fixtures: explains root requirement
ok   non-root without fixtures: no host-mutating commands
ok   unknown option: usage error exit code
ok   unknown option: mentions --help
ok   unexpected argument: usage error exit code
ok   --help: exit 0 exit code
ok   --help: prints usage
ok   --help: documents the --id request

test-skyward-request-debian: 164 passed, 0 failed

===== test-skyward-backup-android.sh =====

== back up the active slot ==
ok   backup: succeeds exit code
ok   backup: no host-mutating commands
ok   backup: source partitions untouched
ok   backup: reports slot from fixture
ok   backup: reports the output directory
ok   backup: reports boot copy
ok   backup: reports init_boot copy
ok   backup: reports vendor_boot copy
ok   backup: reports dtbo copy
ok   backup: reports completion
ok   backup: explains the next step
ok   backup: directory contains exactly 5 files
ok   backup: boot.img bytes equal source
ok   backup: boot.img SHA-256 equals source
ok   backup: init_boot.img bytes equal source
ok   backup: init_boot.img SHA-256 equals source
ok   backup: vendor_boot.img bytes equal source
ok   backup: vendor_boot.img SHA-256 equals source
ok   backup: dtbo.img bytes equal source
ok   backup: dtbo.img SHA-256 equals source
ok   backup: SHA256SUMS bytes equal the backup set manifest
ok   backup: SHA256SUMS verifies
ok   backup: no SHA256SUMS temp left beside output

== dry-run ==
ok   dry-run: succeeds exit code
ok   dry-run: no host-mutating commands
ok   dry-run: plans boot
ok   dry-run: plans init_boot
ok   dry-run: plans vendor_boot
ok   dry-run: plans dtbo
ok   dry-run: says nothing written
ok   dry-run: output directory not created

== existing output and --force ==
ok   existing output without --force: refused exit code
ok   existing output: explains
ok   existing output: left untouched
ok   existing output: no host-mutating commands
ok   existing output with --force: succeeds exit code
ok   --force: reports replacement
ok   --force: old file removed
ok   --force: backup installed
ok   --force: SHA256SUMS installed

== nested output path and side effects ==
ok   nested output: succeeds exit code
ok   nested output: reports completion
ok   nested output: images installed

== slot variants ==
ok   slot B: succeeds exit code
ok   slot B: evidence is the fixture
ok   slot B: backed up boot_b
ok   slot B: boot.img equals backup
ok   slot B: SHA256SUMS verifies
ok   --slot conflict: refused exit code
ok   --slot conflict: explains
ok   --slot conflict: no output directory
ok   --slot conflict: no host-mutating commands
ok   no slot evidence: refused exit code
ok   no slot evidence: explains
ok   no slot evidence: no output directory
ok   --slot fallback: succeeds exit code
ok   --slot fallback: evidence is --slot
ok   --slot fallback: backup installed

== missing partitions ==
ok   missing vendor_boot: refused exit code
ok   missing vendor_boot: explains
ok   missing vendor_boot: no output directory
ok   missing vendor_boot: no host-mutating commands
ok   missing dtbo: succeeds exit code
ok   missing dtbo: reports optional
ok   missing dtbo: no dtbo.img
ok   missing dtbo: SHA256SUMS has 3 lines
ok   missing dtbo: SHA256SUMS verifies

== round trip: restored from a freshly backed-up set ==
ok   round trip: restore from fresh backup succeeds exit code
ok   round trip: no host-mutating commands
ok   round trip: boot read-back verified
ok   round trip: state absent handled
ok   round trip: boot_a equals backup
ok   round trip: vendor_boot_a equals backup
ok   round trip: dtbo_a equals backup

== refusal paths and usage ==
ok   non-root without fixtures: refused exit code
ok   non-root without fixtures: explains root requirement
ok   non-root without fixtures: no output
ok   non-root without fixtures: no host-mutating commands
ok   empty --out: usage error exit code
ok   empty --out: explains
ok   bad --slot: usage error exit code
ok   missing --dev-dir: usage error exit code
ok   unknown option: usage error exit code
ok   unknown option: mentions --help
ok   --help: exit 0 exit code
ok   --help: prints usage
ok   --help: documents refreshing the restore set

test-skyward-backup-android: 87 passed, 0 failed

===== test-skyward-status.sh =====

== Debian in the slot: markers, state and consistency ==
ok   debian: status succeeds exit code
ok   debian: no host-mutating commands
ok   debian: read-only (dev tree unchanged)
ok   debian: read-only (backup store unchanged)
ok   debian: title says read-only
ok   debian: reports GPT evidence
ok   debian: active slot from GPT
ok   debian: boot hash and marker
ok   debian: boot cmdline and mainline hint
ok   debian: boot differs from backup
ok   debian: init_boot differs from backup
ok   debian: vendor_boot marker
ok   debian: vendor_boot differs from backup
ok   debian: dtbo marker and mismatch
ok   debian: overall set differs
ok   debian: backup set path
ok   debian: manifest ok
ok   debian: backup image digest
ok   debian: state path
ok   debian: occupied shown
ok   debian: system table shown
ok   debian: new vendor_boot key shown
ok   debian: saved table shown
ok   debian: written table shown
ok   debian: switching absent
ok   debian: store sizes shown
ok   debian: written matches partitions
ok   debian: saved matches backup
ok   debian: state says other system occupies slot
ok   debian: consistent with Debian in slot
ok   debian: reads misc BCB
ok   debian: reports no writes

== Android in the slot with stale Skyward state ==
ok   stale: status succeeds exit code
ok   stale: no host-mutating commands
ok   stale: read-only (dev tree unchanged)
ok   stale: Android boot matches backup
ok   stale: Android init_boot matches backup
ok   stale: vendor_boot marker and match
ok   stale: vendor_boot matches backup
ok   stale: dtbo matches backup
ok   stale: overall Android set matches
ok   stale: written hashes mismatch
ok   stale: saved matches backup
ok   stale: state still says other system
ok   stale: verdict flags stale state
ok   stale: suggests skyward-to-android

== Clear state with Android in the slot ==
ok   clear: status succeeds exit code
ok   clear: read-only (dev tree unchanged)
ok   clear: occupied absent
ok   clear: written absent
ok   clear: switching absent
ok   clear: written verdict absent
ok   clear: state says installed system
ok   clear: consistent verdict
ok   clear: overall set matches
ok   clear: saved matches backup

== State saved-hash mismatch, empty and bad backup sets ==
ok   saved-mismatch: status succeeds exit code
ok   saved-mismatch: written still matches
ok   saved-mismatch: saved differs
ok   empty store: status succeeds exit code
ok   empty store: no host-mutating commands
ok   empty store: names the directory
ok   empty store: reports missing boot image
ok   empty store: partition comparison says MISSING
ok   empty store: overall unknown
ok   empty store: saved comparison unavailable
ok   empty store: state comparison cannot run
ok   bad manifest: status succeeds exit code
ok   bad manifest: no host-mutating commands
ok   bad manifest: flags SHA256SUMS mismatch
ok   bad manifest: flags the image line
ok   bad manifest: explains the mismatch
ok   bad manifest: partition comparison still matches image bytes
ok   bad manifest: Android set still matches bytes
ok   no store: status succeeds exit code
ok   no store: no host-mutating commands
ok   no store: reports not found
ok   no store: partition comparison says no backup set
ok   no store: state comparison cannot run
ok   --from alias: status succeeds exit code
ok   --from alias: names the backup set
ok   missing --store: usage error exit code
ok   missing --store: explains

== Slot evidence variants ==
ok   cmdline: status succeeds exit code
ok   cmdline: evidence line
ok   cmdline: active slot from cmdline
ok   cmdline: no GPT flags line
ok   slot file: status succeeds exit code
ok   slot file: evidence line
ok   slot file: active slot from fixture
ok   slot file: boot_b matches backup
ok   --slot fallback: status succeeds exit code
ok   --slot fallback: evidence line
ok   --slot fallback: active slot from option
ok   --slot conflict: refused exit code
ok   --slot conflict: explains
ok   no slot evidence: refused exit code
ok   no slot evidence: explains
ok   two active slots: refused exit code
ok   two active slots: explains
ok   unbootable other slot: status succeeds exit code
ok   unbootable other slot: reports state
ok   unbootable other slot: picks A

== Missing partitions, unavailable state, usage ==
ok   missing vendor_boot: status exits 3 exit code
ok   missing vendor_boot: marks MISSING
ok   missing vendor_boot: explains at end
ok   missing dtbo: status succeeds exit code
ok   missing dtbo: optional note
ok   missing dtbo: Android set still matches
ok   unavailable state: status succeeds exit code
ok   unavailable state: says so
ok   unavailable state: no state-vs lines
ok   --metadata-dir: status succeeds exit code
ok   --metadata-dir: state path is the override
ok   --metadata-dir: occupied read
ok   unknown option: usage error exit code
ok   unknown option: mentions --help
ok   missing --dev-dir: usage error exit code
ok   bad --slot: usage error exit code
ok   --help: exit 0 exit code
ok   --help: prints usage
ok   --help: says read-only

test-skyward-status: 122 passed, 0 failed

===== test-backup-set.sh =====

== staged Android restore set ==
ok   backup directory exists
ok   SHA256SUMS exists
ok   backup directory file count
ok   backup directory is sorted/documented set
ok   SHA256SUMS verifies with sha256sum -c
ok   sha256sum -c: boot.img OK
ok   sha256sum -c: init_boot.img OK
ok   sha256sum -c: vendor_boot.img OK
ok   sha256sum -c: dtbo.img OK
ok   SHA256SUMS line count
ok   SHA256SUMS format (sha256sum default, 4 known names)
ok   boot.img size
ok   init_boot.img size
ok   vendor_boot.img size
ok   dtbo.img size
ok   boot.img SHA-256 (payload manifest)
ok   init_boot.img SHA-256 (payload manifest)
ok   vendor_boot.img SHA-256 (payload manifest)
ok   dtbo.img SHA-256 (payload manifest)
ok   boot.img magic ANDROID!
ok   init_boot.img magic ANDROID!
ok   vendor_boot.img magic VNDRBOOT
ok   dtbo.img magic d7b7ab1e
ok   boot.img identical to build/los-images/boot.img
ok   init_boot.img identical to build/los-images/init_boot.img
ok   vendor_boot.img identical to build/los-images/vendor_boot.img
ok   dtbo.img identical to build/los-images/dtbo.img

test-backup-set: 27 passed, 0 failed

===== test-real-images.sh =====

== real restore set through a full --dev-dir restore ==
ok   real restore: succeeds exit code
ok   real restore: no host-mutating commands
ok   real restore: no warnings
ok   real restore: boot_a equals real boot.img
ok   real restore: init_boot_a equals real init_boot.img
ok   real restore: vendor_boot_a equals real vendor_boot.img
ok   real restore: dtbo_a equals real dtbo.img
ok   real restore: boot_a bytes equal boot.img
ok   real restore: vendor_boot_a bytes equal vendor_boot.img
ok   real restore: read-back verified
ok   real restore: state cleared
ok   real restore: occupied removed
ok   real restore: [written] removed
ok   real restore: [switching] removed
ok   real restore: saved hashes preserved
ok   real restore: saved init_boot preserved
ok   real restore: system id preserved
ok   real restore: new vendor_boot key preserved

== status after the real restore ==
ok   real status: succeeds exit code
ok   real status: no host-mutating commands
ok   real status: boot marker and match
ok   real status: boot matches backup
ok   real status: init_boot matches backup
ok   real status: init_boot backup match
ok   real status: vendor_boot marker and match
ok   real status: vendor_boot backup match
ok   real status: dtbo marker and match
ok   real status: overall set matches
ok   real status: saved vs backup matches
ok   real status: state and partitions consistent
ok   real status: occupied absent

== idempotence at real sizes ==
ok   real idempotence: second run succeeds exit code
ok   real idempotence: boot already matches
ok   real idempotence: state already clear
ok   real idempotence: state unchanged

test-real-images: 35 passed, 0 failed

===== summary =====
ALL TEST FILES PASSED
```

---

## Addendum (2026-12-24, after first on-device tests): custom Android boot set and GPU diagnostics

- `skyward-to-android` gained `--from-store`, `--store`-auto, `--no-store`,
  `--userdata PATH`, and the `/usr/share/erhai-dualboot/android-custom/`
  overlay folder. Resolution: `--from` → `--from-store` → custom overlay →
  auto Skyward store → bundled set. A custom `boot.img` alone works over the
  bundled init_boot/vendor_boot/dtbo; the merged set gets a fresh SHA256SUMS.
- New `skyward-store-extract` (Python 3): reads `[saved]`/`[store]` from
  `/metadata/skyward/systems.toml`, verifies the AREA header at the store's
  userdata extents, extracts boot/init_boot/vendor_boot, checks each against
  the state's saved SHA-256, and emits a `--from` directory. `--userdata PATH`
  allows a userdata image dump.
- This addresses custom kernels lost by the old default (bundled stock boot):
  Skyward's own switch saves the installed Android set (including a custom
  boot.img); the store fetch now uses it; or the user supplies a custom set
  via the custom folder/`--from` from `skyward-backup-android`.
- New `erhai-gpu-diag` collector (root) for GPU/DRM/firmware/Mesa logs and
  user-session GL/EGL/VA probes.
- New tests: custom overlay in `test-skyward-to-android.sh` (226 checks) and
  `test-skyward-store-extract.sh` (21 checks); total 781 checks / 0 failed
  across 8 test files. `--from-store` is exercised through `--dev-dir` with a
  synthetic store entry; a real userdata extraction was not possible on this
  host (no device).
- Rootfs rebuilt with the new scripts + `/usr/share/erhai-dualboot/android-custom/`;
  verify_rootfs.py 60/60; QEMU boot OK; package 19/19.

### Addendum 2: GPU root cause and Mesa A830 chip-ID patch

- GPU log (`gpudebugging.txt`) proved the kernel GPU stack is working:
  `/dev/dri/{card0,renderD128}`, `adreno` + `adreno_gmu` bound, `msm_dpu`
  1.13.0, `gen80000_{sqe,gmu,aqe}` loaded, `gpucc_eliza`/`dispcc_eliza` loaded,
  no GPU probe/firmware errors.
- Mesa 26.1.6's table has `0xffff44050000` (no-speedbin wildcard) and
  `0x44050001` (KGSL); kernel reports `0xE844050001` (speedbin `0xE8` in high
  32 bits). Neither matches -> GL/EGL `llvmpipe`/`kms_swrast`, Turnip
  `VK_ERROR_INCOMPATIBLE_DRIVER`. Mesa main added `0xffff44050001`
  ("Add chip-id support for A830v1", 26.3.0).
- New `erhai-mesa-a830-fix` replaces the single 8-byte ID in
  `libvulkan_freedreno.so` and `libgallium-26.1.6-1~bpo13+1.so`, with backup,
  `--check`, `--revert`, and exact-pattern refusal. Tested on rootfs libs:
  old count 1 -> new count 1; backup/revert verified. Not yet tested on
  device; fallback is a Mesa 26.3 stack.
- Rootfs rebuilt with the patch tool installed; verify_rootfs 61/61.

### Addendum 3: Bluetooth diagnostics

- `gpudebugging.txt` shows kernel BT/QCA works: `hci0` wcn7860, QCA product
  `0x21`, `qca/gngbtfw20.mbn` + `gngbtnv20.bin` downloaded, "QCA setup on UART
  is completed"; `BT_QCA`/`BT_HCIUART` are built-in and the firmware is from
  the Ubuntu overlay. The visible failure is `erhai-bt-address.service`
  (`Give this tablet's Bluetooth controller its address`), not a missing
  driver.
- New `erhai-bt-diag` (root) collects BT kernel/BlueZ/unit/address/rfkill
  state; new `release/evidence/BT-DIAG.md` records the analysis and the manual
  `erhai-bt-address --apply` + `bluetoothctl` steps. Awaiting user logs before
  changing units/BlueZ; no BT fix is claimed yet. Rootfs image unchanged
  (`f8c3ebce…`); `erhai-bt-diag` is in `release/erhai-dualboot-scripts/`.


### Addendum 4: Bluetooth root cause and Python 3.13 fix

- `erhai-bt-diag.txt` pinned it down: `erhai-bt-address` failed with
  `bind(): wrong format`; address file is valid (`AA:BB:CC:DD:EE:FF`, derived
  from UFS serial), rfkill unblocked, BlueZ 5.82 active, hci0 present.
- Cause: `erhai-bt-address` binds the HCI management control channel with
  `socket.bind((0xffff, 3))`, valid on Ubuntu's Python 3.14 but rejected by
  Debian 13's Python 3.13 (`BTPROTO_HCI` bind accepts only a 1-tuple there,
  and that is the raw channel). The tool reported this as "management
  interface unreachable".
- Fix: keep the tuple bind first; on the exact 3.13 "wrong format" fallback
  to `libc.bind()` with `struct sockaddr_hci` (AF_BLUETOOTH, HCI_DEV_NONE,
  HCI_CHANNEL_CONTROL). Verified with both rootfs Pythons via
  `verify/test-bt-address-bind.sh` (3.13.5 and 3.14.4: Management bind OK).
- New rootfs `0b55198a…` contains fixed `/usr/sbin/erhai-bt-address` and
  `/usr/sbin/erhai-bt-diag`; verify_rootfs 63/63; package 19/19; QEMU OK;
  new zip `1cf7fd73…`. Hotfix file also in
  `release/erhai-dualboot-scripts/erhai-bt-address`; no driver dump needed.

### Addendum 5: 40-feature compatibility collector/analyzer + static gap study

- New `erhai-hw-diag` (root, read-only; 40 feature probes across the Ubuntu
  support table; writes facts/raw/report/tar; invokes erhai-gpu-diag/
  erhai-bt-diag) and `erhai-compat-report` (matrix verdict classifier:
  FAIL/PARTIAL/EXPECTED-PARTIAL/MANUAL/OK/UBUNTU-ONLY/EXPECTED-LIMIT/OPTIONAL;
  `--fail-on-incompatible`).
- New `build/compat/matrix.json` (40 features, expected status, portability,
  manual flag, patch hints) installed at `/usr/share/erhai-dualboot/compat/`.
- New `test-erhai-compat-report.sh`: 39 checks (synthetic 40-feature facts,
  exact counts, all verdict classes, fail-on-incompatible, errors, CLI, quick
  host collection); full suite 820 checks / 9 files.
- Static Ubuntu-vs-Debian gap study: `build/compat/ubuntu-vs-debian-gap.md` and
  `ubuntu-debian-package-diff.txt` (kernel/DTB/modules/firmware at parity; 369/404
  erhai payload paths hand-ported; userspace gaps: GPU A830 ID now pre-applied,
  camera IPA, GStreamer VA decode, GNOME 48 vs 50 patches, optional Waydroid).
- Final rootfs pre-applies the Mesa A830 wildcard patch (backup retained);
  verify_rootfs 67/67; package 19/19; QEMU login; rootfs `c7462de3…8d82`, zip
  `8f5c9f8c…8543`; release 70/70. On-device compatibility run pending.

### Addendum 6: default --force, first-run probe fixes, SSC sensor hardening

- `skyward-to-android`: `--force` (zero-pad shorter images) is now the
  **default**; new `--no-force` restores exact-size refusal. Oversized images
  and SHA mismatches are still refused. Tests `test-skyward-to-android.sh` 232
  (was 226); full suite 826 checks / 9 files.
- First `erhai-hw-diag` run (`erhjaidiag_1/`): probe bugs fixed — Vulkan GPU1
  llvmpipe no longer marks GPU failed (GPU0 Adreno/Turnip OK); sysfs
  `connected\n` strip (display); Bluetooth parsed from `bluetoothctl`
  (controller AA:BB:CC:DD:EE:FF, already working); `Battery\n` strip; boot
  by-name absence no longer a gap; USB keyboard no longer counted as pogo
  keyboard (unknown until cover attached). Video `vah264dec/vah265dec/vavp9dec`
  now register after the Mesa fix; camera nodes/Snapshot/libcamera present.
- Real gap: SSC sensors. `erhai-sensors-import-persist`/`erhai-sensors-gate`
  failed; `iio-sensor-proxy` inactive. Hardened helper (persist fallbacks,
  `--force`, `/run` log), importer (in-tree symlinks, one-level layout, tolerant
  socinfo), unit ordering; collector captures unit journals/persist state.
  New `verify/test-sensor-import.sh` 15 checks; evidence `SENSORS-FIX.md`.
- `erhai-physical-platform` VM-identity failure is separate (early initramfs
  correction not ported); not in the 40-row table.
- Rootfs `f9a04f77…6ef7` (68/68), zip `95465d67…bb7b` (2,342,268,661 B),
  package 19/19, QEMU login; release 75/75.

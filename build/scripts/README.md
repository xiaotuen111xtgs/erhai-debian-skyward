# Debian ↔ Android switching on erhai with Skyward

Switch scripts for the OnePlus Pad 2 Pro (erhai, OPD2413) running a Skyward
dual boot: Android (LineageOS 24 + RestlessOS GSI) in the phone's own
partition slot, Debian 13 installed as Skyward's second system in userdata.

Skyward on erhai rotates the active slot's **boot, init_boot and vendor_boot**
(the mainline erhai DTB lives in `vendor_boot`; `dtbo` stays stock). The
Android restore set in `android-backup/` therefore carries `boot.img`,
`init_boot.img`, `vendor_boot.img` and `dtbo.img`; `dtbo` is optional in the
image directory and is written when present.

By default `skyward-to-android` **auto-detects the Android boot set Skyward
saved in its userdata store** when switching to Debian (`[saved]`/`[store]`
in `/metadata/skyward/systems.toml`), extracts it from the raw userdata area
and verifies it against the saved SHA-256 hashes. `android-backup/` is the
bundled last-resort stock set, used only when Skyward has no saved set (or
explicitly with `--no-store`/`--allow-bundled`/`--from`).

From Debian the active slot runs the mainline kernel. erhai's recovery mode
boots the active slot's kernel with the recovery ramdisk, so Skyward recovery
may not start under that kernel. The reliable way back is therefore
**`skyward-to-android`**: it writes the saved Android boot set directly into
the active slot, verifies the read-back, clears Skyward's "the other system
occupies this slot" state and reboots. The Skyward-native BCB request
(`skyward-to-android-via-recovery`) is kept for when Skyward can start here.
The Android side has two small helpers: request a switch to Debian, and
refresh the Android restore set.

## Files

| Path | Runs on | Purpose |
| --- | --- | --- |
| `skyward-to-android` | Debian (root) | **Primary** Debian → Android: restore boot/init_boot/vendor_boot/dtbo to the active slot, verify, patch Skyward state, reboot |
| `skyward-store-extract` | Debian (root, Python 3) | Read Skyward's saved Android boot set from the `[saved]`/`[store]` userdata extents, verify the AREA header/id/size and saved SHA-256, write a `--from` directory |
| `skyward-to-android-via-recovery` | Debian (root) | Alternative: write `boot-recovery` + `--switch_system=installed` to misc and reboot into Skyward recovery |
| `skyward-status` | Debian (root for real partitions) | Read-only report: active slot, partition hashes/markers, Skyward state, backup set, misc BCB |
| `skyward-request-debian` | Android (adb root / KernelSU) | Android helper: write `boot-recovery` + `--switch_system=debian` (or `--id ID`) to misc and reboot into recovery |
| `skyward-backup-android` | Android (adb root / KernelSU) | Android helper: refresh the Android restore set from the active slot, with `SHA256SUMS` |
| `skyward-switch-common.sh` | sourced by the Debian scripts | Shared slot/partition/SHA-256/state/BCB/reboot helpers |
| `android-backup/` | Debian image staging | `boot.img`, `init_boot.img`, `vendor_boot.img`, `dtbo.img`, `SHA256SUMS` (the Android restore set extracted from the LineageOS 24 payload) |
| `tests/` | Debian host (unprivileged) | `--dev-dir` self-tests, `run-tests.sh`, fixture library |

`skyward-request-debian` and `skyward-backup-android` use
`#!/system/bin/sh` and are meant for Android. Debian packaging can still
install them under `/usr/sbin/` (as the source of `adb push`), or put them in
an Android KernelSU module; run them with `sh` if the executable bit is lost.

## Install layout

The rootfs/zip packaging installs everything from `build/scripts/` as:

```
/usr/sbin/skyward-to-android                 0755
/usr/sbin/skyward-to-android-via-recovery    0755
/usr/sbin/skyward-status                     0755
/usr/sbin/skyward-store-extract              0755   Python 3 helper
/usr/sbin/skyward-request-debian             0755   Android-side helper
/usr/sbin/skyward-backup-android             0755   Android-side helper
/usr/sbin/skyward-switch-common.sh           0644
/usr/share/erhai-dualboot/android/boot.img         0644
/usr/share/erhai-dualboot/android/init_boot.img    0644
/usr/share/erhai-dualboot/android/vendor_boot.img  0644
/usr/share/erhai-dualboot/android/dtbo.img         0644
/usr/share/erhai-dualboot/android/SHA256SUMS       0644
```

All of it root-owned; the image directory must not be writable by non-root
users (`skyward-to-android` warns if it is world-writable). The scripts find
`skyward-switch-common.sh` next to themselves (also `/usr/sbin/`).

For host-side runs straight from the checkout, `skyward-to-android` and
`skyward-status` fall back to `android-backup/` next to the script when
`/usr/share/erhai-dualboot/android` does not exist.

The Debian scripts need only POSIX `sh` (dash) plus the base Debian tools:
coreutils, util-linux (`lsblk`, `blkid`, `blockdev`, `flock`, `mount`),
`sed`, `awk`, and `f2fs` support in the kernel for the state patch.

## Prerequisites and assumptions

* Unlocked bootloader; Skyward recovery flashed to `recovery`.
* Skyward's erhai build rotates `boot`, `init_boot` and `vendor_boot` (and
  keeps `dtbo` stock); the Debian package has `id = "debian"` in
  `system.toml`.
* Debian was installed as Skyward's second system (state at
  `/metadata/skyward/systems.toml` has `[system] id = "debian"`).
* Partition labels exist as GPT labels: `boot_a/boot_b`,
  `init_boot_a/init_boot_b`, `vendor_boot_a/vendor_boot_b`,
  `dtbo_a/dtbo_b`, `metadata`, `misc`.
* The Android restore images match the Android boot stack that is actually
  installed (refresh with `skyward-backup-android` after an Android OTA or
  kernel change).
* Root on Debian for real operations (`sudo`). The scripts refuse to touch
  real partitions as non-root; `--dev-dir` runs unprivileged on fixtures.

## Direct restore: `skyward-to-android`

```sh
sudo skyward-to-android --dry-run     # validate everything, write nothing
sudo skyward-to-android --no-reboot   # restore + verify + patch state, stop
sudo skyward-to-android               # restore + verify + patch state + reboot
```

What it does, in order:

1. **Active slot.** Reads GPT attribute bit 50 (`0x0004000000000000`, "active",
   the bit `fastboot --set-active` writes) on `boot_a`/`boot_b`, skipping a
   slot marked unbootable (`0x0080000000000000`). Falls back to
   `androidboot.slot_suffix` in `/proc/bootconfig`, `/proc/cmdline` or the
   device-tree bootargs, then `--slot`. Every readable piece of evidence must
   agree; two active slots, malformed values, or any disagreement is refused
   with exit code 2. A `--dev-dir` fixture uses `DIR/slot`, `DIR/cmdline`,
   `DIR/bootconfig` and `DIR/boot_*.flags`.
2. **Image set (auto-detected by default).** Uses `--from DIR` if given, else
   `--from-store`, else `/usr/share/erhai-dualboot/android-custom/` over a base
   that is the Skyward saved set when available (else bundled). With no custom
   overlay it uses the **Skyward saved Android set** from the `[saved]`/`[store]`
   userdata area, verified by `skyward-store-extract`. The bundled set
   (`/usr/share/erhai-dualboot/android`, else `android-backup/` next to the
   script) is used only when Skyward has no saved set (no metadata partition,
   no state, or no `[saved]`), or explicitly with `--no-store`, `--from` or
   `--allow-bundled`. If Skyward advertises a saved set that cannot be read or
   verified, the run is refused (exit 3) unless `--allow-bundled`/`--no-store`/
   `--from` is given; a stock set never silently replaces the installed one.
   Requires `boot.img`, `init_boot.img`, `vendor_boot.img` (a legacy Skyward
   store without saved `vendor_boot` is verified and the installed
   `vendor_boot` is left untouched); `dtbo.img` is written when present. If
   `SHA256SUMS` is present, every image written must be listed there and match
   it (exit 3 otherwise). Without a manifest the image files themselves are
   the only reference and a warning is logged. Store-backed images must be
   whole-partition copies; they are never zero-padded.
3. **Partition sizes.** An image larger than its partition is always refused.
   By default (`--force`) a shorter image is zero-padded up to the whole
   partition and the read-back is verified against the padded digest;
   `--no-force` requires exact partition sizes. Images from Skyward's saved
   store are whole-partition copies and must already equal the partition; a
   shorter store image or a `[store]` size that disagrees with the partition is
   refused as stale instead of padded.
4. **Preflight.** All partitions, sizes and digests are checked before
   anything is written. A preflight refusal writes nothing.
5. **Write and verify.** Each image is written to `<name><slot>` with `dd`
   (whole partition, `conv=fsync`), synced, and read back as a whole-partition
   SHA-256. The script stops without rebooting if a read-back differs. A
   partition that already has the expected digest is skipped, so re-running is
   idempotent.
6. **Skyward state.** `--dry-run` mounts `/metadata` read-only; a real restore
   mounts it **read-write from the start** (1.1.2), so clearing the state after
   the images are verified does not depend on a ro→rw remount. For a
   `/metadata` that was already mounted read-only, `metadata_ensure_rw`
   remounts it and verifies the result (`mount -o remount,rw`, `-t f2fs`, then
   an unmount/remount fallback for the script's own mount). If `systems.toml` exists and its `[system].id` is `debian`
   (`--system-id` overrides), top-level `occupied`, `[written]` and
   `[switching]` are removed while `[system]` (including the vendor_boot
   extension keys), `[saved]`, `[store]` and everything else are preserved
   byte-for-byte. The edit is written to a temporary file, synced and renamed
   over the original; mode/ownership are preserved. If the id is missing or
   different, or the state is already clear, it is left untouched. If a
   **patchable** state cannot be cleared (remount/write/replace/sanity
   failure), the script **stops before rebooting with exit 6** (1.1.2): the
   images are verified in the slot, but Skyward recovery would otherwise keep
   showing the other system as the one that starts. `--allow-stale-state`
   restores the old boot-anyway behaviour with a warning. Cases where the
   state is intentionally not patchable (`--system-id` mismatch, no
   `[system].id`, no metadata) remain non-fatal warnings. `--no-state` skips the
   state patch (auto-detection may still read the state read-only; use
   `--no-store` too to avoid that); `--dry-run` never mounts rw and never
   writes.
7. **Bootloader control block (optional).** `--clear-bcb` zeroes the first
   2048 bytes of misc (after images/state, before reboot) and verifies the
   read-back; it is for clearing a stale request left by the recovery path.
   Without the flag, a pending BCB command is only warned about.
8. **Reboot.** Plain `systemctl reboot` (fallback `reboot -f`); no reboot with
   `--no-reboot` or `--dry-run`; `--dev-dir` suppresses reboots entirely.

Options:

| Option | Meaning |
| --- | --- |
| `--from DIR` | Android image directory |
| `--from-store` | force Skyward's saved Android boot set; refuse instead of falling back |
| `--no-store` | do not detect/use the Skyward saved set; custom over bundled, or bundled |
| `--allow-bundled` | permit bundled-stock fallback when Skyward advertises a saved set that cannot be used (default: refuse) |
| `--userdata PATH` | userdata block device or image dump for the store; default resolves `[store.area].partition` via by-partlabel/by-name/sysfs (`DIR/userdata` under `--dev-dir`) |
| `--slot _a\|_b` | assert the active slot; must agree with detected evidence |
| `--force` | default: zero-pad shorter images to the whole partition (never overrides SHA or an oversized image) |
| `--no-force` | require exact partition sizes; refuse shorter images |
| `--no-state` | do not patch Skyward state (auto-detection may still read it read-only) |
| `--system-id ID` | expected `[system].id` before patching (default `debian`; env `SKYWARD_SYSTEM_ID`) |
| `--allow-stale-state` | boot even if a patchable Skyward state could not be cleared (default: stop with exit 6, no reboot) |
| `--clear-bcb` | clear the first 2048 bytes of misc before rebooting |
| `--no-reboot` | restore/verify/state but do not reboot |
| `--dry-run` | validate and print the plan; write nothing |
| `--metadata-dir DIR` | metadata root for tests (`DIR/skyward/systems.toml`) |
| `--dev-dir DIR` | resolve partitions as plain files in `DIR`; never touches real partitions, `/metadata` or the reboot path |
| `--log-file PATH` | log file (default `/var/log/skyward-switch.log` for root, real runs; env `SKYWARD_SWITCH_LOG`) |
| `-h`, `--help` | usage |

Exit codes: `0` success (including requested `--no-reboot`/`--dry-run`);
`1` usage/setup; `2` active slot ambiguous or conflicting; `3` preflight refused
(nothing written); `4` write/read-back/BCB operation failed (do not reboot);
`5` images restored and verified but the reboot command failed;
`6` images restored and verified but a patchable Skyward state could not be
cleared — nothing was rebooted (use `--allow-stale-state` to boot anyway).

Logging: progress on stdout, warnings/errors on stderr, timestamped lines
also appended to the log file when one is enabled. With `--dev-dir` no log
file is written unless `--log-file` is given; a root `--dry-run` likewise
defaults to stderr only and does not create or take the switch lock (dry-run
writes nothing, including runtime state outside its temporary directory).

`SKYWARD_REBOOT_CMD` overrides the reboot command for tests/advanced use in
both Debian switch scripts and the Android helpers; when set under `--dev-dir`
it is the only way a reboot command runs. Leave it unset in normal use.

## Recovery-request path: `skyward-to-android-via-recovery`

```sh
sudo skyward-to-android-via-recovery --no-reboot
sudo skyward-to-android-via-recovery --dry-run
sudo skyward-to-android-via-recovery
```

Writes the bootloader control block at the start of `misc` (2048-byte
Android `bootloader_message`):

| Field | Bytes | Value |
| --- | --- | --- |
| command | 0..31 | `boot-recovery` (NUL padded) |
| status | 32..63 | preserved |
| recovery message | 64..831 | `recovery\n--switch_system=installed\n` (NUL padded) |
| stage | 832..863 | preserved |
| reserved | 864..2047 | preserved |
| rest of misc | 2048.. | untouched (wipe package, memory-tagging message) |

The 2048-byte buffer is read back and compared byte-for-byte with the expected
message; then synced and rebooted. `--dry-run` shows the current and planned
BCB without writing; `--no-reboot` stops after verification. By default it
runs plain `systemctl reboot`; `--reboot-argument=recovery` is available as
an explicit option if your bootloader needs the reboot reason to enter
recovery (it is not the default, because the ABL reads the BCB).

**Caveat.** erhai's recovery mode boots the active slot's kernel with the
recovery ramdisk. While Debian occupies the slot that is the mainline kernel
plus Skyward's ramdisk, which may not start. This path only works if the
bootloader enters recovery and Skyward can run under the current kernel.
`skyward-to-android` is the reliable return path.

Exit codes: `0` success/dry-run/no-reboot; `1` usage/setup; `3` misc
missing/too small; `4` BCB write or read-back failed; `5` BCB verified but the
reboot command failed.

## Status and diagnostics: `skyward-status`

```sh
sudo skyward-status
sudo skyward-status --store /path/to/android-backup
sudo skyward-status --dev-dir /path/to/fixture --store /path/to/backup
```

Read-only: it writes no partitions, no state, no BCB, no log file and no
lock. For a real root run it may mount `/metadata` read-only (`ro`) on a
temporary `/run` mountpoint, and only if `/metadata` is not already mounted.

Reports:

* slot evidence (GPT flags, cmdline, slot fixture, `--slot`) and the
  resolved active slot;
* `boot<slot>`, `init_boot<slot>`, `vendor_boot<slot>`, `dtbo<slot>`:
  whole-partition SHA-256, size, image marker (`android-boot`,
  `vendor-boot`, `dtbo`, or unknown), header version, cmdline (and a
  `linux_hint=yes` for `erhai.boot=`/`erhai.root=` cmdlines), and
  `backup=MATCH(...)`/`DIFFERS(...)`/`MISSING`/`absent(optional)` against
  the Android backup set;
* an `android-boot-set: MATCH|DIFFERS|UNKNOWN` line;
* the Android backup set: images, sizes, digests, SHA256SUMS status;
* `/metadata/skyward/systems.toml`: `occupied`, `[system]` (all scalar keys,
  including the vendor_boot extension keys), `[system.set]`, `[saved]`,
  `[written]`, `[switching]`, `[store]`, plus verdicts:
  * `written: matches active-slot partitions` or `does NOT match ...`;
  * `saved-vs-backup: matches Android backup set (N hashes)` / `DIFFERS` /
    `backup set unavailable`;
  * `state-vs-slot`: whether state says the other system or the installed
    system occupies the slot, and any `[switching]` in progress;
  * `state-vs-partitions`: `consistent` (other system in slot, or Android
    set in slot with `occupied` unset), `STALE` (state says the other system
    occupies the slot but the partitions match the Android backup — run
    `skyward-to-android`), or `cannot compare` (no usable backup set);
* the current `misc` BCB (`command` and recovery message), or `empty` /
  `unavailable`.

Exit codes: `0` report produced; `1` usage; `2` slot ambiguous/conflicting;
`3` a required boot partition is missing or unreadable (the report is still
printed).

Options: `--dev-dir DIR`, `--store DIR` (alias `--from`), `--metadata-dir
DIR`, `--slot _a|_b`, `-h/--help`.

## Switching from Android to Debian

Use the Skyward recovery UI (**Dual boot**), or `skyward-request-debian` from
an adb root shell / KernelSU:

```sh
adb push /usr/sbin/skyward-request-debian /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/skyward-request-debian --id debian'
# --no-reboot writes and verifies the BCB, then stops
```

It writes the same 2048-byte BCB to `misc` (command `boot-recovery`, recovery
`recovery\n--switch_system=<id>\n`; status/stage/reserved and everything after
byte 2048 preserved), reads it back byte-for-byte, syncs, and reboots into
recovery (default: `svc power reboot recovery`; fallbacks `setprop
sys.powerctl reboot,recovery` and `svc power reboot`). `--id` defaults to
`debian` and must match `[system].id` (`installed` is refused here; that is
the Android direction). `--reboot-mode normal` does a normal reboot and lets
the bootloader read the pending BCB instead. `--misc PATH` overrides the misc
node; `--dev-dir DIR` uses `DIR/misc` for tests; `--dry-run` shows the current
and planned BCB without writing.

Skyward recovery consumes the request and performs the switch itself; it also
updates the state (`occupied`/`written`/`switching`). Current AOSP init
preserves an already-written BCB command when rebooting to recovery. If your
ROM's init rewrites the BCB on reboot-recovery (older behaviour), use
`--no-reboot` and enter recovery through a path that leaves misc alone (for
example `fastboot reboot recovery`), or try `--reboot-mode normal`.

Exit codes: `0` success/dry-run/no-reboot; `1` usage/setup/not root; `3` misc
missing/unreadable/too small; `4` BCB write/read-back failed; `5` BCB verified
but the reboot failed.

## Refreshing the Android restore set

The shipped `android-backup/` is extracted from the LineageOS 24 payload. If
Android receives an OTA or a kernel/boot-stack change, refresh it from the
running Android before switching to Debian:

```sh
adb push /usr/sbin/skyward-backup-android /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/skyward-backup-android'
# default output: /sdcard/Download/skyward-android-backup
adb pull /sdcard/Download/skyward-android-backup
sudo install -m 0644 -o root -g root skyward-android-backup/{boot,init_boot,vendor_boot,dtbo}.img \
     /usr/share/erhai-dualboot/android/
sudo install -m 0644 -o root -g root skyward-android-backup/SHA256SUMS /usr/share/erhai-dualboot/android/
```

It backs up only the active slot (`boot<slot>`, `init_boot<slot>`,
`vendor_boot<slot>`, and `dtbo<slot>` when present), verifies every copy
against the source partition's SHA-256, and writes `SHA256SUMS` in the same
format `skyward-to-android` expects. `--out DIR` changes the destination,
`--force` replaces an existing directory, `--slot _a|_b` asserts the slot
(evidence: `ro.boot.slot_suffix`, `bootctl`, `/proc/cmdline`, or a `--dev-dir`
slot fixture), and `--dry-run` only prints the plan. If `/sdcard` is not
writable from your root context, use `--out /data/local/tmp/skyward-android-backup`
and pull from there.

No partition is written and no reboot happens. Exit codes: `0` success/
dry-run; `1` usage/setup/not root; `2` slot ambiguous/conflicting; `3`
required partition missing; `4` copy/verification failed.

## Skyward state semantics

`/metadata/skyward/systems.toml` is written by Skyward's `skyward-systems`
state module. For the erhai vendor_boot extension it contains:

```toml
occupied = "_a"          # slot whose partitions hold the other system (Debian)
[store]  boot = ... init_boot = ... vendor_boot = ...
[saved]  entry = 1  boot = "<sha256>"  init_boot = "<sha256>"  vendor_boot = "<sha256>"
[system] id = "debian"  name = ...  version = ...  filesystem = ...  init = ...
         vendor_boot = "<sha256 of installed Android vendor_boot at install>"  dtbo = "..."
[system.root] ...  [system.set] entry = 2  boot = ... init_boot = ... vendor_boot = ...
[written] boot = "<sha256>"  init_boot = "<sha256>"  vendor_boot = "<sha256>"
[switching] to = "installed"  slot = "_a"  saved = false
```

* `system` — the Debian system and its stored boot set (`system.set`); kept
  by this script.
* `saved` — the installed (Android) boot set as last saved before the other
  system took the slot; kept.
* `store` — where the boot sets live in userdata and partition sizes; kept.
* `occupied` — set to the slot whose partitions hold the other system's boot
  set; cleared by the direct restore because Android's boot set is now in
  that slot.
* `written` — hashes recorded when Skyward wrote the other system's boot set
  into the slot; cleared because those partitions have been rewritten outside
  Skyward.
* `switching` — a switch begun and not finished; cleared for the same reason.

After the direct restore the state says the installed system is in the slot,
with `saved` holding the Android set and `system`/`store` keeping Debian's
set. Skyward's UI is consistent with the partitions, and a later switch to
Debian from Skyward recovery can save the Android set and write Debian's
`system.set` back. The script only patches when `[system].id == "debian"`
(`--system-id` to override), leaves anything it does not understand alone,
and preserves comments, spacing and the new vendor_boot keys by editing the
TOML text instead of reserialising it. If the state belongs to a different
system, has no `[system].id`, or is already clear, it is left untouched.

If a patchable state cannot be cleared (mount, write or sanity failure), the
images stay restored and verified but the script stops with **exit 6** and
does **not** reboot (1.1.2), so recovery cannot keep showing the stale
"other system starts" view. Fix `/metadata` access and re-run; or pass
`--allow-stale-state` to boot Android anyway. `skyward-status` reports the
contradiction (e.g. `STALE — state says the other system occupies slot _a,
but ... match the Android backup set`). The stale-state field report and
verification steps are in `docs/SKYWARD-IMAGES.md`; do not hand-edit metadata
unless you know Skyward's state format for the installed build.

The BCB/recovery path does not patch state from Debian: Skyward performs the
switch and updates state itself. If a BCB attempt fails to reach recovery,
`skyward-to-android` warns about the pending command; `--clear-bcb` clears it.

## Recovery and fallback

* **Preflight failure** (exit 3): nothing was written; fix the image set,
  SHA256SUMS, size, slot evidence or root/misc issue and retry.
* **Read-back failure** (exit 4): do not reboot. Retry the restore; if it
  keeps failing, use fastboot from a host with the backup images:
  ```sh
  fastboot devices
  fastboot getvar current-slot
  fastboot flash boot        boot.img
  fastboot flash init_boot   init_boot.img
  fastboot flash vendor_boot vendor_boot.img
  fastboot flash dtbo        dtbo.img      # optional
  fastboot reboot
  ```
  `fastboot flash <partition>` writes the active slot. The backup images are
  whole-partition images with the AVB hash footers from the LineageOS 24
  payload.
* **Reboot failure** (exit 5): images are restored and verified; reboot
  manually.
* **Android does not boot after a successful restore**: enter fastboot,
  flash the backup set as above (or `fastboot reboot recovery`), then check
  with `skyward-status`. While Debian occupies the slot, recovery mode runs
  the mainline kernel and may not come up; that is why the direct restore
  exists.
* **Stale Skyward state** (recovery still says Debian while Android boots):
  `/metadata` was read-only or the state patch failed; 1.1.2 mounts rw from
  the start and stops at exit 6 instead of rebooting stale. `skyward-status`
  reports `STALE`; run `skyward-to-android` again when `/metadata` is
  mountable. Boot-to-anyway is `--allow-stale-state`. A pending BCB command is
  reported by `skyward-status` and by `skyward-to-android`; clear it with
  `skyward-to-android --clear-bcb` (zeroes the whole 2048-byte BCB) or let
  Skyward consume it.
* **Returning to Debian** is not done by these Debian scripts: Debian's boot
  set remains in Skyward's store (`system.set`). From Android, reboot to
  recovery (Skyward) and use **Dual boot**, or use `skyward-request-debian`.
  Skyward recovery starts under the Android kernel, so that path is the
  supported one. (The recovery path from Debian exists only for the case
  where Skyward does start under the mainline kernel.)

## Safety warnings

* Every write is whole-partition. Do not cut power, unplug or reboot during a
  restore; an interrupted write may leave a partition unverifiable. Use
  `--dry-run` first, and keep the Android backup set on another medium too.
* By default images must equal the partition size exactly. `--force` is only
  for deliberately shorter images and zero-pads them; it never accepts a
  too-large image or a SHA mismatch. Ignore any advice to use `--force` to
  bypass a hash mismatch — fix the image set instead.
* Only restore a backup set that matches the Android boot stack currently
  installed (refresh after an OTA). `skyward-status` compares the partitions
  and Skyward's `[saved]` hashes with the set.
* Never mix images from different builds or flash an unlocked/unsigned boot
  image from an untrusted source; `boot` is an AVB chain partition and the
  bootloader needs its footer even when unlocked.
* The image directory is trusted root input. Keep it root-owned and not
  world-writable; the script warns if the directory is world-writable, and
  only verifies SHA256SUMS if the manifest itself is trusted.
* Do not run `skyward-to-android` while an Android OTA is pending/merging or
  while another switch/kernel update is running (the real-device path takes a
  `/run/lock/skyward-dualboot.lock` advisory lock; the scripts also refuse
  ambiguous slot evidence). `--dry-run` and `skyward-status` take no lock and
  write nothing.
* `--clear-bcb` zeroes the whole 2048-byte Android bootloader message
  (command, status, stage, reserved), not just the command. Never clear misc
  if there is a request you still want Skyward to execute.
* The BCB path only works if Skyward recovery can run under the current
  kernel; from Debian that is the mainline kernel. Prefer the direct restore.
* `SKYWARD_REBOOT_CMD` is a test/advanced override that runs a shell command
  as root; leave it unset in normal use.
* `skyward-status` writes nothing, but a real root run may mount `/metadata`
  read-only; `--dev-dir` never touches the host's `/dev`, `/metadata` or
  `/proc` state (path fixtures only).

## Testing

```sh
cd build/scripts/tests
./run-tests.sh
```

The tests are plain POSIX `sh`, run unprivileged, and use only `--dev-dir`
fixtures in temporary directories. `PATH` is prefixed with stubs for
`systemctl`, `reboot`, `mount`, `umount`, `blockdev`, `lsblk`, `blkid`, `flock`,
`svc`, `setprop` and `fastboot`; any invocation is recorded and fails the
test. No test touches real partitions, `/dev`, `/metadata`, `/var/log` or the
reboot path.

| Test file | Checks | Covers |
| --- | --- | --- |
| `test-skyward-to-android.sh` | 232 | slot detection (GPT bit 50, unbootable bit, cmdline/bootconfig fallback, `--slot`, conflicts, malformed), dry-run, whole-partition write + SHA-256 read-back, SHA256SUMS mismatch/missing, default `--force` zero padding, `--no-force` exact sizes, optional dtbo, Skyward state patch (matching/other/missing id, preservation of new vendor_boot keys/comments, non-fatal failures, `--no-state`), idempotence, reboot suppression/override, `--clear-bcb`, adjacent-backup fallback, logging, usage |
| `test-skyward-to-android-via-recovery.sh` | 99 | exact 2048-byte BCB layout (command at 0..31, message at 64..831, NUL padding, status/stage/reserved and post-2048 preservation), replacing another request, dry-run, idempotence, `--no-reboot`, `--reboot-argument`, reboot override/failure, missing/too-small misc, usage |
| `test-skyward-request-debian.sh` | 164 | Android helper BCB layout, default id and `--id`, invalid ids (`installed`, spaces, punctuation), dry-run, idempotence, replacing old requests, `--no-reboot`, `--misc`, `--reboot-mode`, reboot override/failure, missing/too-small misc, root check, usage |
| `test-skyward-backup-android.sh` | 87 | active-slot backup, per-copy SHA-256 verification, SHA256SUMS, dry-run, existing output/`--force`, nested paths, slot fixture/`--slot`/conflicts, missing required and optional dtbo, round trip into `skyward-to-android`, usage |
| `test-skyward-status.sh` | 122 | Debian-in-slot markers/hashes and state verdicts, stale-state detection, clear state, saved-hash mismatch, empty/bad/no backup set, slot evidence variants, missing partitions, unavailable state, `--metadata-dir`, read-only tree hashing, usage |
| `test-skyward-store-extract.sh` | 21 | store extraction fixture (AREA header, SHA/header refusals, `--from-store` through `--dev-dir`) |
| `test-skyward-auto-detect.sh` | 133 | auto-detection source order, by-partlabel/sysfs userdata resolution, fragmented extents/entry 1, legacy stores (verify and leave vendor_boot), custom overlay over the store, corrupt/stale store refusals, `--allow-bundled`/`--no-store`/`--from-store` policy, no writes on failure |
| `test-backup-set.sh` | 27 | staged images vs payload-manifest sizes/digests, `sha256sum -c`, manifest shape, image magics, identity with `build/los-images` |
| `test-real-images.sh` | 35 | full restore/status/idempotence with the real 96/8/96/24 MiB images in real-size `--dev-dir` fixtures |

The script suite includes the new `test-skyward-auto-detect.sh` (133 checks);
see `build/skyward-detect/REPORT.md` for the measured run and results. Older
totals in `build/scripts-report.md` predate the auto-detect and legacy-store
cases.

Not covered by these tests, and not claimed: device behaviour (UFS writes,
GPT flag visibility on the mainline kernel, AVB verification, whether the
tablet boots), mounting f2fs `/metadata` on the actual kernel, resolving
`/dev/disk/by-partlabel/userdata` or sysfs `PARTNAME=userdata` on the tablet,
Android init's BCB handling on the installed ROM, `/sdcard` write permission
for the backup helper, or Skyward's own switch/state code. Those require
testing on the tablet; the auto-detect logic was exercised on fixtures and
with fake `/dev` + `/sys` trees only (no device).

## Android restore set

Staged in `android-backup/`; provenance is `lineage24forerhai_payload.bin`
(LineageOS 24 erhai, build `CP2A.260605.016`), extracted with
`payload-dumper-go` to `build/los-images/` and verified against the payload
manifest (`new_partition_info` sizes and SHA-256, block size 4096). The four
images, their sizes and whole-file SHA-256:

| File | Size (bytes) | SHA-256 |
| --- | --- | --- |
| `boot.img` | 100663296 | `b487848dcec2d901a131db660fd8838f7d076c02e6861570478fb3dbe945f850` |
| `init_boot.img` | 8388608 | `5a8ee6f034228482586c89d6753d4881070cb15af9788f41b7d0cccfca6f5ced` |
| `vendor_boot.img` | 100663296 | `5fdc2e9a0ef3289baa875b1d3fc76ff1c9816958e9629971c28a1e0eaeade7c6` |
| `dtbo.img` | 25165824 | `23c5b7868cb1151e5281698f52af567f6a74c4d2807be6e85a990ba69cab0bb8` |

`SHA256SUMS` is in `sha256sum` format; `cd android-backup && sha256sum -c
SHA256SUMS` verifies it. `dtbo.img` is the LineageOS 24 `dtbo`; Skyward keeps
dtbo stock on erhai, so restoring it is normally a no-op and it is optional in
the image directory. `build/los-images/` also contains `abl.img` and the
`vbmeta*.img` files; those are not part of the restore set and are never
written by these scripts.

## See also

* `build/scripts-report.md` — design notes, payload verification, test
  output, integration notes and caveats.
* `build/script-work/test-output.txt` — complete output of `tests/run-tests.sh`.
* `build/scripts/tests-run.log` — the lead's independent run of the same suite.

---

## Addendum: custom Android kernel / Skyward store fetch / GPU diagnostics

`skyward-to-android` now resolves the Android boot set in this order:

1. `--from DIR` — explicit directory, used as-is.
2. `--from-store` — extract + verify the Android boot set Skyward saved in
   userdata (`[saved]`/`[store]` from `/metadata/skyward/systems.toml`).
3. `/usr/share/erhai-dualboot/android-custom/` — an **overlay folder**: put a
   custom `boot.img` (and optionally `init_boot.img`, `vendor_boot.img`,
   `dtbo.img`); missing files come from the auto-detected Skyward saved set
   when available (else the bundled set). A custom `boot.img` alone is enough
   for a custom kernel while the rest comes from the installed Android set.
   If the folder has `SHA256SUMS`, listed custom files are checked; a fresh
   manifest is generated for the merged set.
4. Skyward's saved store automatically (unless `--no-store`). If it is
   advertised but unusable, the run refuses unless `--allow-bundled` is given.
5. Bundled `/usr/share/erhai-dualboot/android/` as a last resort, only when
   Skyward has no saved Android boot set.

`skyward-store-extract` (Python 3, root) reads the saved boot set straight
from the raw userdata partition at the store area's extents. With no
`--userdata` it resolves the state's `[store.area].partition` (normally
`userdata`) through `/dev/disk/by-partlabel`, `/dev/block/by-name`,
`/dev/block/bootdevice/by-name` and sysfs `PARTNAME=` -- Debian has no
`/dev/block/by-name` links, so the old hard-coded path always failed and fell
back to the bundled images. It verifies the Skyward AREA magic, id and size,
the saved-entry bounds, extents against the device size, that the entry is not
the second system's, and each image against the `[saved]` SHA-256 hashes. It
writes `boot.img`/`init_boot.img`/`vendor_boot.img` + `SHA256SUMS` for the
script. `--userdata PATH` (or `SKYWARD_USERDATA`) reads a userdata image dump;
`--dev-root`/`--sys-root` exist for fixture tests. A legacy store with no
`vendor_boot` key yields only `boot.img`/`init_boot.img`; the script verifies
the installed `vendor_boot` against `[system].vendor_boot` and leaves it
untouched.

Why this exists: a direct restore used to use only the bundled stock set, so a
custom kernel installed in Android was overwritten on the return trip. Now a
custom kernel is preserved if (a) Skyward saved it when switching to Debian
(use Skyward UI or `--from-store`), or (b) it is in the custom folder/`--from`.

Limits: Android's live `/sdcard`/`/data` is not readable from Debian (Android
is not running; userdata is FBE-encrypted). Skyward's store is the only
automatic source; Skyward's backup folders on internal storage are encrypted,
and a USB backup is a manual `--from` source. The store has no `dtbo` and no
`vendor_dlkm`; a store/partial restore leaves the installed `dtbo` and
`vendor_dlkm` alone. A stale custom folder overrides the store; clear it when
changing kernels. A custom kernel installed in Android *after* the last
Skyward switch is not in the store; capture it with `skyward-backup-android`
or the custom folder.

`erhai-gpu-diag` (root) collects kernel/DRM/firmware/Mesa/VA-API/user-session
logs into `/home/erhai/erhai-gpu-diag.txt` for GPU debugging. It does not
change the system except mounting debugfs for deferred-device/clk summaries.

Tests: `tests/test-skyward-to-android.sh` (custom overlay: boot-only, fallback,
bad SHA, `--from` precedence), `tests/test-skyward-store-extract.sh`
(extraction, SHA/header refusals, `--from-store` through `--dev-dir`) and
`tests/test-skyward-auto-detect.sh` (auto source order, by-partlabel/sysfs
userdata resolution, fragmented extents, legacy stores, custom overlay bases,
and the strict fallback policy; see `build/skyward-detect/REPORT.md`).

### GPU: `erhai-mesa-a830-fix`

Debian Mesa 26.1.6's freedreno ID table lacks the A830 speedbin wildcard
`0xffff44050001`; the kernel reports `0xE844050001`, so GL/EGL fall back to
llvmpipe and Turnip rejects the GPU. `erhai-mesa-a830-fix` (Python 3, root)
replaces the single `0xffff44050000` entry with `0xffff44050001` in
`libvulkan_freedreno.so` and `libgallium-*.so`, backing up originals under
`/var/lib/erhai/mesa-a830-backup/`; `--check` reports, `--revert` restores.
Reboot after patching and test `glxinfo -B` / `eglinfo` / `vulkaninfo`.
See `../evidence/GPU-ANALYSIS-A830.md`.

### Bluetooth: `erhai-bt-diag`

`erhai-bt-diag` (root, read-only apart from writing its output) collects
hci0/QCA dmesg, BlueZ + `erhai-bt-address` unit status/journal, stored address,
rfkill, `bluetoothctl`/`btmgmt` views and sysfs state into
`/home/erhai/erhai-bt-diag.txt`. The kernel BT stack already loads the WCN7860
firmware; the first failure was `erhai-bt-address.service` because Debian 13's
Python 3.13 rejects the Python 3.14 `bind((hci_dev, hci_channel))` tuple with
`bind(): wrong format`. The fixed `erhai-bt-address` falls back to libc
`bind()` + `struct sockaddr_hci`; `verify/test-bt-address-bind.sh` checks both
rootfs Pythons. See `../evidence/BT-DIAG.md`.

### Hardware/software compatibility: `erhai-hw-diag` + `erhai-compat-report`

`erhai-hw-diag` (root, read-only) probes all 40 rows of the Ubuntu erhai
hardware-support table (display/touch/GPU/input/wireless/USB/audio/video/
sensors/charging/suspend/time/apps), writes
`/home/erhai/erhai-hw-diag/{facts.json,raw.log,report.md,report.json}` and a
tar, and invokes `erhai-compat-report` with
`/usr/share/erhai-dualboot/compat/matrix.json`. `erhai-bt-diag` and
`erhai-gpu-diag` are included unless `--quick`/`--no-extra`.

`erhai-compat-report` classifies each matrix row: `FAIL`/`PARTIAL` (generic
gaps), `EXPECTED-PARTIAL` (Ubuntu also partial), `MANUAL` (physical test),
`OK`, `UBUNTU-ONLY`, `EXPECTED-LIMIT`, `OPTIONAL` (Waydroid).
`--fail-on-incompatible` exits 2 on a generic FAIL. See
`../evidence/COMPAT-DIAG.md` and `../compat/ubuntu-vs-debian-gap.md`.

### Sensor registry import hardening (2026-12-24)

The first on-device compatibility run showed `erhai-sensors-import-persist`
and `erhai-sensors-gate` failing, leaving only the `spmi-adc5-gen3` IIO device
(no accel/ALS/compass/gyro). The import path is now robust:

- `erhai-import-sensors-from-persist` tries
  `/dev/disk/by-partlabel/persist` and `/dev/block/by-name/persist`
  (`ERHAI_PERSIST` override), mounts ext4/f2fs ro, accepts
  `sensors/`, `mnt/vendor/persist/sensors/` or `persist/sensors/`, calls
  `erhai-sensors-import-registry --force` (race-safe if the sensor domain
  already attached), logs to `/run/erhai-sensors-persist.log`, and exits
  non-zero with the log path on real failures.
- `erhai-sensors-import-registry` follows symlinks that stay inside the
  persist source, accepts the one-level `sensors/registry` layout, and skips
  bad/non-text `socinfo` attributes with a warning instead of failing the
  whole registry import.
- The import unit is ordered after `dev-disk-by\x2dpartlabel-persist.device`.
- `erhai-hw-diag` now collects the sensor unit journals, persist state,
  `/run/erhai-sensors-persist.log` and `systemd-detect-virt`.
- `verify/test-sensor-import.sh` (15 checks) covers synthetic registries,
  symlinks, bad socinfo, one-level layout, escaping symlinks and unit ordering.
  `SENSORS-FIX.md` has the apply/verify steps. Device confirmation pending.

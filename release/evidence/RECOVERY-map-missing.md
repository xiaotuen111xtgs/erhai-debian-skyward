# Recovery: `/skyward/map is missing; cannot map the Debian root`

Symptom after fastboot-flashing `boot.img` and `init_boot.img` extracted from
`debian13-skyward-erhai.zip`:

```
skyward-debian: starting; waiting for /skyward/map
skyward-debian: /skyward/map is missing; cannot map the Debian root
```

## What Skyward actually writes

* `boot.img` — **not modified** by Skyward. The package's Ubuntu `boot.img`
  (SHA-256 `784d6456…71b1`) is written as-is; flashing it is harmless.
* `vendor_boot.img` — **not modified**; already written by Skyward, unchanged
  Ubuntu (`76898966…6931`).
* `init_boot.img` — **wrapped per install**. Skyward takes the raw 3,674,112-byte
  template (`729a266e…`) and appends a second LZ4 ramdisk archive containing:
  * `skyward/map` — Skyward's static `system-init` program, which maps
    `/data/skyward/systems/debian.img` from `userdata` to `/dev/skyward-root`;
  * `skyward/system.toml` — the per-install Start record (`id = "debian"`,
    `filesystem = "ext4"`, `init = "/sbin/init"`, `root.partition/file/id/size/
    extents`).
  The result is ~4,419,584 bytes and is what the bootloader runs. The raw
  template in the zip has no `/skyward/map`; flashing it replaces the wrapped
  image and produces exactly this error. `dtbo` is the stock LOS24 image.

This is why a **universal pre-wrapped `init_boot.img` cannot be shipped in the
zip**: the Start record embeds the per-install root area extents and ID.

## Immediate recovery (preserves the Debian root area)

1. Boot **Skyward recovery** (key combo; recovery image unchanged).
2. On **Dual boot**, the rewritten-boot warning appears (Skyward's `written`
   hashes no longer match the raw images). Choose the **main system (Android)**
   and slide to confirm; Skyward restores the saved Android boot set
   (boot/init_boot/vendor_boot/dtbo). Do not use install/remove while the
   warning is shown.
3. Choose **Debian 13** and slide to switch. Skyward saves the Android set and
   writes the Debian set again, including the wrapped `init_boot` with
   `skyward/map` + `skyward/system.toml`.
4. Reboot into Debian. Do **not** fastboot-flash the zip's raw `init_boot.img`
   again.

If Skyward recovery will not start: flash the stock Android boot set from
`erhai-dualboot-scripts/android-backup/` to `boot_a`/`init_boot_a`/
`vendor_boot_a`/`dtbo_a`, boot Android, then do steps 2–4 (or reinstall the
fixed zip). If Skyward reports the state was lost (`Unrecorded`), fastboot the
Android set and reinstall the fixed zip.

## Alternative: rebuild the wrapped init_boot from the current state

If Skyward cannot switch but the current Debian root area is intact, read
`/metadata/skyward/systems.toml` from Android root or Skyward recovery and use
`tools/wrap_init_boot` (`tools/README.md`):

```sh
./tools/wrap_init_boot ./init_boot.img ./tools/system-init systems.toml init_boot-wrapped.img
fastboot flash init_boot_a init_boot-wrapped.img
fastboot reboot
```

The tool verifies `system.own_ramdisk` matches the raw image, refuses to wrap
twice, checks the appended `skyward/map` + `skyward/system.toml`, and fits
8 MiB. `boot`/`vendor_boot` are untouched.

## Dumping the Skyward-modified boot/init_boot

`fastboot` cannot read partitions. Use Android root or Skyward recovery:

```sh
# easiest: dump active slot boot/init_boot/vendor_boot/dtbo + SHA256SUMS
adb push erhai-dualboot-scripts/skyward-backup-android /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/skyward-backup-android'
adb pull /sdcard/Download/skyward-android-backup ./boot-dump

# direct:
adb shell su -c 'dd if=/dev/block/by-name/boot_a of=/sdcard/boot_a.img bs=1M'
adb shell su -c 'dd if=/dev/block/by-name/init_boot_a of=/sdcard/init_boot_a.img bs=1M'
adb pull /sdcard/boot_a.img
adb pull /sdcard/init_boot_a.img
```

In Skyward recovery (adb root), drop `su -c`. In booted Debian with root:
`sudo dd if=/dev/block/by-name/init_boot_a of=/init_boot_a.img bs=1M`.

**After the raw image was flashed, a dump is the raw image, not Skyward's
wrapped one.** To capture the Skyward-modified set, first recover via the two
Skyward switches above, then dump from booted Debian (or dump while Skyward
has written it). Expected:

| image | bytes | SHA-256 |
|---|---:|---|
| `boot.img` (Skyward never modifies) | 100,663,296 | `784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1` |
| raw template `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| wrapped `init_boot` (per install) | ≈4,419,584 | varies; contains `skyward/map` + `skyward/system.toml` |

To inspect a dump on the host:

```sh
magiskboot unpack init_boot_a.img
strings ramdisk.cpio | grep -E 'skyward/(map|system.toml)'
```

Send `boot_a.img`/`init_boot_a.img`/`systems.toml` if you want them compared or
rewrapped.

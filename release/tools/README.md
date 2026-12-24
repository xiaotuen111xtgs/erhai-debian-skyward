# Host-side recovery tools for the Skyward-wrapped `init_boot`

The `debian13-skyward-erhai.zip` contains the **raw** Debian `init_boot.img`
(3,674,112 bytes, SHA-256 `729a266e…`). Skyward wraps it at install/switch
time: it appends a second LZ4 ramdisk archive containing:

* `skyward/map` — the static `system-init` program (same bytes as in the
  recovery image), and
* `skyward/system.toml` — the per-install start record (`id`, `filesystem`,
  `init`, and the `/data/skyward/systems/debian.img` root area and extents).

**Never fastboot-flash the raw `init_boot.img` from the zip for Debian.** It has
no `/skyward/map`, so the kernel boots it and prints:

```
skyward-debian: /skyward/map is missing; cannot map the Debian root
```

`boot.img` is **not** modified by Skyward: it is the unchanged Ubuntu
`boot.img` (`784d6456…`); flashing it is harmless. `vendor_boot.img` is also
unchanged. Only `init_boot` is wrapped per install.

## Recovery option 1 (recommended): let Skyward rewrite it

Boot Skyward recovery. On **Dual boot**, if it says the boot partitions were
rewritten (because fastboot flashed the raw image), choose the **main system**
(Android) and slide to confirm. Skyward writes the saved Android boot set back.
Then choose **Debian 13** and slide to switch; Skyward writes the wrapped
`init_boot` (with `skyward/map` + `skyward/system.toml`) again. Reboot into
Debian. Do not choose install/remove while the rewritten warning is shown.

If Skyward recovery cannot start, flash the stock Android boot set from
`erhai-dualboot-scripts/android-backup/` (boot_a/init_boot_a/vendor_boot_a/
dtbo_a), boot Android, then do the two switches in Skyward.

## Recovery option 2: rebuild the wrapped init_boot from the device state

Use this if you want to keep the current Debian root area and Skyward cannot
switch. It needs the device's current `/metadata/skyward/systems.toml`:

```sh
# while Android is running with root (KernelSU), or in Skyward recovery (adb root):
adb shell 'cat /metadata/skyward/systems.toml' > systems.toml
```

Then from this `tools/` directory:

```sh
./wrap_init_boot ../init_boot.img ./system-init systems.toml init_boot-wrapped.img
# -> wrapped own_ramdisk=3667802 image=4419584 sha256=... (must print skyward/map + system.toml check)
fastboot flash init_boot_a init_boot-wrapped.img   # use the current slot (_a/_b)
fastboot reboot
```

`wrap_init_boot` (x86-64 Linux; source `wrap_init_boot.rs`) refuses to wrap an
already-wrapped image or an init_boot whose own ramdisk length differs from
`system.own_ramdisk`; it checks the result contains `skyward/map` and
`skyward/system.toml` and fits 8 MiB. `boot` and `vendor_boot` are not touched.
If the state is stale/absent, use option 1 or reinstall the package.

## Dumping the active boot set

The boot partitions can only be read from Android/Skyward recovery (root) or
from a booted Debian (root). `fastboot` cannot dump them.

```sh
# Android with KernelSU/adb root; dumps active slot boot/init_boot/vendor_boot/dtbo
adb push ../erhai-dualboot-scripts/skyward-backup-android /data/local/tmp/
adb shell su -c 'sh /data/local/tmp/skyward-backup-android'
adb pull /sdcard/Download/skyward-android-backup ./boot-dump

# or direct (active slot _a; check `adb shell getprop ro.boot.slot_suffix`):
adb shell su -c 'dd if=/dev/block/by-name/boot_a of=/sdcard/boot_a.img bs=1M'
adb shell su -c 'dd if=/dev/block/by-name/init_boot_a of=/sdcard/init_boot_a.img bs=1M'
adb pull /sdcard/boot_a.img
adb pull /sdcard/init_boot_a.img
sha256sum boot_a.img init_boot_a.img
```

In Skyward recovery (adb root), the same `dd` commands work without `su -c`.
From booted Debian with root console / fixed image `sudo`:

```sh
sudo dd if=/dev/block/by-name/boot_a of=/boot_a.img bs=1M
sudo dd if=/dev/block/by-name/init_boot_a of=/init_boot_a.img bs=1M
```

**After you have flashed the raw image, a dump of the active slot is the raw
image, not Skyward's wrapped one.** To capture the Skyward-modified set,
recover with option 1 first (or dump the store; not covered here).

Expected:
* `boot.img` = `784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1`
  (unchanged Ubuntu; 100,663,296 bytes)
* raw `init_boot.img` = `729a266e…` (3,674,112 bytes) — **no** `/skyward/map`
* wrapped `init_boot` ≈ 4,419,584 bytes, contains `skyward/map` and
  `skyward/system.toml`; its hash varies per install because the Start record
  has the root area extents.

To inspect a dump on the host (magiskboot from the workspace):

```sh
magiskboot unpack init_boot_a.img
strings ramdisk.cpio | grep -E 'skyward/(map|system.toml)'
```

Send us `boot_a.img`, `init_boot_a.img` and/or `systems.toml` if you want them
compared/rewrapped.

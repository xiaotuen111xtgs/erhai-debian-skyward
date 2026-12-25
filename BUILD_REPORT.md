> **Historical 1.0.0 engineering report (Debian 13 / trixie).** The active 1.1.x build is Debian forky; see [docs/BUILDING.md](docs/BUILDING.md), [release-notes/v1.1.0.md](release-notes/v1.1.0.md) and [OBSOLETE/README.md](OBSOLETE/README.md).

# Build report: Debian 13 + Skyward dual boot for OnePlus Pad 2 Pro (`erhai`)

This report records how the release was produced, what was changed, exactly
which inputs were reused, and what was and was not validated. The user-facing
guide is [README.md](README.md).

**Bottom line:** the Ubuntu 7.4.0-rc2 erhai kernel, its signed `boot.img`, its
signed `vendor_boot.img` (mainline DTB + early firmware) and the provided
LineageOS 24 `dtbo` are all used **unmodified**. Debian 13 runs from a custom
ext4 image in a Skyward second-system area; Skyward was extended to rotate
`vendor_boot` with `boot`/`init_boot`; a direct-restore script returns to
Android without needing the recovery to run under the mainline kernel.
Static checks, QEMU init/map/Debian boot tests and script fixture tests passed.
No physical tablet was available, so hardware validation is pending.

---

## 1. Inputs and provenance

| Input | Path | Identity / notes |
|---|---|---|
| Ubuntu setup boot image | `/home/deepseekharness/debianforerhai/ubuntu-pad2pro-v1.0.2-setup-boot (1).img` | v2 boot image; kernel + initramfs + DTB; kernel SHA-256 `ff04c30d…` |
| Ubuntu rootfs pack | `ubuntu-pad2pro-v1.0.2-rootfs.squashfs.part0..2` | joined SHA-256 `161317c8…` (matches manifest); Ubuntu 26.04 + erhai packages |
| Ubuntu release manifest | `ubuntu-pad2pro-v1.0.2-rootfs.manifest.json` | `kernel_commit e87020348141086978e542fcd9661fbf4359e82a`, release `v1.0.2` |
| Android/LOS24 payload | `lineage24forerhai_payload.bin` | payload v2; boot/init_boot/vendor_boot/dtbo/vbmeta/abl extracted |
| Provided Skyward port | `skywarderhai_los24/skyward_erhai_los24.img` | LOS24 port from AHin16/skyward `0.6.1_Hinser`; source at `build/skyward-hinser-src` |
| Ubuntu port source | `https://github.com/yzddmr6/onepluspad-2pro-mainline` | checked out at `build/mainline-src` (`c0285888…`); pinned kernel source at `build/linux-sm8750` (`e8702034…`) |
| Skyward SKU switch zip | `erhai-switch-v1.0.2.zip` | legacy A/B triplet switcher for the Ubuntu port; **not used** in this Skyward design |
| Additional helper value | `waydroid-sm8750-arm64-only.tar.zst` | not used in this build (Waydroid not ported) |

The Ubuntu rootfs squashfs was joined and extracted to `build/ubuntu-rootfs`;
its signed boot triplet lives under
`usr/lib/erhai/boot/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31/`.
The kernel in its `boot.img` is byte-identical to the kernel in the setup image:
`ff04c30d0612921b7e588c7cfcd9ab80f10223b52780b5b43ff06ea19ae018f8`
(66,433,536 bytes).

The LOS24 payload partition hashes (extracted under `build/los-images`):

| Partition | SHA-256 |
|---|---|
| `boot` | `b487848dcec2d901a131db660fd8838f7d076c02e6861570478fb3dbe945f850` |
| `init_boot` | `5a8ee6f034228482586c89d6753d4881070cb15af9788f41b7d0cccfca6f5ced` |
| `vendor_boot` | `5fdc2e9a0ef3289baa875b1d3fc76ff1c9816958e9629971c28a1e0eaeade7c6` |
| `dtbo` | `23c5b7868cb1151e5281698f52af567f6a74c4d2807be6e85a990ba69cab0bb8` |

---

## 2. Boot architecture and the kernel/DTB problem

The erhai ABL composes a v4 GKI boot from three partitions:

* `boot` — kernel only (`ramdisk_size=0`), command line;
* `init_boot` — generic ramdisk;
* `vendor_boot` — vendor ramdisk (early firmware / initramfs) and the DTB;
* `dtbo` — stock overlays applied by ABL onto the DTB from `vendor_boot`.

The installed LineageOS 24 `vendor_boot` carries a **downstream `qcom,kera`
DTB** (395 KB base tree) and Android modules. The Ubuntu mainline kernel
requires the **mainline `oneplus,erhai` DTB** (273,471 bytes, SHA-256
`589c5370…`) with the ABL overlay sink. Booting the mainline kernel with the
Android DTB would not bind the mainline display, touch or UFS nodes; booting
stock Skyward's second-system switch (which only changes `boot` and
`init_boot`) therefore cannot deliver a usable Debian.

The chosen fix is the same one the Ubuntu port itself uses: **treat
`vendor_boot` as part of each system's boot set**. Stock Skyward's store only
held `boot + init_boot`; it now holds `boot + init_boot + vendor_boot` for each
system. `dtbo` remains the installed stock image. The supplied Ubuntu DTB's
`__symbols__` sink (2,340 symbols) was checked to cover **all 205 `__fixups__`
symbols of all 16 entries of the LOS24 `dtbo.img`**, so ABL's stock-overlay
application resolves into the inert sink exactly as the Ubuntu port intends.
(The stock C.34 `dtbo.img` is also covered.)

### 2.1 What is actually in the Debian boot set

| Image | Source / modification | Key facts |
|---|---|---|
| `boot.img` | **unchanged** Ubuntu `boot.img` | v4, kernel-only, 100,663,296 bytes with AVB footer; SHA-256 `784d6456…`; cmdline `rdinit=/init panic=15 erhai.boot=mainline-dev mem_sleep_default=s2idle erhai.watchdog=600 erhai.root=PARTLABEL=linux_rootfs loglevel=4` |
| `init_boot.img` | **new**; built in `build/initramfs` | v4, LZ4-legacy ramdisk, 3,667,802-byte own ramdisk; **raw template only — Skyward appends `skyward/map` + `skyward/system.toml` (4,419,584 bytes total) at install/switch and pads to 8 MiB; never fastboot-flash it directly** |
| `vendor_boot.img` | **unchanged** Ubuntu `vendor_boot.img` | SHA-256 `76898966…`; mainline DTB + 94 early firmware files in the vendor ramdisk; AVB footer; 100,663,296 bytes |
| `dtbo` | unchanged installed LOS24 `dtbo` | not written by Skyward; covered by the DTB sink |

The `boot.img` cmdline's `erhai.root=PARTLABEL=linux_rootfs` is harmless: the
custom `/init` ignores the mainline first-boot parameters and uses Skyward's
map contract. No kernel byte is patched or rebuilt.

### 2.2 The custom initramfs

`build/initramfs/root/init` is a BusyBox shell script. It:

1. mounts `/proc`, `/sys`, `/dev` (devtmpfs, with a safe tmpfs fallback only if
   devtmpfs is neither mountable nor already mounted) and `/dev/pts`, `/run`;
2. loads `dm-mod.ko` from `/lib/modules/<release>/kernel/drivers/md/`. **This is
   required**: the Ubuntu kernel builds `CONFIG_BLK_DEV_DM=m`, and Skyward's
   `/skyward/map` needs device-mapper to map the root area;
3. creates `/dev/block/by-name` and runs `/skyward/map` (Skyward's static
   `system-init` in map mode); it prints `/dev/skyward-root`;
4. mounts the ext4 image read-write (retrying) and verifies `/sbin/init`;
5. moves `/dev`, `/proc`, `/sys` into the new root and `switch_root`s to
   `/sbin/init`;
6. supports `skyward.debug=1` for a maintenance shell; carries a dynamically
   linked `e2fsck` + libs for maintenance but does **not** run fsck automatically
   (the Skyward area may be larger than the ext4 image, which makes `e2fsck`'s
   device-size check inappropriate; the image is written and read back whole by
   Skyward).

The vendor ramdisk is concatenated **before** the generic `init_boot` ramdisk by
the bootloader/AOSP contract, so the generic ramdisk's `/init` wins while the
vendor ramdisk's 94 early firmware files remain at `/lib/firmware`. This was
tested in QEMU with the real vendor ramdisk (gzip) + generic LZ4 + appended
Skyward LZ4 archive (see §6).

`init_boot` is wrapped by Skyward at install time with `with_start`; the
generic init_boot is an LZ4-legacy archive and Skyward appends its own LZ4-legacy
archive immediately after it. The Linux kernel's initramfs unpacker handles the
concatenated LZ4/gzip archives; QEMU confirmed an appended `skyward/map` is found
and executed.

---

## 3. Skyward extension (vendor_boot-aware dual boot)

The provided recovery was built against AHin16/skyward `0.6.1_Hinser` with a
patched LOS24 ramdisk. The existing recovery binary does not manage
`vendor_boot`, so it was rebuilt from the matching source and the prior
LOS24 patches were re-applied to the new binary.

Source tree: `build/skyward-ours` (from `AHin16/skyward` tag `0.6.1_Hinser`,
commit `427acf8…`); build toolchain: Rust 1.100.0 + Android NDK r27c,
`aarch64-linux-android35`; upstream build metadata
`SKYWARD_BUILD_VERSION=0.6.1-erhai.1`, `SKYWARD_DISPLAY_VERSION=0.6.1_Hinser`.

Changes (diff `release/skyward-vendor-boot.patch`, 6 files, +208/-38):

* `skyward-systems/src/state.rs` — `Store.vendor_boot`, `Saved.vendor_boot`,
  `Written.vendor_boot` (all `#[serde(default)]` for old-state compatibility).
* `skyward-systems/src/store.rs` — store entry layout becomes
  `boot + init_boot + vendor_boot`; `save`, `put`, `restore`, `check`, `held`
  copy/verify the vendor image; old stores with `vendor_boot=0` keep the old
  layout.
* `skyward-systems/src/package.rs` — optional `vendor_boot.img` in the package
  zip; `Contents.vendor_boot` size; package reader accepts it.
* `skyward-systems/src/install.rs` — creates/reuses a store with the vendor
  layout (replacing an old-layout store when no system is installed), reads
  `vendor_boot.img`, passes it to `store::put`; `changed` is false for systems
  with their own vendor_boot; room calculation includes the larger store.
* `skyward-systems/src/switch.rs` — tests for saving/restoring/switching a
  vendor_boot-aware boot set.
* `skyward-install/src/run.rs` — room calculation passes `vendor_boot` presence.
* New example `crates/skyward-systems/examples/check_init_boot.rs` validates
  wrapping the real init_boot image.

Package format addition: the second-system zip may contain `vendor_boot.img`
(optional; old packages keep working). Skyward writes it with `boot`/`init_boot`
when switching, and saves the installed Android `vendor_boot` in the same store
entry as its `boot`/`init_boot` before overwriting. Switching back restores all
three. `dtbo` is intentionally not managed.

State compatibility: `vendor_boot` fields are additive; old states read with
zero/empty defaults. **However an old Skyward binary does not know the extended
store layout**: it would compute wrong entry offsets for a new store. The old
image must not be used after this pack is installed; disable Skyward's online
update and reflash `skyward_erhai_los24_vendor.img` if recovery is replaced.

### 3.1 Recovery image rebuild

The recovery ramdisk was copied from the prior LOS24 port
(`work/skyward_ramdisk`), only `system/bin/recovery` was replaced by the new
binary, and the image was repacked with `magiskboot repack` against the stock
ColorOS recovery (`skywardforlos/recovery.img`) with header
`cmdline=androidboot.selinux=permissive`, `os_version=17.0.0`,
`os_patch_level=2026-12`.

New binary SHA-256 `700443d4…`; three length-preserving LOS24 stack patches were
reapplied:

| Original | Replacement | Meaning |
|---|---|---|
| `/vendor/etc/fstab.qcom` | `/skyward/fstab.default` | read LOS fstab from ramdisk |
| `/odm/etc/fstab.qcom` | `/skyward/no.fstab.x` | skip missing second fstab |
| `ro.boot.product.vendor.sku` | `ro.boot.product.vendor.skx` | force `manifest.xml` (LOS has no `manifest_sun.xml`) |

The resulting recovery image is 104,857,600 bytes with AVB footer and v4
ramdisk-only header: `skyward_erhai_los24_vendor.img`, SHA-256
`f9358523…`. The prior ramdisk's LOS24 compatibility shims (vendor libc++,
libbinder_ndk wrapper/alias, recovery boot HAL, permissive/SELinux/ADB/watchdog
changes, 399 modules, LOS fstab) are preserved byte-for-byte. Only the recovery
binary differs from the prior image.

---

## 4. Debian 13 rootfs

### 4.1 Base build

`build/rootfs-work/build-rootfs.sh` runs `mmdebstrap --mode=root --arch=arm64
--variant=apt` against Debian 13 (trixie) with `trixie-backports` enabled,
then a `setup` hook (sources, apt pinning) and a `customize` hook (hostname,
locale, user, fstab, DNS, NTP/NTS, GDM, serial gettys, service enablement,
journal). Package choices are pinned in `build/rootfs-work/packages.list` and
`apt-preferences`:

* GNOME 48 (`gnome-core`, GDM, GNOME Software/Disk/Calculator, Firefox ESR…),
  NetworkManager, BlueZ, PipeWire 1.6.9 / WirePlumber 0.5.12 / libcamera
  0.7.1+0.8.0 from backports, tuned/tuned-ppd, systemd-zram-generator,
  iio-sensor-proxy, chrony with NTS bootstrap, libqmi/libqrtr/libprotobuf-c,
  Python/GI/dbus, camera, audio, etc. `upower` is included. `power-profiles-daemon`
  stays absent (tuned-ppd provides power profiles).
* Mesa 26.1.6 + libdrm/EGL/GBM/Vulkan 26.1.6 from backports (Adreno 830
  support).
* No Debian kernel image and no Debian firmware packages: `/usr/lib/modules`
  and `/usr/lib/firmware` are filled by the overlay.
* User `erhai` (uid/gid 1000; sudo,audio,video,render,input,plugdev,netdev,
  bluetooth,dialout,adm,systemd-journal), password `erhai`; root password
  `erhai`; hostname `erhai-debian`; GDM Wayland, interactive login; no root fstab
  entry (root is mounted by the Skyward initramfs); `/etc/resolv.conf` →
  systemd-resolved stub; chrony NTS bootstrap.
* Base tree size ≈ 4.2 GiB; final image 8,000,000,000 bytes.

### 4.2 Driver/device overlay

`build/overlay` (≈871 MiB) is applied by `build/overlay/install-overlay.sh`,
which copies the payload, fixes ownership, selects the camera IPA variant, runs
`systemd-sysusers`, `systemd-tmpfiles`, `glib-compile-schemas`,
`systemd-hwdb`, `update-desktop-database` and verifies the merged tree.

Contents (full detail in `build/overlay-report.md`):

* `/usr/lib/modules/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31` — 1,560 `.ko`
  files, byte-identical to the Ubuntu rootfs (all 1,563 manifest hashes verified);
  vermagic matches the kernel.
* `/usr/lib/firmware` — full 763 MiB tree (4,131 files, 2,527 symlinks),
  including `qcom/sm8750/erhai`, `ath12k/WCN7860`, `awinic/erhai`, `novatek`,
  `qca`, `wireless_pen`, topology, etc.
* Sensors: hexagonrpcd, ssccli, libssc, libhexagonrpc, private
  iio-sensor-proxy, configs, sysusers/tmpfiles/udev rules/units.
* Audio: `OnePlus-Pad-2-Pro-tplg.bin`, UCM2, speaker policy/rotation,
  PipeWire/WirePlumber fragments; WirePlumber 0.5.12 rule adapted.
* Device support: BT/WiFi identity, cover/pen/chassis, physical-platform,
  charging/power modes, udev/hwdb/libinput/GDM/polkit/camera IPA, tuned profiles,
  GNOME 48-compatible torch and charging extensions.
* Video: GStreamer/VA-API env, Firefox ESR VA-API prefs, Iris VA driver (loads
  under Debian libva 2.22 via its `__vaDriverInit_1_0` alias; hardware probe
  fails on the amd64 QEMU test as expected).
* GNOME 48 adaptations: `erhai-torch` patched for GNOME 48, `charge-indicator`
  metadata extended, GNOME 50-only `osk-tablet` and ambient-brightness curve
  omitted, GNOME 48 gschema overrides; `kimpanel` installed but not enabled.

Known port gaps (also in `build/overlay-report.md`): sensor registry must be
imported per unit; PipeWire camera portal lacks a libcamera 0.7 IPA (GStreamer
`libcamerasrc` 0.8 + FocusCamera is the supported path); Iris VA decode is
untested; GNOME 48 extension runtime untested; WirePlumber/audio runtime
untested; NPU runtime/demo, snapd/app-center and Ubuntu-only GNOME patches not
ported.

### 4.3 First-boot additions

* `erhai-growroot.service` — online `resize2fs` of `/dev/skyward-root` to the
  Skyward area size (runs only when the node exists).
* `erhai-sensors-import-persist.service` + `/usr/local/sbin/erhai-import-sensors-from-persist`
  — one-time read-only import of the per-unit sensor registry from Android
  `persist` (`/dev/disk/by-partlabel/persist`) before the sensor domain
  attaches; skipped if a registry exists. Manual equivalent is documented.
* `erhai-switch-to-android.desktop` — launches `sudo skyward-to-android` in a
  terminal.
* `getty@ttyAMA0` enabled in addition to ttyMSM0/ttyS0 (QEMU diagnostic; inert on
  hardware).
* `/usr/share/erhai-dualboot/android/` — stock LOS24 restore set + `SHA256SUMS`.
* `/usr/sbin/skyward-*` — switch/status/backup scripts.

---

## 5. Debian → Android scripts

Under `build/scripts` (installed to `/usr/sbin`):

* `skyward-to-android` — direct, recovery-independent restore. Detects the
  active slot (GPT active bit 50, bootconfig/cmdline fallback), resolves
  partitions, verifies `SHA256SUMS`, writes `boot`/`init_boot`/`vendor_boot`
  (and `dtbo` when present) whole-partition, reads back and verifies SHA-256,
  optionally clears Skyward's `occupied`/`[written]`/`[switching]` state in
  `/metadata/skyward/systems.toml` (mounting f2fs read-write; preserves `[system]`,
  `[saved]`, `[store]` and the new vendor_boot keys), syncs and reboots. Options:
  `--dry-run`, `--no-reboot`, `--from`, `--no-state`, `--force`, `--slot`,
  `--dev-dir`, `--clear-bcb`.
* `skyward-to-android-via-recovery` — native BCB route (`boot-recovery` +
  `--switch_system=installed`), optional; default plain `systemctl reboot`.
* `skyward-status` — read-only status of slot, boot-partition markers/hashes,
  Skyward state and backup set.
* `skyward-request-debian` — Android-root helper that writes `boot-recovery` +
  `--switch_system=debian` to `misc` and reboots.
* `skyward-backup-android` — Android-root helper to capture the live active-slot
  `boot/init_boot/vendor_boot/dtbo` + `SHA256SUMS` (`/sdcard/Download/...`).
* `skyward-switch-common.sh` — shared POSIX helpers (BCB, TOML text editing,
  block devices, slot detection, SHA-256, locking).

Design decisions: direct restore is primary because Skyward recovery is an
Android userspace and may not run under the mainline kernel; the BCB route is
kept for completeness. The state patch is text-preserving (no TOML
reserialization) and only clears `occupied`/`written`/`switching` when
`[system].id == debian`; otherwise it warns and leaves state untouched. A
pending BCB command is reported; `--clear-bcb` clears it explicitly. Tests in
`build/scripts/tests/` exercise all paths on file fixtures with `--dev-dir`; no
real partition is touched.

---

## 6. Validation

### 6.1 Boot artifacts — 52/52 checks

`python3 build/verify/verify_boot.py` → `build/verify/boot_report.json`.
It verifies: setup kernel hash; `boot.img` kernel byte-identity and v4
kernel-only/AVB footer; `vendor_boot` size/AVB/DTB hash/early firmware; custom
init_boot contents and script markers; Skyward-wrapped init_boot size;
recovery header/AVB/ramdisk round-trip; rebuilt recovery binary hash and all
LOS24 string patches; presence of the LOS24 shims; and DTB `__symbols__`
coverage of all LOS24 dtbo fixups (205 symbols, 0 missing out of 2,340).

### 6.2 Skyward tests and build

* `cargo test -p skyward-systems`: 27 passed (including a vendor_boot-aware
  save/restore/switch test and `with_start`/`with_program` tests).
* `cargo test -p skyward-install -p skyward-config`: 136 passed.
* `check_init_boot` example: own ramdisk 3,667,802 bytes, wrapped image
  4,419,584 bytes (8 MiB limit); re-wrap preserves own ramdisk.
* The built binary was run under `qemu-aarch64` far enough to prove it loads
  under the recovery's Android linker (it exits at its `/skyward/run` check).

### 6.3 QEMU initramfs/map tests

Kernel: the unchanged Ubuntu erhai kernel; QEMU `virt` supplies a generic DTB
(this validates initramfs/root handling, not erhai hardware drivers).

| Test | Initrd | Disk | Result |
|---|---|---|---|
| init only | generic initramfs + fake `map` | 128 MiB ext4 test root | `/init` ran, mounted ext4, switched to test PID 1 |
| vendor + generic + appended Skyward archive | real 33.9 MB Ubuntu vendor ramdisk (gzip) + generic LZ4 + separate `skyward/map` LZ4 archive | same test root | generic `/init` won; `skyward/map` from the third archive found and executed |
| real Skyward map | real vendor ramdisk + generic + **real `system-init map`** + `Start` TOML | 256 MiB GPT disk with partition `userdata`; 4 KiB Skyward area header + ext4 image | `dm-mod` loaded; real map validated area header, created `/dev/skyward-root`, mounted ext4 and switched root |

The real-map log includes:
`device-mapper: ioctl: 4.50.0-ioctl ... initialised`, `root device is
/dev/skyward-root`, `EXT4-fs (dm-0): mounted filesystem ... r/w`, and the test
PID 1 marker. This caught and fixed the `dm-mod` module requirement.

Debian rootfs QEMU systemd boot result: see §6.5.

### 6.4 Driver-port checks

See `build/overlay-report.md` §5/§9: modules/firmware verbatim; 1,563/1,563 module
hashes; ELF NEEDED/undefined-symbol resolution for sensor and VA binaries
against the arm64 Debian rootfs (0 unresolved); libva 2.22 loader reached the Iris
driver init (`__vaDriverInit_1_0`) and failed only at the absent `/dev/video*`
iris node; GNOME 48 schema compile strict 0 warnings; `systemd-hwdb` update;
unit binary audit; symlink escape audit.

### 6.5 Debian rootfs boot under QEMU

`build/verify/test-debian-qemu.sh` boots `build/rootfs.img` with the unchanged
Ubuntu kernel, a generic initramfs + fake `map` returning `/dev/vda`, the
original Ubuntu vendor ramdisk, and
`systemd.unit=multi-user.target systemd.mask=gdm3.service`; the drive is opened
in QEMU snapshot mode so the image is not modified. Result:
**`result=ok after 38s`** (log `build/qemu-debian.log`, runner log
`build/qemu-debian-run.log`):

* `dm-mod` initialised; `skyward-debian: root device is /dev/vda`; ext4 mounted
  r/w (`UUID 8f43c5a2-…`); systemd PID 1 started;
* `local-fs.target`, `sysinit.target`, `basic.target`, `network.target` and
  `multi-user.target` reached; `erhai-growroot.service` finished; `tuned`,
  `ssh`, `cups`, `getty@tty1`, `serial-getty@ttyAMA0` started;
* serial login prompt `erhai-debian login:` reached;
* `erhai-physical-platform.service` and `erhai-bt-address.service` failed, as
  expected on QEMU (no erhai platform/Bluetooth controller); they are for the
  tablet;
* `rootfs.img` SHA-256 was identical before and after the test and `e2fsck -fn`
  is clean.

This validates initramfs, the Skyward map path (separately with the real map
program and a GPT Skyward area), ext4 root, systemd and the Debian userspace.
It does not validate erhai display/touch/GPU/WiFi/etc.

### 6.6 Script tests

`sh build/scripts/tests/run-tests.sh` — **826 checks, 0 failed** (`build/scripts/tests-run.log`):

| Test file | Checks |
|---|---:|
| `test-skyward-to-android.sh` | 232 |
| `test-skyward-to-android-via-recovery.sh` | 99 |
| `test-skyward-request-debian.sh` | 164 |
| `test-skyward-backup-android.sh` | 87 |
| `test-skyward-status.sh` | 122 |
| `test-skyward-store-extract.sh` | 21 |
| `test-backup-set.sh` | 27 |
| `test-real-images.sh` | 35 |
| `test-erhai-compat-report.sh` | 39 |
| `verify/test-sensor-import.sh` | 15 (separate verify script) |

The real-image test runs a full `--dev-dir` restore of the 100 MiB/8 MiB/100 MiB/
24 MiB Android images and checks readback, state patch, preservation of the new
`vendor_boot` keys, status consistency and idempotence. No host partition,
`/metadata`, log file or reboot path is touched.

### 6.7 Rootfs build and verification

* Base: `mmdebstrap` installed **1,218** packages; the customize hook failed on
  Debian 13's `update-locale` path (`/usr/sbin`, not `/usr/bin`). The hook was
  fixed and the remaining customize + post steps were run on the already
  installed tree (`rootfs-work/logs/customize-rerun.log`); no package was
  reinstalled. Base verify: **236 PASS / 0 FAIL / 1 WARN** (the warn was only the
  base wireless-regdb files later handled).
* Merged after overlay: **314 PASS / 0 FAIL / 0 WARN**
  (`rootfs-work/logs/verify-final.log`, 1,218 dpkg packages, 4.17 GiB apparent,
  1,560 `.ko`, 6,645 firmware files, all erhai units/scripts present).
* Overlay merged verify: **0 failures / 0 warnings / 10 checks**; 6/6 ELF
  binaries resolve, `systemd-analyze verify` rc=0 on all 14 erhai units, hwdb
  query, libva 2.22 init reached, symlink audit clean.
* **Force default / first compatibility run:** `skyward-to-android` now
  zero-pads shorter images by default (`--no-force` restores exact-size
  enforcement); tests 232. First `erhai-hw-diag` run showed GPU/display/BT/
  battery/video/camera at parity (several were collector false failures, fixed)
  and exposed SSC sensor import failure as the real gap; sensor import was
  hardened (`--force`, symlink/socinfo/path fallbacks, `/run` log, unit
  ordering) and needs one import + reboot to confirm. `erhai-physical-platform`
  early-initramfs VM correction remains separate. See `SENSORS-FIX.md`.
* **Compatibility diagnostics:** `erhai-hw-diag` + `erhai-compat-report` +
  `build/compat/matrix.json` cover all 40 rows of the Ubuntu support table
  (FAIL/PARTIAL/MANUAL/OK/UBUNTU-ONLY/EXPECTED-LIMIT/OPTIONAL). Static
  Ubuntu-vs-Debian study in `build/compat/ubuntu-vs-debian-gap.md` (+ package
  diff): kernel/DTB/boot/modules/firmware at parity; userspace gaps are Mesa
  A830 (now pre-applied in the rootfs), camera IPA, GStreamer VA decode,
  GNOME 48 vs 50 patches, optional Waydroid. Device run pending; see
  `release/evidence/COMPAT-DIAG.md`. GPU A830 wildcard is now pre-applied in
  the rootfs (originals kept for `--revert`).
* **Bluetooth fix:** kernel BT/QCA and firmware are fine; the failure was
  Python 3.13 vs 3.14 `AF_BLUETOOTH` bind format (`bind(): wrong format`).
  `erhai-bt-address` now falls back to `libc.bind()` + `struct sockaddr_hci`
  for the mgmt control channel; verified with both rootfs Pythons
  (`verify/test-bt-address-bind.sh`). New rootfs includes fixed
  `erhai-bt-address` + `erhai-bt-diag`; hotfix in release scripts. See
  `release/evidence/BT-DIAG.md`; on-device confirmation pending.
* **GPU root cause (first log):** kernel `msm`/`adreno`/`adreno_gmu` and
  firmware are working; Mesa 26.1.6 lacks A830 speedbin wildcard
  `0xffff44050001` (kernel reports `0xE844050001`), so GL/EGL fall back to
  llvmpipe and Turnip rejects the GPU. `erhai-mesa-a830-fix` replaces the
  single 8-byte ID in `libvulkan_freedreno.so` and
  `libgallium-26.1.6-1~bpo13+1.so` (backup/`--check`/`--revert`); analysis in
  `release/evidence/GPU-ANALYSIS-A830.md`. Not yet validated on device.
* **Custom Android boot set (post-release feature):** `skyward-to-android`
  now resolves `--from` → `--from-store` → custom overlay folder
  (`/usr/share/erhai-dualboot/android-custom/`) → auto Skyward saved store →
  bundled set. New `skyward-store-extract` reads `[saved]`/`[store]` from
  `/metadata/skyward/systems.toml` and extracts + SHA-verifies the Android
  boot set from userdata; `erhai-gpu-diag` collects GPU logs. See
  `release/evidence/CUSTOM-ANDROID-GPU.md`. The store is the only automatic
  Android source (live `/data` is FBE-encrypted and Android is not running);
  if the custom kernel was installed after the last Skyward switch, use the
  custom folder / `--from` after `skyward-backup-android`.
* **Post-release incident/fix:** the first image had setuid/setgid stripped by
  `chown -R` in the assembly script; root password was always `erhai`; fixed by
  removing the chown, running `restore-setuid.sh`, and re-verifying. Added
  `gpucc-eliza`/`dispcc-eliza` preload for the built-in `msm` GPU driver and a
  `getty@tty2` rescue console. See `release/evidence/INCIDENT-setuid-gpu.md`.
* **Raw-init_boot trap:** Skyward does not modify `boot.img`; it wraps
  `init_boot.img` with `skyward/map` + a per-install `skyward/system.toml`
  Start record (root area extents), so the raw zip template cannot be
  fastboot-flashed for Debian. Fastboot-flashing it yields
  `/skyward/map is missing; cannot map the Debian root`. Recovery: in Skyward
  **Dual boot**, choose **main system** to restore the saved Android set (the
  rewritten-boot warning), then **Debian 13** to make Skyward rewrap init_boot.
  Alternatively `release/tools/wrap_init_boot` rebuilds it from
  `/metadata/skyward/systems.toml`; tested to match `check_init_boot`
  (`0fd7a2ab…`). Details/dump commands: `release/evidence/RECOVERY-map-missing.md`.
* `verify_rootfs.py`: **68/68** on the final tree/image (identity, packages,
  users, permissions, modules/firmware, overlay payload, scripts/backup,
  enabled units, ext4 UUID/label/1,953,125 4K blocks, clean `e2fsck`, key files
  readable from the image).
* Final image: **8,000,000,000 bytes**, SHA-256 `f9a04f77…6ef7`, label
  `erhai-debian`, UUID `8f43c5a2-7c1e-4d2b-9a35-1e4b7c9d2f10`; QEMU-booted in
  snapshot mode (image unchanged).
* A first image was booted read-write during an early QEMU run and therefore
  changed; it was rebuilt clean from the tree before packaging. The final
  snapshot run and `e2fsck -fn` refer to the released image.
* `upower` 1.90.9 was already pulled by `gnome-session-bin`; it is enabled at
  `graphical.target`. `power-profiles-daemon` is absent; `tuned-ppd` provides
  power profiles.
* Overlay fixes during merge: libcamera version detection (`0.${...}`), so
  Adjust IPA YAMLs are kept for the installed 0.7/0.8 (not the 0.4 Lut variant);
  hwdb verification uses `query` rather than `strings`; Debian's newer
  `regulatory.db` is preserved.

---

## 7. Limitations and unverified work

* **No physical device test.** Everything above is static, host-side or QEMU
  (`virt`) validation. Display, touch, GPU, WiFi, Bluetooth, audio, sensors,
  charging, suspend/resume, GDM/desktop and the Android round-trip remain to be
  tested on the tablet.
* **Skyward recovery on the mainline kernel** is not assumed; use
  `skyward-to-android` to return. The BCB path is optional.
* **AVB:** boot/vendor_boot are original Ubuntu-signed images; init_boot is
  rewritten by Skyward; recovery is a stock-based repack. Unlocked bootloader is
  required; unknown keys / modified init_boot are tolerated only while unlocked.
* **Old Skyward images** cannot read the new store layout; do not boot the old
  image after installing this pack. Disable Skyward auto-update or reflash.
* **dtbo**: current LOS24 dtbo is fully covered by the mainline DTB sink; a
  future OTA with new symbols would require re-checking.
* **Android boot backup**: bundled set is stock LOS24; custom KernelSU-patched
  boot images require `--from` (capture with `skyward-backup-android`).
* **Debian vs Ubuntu userspace**: GNOME 48 vs 50, Mesa 26.1.6 vs 26.2.6,
  WirePlumber 0.5.12 vs 0.5.13, missing libcamera 0.7 IPA, untested Iris VA,
  sensors registry import, NPU/snapd not ported. See overlay report §10.
* **No hardware support claim** is made for features the Ubuntu port itself
  marks partial (speakers DSP protection, cameras, charging safety, etc.).

---

## 8. Release contents / hashes

`release/` is the user-facing bundle (`sha256sum -c SHA256SUMS` → 77/77 OK):

| File | Size (B) | SHA-256 |
|---|---:|---|
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` |
| `debian13-skyward-erhai.zip` | 2,342,268,661 | `95465d672706f04568a7963e88a71c0d01cfd655196a4fcc9710e0f85dacbb7b` |
| `debian13-erhai-rootfs.img` | 8,000,000,000 | `f9a04f7713f974a73aee78eceba4d1ab3ec2c0ab415bfacd00a5e0252be06ef7` |
| `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` |
| `debian13-skyward-erhai.manifest.json` | 885 | `a83f9637db080a47fdc86e3f006842f6a803ac8407df89cfdf35233d2d6da631` |
| rebuilt `system/bin/recovery` | 11,970,240 | `700443d4d56e36b3f02749054a1ff956d71d81ab11ad1acc55207d852dd77c56` |

Inside the package:

| Entry | Size (B) | SHA-256 |
|---|---:|---|
| `boot.img` | 100,663,296 | `784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1` (unchanged Ubuntu) |
| `vendor_boot.img` | 100,663,296 | `76898966f15294106a01eb00aaa3ad4aafef2a5910fac6a42b6fc27a2e836931` (unchanged Ubuntu) |
| `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` (wrapped at install) |
| `rootfs.img` | 8,000,000,000 | `f9a04f7713f974a73aee78eceba4d1ab3ec2c0ab415bfacd00a5e0252be06ef7` |
| `system.toml` | 359 | `id=debian`, `minimum=8000000000` |

The zip contains the 5 expected entries; `unzip -t` reports no errors; all
entries were deep-hashed by `verify_package.py` (19/19); Skyward's real package
reader accepts it; the bundled rootfs is byte-identical to
`release/debian13-erhai-rootfs.img`; `e2fsck -fn` is clean.

Android restore set inside `erhai-dualboot-scripts/android-backup/`:

| File | SHA-256 |
|---|---|
| `boot.img` | `b487848dcec2d901a131db660fd8838f7d076c02e6861570478fb3dbe945f850` |
| `init_boot.img` | `5a8ee6f034228482586c89d6753d4881070cb15af9788f41b7d0cccfca6f5ced` |
| `vendor_boot.img` | `5fdc2e9a0ef3289baa875b1d3fc76ff1c9816958e9629971c28a1e0eaeade7c6` |
| `dtbo.img` | `23c5b7868cb1151e5281698f52af567f6a74c4d2807be6e85a990ba69cab0bb8` |

`release/evidence/` holds `boot_report.json`, `rootfs_report.json`,
`package_report.json`, the QEMU Debian boot log and runner log, overlay merged
verify log, rootfs final verify log, script tests log, Skyward parser output,
`INCIDENT-setuid-gpu.md` (post-release setuid/root/GPU fix and on-device rescue
commands), `RECOVERY-map-missing.md` (raw-init_boot recovery/dump), `tools/`
(`wrap_init_boot`, `system-init`, source + README), `verify_rootfs.log`,
`image-sudo-stat.log`, `unzip-test.log`, `e2fsck-rootfs.log`, and the three
`CUSTOM-ANDROID-GPU.md` (custom kernel/store fetch/GPU diagnostics), and the
three detailed component reports (`overlay-report.md`, `rootfs-report.md`,
`scripts-report.md`).

---

## 9. Reproduce

See README §6 and the scripts under `build/`. The build was performed as the
`deepseekharness` user with sudo (`dsh`); qemu-user arm64 binfmt was registered.
`build/rootfs-work/build-rootfs.sh`, `build/overlay/install-overlay.sh`,
`build/build-rootfs-image.sh`, `build/pack/build-skyward-pack.sh`,
`build/skyward-recovery/` and `build/verify/` are the entry points.

# Custom Android kernel, Skyward-store fetch, and GPU diagnostics (2026-12-24)

Follow-up to on-device reports: (1) a custom Android kernel was not loaded
after returning from Debian; (2) GPU acceleration still did not work.

## Custom kernel: why it was lost

The first `skyward-to-android` always restored the **bundled stock LineageOS
24** `boot/init_boot/vendor_boot/dtbo`, regardless of what Android was running
when Debian was entered. Skyward's own UI does save the installed Android boot
set when switching to Debian (store entry `[saved]`), but the direct script
ignored it. So a custom `boot.img` (kernel) installed in Android was replaced
by the stock one on the return trip.

## What changed in `skyward-to-android`

Resolution order for the Android boot set:

1. `--from DIR` (explicit, as-is);
2. `--from-store` (extract + verify Skyward's saved set);
3. `/usr/share/erhai-dualboot/android-custom/` overlay (put only `boot.img`
   for a custom kernel; missing images come from the bundled set; custom
   `init_boot.img`/`vendor_boot.img`/`dtbo.img` accepted; a custom
   `SHA256SUMS` is verified if present, then a fresh manifest is generated);
4. Skyward's saved store automatically (unless `--no-store`), falling back to
   bundled on error;
5. bundled `/usr/share/erhai-dualboot/android/`.

New helper `skyward-store-extract`: reads `[saved]`/`[store]` from
`/metadata/skyward/systems.toml`, verifies the Skyward AREA header at the
store area's physical userdata extents, extracts boot/init_boot/vendor_boot,
verifies each against `[saved]` SHA-256, writes a `--from` directory. `dtbo`
is not in the store and is left untouched. `--userdata PATH` / env
`SKYWARD_USERDATA` reads a userdata image instead of the live partition.

**Can Debian fetch the image from Android automatically?** Partly:

* **Yes, from Skyward's saved store** — this is the unencrypted copy of the
  installed Android boot set Skyward saved when switching to Debian. If you
  installed the custom kernel and then switched to Debian through Skyward's
  UI, the custom `boot.img` is in `[saved]`; `skyward-to-android` now uses it
  automatically (or `--from-store`).
* **No, from Android's live filesystem** — Android is not running while
  Debian is, and `/data`/`/sdcard` are FBE-encrypted and not mounted. There is
  no readable current Android boot image there.
* **If the custom kernel was installed after the last Skyward switch** (or
  before the state was created/lost), the store has an older set; use the
  manual custom folder or `--from`.

Manual methods:

```sh
# In Android (root), after booting the custom kernel:
skyward-backup-android                  # /sdcard/Download/skyward-android-backup
# copy that folder to Debian's /usr/share/erhai-dualboot/android-custom/
# (or pass it with: sudo skyward-to-android --from /path/to/copied-dir)
```

or only a custom `boot.img`:

```sh
sudo mkdir -p /usr/share/erhai-dualboot/android-custom
sudo cp /path/to/boot.img /usr/share/erhai-dualboot/android-custom/boot.img
sudo skyward-to-android --dry-run       # log: custom Android set: using boot
sudo skyward-to-android
```

`--from`/custom `boot.img` shorter than its partition is zero-padded by default
(`--force` is the default; use `--no-force` for exact sizes).
`skyward-backup-android` produces whole-partition images.
Skyward's store does not save `dtbo` or `vendor_dlkm`; a partial overlay uses
the bundled `dtbo` and leaves the installed `dtbo`/`vendor_dlkm` alone. A stale
custom folder overrides the store; remove it when the kernel changes.
`--from-store` bypasses the custom folder; `--no-store` disables the store
attempt.

## GPU diagnostics

On Debian, run as root:

```sh
sudo erhai-gpu-diag
# optional output path: sudo erhai-gpu-diag /home/erhai/gpu.txt
# on an older rootfs: copy release/erhai-dualboot-scripts/erhai-gpu-diag, then
#   sudo sh ./erhai-gpu-diag /home/erhai/erhai-gpu-diag.txt
```

It writes `/home/erhai/erhai-gpu-diag.txt` containing: `uname`, cmdline, DTB
model/compatible, `/dev/dri` + `/sys/class/drm`, `msm`/`gpucc-eliza`/
`dispcc-eliza` driver binding and deferred devices (`debugfs`), `lsmod`,
`/etc/modules-load.d/erhai-gpu.conf`, `modules-load`/`udevd`/`gdm3`/erhai
logs, `/proc/config.gz` DRM/MSM/firmware options, full + filtered `dmesg`,
debugfs DRM/clk/genpd summaries, GPU firmware files/hashes, Mesa/Freedreno
files, `vainfo`, GStreamer VA plugins, `glxinfo`/`eglinfo`/`vulkaninfo` if a
user session exists, and package list. Also run as `erhai` in a desktop
terminal:

```sh
glxinfo -B > ~/gpu-glx.txt 2>&1
eglinfo > ~/gpu-egl.txt 2>&1
journalctl --user -b > ~/gpu-user-journal.txt 2>&1
```

If `/dev/dri` is missing, also load the clock modules and take a second sample:

```sh
sudo modprobe gpucc-eliza
sudo modprobe dispcc-eliza
sudo erhai-gpu-diag /home/erhai/erhai-gpu-diag-after-modprobe.txt
```

Send the `erhai-gpu-diag*.txt` and user `gpu-*.txt` files. The collector only
mounts debugfs for deferred-device/clock summaries; it does not otherwise
change the system.

## Verification

* `test-skyward-to-android.sh`: 226 checks (custom overlay boot-only, fallback,
  bad SHA, `--from` precedence).
* `test-skyward-store-extract.sh`: 21 checks (synthetic userdata store entry,
  SHA/header refusals, `--from-store` via `--dev-dir`).
* Total: 781 checks / 0 failed, 8 test files (`build/scripts/tests-run.log`).
* `verify_rootfs.py`: 60/60; package 19/19; QEMU Debian boot to login.
* `skyward-store-extract` was tested with synthetic userdata, not on a real
  device; `--from-store`'s auto path uses the same helper.
* GPU changes are diagnostic only; no GPU fix claimed until logs are analysed.

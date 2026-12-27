# erhai Debian 14 forky + Skyward dual boot

Debian **forky (testing, Debian 14)** arm64 on the **OnePlus Pad 2 Pro** (`erhai` /
OPD2413 / SM8750P), packaged as a **Skyward second-system zip** that dual-boots
alongside LineageOS 24.

The Debian rootfs runs the **unchanged Ubuntu erhai kernel + `vendor_boot`/DTB**
from [yzddmr6/onepluspad-2pro-mainline](https://github.com/yzddmr6/onepluspad-2pro-mainline).
Since **1.1.0** the rootfs targets **Debian forky testing** using standard Debian
suites only — **no backports and no package-version pins** — so it can
`apt full-upgrade` to Debian 14 stable, sid and later releases. Debian 13
(trixie) backports and version-specific workarounds are in [OBSOLETE/](OBSOLETE/).

> **Status (2026-12-27, 1.1.4):** Power follow-up: the charger/suspend
> interaction is erhai's custom `qcom_battmgr` charging driver (keeps
> `qcom-battmgr-charge` awake and vetoes suspend while charging; reading
> `wakeup_count` blocks) — `erhai-power-diag` 1.1.4 no longer hangs on it and
> an opt-in `erhai-charge-suspend` sleep hook pauses charging during sleep;
> the last “auto-boot” in the bundle was a clean userspace `reboot.target`, not
> ABL/poweroff. See `docs/POWER.md`. Camera report: front flicker is sensor
> exposure settling, Chrome camera and `erhai-torch-ctl` work. Earlier:
>
> **Status (2026-12-27, 1.1.3):** Camera bundles show the remaining camera
> issues are mostly layer/usage: libcamera is **single-owner** (second camera
> app gets `Device or resource busy`; `cam -l` sees 0 while another app holds
> it), Chrome needs the **PipeWire camera flag** (`erhai-chrome-camera`), the
> CN3927 focus motor **works** (manual slider + `--test-focus` added), the
> GNOME torch UI is unavailable under **KDE Plasma** (`erhai-torch-ctl`
> added), and the 1.1.2 field system carried **trixie/backports leftovers**
> (`libcamera0.7`, `gstreamer1.0-vaapi`) not in the clean image. 1.1.3 adds
> permission audit/repair (`erhai-permission-fix` + manifest),
> `erhai-system-audit`, `erhai-power-diag` and `docs/PERMISSIONS.md` /
> `docs/POWER.md`. Also:
>
> **Status (2026-12-25, 1.1.2):** The tester reports the patched hardware (GPU,
> Bluetooth, display, sensors import, etc.) works and **browser video
> acceleration works**; **the Pogo keyboard and the touch pen remain
> unknown/untested**. 1.1.1 field log: `qcom-va-driver-tests` 24/25 and AV1
> hardware **26/26** (AV1 decode now device-qualified); only the truncated
> `decoder/error-recovery` case fails. Remaining field reports — mpv hardware
> decode, “Android boots but Skyward recovery still says Debian”, front camera
> flicker and rear focus — are addressed with fixes/diagnostics in **1.1.2**
> ([docs/MEDIA.md](docs/MEDIA.md), [docs/SKYWARD-IMAGES.md](docs/SKYWARD-IMAGES.md),
> [docs/CAMERA.md](docs/CAMERA.md)); see [docs/STATUS.md](docs/STATUS.md).

## Releases

- **1.1.4** — power/shutdown follow-up: `erhai-power-diag` 1.1.4 (no hang,
  correct wakeup parsing, previous-boot-end, charger skip), opt-in
  `erhai-charge-suspend` sleep hook, qcom_battmgr charge-wake root cause;
  1.1.3→1.1.4 update pack.
- **1.1.3** — field analysis + tooling: camera single-owner/Chrome flag/FocusCamera
  manual slider/torch CLI; permission manifest + `erhai-permission-fix`;
  `erhai-system-audit` (legacy packages/desktop); `erhai-power-diag` (charger
  wake/shutdown analysis); 1.1.2→1.1.3 update pack.
- **1.1.2** — field fixes: `erhai-media-diag` + `LIBVA_DRIVER_NAME=qcom` +
  `/etc/mpv/mpv.conf` (mpv hardware decode), Skyward rw state-clear/exit-6
  (stale recovery fix), camera receiver `--quick`/`--test-focus` + FocusCamera
  logging/settle; 1.1.1→1.1.2 update pack.
- **1.1.1** — media acceleration matrix + AV1 kernel module, camera/flashlight
  log receivers, Skyward automatic Android image detection, 1.1.0 update pack.
- **1.1.0** — first **Debian forky** build, OBSOLETE Debian 13 backports,
  version-agnostic builder/scripts, 1.0.0 update pack.

See the [Releases page](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases).
The 2.4 GB Skyward zip is split into `<2 GiB` parts:

```sh
sha256sum -c SHA256SUMS.assets
cat debian14-forky-skyward-erhai-1.1.2.zip.part-00 debian14-forky-skyward-erhai-1.1.2.zip.part-01 \
  > debian14-forky-skyward-erhai-1.1.2.zip
sha256sum debian14-forky-skyward-erhai-1.1.2.zip
```

Asset tables/hashes: [release/ASSETS-1.1.2.md](release/ASSETS-1.1.2.md)
(and [1.1.0](release/ASSETS-1.1.0.md), [1.1.1](release/ASSETS-1.1.1.md)) and the
release notes ([1.1.0](release-notes/v1.1.0.md),
[1.1.1](release-notes/v1.1.1.md), [1.1.2](release-notes/v1.1.2.md)).
The 8 GB rootfs image is inside the zip and not uploaded separately.

### Update packs

| From | Pack | What it does |
|---|---|---|
| 1.0.0 (Debian 13) | `erhai-update-pack-1.0.0-to-1.1.0.tar.gz` | updates scripts only by default; opt-in `--dist-upgrade-forky --yes` converts trixie→forky in place (backup, 20–40 min, ≥6 GiB free; fresh 1.1.x install is safer) |
| 1.1.0 (forky) | `erhai-update-pack-1.1.0-to-1.1.1.tar.gz` | adds 1.1.1 scripts/overlay (media, camera/flashlight logs, Skyward auto-detect) without changing the forky base |
| 1.1.1 (forky) | `erhai-update-pack-1.1.1-to-1.1.2.tar.gz` | 1.1.2 field fixes: media-diag/mpv env+config, Skyward rw state-clear/exit 6, camera `--quick`/`--test-focus` + FocusCamera logging/settle; base unchanged |
| 1.1.2 (forky) | `erhai-update-pack-1.1.2-to-1.1.3.tar.gz` | 1.1.3: permission manifest/audit/repair, system audit (legacy packages/Plasma/torch), power diag, camera holders/desktop detection, FocusCamera manual slider, `erhai-torch-ctl`, `erhai-chrome-camera`; base unchanged |
| 1.1.3 (forky) | `erhai-update-pack-1.1.3-to-1.1.4.tar.gz` | 1.1.4: `erhai-power-diag` non-blocking/wakeup parsing/previous-boot-end/charger skip, opt-in `erhai-charge-suspend` hook; docs POWER/CAMERA; base unchanged |

Details: [docs/UPDATE-PACKS.md](docs/UPDATE-PACKS.md).

## Quick start (fresh 1.1.x install)

1. **Read [docs/FLASHING.md](docs/FLASHING.md)** and back up your Android boot set — especially **`boot.img`, `init_boot.img`, `dtbo.img`, and `vendor_boot.img`** so you can reboot back to Android.
2. Flash the Skyward recovery: `fastboot flash recovery skyward_erhai_los24_vendor.img; fastboot reboot recovery`.
3. Skyward → Install → `debian14-forky-skyward-erhai-<ver>.zip` → 16 GB+ area → **Dual boot → Debian 14 (forky)**.
4. Login `erhai` / `erhai`; check `cat /etc/os-release` (`forky`), `erhai-update-pack-info`, `sudo erhai-hw-diag`.
5. Keep your backup available in Debian (e.g. copy the four backup images to `/usr/share/erhai-dualboot/android-custom/`). 1.1.1 auto-detects the Android boot set Skyward saved in its userdata store; `--dry-run` shows the source, and the custom folder/`--from`/`--allow-bundled` remain explicit overrides.
6. Return to Android: `sudo skyward-to-android` (default zero-pads shorter images; `--no-force` exact). Custom kernels can be preserved via Skyward's saved store or `/usr/share/erhai-dualboot/android-custom/` — see [docs/CUSTOM-ANDROID.md](docs/CUSTOM-ANDROID.md).
7. Sensor import if needed: `sudo erhai-import-sensors-from-persist && sudo reboot`.
8. Camera/flashlight logs (1.1.1): `sudo erhai-camera-diag --target all --launch snapshot`.
9. If Debian does not boot, recover with fastboot; see [docs/RECOVERY.md](docs/RECOVERY.md).

## Documentation

| Guide | Contents |
|---|---|
| [docs/STATUS.md](docs/STATUS.md) | Current forky status, tester report, known issues, manual checklist |
| [docs/FLASHING.md](docs/FLASHING.md) | Requirements, backup, Skyward install, return to Android, recovery, sensors |
| [docs/BUILDING.md](docs/BUILDING.md) | Forky builder, `SUITE` policy, overlay, verifiers, package, 1.1.1 media/kernel |
| [docs/COMPATIBILITY.md](docs/COMPATIBILITY.md) | 40-feature scanner, forky vs Debian 13/GNOME 48 gap, camera/sensor findings |
| [docs/MEDIA.md](docs/MEDIA.md) | Adreno 830 codec matrix (AV1/HEVC/H.264/VP8/VP9 de/en), qcom-va-driver, AV1 kernel patches, software fallbacks |
| [docs/CAMERA.md](docs/CAMERA.md) | Why GNOME Snapshot failed, log receivers for rear/front/flashlight |
| [docs/SKYWARD-IMAGES.md](docs/SKYWARD-IMAGES.md) | Skyward saved-store auto-detection and automatic Android image restore |
| [docs/UPDATE-PACKS.md](docs/UPDATE-PACKS.md) | 1.0.0→1.1.0, 1.1.0→1.1.1, 1.1.1→1.1.2 and 1.1.2→1.1.3 update packs |
| [docs/PERMISSIONS.md](docs/PERMISSIONS.md) | Clean rootfs ownership, `/etc` repair, setuid, legacy-package/Plasma audit |
| [docs/POWER.md](docs/POWER.md) | Charger-connected suspend/wake and power-off auto-boot analysis and `erhai-power-diag` |
| [docs/RECOVERY.md](docs/RECOVERY.md) | `/skyward/map is missing`, raw init_boot, fastboot restore |
| [docs/CUSTOM-ANDROID.md](docs/CUSTOM-ANDROID.md) | Preserving a custom Android kernel / boot set |
| [OBSOLETE/README.md](OBSOLETE/README.md) | Debian 13 backports and version-specific workarounds (not used by 1.1.x) |
| [docs/DETAILED-GUIDE.md](docs/DETAILED-GUIDE.md) | Historical 1.0.0 engineering guide (Debian 13) |

## Repository layout

```
build/            forky rootfs builder, overlay delta, scripts, tests, verifiers,
                  compatibility matrix, media patches, camera/flashlight/audit reports
OBSOLETE/         Debian 13 (trixie) backport scripts, Mesa 26.1.6 fix, private iio
update-packs/     script/overlay update packs and trixie→forky conversion helper
release/          user-facing scripts, evidence, asset manifests
docs/             build/flash/status/media/camera/Skyward/update-pack guides
release-notes/    per-release notes
.github/          CI
```

## Build target policy

- **Now → Debian 14 stable**: default target **forky testing** (`SUITE=forky`), standard
  forky/-updates/-security suites; no backports/pins.
- **After Debian 14 becomes stable**: build the same tree with `SUITE=stable
  UPDATE_SUITE=stable-updates SECURITY_SUITE=stable-security` (or the stable
  codename). Nothing in the active builder/scripts pins a package version.
- **sid / Debian 15+**: `SUITE=sid UPDATE_SUITE= SECURITY_SUITE=` or next testing
  suite; `apt full-upgrade` from a forky install is intended to keep working.

## Known issues / out of scope

- **Pogo keyboard/touchpad and touch pen: unknown/untested**.
- **GNOME Snapshot** camera detection: Debian 13's PipeWire/libcamera 0.7 vs IPA 0.8
  split is gone on forky (libcamera 0.8 only); an XDP/WirePlumber start-order bug
  is still a possible failure mode. Use `erhai-camera-diag` and see
  `docs/CAMERA.md`; front camera remains unverified.
- **Sensors**: distribution `iio-sensor-proxy` 3.9 + `libssc2`; the old private
  Debian 13 backport is OBSOLETE. SSC stream-delivery tuning is a no-op with stock
  libssc2 (wake-up delivery used); confirm with `monitor-sensor`.
- **erhai-physical-platform.service**: Ubuntu early-initramfs VM-identity fix not
  ported (outside the 40-row table).
- **Media**: hardware supports H.264/HEVC/VP9/AV1 decode and H.264/HEVC encode;
  **VP8 de/en and VP9 encode are software-only**; AV1 hardware decode is enabled
  with the patched kernel module in 1.1.1 and must be qualified on device
  (`erhai-media-diag`, `qcom-va-driver-tests`); dav1d is the fallback.
- Ubuntu-only: snapd/Snap, GunyahVM, qcom NPU, Resources, erhai APT/apps/kernel/
  firefox. Waydroid optional.
- Unlocking/flashing/switching can wipe data; keep backups; never fastboot raw
  `init_boot.img`.

## Provenance

Derived from yzddmr6's Ubuntu erhai port
([onepluspad-2pro-mainline](https://github.com/yzddmr6/onepluspad-2pro-mainline))
and AHin16/Skyward `0.6.1_Hinser` + `skyward-vendor-boot.patch`. Original
integration work is GPL-2.0-only; third-party components/firmware keep their
licenses ([NOTICE](NOTICE)); firmware is not relicensed.

## License

[GPL-2.0-only](LICENSE), except third-party components which retain their licenses.

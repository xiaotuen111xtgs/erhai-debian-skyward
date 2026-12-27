# Changelog

## v1.1.4 — 2026-12-27 (Debian forky) — power/shutdown follow-up

### Fixed / added

- **Why the charger blocks suspend (root cause)**: erhai's custom
  `qcom_battmgr` charging driver (`erhai_should_stay_awake`) keeps
  `qcom-battmgr-charge` awake for online non-SDP/CDP chargers, and
  `qcom_battmgr_prepare_sleep` vetoes suspend while `charge_awake`; reading
  `/sys/power/wakeup_count` blocks while that wakeup event is in progress
  (`pm_get_wakeup_count(block=true)`). D2 (91 %, charging, auto) hung exactly
  there; D1 (unplugged) read wakeup_count=63 with `qcom-battmgr-charge`
  `active_since=0`. Not generic kernel/ABL, not `init_boot`/`boot.img`.
- **`erhai-power-diag` 1.1.4**: timeout on every blocking sysfs/debugfs read;
  wakeup_sources read first and parsed correctly (`active_now` =
  `active_since != 0`, history separate, `qcom-battmgr-charge` explained);
  `charge_behaviour`/thresholds/`charge_contract`; `--test-suspend` skips by
  default with charger online (`--allow-charge` to force), detects actual
  suspend from PM dmesg entries instead of `systemctl` exit time; classifies
  previous-boot end (`clean-reboot`/`clean-poweroff`/`panic/watchdog`), collects
  2000 previous-boot lines + logind/PowerDevil/user journal; Ctrl-C saves a
  partial bundle; `last` optional.
- **Opt-in `erhai-charge-suspend`** (`/usr/sbin`) + `erhai-charge-sleep-hook`
  (`/usr/libexec`): installs `systemd-suspend.service.d/10-erhai-charge.conf`;
  pre-hook sets `charge_behaviour=inhibit-charge`, waits for the charger wake
  source to release, post-hook restores `auto`; pauses charging during sleep;
  aborts quickly if not released. Not enabled by default.
- **Shutdown/auto-boot**: D1's previous boot ended in a clean userspace
  `systemd-reboot.service`/`reboot.target` (no panic/pstore); not evidence of
  ABL auto-boot after poweroff. 1.1.4 reports `previous-boot-end.txt`; test
  KDE **Shut Down** vs Restart; a real `poweroff.target` + power-on is
  ABL/charging boot. No boot.img/init_boot change.
- Docs POWER/CAMERA/UPDATE-PACKS; update pack `1.1.3→1.1.4`.

### Verified / pending

- Rootfs 103/103, GNOME 18/18, package 21/21, QEMU, update pack fixture; see
  `release-notes/v1.1.4.md`.
- **Device acceptance**: run new `erhai-power-diag` with/without charger (no
  hang), `erhai-charge-suspend install` + suspend with charger, KDE Shut Down
  previous-boot-end check; camera topic deferred.


## v1.1.3 — 2026-12-27 (Debian forky) — field analysis + tooling

### Added

- **Camera analysis/tooling**: `erhai-camera-diag` 1.1.3 detects camera
  holders/`camera_busy` and the active desktop (GNOME Shell vs KDE
  Plasma/Hyprland), warns when `cam -l`/front launch is blocked by a busy
  camera, and keeps `--quick`/`--test-focus`; `erhai-focus-camera` gains a
  manual focus slider (0..1023) for diagnosing the CN3927 VCM (field bundles
  show it moves and converges to 320) and GNOME Snapshot’s missing AF;
  `erhai-torch-ctl` tests the torch headlessly; `erhai-chrome-camera` and
  `/etc/chromium.d/erhai-pipewire-camera` launch Chromium-family browsers with
  `WebRtcPipeWireCamera` (Chrome needs the PipeWire camera portal; `--preload`
  uses libcamera-v4l2). Camera is single-owner: close the first app before
  opening another; `docs/CAMERA.md` documents D1/D2 evidence.
- **Permissions**: clean-image manifest (`rootfs-manifest.tsv.gz`),
  `erhai-permission-fix --audit|--apply|--check` (restores `/etc` etc.,
  preserves modes/setuid, avoids destructive recursive chown), and
  `docs/PERMISSIONS.md`. Clean 1.1.2/1.1.3 `/etc` is root:root; the field
  system had `/etc` erhai-owned and trixie leftovers (`libcamera0.7`,
  `gstreamer1.0-vaapi`) — not from the clean image.
- **System audit**: `erhai-system-audit` — ownership/setuid, legacy
  trixie/backports packages, apt sources, desktop/GNOME Shell/Plasma, camera
  holders, browsers, charger/wakeup summary.
- **Power diagnostics**: `erhai-power-diag` (`--test-suspend`) collects
  power supplies/wakeup_sources/suspend_stats, dmesg/journal incl. previous
  boot, pstore/ramoops, last -x, misc BCB; `docs/POWER.md` separates
  kernel/PM wakeups from ABL charging boot and answers the boot.img/init_boot
  question (init_boot cannot cause suspend/power-off; Debian uses the Ubuntu
  kernel in boot.img, which can affect kernel PM but cannot power on from off).
- Update pack `1.1.2→1.1.3`; tests/verifier/evidence updated.

### Known

- Front camera flicker, rear focus sharpness and charger wake/power-off still
  need the new bundles (`--quick`, `--test-focus`, `erhai-power-diag`, Android
  power-off test); no speculative hardware/power change in 1.1.3.
- The 2026-12-27 field system runs KDE Plasma with trixie leftovers; clean
  1.1.x boots GNOME and has libcamera 0.8 only.


## v1.1.2 — 2026-12-25 (Debian forky) — field fixes

### Fixed

- **Media diag / mpv**: `erhai-media-diag` now matches the lowercase
  `qcom-iris-decoder`/`qcom-iris-encoder` cards, selects
  `LIBVA_DRIVER_NAME=qcom` for `vainfo`, exports `GST_VA_ALL_DRIVERS=1` for the
  GStreamer probe, prints V4L2 formats/VA profiles/`vaav1dec` and reports the
  mpv binary/config/hwdec line. 1.1.1 field log: qcom tests 24/25 (only
  truncated `decoder/error-recovery`), AV1 26/26 → AV1 hardware **qualified**.
  `LIBVA_DRIVER_NAME=qcom` is set in `/etc/environment`, profile.d and
  environment.d; `/etc/mpv/mpv.conf` sets `hwdec=auto-safe` (mpv default is
  software; not a driver/mpv bug).
- **Skyward stale recovery state**: a real `skyward-to-android` mounts
  `/metadata` read-write from the start (dry-run stays ro); `metadata_ensure_rw`
  remounts with verification/fallback; if a patchable state still cannot be
  cleared, the script stops with **exit 6** instead of rebooting stale;
  `--allow-stale-state` restores boot-anyway. Fixes “Android boots but Skyward
  recovery still says Debian” (`occupied` left behind when 1.1.1 best-effort
  remount/write failed). `skyward-status` evidence documented.
- **Camera/focus/flashlight**: `erhai-camera-diag` 1.1.2 writes the bundle to the
  invoking desktop user's home (`lai92` or `erhai`), adds `--quick` (15 s/phase)
  and `--test-focus` (CN3927 VCM get/set 0..1023 + restore), and dumps
  sc1300cs/sc820cs/cn3927 subdev controls. `erhai-focus-camera` logs every
  tap/VCM move/Tenengrad score/best/error and waits 2 frames per VCM move
  (was 1). Front flicker and rear focus remain device-diagnosed (no speculative
  sensor/register change); see docs/CAMERA.md.
- Tests: skyward-to-android **238** checks (exit-6 + `--allow-stale-state`
  covered); auto-detect 133, store 21, status 122, via-recovery 99.
- Update pack `1.1.1→1.1.2` (scripts + forky overlay; no kernel/rootfs package
  change); 1.1.2 image/zip and release assets.

### Known/remaining

- Front camera flicker and rear focus need the camera bundle (`--quick`).
- mpv: if `--no-config --hwdec=vaapi --vo=gpu` still fails while browser works,
  collect the `--msg-level` output; not reproduced without the tablet.
- Skyward fix verified by fixtures; re-run the round trip on the tablet.
- Keyboard/touch pen still unknown; `erhai-physical-platform.service` fails.


## v1.1.1 — 2026-12-25 (Debian forky)

### Added

- **Media**: forky `qcom-va-driver` 1.1.0 + tests, FFmpeg 9.1, GStreamer 1.28
  VA/VPX/dav1d; AV1-capable patched `qcom-iris.ko` (NOSHOW/POC/tier) with stock
  backup + `erhai-media-av1` toggle; `erhai-media-diag`; env ranks; docs/MEDIA.md.
  AV1 experimental/device-qualification pending; VP8 de/en and VP9 encode are
  software-only (no Iris hardware codec); H264/HEVC de/en + VP9 decode + AV1
  decode hardware path; dav1d/libvpx fallbacks.
- **Camera/flashlight log receivers**: `erhai-camera-diag` (`--target
  rear|front|flashlight|all`, `--launch snapshot|focus|front`), wrapper
  `erhai-flashlight-diag`, `erhai-torch-state`; root cause of Debian 13 Snapshot
  failure (0.7/0.8 IPA split) fixed by forky; XDP/WirePlumber ordering workaround
  documented; GNOME 51 extensions metadata 48–52 + kimpanel patches.
- **Skyward auto-detect**: `skyward-to-android` resolves the saved Android boot
  set from raw userdata (no `/dev/block/by-name`); validates AREA/extents/SHA;
  fails closed if a saved set is advertised but unusable; `--allow-bundled`,
  `--no-store`, `--from`; legacy store support; `--dry-run` source.
  `skyward-store-extract` rewritten. Tests: 133 auto-detect + 21 store extract.
- Update pack `1.1.0→1.1.1` (scripts + overlay + AV1 module + stock backup;
  `erhai-media-av1`), packages `qcom-va-driver-tests`/`lz4`.
- AV1 kernel patches 0001..0003 + build record under `build/media/`.

### Verification

- 1.1.1 rootfs 88/88, GNOME 51 18/18, package 21/21, QEMU login 41 s (erhai
  7.4 kernel, image unchanged); image `f2552f9a…`, zip `436ba8fb…`.
- Update pack offline install/dry-run; 1.0.0 pack scripts-only/convert-only/dry-run.
- Skyward tests 133+21, existing suite 920; camera/media syntax and host smoke.
- **Device tests still required**: AV1/media decode/encode, camera front/Snapshot,
  flashlight, Skyward real-store round trip, 1.0.0 full in-place upgrade.


## v1.1.0 — 2026-12-25 (Debian forky)

First **Debian forky (testing, Debian 14)** release, replacing Debian 13 trixie +
backports.

### Changed / added

- Builder targets forky (`SUITE`/`UPDATE_SUITE`/`SECURITY_SUITE`, default forky);
  standard forky/-updates/-security only, no backports/pins/Default-Release.
- Forky native stack: GNOME 51, Mesa 26.3.2 (A830 native, no binary patch),
  libcamera 0.8 only, PipeWire 1.6.12, WirePlumber 0.5.21, iio-sensor-proxy 3.9 +
  libssc2, qcom-va-driver 1.1.0, FFmpeg 9.1, GStreamer 1.28, Python 3.14.
- `OBSOLETE/`: trixie rootfs-work/pins/logs, Mesa 26.1.6 A830 patch, private
  iio-sensor-proxy backport, custom erhai-iris-vaapi driver, old verifiers.
- GNOME 51 extensions: metadata 48–52, erhai-torch/charge-indicator verified,
  kimpanel patched; dynamic GNOME verifier (`verify_gnome_extensions.py`).
- Version-agnostic verifiers: rootfs 88/88, package 21/21, GNOME 18/18; no exact
  package versions; capability floors only (Mesa ≥26.3, GNOME ≥50).
- Camera root cause identified: Debian 13 PipeWire/libcamera 0.7 vs IPA 0.8 split
  (forky 0.8-only); XDP/WirePlumber ordering remains a log-receiver target.
- forky GDM 51 `XorgEnable=false` alongside legacy `WaylandEnable=true`.
- Update pack 1.0.0→1.1.0 (`--scripts-only` default, opt-in
  `--dist-upgrade-forky --yes` with apt-state backup, source conversion and
  fail-closed handling).
- 1.1.0 rootfs image `d1575cc2…`, zip `c40f94b5…` (2,388,368,599 B), QEMU boot
  to login in 40 s (erhai 7.4 kernel), image byte-identical after boot.
- 1.1.0 does **not** yet include media matrix/AV1 kernel module, camera/flashlight
  log receivers or Skyward auto-detect; those are v1.1.1.

### Known issues

- **Pogo keyboard/touchpad and touch pen: unknown/untested**.
- Sensors use distro iio 3.9 + stock libssc2 (stream-delivery tuning no-op); verify.
- Camera front / Snapshot portal, media hardware, and forky hardware re-test are
  pending on-device verification.
- `erhai-physical-platform.service` still fails (early-initramfs VM identity).
- Ubuntu-only: snapd/Snap, GunyahVM, qcom NPU, Resources, erhai APT/apps/kernel/
  firefox.


## v1.0.0 — 2026-12-24

First public release: Debian 13 (trixie) arm64 + Skyward dual boot for the
OnePlus Pad 2 Pro (`erhai` / OPD2413), using the unchanged Ubuntu erhai kernel /
`boot` / `vendor_boot` and stock LOS24 `dtbo`.

### Added

- Debian 13 rootfs (GNOME 48, PipeWire, libcamera 0.7/0.8, tuned/tuned-ppd,
  iio-sensor-proxy, etc.) and Skyward second-system package.
- Vendor_boot-aware Skyward recovery (`skyward-vendor-boot.patch`,
  `build/skyward-ours`), and return-to-Android tooling (`skyward-to-android`,
  `skyward-status`, `skyward-request-debian`, `skyward-backup-android`,
  `skyward-store-extract`).
- Mesa A830 speedbin wildcard fix (`0xffff44050001`, pre-applied; originals
  kept for `--revert`).
- Bluetooth `erhai-bt-address` Python 3.13 HCI bind fallback.
- Hardened first-boot SSC sensor registry import (persist fallbacks, `--force`,
  in-tree symlinks, tolerant socinfo, `/run` log, unit ordering).
- 40-feature compatibility scanner (`erhai-hw-diag`, `erhai-compat-report`,
  `build/compat/matrix.json`) and static Ubuntu-vs-Debian gap study.
- `skyward-to-android` default `--force` zero-padding; `--no-force` exact size.
- GitHub guides: build, flash, recovery, status, custom Android, compatibility.
- Release asset tooling and split-zip release (`<2 GiB` parts).

### Fixed

- First-run lookups: GPU1 llvmpipe fallback no longer fails GPU; display
  `connected\n`; Bluetooth address from `bluetoothctl`; battery `Battery\n`;
  Debian by-name absence; USB keyboard mistaken for Pogo keyboard.
- Custom 64 MiB boot images no longer require `--force` manually.
- Sensor import no longer fails on persist path/symlink/socinfo/race cases.

### Known issues

- **Pogo keyboard/touchpad and touch pen: unknown/untested** (tester report).
- SSC sensors: import path hardened; tester reports the patched hardware works; record final state with `erhai-hw-diag`.
- Camera preview unverified (`csiphy 4 init fail`); nodes and Snapshot present.
- `erhai-physical-platform.service` fails: Ubuntu early-initramfs VM-identity
  correction not ported (outside the 40-row table).
- GNOME 48 vs Ubuntu GNOME 50: auto-brightness curve, brightness persistence,
  power-key lock, external-touch mapping and tablet OSK are Ubuntu GNOME 50
  patches; approximations only.
- Ubuntu-only: snapd/Snap, GunyahVM, qcom NPU, Resources, erhai APT/apps/kernel/
  firefox. Waydroid optional.

### Verification

rootfs 68/68; package 19/19; QEMU boot to login; 826 script checks / 9 files;
sensor-import 15; BT bind on Python 3.13.5 and 3.14.4; original release manifest
77/77 (the four Android backup images ship in `android-backup.tar.zst`); release
assets verified via `SHA256SUMS.assets`.

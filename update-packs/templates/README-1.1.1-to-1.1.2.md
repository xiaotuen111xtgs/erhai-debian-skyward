# erhai update pack: 1.1.1 (forky) → 1.1.2 (forky)

This pack updates an existing **1.1.1 Debian forky** install with the 1.1.2
fixes for the three field reports (media/mpv, Skyward stale-recovery state,
camera/focus/flashlight logging). It does **not** change suites, the kernel,
modules/firmware, boot/vendor_boot, dtbo, Skyward init_boot or the rootfs
package base.

```sh
sudo ./install.sh                 # scripts + forky overlay delta (default)
sudo ./install.sh --scripts-only  # scripts only
./install.sh --dry-run
```

After install: **reboot** (needed for `/etc/environment`, profile.d and the new
`erhai-focus-camera`), then:

```sh
erhai-update-pack-info
erhai-media-diag                  # now shows V4L2/VA/AV1/vaav1dec and mpv state
sudo skyward-to-android --dry-run # state plan; real run clears state rw
sudo erhai-camera-diag --help     # --quick, --test-focus
```

## What changes

- **Media / mpv (`docs/MEDIA.md`)**: `erhai-media-diag` 1.1.2 fixes the
  1.1.1 false negatives (lowercase `qcom-iris-decoder`/`-encoder` cards, missing
  `LIBVA_DRIVER_NAME=qcom` for `vainfo`, missing `GST_VA_ALL_DRIVERS=1` for the
  GStreamer probe) and reports mpv/config state. Ships `LIBVA_DRIVER_NAME=qcom`
  in `/etc/environment`, `/etc/profile.d/erhai-video.sh` and
  `/usr/lib/environment.d/60-erhai-video.conf`, plus `/etc/mpv/mpv.conf` with
  `hwdec=auto-safe`. mpv does not enable hardware decoding by default; the
  qcom driver itself was already shown working by the 1.1.1 field log
  (`qcom-va-driver-tests` 24/25, AV1 26/26; only the truncated-stream
  `decoder/error-recovery` case fails, unrelated to playback).
- **Skyward state (`docs/SKYWARD-IMAGES.md`)**: a real `skyward-to-android` now
  mounts `/metadata` **read-write from the start** (dry-run stays ro), remounts
  and verifies if it was already ro, and **stops before rebooting with exit 6**
  when a patchable `occupied`/`written`/`switching` state could not be cleared.
  `--allow-stale-state` boots anyway. This fixes the “Android boots but Skyward
  recovery still says Debian” report (the state was left with `occupied = _b`
  when the 1.1.1 best-effort remount/replace failed; the script warned and
  rebooted anyway).
- **Camera/focus/flashlight (`docs/CAMERA.md`)**: `erhai-camera-diag` 1.1.2
  writes the bundle to the **invoking desktop user's home** (not `/home/erhai`
  when that account is not the session user), adds `--quick` (15 s/phase) and
  `--test-focus` (CN3927 VCM get/set 0..1023 + restore), and dumps
  `sc1300cs`/`sc820cs`/`cn3927` V4L2 subdev controls. `erhai-focus-camera` logs
  every tap/VCM move/Tenengrad score/best/error to stderr and waits **2 frames**
  after each VCM move instead of one. No speculative register change is made
  for front flicker or rear focus without the bundle.
- Scripts: `skyward-switch-common.sh` robust `metadata_ensure_rw`; updated
  tests (`test-skyward-to-android.sh` 238 checks).

## Verification

- `erhai-camera-diag`/`erhai-focus-camera`/`erhai-media-diag`/skyward scripts:
  syntax + fixture tests; skyward suite 238 + 133 + 21 + 122 + 99.
- 1.1.2 image/rootfs and release evidence: see `release-notes/v1.1.2.md`,
  `release/evidence/`.
- **Still device tests**: run `erhai-media-diag` + `mpv` on the tablet (the
  field log predates the probe/env fix); re-run `skyward-to-android` and check
  `skyward-status` before rebooting; capture the camera bundle (`--quick
  --target all --launch snapshot --no-wait`, then `--target rear --launch focus
  --test-focus`).

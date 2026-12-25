# Camera and flashlight logging (1.1.1)

Report (2026-12-25): **GNOME Camera (Snapshot) cannot detect cameras, while the
dedicated rear-camera app works**. `erhai-camera-diag` captures the evidence for
rear, front and flashlight; `erhai-flashlight-diag` is a wrapper for the torch.

## Why the two apps differ

- **Rear Focus Camera** (`/usr/libexec/erhai-focus-camera`, desktop
  `io.github.erhai.FocusCamera.desktop`) uses GStreamer **`libcamerasrc`**
  directly: `libcamera 0.8` → `ipa_softisp.so` + `ipa/softisp/*.yaml`, with a
  hardcoded rear sensor (`/base/soc@0/cci@ac7b000/i2c-bus@1/camera@36`,
  `sc1300cs`, autofocus `cn3927`). No portal, no PipeWire.
- **GNOME Snapshot** is an Aperture + PipeWire camera-portal app:
  `pipewiredeviceprovider`/`pipewiresrc` → XDP `org.freedesktop.portal.Camera`
  (`AccessCamera`, `IsCameraPresent`, `OpenPipeWireRemote`). It does **not** use
  `libcamerasrc`.

Two failures matched the Debian 13 stack:

1. **libcamera 0.7/0.8 split**: `libspa-libcamera.so` linked libcamera 0.7 while
   only the 0.8 IPA (`ipa_softisp.so`) was installed. Fix: forky has
   **libcamera 0.8 only** (one ABI, one IPA), matching FocusCamera and
   `gstreamer1.0-libcamera`; the old split is gone.
2. **XDP / WirePlumber start-order bug** (upstream xdg-desktop-portal#2143,
   debian-sheng#20): WirePlumber starts before the portal; `IsCameraPresent=true`
   and `OpenPipeWireRemote` succeeds but Snapshot's device provider sees zero
   devices. Workaround if cameras are still missing after the forky update:
   open Snapshot once (activates the portal), then
   `systemctl --user restart wireplumber`, reopen Snapshot. A login-time service
   restarts WirePlumber but resets audio/camera routing; **not shipped by
   default** — confirm with the log receiver first.
- Front sensor (`sc820cs`, csiphy5) is untested by any app; `csiphy 4 init fail`
  is a rear-PHY boot message and does not prevent the working rear path.

## Log receivers

```sh
# all three phases in one bundle (rear -> front -> flashlight), interactive 60 s each
sudo erhai-camera-diag --target all
# launch the test app automatically with debug logging
sudo erhai-camera-diag --target all --launch snapshot
sudo erhai-camera-diag --target rear --launch focus
sudo erhai-camera-diag --target front --launch front
sudo erhai-camera-diag --target flashlight
sudo erhai-flashlight-diag            # same as --target flashlight
```

Options: `--duration SECONDS` (default 60), `--output DIR` (default
`/home/erhai/erhai-camera-diag-<ts>` + `.tar.gz`), `--user USER`, `--launch
none|snapshot|focus|front`, `--extra-log FILE`, `--no-wait`, `--lead SECONDS`,
`--allow-nonroot`. The scripts are read-only (no sysfs writes, service restarts or
config edits; optional app launch is terminated at the end of its phase). They
autodetect tools/units; no GNOME/libcamera versions are hardcoded.

Each bundle contains per-phase journal windows, camera/V4L2/media topology,
`cam -l`, IPA/ldd pairing, kernel/dmesg, PipeWire/xdg-desktop-portal/Snapshot/
FocusCamera logs, GNOME Shell/extension state, GSettings/dconf, LED sysfs,
logind sessions, `erhai-torch` state, `summary.txt`, `facts.txt` and tools.
Send the tarball with notes on what you saw in each phase. Sanitize if needed
(it contains device-specific state; no serial is deliberately collected, but
review before posting).

### Reproduce each target

- **rear**: open GNOME Snapshot (note "No camera found" vs camera list; select
  rear, preview, photo), then open Rear Focus Camera (preview, tap focus, photo).
- **front**: Snapshot → front camera; if unlisted, run `cam -l` and
  `cam -c <front-index> -C 10 -F /tmp/erhai-front-#.ppm`.
- **flashlight**: Quick Settings → Torch slider (on, brightness/presets, off/on/off);
  keep screen unlocked (logind must see `erhai` as owner). LEDs:
  `white:flash-0` + `white:flash-1`; `erhai-torch` writes both via logind
  `SetBrightness('leds', …)`; `flash_strobe` is not used. `erhai-torch` metadata
  48–52 and GNOME 51 API audit passed; `charge-indicator`/`kimpanel` were fixed
  for GNOME 51.

## Expected outcome on forky

With libcamera 0.8 only, the Snapshot path should enumerate cameras unless the
XDP/WirePlumber ordering bug reproduces. Use `erhai-camera-diag` to confirm:
if `cam -l` sees both cameras and PipeWire has `media.role=Camera` nodes,
`IsCameraPresent=true`, but Snapshot sees none, it is the ordering bug; test the
`restart wireplumber` workaround and report. Front camera hardware and flashlight
brightness/current are separate manual checks. Details and evidence:
`build/camera/REPORT.md`, `build/gnome-ext/REPORT.md`.


## 1.1.2 — field report, focus and front-flicker diagnostics

The 2026-12-25 field report: GNOME Snapshot still did not yield a complete
camera log; the **front camera shows occasional flicker**; the **rear camera
cannot focus**. No camera bundle was captured yet, so the causes below are the
checks the new receiver is designed to separate; 1.1.2 does not claim a
hardware fix without that evidence.

### Receiver fixes (why the log was hard to get)

- Default output now follows the **invoking desktop user's home** (`lai92` as
  well as `erhai`): `$HOME/erhai-camera-diag-<ts>/` + `.tar.gz`; the bundle and
  tarball are chowned to that user. 1.1.1 preferred `/home/erhai` when it
  existed, so a non-`erhai` user could end up with the log in another account's
  home.
- `--quick` gives a **complete** short bundle (15 s per phase, 1 s lead) when a
  3×60 s run is too long; `--duration` still overrides, and Ctrl-C/TERM always
  finalises the partial bundle and tarball.
- `--test-focus` exercises the CN3927 VCM through the `cn3927 focus` V4L2
  subdev (get/set `focus_absolute` 0..1023, restore) and logs the controls;
  the preflight now dumps `sc1300cs`/`sc820cs`/`cn3927` subdev controls.
- `erhai-focus-camera` logs every tap, VCM move, Tenengrad score, best focus,
  low-detail revert and error to stderr (captured as `app-focus-camera.log`),
  and waits **2 frames (~70 ms)** after each VCM move instead of one.

Run these first:

```sh
# fast complete bundle: rear (Snapshot + FocusCamera) -> front -> flashlight
sudo erhai-camera-diag --quick --target all --launch snapshot --no-wait
# or let FocusCamera run during the rear phase; snapshot's launch applies to rear/front
sudo erhai-camera-diag --quick --target all --launch focus --no-wait
# dedicated rear focus trace:
sudo erhai-camera-diag --target rear --launch focus --test-focus      --duration 30 --no-wait
# front flicker:
sudo erhai-camera-diag --quick --target front --launch front --no-wait
```

### Rear focus

- **GNOME Snapshot does not autofocus**: its libcamera 0.8 `simple` IPA has no
  AF algorithm; only **Rear Focus Camera** (`erhai-focus-camera`) sweeps the
  CN3927 VCM in software (coarse 0..1023 by 128, then ±64 around the best
  Tenengrad score). If “cannot focus” was tested in Snapshot, that is expected;
  use Rear Focus Camera and tap the subject.
- In FocusCamera, the status line distinguishes:
  - `对焦马达不可用 ...` — `/dev/v4l-subdev*` not found, `cn3927 focus` missing,
    or `VIDIOC_G/S_CTRL` failed (driver/I2C/runtime-PM/power);
  - `画面细节不足，已恢复焦点` — low-texture scene/metric gave no clear peak;
    try a textured subject;
  - `已对焦，可点按画面重新对焦` — a best position was set; if the image is
    still soft, the VCM/lens mapping or optics is suspect.
- `--test-focus` shows whether writes read back and whether the motor responds
  while streaming; the bundle keeps `app-focus-camera.log`, `focus-test.txt`,
  `subdev-controls.txt`, `dmesg` and kernel journal. `cn3927` init is
  `0xed=0xab; 0x06=0x84; 0x07=0x01; 0x08=0x6f`; focus is 10-bit at 0x03/0x04;
  supplies are `vio`/`vaf`. The 1.1.1→1.1.2 sets `SETTLE_FRAMES=2`; if focus
  still fails, the logs say whether it is the motor/control path or scoring.

### Front flicker

- Possible layers: sensor AE/AWB/anti-flicker (the SC820CS driver exposes
  exposure/gain/vblank/flip only; no 50 Hz anti-flicker control in the simple
  IPA), CSI/PHY or power (`csiphy5`/`sc820cs`, `csiphy 4 init fail` boot note is
  the rear PHY), or panel/GTK presentation. A `--target front --launch front`
  bundle records subdev controls, `cam` capture log, `dmesg`/CSI errors,
  libcamera IPA pairing and PipeWire/portal state. Note whether the flicker is
  brightness pulsing (AE/banding), colour cycling (AWB), horizontal rolling
  bars (50 Hz lighting), or tearing (CSI/presentation); that plus the bundle
  separates the causes. No speculative sensor/register hack is applied in 1.1.2.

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

## 1.1.3 — field analysis of the 2026-12-27 camera bundles (D1/D2)

Two bundles were captured on the 2026-12-27 session (user `lai92`, KDE Plasma
session):

- **D1** `erhai-camera-diag-20261227-030711` (launch=front, 60 s/phase)
- **D2** `erhai-camera-diag-20261227-032751` (launch=front, 60 s/phase)

### What the logs show

* **One camera app at a time is hardware/libcamera ownership, not a rootfs
  bug.** In both bundles `cam -l` failed at preflight with:
  `sc1300cs 11-0036: Unable to set controls: Device or resource busy` and
  `msm_csiphy4[1] -> msm_csid0[0]: Device or resource busy` → “Available
  cameras:” empty (`cam -l` sees 0). Something already held the rear sensor.
  * **D1:** Snapshot PID 19848 was open since 03:04; FocusCamera PID 19776
    opened at 03:07:31 and its sweep worked (previous focus 384 → coarse best
    384 → fine best 320 → `focus set to best=320`). Snapshot then failed at
    03:07:47/54/55 with `Could not start camerabin: Element failed to change
    its state` — **the camera was busy in FocusCamera**, not the old 0.7/0.8
    split or the portal.
  * **D2:** FocusCamera PID 7226 ran 03:28:53–03:29:01; its sweep logs:
    `previous_focus=384`, coarse scores `256:5.56e-03`, fine scores
    `192:5.95e-03 256:1.57e-02 320:3.61e-02` → `focus set to best=320`; the app
    exited at 03:29:01. Snapshot PID 8346 started at 03:29:08, called
    `OpenPipeWireRemote` at 03:29:09; WirePlumber configured the stream
    (1920x1080, soft ISP) and worked. **The second app succeeds once the first
    one closes.**
  * Therefore: close Snapshot / FocusCamera / Chrome / any other camera app
    before starting another; `cam -l` and `--launch front` only work when no
    camera app holds the sensor. `erhai-camera-diag` 1.1.3 detects the busy
    state (`camera_busy=yes`, `preflight/camera/holders.txt`) and warns
    instead of silently treating it as “no cameras”.
* **Chrome cannot see the cameras because it does not use the libcamera
  path.** The qcom-camss `/dev/video2..21` nodes are ISP/VFE nodes, not UVC
  cameras; Chrome/Chromium enumerates V4L2 (or the PipeWire camera portal only
  when the feature is enabled). D2 packages do not even include Chrome (it is
  a manual install); the same applies to Chrome on other Linux phones.
  * Enable `chrome://flags/#enable-webrtc-pipewire-camera`
    (`WebRtcPipeWireCamera`) and restart Chrome, or launch it with
    `erhai-chrome-camera` (adds `--enable-features=WebRtcPipeWireCamera`).
    Then it uses the xdg-desktop-portal Camera interface + PipeWire, the same
    path as Snapshot; close other camera apps first.
  * `erhai-chrome-camera --preload` additionally sets
    `LD_PRELOAD=/usr/libexec/aarch64-linux-gnu/libcamera/v4l2-compat.so`
    (`libcamera-v4l2` is installed; Chromium's sandbox may clear LD_PRELOAD —
    try the flag first). `erhai-chrome-camera --list` shows detected browsers.
  * Firefox (PipeWire camera) or GNOME Snapshot are alternatives; under KDE
    Plasma, the portal in use must provide `org.freedesktop.portal.Camera`
    (Snapshot worked in D2 under Plasma, so the portal path is present).
* **Rear focus:** the CN3927 VCM **works** — both bundles show focus moving,
  Tenengrad scoring and convergence to 320 (not “motor unavailable”). So
  “cannot focus” is not a missing motor/driver; it is either the auto-sweep
  choosing a position that is not sharp for that scene, or optics/VCM
  calibration. 1.1.3 adds a **manual focus slider (0..1023)** to FocusCamera:
  drag it and see whether any position is sharp. If a different position is
  sharp, the sweep/ROI/score is the issue; if no position is sharp, it is
  lens/VCM/optics. GNOME Snapshot has no autofocus at all (simple IPA).
  `--test-focus` (see below) writes/reads positions and restores.
* **Front camera / flashlight:** front was **not tested**; `--launch front`
  could not run because `cam -l` found no index while the camera was busy. The
  flashlight was not tested because the session is **KDE Plasma**
  (`plasmashell`, `kwin_wayland`, `xdg-desktop-portal-kde`, `hyprpolkitagent`;
  `gnome-shell` is installed but not running; `gnome-extensions` reports
  “Failed to connect to GNOME Shell”). The GNOME `erhai-torch` extension only
  exists under GNOME Shell — the clean 1.1.x rootfs boots GNOME at GDM, so this
  is a session choice, not a clean-rootfs defect. 1.1.3 adds
  **`erhai-torch-ctl`** (headless: root sysfs or logind `SetBrightness`) so the
  torch can be tested from Plasma/console:
  `sudo erhai-torch-ctl on 200` … `sudo erhai-torch-ctl off` (or
  `erhai-torch-ctl status`; `--seconds N` auto-off).
* **Not a clean 1.1.x package set:** D2 has `libcamera0.7 0.7.1-1~bpo13+1` and
  `gstreamer1.0-vaapi 1.26.2-1` — Debian 13/trixie-backports leftovers that
  are **not** in the clean 1.1.2/1.1.3 rootfs (only `libcamera0.8`; no
  `gstreamer1.0-vaapi`). They are not what made Snapshot fail (the 0.7/0.8
  split is gone: `libspa` and `libgstlibcamera` link `libcamera.so.0.8`), but
  they indicate an in-place upgrade or added trixie repo; purge them:
  `sudo apt purge libcamera0.7 gstreamer1.0-vaapi && sudo apt autoremove`.
  `sudo erhai-system-audit` reports this and the desktop/package state.

### 1.1.3 receiver and app changes

* `erhai-camera-diag` 1.1.3: camera holder detection + `camera_busy` fact and
  warning; `desktop_session`/`gnome_shell_running`/`other_desktop_running`
  facts and a GNOME-Shell-missing warning; front launch message mentions busy
  camera; `--quick`, `--test-focus`, user-home output retained.
* `erhai-focus-camera`: manual focus slider (0..1023) with live position/log;
  auto-sweep updates the slider; existing stderr logs and 2-frame VCM settle.
* `erhai-torch-ctl`: headless torch on/off/status/level/auto-off.
* `erhai-chrome-camera`: Chromium-family launcher with the PipeWire camera
  feature (optional `--preload`); `/etc/chromium.d/erhai-pipewire-camera` for
  Debian Chromium.

### Recommended next captures

```sh
# 1. Close Snapshot/FocusCamera/Chrome, then:
sudo erhai-camera-diag --quick --target all --launch snapshot --no-wait
# 2. Rear focus: FocusCamera + VCM test (auto and manual slider)
sudo erhai-camera-diag --target rear --launch focus --test-focus --duration 30 --no-wait
# 3. Front (camera must be free; cam -l should list 2 cameras)
sudo erhai-camera-diag --target front --launch snapshot --duration 30 --no-wait
# 4. Flashlight without GNOME:
sudo erhai-torch-ctl on 200; sudo erhai-torch-ctl off
# 5. Chrome camera (close other camera apps first):
erhai-chrome-camera
```


## 2026-12-27 user confirmation (1.1.4)

- Front-camera flicker is a **sensor unstable-exposure** effect: exposure
  settles back to normal after a few seconds. No software/register workaround
  is attempted; noted as a front-sensor limitation.
- **Chrome camera works** with the PipeWire camera feature /
  `erhai-chrome-camera`; **flashlight works via `erhai-torch-ctl`**.
- Rear-focus and permission/power topics continue in `docs/POWER.md`,
  `docs/PERMISSIONS.md`; no camera changes in 1.1.4.

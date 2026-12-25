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

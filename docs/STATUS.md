# Status — Debian forky (1.1.x)

Updated 2026-12-27 for **1.1.0–1.1.4 (Debian forky / GNOME 51)**. 1.1.4 analyses the power bundles: charger suspend is the custom qcom_battmgr charging driver holding `qcom-battmgr-charge`/vetoing suspend; wakeup_count read blocks; opt-in `erhai-charge-suspend` hook pauses charging during sleep; the last “auto-boot” ended in a clean `reboot.target` (not ABL/poweroff). See docs/POWER.md. 1.1.3 is a field-analysis/tooling update (camera single-owner/Chrome/torch/FocusCamera, permissions, legacy-package audit, power diagnostics); see docs/CAMERA.md, PERMISSIONS.md, POWER.md. The 2026-12-25 note follows: 1.1.1 adds media acceleration, camera/flashlight log receivers and Skyward Android image auto-detection; **1.1.2** fixes the 1.1.1 field reports (media/mpv probe + env/config, Skyward stale-recovery state, camera/focus logging). The 1.0.0
(Debian 13) table is preserved in [DETAILED-GUIDE.md](DETAILED-GUIDE.md) and
`release/evidence/FIRST-RUN-ANALYSIS.md`.

> **Tester report:** *the keyboard (Pogo) and the touch pen are unknown in
> functionality; the other hardware patched in this build works.*
> Therefore **Pogo keyboard/touchpad = unknown**, **touch pen/stylus = unknown**.
> Forky hardware re-verification (one `erhai-hw-diag` run) is still needed.

## Summary

| Area | State | Evidence / notes |
|---|---|---|
| Boot / Skyward dual boot | ✅ Working (1.0.0; forky re-test pending) | unchanged Ubuntu kernel/boot/vendor_boot + custom init_boot; same recovery |
| Display / backlight / touch | ✅ Working (1.0.0; forky re-test pending) | DSI 3392×2400 120 Hz; GNOME 51 on Wayland |
| GPU (Adreno 830 / Mesa 26.3.2 / Turnip) | ✅ Tester-confirmed on 1.0.0; forky native | Mesa 26.3.2 knows A830 natively; **no binary patch** (`erhai-mesa-a830-fix` is OBSOLETE); Turnip has no Vulkan Video |
| Wi-Fi (ath12k) | ✅ Working (1.0.0) | wlp1s0; same kernel/firmware; 5 GHz caveats remain |
| Bluetooth (WCN7860 / BlueZ 5.82) | ✅ Tester-confirmed; Python 3.14 forky | `erhai-bt-address` fallback works on 3.13/3.14; address derived from UFS serial |
| Battery / UPower | ✅ Auto-evidence (1.0.0) | qcom-battmgr-bat; charge protocols manual |
| Permissions / /etc owner | 🟡 clean image `/etc` root:root; 1.1.3 manifest + `erhai-permission-fix` to repair local chown; field system had trixie leftovers | `erhai-system-audit`, `docs/PERMISSIONS.md` |
| Charger suspend / power-off | 🟡 root cause: custom qcom_battmgr keeps charge wake + vetoes suspend; opt-in `erhai-charge-suspend` workaround; D1 previous boot was clean reboot.target | 1.1.4 `erhai-power-diag` non-blocking + previous-boot-end; docs/POWER.md |
| Video decode/encode | ✅ HW decode/encode + AV1 qualified (1.1.2); 🟡 mpv needs hwdec config | 1.1.1 field log: `qcom-va-driver-tests` **24/25** (only truncated `decoder/error-recovery`); AV1 **26/26** incl. lookahead/hidden-reference; browser HW works; VP8 de/en + VP9/AV1 encode remain software. 1.1.2 fixes `erhai-media-diag`, ships `/etc/mpv/mpv.conf` (`hwdec=auto-safe`) + `LIBVA_DRIVER_NAME=qcom`; see MEDIA.md |
| Camera (rear/front) | 🟡 1.1.3 analysis: libcamera single-owner; FocusCamera motor works (converges 320); front untested (cam busy); Chrome needs PipeWire flag; manual slider | Debian 13 0.7/0.8 split fixed by forky; Snapshot has no autofocus (simple IPA); FocusCamera sweeps CN3927 VCM in software. 1.1.2: `erhai-camera-diag --quick --test-focus`, session-user output, FocusCamera logging + 2-frame settle. Use `--quick --target all --launch snapshot --no-wait` |
| Flashlight | 🟡 GNOME extension only under GNOME; `erhai-torch-ctl` headless added 1.1.3; field session was KDE Plasma | `erhai-torch` extension drives white:flash-0/1 via logind; metadata 48–52, GNOME 51 API audit passed; `erhai-camera-diag --target flashlight` |
| **Pogo keyboard / touchpad** | ❓ **Unknown** | attach cover, rerun `erhai-hw-diag`, test keys/F1–F12/Esc/touchpad |
| **Touch pen / stylus** | ❓ **Unknown** | NVTCapacitivePen input present; pressure/hover/charge untested |
| SSC accelerometer / ALS / compass / gyro | 🟡 Tester-reported on 1.0.0; forky pending | forky uses distro `iio-sensor-proxy` 3.9 + `libssc2` (private Debian-13 backport is OBSOLETE); stock libssc2 lacks the SSC suspend/batch env tuning, so accelerometer uses wake-up delivery; `erhai-sensors-ssc-delivery` is a no-op. Verify `ssccli`/`monitor-sensor` |
| Camera GNOME Snapshot | 🟡 field: Snapshot log incomplete; front/rear app behavior reported | see CAMERA.md; 1.1.2 receiver fixes |
| Auto-rotate/auto-brightness/compass | 🟡 depends on sensors | Debian GNOME 51 auto-brightness relative algorithm; Ubuntu ColorOS curve/persistence absent |
| `erhai-physical-platform.service` | ❌ Known failing | Ubuntu early-initramfs VM-identity correction not ported; outside the 40-row table |
| USB/DP/charging/suspend/RTC | 🟡 manual | same hardware stack; test |
| Ubuntu-only | 🚫 not ported | snapd/Snap, GunyahVM, qcom NPU, Resources, erhai APT/apps/kernel/firefox |

## Forky changes vs 1.0.0

- GNOME **51** (1.0.0: 48), Mesa **26.3.2** (native A830; 1.0.0: 26.1.6 + binary patch),
  libcamera **0.8 only** (1.0.0: 0.7 + 0.8), PipeWire 1.6.12, WirePlumber 0.5.21,
  iio-sensor-proxy 3.9 + libssc2, qcom-va-driver 1.1.0, FFmpeg 9.1, GStreamer 1.28,
  Python 3.14, GNOME 51 apps (Snapshot, Showtime, Ptyxis; Totem kept).
- No backports, no pins, no `APT::Default-Release`; `SUITE=stable` is the future
  Debian 14 stable switch.
- GNOME extensions: metadata 48–52; `kimpanel` patched for GNOME 51; `erhai-torch`
  and `charge-indicator` verified against 51 APIs.
- Debian 13 workarounds moved to `OBSOLETE/`: trixie builder/pins, Mesa 26.1.6
  patch, private iio-sensor-proxy backport, custom erhai-iris-vaapi driver, old
  verifiers.

## First-run 1.0.0 report (historical)

Corrected 1.0.0 verdicts: FAIL 3 (SSC sensors), OK 22, MANUAL 7,
EXPECTED-PARTIAL 1 (speaker), UBUNTU-ONLY 4, EXPECTED-LIMIT 2, OPTIONAL 1.
GPU/display/BT/battery/boot were collector false positives; details in
`release/evidence/FIRST-RUN-ANALYSIS.md`.

## Manual checklist

- [ ] Pogo cover: keyboard, touchpad, Esc, F1–F12, drag; detach/attach OSK.
- [ ] Stylus: move, pressure, hover/eraser, pen charge/Bluetooth.
- [ ] Cameras: GNOME Snapshot rear+front, FocusCamera rear, `erhai-camera-diag --target all`.
- [ ] Flashlight: QS torch on/off/brightness; `erhai-camera-diag --target flashlight`.
- [ ] Sensors: `ssccli`, `monitor-sensor`, rotation, auto-brightness.
- [ ] Media: `erhai-media-diag` (1.1.2 prints V4L2/VA/AV1 + mpv); `mpv --no-config --hwdec=vaapi --vo=gpu FILE`; AV1/HEVC/H264/VP9 decode; H264/HEVC encode; VP8/VP9-encode software.
- [ ] Skyward state: after `skyward-to-android`, `sudo skyward-status` before reboot; recovery should show Android; no exit 6.
- [ ] Camera: `sudo erhai-camera-diag --quick --target all --launch snapshot --no-wait`; focus trace `--target rear --launch focus --test-focus`; front flicker notes.
- [ ] Charging protocols, suspend/resume, cover wake, power key, volume keys.
- [ ] USB U-disk/NTFS/exFAT, DP+audio, USB-C NCM gadget, flashlight, RTC.
- [ ] `sudo erhai-hw-diag` and send `erhai-hw-diag.tar.gz` (sanitize serial).

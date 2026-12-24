# First compatibility run analysis (`erhjaidiag_1`, 2026-12-24)

The report file was not generated on the tablet because only the two scripts
were copied, not `compat/matrix.json` (analyzer: `no matrix.json found`).
`facts-corrected.json` applies the probe fixes now in `erhai-hw-diag`; the raw
logs are kept unchanged in `erhjaidiag_1/`.

## Probe false positives (fixed)

| Feature | First verdict | Actual evidence | Fix |
|---|---|---|---|
| GPU | FAIL llvmpipe | `glxinfo -B`: `Adreno (TM) 830`, `Accelerated: yes`; Vulkan GPU0 Adreno/Turnip, GPU1 llvmpipe fallback | judge GL renderer + GPU0, not "llvmpipe anywhere" |
| Display | OK but "connected DSI missing" | `card0-DSI-1` `connected\n`, 3392x2400, backlight | strip sysfs whitespace |
| Bluetooth | PARTIAL "no address" | `bluetoothctl`: Controller `AA:BB:CC:DD:EE:FF`, Powered yes; BT mouse connected | parse `bluetoothctl`; sysfs address is absent |
| Battery | FAIL "no battery supply" | `qcom-battmgr-bat` type `Battery\n`, 59%, Discharging; upower battery | strip type |
| Boot/storage | OK but "by-name missing" | root `/dev/skyward-root` ext4; no Debian `/dev/block/by-name` | do not require by-name |
| Pogo keyboard | PARTIAL "touchpad missing" | only USB HOLDCHIP keyboard; no pogo/touchpad | report `unknown` until cover attached |

## Real findings

- **SSC sensors**: `erhai-sensors-import-persist` and `erhai-sensors-gate`
  failed; `iio-sensor-proxy` inactive; only `spmi-adc5-gen3` IIO device. This
  explains auto-rotate / auto-brightness / compass-gyro FAIL. Hardened import
  (`--force`, persist/mount/path fallbacks, in-tree symlinks, tolerant socinfo,
  `/run/erhai-sensors-persist.log`, unit ordering, collector journals). Apply
  and reboot per `SENSORS-FIX.md`; confirmation pending.
- **Camera**: 22 `/dev/video*`, `/dev/media*`, `gnome-snapshot`, libcamera
  0.7/0.8, `libcamerasrc` present; dmesg has `csiphy 4 init fail`. Preview
  still manual.
- **Video**: after Mesa A830 fix, `vah264dec/vah265dec/vavp9dec` all register;
  `vainfo` H.264/HEVC/VP9 VLD + encode; Totem present. Manual playback remains.
- **Pogo keyboard**: attach the magnetic cover and rerun; USB keyboard is not
  the pogo device.
- **`erhai-physical-platform.service`**: fails because the Ubuntu port's
  early-initramfs VM-identity correction is not in the Debian initramfs;
  outside the 40-row table; separate follow-up.
- **`system-update`**: no erhai signed APT source (Ubuntu-only); expected.
- **Waydroid / snap / GunyahVM / Resources**: optional / Ubuntu-only.

## Corrected verdicts

`build/compat/first-run/corrected/report.md`:
- FAIL: auto-rotate, auto-brightness, compass-gyro (same SSC sensor gap)
- EXPECTED-PARTIAL: speaker
- MANUAL: pen-charge, external-display, dp-audio, charging, suspend-resume,
  pogo-keyboard, usb-gadget, flashlight? (see report)
- OK: GPU, display, touch, brightness, input-method, stylus, Wi-Fi, Bluetooth,
  battery-info, video-codec, camera, video-playback, mic, cover-hall,
  power-key, volume-keys, thermal, rtc, hw-monitor
- UBUNTU-ONLY: system-update, snap-apps, gunyahvm, hw-monitor
- EXPECTED-LIMIT: usb-c-analog-audio, proximity; OPTIONAL: waydroid

The authoritative report comes from the next `erhai-hw-diag` run with the
fixed collector and `compat/matrix.json` installed.

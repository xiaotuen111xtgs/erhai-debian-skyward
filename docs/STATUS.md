# Hardware / software status (2026-12-24, v1.0.0)

> v1.0.0 is published at
> <https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.0.0>.
> Keyboard/touch pen remain unknown; sensors pending confirmation.

This page is the source of truth for what is known to work. It separates
**tester-confirmed** results, **automated evidence**, and **unverified/manual**
items. `OK` from `erhai-hw-diag` means the kernel/firmware/user-space components
were found; it is not a physical test pass.

> **Tester report (2026-12-24):** *the keyboard and the touch pen are unknown in
> functionality; the other hardware patched in this build works.*
>
> Therefore: **Pogo keyboard/touchpad = unknown**, **touch pen/stylus = unknown**.
> GPU, Bluetooth and the other patched hardware (including the sensor import path)
> are reported working; remaining table entries are auto-evidence or manual tests
> unless stated below.

## Summary

| Area | State | Evidence / notes |
|---|---|---|
| Boot / Skyward dual boot | ✅ Working | Multiple Debian↔Android round trips; slot detection handles the active slot (`_a`/`_b`); custom 64 MiB `boot.img` works with the default zero-padding |
| Internal display / backlight | ✅ Working | DSI `card0-DSI-1` connected, 3392×2400, 120 Hz, backlight node; GNOME shell |
| Touch | ✅ Working | `NVTCapacitiveTouchScreen` input device; gestures not separately automated |
| GPU (Adreno 830 / Freedreno / Turnip) | ✅ Working | Tester-confirmed after `0xffff44050001` Mesa A830 fix; `glxinfo -B`: Adreno (TM) 830, `Accelerated: yes`; Vulkan GPU0 Adreno/Turnip. New rootfs pre-applies the patch |
| Wi-Fi (WCN7860 / ath12k) | ✅ Working | `wlp1s0` connected; 5 GHz passive-scan / no 5 GHz AP / regulator-change caveats remain (same as Ubuntu) |
| Bluetooth (WCN7860 / BlueZ 5.82) | ✅ Working | Tester-confirmed; controller address derived from UFS serial (redacted here), BT mouse connected; Python 3.13 bind fix |
| Battery / power supply info | ✅ Working | `qcom-battmgr-bat` 59%, UPower battery device; charging protocols need manual checks |
| Video hardware decode/encode | ✅ Auto-evidence + manual playback | `vainfo` H.264/HEVC/VP9 VLD + H.264/HEVC encode; `vah264dec`/`vah265dec`/`vavp9dec` register after the Mesa fix; Totem installed |
| Camera | 🟡 Partial / unverified preview | 22 `/dev/video*`, `/dev/media*`, `gnome-snapshot`, libcamera 0.7/0.8 and `libcamerasrc` present; dmesg has `csiphy 4 init fail`; preview/photo not confirmed |
| Audio (mic / speakers) | 🟡 Auto-evidence + manual | ALSA capture/playback devices present, AW88261 loaded, WCD9390 present; `pactl` absent (use `wpctl`/`arecord`/`aplay`); speaker DSP protection is missing on Ubuntu too |
| **Pogo keyboard / touchpad** | ❓ **Unknown** | Tester has not verified; first report had only a USB keyboard attached. Attach the cover, rerun `erhai-hw-diag`; keys/F1–F12/Esc/touchpad need manual tests |
| **Touch pen / stylus** | ❓ **Unknown** | `NVTCapacitivePen` input device exists; pressure/hover/pen scanning need manual tests |
| Pen wireless charge (CPS8601) | ❓ **Unknown** | Needs pen attached; manual review of charge/Bluetooth battery |
| SSC accelerometer / ALS / compass / gyro | ✅ Tester reports working | First report had `erhai-sensors-import-persist`/`erhai-sensors-gate` failing; the import path was hardened and the tester reports the patched hardware works. A final `monitor-sensor`/`erhai-hw-diag` record is still useful |
| Auto-rotate / auto-brightness / compass | ✅ Tester reports working; manual checks pending | Depends on the sensor row; Debian auto-brightness uses stock GNOME 48 relative algorithm; Ubuntu's ColorOS curve and brightness persistence are GNOME 50 patches |
| Cover/hall, power key, volume keys | 🟡 Manual | Input devices present; suspend-on-cover, wake, lock action and key mapping need physical checks. Ubuntu's power-key=lock behaviour is a GNOME 50 patch; Debian uses logind/GSettings defaults |
| Charging (SUPERVOOC/PPS/PD/QC) | 🟡 Manual | `qcom_battmgr`, `ucsi`, SC8547A stack present; protocol/power/charge-limit tests need hardware |
| Suspend/resume | 🟡 Manual | s2idle configured; RTC/cover/power wake tests are manual and are not run by the collector |
| RTC / time sync | ✅ Working | `rtc0`, chrony active, RTC time read; `hwclock` utility is optional |
| USB host / storage | ✅ Auto-evidence + manual | xHCI root hubs, exFAT/NTFS tooling and udisks2 present; UAS/exFAT/NTFS/optical tests need devices |
| USB device mode (NCM) | 🟡 Manual | UDC/gadget can be exercised with a USB-C host; Ubuntu is also partial (some replug cases need a reboot) |
| External DP + DP audio | 🟡 Manual | DP connector and PipeWire present; needs a DP monitor |
| Flashlight | ❓ Manual | LEDs present; quick-settings switch/dimming need a physical check |
| `erhai-physical-platform.service` | ❌ Known failing | Ubuntu's early-initramfs VM-identity correction is not in the Debian initramfs; systemd still sees a VM. Outside the 40-row support table; follow-up |
| Waydroid | ⚪ Optional | Not preinstalled on either distro; kernel Binder present; installation is optional |
| snapd / Snap apps / GunyahVM / qcom NPU / Resources / erhai APT | 🚫 Ubuntu-only | Deliberately not ported. Debian uses `gnome-system-monitor` etc. as equivalents |

## First-run automated report (`erhjaidiag_1`, corrected)

After fixing the collector bugs (GPU1 llvmpipe fallback, sysfs newline,
`bluetoothctl` address, `Battery\n`, by-name, USB-vs-pogo keyboard):

- **FAIL 3**: auto-rotate, auto-brightness, compass-gyro — all the same SSC sensor
  import gap.
- **OK 22**: GPU, display, touch, brightness, input method, stylus input device,
  Wi-Fi, Bluetooth, battery, video codec/playback, camera nodes, mic, cover/power/
  volume input, thermal, RTC, hardware monitor.
- **MANUAL 7**: pen charge, pogo keyboard, external display, DP audio, charging,
  suspend/resume, USB gadget.
- **EXPECTED-PARTIAL 1**: speaker (Ubuntu also lacks DSP speaker protection).
- **UBUNTU-ONLY 4**: system update, snap apps, GunyahVM, Resources.
- **EXPECTED-LIMIT 2**: USB-C analog audio, proximity.
- **OPTIONAL 1**: Waydroid.

Corrected analysis: `release/evidence/FIRST-RUN-ANALYSIS.md` and
`first-run-report.md`. The authoritative report is the next `erhai-hw-diag` run
with the fixed collector + matrix.

## Manual checklist (do these on the tablet)

- [ ] Pogo cover: attach, verify keyboard, touchpad, Esc, F1–F12, press-and-drag;
      detach → on-screen keyboard appears; reattach → hides.
- [ ] Stylus: movement, pressure, hover/eraser; pen charge + Bluetooth battery.
- [ ] Camera: front/back preview, photo, focus, repeated open.
- [ ] Video: play H.264/H.265/VP9, seek, hardware decode.
- [ ] Audio: mic recording (before/after suspend), speakers/L/R rotation.
- [ ] Sensors: import + reboot, then `ssccli --sensor=accelerometer --timeout=5`
      and `monitor-sensor`; rotate four orientations; auto-brightness.
- [ ] Power: cover suspend/wake, power-key lock, volume keys, charging protocols,
      paused charging, suspend/resume, RTC after reset.
- [ ] USB: U-disk exFAT/NTFS, optical ISO, USB-C DP + audio, dock after suspend,
      NCM gadget.
- [ ] Flashlight, auto-rotate orientation vs touch, external touch mapping.

## Known limitations / hypotheses

- Pogo keyboard and touch pen are unknown because they have not been tested; no
  driver/firmware gap has been proven. If the cover is not detected, include
  `/proc/bus/input/devices` and `libinput list-devices` in the next report.
- `erhai-physical-platform` failure is a known, separate early-initramfs issue.
- GNOME 48 cannot take GNOME 50 patches wholesale; some behaviours (auto-brightness
  curve, brightness persistence, power-key lock, external touch mapping, tablet OSK)
  are approximations or remain Ubuntu-only.
- Camera `csiphy 4 init fail` may or may not affect preview; the manual test decides.

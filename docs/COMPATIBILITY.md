# Compatibility: Debian forky (1.1.x) vs the Ubuntu erhai port

> **1.1.x / forky** uses GNOME 51, Mesa 26.3.2 (A830 native), libcamera 0.8 only,
> iio-sensor-proxy 3.9 + libssc2 and qcom-va-driver 1.1.0; the Debian 13
> backport/Mesa 26.1.6 notes below are historical (see OBSOLETE/). The 40-row
> matrix and scanner are unchanged: CPU/GPU, display, touch, input, Wi-Fi, BT,
> battery, audio, camera, sensors, USB/DP, etc. First-run 1.0.0 verdicts:
> FAIL 3 sensors, OK 22, MANUAL 7, EXPECTED-PARTIAL 1, UBUNTU-ONLY 4,
> EXPECTED-LIMIT 2, OPTIONAL 1. On forky: the camera 0.7/0.8 IPA split is gone;
> the 3 FAIL items are addressed by the distro iio 3.9 + libssc2 (verify on
> device; SSC stream-delivery tuning is a no-op with stock libssc2).
>
> First-run 1.0.0 verdicts (historical):

Goal: match the Ubuntu 26.04 port's hardware table for **generic** features and
exclude Ubuntu-only packaging. The matrix mirrors the 40 rows of the upstream
table (`yzddmr6/onepluspad-2pro-mainline#硬件支持`) with expected status
(✅/🟡/❌), portability and patch hints.

- Matrix: `build/compat/matrix.json` (installed at
  `/usr/share/erhai-dualboot/compat/matrix.json`; release copy in
  `erhai-dualboot-scripts/compat/matrix.json`).
- Static Ubuntu-vs-Debian study: `build/compat/ubuntu-vs-debian-gap.md` and
  `ubuntu-debian-package-diff.txt` (also in `release/evidence/`).
- First-run analysis: `release/evidence/FIRST-RUN-ANALYSIS.md`,
  `first-run-report.md`.

## Run it on the tablet

```sh
sudo erhai-hw-diag                  # full, read-only, ~1-2 min; output dir + tar
# or: sudo erhai-hw-diag --quick
erhai-compat-report --facts /home/erhai/erhai-hw-diag/facts.json
cat /home/erhai/erhai-hw-diag/report.md
```

`erhai-hw-diag` probes 40 features and writes
`/home/erhai/erhai-hw-diag/{facts.json,raw.log,report.md,report.json}` plus
`/home/erhai/erhai-hw-diag.tar.gz`; it also runs `erhai-gpu-diag` and
`erhai-bt-diag` unless `--quick`/`--no-extra`. It never suspends, reboots, or
changes rfkill/charging/brightness/firmware.

Verdicts:

| Verdict | Meaning |
|---|---|
| `FAIL` / `PARTIAL` | generic gap worth porting/fixing |
| `EXPECTED-PARTIAL` | Ubuntu itself is partially supported |
| `MANUAL` | needs a physical/user test |
| `OK` | auto components found (not a physical pass) |
| `UBUNTU-ONLY` | not a parity target |
| `EXPECTED-LIMIT` | Ubuntu also unsupported (USB-C analog audio, proximity) |
| `OPTIONAL` | Waydroid |

If `erhai-compat-report` says `no matrix.json found`, copy
`compat/matrix.json` to `/usr/share/erhai-dualboot/compat/matrix.json`; the new
rootfs already includes it. `--facts` also looks for `matrix.json` next to the
facts file.

## First on-device run (2026-12-24, corrected)

Several "failures" were **collector bugs**, fixed in the current scripts:

- **GPU**: `glxinfo -B` was `Adreno (TM) 830`, `Accelerated: yes`; Vulkan GPU0
  was Adreno/Turnip and GPU1 was the llvmpipe fallback. The probe wrongly used
  "llvmpipe anywhere in vulkaninfo" → now judges GL renderer + GPU0. **OK.**
- **Display**: sysfs `connected\n` was compared without stripping; DSI is
  connected, 3392×2400, 120 Hz. **OK.**
- **Bluetooth**: only `/sys/class/bluetooth/hci0/address` was checked (absent);
  `bluetoothctl` shows the controller powered and a BT mouse connected. **OK.**
- **Battery**: `qcom-battmgr-bat` type is `Battery\n`; **OK.**
- **Boot**: Debian has no `/dev/block/by-name`; root is `/dev/skyward-root`; not
  a gap. **OK.**
- **Pogo**: only a USB keyboard was attached; now `unknown` until the cover is
  attached (not a gap).
- **Video**: after the Mesa A830 fix, `vah264dec/vah265dec/vavp9dec` register;
  `vainfo` has H.264/HEVC/VP9 VLD + encode. **OK** (manual playback remains).
- **Camera**: 22 `/dev/video*`, `/dev/media*`, `gnome-snapshot`, libcamera
  0.7/0.8 present; `csiphy 4 init fail` in dmesg; preview manual.

Corrected verdicts: **FAIL 3** (auto-rotate, auto-brightness, compass-gyro — all
the SSC sensor gap), **OK 22**, **MANUAL 7**, **EXPECTED-PARTIAL 1** (speaker),
**UBUNTU-ONLY 4**, **EXPECTED-LIMIT 2**, **OPTIONAL 1**.

## The real gap: SSC sensor registry import

`erhai-sensors-import-persist.service` and `erhai-sensors-gate.service` failed;
`iio-sensor-proxy` was inactive and only `spmi-adc5-gen3` existed. The per-unit
registry normally comes from Android persist (`/mnt/vendor/persist/sensors`), and
Ubuntu's installer imports it at install time. Debian imports it on first boot.

The import path was hardened (`release/evidence/SENSORS-FIX.md`):

- helper tries `by-partlabel`/`by-name` persist, ext4/f2fs ro, several persist
  subpaths, imports with `--force` (race-safe if rpcd already attached), logs to
  `/run/erhai-sensors-persist.log`;
- importer follows symlinks inside the persist source, accepts a one-level
  registry layout, and skips bad/non-text socinfo instead of failing;
- import unit orders after the persist device; collector captures the unit
  journals and persist state.

Apply on an existing install then reboot:

```sh
sudo install -m 0755 erhai-import-sensors-from-persist /usr/local/sbin/
sudo install -m 0755 erhai-sensors-import-registry /usr/sbin/
sudo install -m 0644 erhai-sensors-import-persist.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo /usr/local/sbin/erhai-import-sensors-from-persist
sudo reboot
```

Check `systemctl status erhai-sensors-rpcd erhai-sensors-gate iio-sensor-proxy`,
`ssccli --sensor=accelerometer --timeout=5`, `monitor-sensor`. If it fails, send
`/run/erhai-sensors-persist.log` + the unit journal. The tester reports the patched hardware works; a fresh `erhai-hw-diag` run records the final state.

## Static study headline

- Kernel, DTB, boot images, 1560 modules and all erhai firmware are at parity;
  only `regulatory.db` packaging differs.
- 369/404 erhai payload paths are hand-ported; the absent ones are declared
  Ubuntu-only or relocated.
- Remaining userspace differences: Mesa extra patches (beyond the A830 ID),
  camera libcamera 0.7 IPA, GStreamer VA (resolved by the Mesa patch in the
  first report), GNOME 48 vs 50 behaviour (auto-brightness curve, brightness
  persistence, power-key lock, external touch mapping, tablet OSK), optional
  Waydroid, and Ubuntu-only components.

## Ubuntu-only / out of scope

Do not port: `snapd`/Snap, Ubuntu-patched GNOME 50/mutter/GSD, GunyahVM and
libcasilda, qcom NPU runtime/demo, Resources (Debian uses `gnome-system-monitor`),
erhai app center/APT repository/kernel/firefox, Ubuntu session/desktop packages.
`system-update` reports `UBUNTU-ONLY` because the project signed APT source is
Ubuntu-specific; Debian APT itself works.

## Manual checklist

See `docs/STATUS.md`; the report lists the 7 manual items (pogo keyboard, pen
charge, external display, DP audio, charging, suspend, USB gadget) plus camera,
stylus and audio/video physical checks.

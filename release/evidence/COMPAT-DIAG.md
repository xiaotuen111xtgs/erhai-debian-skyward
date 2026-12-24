# Compatibility diagnostics: Debian port vs Ubuntu erhai support table

Goal: find **generic** hardware/software gaps between our Debian 13 build and
the Ubuntu 26.04 port, then patch them. Ubuntu-only features (snapd/snaps,
GunyahVM, project-patched GNOME, erhai APT/applications, Resources, etc.) are
explicitly excluded from the parity target.

The upstream table is mirrored in `build/compat/matrix.json` (40 features;
40 rows: 平台、显示与输入 / 无线与 USB / 音视频与传感器 / 电源、时间与应用)
with expected status (✅ ok / 🟡 partial / ❌ unsupported), portability
(`generic`, `ubuntu-only`, `optional`, `expected-unsupported`), a manual-test
flag, and a patch hint. Source:
<https://github.com/yzddmr6/onepluspad-2pro-mainline#硬件支持>.

## Scripts

### `erhai-hw-diag` (root; on-device)

```sh
sudo erhai-hw-diag [--out DIR] [--quick] [--matrix PATH] [--no-extra]
```

Collects read-only evidence for all 40 features, writes
`/home/erhai/erhai-hw-diag/` and a tar for transfer:

- `facts.json` — raw per-feature status (`ok|partial|fail|unknown`), evidence,
  missing items, details;
- `raw.log` — every command output (capped, ~0.2–1 MiB);
- `report.md` / `report.json` — analyzer output;
- `gpu-diag.txt` / `bt-diag.txt` — existing `erhai-gpu-diag`/`erhai-bt-diag`
  outputs if those scripts are installed (skipped with `--quick`/`--no-extra`);
- `/home/erhai/erhai-hw-diag.tar.gz` — the bundle to send back.

It never suspends, reboots, changes rfkill/charging/brightness, reloads
firmware, or writes outside the output directory. `--quick` skips slow probes
(`glxinfo`/`vulkaninfo`/`gst-inspect`/extra diags); `--allow-nonroot` is for
host tests only. Report contains device serial/IDs from `/proc/cmdline` —
sanitize before public posting.

### `erhai-compat-report` (on-device or host)

```sh
erhai-compat-report --facts /home/erhai/erhai-hw-diag/facts.json \
    [--matrix /usr/share/erhai-dualboot/compat/matrix.json] \
    [--out-dir DIR] [--fail-on-incompatible]
```

Classifies every matrix feature:

| verdict | meaning | action |
|---|---|---|
| `FAIL` | generic expected ✅ but auto probes found it missing | port/fix first |
| `PARTIAL` | generic expected ✅ but only partially present; or Ubuntu 🟡 but Debian found nothing | port/fix; check `missing` |
| `EXPECTED-PARTIAL` | Ubuntu itself is 🟡; Debian matches that level | known limitation |
| `MANUAL` | auto probes cannot conclude (physical test needed) | follow checklist |
| `OK` | auto components present (not a physical-test pass) | manual spot-check |
| `UBUNTU-ONLY` | snapd/snaps, GunyahVM, project APT/apps, Resources | excluded from parity |
| `EXPECTED-LIMIT` | Ubuntu ❌ too (USB-C analog audio, proximity) | not a gap |
| `OPTIONAL` | Waydroid (portable, Ubuntu also partial) | optional |

`report.md` has sections: generic gaps, manual tests, auto-OK, expected
partial, Ubuntu-only, expected limits, optional, full table, and next-step
commands. `--fail-on-incompatible` returns 2 if a generic `FAIL` exists (useful
in CI/after changes).

## First-run result (erhjaidiag_1) and fixes

The first run on 2026-12-24 found that several apparent failures were **probe
bugs**, not Debian gaps:

- **GPU**: `glxinfo` was `Adreno (TM) 830`, `Accelerated: yes`; Vulkan GPU0 was
  Adreno/Turnip and GPU1 was the llvmpipe fallback. The probe mistakenly used
  "llvmpipe anywhere in vulkaninfo" → FAIL. Now it judges GL renderer + GPU0
  only. **OK.**
- **Display**: sysfs `connected\n` was not stripped → "connected DSI missing".
  Fixed. **OK** (3392x2400, 120 Hz, backlight).
- **Bluetooth**: only `/sys/class/bluetooth/hci0/address` was checked (absent);
  `bluetoothctl` shows `Controller AA:BB:CC:DD:EE:FF`, Powered yes and a BT
  mouse was connected. Parsed from bluetoothctl now. **OK.**
- **Battery**: `qcom-battmgr-bat` type is `Battery\n`; fixed. **OK.**
- **Boot**: Debian has no `/dev/block/by-name`; root is `/dev/skyward-root`;
  by-name absence is not a gap. Fixed. **OK.**
- **Pogo**: only a USB HOLDCHIP keyboard was present, no pogo keyboard/touchpad;
  now `unknown` (attach the cover and rerun) rather than a false gap.
- **Video/camera**: after the Mesa A830 fix, `vah264dec/vah265dec/vavp9dec`
  register and `vainfo` lists H.264/HEVC/VP9 VLD + encode; `gnome-snapshot`,
  `/dev/video*` and libcamera are present. Camera preview is manual
  (`csiphy 4 init fail` in dmesg).
- **Matrix missing**: the user copied the two scripts only, so the analyzer
  failed with `no matrix.json found`. Install
  `compat/matrix.json` too, or use the new rootfs. `--facts` now also looks
  for `matrix.json` next to `facts.json`; the collector searches script-adjacent
  `compat/matrix.json` and `/usr/share/erhai-dualboot/compat/matrix.json`.

The real gap was **SSC sensors**: `erhai-sensors-import-persist` and
`erhai-sensors-gate` failed, `iio-sensor-proxy` was inactive, and only the
`spmi-adc5-gen3` IIO device existed. The import path was hardened (`--force`,
symlink-safe, socinfo-tolerant, mount/path fallbacks, `/run` log, unit
ordering, collector journals). See [`SENSORS-FIX.md`](SENSORS-FIX.md); on-device
confirmation is pending the user's import + reboot.

`erhai-physical-platform.service` also failed (early-initramfs VM-identity
correction not ported); it is outside the 40-row table and separate from
sensors.

## What to send

```sh
sudo erhai-hw-diag
# then send /home/erhai/erhai-hw-diag.tar.gz
```

Send the tar (or at least `report.md` + `facts.json` + `gpu-diag.txt` +
`bt-diag.txt`). The report is designed so the next patch round can be chosen
from `FAIL`/`PARTIAL` rows plus `missing`/`suggest`, without another round
trip. Manual items should be walked through afterwards (logical checkboxes in
the report): touch/stylus pressure, pogo keys/F1-F12, pen charging, external
DP + touch mapping, USB host/storage/dock sleep, audio playback/capture,
camera preview, auto-rotate/auto-brightness, cover suspend, charging
protocols, and suspend/resume.

## Known-likely items to watch on the first run

These are hypotheses from the existing logs/build, not results — the report
will confirm or clear them:

- **Sensors / auto-rotate / auto-brightness / compass-gyro**: the first
  `gpudebugging.txt` had `erhai-sensors-import-persist.service` and
  `erhai-sensors-gate.service` failed; the SSC registry may not be imported
  from Android persist in Debian. `iio` devices + `iio-sensor-proxy` will show
  it.
- **Hardware video playback**: `gpudebugging.txt` had `gst-inspect-1.0
  vah264dec` missing (`vah265dec` present) despite `vainfo` working; the
  Debian GStreamer VA plugin set may not match Ubuntu's
  `erhai-video-defaults`/Showtime stack.
- **Camera**: `gnome-snapshot`, `libcamera` 0.7/0.8 + IPA and PipeWire camera
  portal need checking; Ubuntu itself is partial (AWB/暗角).
- **Audio**: WCD939x capture and AudioReach/AW88261 playback; `pactl` is not
  installed in the Debian rootfs (PipeWire/wpctl/arecord/aplay are), and
  Ubuntu itself is partial for speaker DSP protection.
- **Pogo/stylus/pen charge**: input device/hwdb presence is automated;
  F1-F12, press-drag, pen pressure/charging need manual tests.
- **Power**: suspend/resume, charging protocols and cover/hall are
  manual-test items; the collector only records `mem_sleep`, power supplies
  and prior suspend journal entries.
- **Waydroid** is optional; **snapd/GunyahVM/Resources/erhai apps/APT source**
  are Ubuntu-only and will show as `UBUNTU-ONLY`, not gaps.

See `ubuntu-vs-debian-gap.md` for the static Ubuntu/Debian rootfs gap analysis
and `ubuntu-debian-package-diff.txt` for relevant package differences.

## Verification of the tooling itself

- `test-erhai-compat-report.sh`: synthetic 40-feature facts cover all verdict
  classes, exact counts, `--fail-on-incompatible`, error handling, CLI, plus a
  quick host-side collection; 39 checks, 0 failed.
- `verify/test-bt-address-bind.sh` and the rest of the suite still pass;
  full script suite 826 checks / 9 files; rootfs verify **68/68** (collector,
  analyzer, matrix, hardened sensor import; Mesa A830 wildcard pre-applied);
  package 19/19; QEMU boot to login; release 75/75.
- Final rootfs `f9a04f77…6ef7` / zip `95465d67…bb7b` (19:36 build).
- The collector was exercised full and quick on the amd64 host (not an erhai
  tablet); on-device parity results are pending the user's first run.

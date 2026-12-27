# Charging, suspend/wake and shutdown auto-boot (1.1.3)

## Field report and evidence

2026-12-27: with the charging cable connected the tablet does not stay asleep
(unless it auto-sleeps) and powering off appears to wake/auto-boot again.
The camera bundles captured on that day contain useful kernel evidence:

- **D1** (`erhai-camera-diag-20261227-030711`, boot 00:41:34 with charger):
  PMIC/PD negotiated `PD fixed, VBUS 8956 mV`; `charging stopped at 95%` at
  00:50:23; `PM: suspend entry (s2idle)` / `PM: suspend exit` **immediately**
  at 00:45:56 (twice) and 01:01:21 (twice); `nvt_ts_suspend` at 00:46:56 and
  01:02:21; `wlp1s0` deauth before suspend and reauth after. No wakeup source
  is logged in plain dmesg.
- **D2** booted 03:22:59 with the charger already connected (`VBUS 4832 mV`,
  then `PD 9V`); it is consistent with the power-off auto-boot the user
  described, but boot reason is not in the captured logs.
- No `wakeup_sources`, `pstore`/ramoops or previous-boot journal were in the
  camera bundles; 1.1.3's `erhai-power-diag` collects them.

## Which layer is responsible?

| Symptom | Layer | Notes |
|---|---|---|
| Sleep returns immediately with charger (auto-sleep may work) | **kernel/PM wakeup source** (charger/USB/PMIC, Wi-Fi WoWLAN, RTC, touch…) | Suspend/resume happens entirely in the kernel; `boot.img` kernel config/DT can matter, but `init_boot` (boot ramdisk) is not running |
| Power-off then auto-boot / charging screen | **ABL/firmware charging boot**, or kernel panic/watchdog reboot | Once `systemctl poweroff` completes, only bootloader/PMIC can power on; Debian's `boot.img`/`init_boot` cannot start it from off |
| Debian poweroff itself reboots | systemd shutdown → kernel `poweroff` path / panic | `cmdline` has `panic=15` and `erhai.watchdog=600`; a panic/reboot leaves `pstore`/ramoops and `journalctl -b -1` |

**About `boot.img` / `init_boot`:** Debian boots the **Ubuntu erhai kernel from
`boot.img`** + `vendor_boot` + Skyward `init_boot`. `init_boot` is the boot
ramdisk (Skyward init + switch_root); it exits after switching to the Debian
root and cannot cause suspend wake or a power-off auto-boot. `boot.img` (the
Ubuntu kernel) can affect suspend/resume through kernel PM/wakeup drivers, and
a kernel panic during shutdown could reboot; it cannot power the tablet on
from off. Android uses its own saved `boot.img`.

Do **not** fastboot/edit `boot.img` or `init_boot` for this; run the tests below
first.

## Collect a power bundle

```sh
sudo erhai-power-diag                    # read-only collection now
sudo erhai-power-diag --test-suspend     # also runs `systemctl suspend`; wake the tablet to continue
```

Output: `~/erhai-power-diag-<ts>/` + `.tar.gz` (user's home), containing:

- power supplies (`uevent`, `online`, `status`, `wakeup`), `/sys/power/*`,
  `/sys/kernel/debug/wakeup_sources`, `/sys/kernel/debug/suspend_stats`,
  `/sys/class/wakeup/*`;
- full + filtered dmesg (`PM:`, suspend/resume/wakeup, charger/USB/PMIC,
  glink/ucsi/typec, wlan, rtc, panic/watchdog/reboot);
- `journalctl -b` for `systemd-suspend`, `systemd-logind`, `systemd-shutdown`,
  warnings, plus the **previous-boot journal tail** (`journalctl -b -1`);
- `pstore`/ramoops files, `last -x`, inhibitors, sleep/logind/UPower config,
  `/proc/cmdline`, and a read-only peek at the first 2048 bytes of `misc` (BCB).

Run it **twice**: once with the charger connected, once unplugged, each with
`--test-suspend` (wake the tablet after it sleeps). The difference in
`wakeup_sources` / `dmesg-filtered` shows which source wakes on charger.

## Test matrix

1. **Android power-off with the same charger** (no Debian, no Skyward
   `init_boot`): if Android also auto-boots/charging-screens, the auto-boot is
   ABL/firmware charging behaviour, not the Debian boot set. If Android stays
   off, the Debian shutdown path (kernel/panic or Skyward/misc) is implicated.
2. **Suspend with vs without charger** (`erhai-power-diag --test-suspend`):
   - immediate return with charger only → inspect top active `wakeup_sources`
     and dmesg around `PM: suspend exit`; likely `usb`/`pmic_glink` charger or
     `wlan`; check `/sys/class/power_supply/*/wakeup`.
   - to see wake IRQs/abort reasons: `echo 1 | sudo tee /sys/power/pm_debug_messages`,
     then `sudo systemctl suspend`, wake, `sudo dmesg | tail -100`.
3. **Power-off auto-boot**: after it boots again, collect
   `journalctl -b -1 -n 300` (the previous boot's shutdown messages) and
   `/sys/fs/pstore/*`; `erhai-power-diag` includes both. If the previous boot
   shows a panic/watchdog, that is a kernel/PM issue; if the previous boot ends
   normally (`systemd-shutdown`/`Power down`) and the tablet still powers on,
   it is ABL charging boot.
4. Check `last -x`, `cat /proc/cmdline` (`panic=15`, `erhai.watchdog=600`) and
   `systemctl --failed`.

## Mitigation (only after the source is identified)

- A specific wakeup source can be disabled for testing, e.g. a power-supply
  `wakeup` attribute (`/sys/class/power_supply/.../wakeup`) or a device
  `power/wakeup`; a systemd sleep hook can disable/re-enable it around
  suspend. **No wakeup source is disabled by default in 1.1.3** — disabling the
  wrong one breaks wake-from-sleep or charging notifications.
- Charger auto-boot is usually firmware/ABL behaviour; there is no Debian
  userspace switch for it. Check whether Android shows the same behaviour.
- Battery/charging itself is functional in D1 (`PD 9V`, `charging stopped at
  95%`); the report is about wake/power-off, not charge negotiation.

Send the two `erhai-power-diag` tarballs (charger / no charger) and the Android
power-off result; those pinpoint the source before any kernel/boot change.

## 2026-12-27 second bundles — root cause of the charger/suspend interaction

Bundles: `fesgsgffg/erhai-power-diag-20261227-094338` (D1, **unplugged**) and
`-094412` (D2, **charger plugged**, interrupted). Findings:

- **Why 1.1.3 hung on a plugged-in charger:** `/sys/power/wakeup_count` uses
  `pm_get_wakeup_count(block=true)` and blocks while any wakeup event is in
  progress. D2 hung exactly at that read (`/sys/power/wakeup_count`, before
  `wakeup_sources`). With the charger plugged, erhai's **custom
  `qcom_battmgr` charging driver** keeps the `qcom-battmgr-charge` wakeup
  source active: `erhai_should_stay_awake()` (in
  `drivers/power/supply/qcom_battmgr.c`) stays awake for every online,
  non-SDP/CDP source, and `__pm_stay_awake(charge_ws)` keeps a wakeup event in
  progress. D2 had `usb online=1`, `status=Charging`, 91 %, charge_behaviour
  `auto` (thresholds 90/95). D1 (unplugged, `status=Discharging`) read
  `wakeup_count=63` fine; `qcom-battmgr-charge` had `active_since=0`
  (history: 1 activation, 126,716 ms total, last change at 3119.9 s uptime),
  i.e. **not active** then. The 1.1.3 summary mis-parsed the columns and called
  this history "active".
- **Why suspend does not work while charging:** the same driver's
  `qcom_battmgr_prepare_sleep()` returns `NOTIFY_BAD` when `charge_awake` is
  set (`A live charger can veto`), and `systemd-sleep` can block reading
  `wakeup_count` before it even reaches `/sys/power/state`. This is the
  **custom erhai charging code**, not generic kernel/ABL, and not the boot set.
  D1's manual suspend at 09:40 (unplugged) succeeded (28 s; `suspend_stats
  success:1`); D1's 09:43 `--test-suspend` reported `elapsed=0.01s` only
  because `systemctl` returned before the sleep started (no new PM entry,
  `success` stayed 1) — 1.1.3's "immediate return → wakeup source" message was
  misleading. D2 never reached `systemctl suspend`; it hung in the diag.
- **Power-off auto-boot:** D1's previous boot (`journal-boots -1`,
  08:48:26–08:50:51) ended in **`systemd-reboot.service` / `reboot.target`**,
  then booted at 08:51:02. That is a **clean userspace reboot request**, not a
  poweroff followed by ABL auto-boot, and there is no panic/watchdog/pstore
  evidence (`pstore_files=none`). So the latest "auto-boot" was a reboot
  target: check whether KDE's **Shut Down** actually requested reboot
  (PowerDevil / `systemctl poweroff` vs `reboot`; `/etc/xdg/powermanagementprofilesrc`,
  `~/.config/powerdevilrc`, logind) and what the KDE menu action was. A real
  poweroff + auto-boot would show **`systemd-poweroff.service` /
  `poweroff.target`** in `previous-boot-end.txt`, then ABL/charging boot is the
  likely cause; `boot.img`/`init_boot` cannot power the tablet on from off.
  `init_boot` is the Skyward boot ramdisk and does not run after boot;
  Debian's `boot.img` is the Ubuntu kernel (suspend/wake can depend on the
  kernel/PM, but not on power-on).

### 1.1.4 changes

- `erhai-power-diag` 1.1.4: reads `wakeup_sources` before `wakeup_count`;
  every blocking read has a timeout (no more hang on charger); parses
  wakeup_sources columns correctly (`active_now = active_since != 0`, history
  shown separately, `qcom-battmgr-charge` explained); records
  `charge_behaviour`/thresholds/`charge_contract`; `wakeup_count=BLOCKED` is
  reported instead of hanging; `--test-suspend` **skips by default while a
  charger is online** (says why; use unplug or `erhai-charge-suspend`, or
  `--allow-charge`), detects actual suspend from PM dmesg entries rather than
  `systemctl` exit time, and classifies `previous-boot-end.txt` as
  `clean-reboot` / `clean-poweroff` / `panic/watchdog` / `unknown` (captures
  2000 previous-boot lines + shutdown/logind/PowerDevil/user journal).
  Ctrl-C finalises a partial bundle; `last` is optional; KDE/PowerDevil config
  and previous-boot user journal are collected.
- **Opt-in workaround `erhai-charge-suspend`:** installs
  `/etc/systemd/system/systemd-suspend.service.d/10-erhai-charge.conf` whose
  `ExecStartPre` hook writes `inhibit-charge` to
  `qcom-battmgr-bat/charge_behaviour`, waits until `qcom-battmgr-charge` is
  released (`wakeup_count` readable), lets `systemd-suspend` sleep, and
  `ExecStopPost` restores `auto` after resume. This makes suspend work with
  the charger at the cost of **pausing charging while asleep** (it resumes on
  wake); if the driver does not release the wake source within 6 s the hook
  restores charging and aborts suspend instead of hanging.
  ```sh
  sudo erhai-charge-suspend status
  sudo erhai-charge-suspend install   # opt-in
  sudo systemctl suspend              # or KDE/GNOME Suspend, or auto-suspend
  sudo erhai-charge-suspend remove    # revert
  ```
  This is **not enabled by default** and needs on-device confirmation. It does
  not change shutdown/power-off behaviour.
- Longer-term kernel option: patch `qcom_battmgr.c` so a live charger does not
  veto suspend / hold `charge_ws` continuously (or only hold it during
  PPS/FFC); that needs rebuilding the Ubuntu boot kernel (`boot.img`) and boot
  set validation and is not shipped in 1.1.4. Keep `boot.img`/`init_boot`
  unchanged until the shutdown/reboot distinction is clear.

## 2026-12-27 camera report (for completeness)

User-confirmed: front-camera flicker is a **sensor unstable-exposure** effect
that settles after a few seconds (not a software fix target for now); **Chrome
camera works** (PipeWire flag / `erhai-chrome-camera`); **flashlight works via
`erhai-torch-ctl`**. No camera changes in 1.1.4.

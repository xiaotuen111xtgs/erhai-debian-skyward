# erhai update pack: 1.1.3 (forky) → 1.1.4 (forky)

Power/shutdown follow-up from the 2026-12-27 `erhai-power-diag` bundles (D1
unplugged, D2 charger plugged and interrupted). No kernel, boot set or rootfs
package-base change; no new apt packages.

```sh
sudo ./install.sh
sudo reboot                       # needed for the new sleep-hook/script
sudo erhai-power-diag             # read-only; no hang with charger
```

## What changes

- **Root cause of “can't sleep with charger”**: erhai's custom `qcom_battmgr`
  charging driver keeps `qcom-battmgr-charge` awake for non-SDP/CDP chargers
  (`erhai_should_stay_awake`) and `qcom_battmgr_prepare_sleep` vetoes suspend
  while `charge_awake`; reading `/sys/power/wakeup_count` blocks while that
  wakeup event is in progress — hence 1.1.3's power diag hung at that read with
  the charger plugged (D2). Not generic kernel/ABL, not `init_boot`/`boot.img`.
- **`erhai-power-diag` 1.1.4**: reads `wakeup_sources` before `wakeup_count`,
  all blocking reads have timeouts, wakeup columns parsed correctly
  (`active_now` vs history, `qcom-battmgr-charge` explained), records
  `charge_behaviour`/thresholds/`charge_contract`, `--test-suspend` **skips by
  default with the charger online** (`--allow-charge` to force), detects actual
  suspend from PM dmesg entries instead of `systemctl` return time, classifies
  `previous-boot-end.txt` as `clean-reboot`/`clean-poweroff`/`panic/watchdog`,
  captures 2000 previous-boot lines + shutdown/logind/PowerDevil/user journal;
  Ctrl-C saves a partial bundle; `last` optional.
- **Opt-in `erhai-charge-suspend`**: install/remove a `systemd-suspend.service`
  drop-in whose pre-hook writes `charge_behaviour=inhibit-charge`, waits for
  the charger wake source to release, sleeps, and restores `auto` on resume.
  Charging pauses while asleep; uninstall to revert. Not enabled by default.
  Use for suspend with the charger (`sudo erhai-charge-suspend install` then
  Suspend/KDE auto-suspend); test on device.
- **Shutdown/auto-boot**: D1 previous boot ended in a clean userspace
  **`systemd-reboot.service`/`reboot.target`** (no panic/pstore), not a
  poweroff+ABL event. Reproduce with KDE **Shut Down** (not Restart) and check
  `previous-boot-end.txt`; a real `poweroff.target` followed by power-on is
  ABL/charging boot. No boot.img/init_boot modification.
- `docs/POWER.md` updated with D1/D2 evidence, the qcom_battmgr root cause and
  the workaround; `docs/CAMERA.md` notes user-confirmed front exposure flicker,
  Chrome camera and torch CLI working (no camera changes).

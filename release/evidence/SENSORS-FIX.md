# SSC sensors first-run failure and hardening (2026-12-24)

## What `erhjaidiag_1/` showed

- `erhai-sensors-import-persist.service` **failed** ("Import the erhai sensor
  registry from Android persist").
- `erhai-sensors-gate.service` **failed** ("Accelerometer sample gate for the
  ADSP sensor core").
- `iio-sensor-proxy.service` inactive.
- Only one IIO device existed (`spmi-adc5-gen3`); no accelerometer / ALS /
  magnetometer / gyro → auto-rotate, auto-brightness and compass/gyro auto
  probes failed.
- The kernel side is fine: ADSP/CDSP are up (`adsp is now up`, FastRPC nodes
  added, audio/charger PDR), and the sensor binaries/libs/udev rules/hexagonrpcd
  configs are installed.
- The first collector did not include the sensor unit journals, so the exact
  import error was not in `erhjaidiag_1`; `erhai-hw-diag` now collects them
  (`journalctl -b -u erhai-sensors-*`, `iio-sensor-proxy`, persist state,
  `/run/erhai-sensors-persist.log`, `/dev/disk/by-partlabel`).

This is a **real generic gap** (Ubuntu 26.04 imports the per-unit registry at
install time; Debian relies on a first-boot import from Android persist).

## Hardening applied

`erhai-import-sensors-from-persist` (assets; installed to `/usr/local/sbin`):

- accepts `/dev/disk/by-partlabel/persist` or `/dev/block/by-name/persist`
  (and `ERHAI_PERSIST` override);
- mounts ext4 or f2fs read-only; accepts `sensors/`,
  `mnt/vendor/persist/sensors/` or `persist/sensors/`;
- imports with `erhai-sensors-import-registry --force`, so a race where
  `erhai-sensors-rpcd` already attached writes the registry for the next boot
  instead of failing permanently;
- logs every step to `/run/erhai-sensors-persist.log` (and stderr → journal);
- exits non-zero only for genuine import failures, with the log path in the
  journal.

`erhai-sensors-import-registry`:

- follows symlinks that stay inside the persist source (some Android builds
  ship registry entries/`sns_reg_version` as symlinks); escaping symlinks are
  still rejected;
- accepts the alternate one-level `sensors/registry` layout when
  `sns_reg_version` is there;
- skips bad/non-text `socinfo` attributes with a warning instead of failing
  the whole import (the registry is what the sensor domain needs);
- keeps the existing size/count/name limits and atomic swap.

`erhai-sensors-import-persist.service`: `After=systemd-udevd.service
dev-disk-by\x2dpartlabel-persist.device`; still before `erhai-sensors-rpcd`.

The collector now pulls the sensor unit journals, persist registry state and
`/run/erhai-sensors-persist.log` on the next run.

## Apply on the current Debian install

From `release/erhai-dualboot-scripts/` (or copy from the new rootfs):

```sh
sudo install -m 0755 erhai-import-sensors-from-persist /usr/local/sbin/
sudo install -m 0755 erhai-sensors-import-registry /usr/sbin/
sudo install -m 0644 erhai-sensors-import-persist.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo /usr/local/sbin/erhai-import-sensors-from-persist
# expect: "import completed; registry takes effect at the next boot"
sudo reboot
```

If it reports an error, send `/run/erhai-sensors-persist.log` and
`journalctl -b -u erhai-sensors-import-persist.service
-u erhai-sensors-gate.service`; the new collector includes both.

After reboot:

```sh
systemctl status erhai-sensors-rpcd erhai-sensors-gate iio-sensor-proxy
/usr/lib/erhai/sensors/bin/ssccli --sensor=accelerometer --timeout=5
monitor-sensor
```

If the registry is imported, `erhai-sensors-rpcd` attaches the ADSP sensor
domain, `ssc-sample-gate` publishes the accelerometer, and
`iio-sensor-proxy` exposes accel/light/compass/gyro.

## Verification without a device

- `build/verify/test-sensor-import.sh` (15 checks) builds synthetic persist
  trees: registry + symlink inside source + bad socinfo attribute, one-level
  layout, escaping symlink rejection, helper `--force`/log checks and unit
  ordering. All pass; log `release/evidence/sensor-import-test.log`.
- Rootfs verify 68/68; package 19/19; QEMU login; script suite 826/9.
- Real-device confirmation is pending the user's import/reboot and next
  `erhai-hw-diag` run.

## Separate known issue

`erhai-physical-platform.service` still fails on the tablet: the Ubuntu port's
early-initramfs VM-identity correction is not in the Debian initramfs. It is
not part of the 40-row table and does not block sensors; reported here so the
failed unit is not mistaken for the sensor root cause. To be addressed in a
later init_boot round.

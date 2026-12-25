# erhai first-boot notes (Debian forky / Debian 14 testing + Skyward)

* The Debian root filesystem is an ext4 image stored inside the Android userdata
  partition by Skyward. `erhai-growroot.service` grows it to the Skyward area
  size on first boot.
* This 1.1.x rootfs targets **Debian forky (testing)** using standard forky /
  forky-updates / forky-security suites only: no backports and no package
  version pins. `apt full-upgrade` keeps working when forky becomes Debian 14
  stable, and afterwards on stable/sid/later. Future builds switch to stable by
  setting `SUITE=stable` (see `docs/BUILDING.md`).
* The per-unit sensor registry is not shipped. On first boot
  `erhai-sensors-import-persist.service` copies `sensors/` from the Android
  `persist` partition (mounted read-only) with
  `/usr/sbin/erhai-sensors-import-registry`. Install uses the forky
  `iio-sensor-proxy` 3.9 with its libssc support; the old Debian 13 private
  backport is in `OBSOLETE/`. If the sensor domain attached before the import,
  reboot once. Re-run manually with:
  `sudo /usr/local/sbin/erhai-import-sensors-from-persist && sudo reboot`.
* Return to Android with `sudo skyward-to-android` (see `/usr/sbin/skyward-*`).
  `--force` zero-padding is the default; `--no-force` requires exact sizes.
* 1.0.0 (Debian 13) users: use the `erhai-update-pack-1.0.0-to-1.1.0.tar.gz`
  release asset. 1.1.0 users: use `erhai-update-pack-1.1.0-to-1.1.1.tar.gz`.

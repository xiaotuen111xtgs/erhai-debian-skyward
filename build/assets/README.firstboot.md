# erhai first-boot notes (Debian 13 + Skyward)

* The Debian root filesystem is an ext4 image stored inside the Android userdata
  partition by Skyward. `erhai-growroot.service` grows it to the Skyward area
  size on first boot.
* The per-unit sensor registry is not shipped. On first boot
  `erhai-sensors-import-persist.service` copies `sensors/` from the Android
  `persist` partition (mounted read-only) with
  `/usr/sbin/erhai-sensors-import-registry`. If the sensor domain attached
  before the import, reboot once. Re-run manually with:
  `sudo /usr/local/sbin/erhai-import-sensors-from-persist && sudo reboot`.
* Return to Android with `sudo skyward-to-android` (see `/usr/sbin/skyward-*`).

# erhai update pack: 1.0.0 (Debian 13) → 1.1.0 (Debian forky)

This pack updates your **existing 1.0.0 Debian 13 (trixie) install** to the 1.1.0
scripts and, optionally, converts the rootfs to **Debian forky (testing)** in
place. The 1.1.0 release zip remains the cleanest option; this pack exists so
1.0.0 users do not have to reinstall to get the new tools or the forky base.

> **Back up first.** `--dist-upgrade-forky` replaces the Debian 13 package set
> with forky; it is not a full filesystem snapshot. Keep your Skyward/Android
> backups and a copy of important files. If you are unsure, install 1.1.0 fresh.
> The kernel (`boot.img`), `vendor_boot.img`, `dtbo` and Skyward `init_boot` are
> **not** changed by this pack.

## Options

```sh
# 1) Default: scripts/tools/matrix only; rootfs stays Debian 13
sudo ./install.sh --scripts-only

# 2) Opt-in: convert trixie -> forky in place, then install forky overlay + scripts
sudo ./erhai-dist-upgrade-forky --yes
#   (or: sudo ./install.sh --dist-upgrade-forky --yes)

# dry-run / inspect
sudo ./erhai-dist-upgrade-forky --dry-run
./install.sh --scripts-only --root /tmp/fake-root --dry-run
```

- **`--scripts-only`** is safe on Debian 13: it updates `skyward-*`,
  `erhai-hw-diag`, `erhai-compat-report`, `erhai-bt-*`, `erhai-gpu-diag`,
  sensor helpers, compatibility matrix and docs. The Debian 13 Mesa A830 patch
  (`erhai-mesa-a830-fix`) is **not** removed in this mode, because Debian 13
  still needs it.
- **`--dist-upgrade-forky --yes`**:
  1. checks Debian 13 + at least ~6 GiB free on `/` (grow the Skyward area first
     if needed);
  2. backs up apt sources, preferences, apt.conf and dpkg selections to
     `/var/backups/erhai-update-1.0.0-to-1.1.0-<stamp>/`;
  3. removes the trixie pin (`/etc/apt/preferences.d/10-erhai-rootfs`) and
     trixie-backports sources; writes standard `forky`, `forky-updates`,
     `forky-security` sources (no backports, no pins);
  4. `apt-get update` + `apt-get full-upgrade` to forky (20–40 min; needs
     network; may prompt for config files — non-interactive `confold`);
  5. removes Debian-13-only packages (`gstreamer1.0-vaapi`,
     `gnome-session-xsession`, `libcamera0.7`) and the old Mesa fix/private
     iio backport;
  6. installs the forky overlay delta (GNOME Shell 51 extensions, distro iio
     drop-in, IPA YAMLs, erhai units) and the new scripts;
  7. refreshes schemas/hwdb/systemd; **reboot**.
- **`--overlay`** on a 1.0.0 rootfs is refused unless `--force`; use
  `--dist-upgrade-forky` instead.

## Requirements for the in-place upgrade

- Debian 13 (trixie) 1.0.0 rootfs; network access; at least **6 GiB free** on `/`
  (a 16 GB+ Skyward area after `erhai-growroot` is strongly recommended).
- The device should be on AC power; expect 20–40 minutes (qemu-free; native arm64
  package install).
- The 8 GB rootfs image lives inside Skyward's userdata area; the upgrade writes
  into it. Ensure the Skyward area has headroom (the release zip uses a 16 GB+
  area; `erhai-growroot` grows ext4 on first boot).

## What you get after the upgrade

- **Debian forky (testing)**: GNOME Shell 51, Mesa 26.3.x (A830 native, no
  binary patch), libcamera 0.8, PipeWire 1.6.12, WirePlumber 0.5.21,
  iio-sensor-proxy 3.9 (libssc2 built in), no backports/pins → `apt
  full-upgrade` keeps working for Debian 14 stable/sid/later.
- New 1.1.0 scripts (auto zero-pad default, diagnostics, matrix, sensor helper).
- GNOME 51 extension metadata/API updates, distro iio drop-in (no private
  Debian-13 backport).
- `erhai-mesa-a830-fix` is removed; `erhai-mesa-a830-fix` and the Debian 13
  backport source remain in `OBSOLETE/` in the repository.

## Verify

```sh
cat /etc/os-release                 # VERSION_CODENAME=forky
erhai-update-pack-info
sudo erhai-hw-diag                  # 40-feature report
systemctl status iio-sensor-proxy erhai-sensors-gate erhai-sensors-rpcd
```

- Known limits remain: Pogo keyboard and touch pen are **unknown/untested**;
  camera preview needs manual confirmation; `erhai-physical-platform.service`
  may still fail (Ubuntu early-initramfs VM correction not ported); GNOME 48→51
  UI differences are GNOME's, not backports.
- **Rollback**: restore apt sources/pins from the backup and `apt-get update`;
  this does **not** downgrade installed packages. A clean rollback is
  reinstalling the 1.0.0 Skyward zip; a clean forky install is the 1.1.0 zip.
- **1.1.1**: after this pack you are on 1.1.0 scripts; apply
  `erhai-update-pack-1.1.0-to-1.1.1.tar.gz` later for media acceleration,
  camera/flashlight log receivers and Skyward image auto-detection.

## Pack contents / verification

- `install.sh`, `erhai-dist-upgrade-forky`, `pack-info.json`, `SHA256SUMS`.
- `payload/root/` — scripts/tools/matrix/sensor helpers/docs (installed in all modes).
- `payload/overlay/` — forky overlay delta (no modules/firmware; kernel unchanged).
- `install.sh --scripts-only --root <dir>` is verified offline against fixtures;
  the dist-upgrade helper is verified with `--dry-run`+apt simulation in a copy
  of the 1.0.0 rootfs; full in-place hardware install is not possible in CI.
- No fixed Android images are removed by this pack; 1.1.1 replaces the return
  path with Skyward-recovery/store auto-detection.

# Update packs

Update packs update scripts and the forky overlay delta without a full reinstall.
They are **not** full rootfs images; the release zip is the clean install path.

| Pack | From | To | Default | Optional |
|---|---|---|---|---|
| `erhai-update-pack-1.0.0-to-1.1.0.tar.gz` | 1.0.0 (Debian 13 trixie) | 1.1.0 (Debian forky) | `--scripts-only` | `--dist-upgrade-forky --yes` (in-place trixie→forky) |
| `erhai-update-pack-1.1.0-to-1.1.1.tar.gz` | 1.1.0 (forky) | 1.1.1 (forky) | scripts + forky overlay | `--scripts-only`, `--dry-run`, `--root DIR` |
| `erhai-update-pack-1.1.1-to-1.1.2.tar.gz` | 1.1.1 (forky) | 1.1.2 (forky) | scripts + forky overlay (env/mpv/focus/media/skyward) | `--scripts-only`, `--dry-run`, `--root DIR` |
| `erhai-update-pack-1.1.2-to-1.1.3.tar.gz` | 1.1.2 (forky) | 1.1.3 (forky) | scripts + overlay + permission manifest (`/usr/bin` helpers, camera/FocusCamera, power/permission tools) | `--scripts-only`, `--dry-run`, `--root DIR` |
| `erhai-update-pack-1.1.3-to-1.1.4.tar.gz` | 1.1.3 (forky) | 1.1.4 (forky) | scripts + overlay (power diag, charge-suspend hook, docs) | `--scripts-only`, `--dry-run`, `--root DIR` |

## 1.0.0 → 1.1.0

```sh
tar -xzf erhai-update-pack-1.0.0-to-1.1.0.tar.gz
cd erhai-update-pack-1.0.0-to-1.1.0
./install.sh --scripts-only            # safe: tools/matrix only; rootfs stays Debian 13
sudo ./erhai-dist-upgrade-forky --yes  # opt-in: trixie→forky in place
# or: sudo ./install.sh --dist-upgrade-forky --yes
sudo ./erhai-dist-upgrade-forky --dry-run
```

- Back up apt state → `/var/backups/erhai-update-1.0.0-to-1.1.0-<stamp>/` (not a
  filesystem snapshot), remove trixie pin/backports, write forky/-updates/-security,
  `apt-get full-upgrade`, purge trixie-only packages (`gstreamer1.0-vaapi`,
  `gnome-session-xsession`, `libcamera0.7`), remove Mesa 26.1.6 fix/private iio,
  install qcom-va-driver/ffmpeg/dav1d/lz4, overlay + scripts, reboot.
- Needs ≥6 GiB free on `/` and 20–40 min; 16 GB+ Skyward area recommended. Keep
  AC power. The kernel/boot/vendor_boot/dtbo/init_boot are unchanged.
- **Safer**: fresh 1.1.0 Skyward install. In-place conversion is verified with
  `--convert-only` and apt simulation in a copy of the 1.0.0 rootfs; the full
  install is a device test.
- `--scripts-only` keeps Debian 13 (and its Mesa fix); install 1.1.1 pack later
  for media/camera/Skyward features (1.1.1 pack expects forky for its overlay;
  on Debian 13 use `--scripts-only`).

## 1.1.0 → 1.1.1

```sh
tar -xzf erhai-update-pack-1.1.0-to-1.1.1.tar.gz
cd erhai-update-pack-1.1.0-to-1.1.1
sudo ./install.sh            # scripts + overlay (media/camera/Skyward, AV1 module, defaults)
./install.sh --scripts-only  # scripts only
./install.sh --dry-run
```

- Replaces the forky overlay delta (including the patched `qcom-iris.ko` and stock
  backup), installs `erhai-camera-diag`, `erhai-flashlight-diag`, `erhai-media-diag`,
  updated `skyward-to-android`/`skyward-store-extract`, `erhai-torch-state`, matrix.
- Keeps the 1.1.0 package base; installs `qcom-va-driver-tests`/`lz4` if missing.
  AV1 module can be reverted with `sudo erhai-media-av1 disable` (stock module
  backup shipped) and re-enabled with `enable`; reboot.
- Backups of replaced files: `/var/backups/erhai-update-1.1.0-to-1.1.1/`.
- No kernel/boot/slot changes; the kernel is unchanged (only the `qcom-iris.ko`
  media module is replaced/backed up).

## 1.1.1 → 1.1.2

```sh
tar -xzf erhai-update-pack-1.1.1-to-1.1.2.tar.gz
cd erhai-update-pack-1.1.1-to-1.1.2
sudo ./install.sh                 # scripts + forky overlay delta (default)
sudo ./install.sh --scripts-only
./install.sh --dry-run
sudo reboot                       # needed for /etc/environment, profile.d, FocusCamera
```

- Fixes the three field reports without changing the kernel/base: (1)
  `erhai-media-diag` false negatives + `LIBVA_DRIVER_NAME=qcom` in
  `/etc/environment` + `/etc/mpv/mpv.conf` (`hwdec=auto-safe`); (2) Skyward
  `skyward-to-android` mounts `/metadata` rw from the start and stops at exit 6
  rather than rebooting with stale `occupied` state (`--allow-stale-state`
  override); (3) `erhai-camera-diag --quick/--test-focus`, output to the session
  user's home, focus/sensor subdev dumps, `erhai-focus-camera` stderr logging and
  2-frame VCM settle. `skyward-switch-common.sh` robust remount; tests updated.
- Backups: `/var/backups/erhai-update-1.1.1-to-1.1.2/`.
- 1.1.0 users: apply the 1.1.1 pack first, then this one. 1.0.0 users: 1.1.0
  pack first (in-place forky conversion), then 1.1.1, then 1.1.2.

## 1.1.2 → 1.1.3

```sh
tar -xzf erhai-update-pack-1.1.2-to-1.1.3.tar.gz
cd erhai-update-pack-1.1.2-to-1.1.3
sudo ./install.sh                 # scripts + overlay + permission manifest
sudo reboot                       # needed for FocusCamera/Chromium overlay
sudo erhai-system-audit           # ownership/legacy packages/desktop/camera holders
sudo erhai-permission-fix --audit # then --apply if /etc etc. were chowned
```

- Does **not** change suites, kernel, modules/firmware, boot set or the rootfs
  package base; no new apt packages.
- Adds `erhai-permission-fix` + `rootfs-manifest.tsv.gz`,
  `erhai-system-audit`, `erhai-power-diag`, `erhai-torch-ctl` and
  `erhai-chrome-camera`; updates `erhai-camera-diag` (camera busy holders,
  desktop/GNOME detection), `erhai-focus-camera` (manual slider) and
  `/etc/chromium.d/erhai-pipewire-camera`.
- For the 2026-12-27 field system (KDE Plasma, `libcamera0.7` +
  `gstreamer1.0-vaapi` leftovers, `/etc` owned erhai): run
  `erhai-system-audit`; purge camera/media leftovers; `erhai-permission-fix
  --apply`; see `docs/PERMISSIONS.md`, `docs/CAMERA.md`, `docs/POWER.md`.
- 1.0.0 users: 1.1.0 → 1.1.1 → 1.1.2 → 1.1.3 packs in order, or fresh 1.1.3.

## 1.1.3 → 1.1.4

```sh
tar -xzf erhai-update-pack-1.1.3-to-1.1.4.tar.gz
cd erhai-update-pack-1.1.3-to-1.1.4
sudo ./install.sh
sudo reboot
sudo erhai-power-diag                    # safe with charger; no hang
sudo erhai-charge-suspend status         # opt-in hook state
sudo erhai-charge-suspend install        # enable charger suspend workaround (pauses charging during sleep)
```

- Fixes 1.1.3 power-diag hang (wakeup_count block while charger active),
  wakeup_sources parsing/active classification, `--test-suspend` charger skip
  and actual-suspend detection, previous-boot end classification, Ctrl-C
  partial save; adds opt-in `erhai-charge-suspend` (hook in `/usr/libexec`).
- No kernel/boot/rootfs package change; shutdown auto-boot is diagnosed (D1
  previous boot was a clean `reboot.target`), not “fixed” by a boot edit.

## Verification

`update-packs/verify-update-packs.sh` (see `release/evidence/update-pack-*.log`):
builds both packs, verifies SHA256SUMS, installs each into offline fixtures,
checks installed scripts/syntax/matrix, runs `--dry-run`/`--convert-only` for the
1.0.0 pack, and checks the apt source conversion in a copy of the 1.0.0 rootfs.
Full in-place `apt full-upgrade` and hardware media/camera tests are device tests.

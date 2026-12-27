# erhai update pack: 1.1.2 (forky) → 1.1.3 (forky)

Field-analysis and tooling update from the 2026-12-27 camera bundles and
report. It does **not** change suites, the kernel, modules/firmware, the boot
set or the rootfs package base; no new apt packages.

```sh
sudo ./install.sh                 # scripts + overlay + permission manifest
sudo reboot                       # needed for FocusCamera/Chromium overlay
sudo erhai-system-audit
sudo erhai-permission-fix --audit # then --apply if /etc etc. are not root:root
```

## What changes

- **Permissions**: `/usr/share/erhai-permissions/rootfs-manifest.tsv.gz`, and
  `erhai-permission-fix --audit|--apply|--check` (restores `/etc` root:root,
  special groups, setuid bits and non-root files in system trees without a
  destructive recursive chown). Clean 1.1.x has `/etc` root:root; the field
  system had it erhai-owned — see `docs/PERMISSIONS.md`.
- **System audit**: `erhai-system-audit` reports ownership/setuid, leftover
  trixie/backports packages (`libcamera0.7`, `gstreamer1.0-vaapi` are not in a
  clean image; the 2026-12-27 system had them), apt sources, active desktop
  (GNOME Shell vs KDE Plasma/Hyprland), camera holders, browsers, charger.
- **Camera**: `erhai-camera-diag` 1.1.3 adds camera holder/`camera_busy`
  detection and desktop/GNOME-shell facts (`cam -l` sees 0 while another app
  holds the camera); `erhai-focus-camera` adds a manual focus slider (0..1023;
  field bundles show the CN3927 motor works and converges to 320);
  `erhai-torch-ctl` tests the torch headlessly (GNOME extension is unavailable
  under Plasma); `erhai-chrome-camera` + `/etc/chromium.d/erhai-pipewire-camera`
  enable Chrome's PipeWire camera portal (`chrome://flags/#enable-webrtc-pipewire-camera`);
  see `docs/CAMERA.md` for the D1/D2 evidence (single-owner camera, Chrome
  V4L2 vs portal, focus, Plasma/torch).
- **Power**: `erhai-power-diag` (`--test-suspend`) collects power supplies,
  `wakeup_sources`, suspend stats, dmesg/journal incl. previous boot,
  pstore/ramoops, misc BCB; `docs/POWER.md` separates kernel/PM wakeup from
  ABL charging boot, tests Android power-off, and explains boot.img/init_boot
  (init_boot cannot cause suspend/power-off; Debian boots the Ubuntu kernel in
  boot.img). No wakeup source is disabled by default.
- Scripts/overlay: `erhai-camera-diag` 1.1.3, `erhai-focus-camera` slider,
  `erhai-torch-ctl`, `erhai-chrome-camera`, `erhai-permission-fix`,
  `erhai-system-audit`, `erhai-power-diag`, `/etc/chromium.d`.

## Verification

- Package manifest, fixture install, script syntax/py_compile, rootfs
  permission audit on clean rootfs, release evidence in `release-notes/v1.1.3.md`.
- **Still device work**: close camera apps and capture `--quick`/`--test-focus`,
  test `erhai-torch-ctl` and `erhai-chrome-camera`, run `erhai-power-diag`
  with/without charger + Android power-off test; send the bundles.

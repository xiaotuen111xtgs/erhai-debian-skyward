# erhai update pack: 1.1.0 (forky) → 1.1.1 (forky)

This pack updates an existing **1.1.0 Debian forky** install with the 1.1.1
scripts and overlay delta: media acceleration selection, camera/flashlight log
receivers, and Skyward-recovery Android image auto-detection. It does **not**
change suites, the kernel, boot/vendor_boot, dtbo, Skyward init_boot or the
rootfs package base.

```sh
sudo ./install.sh                 # scripts + forky overlay delta (default)
sudo ./install.sh --scripts-only  # scripts only
./install.sh --dry-run
```

After install: **reboot**, then:

```sh
erhai-update-pack-info
erhai-camera-diag --help
erhai-media-diag --help
sudo skyward-to-android --dry-run   # shows the auto-detected Android image source
sudo erhai-hw-diag
```

## What changes

- **Media (Adreno 830 / Iris VA-API)**: H.264/HEVC/VP9 decode + H.264/HEVC
  encode where the hardware/kernel supports it; AV1 decode enabled and
  qualified with the driver probe; VP8 (and unsupported encode combinations) use
  software fallback — see `docs/MEDIA.md` for the exact codec matrix and how to
  collect `erhai-media-diag` logs. Exact per-codec availability depends on the
  kernel module/firmware and is recorded by `erhai-media-diag` on the device.
- **Camera / flashlight log receivers**: `erhai-camera-diag` captures timed logs
  for the rear camera, front camera and flashlight while you reproduce the
  problem (GNOME Snapshot not detecting cameras vs. the dedicated
  `erhai-focus-camera` app).
- **Skyward Android images**: `skyward-to-android` auto-detects the Android boot
  images provided by Skyward recovery/store (Skyward backups/store, custom
  folder, then bundled fallback) instead of relying only on fixed bundled images;
  `--dry-run` shows the source.
- Updated compatibility matrix, `erhai-hw-diag` and diagnostics/docs.

## Verify / rollback

- `install.sh` verifies its payload checksums and installs into `/`; offline
  `--root <dir>` install is verified by the pack's check script.
- **Rollback**: the pack backs up replaced files under
  `/var/backups/erhai-update-1.1.0-to-1.1.1/`; copy them back and reboot. A
  clean rollback is reinstalling the 1.1.0 release; a clean 1.1.1 install is the
  1.1.1 zip.
- 1.1.0 users who want the complete 1.1.1 rootfs (clean install) can use the 1.1.1
  zip; this pack is for keeping the existing 1.1.0 base and updating the tools.

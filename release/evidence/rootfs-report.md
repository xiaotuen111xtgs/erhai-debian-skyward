# Debian 13 (trixie) arm64 rootfs for OnePlus Pad 2 Pro (`erhai`) — build report

Status: **base rootfs built and verified; overlay merged by lead; merged tree verified; ext4 image built by lead** (`build/rootfs.img`, 7.5 GiB, sha256 `f9a04f77…6ef7`). `rootfs-builder` built and verified the Debian base and provides the reproducible build, verification and overlay-merge tooling; lead applied the overlay, ran the finalization steps (switch scripts, Android backup set, first-boot helpers) and produced the ext4 image. The base-only → merged transition and the customize-hook failure/salvage are recorded in §2 and §8.

| Item | Value |
|---|---|
| Rootfs tree | `/home/deepseekharness/debianforerhai/build/debian-rootfs` (merged base + overlay + lead finalization; base-only build completed 13:48, overlay merged 13:48–13:51) |
| Final ext4 image (lead) | `build/rootfs.img` — 8,000,000,000 B (7.5 GiB), label `erhai-debian`, UUID `8f43c5a2-7c1e-4d2b-9a35-1e4b7c9d2f10`, sha256 `f9a04f7713f974a73aee78eceba4d1ab3ec2c0ab415bfacd00a5e0252be06ef7`; log `build/rootfs-image-build.log` |
| Build script (reproducible) | `build/rootfs-work/build-rootfs.sh` |
| Build script log | `build/rootfs-work/logs/build-YYYYMMDD-HHMMSS.log` |
| mmdebstrap transcript | `build/rootfs-work/logs/mmdebstrap.log` |
| Verification script / logs | `build/rootfs-work/verify-rootfs.sh`; `logs/verify.log` (base, 236 checks), `logs/verify-final.log` (merged, 314 checks); driver-port: `build/driver-work/merged-verify.log` |
| Package inventory (dpkg-query) | `build/rootfs-work/packages-installed.tsv` (+ `.txt`) |
| Build summary | `build/rootfs-work/build-result.txt` |
| Overlay merge helper | `build/rootfs-work/apply-overlay.sh` (alternative to `build/overlay/install-overlay.sh`) |
| Overlay contract / application | see §9 below |
| Rootfs size (uncompressed) | **merged tree 4.17 GiB apparent** (4,478,481,712 B; 4.4 GiB on disk) incl. base + overlay + switch scripts; base-only after apt-cache cleanup ≈ 3.34 GiB (base measured 3.97 GiB at verify time, before the post-salvage apt-cache cleanup); ext4 image 7.5 GiB (8,000,000,000 B) |
| Packages installed | **1218** dpkg packages (arm64; full list in `packages-installed.tsv`) + raw overlay payload (not dpkg-tracked) |
| Verification | base-only `verify.log`: **PASS=236 FAIL=0 WARN=1** (expected base-regdb WARN, now handled); merged `verify-final.log`: **PASS=314 FAIL=0 WARN=0**; driver-port merged verify PASS |
| Build date | 2026-12-24 13:29:58–13:52 (+08:00); mmdebstrap 1.5.7; host Debian 13 amd64, qemu-user aarch64 binfmt |
| Credentials | user `erhai` / `erhai` (uid 1000, sudo group, normal password sudo); root / `erhai` (console recovery) |
| Hostname | `erhai-debian` |
| Default session | GNOME 48 on Wayland via GDM; **no autologin** |

---

## 1. What was built

A Debian 13 (trixie) arm64 rootfs built with `mmdebstrap --variant=apt` plus an explicit package list (recommends disabled for the main pass, as mmdebstrap does by default), containing:

* **GNOME desktop 48**: `gnome-core` (gdm3, gnome-shell, gnome-session, gnome-control-center, gnome-settings-daemon, gnome-keyring, nautilus, gnome-terminal, gnome-software, gnome-disk-utility, gnome-calculator, gnome-remote-desktop, …), plus `gnome-tweaks`, `yelp`, `desktop-base`, `at-spi2-core`, `xwayland`, `xdg-desktop-portal-gnome`, `upower`, `accounts-daemon`/`switcheroo-control`/`bolt`, fonts (Cantarell, DejaVu, Liberation, Noto CJK, Noto Color Emoji), `ibus` + `ibus-libpinyin` (Chinese pinyin input).
* **Browser**: Debian `firefox-esr` 153.5.1esr-1~deb13u1 (the Ubuntu image uses a snap; Debian uses the native ESR package; `erhai-video-defaults`' `/usr/lib/firefox-esr/.../erhai-video.js` prefs still apply).
* **X11 fallback**: `xserver-xorg`, `xserver-xorg-input-libinput`, `xserver-xorg-video-fbdev`, `gnome-session-xsession` (Wayland remains the default; Xorg uses the built-in modesetting driver).
* **Mesa 26.1.6 from trixie-backports** (Adreno 830 / freedreno): `libgl1-mesa-dri`, `libegl-mesa0`, `libgbm1`, `libglx-mesa0`, `mesa-libgallium`, `mesa-vulkan-drivers`, `mesa-va-drivers` — all pinned to `26.1.6-1~bpo13+1`. Verified `kgsl_dri.so` + `msm_dri.so` (GL), `libvulkan_freedreno.so` + `freedreno_icd.json` (Vulkan).
* **Audio / camera stack from trixie-backports**: PipeWire 1.6.9, WirePlumber 0.5.12, `pipewire-pulse`, `pipewire-alsa`, `pipewire-audio`, `libspa-0.2-bluetooth`, `libspa-0.2-libcamera`, `pipewire-libcamera`, `gstreamer1.0-pipewire`; libcamera 0.7.1 + 0.8.0 with `libcamera-ipa` 0.8.0, `libcamera-tools` 0.8.0, `gstreamer1.0-libcamera` 0.8.0; `alsa-ucm-conf`, `alsa-utils`, `pavucontrol`; `gstreamer1.0-vaapi`, `gstreamer1.0-plugins-bad/good/base/libav`, `gstreamer1.0-gtk4`, `libva2`/`libva-drm2` (2.22.0-3), `vainfo`, `vulkan-tools`, `mesa-utils`.
* **erhai userspace dependencies**: `tuned`, `tuned-ppd` (Provides/Conflicts `power-profiles-daemon`; PPD itself is NOT installed), `systemd-zram-generator`, `iio-sensor-proxy`, `libqmi-glib5`, `libqmi-proxy`, `libqmi-utils`, `libqrtr-glib0`, `libprotobuf-c1`, `libmbim-glib4`, `libmbim-proxy`, `libgudev-1.0-0`, `libpolkit-gobject-1-0`, `polkitd`, `pkexec`, `python3`, `python3-gi`, `python3-dbus`, `python3-pyudev`, `python3-numpy`, `python3-gst-1.0`, `python3-yaml`, `gir1.2-glib-2.0`, `gir1.2-gtk-3.0`, `gir1.2-gtk-4.0`, `libglib2.0-0t64`, `libglib2.0-bin`, `libinput10`/`libinput-bin`/`libinput-tools`, `evtest`, `v4l-utils`.
* **Networking / storage**: NetworkManager (+ `nm-connection-editor`, `modemmanager`, `wpa_supplicant`, `iw`, `wireless-regdb`, `rfkill`, `dnsmasq-base`, `ppp`), `bluez` + `bluez-obexd`, `openssh-server`/`client`, `chrony` (NTS), `curl`, `wget`, `ca-certificates`, `wireless-regdb` (2026.09.03), `e2fsprogs`, `f2fs-tools`, `exfatprogs`, `ntfs-3g`, `dosfstools`, `parted`, `rsync`, `zip`/`unzip`, debug tools (`htop`, `strace`, `usbutils`, `pciutils`, `lsof`, `file`, `v4l-utils`).
* **No Debian kernel**, no `initramfs-tools`, no Debian `firmware-*` packages, no `snapd`/Ubuntu-only packages. `/usr/lib/modules` and `/usr/lib/firmware` are empty and left for `build/overlay`; `/boot` has no kernel/initrd.

### Base package list

`build/rootfs-work/packages.list` — 171 explicit entries; full installed set with versions in `packages-installed.tsv` (1218 packages, arm64; `packages-installed.txt` is the plain package+version list). The main pass used `--no-install-recommends`; a few recommended items that matter for the erhai stack were named explicitly (upower, gnome-remote-desktop, bolt, switcheroo-control, ibus, iio-sensor-proxy, xserver-xorg, gnome-session-xsession, nm-connection-editor, cracklib-runtime, cups-pk-helper, dnsmasq-base, ppp, network-manager-l10n, htop, strace, v4l-utils, openssl).

### Key versions (dpkg-query)

| Component | Installed version (from `packages-installed.tsv`) |
|---|---|
| Mesa: `libgl1-mesa-dri`, `libegl-mesa0`, `libgbm1`, `libglx-mesa0`, `mesa-libgallium`, `mesa-vulkan-drivers`, `mesa-va-drivers` | **26.1.6-1~bpo13+1** (trixie-backports; `mesa-va-drivers` is transitional in 26.1.6) |
| `libdrm2` / `libvulkan1` / `libva2` | 2.4.124-2 / 1.4.309.0-1 / 2.22.0-3 |
| PipeWire: `pipewire`, `-bin`, `-pulse`, `-alsa`, `pipewire-audio`, `gstreamer1.0-pipewire`, `libspa-0.2-bluetooth`, `libspa-0.2-libcamera`, `pipewire-libcamera` | **1.6.9-2~bpo13+1** |
| WirePlumber | **0.5.12-1~bpo13+1** |
| libcamera: `libcamera0.7` / `libcamera0.8`; `libcamera-ipa`, `libcamera-tools`, `gstreamer1.0-libcamera` | 0.7.1-1~bpo13+1 / 0.8.0-4~bpo13+1; 0.8.0-4~bpo13+1 |
| GNOME: `gnome-core` / `gnome-shell` / `gdm3` / `gnome-session` / `gnome-control-center` / `gnome-settings-daemon` / `libmutter-16-0` | 1:48+2 / 48.7-0+deb13u2 / 48.0-2 / 48.0-1+deb13u1 / 1:48.4-1~deb13u1 / 48.1-1 / 48.7-0+deb13u1 |
| `nautilus` / `gnome-terminal` / `gnome-software` / `gnome-disk-utility` / `gnome-calculator` / `gnome-remote-desktop` | 48.3-2 / 3.56.2-2 / 48.3-2 / 46.1-2+b1 / 1:48.1-2+b1 / 48.1-4 |
| `firefox-esr` / `xwayland` / `upower` | 153.5.1esr-1~deb13u1 / 2:24.1.6-1 / 1.90.9-1 |
| `systemd` / `dbus` / `libc6` (glibc) / `base-files` | 257.13-1~deb13u1 / 1.16.2-2 / 2.41-12+deb13u5 / 13.8+deb13u8 |
| `network-manager` / `bluez` / `modemmanager` / `wpasupplicant` | 1.52.1-1 / 5.82-1.1 / 1.24.0-1+deb13u1 / 2:2.10-24 |
| `tuned` / `tuned-ppd` / `systemd-zram-generator` / `iio-sensor-proxy` / `chrony` | 2.25.1-1 / 2.25.1-1 / 1.2.1-2 / 3.7-3 / 4.6.1-3+deb13u2 |
| `openssh-server` / `python3` / `libglib2.0-bin` / `udev` / `kmod` | 1:10.0p1-7+deb13u4 / 3.13.5-1 / 2.84.4-3~deb13u5 / 257.13-1~deb13u1 / 34.2-2 |
| erhai deps: `libqmi-glib5` / `libqrtr-glib0` / `libprotobuf-c1` / `python3-gi` / `python3-pyudev` / `python3-numpy` / `python3-gst-1.0` | 1.36.0-1 / 1.2.2-1+b2 / 1.5.1-1 / 3.50.0-4+b1 / 0.24.3-1 / 1:2.2.4+ds-1 / 1.26.2-1 |
| `alsa-ucm-conf` / `alsa-utils` / `gstreamer1.0-vaapi` / `gstreamer1.0-plugins-bad` | 1.2.14-1 / 1.2.14-1 / 1.26.2-1 / 1.26.2-3+deb13u3 |
| fs tools: `e2fsprogs` / `f2fs-tools` / `exfatprogs` / `ntfs-3g` / `dosfstools` / `parted` | 1.47.2-3+b12 / 1.16.0-1.1+b1 / 1.2.9-1+deb13u1 / 1:2022.10.3-5+deb13u3 / 4.2-1.2 / 3.6-5+deb13u1 |
| `wireless-regdb` / `ca-certificates` / `openssl` / `ibus` / `ibus-libpinyin` | 2026.09.03-1~deb13u1 / 20250419+deb13u1 / 3.5.9-1~deb13u1 / 1.5.32-2 / 1.15.8-2 |
| Debian kernel (`linux-image*`, `linux-headers*`), `linux-perf`, `snapd`, `power-profiles-daemon` | **not installed** (by design; kernel = Ubuntu 7.4.0-rc2-erhai from the overlay) |

---

## 2. Build method and reproducibility

`build/rootfs-work/build-rootfs.sh` (run as root; e.g. `echo dsh | sudo -S build/rootfs-work/build-rootfs.sh`):

1. Checks root, `mmdebstrap` 1.5.7, `qemu-aarch64` binfmt, ≥ 6 GiB free, and that `ROOTFS` is under `build/` before removing an old tree.
2. Runs:
   ```
   mmdebstrap --mode=root --arch=arm64 --variant=apt \
     --components=main,contrib,non-free-firmware \
     --include="$(packages.list, 171 entries)" \
     --setup-hook=build/rootfs-work/hooks/setup.sh \
     --customize-hook=build/rootfs-work/hooks/customize.sh \
     trixie build/debian-rootfs http://deb.debian.org/debian
   ```
3. `hooks/setup.sh` (before `apt-get update`): replaces the generated sources with `sources.list` (trixie, trixie-updates, trixie-security, trixie-backports; main/contrib/non-free-firmware), installs `apt-preferences` → `/etc/apt/preferences.d/10-erhai-rootfs`, and writes `/etc/apt/apt.conf.d/80-erhai-apt` (`Acquire::Retries`, `Acquire::http::Timeout`, `APT::Default-Release "trixie"`).
4. `hooks/customize.sh` (after all packages, before mmdebstrap cleanup): hostname/hosts, locales, user/groups/passwords, fstab, DNS/NM, chrony NTS files, zram config, GDM config, serial getty symlinks, service enablement, journal dir, overlay target dirs.
5. Post-build in the script: restore `/var/lib/dbus/machine-id -> /etc/machine-id` (mmdebstrap's reproducibility cleanup removes it), ensure `/etc/machine-id` is an empty 0444 file, verify the resolv.conf symlink, write package inventory with `dpkg-query --admindir`, run `verify-rootfs.sh` and write `build-result.txt`.

Inputs needed to reproduce (all in `build/rootfs-work/`): `sources.list`, `apt-preferences`, `packages.list`, `hooks/`, `misc/` (chrony NTS CA/sources + zram 50-erhai.conf copied from `build/ubuntu-rootfs`, provenance: Ubuntu `chrony` package and erhai `erhai-device-support`), `verify-rootfs.sh`. The build is network-dependent (deb.debian.org); package versions are pinned where the erhai stack requires it (§7). An equivalent rebuild takes ~17 min for the package install (~20 min end-to-end) on this host.

### Build incident and salvage (2026-12-24)

The first (and only) mmdebstrap run completed the entire package installation — all 1218 packages `install ok installed` — and then failed in the customize hook at 13:47 with `E: setup failed: env: '/usr/bin/update-locale': No such file or directory` (mmdebstrap rc=25, `logs/mmdebstrap.log`). Debian 13 ships `update-locale` in `/usr/sbin`, not `/usr/bin` as on Ubuntu.

Fix and recovery, per lead's instruction **not** to rerun mmdebstrap:
* `hooks/customize.sh` now calls `/usr/sbin/update-locale` (the only wrong path; `.sbin` paths for `locale-gen`, `groupadd`, `useradd`, `chpasswd` and all unit files were verified against the tree). No build-script change was needed.
* Because mmdebstrap aborts before its cleanup stage when a customize hook fails, the installed tree still had apt lists/cache and no user/service configuration. Lead fixed the hook (file mtime 13:48:05) and re-ran the remaining customize + post-build steps on the existing tree (`logs/customize-rerun.log`, 13:48); the full customize hook completed cleanly (user `erhai`, passwords, fstab, DNS, chrony, zram, GDM, getty, 13 service enables incl. `upower`, journal, overlay dirs), and a follow-up cleanup removed apt lists/cache. The base was then verified (`logs/verify.log`: 236 PASS / 0 FAIL / 1 WARN) and a `build-result.txt` was written (`note=salvaged after customize hook update-locale path fix`). No package was installed or removed by the salvage; `packages-installed.tsv` is the mmdebstrap-installed set.
* `finalize-upower.sh` was not needed: Debian trixie's `gnome-session-bin` has a hard `Depends: upower`, so `upower` 1.90.9-1 was installed by the main mmdebstrap pass; `upower` is also listed explicitly in `packages.list`, and `upower.service` is enabled by the (re-run) customize hook.
* Overlay merge and finalization were done by lead afterwards (§9). `verify-rootfs.sh` was extended to handle the merged state and re-run (`logs/verify-final.log`: 314 PASS / 0 FAIL / 0 WARN).

---

## 3. Desktop and session configuration

* **GDM** (`/etc/gdm3/daemon.conf`): `WaylandEnable=true`; autologin **not** enabled; `display-manager.service -> /usr/lib/systemd/system/gdm3.service`. Normal interactive login. GNOME on Wayland is the default session; "GNOME on Xorg" is available as a fallback.
* **Serial consoles**: `serial-getty@ttyMSM0.service`, `serial-getty@ttyS0.service` and `getty@tty1.service` are enabled in `/etc/systemd/system/getty.target.wants/` via `serial-getty@.service` / `getty@.service`. The `serial-getty@` template has `BindsTo=dev-%i.device`, so instances whose device node does not exist (e.g. ttyMSM0 vs ttyS0 depending on the kernel console) stay inert instead of restart-looping; `getty@tty1` covers a VT console. Login on serial with `erhai`/`erhai` or `root`/`erhai`.
* **On-screen keyboard / tablet**: GNOME Shell's built-in OSK is used (no `onboard`); touch input via `libinput` + `xserver-xorg-input-libinput` for X11.
* **Input methods**: `ibus` + `ibus-gtk3`/`ibus-gtk4` + `ibus-libpinyin` (pinyin; `zh_CN.UTF-8` locale generated). The overlay's `tablet-input-method`/`tablet-fcitx5` units remain inert without `fcitx5` (optional; see §9.2). Ubuntu's image additionally shipped ibus-table/cangjie/wubi/m17n/chewing; add with `apt install ibus-chewing ibus-m17n ibus-table ibus-table-cangjie3 ibus-table-cangjie5 ibus-table-wubi` if wanted.
* **Browser**: `firefox-esr`; `gnome-software` + `packagekit` present (no flatpak, no snapd).
* **Remote access**: `gnome-remote-desktop` installed (RDP), `openssh-server` enabled with default Debian `sshd_config` (`PermitRootLogin prohibit-password`; password login allowed for `erhai`). Disable ssh with `systemctl disable --now ssh` if not wanted.
* **Power/battery**: `upower` (1.90.9-1, enabled at `graphical.target`), `tuned` + `tuned-ppd` enabled (PPD API; profiles/`erhai-ppd.conf` come from the overlay).

---

## 4. System configuration

### 4.1 Identity, locales, machine-id
* `/etc/hostname` = `erhai-debian`; `/etc/hosts` = `127.0.0.1 localhost`, `127.0.1.1 erhai-debian` + standard IPv6 lines.
* `/etc/locale.gen`: `en_US.UTF-8` and `zh_CN.UTF-8` generated; `/etc/default/locale`: `LANG=en_US.UTF-8`, `LANGUAGE=en_US:en`. Keyboard layout `us`; timezone left at UTC (change in GNOME Settings if desired).
* `/etc/machine-id` is an empty 0444 file (the Debian image convention): systemd generates a unique ID on first boot; `/var/lib/dbus/machine-id` is a symlink to `/etc/machine-id` (recreated after mmdebstrap cleanup). Do not clone a populated machine-id onto several tablets.

### 4.2 fstab — deliberately no root entry
`/etc/fstab` contains only:
```
proc    /proc      proc    defaults                        0 0
sysfs   /sys       sysfs   defaults                        0 0
devpts  /dev/pts   devpts  rw,nosuid,noexec,relatime,gid=5,mode=620,ptmxmode=000 0 0
tmpfs   /run       tmpfs   rw,nosuid,nodev,mode=755        0 0
```
**There is no root entry and no PARTLABEL/UUID assumption.** The erhai/Skyward initramfs mounts the root ext4 image inside the userdata area read-write before `switch_root` (as `/dev/skyward-root`), so a root line could race `systemd-remount-fs`/udev. A commented standalone example (`UUID=… / ext4 defaults,noatime 0 1`) is in the file for non-Skyward use. `/dev`, `/proc`, `/sys`, `/run`, `/tmp` directories exist (`/tmp` 1777, on rootfs).

### 4.3 DNS / NetworkManager / systemd-resolved
* `/etc/resolv.conf -> ../run/systemd/resolve/stub-resolv.conf`; `systemd-resolved.service` enabled.
* `/etc/NetworkManager/conf.d/10-erhai.conf`:
  ```
  [main]
  plugins=keyfile
  dns=systemd-resolved
  ```
  NM uses the keyfile plugin only (no ifupdown installed) and pushes DNS into resolved; it does not rewrite `resolv.conf`. NM enabled (`NetworkManager.service` + dispatcher), `ModemManager` enabled, `wpa_supplicant` left to NM D-Bus activation.
* If `systemd-resolved` were ever disabled, remove the `dns=systemd-resolved`/symlink and let NM write `/etc/resolv.conf` (`rc-manager=symlink` will not overwrite a symlink; replace it with a regular file or delete it first).
* Overlay adds `/usr/lib/NetworkManager/conf.d/90-erhai-wifi-mac.conf`; base does not touch it.

### 4.4 Time: chrony with NTS bootstrap
Erhai's RTC can come up months in the past after a forced reset, so NTS certificate checks must be relaxed for the first sync. Base installs `chrony` (not `systemd-timesyncd`), keeps Debian's `chrony.conf` (which already includes `sourcedir /etc/chrony/sources.d`, `confdir /etc/chrony/conf.d`, `makestep 1 3`, `rtcsync`, and the `2.debian.pool.ntp.org` fallback), and adds Ubuntu-compatible NTS pieces copied from `build/ubuntu-rootfs/etc/chrony/`:
* `/etc/chrony/nts-bootstrap-ubuntu.crt`, `nts-bootstrap-staging-ubuntu.crt` (public NTS bootstrap CA certs),
* `/etc/chrony/conf.d/ubuntu-nts.conf` (`ntstrustedcerts 1 …`),
* `/etc/chrony/sources.d/ubuntu-ntp-pools.sources` (`pool 1..4.ntp.ubuntu.com … nts prefer`, `pool ntp-bootstrap.ubuntu.com … nts certset 1`).

The overlay adds `/etc/chrony/conf.d/90-erhai-nts-bootstrap.conf` (`nocerttimecheck 1`, `authselectmode ignore`); with it, NTS works from a stale RTC, and the plain Debian pool remains as fallback. `chrony.service` enabled.

### 4.5 zram / tuned
* `systemd-zram-generator` installed (boot-time generator, no service to enable). Base ships the same `/usr/lib/systemd/zram-generator.conf.d/50-erhai.conf` as erhai-device-support (`zram-size = min(ram / 2, 8192)`, `zstd`, `swap-priority = 100`) so the base is self-contained; the overlay may overwrite it (identical content).
* `tuned` + `tuned-ppd` installed and enabled (`tuned.service` at `multi-user.target`, `tuned-ppd.service` at `graphical.target`); Debian's stock tuned config is used. The erhai profiles (`/usr/lib/tuned/profiles/erhai-*`, `/etc/tuned/erhai-ppd.conf`, `/usr/lib/systemd/system/tuned-ppd.service.d/50-erhai-profiles.conf`) come from the overlay. `power-profiles-daemon` is not installed (`tuned-ppd` Provides/Conflicts it).

### 4.6 Services enabled (all via `/etc/systemd/system/*.wants` symlinks)
`gdm3.service` (alias `display-manager.service`), `NetworkManager.service`, `NetworkManager-dispatcher.service`, `bluetooth.service`, `ssh.service`, `systemd-resolved.service`, `chrony.service`, `tuned.service`, `tuned-ppd.service`, `switcheroo-control.service`, `accounts-daemon.service`, `ModemManager.service`, `upower.service`; getty instances `getty@tty1`, `serial-getty@ttyMSM0`, `serial-getty@ttyS0`. Debian-shipped static enables cover `systemd-sysusers`, `systemd-tmpfiles-setup`, `systemd-hwdb-update`, `systemd-udevd`, etc. `NetworkManager-wait-online` is intentionally NOT enabled (fast boot without configured Wi-Fi). `e2scrub_reap`, `fstrim.timer` not enabled.
Persistent journal: `/var/log/journal` exists (root:systemd-journal 2755), so `journalctl` survives reboots for device debugging.

### 4.7 Overlay target directories
`/usr/lib/modules`, `/usr/lib/firmware`, `/usr/libexec`, `/usr/share/...` erhai payload are NOT populated by the base; `/usr/lib/modules` and `/usr/lib/firmware` exist as empty directories for the overlay. Base owns `/etc/fstab`, `/etc/resolv.conf`, `/etc/hostname`, users/passwords; overlay files win where they overlap (e.g. chrony/tuned/zram configs, UCM, hwdb, udev rules, systemd units).

---

## 5. Users and credentials

| Account | UID/GID | Password | Groups | Notes |
|---|---|---|---|---|
| `erhai` | 1000/1000 | `erhai` | `sudo,audio,video,render,input,plugdev,netdev,bluetooth,dialout,adm,systemd-journal` | primary group `erhai` (gid 1000), home `/home/erhai`, shell `/bin/bash` |
| `root` | 0/0 | `erhai` | — | recovery console login (serial/VT); SSH root login is `prohibit-password` (key only) |

* Password hashes are set with `chpasswd` (Debian default crypt: yescrypt (`$y$j9T$…`; `ENCRYPT_METHOD YESCRYPT` in `/etc/login.defs`)); `passwd -S` reports `P` for both accounts. Change them on the device with `passwd` (or `sudo passwd root`).
* **sudo is normal (password required): `%sudo ALL=(ALL:ALL) ALL` from Debian's default `/etc/sudoers`; no NOPASSWD rule was added.** Document this for the user (e.g. `sudo -v` then commands; password `erhai`).
* Additional groups `adm` and `systemd-journal` are included so `erhai` can read logs (`gnome-logs`, `journalctl`).

---

## 6. What the base leaves for the overlay (and what it already covers)

Already covered by base (matching driver-port's dependency trail, see §9.2): `python3` stdlib + `python3-gi`/`pyudev`/`numpy`/`python3-gst-1.0`, `gir1.2-gtk-4.0`, `gstreamer1.0-gtk4/libcamera/plugins-good/plugins-bad/libav`, `pkexec`+`polkitd`, `alsa-utils` (`amixer`), `wireplumber`+`pipewire-bin` (`wpctl`, `pw-dump`, `pw-cli`), `systemd` (`hostnamectl`, `systemctl`, `systemd-detect-virt`), `util-linux`/`coreutils` (`mount`, `awk`, `od`, `timeout`), BlueZ, NetworkManager, UPower, udev + `systemd-hwdb`, tuned/tuned-ppd, iio-sensor-proxy, udisks2, gdm3 + dconf, `glib-compile-schemas` (`libglib2.0-bin`), chrony, `libqmi-glib5`/`libqmi-proxy`/`libqmi-utils`, `libqrtr-glib0`, `libprotobuf-c1`, `libgudev-1.0-0`, `libpolkit-gobject-1-0`, `libmbim-glib4`, `libinput10`, `libva2` 2.22, libcamera 0.8 + IPA 0.8 + 0.7.1 runtime.

**Empty / left to overlay**: `/usr/lib/modules` (kernel 7.4.0-rc2-erhai modules), `/usr/lib/firmware`, `/usr/libexec/erhai*`, `/usr/lib/erhai/sensors`, `/usr/share/erhai-*`, UCM `sm8750`/`OnePlus-Pad-2-Pro`, PipeWire/WirePlumber erhai confs, tuned erhai profiles, udev rules/hwdb, systemd erhai/tablet units + wants symlinks, GNOME shell extensions (`kimpanel`, `erhai-torch`, `charge-indicator`) + gschema overrides, camera IPA YAMLs, `erhai-iris-vaapi` driver, NPU firmware. On the Ubuntu image these live in the erhai-* .debs; here they are a raw overlay (not registered in dpkg — see §9.5).

---

## 7. Backports and version pinning

`/etc/apt/sources.list`:
```
deb http://deb.debian.org/debian trixie main contrib non-free-firmware
deb http://deb.debian.org/debian trixie-updates main contrib non-free-firmware
deb http://deb.debian.org/debian trixie-backports main contrib non-free-firmware
deb http://deb.debian.org/debian-security trixie-security main contrib non-free-firmware
```
`/etc/apt/preferences.d/10-erhai-rootfs` pins (priority 990):
* Mesa `26.1.6-1~bpo13+1` (version pin) for `libgl1-mesa-dri libegl-mesa0 libgbm1 libglx-mesa0 mesa-libgallium mesa-vulkan-drivers mesa-va-drivers` — Adreno 830 (`freedreno`/`msm`/`kgsl`) needs Mesa ≥ 26.1.6; trixie main only has 25.0.7. `mesa-va-drivers` is a transitional dummy in 26.1.6 (VA drivers live in `mesa-libgallium`).
* `n=trixie-backports` for the PipeWire/WirePlumber/libcamera set: `pipewire*`, `libpipewire-0.3-*`, `libspa-0.2-modules/bluetooth/libcamera`, `gstreamer1.0-pipewire`, `wireplumber*`, `libwireplumber-0.5-0`, `libcamera0.7`, `libcamera0.8`, `libcamera-ipa`, `libcamera-tools`, `libcamera-v4l2`, `gstreamer1.0-libcamera`. Why: `erhai-audio` expects WirePlumber ≥ 0.5.13 (trixie main 0.5.8; backports 0.5.12 is closest), `pipewire-libcamera` needs libcamera 0.7, and the erhai camera IPA YAMLs use the `Adjust` algorithm (libcamera 0.7.1/0.8.0; trixie's 0.4.0 lacks it).
* `APT::Default-Release "trixie"` keeps ordinary `apt install`/`upgrade` on trixie; only the pinned packages stay on backports.
* The backports pip selection was validated with an apt dry-run before building (`1190` packages, ~749 MiB download, ~3.05 GiB installed) and by `apt-cache policy` inside the built rootfs (§8). `trixie-security` is preferred for trixie updates (base-files 13.8+deb13u8, libc6 2.41-12+deb13u6, etc.).

Deviations from Ubuntu's stack and why (driver-port adapted the overlay accordingly; see §9.4):
* GNOME **48** (Debian trixie) vs Ubuntu 50 / mutter 18 → Debian `gir1.2-mutter-16`, `libmutter-16-0`; erhai extensions patched to GNOME 48 APIs; Ubuntu-patched shell/control-center/settings-daemon/ibus are not available in Debian.
* WirePlumber 0.5.12 (backports) vs Ubuntu 0.5.13; erhai speaker rule adapted to `node.name`.
* libcamera-ipa only **0.8** (`softisp`); no 0.7 IPA in backports → PipeWire/libcamera portal path may lack an IPA; GStreamer `libcamerasrc` (0.8 + IPA 0.8, used by FocusCamera) is the supported camera path. Overlay installs YAMLs in both `ipa/softisp/` and `ipa/simple/`.
* libva **2.22.0-3** (no 2.23 in trixie/backports) — `erhai-iris-vaapi` exports `__vaDriverInit_1_23` **and** a real `__vaDriverInit_1_0` alias; driver-port verified `vainfo`/probe loads the driver through libva 1.22.0 on this base (§9.4).
* ibus 1.5.32 (tail of trixie updates) vs Ubuntu 1.5.34~rc2.

---

## 8. Verification evidence

`build/rootfs-work/verify-rootfs.sh` was run twice: against the base tree immediately after salvage (`logs/verify.log`, 236 checks) and against the merged tree after overlay + lead finalization (`logs/verify-final.log`, 314 checks). It checks (FAIL = hard requirement, WARN = informational/overlay-time):
* Debian trixie os-release, arm64-only dpkg status, all packages `install ok installed`;
* no Debian kernel packages / `/boot/vmlinuz*` / `linux-image*`; no snapd/Ubuntu-only packages; no `firmware-*` packages; base: `/usr/lib/modules` empty and `/usr/lib/firmware` holds only base wireless-regdb `regulatory.db*`; merged: 1560 `.ko` + `modules.dep`/`modules.alias`/`modules.order`/`modules.builtin`, and 6645 firmware files incl. qcom/sm8750/erhai, ath12k/WCN7860, `OnePlus-Pad-2-Pro-tplg.bin`, gen80000;
* exact versions: Mesa 26.1.6-1~bpo13+1 (7 packages), PipeWire 1.6.9-2~bpo13+1, WirePlumber 0.5.12-1~bpo13+1, libcamera 0.7.1/0.8.0, `libcamera-ipa`/`gstreamer1.0-libcamera` 0.8.0-4~bpo13+1; Adreno GL/Vulkan files; libva/libdrm/libvulkan;
* GNOME desktop packages + binaries (`gnome-shell`, `gnome-terminal`, `nautilus`, `firefox-esr`), upower;
* all erhai dependency packages and tool binaries (`tuned`, `zram-generator` generator, `glib-compile-schemas`, `systemd-hwdb`, `upowerd`, `vainfo`, `vulkan-tools`, …);
* user/group/shadow/sudo checks (`id -nG erhai`, `passwd -S erhai|root`, no NOPASSWD);
* hostname/hosts/fstab (no root entry; proc/sys/devpts/run present), resolv.conf symlink, NM conf, machine-id empty + dbus symlink;
* GDM Wayland/no-autologin, display-manager symlink, serial getty symlinks, 13 service enables (incl. `upower.service`), chrony NTS files, apt sources/pinning, no leftover mmdebstrap apt config;
* chroot smoke tests under qemu-user: `id -un erhai`, `dpkg -l`, `dpkg-query` Mesa version, executable desktop binaries, `NetworkManager --version`, locale -a;
* merged tree only: overlay payload presence (sensors/audio/UCM/PipeWire/WP, tuned profiles, udev/hwdb, GNOME 48 extensions + overrides, camera IPA YAMLs in softisp+simple, Iris VA driver, NPU DSP), 11 erhai/tablet system units enabled + user `erhai-speaker-rotation`, `gschemas.compiled` contains kimpanel + tablet-charge schemas, `hwdb.bin` newer than the pogo-Esc hwdb, `fastrpc` user/group, `/var/lib/erhai` + `/var/lib/tablet-charge` state dirs, and the lead-installed switch scripts (`skyward-to-android`, `skyward-status`, `skyward-request-debian`, `skyward-backup-android`, `skyward-switch-common.sh`);
* size ≤ 7.5 GiB.

Result: **base-only `verify.log`: PASS=236 FAIL=0 WARN=1** — the single WARN was the 6 base `wireless-regdb` `regulatory.db*` entries under `/usr/lib/firmware` (expected; the check now distinguishes base regdb from overlay firmware). **Merged tree `verify-final.log`: PASS=314 FAIL=0 WARN=0**, rootfs 4.17 GiB apparent (1218 dpkg packages + raw overlay). Driver-port's independent merged verification (`build/driver-work/merged-verify.log`, run from `install-overlay.sh --verify-only` on a copy of the merged tree): **PASS**, 0 failures (ELF NEEDED 6/6 resolved, 1560 modules, gschemas, hwdb, symlink audit, vainfo expected host-only failure).

Additional checks performed by hand and recorded in `build/rootfs-work/logs/`:
* **apt pinning**: `logs/apt-policy-inside-rootfs.txt` evaluates `apt-cache policy` against the current trixie/trixie-backports arm64 indices, using the delivered rootfs's `/etc/apt/preferences.d/10-erhai-rootfs` and dpkg status (matching what apt resolves after `apt update`; the rootfs's own lists are cleaned). Candidates: `libgl1-mesa-dri`/`libegl-mesa0`/`libgbm1`/`libglx-mesa0`/`mesa-libgallium`/`mesa-vulkan-drivers`/`mesa-va-drivers` **26.1.6-1~bpo13+1 at priority 990** (trixie main 25.0.7 at 500); `pipewire*` **1.6.9-2~bpo13+1 at 990**; `wireplumber` **0.5.12-1~bpo13+1 at 990** (main 0.5.8 at 500); `libcamera0.7` **0.7.1-1~bpo13+1**, `libcamera0.8`/`libcamera-ipa`/`libcamera-tools`/`gstreamer1.0-libcamera` **0.8.0-4~bpo13+1 at 990**; `libva2` 2.22.0-3 at 500 (no backports pin). The installed set matches these candidates.
* **Overlay merge collisions**: see §9.3; pre-merge dry-run report `logs/overlay-collisions.txt` (5 collisions before driver-port removed the two `regulatory.db*` copies; the rest are byte-identical UCM MTP files + identical zram conf). Driver-port's `install-overlay.sh` verification and `verify-final.log` confirm the merged tree has the intended files.
* **Boot**: no full hardware boot and no qemu-system boot of Debian was done by rootfs-builder (the kernel/DTB/initramfs are the provided Ubuntu 7.4.0-rc2-erhai set). Chroot/qemu-user smoke tests above cover userland execution; `vainfo`/Iris probe and ELF NEEDED resolution were run by driver-port against this base (`build/driver-work/iris-va-libva222-test.log`, `elf-verify-arm64.log`, `merged-verify.log`). Lead built the ext4 image (`build/rootfs.img`, 7.5 GiB, sha256 `f9a04f77…6ef7`) from the merged tree at 13:52. The image was rebuilt clean at 14:00, then rebuilt again at 14:35 (sha256 `ebab755e…1d1992`) to restore setuid/setgid bits stripped by an assembly `chown -R` and to preload the Eliza GPU clock modules, once more at 16:24 (sha256 `b4f378e4…68e78`) for the custom-Android/store-fetch/GPU-diag script update, at 17:54 (sha256 `f8c3ebce…e8250`) to install `erhai-mesa-a830-fix`, at 18:42 (sha256 `0b55198a…55ac`) for the Python 3.13 Bluetooth fix and `erhai-bt-diag`, at 19:09 (sha256 `f9a04f77…6ef7`) for the compatibility collector/analyzer/matrix and the pre-applied Mesa A830 patch, and finally at 19:36 (sha256 `f9a04f77…6ef7`) for the default-force switch script, collector probe fixes and hardened sensor import; the released image is the 19:36 build. QEMU ran in snapshot mode, leaving the image byte-identical and `e2fsck -fn` clean. On-device validation remains for the user.

### Notable verification notes
* `e2fsprogs` / `f2fs-tools` / `exfatprogs` / `ntfs-3g` / `dosfstools` / `parted` are present for the switch scripts and rootfs image work; `util-linux` provides `lsblk`, `blkid`, `blockdev`, `flock`, `mount`, `umount`; switch scripts are POSIX sh and dependency-free (they intentionally do not need python/jq).
* `/etc/alternatives/regulatory.db` from `wireless-regdb` 2026.09.03 is the active regulatory database; the overlay's older Ubuntu 2026.02.04 copies are excluded (§9.3).
* `libgl1-mesa-dri` includes `kgsl_dri.so` (Adreno KGSL) and `msm_dri.so` (freedreno DRM); `mesa-vulkan-drivers` includes `libvulkan_freedreno.so` with `freedreno_icd.json`.

---

## 9. Overlay (driver-port) integration

`build/overlay/` (driver-port, ~871 MiB, 5995 files + 2543 symlinks / 9499 paths incl. dirs) carries: kernel modules `7.4.0-rc2-erhai-dev-ge87020348141-af979cf31` (1560 `.ko` + depmod indices, 98 MiB), the firmware closure (763 MiB), the erhai userspace stack (sensors, audio/UCM/PipeWire/WP, device-support scripts/units/udev/tuned/logind/NM/sysctl/hwdb, GNOME 48 extensions + gschema overrides, camera IPA YAMLs, Iris VA driver, NPU firmware/DSP), and `/etc/systemd/system/*.wants` symlinks for the units it enables. Details: `build/overlay-report.md` (driver-port) and `build/driver-work/`.

**State: applied.** Lead merged the overlay into `build/debian-rootfs` immediately after base verification: `build/overlay-apply.log` (13:48, `install-overlay.sh`), then again idempotently in `build/rootfs-image-build.log` (13:50) before building the ext4 image. `rootfs-builder` did not modify `build/debian-rootfs` after the base build; the merged tree was verified with `verify-final.log` (314 PASS / 0 FAIL / 0 WARN) and by driver-port on a copy (`build/driver-work/merged-verify.log`, PASS). Lead then installed the switch scripts / Android restore set / first-boot helpers and built `build/rootfs.img` (7.5 GiB, `rootfs-image-build.log`). The instructions below remain the exact recipe for rebuilding the merge from a fresh base.

### 9.1 Applying the overlay (recipe; already done by lead)

Applied form (driver-port's installer; copies payload, fixes ownership, runs all post-merge steps and its own verification; idempotent):
```
echo dsh | sudo -S build/overlay/install-overlay.sh --root build/debian-rootfs
echo dsh | sudo -S build/overlay/install-overlay.sh --root build/debian-rootfs --verify-only
```
For a fresh base, the same commands apply. Driver-port's installer log for this build: `build/overlay-apply.log`; image-build log: `build/rootfs-image-build.log`.

Alternative (equivalent; adds collision report; skips `regulatory.db*` and `install-overlay.sh`):
```
echo dsh | sudo -S build/overlay/install-overlay.sh --root build/debian-rootfs
echo dsh | sudo -S build/overlay/install-overlay.sh --root build/debian-rootfs --verify-only
```
```
echo dsh | sudo -S build/rootfs-work/apply-overlay.sh --dry-run   # collision review only
echo dsh | sudo -S build/rootfs-work/apply-overlay.sh             # copy + post-merge
```
Both do the required post-merge steps that a raw `cp -a` would miss:
1. copy payload `tar --no-same-owner` (files root:root, dirs merged; base files not deleted),
2. `ldconfig` (via target qemu binfmt; driver-port's script relies on the overlay dirs not being in ld.so.conf; running it is harmless),
3. `systemd-sysusers --root` (creates `fastrpc` user), `systemd-tmpfiles --root --create` (`/var/lib/erhai/sensors`, state dirs),
4. `glib-compile-schemas <root>/usr/share/glib-2.0/schemas` (required: overlay ships `90_erhai-power`, `95_tablet-charge`, `95_erhai-desktop`, `99_erhai-extensions` overrides + `kimpanel`/`tablet-charge` extension schemas; without it the power/desktop defaults and extension schemas are absent),
5. `systemd-hwdb update` (pogo/Bluetooth Esc keymap hwdb),
6. `update-desktop-database` (FocusCamera desktop entry),
7. enable any `erhai-*`/`tablet-*` system units with `[Install]` not already enabled by overlay symlinks (idempotent; driver-port already ships the wants symlinks), plus `upower.service` etc. from base.
After merge: `build/rootfs-work/verify-rootfs.sh` can be re-run (it will report WARN for now-populated modules/firmware and erhai payload; FAILs remain real), and driver-port runs `install-overlay.sh --verify-only` + ELF/vainfo/schema/hwdb checks.

Reminder from lead's design: **do not generate the final ext4 image until the merged tree is agreed**; the final root filesystem is an ext4 image inside the Skyward userdata area (not a GPT partition), and `/etc/fstab` intentionally has no root entry.

### 9.2 Extra Debian packages requested by the overlay
* **`upower`** — required for GNOME Shell battery/power UI and the `charge-indicator` extension. **Already present in the base**: Debian trixie's `gnome-session-bin` has a hard `Depends: upower` (1.90.9-1), so it installs even with `--no-install-recommends` (driver-port's assumption that only gir1.2-upowerglib was pulled was Ubuntu-specific). It is also listed explicitly in `packages.list`; `upower.service` is enabled at `graphical.target`; verified in the base (`/usr/libexec/upowerd`, `/usr/bin/upower`, service symlink) and in the merged tree. `finalize-upower.sh` is an idempotent safety net and was not needed.
* **Optional, not installed**: `fcitx5` (+ `fcitx5-frontend-gtk3`/`gtk4`, `fcitx5-chinese-addons`) and `im-config` — only needed to make the overlay's `tablet-fcitx5` units active; they are inert without `/usr/bin/fcitx5` and `tablet-input-method` falls back cleanly. Default input method is IBus + libpinyin.
* Nothing else: driver-port confirmed the full dependency trail of the overlay scripts is covered by the base (python3 stdlib/gi/pyudev/numpy/Gst/Gtk4, pkexec, amixer, wpctl/pw-dump/pw-cli, hostnamectl/systemctl, coreutils/util-linux, BlueZ, NM, UPower, udev/systemd-hwdb, tuned/tuned-ppd, iio-sensor-proxy, udisks2, gdm3/dconf, glib-compile-schemas, chrony; no jq/psutil/ethtool/python3-yaml/libssc/evtest/im-config hard deps).

### 9.3 Overlay collisions against the base (reviewed)
`apply-overlay.sh --dry-run` (full list in `logs/overlay-collisions.txt`):
* `/usr/share/alsa/ucm2/Qualcomm/sm8750/MTP/HiFi.conf` and `SM8750-MTP.conf` + the `conf.d/sm8750/SM8750-MTP.conf` symlink — **byte-identical** to the base `alsa-ucm-conf` 1.2.14 files; overlay also adds `OnePlus-Pad-2-Pro/` configs.
* `/usr/lib/systemd/zram-generator.conf.d/50-erhai.conf` — **identical content** (base installed the same erhai config).
* `/usr/lib/firmware/regulatory.db` + `.p7s` — overlay had Ubuntu `wireless-regdb` 2026.02.04 copies; base has Debian `wireless-regdb` 2026.09.03-1~deb13u1 managing them via `/etc/alternatives`. **Driver-port removed these two files from the overlay**; `apply-overlay.sh` also skips them (`KEEP_OVERLAY_REGD=1` to override). Other firmware (qcom, ath12k, awinic, …) is new payload, no collision.
* No Mesa/pipewire/libcamera/schema collisions; overlay has no Ubuntu Mesa/piano-mesa/erhai-mesa/erhai-snap-graphics.

### 9.4 Compatibility notes from driver-port's verification against this base
* **Iris VA + libva 2.22**: `erhai-iris-vaapi` `v4l2_drv_video.so`/`msm_drv_video.so` export `__vaDriverInit_1_23` and a real `__vaDriverInit_1_0` alias; arm64 `vainfo`/probe under qemu resolves it through base libva 1.22.0, initializes, and only fails on this host because there are no iris `/dev/video*` nodes (expected). Evidence: `build/driver-work/iris-va-libva222-test.log`. No libva replacement/package conflict.
* **ELF NEEDED check** against this base: all 6 overlay binaries/libs (`hexagonrpcd`, `iio-sensor-proxy`, `libhexagonrpc`, `libssc`, iris driver, …) resolve; 0 unresolved. All erhai ELFs need at most `GLIBC_2.38`, `GLIBCXX_3.4.32`, `CXXABI_1.3.13`; Debian 13 provides glibc 2.41, GLIBCXX_3.4.33, CXXABI_1.3.15.
* **Camera**: libcamera 0.8 + IPA 0.8 (`softisp`) with `Adjust` YAMLs; GStreamer `libcamerasrc` is the supported path (FocusCamera); PipeWire/libcamera portal may lack an IPA (no IPA 0.7 in backports) — expected, documented.
* **Speaker rule**: adapted to WirePlumber 0.5.12 (`node.name` match) because `alsa.card_name` node-rule matching only lands in 0.5.13.
* **GNOME 48 adaptations**: erhai-torch patch, charge-indicator metadata `["48","49","50"]`, `95_erhai-desktop` favorites/enabled-extensions override for Debian; `osk-tablet` and GSD ambient-brightness-curve skipped; kimpanel shipped but not enabled.
* **Sensors**: per-unit registry is machine data (import from a copy of Android `/mnt/vendor/persist/sensors` with `erhai-sensors-import-registry`, then reboot); the stack stays inactive until then by design.
* **Out of overlay (intentional)**: `/usr/sbin/erhai-switch*` + `switch-common.sh` + polkit/desktop (owned by switch-scripts / `build/scripts`), `erhai-archive-keyring`, `erhai-firefox`, `erhai-mesa`, `erhai-snap-graphics`, `erhai-apps`/tablet-app-center, `gunyahvm`, `qcom-npu-runtime` + demo model, `libcasilda`, erhai-kernel images, `erhai-kernel-retention`/`remove-generic-kernels`, `erhai-retire-legacy-debug`, `flash-kernel`, Ubuntu GNOME session mode, snapd units. NPU DSP firmware + `90-mainline-npu.yaml` are included but inert without `qcom-npu-runtime`.

### 9.5 Overlay and dpkg
The overlay is a raw file tree, not a set of .deb packages: its files do not appear in `dpkg-query`/`packages-installed.tsv`, and `apt` does not track them. Do not run `apt autoremove` expecting to clean them, and do not reinstall/overwrite them with Debian packages of the same path without re-running the merge. Base `firmware-*` packages are absent, so `/usr/lib/firmware` is owned solely by the overlay. Kernel modules' `modules.dep`/`modules.alias` indices ship in the overlay (no `depmod` needed after merge; the overlay's 14 index files are from Ubuntu's depmod of the same 1560 `.ko`).

---

## 10. Unresolved items, risks, and notes for lead

1. **Ext4 image built by lead** — from the merged tree: `build/rootfs.img`, 8,000,000,000 B (7.5 GiB), ext4 label `erhai-debian`, UUID `8f43c5a2-7c1e-4d2b-9a35-1e4b7c9d2f10`, sha256 `f9a04f7713f974a73aee78eceba4d1ab3ec2c0ab415bfacd00a5e0252be06ef7`; built by `build/build-rootfs-image.sh` (`rootfs-image-build.log`, 13:52–13:54). `rootfs-builder` did not build the image; it delivered the verified base + merge tooling. Base was ≈3.34 GiB after cleanup, overlay ≈871 MiB, merged tree 4.17 GiB apparent — well inside the 7.5 GiB uncompressed target and the 7.5 GiB image size.
2. **Overlay applied by lead** — `build/overlay` (871 MiB, 5995 files + 2543 symlinks) was merged at 13:48 (`build/overlay-apply.log`) and idempotently again during image build (`rootfs-image-build.log`); driver-port verified the merged tree (`build/driver-work/merged-verify.log`: 0 failures, 0 warnings, 10 checks; `systemd-analyze verify` over 14 units rc=0; ELF 6/6; hwdb query; Iris VA under libva 2.22). `verify-final.log`: 314 PASS / 0 FAIL / 0 WARN. For a fresh base, run `build/overlay/install-overlay.sh --root build/debian-rootfs` (or `apply-overlay.sh`) then `verify-rootfs.sh`.
3. **No hardware boot test** — this task verified via chroot/qemu-user and static checks; the kernel/DTB/initramfs are the provided Ubuntu 7.4.0-rc2-erhai set. Boot/display/Wi-Fi/BT/audio/sensors/pen/charge validation on the tablet (or a full qemu-system boot of the merged image) remains for lead / driver-port / the device-owning user. Known runtime-first-boot dependencies: overlay sensor registry import (`erhai-sensors-import-registry <copy of Android /mnt/vendor/persist/sensors>` then reboot), `fastrpc` user (created at merge and by boot sysusers), `/var/lib/erhai` tmpfiles, GDM dconf (compiled by GDM at start), hwdb (compiled at merge). Note: on the current merged `build/debian-rootfs`, `/var/lib/erhai/sensors` is `0750 root:root`; a fresh `install-overlay.sh` run and boot-time `systemd-tmpfiles-setup` set it to `0750 root:fastrpc` (driver-port's copy test and tmpfiles run verified 0:986), so the delivered image is fixed at first boot.
4. **upower** — installed via `gnome-session-bin` Depends (verified), enabled at graphical.target; not a post-install hack. `finalize-upower.sh` is an idempotent safety net. See §9.2.
5. **Ubuntu-only / Ubuntu-patched pieces** not available on Debian (piano-mesa, snap-graphics, gunyahvm, casilda, qcom-npu-runtime, Ubuntu GNOME 50 patches, Ubuntu firefox snap, erhai-archive-keyring): overlay adapts around them; NPU runtime/apps are out of scope and inert. See §9.4.
6. **Camera IPA pairing** (libcamera 0.8 IPA only; 0.7.1 runtime for PipeWire): camera via GStreamer is supported; PipeWire/libcamera portal path may not get an IPA until an IPA 0.7 package exists. Driver-port documented.
7. **WirePlumber 0.5.12 vs erhai-audio's ≥0.5.13** — overlay's `erhai-audio` dependency must be relaxed to `0.5.12` (or use the adapted config); speaker rule adapted. No Debian 13 package has 0.5.13.
8. **libva 2.22 vs erhai-iris-vaapi's `>= 2.23`** — works via `__vaDriverInit_1_0` alias; overlay's erhai-iris-vaapi dependency should accept 2.22 (or drop versioned dep). Verified load under libva 1.22.0.
9. **DNS**: resolved stub symlink + NM `dns=systemd-resolved`; if resolved is ever disabled, see §4.3 fallback. First boot before NetworkManager connects has no DNS (expected); NTS sync relies on overlay's `90-erhai-nts-bootstrap.conf`, with Debian NTP pool fallback present.
10. **Ubuntu image extras not mirrored**: `ibus-*` tables (cangjie/wubi/m17n/chewing), `fcitx5`, `im-config`, `avahi`, `rygel`, `fwupd`, `flatpak`, `snapd`, `erhai-apps`, Waydroid. Base keeps a clean Debian GNOME 48 + pinyin; optional adds listed in §3/§9.2.
11. **Changes by others / coordination**: lead applied the overlay, installed the switch scripts + Android restore set + first-boot helpers and built the image, and installed `qemu-system-arm` on the host for VM testing; driver-port built `build/overlay`/`build/overlay-report.md`/`build/driver-work`; switch-scripts built `build/scripts`/`build/scripts-report.md`. `rootfs-builder` wrote only inside `build/debian-rootfs` (mmdebstrap base build; no edits after 13:48), `build/rootfs-work`, and `build/rootfs-report.md`; the overlay dry-run only read `build/overlay`.
12. **Reproducibility caveat**: versions are pinned only for Mesa/PipeWire/WirePlumber/libcamera; other Debian packages and security updates float with the archive (trixie point release at build time: 13.8, base-files 13.8+deb13u8). A byte-identical rebuild is not guaranteed; pinning a snapshot mirror would be needed for that.
13. **First boot / cloning**: `/etc/machine-id` is empty and is generated on first boot. SSH host keys were generated at build time by Debian's `openssh-server` postinst (under qemu) and are baked into the image — if the same image is flashed to several tablets, remove `/etc/ssh/ssh_host_*` per device (or run `ssh-keygen -A`) so they do not share host keys. Bluetooth/Wi-Fi identities are derived per device on first boot by the overlay's `erhai-bt-address`/`erhai-wifi-address` units.
14. **Passwords are documented defaults** (`erhai`/`erhai`, `root`/`erhai`); change on first use. SSH is enabled with password login for `erhai`; disable if not needed (`systemctl disable --now ssh`).
15. **Verification-script maintenance**: `verify-rootfs.sh` now auto-detects base vs merged state, ignores the 6 base `wireless-regdb` entries when counting overlay firmware, checks the merged overlay payload/units/compiled caches/lead additions, and accepts both `/lib` and `/usr/lib` gdm3 alias targets. It is safe to run on the current merged tree (314 PASS / 0 FAIL / 0 WARN).
16. **Figures**: the ext4 image contains the merged tree *plus* lead's switch scripts/Android restore/first-boot additions (tree bytes 4,478,481,712 at image-build time; image 8,000,000,000 B). `packages-installed.tsv` reflects dpkg only (1218); overlay/lead additions are covered by `verify-final.log` and driver-port's checks.

---

## 11. File map

```
build/debian-rootfs/                       merged Debian 13 arm64 rootfs (base + overlay + lead finalization; verified)
build/rootfs.img                           final ext4 image built by lead (7.5 GiB; sha256 f9a04f77…6ef7)
build/rootfs-report.md                     this report
build/overlay-apply.log                    lead's overlay merge log (install-overlay.sh, 13:48)
build/rootfs-image-build.log               lead's image build log (second idempotent overlay apply, switch scripts, ext4)
build/overlay/                             driver-port overlay payload + install-overlay.sh (not installed as a file into the rootfs)
build/overlay-report.md                    driver-port's overlay report
build/driver-work/                         driver-port evidence: merged-verify.log, merged-checks-run.log, iris-va-libva222-test.log, elf-verify-arm64.log, …
build/scripts/, build/scripts-report.md    switch-scripts deliverables (installed into the rootfs by lead)
build/rootfs-work/
  build-rootfs.sh                          reproducible base builder (mmdebstrap + hooks + post steps + verify)
  verify-rootfs.sh                         requirement checks (auto-detects base vs merged state)
  apply-overlay.sh                         overlay merge helper (tar --no-same-owner + post-merge + collision report)
  finalize-upower.sh                       idempotent upower.service safety net (not needed; upower is a gnome-session-bin dep)
  packages.list                            171 explicit package entries
  sources.list, apt-preferences            apt sources and pinning installed into the rootfs
  hooks/setup.sh, hooks/customize.sh       mmdebstrap hooks (config as code; /usr/sbin/update-locale fix)
  misc/chrony/*, misc/zram-generator/*     NTS CA/sources + 50-erhai.conf copied from build/ubuntu-rootfs
  packages-installed.tsv / .txt            dpkg-query inventory (1218 packages) of the delivered rootfs
  build-result.txt                         size/package count summary (written during salvage)
  logs/
    build-20261224-132958.log              orchestrator transcript (failure at customize rc=25)
    mmdebstrap.log                         mmdebstrap transcript up to the customize failure
    customize-rerun.log                    lead's successful customize rerun on the installed tree
    verify.log                             base verification (236 PASS / 0 FAIL / 1 WARN)
    verify-final.log                       merged-tree verification (314 PASS / 0 FAIL / 0 WARN)
    apt-policy-inside-rootfs.txt           pinning evidence (Mesa/WP/libcamera candidates at priority 990)
    overlay-collisions.txt                 pre-merge dry-run collision list vs build/overlay
    overlay-apply-20261224-134032.log      apply-overlay.sh dry-run log (pre-merge collision scan)
```
Overlay merge script: `build/overlay/install-overlay.sh` (preferred; used by lead) or `build/rootfs-work/apply-overlay.sh` (equivalent). `overlay-applied.txt` and `upower-install.log` were not created because `apply-overlay.sh`/`finalize-upower.sh` were not the paths used (driver-port's installer and the main build did the work).

---

## 12. Quick reference

* Login: `erhai` / `erhai` (GDM, Wayland); root console `root` / `erhai`; `sudo` asks for `erhai`.
* Serial: `serial-getty@ttyMSM0` and `serial-getty@ttyS0` enabled (115200 8N1); `getty@tty1` enabled.
* SSH: `ssh erhai@<ip>` (password `erhai`); root SSH is key-only by default.
* Add packages on device: `sudo apt update && sudo apt install <pkg>` (backports pinned for Mesa/PipeWire; default release trixie).
* Overlay merge (already applied by lead; recipe for a fresh base): `echo dsh | sudo -S build/overlay/install-overlay.sh --root build/debian-rootfs` (or `build/rootfs-work/apply-overlay.sh`).
* Verify: `echo dsh | sudo -S build/rootfs-work/verify-rootfs.sh build/debian-rootfs` (auto-detects base vs merged; expect 314 PASS on the merged tree).
* Image: `build/rootfs.img` (7.5 GiB, ext4 label `erhai-debian`, sha256 `f9a04f77…6ef7`), built by lead from the merged tree.
* Rebuild from scratch: `echo dsh | sudo -S build/rootfs-work/build-rootfs.sh` (wipes and rebuilds `build/debian-rootfs`; ~20 min end-to-end; needs network).

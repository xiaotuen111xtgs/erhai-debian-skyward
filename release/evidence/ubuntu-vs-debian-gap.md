> **Update after first on-device compatibility run (erhjaidiag_1, 2026-12-24):**
> GPU/display/Bluetooth/battery/video/camera are confirmed at parity or better
> than this static study predicted (the missing `vah264dec`/`vah265dec` in the
> pre-Mesa-fix log disappeared after the A830 patch; camera video nodes and
> `gnome-snapshot` are present; `csiphy 4 init fail` still needs a preview
> test). The remaining real gap is SSC sensors: the first-boot persist import
> failed; the helper/registry importer were hardened and need a reboot to
> confirm. See `SENSORS-FIX.md` and `COMPAT-DIAG.md`.
>
> **Update (final 19:09 rootfs):** the Mesa A830 wildcard ID patch
> (`0xffff44050001`) is now **pre-applied** in `libgallium` and
> `libvulkan_freedreno` (originals kept in `/var/lib/erhai/mesa-a830-backup/`),
> and the user confirmed GPU acceleration works. The "not applied" wording in
> §3.1 describes the earlier 18:42 build; the remaining Mesa differences are
> the Ubuntu patch set (shared-context/tex-seqno/explicit-sync/ir3/Turnip).
> The final rootfs also includes `erhai-hw-diag` / `erhai-compat-report` /
> `compat/matrix.json`, so on-device confirmation is now possible.

# Ubuntu 26.04 → Debian 13 compatibility-parity diagnostic (erhai / OnePlus Pad 2 Pro)

Scope: the hardware/software support table in the upstream README
(`/tmp/onepluspad-2pro-mainline/README.md#硬件支持`, v1.0.2, 40 rows). For every
row this report records what the Ubuntu 26.04 reference actually ships
(packages + files + units + kernel/DTB/firmware), what the Debian 13 build has
instead, and whether the difference is a real gap, a shared limitation, an
Ubuntu-only feature, or just unverified on hardware.

- Reference tree: `/tmp/onepluspad-2pro-mainline` (README, docs/*, packaging/*,
  tools/*); unpacked Ubuntu 26.04 rootfs: `build/ubuntu-rootfs` (1878 dpkg
  packages, `dpkg-query --admindir=build/ubuntu-rootfs/var/lib/dpkg`).
- Our tree: `build/debian-rootfs` (1218 dpkg packages, Debian 13.8), raw
  overlay `build/overlay` (307 payload entries + kernel modules + firmware),
  plus `BUILD_REPORT.md`, `build/rootfs-report.md`, `build/overlay-report.md`,
  `build/scripts-report.md`, `build/scripts/README.md`, `release/evidence/`.
- Feature ids match `build/compat/matrix.json` (the device probe matrix used by
  `erhai-hw-diag` / `erhai-compat-report`).
- Verdict vocabulary: **generic-portable gap** (software difference that can be
  fixed in the Debian tree), **expected limitation** (distro/lifecycle or
  upstream-approved limitation; do not chase as a bug), **ubuntu-only**
  (reference packaging/feature that should not be ported; Debian diverges by
  design), **manual test** (no software gap found in the trees; on-device
  verification is still required - most rows are in this class because the
  Debian build has not had a full hardware pass).

## Bottom line

1. **Kernel, DTB, boot images, modules and firmware are at parity.** Debian
   boots the *unmodified* Ubuntu 7.4.0-rc2-erhai kernel/`boot.img`/
   `vendor_boot.img` and uses the same DTB and boot cmdline
   (`mem_sleep_default=s2idle`); the overlay carries the same 1560 `.ko`
   modules, 4133 firmware files vs 4131 in Ubuntu; the only file-set difference
   is regulatory.db: Debian `wireless-regdb` ships 4 files (debian/upstream
   alternatives + 2 symlinks) vs Ubuntu linux-firmware's 2, every other
   firmware file is identical, and all erhai firmware additions
   (`qcom/sm8750/erhai/*`, `ath12k/WCN7860/hw2.0/erhai/*`, `qca/*`,
   `awinic/erhai/*`, `novatek/nt36536-xn242.bin`,
   `wireless_pen/24926/cps8601_firmware.bin`, Iris `vpu35_4v.mbn`, audio
   topology). Kernel config for the hardware is the reference config
   (`CONFIG_ATH12K=y`, `CONFIG_BT_QCA=y`, `CONFIG_BATTERY_QCOM_BATTMGR=y`,
   `CONFIG_CHARGER_SC8547A=y`, `CONFIG_CHARGER_CPS8601=m`,
   `CONFIG_VIDEO_QCOM_IRIS=m`, `CONFIG_VIDEO_QCOM_CAMSS=m`,
   `CONFIG_VIDEO_SC820CS=m`, `CONFIG_VIDEO_SC1300CS=m`,
   `CONFIG_BACKLIGHT_KTZ8866=y`, `CONFIG_KEYBOARD_ONEPLUS_POGO=m`,
   `CONFIG_SND_SOC_AW88261=m`, `CONFIG_QCOM_FASTRPC=m`, `CONFIG_GUNYAH=m`, ...).
   No kernel/config/firmware gap was found.
2. **The erhai userspace payload is almost entirely hand-ported.** 369 of the
   404 non-doc/non-module/non-firmware paths from Ubuntu's erhai packages exist
   at the same path in `build/debian-rootfs`; the 35 not present are the
   declared Ubuntu-only or relocated items (including directories): Ubuntu
   session mode (`/usr/share/ubuntu/...`), old `erhai-switch`/`switch-common.sh`,
   snap drop-ins, old `erhai-firefox` `/usr/lib/firefox/...` path (moved to
   `/usr/share/firefox-esr/...`), `/etc/flash-kernel`, `/var/lib/erhai/switch`,
   and kernel-retention/legacy-debug helpers. See `build/overlay-report.md`
   §4.5 and §3.
3. **Real gaps that block or degrade table rows** (details in §3):
   - **GPU/Mesa**: Debian Mesa 26.1.6 lacks the A830 speedbin wildcard; the
     device log shows llvmpipe/`kms_swrast` and Turnip
     `VK_ERROR_INCOMPATIBLE_DRIVER`. `erhai-mesa-a830-fix` is installed in the
     rootfs but **not applied** (and the Ubuntu Mesa patch set - shared-context
     fix, `fd6_texture_state` thread-safe tex seqno, explicit sync, ir3/Turnip
     A8xx fixes - is not in Debian's stock Mesa).
   - **Camera**: default Suite "Snapshot" uses the PipeWire camera portal
     (`pipewiresrc` + `org.freedesktop.portal.Camera.OpenPipeWireRemote`); on
     Debian `libspa-0.2-libcamera` links `libcamera0.7`, but
     `libcamera-ipa` 0.8 only ships `ipa_softisp.so` and no 0.7
     `ipa_soft_simple.so` / `soft_ipa_proxy` exists. `erhai-focus-camera`
     (`libcamerasrc` 0.8 + IPA 0.8) is the alternative path.
   - **GStreamer VA / video playback**: `vainfo` loads Iris and lists
     H.264/HEVC/VP9 VLD + H.264/HEVC encode, but the device log's
     `gst-inspect-1.0 vah264dec` / `vah265dec` report "No such element"; in a
     qemu check of the current rootfs both the `va` and `vaapi` plugins report
     **0 features**. Debian also has Totem 43.2 instead of Showtime 50.0.
   - **Auto-brightness curve and brightness persistence**: Ubuntu patches
     GSD 50 (`ambient-absolute-curve.patch` + `/usr/share/gnome-settings-daemon/
     ambient-brightness-curve`) and GNOME Shell 50 (`brightness-persist`,
     `brightness-auto-first-run`, `brightness-no-edid`); Debian GNOME 48 has
     none of these, so the stock ColorOS curve and "brightness kept across
     logout/restart" are absent.
   - **Power key**: Ubuntu GSD 50 `+piano3` adds `power-button-action='lock'`;
     Debian GSD 48's enum has no `lock`, so the tablet defaults to suspend on
     the power key.
   - **External touchscreen mapping**: Ubuntu's `external-touch-output.patch`
     maps unmatched USB/Bluetooth touchscreens to a single external monitor;
     not in Debian's gnome-shell/mutter.
   - **Tablet OSK / IME extras**: `osk-tablet@tablet-linux` targets GNOME Shell
     50 and is not installed; Ubuntu's IBus carries the
     `engineproxy-cancel-use-after-free.patch` (upstream 14ec1665, not in
     Debian 1.5.32) and extra ibus tables; Fcitx 5 remains optional on both.
   - **Update/kernel lifecycle** is Ubuntu-only (signed erhai APT repo, APT
     kernel/boot image updates); Debian updates require rebuilding the rootfs
     image/boot set and uses Skyward for dual boot.
4. **Explicitly Ubuntu-only / out of scope** (§2): snapd/Snap graphics and the
   snap app center, Ubuntu-patched GNOME 50 (shell/mutter/gsd/g-c-c/ibus),
   GunyahVM + casilda, qcom NPU runtime/demo, Resources, `erhai-apps`,
   `erhai-settings`/port-author, `erhai-mesa`/`piano-mesa` wrappers,
   `erhai-archive-keyring`, `erhai-firefox` (Mozilla APT/snap removal), the old
   `erhai-switch` and `erhai-kernel*` packages.
5. **Not yet validated on hardware** (as of this diagnostic): audio
   UCM/topology/speaker rotation, charging menu/pause, sensors (auto-rotate,
   compass/gyro, registry import), camera, VA-API decode, H.264/HEVC playback,
   Fcitx 5 takeover, GNOME 48 extensions, and most GNOME 48 edge cases. Use
   `build/compat/matrix.json` + `erhai-hw-diag` on the device; the raw device
   log already provided (`gpudebugging.txt`, `erhai-bt-diag.txt`) only covers
   GPU/VA/BT/DRM and is the source of the GPU, GStreamer and Bluetooth findings
   above.

---

## 1. Per-feature parity table

`Ubuntu` = expected status in the README table (✅/🟡/❌) plus the packages/files
that implement it in the Ubuntu rootfs or upstream packaging. `Debian` = what
is actually present in `build/debian-rootfs`/`build/overlay`. "Ported" means a
hand-ported overlay file exists at the same/relocated path (not dpkg-owned).

### 平台、显示与输入 / Platform, display and input

| id | Feature | Ubuntu 26.04 (README status + implementation) | Debian 13 evidence | Verdict | Concrete packages/files/services to port or check |
|---|---|---|---|---|---|
| `system-update` | 系统更新 / System updates (✅) | `erhai-archive-keyring` 1.2 (`/etc/apt/sources.list.d/erhai.sources`, keyring), `erhai-kernel`/`erhai-kernel-image` APT updates, `erhai-switch`/`switch-common.sh`, `erhai-release-notifier` (now oldlibs), `mainline-update` (not installed). | No erhai repo/keyring; `/etc/apt/sources.list` = trixie + trixie-updates + backports + security only. No APT kernel (`/boot` empty, no `linux-image*`/`erhai-kernel*`). Update = rebuild rootfs + boot set (Skyward). | **ubuntu-only** (project update channel); Debian security updates still work | Document Debian rebuild/update procedure; never mix Ubuntu erhai repo; consider a Debian-side update story only if rebuilt packages exist |
| `boot-storage` | 启动与存储 / Boot and storage (✅) | Same kernel + Ubuntu `boot.img`/`vendor_boot.img` + DTB; `erhai-switch` writes A/B triplet; UFS + ext4/squashfs; `erhai-growroot` not needed (fixed layout). | Same Ubuntu `boot.img`/`vendor_boot.img` SHA-256 unchanged; own `init_boot` RAM disk (loads `dm-mod.ko`, runs Skyward map, `switch_root`); ext4 rootfs.img in Skyward area; `skyward-*` scripts; on-device boot proven (`gpudebugging.txt`). | **manual test** (equivalent boot/storage; different installer) | Verify install/restore/switch paths and `skyward-status`; no A/B slot rotation by design |
| `display` | 内置显示 / Internal display (✅) | Dual DSI/DSC, 120 Hz default + 90 Hz; `DRM_MSM=y` + panel `NT36536`; `erhai-display-power` was replaced by GNOME standard blanking and is an empty transitional package in v1.0.2 (not installed). | Same kernel/DTB; GNOME 48/mutter 16; backlight via `led-backlight`/`CONFIG_BACKLIGHT_KTZ8866=y`; `erhai-display-power` intentionally absent (obsolete). | **manual test** (equivalent) | Check `/sys/class/drm/card0-DSI-1` modes, 120/90 Hz switch and blanking; no backlight service to port |
| `touch` | 触控 / Touch (✅) | Novatek NT36536 kernel driver + `novatek/nt36536-xn242.bin` firmware; libinput 1.31.1; `erhai-cover` inhibits touch + pen while lid closed. | Same kernel/firmware; libinput 1.28.1; `erhai-cover` + `erhai-cover.service` ported/enabled; no other userspace. | **manual test** (equivalent) | `libinput list-devices`, multi-touch, login, cover inhibit |
| `gpu` | GPU 与桌面 / GPU and desktop (✅) | `erhai-mesa` 26.2.6+erhai16 → exact Ubuntu `libgl1-mesa-dri`/`mesa-vulkan-drivers`/`mesa-libgallium`/`libegl-mesa0`/`libgbm1` 26.2.6-0ubuntu0~sm8750.3 + `piano-mesa` 1.6.0-2 pin; shared patch set (`freedreno-a830v1`, `piano-fixes`, `freedreno-thread-safe-tex-seqno`, `freedreno-explicit-sync`, `freedreno-syncobj-fd`, `ir3-*`, `turnip-a8xx-*`, `turnip-ssbo-wide-reads`). | Mesa 26.1.6-1~bpo13+1 (stock, no erhai patches); `libdrm2` 2.4.124; `libvulkan1` 1.4.309. Device log: GL `llvmpipe (LLVM 19.1.7)`, EGL `kms_swrast`, Turnip `chip_id=E844050001 ... VK_ERROR_INCOMPATIBLE_DRIVER`; `/usr/sbin/erhai-mesa-a830-fix` present but **not auto-run**; binaries still have only the old `0xffff44050000` ID. | **generic-portable gap** (high; blocks desktop GPU / Vulkan) | Run `erhai-mesa-a830-fix` (or rebuild Mesa 26.2.6/26.3 with the shared patch set); test `glxinfo -B`, `eglinfo`, `vulkaninfo`, `vkmark`, GNOME Shell/Showtime; pin Mesa if needed. See `release/evidence/GPU-ANALYSIS-A830.md` |
| `brightness` | 手动亮度 / Manual brightness (✅) | Backlight is kernel `led-backlight` (two KTZ8868 = one device), brightness written through GNOME/logind; GNOME Shell 50 `+piano5` has `brightness-persist`/`brightness-auto-first-run`/`brightness-no-edid` so the slider is kept across logout/restart; `erhai-display-power` no longer used. | Kernel backlight same; GNOME 48 slider works via logind; **no** brightness-persist patches (GNOME 51 backport), no `erhai-display-power`. Overlay has no shell brightness patch. | **generic-portable gap** (medium; manual brightness works, persistence does not) | Backport `brightness-persist` + `brightness-no-edid` (+ auto-first-run) to gnome-shell 48 or add an extension; test logout/login/reboot and 5%→100% slider; check `/sys/class/backlight` |
| `pogo-keyboard` | 磁吸键盘 / Pogo keyboard + touchpad (✅) | Kernel `oneplus-pogo-keyboard`; `99-erhai-pogo-esc.hwdb`; `31-erhai-pogo-keyboard.quirks`; GNOME 50 OSK behavior + optional `osk-tablet@tablet-linux` extension; `erhai-cover` inhibits while closed. | Kernel same; hwdb + libinput quirks ported and `hwdb.bin`/`gschemas.compiled` built; GNOME 48 built-in OSK; no `osk-tablet` (GNOME 50 internals). | **manual test** (core input likely equivalent; tablet OSK extension missing) | Test Esc over pogo/BT, Fn/F1–F12, BT touchpad drag, detach/attach + OSK behavior; optionally port OSK extension (GNOME 48 work) |
| `input-method` | 输入法 / Input methods (✅) | IBus 1.5.34~rc2+sm8750.1 (+`engineproxy-cancel-use-after-free.patch` = upstream 14ec1665), `ibus-gtk`/`gtk3`/`gtk4`, `ibus-libpinyin` 1.16.5, `ibus-chewing`/`m17n`/`table*`; Fcitx 5 optional (not preinstalled); `tablet-input-method`, `tablet-fcitx5.service`, kimpanel, `osk-tablet`. | IBus 1.5.32-2, `ibus-gtk3`/`gtk4`, `ibus-libpinyin` 1.15.8; no `ibus-gtk`, no extra tables; no `im-config`, no fcitx5; `tablet-input-method`/`tablet-fcitx5`/kimpanel ported, units inert until fcitx5 installed; no `osk-tablet`. | **generic-portable gap** (low/medium) + **expected limitation** (OSK on GNOME 48) | Optional: install `fcitx5`/`im-config`/`ibus-table*`/`ibus-m17n`/`ibus-chewing`; test Fcitx 5 takeover + kimpanel; test IBus field switching (1.5.32 may still hit the UAF); OSK tablet extension requires GNOME 50 |
| `stylus` | 手写笔 / Active pen (✅) | Kernel NT36536 pen scanning + firmware; libinput; `erhai-cover` inhibit on lid close. | Same kernel/firmware; `erhai-cover`; libinput 1.28.1; no extra userspace. | **manual test** (equivalent) | Pressure, hover, orientation, cover inhibit |
| `pen-charge` | 笔充电 / Pen charging (✅) | Kernel `CHARGER_CPS8601=m` + `cps8601_firmware.bin`; `erhai-pen-connect` + `erhai-pen.service`; BlueZ 5.85; v1.0.2 kernel power-up order. | Same kernel + firmware + `erhai-pen-connect`/service (enabled); BlueZ 5.82; `erhai-bt-address` fixed for Python 3.13. | **manual test** (equivalent; BT address fix verified statically/device rootfs) | Dock pen, Pencil 2 connect + battery over Bluetooth; check `/sys/bus/i2c/drivers/cps8601-pen-charger` |

### 无线与 USB / Wireless and USB

| id | Feature | Ubuntu 26.04 (README status + implementation) | Debian 13 evidence | Verdict | Concrete packages/files/services to port or check |
|---|---|---|---|---|---|
| `wifi` | Wi-Fi / WCN7860 ath12k (✅) | Kernel `ATH12K=y`; firmware `ath12k/WCN7860/hw2.0/erhai/{board-2.bin,regdb.bin}`; `erhai-wifi-address` + udev rule + `NetworkManager/conf.d/90-erhai-wifi-mac.conf`; `wireless-regdb` world `00`; NM 1.54.3; 5 GHz passive-only / no 5 GHz AP; don't change country while associated. | Same kernel, same firmware files; `erhai-wifi-address` + `81-erhai-wifi-address.rules` + NM conf ported; `wireless-regdb` 2026.09.03 (newer than Ubuntu's 2026.02.04; `/usr/lib/firmware/regulatory.db` → Debian alternatives); NM 1.52.1; `iw` 6.9. | **manual test** (equivalent) | `iw reg get` (expect 00), boot auto-connect, scan 36–64, `erhai-wifi-address --show`; do not change regdomain while associated |
| `bluetooth` | 蓝牙 / WCN7860 BlueZ (✅) | Kernel `BT_QCA=y`/`BT_HCIUART=y`; `qca/gngbtfw20.mbn` + `gngbtnv20.bin`; `erhai-bt-address`/`erhai-bt-address-generate` units; BlueZ 5.85. | Same kernel/firmware; units enabled; `erhai-bt-address` patched for Debian Python 3.13 `bind()` (libc `sockaddr_hci` fallback) and in the released rootfs; BlueZ 5.82. Device log: hci0 + QCA firmware loaded; earlier failure was exactly the Python 3.13 bind. | **manual test** (equivalent after fix) | Verify `erhai-bt-address --show/--apply`, `bluetoothctl show`, scan/connect; do not copy `/var/lib/erhai/bt-address` between units |
| `usb-gadget` | USB 设备模式 / USB-C NCM (🟡) | Kernel USB gadget/configfs + `USB_F_NCM`; known 🟡 (some replug cycles need reboot); developer-mode current declaration in kernel/DTB. | Same kernel/config (USB_CONFIGFS=y, USB_F_NCM=y); no erhai userspace. | **expected limitation** (same as Ubuntu; verify) | Test NCM network + replug; expected partial |
| `usb-host` | USB 主机外设 / USB host (✅) | Kernel xHCI/TYPE-C/USB role; `usbutils`; dock/OTG quirk fixes in kernel; no erhai package. | Same kernel; `usbutils`, `pciutils`, `v4l-utils`; no erhai package. | **manual test** (equivalent) | USB-A adapter drive powered/mounted; mouse via dock; USB audio |
| `usb-storage` | USB 存储格式 / UAS exFAT NTFS3 (✅) | Kernel UAS/NTFS3/exFAT; `exfatprogs` 1.3.2, `ntfs-3g` 2022.10.3, `udisks2` 2.10.91, gvfs 1.60; `90-erhai-internal-storage.rules` hides Android partitions. | Kernel same; `exfatprogs` 1.2.9, `ntfs-3g` 2022.10.3, `udisks2` 2.10.1, gvfs 1.57; `90-erhai-internal-storage.rules` ported. | **manual test** (equivalent) | exFAT/NTFS3 read/write + Chinese names + auto-mount; ISO 9660/Joliet/UDF optical; only Linux partitions shown |
| `external-display` | 外接显示 / DP Alt Mode (✅) | Kernel DP Alt Mode + mux drivers (`fsa4480`/`nb7vpq904m`/`ps883x`/`ptn36502`/`typec_displayport`); GNOME 50; `external-touch-output.patch` maps USB/BT touchscreens to the single external monitor; `external-touch-output` is a GNOME Shell patch (not an extension). | Same kernel/DTB; GNOME 48; **no** `external-touch-output` patch; overlay has no equivalent. External output path untested. | **generic-portable gap** (external touchscreen mapping); output itself **manual test** | Test DP output; adapt/backport `external-touch-output` to gnome-shell 48 or add a small extension; test touch on external monitor |
| `dp-audio` | 外屏声音 / DisplayPort audio (✅) | Kernel + UCM `Qualcomm/sm8750/OnePlus-Pad-2-Pro/DisplayPort.conf` + PipeWire/WirePlumber DP sink; PipeWire 1.6.2 / WirePlumber 0.5.13. | UCM DisplayPort.conf + PipeWire 1.6.9 / WirePlumber 0.5.12 ported; same kernel; no DP-specific script. | **manual test** (equivalent; untested) | Plug DP monitor, check `wpctl status`/PipeWire DP sink, select output |

### 音视频与传感器 / Audio, video and sensors

| id | Feature | Ubuntu 26.04 (README status + implementation) | Debian 13 evidence | Verdict | Concrete packages/files/services to port or check |
|---|---|---|---|---|---|
| `mic` | 内置麦克风 / Internal mic (✅) | WCD939x/ALSA/PipeWire; UCM HiFi capture (`CapturePCM "hw:${CardId},2"`), 2-channel; kernel same; `erhai-audio` 0.11.0. | Same kernel; UCM HiFi + topology `OnePlus-Pad-2-Pro-tplg.bin` ported; PipeWire 1.6.9; `erhai-audio` payload in overlay. | **manual test** (equivalent; untested) | `alsaucm -c OnePlus-Pad-2-Pro list`, record 2ch before/after suspend |
| `speaker` | 扬声器 / Six AW88261 (🟡) | UCM `Speaker` verb + `OnePlus-Pad-2-Pro-tplg.bin` + `awinic/erhai/aw88261_acf.bin`; `erhai-audio-speaker` (disable/enable persists); `erhai-speaker-rotation` (PipeWire filter-chain + Mutter); WirePlumber `channelmix.max-volume=1.0`; DSP speaker protection absent (upstream 🟡). | All UCM/topology/ACF/scripts/units/PipeWire/WirePlumber ported; WirePlumber 0.5.12 rule adapted from `alsa.card_name` to `node.name`; same missing vendor DSP protection; no runtime test. | **expected limitation** (DSP speaker protection missing upstream) + **manual test** (port) | Verify speaker route, `erhai-audio-speaker status`, `wpctl inspect @DEFAULT_AUDIO_SINK@`, rotation, 350 amp / 8192 DSP levels; keep over-amplification off |
| `usb-c-analog-audio` | USB-C 模拟音频 (❌) | Not implemented upstream: analog adapter/headset detect missing; UCM has no analog path; `erhai-audio` control notes USB headset still WIP. | Same kernel/UCM; no support added. | **expected limitation** (same as Ubuntu) | Do not chase; use digital USB audio |
| `video-playback` | 桌面播放器播放视频 / Video playback (✅) | Showtime 50.0-0ubuntu1 (default player) + GStreamer 1.28.2 (`gstreamer1.0-plugins-bad`/`-good`/`-libav` etc.) + `erhai-video-defaults` env (`GST_VA_ALL_DRIVERS=1`, rank `vah264dec/vah265dec/vavp9dec:512`) + `erhai-iris-vaapi`; Showtime uses GStreamer VA (new `va` plugin). | No Showtime; GNOME Videos `totem` 43.2-3 instead; GStreamer 1.26.2 + `gstreamer1.0-vaapi` (legacy `vaapi` plugin) + plugins-bad (`libgstva.so`); env prefs ported. **Device log: `gst-inspect-1.0 vah264dec` and `vah265dec` = "No such element or plugin"**. Qemu check: `gst-inspect-1.0 va` and `vaapi` both report 0 features; `gst-inspect-1.0 libcamerasrc` works. | **generic-portable gap** (high; GStreamer VA decode path not established) + app substitute | Diagnose why `va` plugin registers 0 features on Debian (GStreamer 1.26.2, DRM/render access, plugin registration); verify `gst-inspect-1.0 va`/`vah264dec` on device; test Totem/`gst-launch-1.0 playbin`; consider building Showtime or newer GStreamer; Firefox VA-API path is independent |
| `video-codec` | 视频硬件编解码 / Iris (✅) | `erhai-iris-vaapi` 0.4.0+git.4125b11-2 (patched `v4l2_drv_video.so` + `msm_drv_video.so` symlink), libva 2.23.0, GStreamer 1.28.2, Firefox 158 + `erhai-video-defaults` prefs; kernel Iris decode-order/display-delay; H.264/HEVC/VP9 decode, H.264/HEVC encode. | Same kernel; Iris driver + symlink ported to `/usr/lib/aarch64-linux-gnu/dri/`; `libva2` 2.22.0-3; `vainfo` 2.22.0+ds1-2; `gstreamer1.0-vaapi` 1.26.2; Firefox ESR 153.5.1esr prefs at `/usr/share/firefox-esr/...`. Device log: `vainfo` opened `msm_drv_video.so` via `__vaDriverInit_1_0`, driver "Qualcomm Iris V4L2 stateful", H264/HEVC/VP9 VLD + H264/HEVC EncSlice. | **manual test** (driver/ABI present; decode untested; GStreamer side see `video-playback`) | `vainfo`, `gst-launch-1.0` (if VA elements available), Totem; Firefox `about:support`; check VA-API 1.22 loader; if GStreamer VA is broken, fix plugin/use Firefox/fix pipeline |
| `camera` | 前后摄像头 / Cameras (🟡) | Snapshot 50.0-0ubuntu1; libcamera 0.7.0-1ubuntu2+sm8750.1 (patched), `libcamera-ipa` 0.7.0-1ubuntu2+sm8750.1 (contains `ipa_soft_simple.so`, `soft_ipa_proxy`), `gstreamer1.0-libcamera` 0.7.0+sm8750.1; `erhai-focus-camera` (Gtk4/GStreamer `libcamerasrc`); IPA YAMLs `sc1300cs.yaml`/`sc820cs.yaml` in `ipa/simple/`; kernel `VIDEO_SC820CS/SC1300CS=m`, `VIDEO_QCOM_CAMSS=m`. | `gnome-snapshot` 48.0.1-1; `libcamera0.7` 0.7.1-1~bpo13+1 (no IPA shipped), `libcamera0.8`/`libcamera-ipa` 0.8.0-4~bpo13+1 (`ipa_softisp.so` only), `gstreamer1.0-libcamera` 0.8.0; Snapshot 48 binary uses `pipewiresrc` + portal Camera API (not `libcamerasrc`); `libspa-0.2-libcamera` NEEDED `libcamera.so.0.7`/`libcamera-base.so.0.7`; no `ipa_soft_simple.so`; `erhai-focus-camera`/desktop entry ported and `libcamerasrc` works on device; IPA YAMLs copied to `ipa/simple/` + `ipa/softisp/`. | **generic-portable gap** (high for default Snapshot; FocusCamera alternate) | Test Snapshot (saved picture from both cameras) and FocusCamera (`io.github.erhai.FocusCamera.desktop`); build/install libcamera 0.7.1 IPA (`ipa_soft_simple.so` + `soft_ipa_proxy`) or rebuild PipeWire's libspa-libcamera against libcamera 0.8; verify 0.8 softisp YAML; test front-camera reopen in one process |
| `flashlight` | 手电筒 / Torch (✅) | `erhai-torch@erhai.local` extension + kernel `leds-qcom-flash`/`leds-qcom-lpg`; Quick Settings slider via logind `Session.SetBrightness('leds', ...)`; systemd 259.5. | Extension ported + patched for GNOME 48 (removed GNOME-50-only `menuButtonAccessibleName`); enabled via `99_erhai-extensions.gschema.override`; systemd 257 supports `leds`; kernel modules same. | **manual test** (equivalent, statically reviewed) | Toggle + adjust torch in Quick Settings; check `journalctl --user -b -u org.gnome.Shell@wayland` for extension errors |
| `auto-rotate` | 自动旋转 / Auto-rotate (✅) | Private `iio-sensor-proxy` 3.9 (erhai-sensors) + libssc 0.4.0 + libhexagonrpc; `81-erhai-sensors.rules` assigns `ssc-accel ssc-light ssc-compass ssc-gyro` + candidate `ACCEL_MOUNT_MATRIX`; per-unit registry imported by installer (`tools/lib/install-images.sh` extracts `sensors.tar`, chroots `erhai-sensors-import-registry --force`); GNOME 50; upstream SENSORS.md admits auto-rotate only observed in initial-setup. | Same private binaries/libs/udev rules/YAMLs/registry configs ported; Debian first-boot `erhai-sensors-import-persist.service` + `/usr/local/sbin/erhai-import-sensors-from-persist` imports from Android `persist` before `erhai-sensors-rpcd` (enabled at sysinit); no registry baked in image (same as Ubuntu); GNOME 48; candidate mount matrix unmeasured. | **manual test** (equivalent design; verification pending) | Check import unit succeeded/`/var/lib/erhai/sensors/persist/registry`; `monitor-sensor`, `ssccli --sensor=accelerometer`; 4 orientations + touch alignment; keyboard-attached orientation lock; verify import ordering/race |
| `auto-brightness` | 自动亮度 / Auto brightness (✅) | SSC ambient light via private iio-sensor-proxy; GSD 50 `+piano3` with `ambient-absolute-curve.patch` + `/usr/share/gnome-settings-daemon/ambient-brightness-curve` (ColorOS 43-point `lux percent` table) + `ambient-zero.patch`; GNOME Shell 50 brightness persistence; GDM dconf `ambient-enabled=false` for greeter. | Ambient sensor path ported (same private proxy, `ssc-light`, GDM dconf `50-erhai-device-settings`); GSD 48 has **no** absolute-curve mechanism and no curve file was copied (upstream package's curve file is GSD 50 stock-panel); no GNOME Shell brightness persistence. `ambient-enabled` default true; GSD 48 uses relative algorithm. | **generic-portable gap** (medium; auto-brightness works with stock curve, not ColorOS curve/persistence) | Backport/extend GSD 48 with an absolute curve (or transform curve to 48 relative algorithm); backport shell brightness-persist; test Settings → Power → Automatic Brightness, idle dim, brightness after logout/reboot |
| `compass-gyro` | 指南针与陀螺仪 / Compass and gyro (✅) | Private iio-sensor-proxy 3.9 with erhai patches (gyro driver `drv-ssc-gyro.c`, D-Bus `HasGyroscope`/`AngularVelocity*`/`ClaimGyroscope`; libssc patches); udev labels; registry import. | Same private iio-sensor-proxy + patches + libssc copied; udev rule labels; registry import (first boot); no GNOME-specific config needed; D-Bus names identical. | **manual test** (equivalent) | `gdbus` `ClaimCompass`/`ClaimGyroscope`, `AngularVelocity*`, `monitor-sensor`; suspend/resume update |
| `proximity` | 接近 / Proximity (❌) | Not published by DSP; libssc has no SAR; `ssc-proximity` intentionally not in udev rule. | Same rule omits proximity; same libssc. | **expected limitation** (same as Ubuntu) | Do not chase |
| `cover-hall` | 合盖 / Cover + Hall switch (✅) | Kernel hall switch (`SW_LID`); `erhai-cover` inhibits touch/pen via `/sys/class/input/input*/inhibited`; logind `HandleLidSwitch=suspend`; `95-tablet-charge.conf` `HandleLidSwitchExternalPower=lock`; GNOME 50 `screenshield-lock-before-sleep`/`lock-reply-when-shown` patches; upstream caveat: wake only when suspended with lid closed. | Kernel same; `erhai-cover` + unit enabled; logind drop-ins `/etc/systemd/logind.conf.d/90-erhai-power.conf` + `/usr/lib/systemd/logind.conf.d/95-tablet-charge.conf` ported; GDM dconf; GNOME 48 lacks the Ubuntu 50 screenshield/lock-reply patches. | **manual test** (equivalent core; GNOME 48 edge cases may differ) | Lid close on battery → suspend ~1 s, open → wake + lock; touch ignored while closed; lid-closed charging; power-key-then-cover edge case |
| `power-key` | 电源键 / Power key (✅) | GSD 50 `+piano3` adds `power-button-action='lock'` (new enum value 4); g-c-c 50 `+piano2` exposes it; `90_erhai-power.gschema.override` sets `lock`; logind `HandlePowerKey=ignore`. | GSD 48 enum has only nothing/suspend/hibernate/interactive; `90_erhai-power.gschema.override` drops `power-button-action='lock'`; default = `suspend` (schema notes tablets always suspend); logind `HandlePowerKey=ignore`; g-c-c 48 no lock row. | **expected limitation** (GNOME 48; user-visible: power key suspends, not locks) | Document the Debian behavior; optionally patch GSD 48/g-c-c 48 to add `lock` (portable but not done); test short press/long press/wake |
| `volume-keys` | 音量键 / Volume keys (✅) | Kernel GPIO/PMIC PON input reports `KEY_VOLUMEUP`/`KEY_VOLUMEDOWN`; GNOME media-keys handles; no erhai package. | Same kernel/DTB; GNOME 48 `gsd-media-keys`; no erhai package. | **manual test** (equivalent) | `evtest`/`wev` + GNOME volume OSD |
| `thermal` | 调频与测温 / CPU freq + temperature (🟡) | Kernel SCMI/IIO/thermal + `tuned` 2.25.1-1ubuntu1 with `erhai-{power-saver,balanced,performance}` profiles; `tuned-ppd` replaces `power-profiles-daemon`; `50-erhai-uclamp.conf`; `CONFIG_QCOM_CPR/TSENS/LLCC`. Upstream 🟡 (sustained-load thermal/enclosure management incomplete). | Same kernel/config; `tuned`/`tuned-ppd` 2.25.1-1 + erhai profiles + `/etc/tuned/erhai-ppd.conf` + drop-in ported; `tuned`/`tuned-ppd` enabled; GNOME 48 power modes via PowerProfiles API; same upstream 🟡. | **expected limitation** (same incomplete thermal control) + **manual test** (profiles) | `tuned-adm active`, `tuned-adm verify`; test GNOME power modes on battery/AC; check SCMI/thermal sensors |
| `battery-info` | 电池信息 / Battery reporting (✅) | Kernel `BATTERY_QCOM_BATTMGR=y`; UPower 1.91.1; `80-erhai-charge-limit.rules` `CHARGE_LIMIT=75,80`; `upower` enabled. | Same kernel; UPower 1.90.9-1 (supports `CHARGE_LIMIT` per `upowerd` strings); `80-erhai-charge-limit.rules` ported; `upower.service` enabled at graphical.target. | **manual test** (equivalent) | `upower -i`, capacity/runtime, charge thresholds; check battmgr sysfs |
| `charging` | Linux 充电 / Charging (✅) | Kernel `BATTERY_QCOM_BATTMGR=y` + `CHARGER_SC8547A=y` + vendor firmware; `shared-charge` payload (`tablet-charge-{behaviour,display,idle,sample}`, `tablet-charge-events.service`, `tablet-charge-sample.timer`, `81-tablet-charge-behaviour.rules`, `org.tablet.charge-behaviour.policy`, `95_tablet-charge.gschema.override`, `tablet-charge-idle` user service); `charge-indicator@tablet-linux` extension; UPower; GNOME 50. | All shared-charge scripts/units/udev/polkit/logind/schemas ported; `charge-indicator` metadata patched `["48","49","50"]`, enabled via `99_erhai-extensions`; `erhai-torch` similarly; UPower 1.90.9; no runtime test. | **manual test** (equivalent payload; GNOME 48 extension/UPower version differences untested) | Test charge menu show, pause/resume persistence, top-bar net power/protocol, charge limit 75/80, lid-closed charging keeps awake, `tablet-charge-display`; verify toggle reflects only user setting (v1.0.2 fix in scripts) |
| `suspend-resume` | 挂起与恢复 / Suspend and resume (✅) | Kernel `s2idle` forced by shared boot cmdline `mem_sleep_default=s2idle`; CX/DDR; `erhai-cover`, logind drop-ins, `erhai-sensors-sleep`, `tablet-charge-idle`, charge sample sleep hook; Ubuntu 50 shell screenshield/lock patches; upstream SUSPEND.md. | **Same boot.img cmdline** `mem_sleep_default=s2idle` (BUILD_REPORT §2.1); same kernel; `erhai-cover`, `erhai-sensors-sleep` (sleep.target), `tablet-charge-idle`, system-sleep hook, logind drop-ins ported/enabled; GNOME 48 lacks Ubuntu 50 screenshield/lock-reply patches; `erhai-cover` + `tablet-charge-idle` are the same scripts. | **manual test** (likely equivalent; edge cases pending) | `rtcwake`/`systemctl suspend`, `suspend_stats`, `pm_wakeup_irq`, cover/power/RTC wake, charge-cable wake, Wi-Fi/keyboard/camera after resume; test power-then-close-cover (GNOME 48) |
| `rtc` | RTC / PMIC RTC (✅) | Kernel PMIC RTC; chrony 4.8 with Ubuntu NTS sources + `/etc/chrony/conf.d/90-erhai-nts-bootstrap.conf` (`nocerttimecheck 1`, `authselectmode ignore`) + `rtcsync` + `makestep 1 3`; forced reset re-sync. | Same kernel; chrony 4.6.1-3+deb13u2; base `/etc/chrony/chrony.conf` includes `rtcsync`, `sourcedir sources.d`, `confdir conf.d`; Ubuntu `sources.d/ubuntu-ntp-pools.sources`, `nts-bootstrap-*.crt`, `conf.d/ubuntu-nts.conf`, `90-erhai-nts-bootstrap.conf` all copied; `chronyd` strings contain `authselectmode` and `nocerttimecheck`. | **manual test** (equivalent config; chrony 4.6.1 vs 4.8) | `chronyc tracking/sources`, `timedatectl`, RTC write-back after sync; forced-reset/NTS test |

### 电源、时间与应用 / Power, time and applications

| id | Feature | Ubuntu 26.04 (README status + implementation) | Debian 13 evidence | Verdict | Concrete packages/files/services to port or check |
|---|---|---|---|---|---|
| `snap-apps` | Snap 应用 (🟡) | `snapd` 2.74.1+ubuntu26.04.4, `apparmor` 5.0.0~beta1, `piano-snap-graphics` 0.1+20261112.2 (`piano-mesa-2404.snap` content provider), `erhai-snap-graphics` 0.9.0, `erhai-apps` app center (`tablet-app-center-install` + snap-store snap), `erhai-firefox` removes Firefox snap; strict confinement still affected (upstream 🟡). | No `snapd`, no `apparmor`, no `piano-snap-graphics`/`erhai-snap-graphics`/`piano-mesa-2404.snap`; `gnome-software` + `gnome-software-plugin-deb` only; `erhai-apps`/app center not installed. | **ubuntu-only** (Snap not supported on Debian build) | Do not port; document Snap apps unavailable; `gnome-software` deb path remains |
| `waydroid` | Android 应用 / Waydroid (🟡) | **Not preinstalled** in Ubuntu image; docs/WAYDROID.md installs `waydroid` from `repo.waydro.id`, then extracts `waydroid-sm8750-arm64-only.tar.zst` and runs `enable-gpu.py`; kernel already has Binder, policy routing, legacy iptables. | Not installed; `waydroid-sm8750-arm64-only.tar.zst` exists at workspace root but unused (BUILD_REPORT §1); after apt nothing; kernel same (`CONFIG_ANDROID_BINDER_DEVICES="binder,hwbinder,vndbinder"`, `CONFIG_ANDROID_BINDER_IPC_RUST=y`, iptables/nft modules); no waydroid/lxc packages; no `enable-gpu.py` in rootfs. | **generic-portable gap / manual test** (optional; not preinstalled on either side) | Try Waydroid official repo on Debian 13 + arm64_only images + same `waydroid-sm8750-arm64-only.tar.zst`; test binders, Adreno rendering, networking; document Debian steps |
| `gunyahvm` | 虚拟机 / GunyahVM (✅) | `gunyahvm` 1.8.0-1, `libcasilda-1.0` 1.4.0-1+gunyahvm4, `gir1.2-casilda-1.0`, kernel `CONFIG_GUNYAH=m` + `gunyah_hypercall.ko`/`gunyah_timer.ko`; `erhai-physical-platform` hides hypervisor node from systemd VM detection; `erhai-gunyahvm-favorite` desktop entry. | No packages (`gunyahvm`, casilda absent); kernel Gunyah modules present (same kernel) and `erhai-physical-platform` ported; Ubuntu binaries cannot install: require `libc6>=2.43` (Debian 2.41), `gir1.2-gtk-4.0>=4.22.2` (4.18.6), `gir1.2-adw-1>=1.9` (1.7.6), `libwlroots-0.20`, `liblzfse1`, `libdrm-freedreno1` (all absent). | **ubuntu-only** (out of scope; needs rebuild) | Do not port now; possible future source build for Debian 13; kernel Gunyah already available |
| `hw-monitor` | 硬件监控 / Resources (✅) | `resources` 1.10.2-0ubuntu3.1+piano2 (`net.nokyan.Resources`, upstream `packaging/resources` pins a shared binary + 5 telemetry patches; requires `libadwaita-1-0>=1.8`); `erhai-apps` depends on it + APT pin. | No `resources`; Debian `gnome-system-monitor` 48.1-2 installed (CPU/memory/disk/network only; no GPU/battery/temp telemetry); pinned Ubuntu deb requires libadwaita>=1.8 (Debian 1.7.6), so it cannot be installed as-is. | **ubuntu-only** (per scope; user-visible gap) | Document `gnome-system-monitor` as partial alternative; out of scope unless rebuilding Resources/telemetry for GNOME 48 |

### Not in the upstream table but relevant to parity

| Item | Ubuntu 26.04 | Debian 13 | Verdict | Notes |
|---|---|---|---|---|
| Browser (`erhai-firefox`) | `erhai-firefox` 0.10.0 configures Mozilla APT repo + key, gives Mozilla `firefox` 158.0.1 priority, removes Firefox snap; `erhai-video-defaults` prefs at `/usr/lib/firefox-esr/...` (and `/usr/lib/firefox/...`). | `firefox-esr` 153.5.1esr-1~deb13u1 (native, no snap); prefs relocated to `/usr/share/firefox-esr/browser/defaults/preferences/erhai-video.js` (real path behind Debian symlink); `media.hevc.enabled`/`video/hevc` strings present in `libxul.so`; VA-API prefs installed. | **manual test** (no package parity, equivalent native browser) | Test `about:support` VA-API + H.264/H.265/VP9 hardware playback; `erhai-firefox` repo/snap-removal not applicable |
| `erhai-settings` / `port-author.ini` | `erhai-settings` 1.0.0 installs `/usr/share/gnome-control-center/port-author.ini`; read by patched g-c-c `+piano2` (`about-author.patch`). | No `port-author.ini`, no g-c-c patch; GNOME 48 Settings. | **ubuntu-only** | Cosmetic "About" integration only |
| `${erhai-*}` payload ownership | `/usr/sbin/erhai-*`, `/usr/libexec/erhai-*`, UCM, tuned profiles, extensions etc. are dpkg-owned by `erhai-*` packages with postinst/upgrades. | All present as raw overlay files (`build/overlay`, merged into rootfs); **not registered in dpkg**; updates are image rebuilds. | **expected limitation** | No functional loss; maintenance/upgrade risk; `verify_rootfs` checks payload. Keep overlay and rootfs in sync |
| NPU demo (`qcom-npu-*`) | `qcom-npu-runtime`, `qcom-npu-demo-model`, `erhai-npu-firmware`; `npu-demo`; `qcom-npu.conf` modules-load. | Only `/usr/share/qcom/npu-dsp/*` + `90-mainline-npu.yaml` firmware payload; no runtime/demo/model; not in hardware table. | **ubuntu-only** (out of scope) | No NPU demo; not required for tablet use |
| `erhai-switch` / A-B triplet | `erhai-switch`, `switch-common.sh`, `erhai-switch-install-ubuntu-images`, polkit action, desktop entry; A/B slot boot triplet rotation. | Skyward dual boot + `skyward-to-android`/`skyward-backup-android`/`skyward-store-extract`; `erhai-switch-to-android.desktop` points at Skyward; no A/B rotation. | **expected limitation** (different dual-boot design) | Boot/restore/switch differs by design; see BUILD_REPORT §3 |
| `erhai-archive-keyring`/update | Signed erhai APT repo; `erhai-kernel`/`erhai-kernel-image`; `erhai-kernel-retention`/`erhai-remove-generic-kernels`/`erhai-retire-legacy-debug`. | Not installed; no kernel update path via apt; overlay not dpkg-managed. | **ubuntu-only** | See `system-update`; document rebuild path |
| `erhai-display-power`, `erhai-release-notifier`, `mainline-update` | `erhai-display-power` and `erhai-release-notifier` are **empty transitional (oldlibs)** packages in v1.0.2 and are not installed in the Ubuntu rootfs; `mainline-update` not installed; old versions superseded. | Not ported (nothing to port). | **ubuntu-only/obsolete** | No action needed; do not copy old switcher/backlight/notifier |

---

## 2. Ubuntu-only / out of scope (do not port)

Rationale: these either (a) are Ubuntu 26.04 packaging/features whose binaries
require newer Ubuntu runtime libraries than Debian 13 has, (b) depend on
snapd/AppArmor, or (c) are project/branding/update infrastructure rather than
device support. They are listed here so they are not mistaken for accidental
omissions.

| Package / feature | Ubuntu 26.04 reference | Why not port / evidence | Debian consequence |
|---|---|---|---|
| `snapd`, `apparmor`, `erhai-snap-graphics`, `piano-snap-graphics`, `piano-mesa-2404.snap` | `snapd` 2.74.1+ubuntu26.04.4, `apparmor` 5.0.0~beta1, `piano-snap-graphics` 0.1+20261112.2, `erhai-snap-graphics` 0.9.0, `erhai-apps` snap-store install service | Snap stack + Ubuntu-specific graphics provider; `piano-snap-graphics` Depends `snapd`; Ubuntu-only integration; Debian build has no snapd/AppArmor | Snap apps unavailable (`snap-apps` row becomes ❌/n/a); `gnome-software` deb only |
| Ubuntu-patched GNOME 50 (`gnome-shell` +piano5, `gnome-settings-daemon` +piano3, `gnome-control-center` +piano2, `mutter` +sm8750.2, `ibus` +sm8750.1) | 18 exact pinned packages; patches: gnome-shell `brightness-persist`, `brightness-auto-first-run`, `brightness-no-edid`, `lock-reply-when-shown`, `screenshield-lock-before-sleep`, `osk-null-event-actor`, `external-touch-output`; gsd `power-button-lock`, `ambient-zero`, `ambient-absolute-curve`, `test-inhibition-order`; g-c-c `power-button-lock`, `about-author`; mutter `native-release-power-save-onscreens-in-dispose`, `ignore-cancelled-touch-grabs`; ibus `engineproxy-cancel-use-after-free` | GNOME 50 / mutter 18 ABI; Debian is GNOME 48 / mutter 16. Cannot install the Ubuntu packages; patches would need porting (individual functional consequences are tracked as gaps above: power key, brightness persistence, ambient curve, external touch mapping, OSK/IME) | GNOME 48 behavior; some user-visible differences (see §3) |
| `gunyahvm`, `libcasilda-1.0`, `gir1.2-casilda-1.0` | `gunyahvm` 1.8.0-1, `libcasilda` 1.4.0-1+gunyahvm4; kernel Gunyah | Binary deps exceed Debian 13: `libc6>=2.43` (2.41), `gir1.2-gtk-4.0>=4.22.2` (4.18.6), `gir1.2-adw-1>=1.9` (1.7.6), `libwlroots-0.20`, `liblzfse1`, `libdrm-freedreno1`; large out-of-scope VM manager; kernel Gunyah support is present if ever rebuilt | No VMs (`gunyahvm` row ❌); no `erhai-gunyahvm-favorite` |
| `qcom-npu-runtime`, `qcom-npu-demo-model`, `qcom-npu-dsp`/NPU demo | `qcom-npu-runtime`/`-demo-model` 0.1+git20261112.e1f7593-5, `npu-demo`, Qwen3-0.6B model, `/usr/lib/modules-load.d/qcom-npu.conf`, `70-qcom-npu.rules` | Demo/runtime not in hardware table; only DSP firmware + `90-mainline-npu.yaml` were copied (`build/overlay-report.md` §3.2/§4.5); requires extra modules/privs; out of scope | No `npu-demo`; firmware present for future use |
| `resources` 1.10.2-0ubuntu3.1+piano2 | Nokyan Resources + 5 telemetry patches; pinned Ubuntu binary; `erhai-apps` exact dep/APT pin | Requires `libadwaita-1-0>=1.8` (Debian 1.7.6), Ubuntu 26.04 build; telemetry patches are upstream shared recipe; not in Debian trixie; out of scope per lead | No GPU/battery/temperature monitor; `gnome-system-monitor` 48.1 provides partial CPU/mem/disk/net |
| `erhai-apps`, `erhai-device`, `erhai-firefox`, `erhai-settings`, `erhai-archive-keyring`, `erhai-kernel`, `erhai-kernel-image`, `erhai-kernel-retention`/`erhai-remove-generic-kernels`/`erhai-retire-legacy-debug`, `erhai-release-notifier`, `erhai-display-power`, `erhai-debug`, `mainline-update` | Ubuntu meta/update/app-center/boot-image packaging; `erhai-firefox` configures Mozilla APT + removes snap; `erhai-settings` supplies `port-author.ini`; `erhai-kernel-image` boots via `erhai-switch` | Ubuntu APT lifecycle / project branding / snap removal / obsolete transitionals; Debian uses Skyward + native `firefox-esr` + rootfs rebuild; no erhai repo | No erhai app center, update notifier, Mozilla repo, APT kernel; native Firefox ESR; Skyward scripts |
| `erhai-mesa` 26.2.6+erhai16, `piano-mesa` 1.6.0-2 | Ubuntu transition/meta packages pinning exact `mesa-* 26.2.6-0ubuntu0~sm8750.3` from the shared Adreno 830 build | Ubuntu-specific package versions/pins; Debian must use its own Mesa (see `gpu` gap); wrapper packages are not needed | Mesa 26.1.6 stock; GPU gap handled under `gpu` |
| `erhai-switch`, `switch-common.sh`, `erhai-switch-install-ubuntu-images`, `org.erhai.switch.policy`, old `erhai-switch-to-android.desktop` | A/B triplet switcher + store under `/var/lib/erhai/switch`; `flash-kernel` disabled via `/etc/flash-kernel/machine` | Debian design uses Skyward second-system area + `skyward-*` scripts (different partition/boot flow); keeping both would risk writing boot partitions from two mechanisms; see BUILD_REPORT §3 | Skyward dual boot + `skyward-to-android`; `erhai-switch-to-android.desktop` maps to Skyward script |
| Ubuntu desktop/session identity: `ubuntu-session`, `ubuntu-settings`, `gnome-shell-ubuntu-extensions`, `ubuntu-desktop*`, `ubuntu-minimal/standard`, `ubuntu-release-upgrader*`, `ubuntu-report`, `ubuntu-insights`, `ubuntu-pro-client`, `ubuntu-drivers-common`, `ubuntu-wallpapers*`, `/usr/share/ubuntu/gnome-shell/modes/ubuntu.json`, Ubuntu favorites | Ubuntu 26.04 desktop layer; Ubu session mode + extension set; Ubuntu-only `erhai` overrides (`[org.gnome.shell:ubuntu]`, favorite apps) | Not Debian; not device support. Debian has own GNOME 48 metapackages/favorites (`95_erhai-desktop.gschema.override` rewritten with Debian favorite IDs) | Debian desktop/session; extensions enabled via `99_erhai-extensions.gschema.override` instead of the Ubuntu session mode |
| `osk-tablet@tablet-linux` (and its `org.gnome.shell.extensions.osk*` schema) | GNOME Shell 50 tablet OSK extension (stretch, arrow keys, Ctrl latch, editing row, clipboard history, IME handoff); off by default | Patches GNOME Shell 50.1 `keyboard.js` internals; explicitly not compatible with GNOME 48 (`build/overlay-report.md` §3.7) | GNOME 48 built-in OSK only; no tablet-layout extension; see `input-method`/`pogo-keyboard` |
| `ambient-brightness-curve` + GSD 50 ambient patches | ColorOS 43-point curve applied by patched GSD 50; `ambient-zero.patch` | GSD 50 reader absent in Debian GSD 48 (no `ambient-brightness-curve` string/code); porting means patching GSD 48 (tracked as a portable gap for auto-brightness) | Stock GNOME 48 ambient algorithm; no ColorOS curve |
| `erhai-power-key@.service`, `/etc/erhai/power-key-action`, `/run/erhai/power-key-action` | Old exclusive evdev power-key service (removed in v1.0.x; `erhai-device-support` postinst retires it) | Obsolete migration only; GSD now owns the key | Not ported; no `/etc/erhai` power-key files |
| `erhai-debug` (USB debug package) / `install-tools` (`ext2simg` etc.) | Setup-boot-only debug package; host install tools | Not part of installed system; not a hardware feature | Not ported; `erhai-debug` absent by design |
| `erhai-gunyahvm-favorite`, `io.github.yzddmr6.erhai.desktop.gschema.xml` | Autostart/desktop favorite for `io.github.yzddmr6.GunyahVM.desktop` | Target app does not exist on Debian; migration only | Not ported |
| `erhai-firefox` snap-removal service + snapd drop-in + Mozilla APT repo/key | Ubuntu snap removal + Mozilla repo config; `firefox` 158.0.1 | Debian has no snap Firefox; uses native `firefox-esr`; prefs relocated | Native Firefox ESR 153.5.1esr; no Mozilla repo |

Not Ubuntu-only, but **not installed on either side by default**:
`waydroid` (optional, see table), `fcitx5` (optional user install), `im-config`
(absent in Debian; `tablet-input-method` handles the no-rc case), `resources`
(absent), `snapd` (absent), `showtime` (absent), `gnome-system-monitor`
(present Debian only).

---

## 3. Portable gaps worth fixing next (ordered by user impact)

### 3.1 GPU desktop acceleration (A830 ID + Mesa patch set) — blocker for `gpu`

- **Observed on device** (`gpudebugging.txt`, analysed in
  `release/evidence/GPU-ANALYSIS-A830.md`): `/dev/dri/card0`, `renderD128`,
  `adreno`, `adreno_gmu`, `msm_dpu`, `gpucc_eliza`/`dispcc_eliza` and firmware
  are all working; Mesa 26.1.6 reports `chip_id=0xE844050001` unsupported, GL
  falls back to `llvmpipe`/`kms_swrast`, Turnip returns
  `VK_ERROR_INCOMPATIBLE_DRIVER`, GNOME logs `libEGL warning: failed to create
  dri2 screen`. Mesa 26.1.6's tables only contain `0xffff44050000` (verified in
  both `libvulkan_freedreno.so` and `libgallium-26.1.6-1~bpo13+1.so`).
- **Fix already in the image but not applied**: `/usr/sbin/erhai-mesa-a830-fix`
  replaces the one `0xffff44050000` entry with `0xffff44050001` (backup under
  `/var/lib/erhai/mesa-a830-backup`, `--check`, `--revert`). There is **no**
  service/first-boot hook; the rootfs image still has the old ID. Device owner
  must run `sudo erhai-mesa-a830-fix; sudo reboot` (documented in
  `release/evidence/GPU-ANALYSIS-A830.md`).
- **Beyond the 8-byte fix**: Ubuntu's `erhai-mesa`/`piano-mesa` carry local
  patches that Debian stock Mesa 26.1.6 does not have:
  `piano-fixes.patch` (shared-context publication crash),
  `freedreno-thread-safe-tex-seqno.patch` (the `fd6_texture_state`/texture
  seqno race that aborted Showtime and GNOME Shell; CHANGELOG v0.5.0/v0.6.0),
  `freedreno-explicit-sync.patch`, `freedreno-syncobj-fd.patch`,
  `ir3-float-helper-order.patch`, `ir3-float-saturation.patch`,
  `ir3-relative-const-alias.patch`, `turnip-a8xx-runtime-unroll.patch`,
  `turnip-a8xx-word-reuse.patch`, `turnip-ssbo-wide-reads.patch`. Some are
  upstream in Mesa 26.2/26.3; Debian 26.1.6 predates them. Source lock:
  `packaging/mesa/shared/mesa/source.json` (Mesa 26.2.6) and
  `packaging/mesa/shared/mesa/README.md`.
- **Recommendation**: (1) run/validate `erhai-mesa-a830-fix` on device, and
  consider a systemd oneshot or first-boot hook if the manual step is
  unacceptable; (2) build/package a Mesa 26.2.6 or 26.3.x stack for trixie
  with the shared patch set (or at minimum `freedreno-thread-safe-tex-seqno`,
  `piano-fixes`, A830v1), then pin it; (3) verify GL/Vulkan, GNOME Shell,
  video playback and suspend/resume. Until then the `gpu` row is not at Ubuntu
  parity.

### 3.2 Camera: default Snapshot portal path vs missing libcamera 0.7 IPA

- Ubuntu: `libcamera0.7` 0.7.0+sm8750.1 + `libcamera-ipa` 0.7.0+sm8750.1
  (ships `ipa_soft_simple.so`, `soft_ipa_proxy`), `gstreamer1.0-libcamera`
  0.7.0+sm8750.1, Snapshot 50.0. Snapshot (both 48 and 50) uses the PipeWire
  camera portal: binary strings contain `pipewiresrc`,
  `pipewiredeviceprovider`, `org.freedesktop.portal.Camera` and
  `OpenPipeWireRemote`; no `libcamerasrc`.
- Debian: `libspa-0.2-libcamera` 1.6.9-2~bpo13+1 NEEDED `libcamera.so.0.7`
  (0.7.1) and `libcamera-base.so.0.7`; `libcamera-ipa` 0.8.0-4~bpo13+1 only
  ships `ipa_softisp.so`/`softisp_ipa_proxy`; `libcamera0.7` ships no IPA;
  no `ipa_soft_simple.so`/`soft_ipa_proxy` anywhere in the rootfs. Expected
  result: PipeWire camera portal has no IPA for libcamera 0.7.1, so Snapshot
  preview/photo may fail. `erhai-focus-camera` uses GStreamer `libcamerasrc`
  (0.8.0 + IPA 0.8.0 + YAMLs in `ipa/softisp/`) and `gst-inspect-1.0
  libcamerasrc` works on device; it is the supported fallback.
- **Recommendation**: test Snapshot and FocusCamera; either build/package a
  libcamera 0.7-series IPA (Ubuntu's 0.7.0 package ships `ipa_soft_simple.so` +
  `soft_ipa_proxy`; Debian's 0.7.1 ships neither) with matching
  `sc820cs`/`sc1300cs` YAMLs under `ipa/simple/`, or rebuild PipeWire's
  `libspa-0.2-libcamera` against libcamera 0.8 (check upstream 1.6.x support),
  or patch Snapshot to use `libcamerasrc`; verify 0.8 softisp YAML (`Adjust`
  keys are supported; YAMLs already installed in both dirs). See
  `build/overlay-report.md` §3.7 and §10.2.

### 3.3 GStreamer VA decode path / video playback

- Device log: `vainfo --display drm --device /dev/dri/renderD128` succeeds
  (libva 1.22.0, "Qualcomm Iris V4L2 stateful", H.264/HEVC/VP9 VLD, H.264/HEVC
  EncSlice), but `gst-inspect-1.0 vah264dec` and `vah265dec` say "No such
  element or plugin". `gst-inspect-1.0 libcamerasrc` (0.8.0) works, so GStreamer
  plugin scanning itself works on device.
- A qemu check of the current rootfs reproduces 0 features for both
  `gst-inspect-1.0 va` (`libgstva.so`, gstreamer1.0-plugins-bad 1.26.2) and
  `gst-inspect-1.0 vaapi` (`libgstvaapi.so`, gstreamer1.0-vaapi 1.26.2),
  i.e. `vah264dec` is not registered (note: the qemu host has no DRM node, so
  re-check on device with render access before concluding the plugin is
  fundamentally broken; the device log already showed the failure).
- Ubuntu uses GStreamer 1.28.2 + Showtime 50; Debian uses GStreamer 1.26.2 +
  Totem 43.2. `erhai-video-defaults` (`GST_VA_ALL_DRIVERS=1`,
  `GST_PLUGIN_FEATURE_RANK=vah264dec:512,vah265dec:512,vavp9dec:512`) is
  installed at `/usr/lib/environment.d/60-erhai-video.conf`, and
  `libgstva.so` contains the strings, but the element is not exposed.
- **Recommendation**: on device run `gst-inspect-1.0 va`, `gst-inspect-1.0
  vah264dec` as the desktop user (DRM/render access), `GST_DEBUG=va:6`; inspect
  why the VA decoder registration fails/0 features; if 1.26.2's `va` plugin
  cannot register `vah*` on this setup, consider GStreamer 1.28 backport/build
  or use Firefox VA-API (libva direct) as the verified path; test Totem vs
  Showtime. `gstreamer1.0-vaapi` legacy plugin is installed but also 0 features;
  don't assume Totem's hardware decode until this is resolved.

### 3.4 Auto-brightness curve and brightness persistence (GNOME 48)

- Ubuntu GSD 50 patches (`ambient-absolute-curve.patch`, `ambient-zero.patch`)
  read `/usr/share/gnome-settings-daemon/ambient-brightness-curve` (43-point
  ColorOS `lux percent` table, from `display_brightness_config_*.xml`) and
  bypass the relative algorithm; GNOME Shell 50 `brightness-persist.patch`
  (backport of upstream MR !4006 / GNOME 51) stores per-monitor slider values
  in `~/.local/share/gnome-shell/brightnesses`, with
  `brightness-auto-first-run`/`brightness-no-edid` project patches.
- Debian GSD 48 has no curve reader (`ambient-brightness-curve` not in the
  tree; not installed); overlay deliberately skipped it (`build/overlay-report.md`
  §3.7). GNOME Shell 48 has no brightness persistence patch. So:
  - Manual brightness works (kernel backlight + GNOME/logind) and auto
    brightness works with GNOME 48's relative algorithm, but not the stock
    ColorOS curve;
  - "brightness you set is kept across logout and restart" (README) is not
    provided; login screen brightness may shift on each login (the reason
    upstream added the patch).
- **Recommendation**: port `ambient-absolute-curve` (and `ambient-zero`) to
  GSD 48 or implement an equivalent per-device curve mechanism; backport
  `brightness-persist` to gnome-shell 48; test Settings → Power auto
  brightness, idle dim, logout/login, reboot. If too large, document as a
  known GNOME 48 limitation.

### 3.5 Power key: lock vs suspend (GNOME 48)

- Ubuntu GSD 50 `+piano3` adds `power-button-action='lock'` (enum value 4);
  g-c-c `+piano2` shows it; `90_erhai-power.gschema.override` sets lock;
  `HandlePowerKey=ignore`; result = lock/default action selectable.
- Debian GSD 48 `GsdPowerButtonActionType` has no `lock`; overlay intentionally
  drops the override (comment in `/usr/share/glib-2.0/schemas/90_erhai-power.gschema.override`);
  default = `suspend` ("Tablets always suspend..."). `logind` still ignores
  `HandlePowerKey`, so GSD handles it.
- **Recommendation**: document Debian behavior; if locking on power is required,
  port the `power-button-lock` patch to GSD 48 + g-c-c 48 (small, but touches
  GNOME packages; not done). Track as expected limitation until then.

### 3.6 External touchscreen mapping (`external-touch-output.patch`)

- Ubuntu gnome-shell 50 patch: if exactly one non-internal monitor is
  connected, map every USB/Bluetooth touchscreen to that monitor; otherwise
  restore Mutter's EDID/physical-size matching. Without it, a USB-C portable
  monitor's touch layer lands on the internal panel.
- Debian gnome-shell/mutter 48 has no such mapping patch. The external display
  output itself depends only on kernel/KMS/GNOME and should work (manual test).
- **Recommendation**: test DP output + touch on an external monitor; port the
  patch to gnome-shell 48 (or a small extension) if the wrong-monitor touch is
  observed.

### 3.7 Tablet OSK / input-method extras

- `osk-tablet@tablet-linux` (stretch to full width, arrow keys in text fields,
  Ctrl latch, IME key handoff, editing row, clipboard history; off by default)
  patches GNOME Shell 50.1 `keyboard.js`; not installable on GNOME 48.
  Debian uses GNOME 48's built-in OSK; the README's "OSK appears when keyboard
  detached / hides when attached" behavior and tablet layout are unverified
  on 48.
- Ubuntu's IBus 1.5.34+sm8750.1 has `engineproxy-cancel-use-after-free.patch`
  (upstream 14ec1665; fixed in ibus 1.5.35). Debian has 1.5.32, so the
  "IBus no longer crashes when moving between text fields" fix is absent;
  test this. Debian also lacks `ibus-gtk`, `ibus-m17n`, `ibus-chewing`,
  `ibus-table*` (only libpinyin); optional to install.
- Fcitx 5 optional path is present: `tablet-input-method`,
  `tablet-fcitx5.service`, `gnome-session.target.d/50-tablet-fcitx5.conf`,
  IBus drop-in, `kimpanel@kde.org` (metadata lists 48, not enabled).
  `im-config` is absent, but `tablet-input-method` handles no rc/default by
  starting Fcitx 5 when `/usr/bin/fcitx5` exists.
- **Recommendation**: test IBus field switching, Fcitx 5 takeover + kimpanel
  with `fcitx5`/`fcitx5-frontend-gtk3` installed; verify OSK detach/attach
  behavior on GNOME 48; keep `osk-tablet` out unless a GNOME 48 port is done.

### 3.8 Update/kernel lifecycle (expected limitation, but plan for it)

- Ubuntu's `erhai-*` packages, signed APT repo, `erhai-kernel` boot-image
  rotation and `erhai-switch` A/B triplet do not exist on Debian; the kernel
  modules + firmware + `erhai-*` payload are raw overlay files in the rootfs
  image and boot images are in Skyward.
- **Recommendation**: publish the Debian rebuild/update procedure (rebuild
  rootfs image + boot triplet; `skyward-*`), keep `erhai` overlay version
  recorded (`/usr/share/mainline-release/version` = 1.0.2), and never mix the
  Ubuntu erhai APT repo. If Debian packages are desired later, start with the
  userspace overlay; kernel/boot updates need a Debian-side design.

### 3.9 Sensor registry first-boot import (Debian-specific; verify)

- Ubuntu installs the per-unit registry during installation
  (`tools/lib/install-images.sh` extracts `sensors.tar` and runs
  `erhai-sensors-import-registry --force` in the image chroot).
- Debian added `erhai-sensors-import-persist.service` (in
  `/etc/systemd/system`, `WantedBy=sysinit.target`,
  `Before=erhai-sensors-rpcd.service iio-sensor-proxy.service`) +
  `/usr/local/sbin/erhai-import-sensors-from-persist`, which reads
  `/dev/disk/by-partlabel/persist` read-only, imports to
  `/var/lib/erhai/sensors/persist/registry`, and is skipped if a registry
  exists. It is enabled in `sysinit.target.wants`.
- Risk: the udev-triggered `erhai-sensors-rpcd.service` runs in a separate
  transaction; verify the import actually completes before the ADSP sensor
  domain attaches on the first boot. On-device check:
  `systemctl status erhai-sensors-import-persist.service`,
  `ls /var/lib/erhai/sensors/persist/registry`,
  `systemctl status erhai-sensors-rpcd erhai-sensors-gate iio-sensor-proxy`,
  `cat /run/erhai-sensors/accel-gate.result`, `ssccli --sensor=accelerometer`.
  Manual fallback: `sudo erhai-sensors-import-registry <persist-sensors-copy>
  [--socinfo <soc0-copy>]`, reboot. This is the same per-unit prerequisite
  documented in `docs/SENSORS.md`.

### 3.10 Waydroid (optional; installable on Debian)

- Neither image preinstalls Waydroid; Ubuntu documents `repo.waydro.id` +
  `waydroid-sm8750-arm64-only.tar.zst` + `enable-gpu.py`; Debian does not
  include it. The kernel already has `CONFIG_ANDROID_BINDER_DEVICES` and
  iptables/nft; Waydroid's `arm64_only` image requirement is a CPU property
  (no 32-bit ARM), same on Debian.
- **Recommendation**: treat as optional manual test: install from official
  repo, extract the provided tarball, run `enable-gpu.py`; test binders,
  Adreno rendering and networking. Not a blocker for tablet parity, but the
  README row is 🟡 on both sides.

### 3.11 Other verification risks (not code gaps found)

- **GNOME 48 extensions**: `erhai-torch` (JS patched) and `charge-indicator`
  (metadata patched) were reviewed against 48 APIs but not run; test
  `gnome-extensions list --enabled` and user journal.
- **Audio**: UCM 1.2.14 (Ubuntu 1.2.15.3), WirePlumber 0.5.12 (Ubuntu 0.5.13;
  speaker rule adapted to `node.name`), PipeWire 1.6.9 (Ubuntu 1.6.2).
  Runtime untested; same vendor DSP protection gap. Verify
  `alsaucm -c OnePlus-Pad-2-Pro list`, `erhai-audio-speaker status`,
  `wpctl inspect @DEFAULT_AUDIO_SINK@`, rotation.
- **Charging/UPower**: UPower 1.90.9 vs 1.91.1; `charge-indicator` extension
  untested; verify pause-charge persistence, top-bar power/protocol, power
  mode values, charge limit.
- **Kernel/DTB/firmware**: identical; no changes needed. The only configured
  kernel deltas (e.g., `CONFIG_DRM_MSM=y` vs modules) are the reference
  kernel's own; modules/firmware counts verified.
- **dpkg ownership**: overlay payload is not registered in dpkg; `apt
  full-upgrade` won't remove/update it, but `dpkg -S` won't show it either.
  Keep `build/overlay` and `build/debian-rootfs` in sync; `verify_rootfs` and
  `overlay-report.md` §9 give the current checks.
- **BlueZ 5.82 vs 5.85**: after the Python 3.13 fix, re-test address apply,
  pairing, and the BT keyboard cover (Esc + touchpad drag).
- **Regulatory DB**: Debian uses `wireless-regdb` 2026.09.03 (via
  `/etc/alternatives`) rather than Ubuntu's linux-firmware copy; world `00`
  is the desired default; verify `iw reg get`.

---

## 4. What is already at parity / hand-ported (evidence map)

**Kernel, modules, firmware, boot (unchanged / copied):**
- Same kernel `7.4.0-rc2-erhai-dev-ge87020348141-af979cf31`; same
  `boot.img`/`vendor_boot.img`; 1560 `.ko` (identical count, `diff -rq` empty
  per `build/overlay-report.md` §3.1); 4133 firmware files (all key erhai files
  present; only `regulatory.db*` handled by Debian `wireless-regdb`); same
  DTB; same cmdline (`mem_sleep_default=s2idle`, `erhai.watchdog=600`, etc.);
  hardware kernel config present (see bottom-line list and
  `build/driver-work/kernel-ubuntu.config`).
- Validated boot/QEMU/ELF/ABI details: `BUILD_REPORT.md` §6,
  `build/overlay-report.md` §5/§9, `build/rootfs-report.md` §8/§9.

**Ported userspace (overlay; 369/404 erhai payload files at same path):**
- Audio: `/usr/share/alsa/ucm2/conf.d/sm8750/OnePlus-Pad-2-Pro.conf`,
  `Qualcomm/sm8750/OnePlus-Pad-2-Pro/{HiFi,Speaker,DisplayPort}.conf`,
  `OnePlus-Pad-2-Pro-tplg.bin`, `erhai-audio-speaker`,
  `erhai-speaker-rotation` + user unit + config, PipeWire/WirePlumber confs
  (with 0.5.12 adaptation), ACF firmware.
- Sensors: `/usr/lib/erhai/sensors/{bin/hexagonrpcd,bin/ssccli,libexec/iio-sensor-proxy,lib/libssc.so.2,lib/libhexagonrpc.so.0.5}`,
  `/usr/share/erhai-sensors` (157 files: sensor configs, ODM configs,
  registry symlinks), `erhai-sensors-{rpcd,gate,sleep}.service`,
  sysusers/tmpfiles/udev rule, `erhai-sensors-import-registry`,
  `erhai-sensors-ssc-delivery`, `sleep-streams`/`ssc-sample-gate`,
  `/usr/lib/systemd/system/iio-sensor-proxy.service.d/80-erhai-ssc.conf`.
- Device support: `erhai-bt-address` (Python 3.13 bind fix), `erhai-wifi-address`,
  `erhai-cover`, `erhai-pen-connect`, `erhai-physical-platform`,
  `erhai-chassis.service`, `erhai-focus-camera`, `erhai-pen.service`,
  `tablet-charge-{behaviour,display,idle,sample}`, `tablet-input-method`,
  `tablet-fcitx5.service`, udev rules (`80-erhai-charge-limit`,
  `81-erhai-sensors`, `81-erhai-wifi-address`, `81-tablet-charge-behaviour`,
  `90-erhai-internal-storage`), `99-erhai-pogo-esc.hwdb`,
  `31-erhai-pogo-keyboard.quirks`, tuned profiles `/usr/lib/tuned/profiles/erhai-*`
  + `/etc/tuned/erhai-ppd.conf` + `tuned-ppd.service.d/50-erhai-profiles.conf`,
  zram conf, uclamp sysctl, watchdog conf, logind drop-ins, NM mac conf,
  GDM dconf, polkit charge action, GNOME extensions (torch/charge/kimpanel),
  gschema overrides, IPA YAMLs, Iris VA driver + `msm_drv_video.so` symlink,
  Firefox ESR prefs, `/usr/lib/environment.d/60-erhai-video.conf`,
  `erhai-switch-to-android.desktop` (Skyward), `/usr/share/mainline-release/version`.
- Debian adaptations already made: WirePlumber 0.5.12 `node.name` match;
  GNOME 48 extension JS/metadata; GNOME 48 schema overrides; Firefox ESR
  preference path; libcamera 0.8 IPA directory; Python 3.13 BT bind;
  `erhai-sensors-import-persist` first-boot service; `erhai-growroot`;
  Skyward scripts; `erhai-bt-diag`, `erhai-gpu-diag`, `erhai-mesa-a830-fix`
  installed in `/usr/sbin`. (`erhai-hw-diag` / `erhai-compat-report` were in
  `build/scripts` at the time of writing but not yet in the 18:42 rootfs
  image; rebuild/install pending.)

**Package-level parity:** `erhai-audio`, `erhai-sensors`,
`erhai-device-support`, `erhai-video-defaults`, `erhai-iris-vaapi`,
`erhai-firmware` (payload), `erhai-npu-firmware` (DSP firmware only) are
delivered as raw overlay instead of debs; all other erhai packages and the
Ubuntu-only families are tabulated in
`build/compat/ubuntu-debian-package-diff.txt`.

---

## 5. Evidence files consulted

- Upstream: `/tmp/onepluspad-2pro-mainline/README.md` and `README.en.md`
  (hardware table), `docs/{DAILY,SUSPEND,DISPLAY,SENSORS,WAYDROID,GRAPHICS,
  KEYBOARD-ESC}.md`, `CHANGELOG.md`, `tools/install.py`,
  `tools/lib/install-images.sh`, `tools/build-desktop-rootfs.py`,
  `packaging/desktop-packages.json`, `packaging/erhai-*/`, `packaging/shared-*`,
  `packaging/mesa/shared/mesa/`, `packaging/npu/`, `packaging/resources/`,
  `packaging/gunyahvm/source.json`, `packaging/shared-gnome/shared/ubuntu/*`.
- Debian: `BUILD_REPORT.md`, `build/rootfs-report.md`, `build/overlay-report.md`,
  `build/scripts-report.md`, `build/scripts/README.md`,
  `build/compat/matrix.json` (existing feature ids), `gpudebugging.txt`,
  `erhai-bt-diag.txt`, `release/evidence/GPU-ANALYSIS-A830.md`,
  `release/evidence/BT-DIAG.md`.
- Trees: `build/ubuntu-rootfs` and `build/debian-rootfs`
  (`dpkg-query --admindir=...`), `build/overlay`, `build/driver-work/kernel-ubuntu.config`,
  `build/ubuntu-rootfs/usr/lib/modules/...`, `build/debian-rootfs/usr/lib/modules/...`,
  `build/ubuntu-rootfs/usr/lib/firmware`, `build/debian-rootfs/usr/lib/firmware`,
  `build/ubuntu-rootfs/var/lib/dpkg/status`, `build/debian-rootfs/var/lib/dpkg/status`.
- Reproduce package queries:
  `dpkg-query --admindir=build/ubuntu-rootfs/var/lib/dpkg -W -f '${Package}\t${Version}\n'`;
  `dpkg-query --admindir=build/debian-rootfs/var/lib/dpkg -W -f '${Package}\t${Version}\n'`.

Caveat: this is a static tree/doc/log diagnostic. No builds, sudo, or device
runs were performed here; on-device confirmation is tracked in
`build/compat/matrix.json` and is required before claiming any row is ✅ on
Debian.

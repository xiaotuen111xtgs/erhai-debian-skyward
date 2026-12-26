# erhai camera + flashlight log receiver — design and draft

Target: OnePlus Pad 2 Pro (`erhai`) Debian port, `/home/deepseekharness/debianforerhai`.
User report (2026-12-25): **GNOME Camera (Snapshot) cannot detect cameras**, while the dedicated
rear-camera app works. Deliverable: diagnosis + a timed log receiver for **rear**, **front** and
**flashlight**, under `build/camera/` only (no changes to `build/scripts`, overlay, rootfs or git).

Current image is Debian 13 trixie / GNOME 48 (`gnome-shell 48.7`); the request asks for something
usable on **Debian forky / GNOME 50** as well. All version-specific statements below are from the
current build; the script autodetects tools/units/packages and does not hardcode 0.7/0.8 or GNOME 48.

---

## 1. TL;DR

1. **Snapshot and the working rear app use different camera stacks.**
   - GNOME Snapshot 48/50 is an **Aperture + PipeWire camera portal** app: `pipewiredeviceprovider` +
     `pipewiresrc`, calling `org.freedesktop.portal.Camera` (`AccessCamera`, `IsCameraPresent`,
     `OpenPipeWireRemote`). It does **not** use GStreamer `libcamerasrc`.
   - `erhai-focus-camera` (Rear Focus Camera) uses **GStreamer `libcamerasrc` 0.8** directly:
     `gstreamer1.0-libcamera` 0.8 → libcamera 0.8 → `ipa_softisp.so` + `ipa/softisp/*.yaml`, with a
     hardcoded rear camera id and a `cn3927 focus` V4L2 subdev. No portal, no PipeWire.
2. **The current rootfs has a libcamera 0.7/0.8 split on the Snapshot path.** PipeWire's
   `libspa-0.2-libcamera` links `libcamera.so.0.7` (0.7.1), but Debian ships only the 0.8 IPA
   (`ipa_softisp.so` / `softisp_ipa_proxy`). libcamera 0.7.1 expects the 0.7 "simple" IPA
   (`ipa_soft_simple.so` / `soft_ipa_proxy`); the tuning YAMLs (`ipa/simple/{sc1300cs,sc820cs}.yaml`)
   are installed, the binary IPA is not. This is the documented, untested gap from the overlay/gap
   reports (`build/overlay-report.md` §3.7, §10.2; `release/evidence/ubuntu-vs-debian-gap.md` §3.2).
3. **There is a second, equally compatible failure mode: the XDP 1.20.3 / WirePlumber start-order
   bug.** Upstream [xdg-desktop-portal#2143] and [debian-sheng#20] report the *same* Debian 13 +
   GNOME 48 + Snapshot 48.0.1 + XDP 1.20.3 + xdg-desktop-portal-gnome 48.0-2 stack: when
   `wireplumber` starts before `xdg-desktop-portal`, `IsCameraPresent` is `true` and
   `OpenPipeWireRemote` succeeds, but Snapshot's device provider enumerates **zero devices** and the
   app shows "No camera found". Restarting `wireplumber` while the portal is running fixes it.
   This matches "Snapshot cannot detect cameras while a direct libcamera app works" even if PipeWire
   *does* have camera nodes.
4. **Flashlight does not go through V4L2 or the camera stack.** It is the `erhai-torch@erhai.local`
   GNOME Shell Quick Settings extension driving the PM8550 flash LEDs `white:flash-0` /
   `white:flash-1` through logind `Session.SetBrightness('leds', …)`; the light's V4L2 flash
   subdev (`v4l2_flash_led_class`) exists but is not used by the extension.
5. **Deliverables**
   - `build/camera/erhai-camera-diag` — timed-window log receiver, `--target rear|front|flashlight|all`.
   - `build/camera/erhai-flashlight-diag` — thin wrapper for `--target flashlight`.
   - Output: `/home/erhai/erhai-camera-diag-<timestamp>/` plus `<...>.tar.gz`; send the tarball.
   - No rootfs/overlay/script changes; likely portal workarounds/fixes are recorded in §7.

---

## 2. Exact components, versions and evidence

### 2.1 Hardware / kernel side

| Piece | Evidence |
| --- | --- |
| Rear sensor `sc1300cs` (SmartSens) | DTS `rear_camera: camera@36` on `&cci0_i2c1` (`/base/soc@0/cci@ac7b000/i2c-bus@1/camera@36`), `smartsens,sc1300cs`, `csiphy4`, `orientation = <1>` (back); `build/linux-sm8750/arch/arm64/boot/dts/qcom/sm8750-erhai.dts:1406-1500`; `sc1300cs.yaml` comment says "rear" |
| Front sensor `sc820cs` | DTS `front_camera: camera@10` on `&i2c9` (`i2c@884000`, `/soc@0/geniqup@8c0000/i2c@884000/camera@10`), `smartsens,sc820cs`, `csiphy5`, `orientation = <0>` (front); `sm8750-erhai.dts:1500-1524`; `sc820cs.yaml` says "front" |
| Rear autofocus | `cn3927` lens driver on `cci0_i2c1` at `0x0c`; FocusCamera finds `/sys/class/video4linux/v4l-subdev*/name == "cn3927 focus"` |
| Flash LEDs | PM8550 SPMI flash controller `c400000.spmi:pmic@1:led-controller@ee00`; `white:flash-0` (channels 1+4), `white:flash-1` (channels 2+3); `led-max-microamp = 500000`; `sm8750-erhai.dts:1877-1898` |
| Modules in overlay | `qcom-camss.ko`, `sc1300cs.ko`, `sc820cs.ko`, `cn3927.ko`, `leds-qcom-flash.ko`, `v4l2-flash-led-class.ko`, `led-class-flash.ko` under `build/overlay/usr/lib/modules/7.4.0-rc2-erhai-dev-…/`; all loaded on the first run (`erhjaidiag_1/raw.log`: `qcom_camss`, `sc1300cs`, `sc820cs`, `cn3927`, `leds_qcom_flash`, `v4l2_flash_led_class`, `led_class_flash`) |
| Device nodes | 22 `/dev/video*`, 1 `/dev/media*` on first run (`release/evidence/first-run-report.md:68`, `erhjaidiag_1/facts.json`); V4L2 media graph, no V4L2 flash control used by Snapshot |
| Observed kernel message | `qcom-camss ad27000.isp: csiphy 4 init fail` once at boot (`erhjaidiag_1/raw.log:1838`, 2.6 s); `release/evidence/COMPAT-DIAG.md:88`. Rear FocusCamera works, so this is not obviously fatal for rear streaming; front/`csiphy5` is untested by any app in the current image |

Kernel config in `build/driver-work/kernel.config` is stale/not the built config (`VIDEO_QCOM_CAMSS is
not set` there, while the overlay modules exist and load); the script reads the live `lsmod`/`dmesg`
instead of trusting a config file.

### 2.2 Userspace packages (current rootfs)

From `build/debian-rootfs/var/lib/dpkg/status`, `build/rootfs-work/packages-installed.tsv` and
`build/rootfs-work/verify-rootfs.sh:151-166`:

| Component | Version |
| --- | --- |
| PipeWire (`pipewire`, `-bin`, `-pulse`, `-alsa`, `-audio`, `libspa-0.2-libcamera`, `gstreamer1.0-pipewire`) | 1.6.9-2~bpo13+1 |
| WirePlumber | 0.5.12-1~bpo13+1 |
| `libcamera0.7` | 0.7.1-1~bpo13+1 |
| `libcamera0.8` / `libcamera-ipa` / `libcamera-tools` / `libcamera-v4l2` / `gstreamer1.0-libcamera` | 0.8.0-4~bpo13+1 |
| GStreamer (plugins base/good/bad/libav, gtk4, tools) | 1.26.2 |
| `gnome-snapshot` | 48.0.1-1 (Aperture "Pipewire 0.9.2" built in) |
| `xdg-desktop-portal` / `xdg-desktop-portal-gnome` | 1.20.3+ds-1 / 48.0-2 |
| `gnome-shell` | 48.7-0+deb13u2 |
| `systemd` | 257.13-1~deb13u1 |
| `v4l-utils` | 1.30.1-1 |
| `python3-gi`, `python3-gst-1.0`, `gir1.2-gstreamer-1.0` | installed (used for the fallback Gst device probe) |

Tools present in the rootfs: `cam`, `v4l2-ctl`, `media-ctl`, `gst-inspect-1.0`, `gst-launch-1.0`,
`pw-dump`, `pw-cli`, `wpctl`, `gdbus`, `busctl`, `dbus-monitor`, `journalctl`, `systemctl`,
`loginctl`, `gnome-extensions`, `gsettings`, `dconf`, `runuser`, `timeout`.
**Not present:** `libcamera-hello`, `gst-device-monitor-1.0`, `pactl` (the script attempts them and
falls back to `cam`, a Python `Gst.DeviceMonitor`, and `wpctl`/`pw-dump`). `erhai` is uid 1000 and is
in `video`, `render` and `audio` groups.

### 2.3 The libcamera 0.7/0.8 split, verified on the extracted rootfs

| Fact | Where verified |
| --- | --- |
| `libspa-libcamera.so` NEEDED `libcamera.so.0.7` + `libcamera-base.so.0.7` | `readelf -d build/debian-rootfs/usr/lib/aarch64-linux-gnu/spa-0.2/libcamera/libspa-libcamera.so` |
| `libgstlibcamera.so` NEEDED `libcamera.so.0.8`, links `libcamera.so.0.8.0` | same for `…/gstreamer-1.0/libgstlibcamera.so` |
| `ipa_softisp.so` NEEDED `libcamera.so.0.8` | `…/libcamera/ipa/ipa_softisp.so` |
| IPA binaries present | `ipa_softisp.so`, `ipa_vimc.so`, `ipa_mali_c55.so`, `ipa_rkisp1.so`, `ipa_rpi_pisp.so`, `ipa_rpi_vc4.so`; proxies `softisp_ipa_proxy`, `mali-c55_ipa_proxy`, `raspberrypi_ipa_proxy`, `rkisp1_ipa_proxy`, `vimc_ipa_proxy` |
| 0.7 IPA binaries **absent** | no `ipa_soft_simple.so`, no `soft_ipa_proxy` anywhere in the rootfs; `libcamera0.7` ships only `libcamera.so.0.7` / `libcamera-base.so.0.7` |
| Tuning YAMLs present in both places | `build/overlay/usr/share/libcamera/ipa/simple/{sc1300cs,sc820cs}.yaml` and `…/softisp/{sc1300cs,sc820cs}.yaml` (all `- Adjust:`); merged tree has both (`build/driver-work/merged-rootfs/usr/share/libcamera/ipa/…`) |
| IPA selection logic in overlay | `build/overlay/install-overlay.sh:86-124`: keeps Adjust YAMLs in `ipa/softisp` + `ipa/simple` when libcamera 0.7/0.8 is present; picks Lut only for a 0.4-only rootfs |
| Upstream name change | libcamera renamed `ipa_soft_simple.so` → `ipa_softisp.so` / `IPTSoftSimple` → `IPASoftIsp` in the 0.8 series ([libcamera patch](https://lists.libcamera.org/pipermail/libcamera-devel/2026-August/061212.html)) |
| FocusCamera path works | `erhai-focus-camera` hardcodes `REAR = '/base/soc@0/cci@ac7b000/i2c-bus@1/camera@36'` and runs `libcamerasrc camera-name=… ! video/x-raw,width=1280,height=960 ! …` (`build/overlay/usr/libexec/erhai-focus-camera:19,74`); user confirms rear works |
| `cam` CLI is 0.8 | `build/debian-rootfs/usr/bin/cam` NEEDED `libcamera.so.0.8`; `cam -l` / `cam --version` = v0.8.0; validated under qemu (`cam --help`, `cam -l` prints `Available cameras:` then 0 cameras in the host sandbox) |

This is exactly why the two apps differ: **FocusCamera exercises 0.8 + IPA 0.8; Snapshot exercises
libcamera 0.7.1 via PipeWire's libcamera SPA.**

### 2.4 Why Snapshot is a portal/PipeWire app

Binary evidence in `build/debian-rootfs/usr/bin/snapshot` (gnome-snapshot 48.0.1-1):
`pipewiresrc`, `pipewiredeviceprovider`, `org.freedesktop.portal.Camera`, `AccessCamera`,
`IsCameraPresent`, `OpenPipeWireRemote`, `aperture::device_provider`, `ashpd::proxy`; **no**
`libcamerasrc` string. The packaged source confirms the flow:
`archive` from Debian's `gnome-snapshot` 48.0.1-1 (`src/widgets/camera.rs`, `aperture/src/device_provider.rs`):
1. `org.freedesktop.host.portal.Registry.Register` (error is logged, non-fatal),
2. `org.freedesktop.portal.Camera.AccessCamera`,
3. `IsCameraPresent` (logged as `org.freedesktop.portal.Camera:IsCameraPresent: …`),
4. `OpenPipeWireRemote` → PipeWire fd,
5. `Gst.DeviceProviderFactory.by_name("pipewiredeviceprovider")` → `set_fd(fd)` → start → enumerate
   `Video/Source` devices (IR cameras filtered out) → `Camera found: …, target-object: …` logs,
6. no devices → `ViewfinderState::NoCameras` → UI child `not-found` ("No camera found").

Useful debug switches: `snapshot --help` lists only `-d, --debug`; source initialises
`tracing_subscriber` with `RUST_LOG` when `-d` is absent (upstream TROUBLESHOOTING recommends
`RUST_LOG=snapshot=debug,aperture=debug`). `RUST_LOG=debug snapshot -d` gives the full portal/Aperture
trace used by the upstream bug reports.

The portal itself is implemented in **xdg-desktop-portal** (not in `xdg-desktop-portal-gnome`): the
rootfs' `/usr/libexec/xdg-desktop-portal` 1.20.3 strings contain `org.freedesktop.portal.Camera`,
`IsCameraPresent`, `OpenPipeWireRemote`, `handle-access-camera`, `handle-open-pipewire-remote`,
`Camera access disabled`; its `src/camera.c` in 1.20.3:
- tracks its own PipeWire connection (`pipewire.access.portal.is_portal=true`, `portal.monitor=Camera`)
  and counts nodes with `media.class=Video/Source` and `media.role=Camera`; `IsCameraPresent` is
  `count > 0`;
- for host/unsandboxed apps `app_id_from_app_info()` returns `""`, so `AccessCamera` auto-grants
  (permission store table `devices`, id `camera`; the first run may still store an entry);
- checks `org.freedesktop.impl.portal.Lockdown.disable-camera` (provided by `xdg-desktop-portal-gnome`
  from `org.gnome.desktop.privacy disable-camera`) and returns `org.freedesktop.portal.Error.NotAllowed`
  ("Camera access disabled") when set;
- `OpenPipeWireRemote` requires permission `yes` and returns a PipeWire fd connected as a portal client
  (`pipewire.access.portal.app_id`, `media_roles=Camera`); WirePlumber's `access-portal.lua` grants
  camera nodes to portal clients (non-sandboxed clients get all).
- `xdg-desktop-portal-gnome` is still required for the Access/Lockdown backend; `xdg-permission-store`
  provides the permission store.

### 2.5 WirePlumber / PipeWire camera discovery

- `/usr/share/pipewire/pipewire.conf:71-82`: `api.libcamera.* = libcamera/libspa-libcamera`.
- `/usr/share/wireplumber/wireplumber.conf`: loads `support.portal-permissionstore` and
  `client/access-portal.lua`; `monitor.libcamera` + `monitor.v4l2` are wanted by
  `hardware.video-capture`.
- `scripts/monitors/libcamera/enumerate-device.lua`: `SpaDevice("api.libcamera.enum.manager")`; if it
  fails to load it logs: **"PipeWire's libcamera SPA plugin is missing or broken. Some camera types
  may not be supported."** This is a key log line to look for.
- `scripts/client/access-portal.lua`: grants all camera nodes to non-sandboxed portal clients
  (`app_id == ""`); logs at info level if debugging is enabled.
- `scripts/lib/monitor-utils.lua`: arbitrates v4l2 vs libcamera camera nodes by `device.devids`
  (UVC is created first; libcamera suppresses v4l2 for the same devices; other v4l2 cameras are
  skipped if libcamera claimed the device). On erhai, the 22 qcom-camss `/dev/video*` nodes are not
  UVC, so the libcamera monitor is the one expected to expose them.

### 2.6 Flashlight / torch stack

- Extension: `build/overlay/usr/share/gnome-shell/extensions/erhai-torch@erhai.local/extension.js`
  (upstream copy in `build/mainline-src/packaging/erhai-device-support/tree/…`; Debian overlay only
  removes the GNOME-50-only `menuButtonAccessibleName` construct property; `metadata.json` already
  lists `48`–`51`). Enabled system-wide by
  `build/overlay/usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override`:
  `enabled-extensions = [ 'erhai-torch@erhai.local', 'charge-indicator@tablet-linux' ]`.
- Behaviour: finds `/sys/class/leds/white:flash-0` and `white:flash-1`; always drives **both**
  (one visible torch made of two half-power strings); reads `max_brightness` (255); caps at
  `MAX_LEVEL = 0.8`; paces writes (`PACE_MS = 90`), one LED per tick; default on ~33 %; presets
  Maximum/High/Medium/Low/Off; reads brightness back as source of truth; switches LEDs off on
  disable/panel close.
- D-Bus write path: `Gio.DBus.system.call('org.freedesktop.login1',
  '/org/freedesktop/login1/session/auto', 'org.freedesktop.login1.Session', 'SetBrightness',
  '(ssu)' ['leds', led.name, level])`.
- `systemd-logind` 257.13 implements `SetBrightness` for `backlight` and `leds`; relevant log strings
  in `build/debian-rootfs/lib/systemd/systemd-logind`: "Only owner of session may change brightness.",
  "Subsystem type %s not supported, must be one of 'backlight' or 'leds'." `erhai` must be the
  foreground session owner (screen unlocked, session active).
- `leds-qcom-flash`: LED class `brightness` is **torch mode** (`current_ma = brightness *
  max_torch_current_ma / 255`), clears flash timeout, so a normal `brightness` write keeps the torch
  on; `flash_strobe` is the momentary flash path. `flash_fault`, `flash_timeout`, `flash_brightness`,
  `max_flash_timeout` are exposed by `led-class-flash`. The extension does **not** use
  `flash_strobe` or `v4l2_flash_led_class`.
- First-run state (`erhjaidiag_1/facts.json`): `white:flash-0` and `white:flash-1`, both
  `max_brightness=255`, `brightness=0`. This only proves enumeration, not that the extension or
  logind write path works; existing `erhai-hw-diag` marks flashlight `ok` from LED names alone.
- For forky/GNOME 50: the overlay extension is API-compatible with 48 and 49/50 per its metadata, but
  the upstream GNOME-50 variant uses `menuButtonAccessibleName`; verify `gnome-extensions info` and
  the shell journal in the bundle before changing anything.

### 2.7 Why the existing diagnostics missed this

`erhai-hw-diag` (`build/scripts/erhai-hw-diag:698-737`) marks camera `ok` from `/dev/video*` count,
package names (`libcamera-ipa`, `libcamera0.7`, `gstreamer1.0-libcamera`), `gnome-snapshot` presence,
`wpctl status | grep -i camera` (empty on this stack) and a dmesg grep; it never opens Snapshot,
never queries the Camera portal, never checks PipeWire camera nodes or IPA pairing. Flashlight is
`ok` from LED names alone; it never toggles Quick Settings or checks logind/extension logs. The first
run consequently reported camera `partial`/`ok` and flashlight `ok` while the user-visible Snapshot
and torch paths were untested. `erhai-camera-diag` fills that gap without changing `erhai-hw-diag`.

---

## 3. Root-cause hypotheses for "GNOME Snapshot cannot detect cameras"

Ranked; the bundle is designed to distinguish them.

### H1 — XDP 1.20.3 Camera portal vs WirePlumber start-order bug (matches the exact stack)

- External reports: [flatpak/xdg-desktop-portal#2143] and [ianchb/debian-sheng#20] (same author, same
  Debian 13 trixie/aarch64 + GNOME 48.7 + Snapshot 48.0.1 + XDP 1.20.3+ds-1 +
  xdg-desktop-portal-gnome 48.0-2 stack; raw MIPI sensors through libcamera).
- Symptom: `IsCameraPresent` is `true`; `OpenPipeWireRemote` succeeds and returns an fd; Snapshot
  logs `Device provider started` but never `Camera found`; UI shows "No camera found". PipeWire has
  the camera nodes (`media.role=Camera`, `media.class=Video/Source`, `device.api=libcamera`), and a
  plain Gst device monitor on a normal PipeWire connection sees them. It depends on start order:
  `wireplumber` before `xdg-desktop-portal` → app gets no devices; restarting `wireplumber` while the
  portal is already running restores cameras. Mechanism not isolated upstream; still open (2026-09).
- On erhai at login, `wireplumber` starts from the user session and `xdg-desktop-portal` is D-Bus
  activated on first use (e.g. Snapshot), so the bad order is the normal case.
- How the bundle detects it: service `ActiveEnterTimestampMonotonic` for pipewire/wireplumber/
  xdg-desktop-portal; `IsCameraPresent`; `pw-dump` camera nodes; Gst device enumeration on a normal
  connection; `snapshot` debug log; `dbus-monitor` portal calls. Confirmation test (not automatic):
  `systemctl --user restart wireplumber`, reopen Snapshot; if cameras appear, H1 is confirmed (or at
  least the portal fd path is the blocker).
- Important for forky/GNOME 50: this is an XDP/WirePlumber/portal interaction, not libcamera-specific;
  check whether the newer XDP release/PRs fixed it. PRs [#2070] / #2072 are a refactor (metadata in
  WirePlumber, replacing XDP camera monitor), still open as of the issue.

### H2 — libcamera 0.7 IPA missing on the PipeWire/libcamera SPA path

- Fact: `libspa-libcamera` → libcamera 0.7.1; no `ipa_soft_simple.so`, no `soft_ipa_proxy`; only 0.8
  `ipa_softisp.so` / `softisp_ipa_proxy`; YAMLs for `simple` are installed. See §2.3.
- Effect depends on when libcamera 0.7.1 touches the IPA:
  - if it happens at camera enumeration/acquire, PipeWire may expose **no camera nodes**, so
    `IsCameraPresent=false` and Snapshot sees no cameras;
  - if enumeration works but configure fails, PipeWire nodes and `IsCameraPresent=true` may exist,
    Snapshot can enumerate cameras (`Camera found`) but streaming fails ("Could not play camera
    stream") with IPA load errors in PipeWire/WirePlumber/libcamera logs;
  - libcamera's IPA loader logs `Failed to open IPA module shared object: …` / `IPA module …` when it
    tries to load a 0.7 IPA named proxy or `ipa_soft_simple.so`. Those logs live in the PipeWire /
    WirePlumber user journal (not Snapshot's log).
- How the bundle detects it: static IPA/`ldd` report; PipeWire/WirePlumber journals and
  `pw-dump`; Snapshot log; `cam -l` + direct `cam` capture proving 0.8 works. This is the already
  documented gap (`build/overlay-report.md` §10.2), not a new discovery; the bundle establishes
  whether it is the *actual* cause on this unit or whether H1 is.
- Fix options in §7.2.

### H3 — Portal/permission/app plumbing

- `org.gnome.desktop.privacy disable-camera=true` → XDP returns NotAllowed, Snapshot shows the
  `permission-denied` page (or logs "Camera access disabled"). Default is false; check anyway.
- A persisted `no` for app `""` / `org.gnome.Snapshot` in permission store table `devices`/`camera`,
  or permission store/backend failure. Host Snapshot auto-grants via `app_id=""`; 1.20.3's
  `camera.c` uses the same `app_id_from_app_info()` logic in both `AccessCamera` and
  `OpenPipeWireRemote` (the fix from [PR #1572]), so a mismatch here would show as `NotAllowed` in
  the log.
- `xdg-desktop-portal-gnome` not running / Access backend fails; `org.freedesktop.host.portal.Registry`
  registration fails (non-fatal in Snapshot, logged).
- Missing GStreamer `pipewiredeviceprovider` or old plugin without the `fd` property:
  `gstreamer1.0-pipewire` 1.6.9 is installed and the plugin lists `pipewiredeviceprovider` +
  `pipewiresrc`; verify on the device.
- Flatpak Snapshot (if installed) changes app_id/permissions; the Debian native package is what the
  rootfs ships. The bundle records `which snapshot`, package version and Flatpak presence.
- Snapshot 48 vs 50 changes (host registry, newer ashpd/libaperture, `-d` option); the script detects
  the debug flag and captures `RUST_LOG=debug` regardless.

### H4 — Kernel / sensor / PHY, especially front

- Rear: `csiphy 4 init fail` at boot is the only camera kernel warning in the first-run log, yet
  FocusCamera rear works; do not treat it as the Snapshot root cause without evidence. Direct
  `cam -l`/`cam` capture and `media-ctl -p` will show whether csiphy4/PHY/sensor links are healthy.
- Front: no app in the current image opens the front camera (`erhai-focus-camera` hardcodes the rear
  id; Snapshot portal is broken). Upstream says both cameras work and the front camera can be reopened
  in one process (`build/mainline-src/CHANGELOG.md` v0.6.0; README camera row), but the Debian image
  has no front-specific runtime evidence. Direct `cam` capture (`cam -l`, `cam -c <front-index> -C 10
  -F …`) is the intended proof; if it fails, the bundle's `dmesg`/`media-ctl`/`cam` logs and
  `csiphy5`/`sc820cs`/`i2c@884000` topology are the evidence.
- Note `media-ctl -p` entity names are also how libcamera derives camera ids; `cam -l` prints the
  exact ids to use for `libcamerasrc camera-name=` and `cam -c`.

### H5 — Restart/reconnect edges and forky drift

- [flatpak/xdg-desktop-portal#2228]: restarting PipeWire while the portal runs can deadlock the
  portal's camera monitor for ~75 s (module-rt asks the portal for RT). If testing restarts, restart
  `wireplumber` per H1, or restart both `pipewire` and `xdg-desktop-portal`; do not leave the portal
  stale.
- On forky/GNOME 50 the package versions change (libcamera, PipeWire/WirePlumber, XDP, Snapshot 50,
  systemd). The 0.7/0.8 mismatch and the XDP 1.20.3 bug may not exist there, or may exist in a new
  form. Re-run the same bundle before applying any workaround; the script reports the actual versions
  and pairings.

---

## 4. What logs are needed, layer by layer

Send **one tarball** from the script unless asked otherwise. The table is also what the script
captures; manual equivalents are listed for targeted follow-ups.

| Layer | Rear | Front | Flashlight | Commands (manual) |
| --- | --- | --- | --- | --- |
| Kernel/media | `dmesg` camera/csiphy/cci/vfe/isp/sc1300/sc820/cn3927; modules | same, plus `csiphy5`/`sc820cs`/`i2c@884000` | `leds-qcom-flash`, `v4l2_flash_led_class`, PM8550/SPMI | `dmesg --time-format iso \| grep -iE 'camss\|csiphy\|cci\|vfe\|sc1300\|sc820\|cn3927\|camera\|isp'`; `lsmod`; `media-ctl -p`; `v4l2-ctl --list-devices` |
| Direct libcamera 0.8 | `cam -l`; FocusCamera; optional `cam -c <rear>` | `cam -l`; `cam -c <front-index> -C 10 -F /tmp/erhai-front-#.ppm`; optional GStreamer preview | n/a | `cam --version`; `cam -l`; `LIBCAMERA_LOG_LEVELS=*:DEBUG cam -c <idx> -C 10 -F …` |
| GStreamer | `gst-inspect-1.0 libcamerasrc`; FocusCamera debug log | `libcamerasrc` front preview; `gst-device-monitor`/Gst probe | n/a | `gst-launch-1.0 libcamerasrc camera-name="<id>" ! videoconvert ! gtk4paintablesink`; `GST_DEBUG=2` |
| PipeWire / WirePlumber | `pw-dump` camera nodes; `wpctl status`; pipewire/wireplumber journals; Gst device monitor on normal connection | same | n/a (not in torch path) | `pw-dump \| grep -E 'media.role\|media.class\|device.api\|libcamera'`; `journalctl --user -b -u pipewire -u wireplumber` |
| XDG portal | `IsCameraPresent`; Camera `GetAll`/introspect; PermissionStore `Lookup devices camera`; Lockdown; service start timestamps; `dbus-monitor`; xdg-desktop-portal(-gnome) journals | same, while Snapshot switches cameras | n/a | `gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.DBus.Properties.Get org.freedesktop.portal.Camera IsCameraPresent`; `journalctl --user -b -u xdg-desktop-portal -u xdg-desktop-portal-gnome -u xdg-permission-store` |
| Snapshot / Aperture | `RUST_LOG=debug snapshot --debug 2>&1 \| tee /tmp/snapshot.log`; `journalctl --user` for snapshot/gnome-shell/gjs | same, switch to front in Snapshot | n/a | see §5; look for `IsCameraPresent`, `OpenPipeWireRemote`, `Camera found`, `Device provider started`, `No camera`, `Permission … denied` |
| FocusCamera | process/args, stderr/traceback, FocusCamera journal; `cn3927 focus` | (rear-only app) | n/a | `GST_DEBUG=2 LIBCAMERA_LOG_LEVELS=*:DEBUG /usr/libexec/erhai-focus-camera`; `pgrep -af erhai-focus-camera`; `journalctl --user -b \| grep -i focus-camera` |
| Extension / logind / torch | n/a | n/a | LED sysfs `brightness`, `max_brightness`, `flash_fault`, `flash_strobe`, `flash_timeout`; `gnome-extensions info erhai-torch@erhai.local`; `gsettings`/`dconf`; shell & logind journals; `dbus-monitor --system` on `org.freedesktop.login1`; active session/lock state | see §5 |
| GNOME Shell / gjs / Snapshot journal | `journalctl --user -b --since … \| grep -iE 'snapshot\|aperture\|portal\|pipewire\|gstreamer\|gnome-shell\|gjs'` | same | `journalctl --user -b \| grep -iE 'erhai-torch\|JS ERROR\|gnome-shell\|torch'` | unit name on Debian 13: `org.gnome.Shell@wayland.service`; script auto-detects |
| Config/packages | IPA binaries + `ldd`; `dpkg` versions; GSettings; `99_erhai-extensions`; YAMLs | same | LED/extension/GSettings/logind | `dpkg-query -W`; `gsettings get org.gnome.desktop.privacy disable-camera`; `gsettings get org.gnome.shell enabled-extensions` |

### 4.1 The single most useful Snapshot evidence

Launch Snapshot from a terminal (or let the script do it with `--launch snapshot`):

```sh
RUST_LOG=debug snapshot --debug 2>&1 | tee /tmp/erhai-snapshot.log
```

Expected patterns from upstream bugs and Snapshot 48 source:

- Working portal but app sees nothing (H1):
  `DEBUG snapshot::widgets::camera: org.freedesktop.portal.Camera:IsCameraPresent: true`
  `INFO ashpd::proxy: Calling method org.freedesktop.portal.Camera:OpenPipeWireRemote`
  `DEBUG aperture::device_provider: Starting device provider with file descriptor: …`
  `DEBUG snapshot::widgets::camera: Device provider started`
  … and no `Camera found:` line.
- If cameras are found, Aperture logs `Camera found: <name>, target-object: …`; stream errors show
  "Could not play camera stream" and GStreamer `GST_DEBUG=2` warnings.
- Permission/lockdown: `Permission to use the camera portal denied: …` or an `AccessCamera` error;
  XDP debug journal logs "Camera access disabled" only at debug level, so the D-Bus error text in
  Snapshot/`dbus-monitor` matters.
- Missing plugin: `Could not start the device provider: MissingPlugin("pipewiredeviceprovider")`.

If Snapshot is opened from the GNOME overview without `RUST_LOG`, its stderr may be in the GNOME
shell journal and without debug detail; that is why the script offers `--launch snapshot` and
`--extra-log FILE`.

### 4.2 Flashlight evidence that matters

- LEDs exist and the extension is enabled/loaded:
  `ls -l /sys/class/leds/white:flash-*`; `gnome-extensions list --enabled`;
  `gnome-extensions info erhai-torch@erhai.local`; `gsettings get org.gnome.shell enabled-extensions`;
  shell journal for extension errors/JS exceptions.
- Toggle writes reach the kernel: `dbus-monitor --system "destination='org.freedesktop.login1'"`
  should show `SetBrightness` calls with `('leds', 'white:flash-0', level)` and `white:flash-1`;
  `/sys/class/leds/white:flash-{0,1}/brightness` should follow; `flash_fault` should be empty;
  `journalctl -b -u systemd-logind` must not contain "Only owner of session may change brightness."
  or "Subsystem type … not supported".
- If the slider is absent: extension disabled/not loaded (for GNOME 50 check metadata/API, or user
  override `disabled-extensions`/`disable-user-extensions`); if the slider moves but brightness stays
  0: logind/session ownership, or the extension's pump/JS error; if brightness changes but no light
  or flicker: driver current/pacing/hardware, not the portal.

---

## 5. Reproduction steps (also printed by the script)

Run from a terminal **in the tablet's GNOME desktop session** (the script uses `sudo`/runuser to reach
the user session and needs its Wayland/PipeWire session). Close any open Snapshot/FocusCamera first;
keep the screen unlocked. `erhai` is in the `video` group, so non-root runs can read devices, but
root is needed for `dmesg`/system journal.

### Rear (`--target rear`)

1. Open **Snapshot** (Camera / 相机). Note whether it shows "No camera found" or lists cameras; if
   cameras are listed, select the rear/back camera, let the preview run, take a photo. Close it.
2. Open **Rear Focus Camera** (后摄对焦相机, `io.github.erhai.FocusCamera`); confirm rear preview,
   tap-to-focus, take a photo. This is the known-good direct libcamera 0.8 path.
3. Optional: `cam -l` (should list both `Internal back camera` and `Internal front camera`) and
   `cam -c <rear-index> -C 5 -F /tmp/erhai-rear-#.ppm`.
4. Baseline workaround test (after capturing): with Snapshot closed, open it once so the portal
   activates; run `systemctl --user restart wireplumber`; reopen Snapshot and note whether cameras
   appear. Record this in the report; do not make it permanent yet.

### Front (`--target front`)

1. Open Snapshot; if cameras are listed, switch to the front/front-facing camera and try preview/photo;
   note if only the rear is listed. Close Snapshot.
2. Direct libcamera 0.8 front test (the path FocusCamera uses, but for the front sensor):
   ```sh
   cam -l
   cam -c <front-index> -C 10 -F /tmp/erhai-front-#.ppm
   ```
   (`--launch front` runs this headlessly for you; the script fills in the detected index.)
   Optional GUI preview:
   ```sh
   gst-launch-1.0 libcamerasrc camera-name="<front-id-from-cam-l>" ! videoconvert ! gtk4paintablesink
   ```
   Close the preview window when done.
3. Note whether frames are written/displayed, errors, and whether the front camera can be reopened a
   second time in the same process (upstream expects it to work).

### Flashlight (`--target flashlight`)

1. Open Quick Settings (top-right / 右上角) and find the **Torch** slider (手电筒; erhai Torch
   extension). Switch on; both LEDs should light as one torch; wait a few seconds.
2. Adjust brightness/presets (Medium, High, Maximum) and pause at each; then switch off; switch on
   and off again. Note any flicker, wrong level, no light, or notification/toast errors.
3. Do not lock the screen during the window (logind must see `erhai` as the session owner).

### All (`--target all`, default)

Phases run in order **rear → front → flashlight**, with prompts between; each has its own timed
window. `--launch` is applied where relevant (`snapshot` on rear/front; `focus` on rear; `front` on
front; never on flashlight).

---

## 6. Draft log receiver

### 6.1 `erhai-camera-diag`

```sh
sudo sh /home/erhai/erhai-camera-diag --target all
# or, once installed under /usr/local/sbin or /usr/sbin:
sudo erhai-camera-diag --target rear
sudo erhai-camera-diag --target front --launch snapshot
sudo erhai-camera-diag --target flashlight
sudo erhai-camera-diag --target rear --duration 90 --launch snapshot
```

Options:

| Option | Meaning |
| --- | --- |
| `--target rear\|front\|flashlight\|all` | Target phases (default `all`; 3 phases for `all`) |
| `--duration SECONDS` | Timed window per phase (default 60, min 1) |
| `--output DIR` | Bundle directory (default `$HOME/erhai-camera-diag-<YYYYmmdd-HHMMSS>`, i.e. `/home/erhai/...` for erhai) |
| `--user USER` | Desktop user whose session/PipeWire/portal is captured (auto-detected; prefers `erhai` / active `gnome-shell` user) |
| `--launch none\|snapshot\|focus\|front` | Optionally launch the test app at each relevant window start (default `none`). `snapshot`: GNOME Snapshot with debug logging; `focus`: FocusCamera (rear); `front`: headless `cam` capture of the front sensor. Launched apps are terminated at window end |
| `--extra-log FILE` | Copy a log captured separately (e.g. manual Snapshot terminal log) into the bundle; repeatable; may be created during the run (waited for briefly at the end) |
| `--no-wait` | Do not wait for Enter before a phase; just use `--lead` |
| `--lead SECONDS` | Countdown for non-interactive runs (default 3) |
| `--allow-nonroot` | Run without root; kernel/system-journal probes are limited and noted in the summary |
| `--help`, `--version` | Help / version |

Behaviour:

- Interactive runs print the steps for the current phase, wait for **Enter** (so you can get to the
  tablet), then record `START`, launch the optional app, and capture for `--duration` seconds while
  showing progress. The window ends on time; Ctrl-C still finalises a partial bundle.
- Root mode runs user-session probes as the desktop user (`runuser -u`, with `HOME`,
  `XDG_RUNTIME_DIR`, `DBUS_SESSION_BUS_ADDRESS`, `WAYLAND_DISPLAY`/`DISPLAY`, `XDG_SESSION_TYPE`);
  the bundle is chowned to that user so frames/logs can be written and inspected.
- **Read-only**: no sysfs writes, no service restarts, no config changes. It only reads devices,
  sysfs, D-Bus properties/permission store, journals and launches the requested app for the window.
  `gdbus`/`busctl`/`gnome-extensions` queries may D-Bus-activate the portal/permission store/extension
  service (harmless). It does not touch `/dev/kmsg`, the rootfs or git.
- Version-agnostic: discovers `cam`/`libcamera-hello`, dynamic user unit names (`pipewire`,
  `wireplumber`, `xdg-desktop-portal*`, `org.gnome.Shell@wayland` or `gnome-shell`), GStreamer plugin
  features, LED names, desktop user, and optional tools (`gst-device-monitor-1.0`, `pactl`,
  `libcamera-hello`, `dconf`). The fallback Gst device probe uses `python3-gi`/`python3-gst-1.0`
  (installed on the current image; validated under qemu) and is copied into the bundle.

Output bundle (example):

```
/home/erhai/erhai-camera-diag-20261225-153000/
  README.txt                  # what was captured, what to send, steps used, file map
  meta.txt                    # date, kernel, OS, model, target, duration, user, env
  facts.txt                   # machine-readable key=value facts used by summary
  summary.txt                 # key facts + rule-based observations + selected log excerpts
  commands.log                # every command run (as root or user) with timestamp
  tools/erhai-camera-diag     # copy of this script; tools/gst-device-monitor.py
  preflight/
    identity.txt, packages.txt, user-session.txt, dmesg-full.txt, kernel-boot.txt
    camera/
      devices.txt             # ls -l /dev/video* /dev/media* /dev/v4l-subdev*; sysfs names/drivers
      v4l2-devices.txt        # v4l2-ctl --list-devices
      media-topology.txt      # media-ctl -p (all /dev/media*), versions
      cam-list.txt            # cam --version; cam -l (or libcamera-hello fallback)
      libcamera-stack.txt     # libs/IPA files/ldd/NEEDED/YAMLs; 0.7 vs 0.8 pairing
      kernel-modules.txt      # lsmod/modinfo/dmesg/journal camera lines; csiphy failures
      gst-inspect-*.txt       # libcamerasrc, pipewire, pipewiresrc, gtk4paintablesink
      gst-device-monitor.txt  # gst-device-monitor-1.0 or Python Gst.DeviceMonitor probe
      pw-dump.json            # raw as user; pw-camera-nodes.txt (filtered camera nodes)
      pipewire-units.txt      # wpctl status, pw versions, user unit status, processes
    portal/
      IsCameraPresent-before.txt  # gdbus Camera property
      dbus-camera-getall.txt, dbus-introspect.txt, permission-store-lookup.txt,
      lockdown-disable-camera.txt, portal-units.txt, service-start-order-before.txt
    gnome/
      units.txt, shell-journal-boot.txt, extensions.txt, extension-metadata.json,
      gsettings.txt, dconf-shell.txt, dconf-privacy.txt, snapshot-settings.txt
    flashlight/
      leds.txt                # all flash/torch LEDs + readable sysfs attributes (no writes)
      v4l2-flash.txt          # flash subdev names / controls if exposed
      logind.txt              # sessions/users, logind boot journal
      extension.txt, enabled-extensions.txt, shell-gsettings.txt
  window/
    rear/   front/   flashlight/     # only targets run
      window.txt              # start/end, duration, launch mode, aborted flag
      journal-system.txt / journal-system-filtered.txt
      journal-user.txt / journal-user-filtered.txt
      journal-kernel.txt / journal-kernel-filtered.txt
      journal-units/*.txt     # per-user-unit boot+window for pipewire/wireplumber/portal/shell
      journal-logind.txt      # logind slice (flashlight/all)
      dmesg-after.txt         # full dmesg with ISO timestamps
      pw-dump-after.json, pipewire-camera-nodes-after.txt, portal-after.txt (IsCameraPresent etc.)
      service-start-order-after.txt
      dbus-monitor.log        # session portal calls (camera phases) or system login1 calls (torch)
      app-snapshot.log / app-focus-camera.log / app-front-cam.log  # if launched
      front-capture-#.ppm     # direct front frames, if --launch front
      extension-after.txt, logind-brightness-boot.txt, shell-errors-after.txt (flashlight/all)
      # LED before/after brightness + flash_fault values are in facts.txt/summary.txt
  extra/                      # --extra-log files, if any
```

Tarball: `/home/erhai/erhai-camera-diag-<timestamp>.tar.gz` (or `<output>.tar.gz`). Send that file
plus a short note (what you did, whether Snapshot showed "No camera found" vs "permission denied",
whether FocusCamera rear worked, whether `cam` front wrote frames, whether the torch lit).

The script was tested on the host with `--allow-nonroot` and no erhai hardware: `dash -n`/`bash -n`
syntax, `--help`, `--target rear`, `--target flashlight`, the `erhai-flashlight-diag` wrapper and
`--target all` at `--duration 1 --no-wait`, with tool-absence-safe fallbacks, bundle + tar creation
and summary generation. It was not run as root or on the tablet; no device or rootfs changes were
made.

### 6.2 `erhai-flashlight-diag`

Thin wrapper: `exec erhai-camera-diag --target flashlight "$@"`; discovers the main script next to
itself or under `/usr/local/sbin`/`/usr/sbin`. Source is syntax-checked alongside the main script.
All flashlight collection lives in the main script (`--target flashlight`), so there is one output
format and one timed-window engine.

### 6.3 Installation / transfer

Nothing was installed into the rootfs or `build/scripts/` in this task. To use on the tablet, copy
the two scripts (for example into `/home/erhai/`) and run with `sudo sh`:

```sh
scp build/camera/erhai-camera-diag build/camera/erhai-flashlight-diag erhai@<tablet>:/home/erhai/
ssh erhai@<tablet> 'sudo sh /home/erhai/erhai-camera-diag --target all'
```

If later packaged, `/usr/local/sbin/` (0755, root:root) or `/usr/sbin/` matches the existing
`erhai-*-diag` convention. The wrapper sets no policy; integrate only after the first bundle is
reviewed.

---

## 7. Likely fixes / next steps for GNOME Snapshot portal (recorded, not applied)

Do not patch the rootfs in this task. Once the bundle confirms which hypothesis holds:

### 7.1 If H1 (XDP 1.20.3 / WirePlumber ordering) is confirmed

Symptom in the bundle: `cam -l` sees both cameras; `pw-dump` has `media.role=Camera` nodes;
`IsCameraPresent=true`; Snapshot debug log reaches `OpenPipeWireRemote` and `Device provider started`
but has no `Camera found`; restarting `wireplumber` while the portal runs makes Snapshot list
cameras.

- Short-term user workaround (manual): open Snapshot once (D-Bus activates the portal), then
  `systemctl --user restart wireplumber`; reopen Snapshot. This was the only reliable workaround in
  both upstream reports.
- Per-login workaround candidate: a user unit that waits until `org.freedesktop.portal.Desktop`
  appears on the session bus and then restarts `wireplumber` (same shape as the reporter's unit in
  [debian-sheng#20]). Sketch (review before shipping; it resets camera enumeration and audio routing):
  ```ini
  # ~/.config/systemd/user/erhai-camera-portal-fix.service
  [Unit]
  Description=Reload WirePlumber after the XDG desktop portal is ready
  After=graphical-session.target
  [Service]
  Type=oneshot
  ExecStart=/bin/sh -c 'i=0; while [ $i -lt 30 ]; do busctl --user status org.freedesktop.portal.Desktop >/dev/null 2>&1 && break; i=$((i+1)); sleep 1; done; systemctl --user restart wireplumber'
  [Install]
  WantedBy=graphical-session.target
  ```
  Caveats: the portal is D-Bus activated, so this service itself may be what activates the portal
  early. Ordering `wireplumber` after `xdg-desktop-portal.service` directly was tried upstream and
  fails (portal pulled in before the graphical session; GNOME backend activation times out). The
  workaround also costs a camera re-enumeration and audio re-route each login; do not ship without
  confirming on erhai.
- Alternative workaround: a tiny launcher for Snapshot that restarts `wireplumber` if the portal is
  already active, then starts Snapshot (less invasive than a login-time service). E.g.:
  ```sh
  #!/bin/sh
  busctl --user status org.freedesktop.portal.Desktop >/dev/null 2>&1 && \
      systemctl --user restart wireplumber
  exec snapshot "$@"
  ```
  Then open Snapshot through that launcher; check whether `IsCameraPresent`/portal fd works without
  a restart on newer XDP.
- If a PipeWire restart is used instead, also restart `xdg-desktop-portal` or wait: see
  [flatpak/xdg-desktop-portal#2228] (portal camera reconnect deadlock).
- Long-term: track upstream PRs [#2070]/#2072 and XDP/WirePlumber releases; the fix belongs in
  distro packages, not in erhai overlay code. On forky/GNOME 50, first verify whether the bug still
  reproduces (versions change; the new XDP camera metadata design may alter it).

### 7.2 If H2 (libcamera 0.7 IPA missing) is confirmed

Options, in rough order of effort/risk:

1. **Install a matching 0.7.x IPA and proxy** (`ipa_soft_simple.so`, `soft_ipa_proxy`) built for
   libcamera 0.7.1, plus the existing `ipa/simple/{sc1300cs,sc820cs}.yaml` (already installed).
   Ubuntu's 0.7.0 erhai package ships these plus `libcamera` patches; ABI/API must match Debian's
   0.7.1, so ideally build libcamera 0.7.1's IPA for 0.7.1 rather than copying Ubuntu's 0.7.0
   binaries. The YAMLs already use `Adjust`, which 0.7.1 supports (0.4 does not; Lut variant exists
   only for 0.4).
2. **Make PipeWire use the 0.8 library it is paired with**: rebuild/upgrade
   `libspa-0.2-libcamera` against libcamera 0.8 (or whatever libcamera forky ships) so it loads
   `ipa_softisp.so` + `softisp_ipa_proxy` and `ipa/softisp` YAMLs. Check upstream PipeWire 1.6/1.7
   libcamera SPA compatibility and Debian forky packaging first; rebuilding one package is likely
   cleaner than shipping a mismatched IPA. This also aligns Snapshot's path with the tested
   FocusCamera/GStreamer 0.8 path.
3. **Forky/GNOME 50 target**: check whether Debian forky's PipeWire/WirePlumber and libcamera
   packages are already paired (e.g. libcamera 0.9/0.10 + matching libcamera-ipa + SPA built against
   it). If so, H2 may disappear; re-verify the YAML location/name (`ipa/softisp/<sensor>.yaml`) and
   algorithms (`Adjust`/`BlackLevel`) for the newer libcamera, and re-run the camera diag. Do not
   assume the trixie 0.7/0.8 split still applies.
4. **Fallback app path**: keep `erhai-focus-camera` (direct `libcamerasrc` 0.8 + IPA 0.8) and direct
   `cam`/GStreamer pipelines as the supported camera path until the portal stack is fixed. Do not
   patch Snapshot to use `libcamerasrc`; it is a portal/PipeWire app and that would diverge from
   upstream (and from Snapshot 50).
5. If the bundle shows `IsCameraPresent=false` but PipeWire nodes *do* exist, or no IPA errors and no
   nodes, investigate the `libspa-libcamera`/WirePlumber monitor load path independently (e.g.
   `monitor.libcamera` disabled, `hardware.video-capture` profile, PipeWire logs).

### 7.3 Front camera / kernel follow-up

- If direct `cam` front capture works, front hardware/libcamera 0.8 are healthy; the remaining front
  problem is only the Snapshot portal path (H1/H2/H3).
- If direct front fails: use the bundle's `media-ctl -p`, `cam` log, `dmesg` (`csiphy5`, `sc820cs`,
  `i2c@884000`, `vfe`), and Try `cam -l`/`cam -c` twice in one process (upstream claims repeated
  open works). `csiphy 4 init fail` concerns the rear PHY; do not conflate the two; if rear direct
  also fails on a boot, correlate with `dmesg`/`media-ctl` rather than assuming.
- Kernel is 7.4.0-rc2-erhai-dev; upstream v0.5/v0.6 fixed sensor Bayer order, 24 MHz clocks, 2×2
  binned modes, flip/rotation and frame-start metadata (`build/mainline-src/CHANGELOG.md:117-123`).
  Any persistent front-only failure would be a new kernel/media finding, not the Debian userspace
  gap.

### 7.4 Flashlight follow-up

- If the extension shows errors or is not enabled on GNOME 50, align the overlay extension with the
  upstream GNOME-50 version / metadata (the Debian 48 patch removed `menuButtonAccessibleName`; the
  overlay is supposed to remain compatible with 48–50).
- If logind rejects `SetBrightness`: check the active session (`loginctl show-session`), screen lock
  state, and whether `erhai` is the owner; logind only allows the owner session for `leds`.
- If brightness follows writes but the light is wrong: extension already paces writes (90 ms, one LED
  per tick, capped at 80 % of max, both LEDs driven); remaining causes are flash-controller
  current/pacing/hardware (check `flash_fault`), not userspace. Do not write sysfs from the diag
  script; collect read-only state first.
- For `forky/GNOME 50`, re-run `--target flashlight`; the script finds LEDs by name/role and does not
  assume GNOME 48 unit names.

---

## 8. Open questions / what this task did not do

- **No device access, no rootfs changes, no root.** The script was exercised on the host with
  `--allow-nonroot` and syntax-checked; it was not run against erhai hardware. The bundle's summary
  therefore distinguishes observed facts from heuristic hints.
- **Current image vs target**: current build is Debian 13/GNOME 48; the request mentions forky/GNOME
  50. Version-specific claims above are from the current rootfs; the script is version-agnostic and
  its summary prints actual versions/pairings so it can be used unchanged on forky.
- **`/tmp/onepluspad-2pro-mainline` was not present**; upstream design was read from
  `build/mainline-src` (`packaging/erhai-device-support`, docs, CHANGELOG, README) and from the
  overlay/rootfs evidence. `build/debian-rootfs` is the pre-overlay package tree; the merged tree is
  under `build/driver-work/merged-rootfs` and the image under `release/`.
- **Exact front camera id** is expected to be
  `/base/soc@0/geniqup@8c0000/i2c@884000/camera@10` (from DTS path and the rear-id pattern), but
  the script always derives it from `cam -l`; verify in the bundle.
- The existing `erhai-hw-diag`/`erhai-compat-report` were not modified. If useful later, the camera
  probe there can call or reuse the static checks from `erhai-camera-diag`, but that is outside this
  task's write scope (`build/camera/` only).
- External issue links are used as context, not as instructions; re-check their status when
  reviewing the bundle.

---

## 9. References

Repository:

- `build/overlay/usr/libexec/erhai-focus-camera`; `build/overlay/usr/share/applications/io.github.erhai.FocusCamera.desktop`
- `build/overlay/usr/share/gnome-shell/extensions/erhai-torch@erhai.local/extension.js`; `…/metadata.json`
- `build/overlay/usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override`
- `build/overlay/usr/share/libcamera/ipa/{simple,softisp}/{sc1300cs,sc820cs}.yaml`; `build/overlay/install-overlay.sh:86-124`
- `build/rootfs-work/packages.list`, `packages-installed.tsv`; `build/rootfs-work/verify-rootfs.sh:151-166`
- `build/overlay-report.md` §3.7, §10.2; `release/evidence/ubuntu-vs-debian-gap.md` §3.2
- `release/evidence/first-run-report.md` camera/flashlight rows; `release/evidence/FIRST-RUN-ANALYSIS.md`; `release/evidence/COMPAT-DIAG.md`
- `erhjaidiag_1/facts.json`, `erhjaidiag_1/raw.log`; `build/scripts/erhai-hw-diag:698-737`
- `build/linux-sm8750/arch/arm64/boot/dts/qcom/sm8750-erhai.dts:1400-1524,1877-1898`
- `build/mainline-src/CHANGELOG.md` v0.5/v0.6 camera notes; `build/mainline-src/docs/STATUS.md`; `build/mainline-src/README.en.md` camera/torch rows
- `build/debian-rootfs/var/lib/dpkg/status`; `build/debian-rootfs/usr/bin/snapshot`; `build/debian-rootfs/usr/libexec/xdg-desktop-portal`; `build/debian-rootfs/usr/lib/aarch64-linux-gnu/{spa-0.2/libcamera/libspa-libcamera.so,gstreamer-1.0/libgstlibcamera.so,libcamera/ipa/ipa_softisp.so}`; `build/debian-rootfs/usr/lib/systemd/systemd-logind`
- `build/debian-rootfs/usr/share/pipewire/pipewire.conf`; `build/debian-rootfs/usr/share/wireplumber/wireplumber.conf`, `scripts/{monitors/libcamera,client/access-portal.lua,lib/monitor-utils.lua}`

External:

- [flatpak/xdg-desktop-portal#2143 — Camera portal: OpenPipeWireRemote returns a connection with no devices when wireplumber started before the portal](https://github.com/flatpak/xdg-desktop-portal/issues/2143)
- [ianchb/debian-sheng#20 — Camera portal intermittently yields no devices unless wireplumber is reloaded after the portal starts](https://github.com/ianchb/debian-sheng/issues/20)
- [flatpak/xdg-desktop-portal#2228 — Camera monitor reconnect deadlocks the portal after a PipeWire restart](https://github.com/flatpak/xdg-desktop-portal/issues/2228)
- [flatpak/xdg-desktop-portal#2070 — Create metadata in WirePlumber module and replace camera monitor](https://github.com/flatpak/xdg-desktop-portal/pull/2070) (open refactor)
- [flatpak/xdg-desktop-portal#1572 — camera: fix permission check in OpenPipeWireRemote](https://github.com/flatpak/xdg-desktop-portal/pull/1572) (merged before 1.20.3)
- [GNOME Snapshot TROUBLESHOOTING.md / source](https://gitlab.gnome.org/GNOME/snapshot) (also in Debian source `gnome-snapshot` 48.0.1-1: `TROUBLESHOOTING.md`, `src/application.rs`, `src/widgets/camera.rs`, `aperture/src/device_provider.rs`)
- [libcamera patch: rename soft_simple → softisp](https://lists.libcamera.org/pipermail/libcamera-devel/2026-August/061212.html)
- [GStreamer gtk4paintablesink documentation](https://gstreamer.freedesktop.org/documentation/gtk4/)

## 11. 1.1.2 field report and diagnostics (2026-12-25)

Field report: complete camera log was not obtained; **front camera shows
occasional flicker**; **rear camera cannot focus**. No camera bundle was
received with the media/Skyward log, so these are diagnostic changes and
checks, not claimed hardware fixes.

* Receiver: default output now follows the invoking desktop user's home
  (`lai92` as well as `erhai`); 1.1.1 preferred `/home/erhai` when it existed,
  which can put the bundle in the wrong account's home. Adds `--quick`
  (15 s/phase, 1 s lead) and `--test-focus` (CN3927 VCM get/set 0..1023 and
  restore); preflight dumps sc1300cs/sc820cs/cn3927 subdev controls.
* `erhai-focus-camera`: logs tap, VCM move, Tenengrad scores, coarse best,
  low-detail revert, chosen focus and errors to stderr (`app-focus-camera.log`
  in the bundle); waits 2 frames (~70 ms) after each VCM move instead of 1.
  GNOME Snapshot's simple IPA has no autofocus; only FocusCamera sweeps the
  CN3927 VCM in software.
* Front flicker: receiver now captures sc820cs controls (exposure/gain/vblank/
  flip; no 50 Hz anti-flicker control in this driver/simple IPA), csiphy5 and
  sc820cs dmesg/journal, cam capture log, IPA pairing, PipeWire/portal state.
  No speculative sensor/register change is made without the bundle.

# erhai Debian 13 driver / device-support overlay report

Task: port the erhai (OnePlus Pad 2 Pro, SM8750) driver userspace stack from the
Ubuntu 26.04 port rootfs (`build/ubuntu-rootfs`) and the
`yzddmr6/onepluspad-2pro-mainline` packaging trees (`build/mainline-src`) onto a
Debian 13 (trixie, arm64) rootfs, keeping the provided Ubuntu kernel exactly as
shipped.

- **Overlay tree:** `build/overlay` (installed payload, 871 MiB on disk)
- **Installer:** `build/overlay/install-overlay.sh`
- **Work/evidence:** `build/driver-work/` (kernel config, manifests, per-file lists, diffs, libcamera 0.4 variant)
- **Full payload file manifest:** `build/driver-work/overlay-payload-files.txt` (307 non-firmware/module entries: 291 files + 16 symlinks, ~10 MiB)
- **Scope:** only `build/overlay`, `build/overlay-report.md`, `build/driver-work` were written. `build/ubuntu-rootfs`, `build/debian-rootfs`, `build/los-images`, `build/mainline-src` and the project originals were not modified.

Status: **materialized, applied to `build/debian-rootfs` (lead) and verified on the
merged tree; on-device hardware tests remain for the device owner.** Merged-tree
read-only verification: **0 failures, 0 warnings, 10 checks** (§9.3). See §9 for the
evidence and §10 for gaps and on-device tests.

---

## 1. Summary

| Area | Included | Source | Result |
|---|---|---|---|
| Kernel modules | `/usr/lib/modules/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31` | Ubuntu `erhai-kernel-image` 1.0.2+ge87020348141.bda09f701 | 1560 `.ko`, verbatim, all manifest hashes match |
| Firmware | `/usr/lib/firmware` (full tree minus base-managed `regulatory.db*`) | Ubuntu `erhai-firmware` + Ubuntu `linux-firmware` | 4129 files + 2527 symlinks, 763 MiB, verbatim except 2 excluded regdb files |
| Sensors | `/usr/lib/erhai/sensors`, `/usr/share/erhai-sensors`, units/sysusers/tmpfiles/udev | `erhai-sensors` 0.7.2+bd5b549e8 | ported verbatim (plus comment updates); per-unit registry import required on device |
| Audio | UCM2, topology, speaker policy, rotation, PipeWire/WirePlumber conf | `erhai-audio` 0.11.0+b41f15817 | ported; WirePlumber 0.5.12 rule adapted |
| Device support | BT/WiFi identity, cover, pen, chassis, physical-platform, charge, tuned, udev, NM, logind, sysctl, hwdb, libinput, GDM dconf, camera IPA, NPU firmware | `erhai-device-support` 1.0.2+bbd39b07a, `erhai-settings`, `erhai-npu-firmware` | ported; Ubuntu-only bits dropped or adapted |
| Video defaults | GStreamer env + Firefox ESR VA-API prefs + Iris VA driver | `erhai-video-defaults` 0.4.0, `erhai-iris-vaapi` 0.4.0+git.4125b11-2 | ported; Iris driver kept (loads under libva 2.22 via `__vaDriverInit_1_0`) |
| GNOME extensions | `erhai-torch`, `charge-indicator`, `kimpanel` | `erhai-device-support` | 48-compatible: 1 JS patch, 1 metadata patch, 1 enabled-extension override; `osk-tablet` skipped |
| GSchema | power/desktop/charge overrides, extension schemas | `erhai-device-support` | adapted to GNOME 48; compiles with `--strict` |
| Boot images | **not copied** | Ubuntu `erhai-kernel-image` (201 MiB) | boot flow/Skyward handled outside this overlay (vendor_boot unchanged, custom initramfs); kernel bytes unchanged |
| Merged tree | applied to `build/debian-rootfs` | — | `--verify-only`: 0 failures / 0 warnings / 10 checks; `systemd-analyze verify` rc=0; ELF 6/6; `vainfo` loads driver; hwdb query OK |

The only Debian package missing from the original base package list was **`upower`**
(see §8); rootfs-builder added it (`1.90.9-1`) and enabled `upower.service` at
`graphical.target` (verified in the merged tree). `power-profiles-daemon` stays absent
(`tuned-ppd` provides and conflicts with it).

---

## 2. Source inventory

Ubuntu 26.04 erhai packages used as the source (from `ubuntu-rootfs/var/lib/dpkg/status`):

| Package | Version | Notes |
|---|---|---|
| erhai-kernel-image-7.4.0-rc2-erhai-dev-ge87020348141-af979cf31 | 1.0.2+ge87020348141.bda09f701 | only `usr/lib/modules/<release>` copied; boot images left out |
| erhai-firmware | 1.0.0+ba3df6458 | erhai additions (qcom/sm8750, ath12k/WCN7860, awinic, novatek, qca, wireless_pen) inside the full firmware copy |
| erhai-sensors | 0.7.2+bd5b549e8 | private iio-sensor-proxy reports 3.9; libssc 0.4.0 |
| erhai-audio | 0.11.0+b41f15817 | UCM2, topology, PipeWire/WirePlumber, speaker policy |
| erhai-device-support | 1.0.2+bbd39b07a | includes shared-charge/shared-gnome/shared-text-input payload |
| erhai-settings | 1.0.0+bff5bdb53 | only `port-author.ini` → skipped (GNOME 50 Settings patch) |
| erhai-video-defaults | 0.4.0 | env.d + Firefox prefs |
| erhai-iris-vaapi | 0.4.0+git.4125b11-2 | patched qualcomm-iris-vaapi `4125b11` |
| erhai-npu-firmware | 0.1+git20261112.e1f7593-5 | `/usr/share/qcom/npu-dsp` only; runtime/demo not ported |

Notable Ubuntu versions the binaries were built against: glibc 2.43, libstdc++ 16,
libva 2.23.0, libcamera 0.7.0, libqmi 1.38.0, libglib 2.86, systemd 259.5,
GNOME 50.1 / gsd 50 / mutter 18, PipeWire 1.6.2, WirePlumber 0.5.13, iio-sensor-proxy 3.8,
GStreamer 1.28.2, libcamera 0.7.0, alsa-ucm-conf 1.2.15.3, tuned 2.25.1.

Debian 13 target (base rootfs built by `rootfs-builder`, see `build/rootfs-report.md`):
glibc 2.41, libstdc++ 14.2, libva 2.22.0-3, libcamera 0.7.1 + 0.8.0 (backports),
libcamera-ipa 0.8.0, gstreamer 1.26.2, PipeWire 1.6.9 (backports), WirePlumber 0.5.12
(backports), iio-sensor-proxy 3.7-3, alsa-ucm-conf 1.2.14-1, GNOME 48.7 / gsd 48.1 /
mutter 16, Mesa 26.1.6 (backports), systemd 257.13, tuned 2.25.1, upower 1.90.9, firefox-esr 153.5.1esr, network-manager 1.52.1, bluez 5.82, chrony 4.6.1, udisks2 2.10.1, libdrm2 2.4.124, libinput10 1.28.1, python3 3.13.5, glib 2.84.4. (Full list in `debian-rootfs/var/lib/dpkg/status`.)

The packaging sources in `build/mainline-src/packaging` were used as reference for
the intended behaviour, install hooks and dependencies; the installed files in
`ubuntu-rootfs` were used as the byte source (they include release-built artifacts
such as the private `iio-sensor-proxy`, the shared charge/GNOME scripts and the
extension set).

---

## 3. Component inventory

Sizes: `du -sh` of the overlay pieces. "Payload" = everything except modules and
firmware (291 files + 16 links, ~10 MiB).

### 3.1 Kernel modules — copy only, no rebuild

- `/usr/lib/modules/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31/`: **1560 `.ko`**
  + 14 index files (`modules.dep`, `modules.alias`, `modules.builtin`, `modules.softdep`,
  `modules.symbols`, `modules.devname`, `modules.order`, `modules.builtin.modinfo` and the
  5 depmod `.bin` indices), 98 MiB.
- Copied with `cp -a`; `diff -rq` against `ubuntu-rootfs` is empty.
- **Vermagic** (from `meta.json`, `modules.json` and `.modinfo` of `sc1300cs.ko`):
  `7.4.0-rc2-erhai-dev-ge87020348141-af979cf31 SMP preempt mod_unload aarch64`.
- **Manifest verification:** `ubuntu-rootfs/usr/lib/erhai/boot/<release>/modules.json`
  lists `files_sha256` for 1563 files and `staged_indices_sha256` for 10 indices.
  - 1563/1563 `files_sha256` match the overlay (0 missing, 0 mismatch).
  - 5 of 10 `staged_indices_sha256` (the depmod-generated `modules.*.bin`) differ
    from the manifest because the Ubuntu rootfs ran `depmod` after the manifest was
    generated; the overlay is byte-identical to `ubuntu-rootfs` for those files too,
    and the `.bin` indices are valid for this module tree. The 5 text indices
    (`modules.alias`, `.dep`, `.devname`, `.softdep`, `.symbols`) match the manifest.
- The kernel image itself is unchanged and not part of the overlay (`erhai-kernel-image`
  boot images / `ubuntu-pad2pro-v1.0.2-setup-boot (1).img` are byte-identical to
  `ubuntu-rootfs/usr/lib/erhai/boot/<release>/boot.img`; handled by the boot/switch
  workstream).
- Ubuntu-only boot metadata (`/usr/lib/erhai/boot/<release>/{boot.img,init_boot.img,vendor_boot.img}`,
  201 MiB) is **not** copied; `meta.json`, `modules.json` and `SHA256SUMS` remain in
  `ubuntu-rootfs` and were used as evidence.

### 3.2 Firmware — full copy

- `/usr/lib/firmware/`: **763 MiB**, 4129 regular files + 2527 symlinks (mostly Linux
  firmware). `diff -rq ubuntu-rootfs/usr/lib/firmware overlay/usr/lib/firmware` is
  empty except the two intentionally excluded files below.
- **Excluded: `regulatory.db` / `regulatory.db.p7s`.** Debian trixie's
  `wireless-regdb` 2026.09.03-1~deb13u1 is newer than Ubuntu's 2026.02.04 and ships
  `regulatory.db(.p7s)` as `/etc/alternatives` symlinks to `regulatory.db-{debian,upstream}`.
  Copying Ubuntu's older regular files would replace those symlinks and break
  dpkg/alternatives tracking; the base's newer signed database is used instead
  (kernel has `CONFIG_CFG80211_REQUIRE_SIGNED_REGDB=y`, `CFG80211_USE_KERNEL_REGDB_KEYS=y`;
  ath12k also has its own `ath12k/WCN7860/hw2.0/erhai/regdb.bin`, which is kept).
  `install-overlay.sh` verifies the base database is present; `materialize.sh` removes
  the two files if a full firmware copy is repeated.
- All erhai package firmware present, including:
  - `qcom/sm8750/OnePlus-Pad-2-Pro-tplg.bin` (audio topology),
  - `qcom/sm8750/erhai/{adsp,cdsp}.b*`, `adsp.mdt`, `cdsp.mdt`, `adsp_dtb.*`, `gen80000_zap.mbn`, `soccp.mbn`, `vpu35_4v.mbn`,
  - `qcom/sm8750/{adsp.mbn.zst,cdsp.mbn.zst,adsp_dtb.mbn.zst,adspr.jsn,...}` (early boot/ADSP),
  - `ath12k/WCN7860/hw2.0/{amss.bin,m3.bin,bdwlan.elf,board-2.bin,regdb.bin,qdss.cfg,aux_ucode.bin}` and `.../erhai/{board-2.bin,regdb.bin}`,
  - `awinic/erhai/aw88261_acf.bin`,
  - `novatek/` touch/panel, `qca/` Bluetooth, `wireless_pen/24926/cps8601_firmware.bin`.
- Sample SHA256 (also in `build/driver-work/` evidence): topology `4aaf8c21…a95bfb`,
  ADSP `adsp.mdt` `d8ba0913…89c07`, `gen80000_zap.mbn` `0e3ae03f…96cf`,
  `ath12k/WCN7860/hw2.0/amss.bin` `bbdfeec0…fc77a`, `.../erhai/board-2.bin`
  `ebccfeb4…97a40`, `awinic/erhai/aw88261_acf.bin` `97ae5a34…d1ac7`,
  `wireless_pen/24926/cps8601_firmware.bin` `33a4ab21…1ee4`.
- The kernel has `CONFIG_FW_LOADER_COMPRESS=y`, `_XZ=y`, `_ZSTD=y`, so both plain and
  `.zst` firmware load; the Ubuntu tree is kept exactly as tested on this kernel.
- `erhai-npu-firmware` payload (`/usr/share/qcom/npu-dsp`, 7.3 MiB, 4 files) plus
  `/usr/share/qcom/conf.d/90-mainline-npu.yaml` are included for completeness. No
  `qcom-npu-runtime` / demo model is ported (Ubuntu-only, large, out of scope; the
  DSP firmware is inert without them).

### 3.3 erhai-sensors

Copied verbatim from `erhai-sensors`:

- `/usr/lib/erhai/sensors/`: `bin/hexagonrpcd`, `bin/ssccli`, `libexec/iio-sensor-proxy`,
  `lib/libssc.so.2`, `lib/libhexagonrpc.so.0.5` (588 KiB).
- `/usr/share/erhai-sensors/`: 157 files (hexagonrpcd `/usr/share/erhai-sensors/hexagonrpcd/sensors/{config,odm-config}/*.json`,
  `json.lst`, `sns_reg.conf`) + 3 runtime symlinks:
  - `hexagonrpcd/socinfo -> /var/lib/erhai/sensors/socinfo`
  - `hexagonrpcd/sensors/sns_reg_version -> /var/lib/erhai/sensors/persist/sns_reg_version`
  - `hexagonrpcd/sensors/registry -> /var/lib/erhai/sensors/persist/registry`
  (absolute targets inside the rootfs; they intentionally dangle until the per-unit
  registry is imported, which makes the file server serve nothing until then).
- `/usr/libexec/erhai-sensors/{sleep-streams,ssc-sample-gate}`, `/usr/sbin/erhai-sensors-{import-registry,ssc-delivery}`.
- Units: `erhai-sensors-rpcd.service`, `erhai-sensors-gate.service`,
  `erhai-sensors-sleep.service`; drop-in `iio-sensor-proxy.service.d/80-erhai-ssc.conf`.
- `/usr/lib/sysusers.d/erhai-sensors.conf` (`u fastrpc - "Qualcomm FastRPC daemon" - -`),
  `/usr/lib/tmpfiles.d/erhai-sensors.conf` (`d /var/lib/erhai/sensors 0750 root fastrpc -`),
  `/usr/lib/udev/rules.d/81-erhai-sensors.rules`.
- `/usr/share/doc/erhai-sensors/{build.json,copyright}`.

Porting notes / decisions:

- **Device unit:** `/usr/lib/erhai/sensors/bin/hexagonrpcd` runs as `fastrpc` and opens
  `/dev/erhai-sensors-fastrpc`; the udev rule matches `SUBSYSTEM=="misc"`,
  `KERNEL=="fastrpc-adsp|fastrpc-adsp-secure"`, sets `GROUP="fastrpc", MODE="0660"`,
  `SYMLINK+="erhai-sensors-fastrpc"`, assigns
  `IIO_SENSOR_PROXY_TYPE="ssc-accel ssc-light ssc-compass ssc-gyro"` and
  `ACCEL_MOUNT_MATRIX`, and tags `SYSTEMD_WANTS=erhai-sensors-rpcd.service iio-sensor-proxy.service`.
  `BindsTo=dev-erhai\x2dsensors\x2dfastrpc.device` on rpcd is satisfied by the udev
  symlink on systemd 257 (same mechanism as on Ubuntu's systemd 259).
- **Distribution integration:** Debian's `iio-sensor-proxy` 3.7-3 unit
  (`/usr/libexec/iio-sensor-proxy`, `BusName=net.hadess.SensorProxy`,
  `ProtectSystem=strict`, `RestrictAddressFamilies=AF_UNIX AF_LOCAL AF_NETLINK`) and its
  D-Bus policy (`/usr/share/dbus-1/system.d/net.hadess.SensorProxy.conf`, root owns the
  name) and polkit action (`net.hadess.SensorProxy.claim-sensor`) are reused unchanged.
  The drop-in only clears `ExecStart=` and sets
  `/usr/lib/erhai/sensors/libexec/iio-sensor-proxy`, adds `Requires=/After=erhai-sensors-gate.service`,
  `RestrictAddressFamilies=AF_QIPCRTR` and `EnvironmentFile=-/run/erhai-sensors-ssc/env`.
  The private binary reports "iio-sensor-proxy version 3.9" and owns
  `net.hadess.SensorProxy` (+ `.Compass`), so the 3.7 policy/polkit files apply as-is.
- **Registry is machine data:** `/var/lib/erhai/sensors` is not shipped. Until
  `erhai-sensors-import-registry <copy of /mnt/vendor/persist/sensors> [--socinfo <copy of /sys/devices/soc0>]`
  is run (and the device rebooted), `erhai-sensors-rpcd.service` does not start
  (`ConditionPathIsDirectory`/`ConditionDirectoryNotEmpty`), and the sample gate fails
  with "no imported sensor registry". This is intentional upstream behaviour; the
  importer itself is ported and works with Debian Python 3.13 (stdlib only).
- `erhai-sensors-sleep.service` is enabled (`sleep.target.wants`); it pauses
  `iio-sensor-proxy` across suspend so the ADSP stream does not end deep suspend.
- `erhai-sensors-import-registry` uses `systemctl is-active`; fine on systemd 257.

### 3.4 erhai-audio

Copied verbatim (except the WirePlumber rule, §4):

- ALSA UCM2:
  - `/usr/share/alsa/ucm2/conf.d/sm8750/OnePlus-Pad-2-Pro.conf` (Syntax 4, HiFi verb),
  - `/usr/share/alsa/ucm2/Qualcomm/sm8750/OnePlus-Pad-2-Pro/{HiFi,Speaker,DisplayPort}.conf`,
  - also copied from Ubuntu's alsa-ucm-conf: `conf.d/sm8750/SM8750-MTP.conf` symlink and
    `Qualcomm/sm8750/MTP/*` (generic SM8750 MTP UCM; harmless on Debian 1.2.14).
- `/usr/lib/firmware/qcom/sm8750/OnePlus-Pad-2-Pro-tplg.bin` (also in the full firmware copy).
- `/usr/sbin/erhai-audio-speaker` (Python stdlib; `amixer`, `wpctl`, `systemctl --user`).
- `/usr/libexec/erhai-speaker-rotation` (Python + Gio/GLib; `pw-dump --monitor`, `pw-cli`,
  Mutter `org.gnome.Mutter.DisplayConfig.GetCurrentState`/`MonitorsChanged`),
  `/usr/share/erhai-audio/speaker-rotation/config.json`,
  user unit `erhai-speaker-rotation.service` enabled via
  `/etc/systemd/user/graphical-session.target.wants/`.
- PipeWire: `client.conf.d/50-erhai-speaker-upmix.conf`,
  `pipewire-pulse.conf.d/50-erhai-speaker-upmix.conf` (`channelmix.upmix-method = simple`),
  `pipewire.conf.d/55-erhai-speaker-rotation.conf` (4-in/4-out filter-chain sink
  `erhai-speaker-rotation-input`, default matrix; `filter.smart.target` =
  `alsa_output.platform-sound.HiFi__Speaker__sink`).
- WirePlumber: `wireplumber.conf.d/51-erhai-speaker.conf` (see §4 for the 0.5.12 patch).
- Docs: `/usr/share/doc/erhai-audio/*` including the UCM `.m4` sources and `build.json`.

Compatibility:

- UCM syntax 4 features used (`Syntax 4`, `SectionVerb`, `SectionDevice`, `Define`,
  `If`, `Condition Type ControlExists/Path`, `Include`) are supported by Debian's
  `alsa-ucm-conf` 1.2.14-1 (Ubuntu has 1.2.15.3). `CapturePCM "hw:${CardId},2"`,
  `PlaybackPCM "hw:${CardId},0"`, `JackControl "DP0 Jack"` and the mixer control names
  are kernel/hardware names, not distribution names.
- Sound card name `OnePlus-Pad-2-Pro` is matched by `erhai-audio-speaker`'s
  `/proc/asound/cards` regex; the UCM file/dir names equal the card name.
- PipeWire 1.6.9 (trixie-backports) supports `filter-chain` builtin copy/mixer nodes
  and `pw-cli set-param Props`; `pw-dump --monitor` output includes `node.name`/`object.serial`
  used by the rotation service. (Ubuntu has PipeWire 1.6.2; same major/minor family.)
- WirePlumber 0.5.12 (Debian backports) vs 0.5.13 (Ubuntu): see §4; `monitor.alsa.rules`,
  `matches`, `actions.update-props` and `channelmix.max-volume` exist in 0.5.12.
- `erhai-audio-speaker` restarts `pipewire.service pipewire-pulse.service wireplumber.service`
  per user; these unit names exist in Debian's PipeWire/WirePlumber packages.
- Not runtime-tested on hardware here; on-device checks in §10.

### 3.5 erhai-device-support

Copied from `erhai-device-support` (1.0.2+bbd39b07a; includes shared-charge, shared-gnome
and shared-text-input files installed into that package):

**Bluetooth / Wi-Fi identity**

- `/usr/sbin/erhai-bt-address` (Python stdlib; speaks the kernel HCI management socket
  directly: `OP_SET_PUBLIC_ADDRESS`, `OP_SET_POWERED`, etc.; derives a locally
  administered address from the UFS serial → soc0 serial → `/etc/machine-id`, stored in
  `/var/lib/erhai/bt-address`).
- `/usr/sbin/erhai-wifi-address` (Python stdlib; derives a distinct address with its
  own scheme, stores `/var/lib/erhai/wifi-address`, applies it via `SIOCSIFHWADDR`;
  skips an interface that is already up).
- Units `erhai-bt-address-generate.service`, `erhai-bt-address.service` (both
  `WantedBy=bluetooth.service`, ordered `Before=bluetooth.service`; enabled in the
  overlay) and `erhai-wifi-address-generate.service` (enabled).
- `81-erhai-wifi-address.rules` (`ACTION=="add", SUBSYSTEM=="net", ENV{DEVTYPE}=="wlan",
  ENV{ID_NET_DRIVER}=="ath12k*", RUN+="/usr/sbin/erhai-wifi-address --apply $env{INTERFACE}"`).
- `80-erhai-charge-limit.rules` (`ENV{CHARGE_LIMIT}="75,80"` for `qcom-battmgr-bat`;
  Debian upower 1.90.9-1 supports `CHARGE_LIMIT` and the charge threshold attributes —
  verified in `upowerd` strings).
- `NetworkManager/conf.d/90-erhai-wifi-mac.conf` (`wifi.cloned-mac-address=preserve`).
  Debian NetworkManager reads `/usr/lib/NetworkManager/conf.d/`; same path as Ubuntu.

**Cover, pen, chassis, physical platform**

- `/usr/sbin/erhai-cover` + `erhai-cover.service` (inhibits `NVTCapacitiveTouchScreen` and
  `NVTCapacitivePen` through `/sys/class/input/input*/inhibited` while the lid/hall
  switch reports closed; enabled).
- `/usr/libexec/erhai-pen-connect` + `erhai-pen.service` (BlueZ D-Bus + pyudev; reads
  `/sys/bus/i2c/drivers/cps8601-pen-charger/*/pen_address`, pairs/trusts/connects the
  pen while docked; `cps8601` is built-in in the provided kernel: `CONFIG_OPLUS_WIRELESS_PEN_CPS8601=y`).
- `erhai-chassis.service` (`hostnamectl set-chassis tablet`; enabled).
- `/usr/libexec/erhai-physical-platform` + `erhai-physical-platform.service`
  (`DefaultDependencies=no`, `Before=sysinit.target display-manager.service`, enabled at
  `sysinit.target`; mounts a 4 KiB read-only tmpfs over
  `/sys/firmware/devicetree/base/hypervisor` after verifying board model, chassis type,
  Gunyah compatible and VMID 3, so systemd's VM detection does not classify the tablet
  as a gunyah guest. Uses `systemd-detect-virt`, `mount`, `od`, `awk`, `tr`).

**Charging / power / tuned / zram**

- `/usr/libexec/tablet-charge-sample` (`periodic|pre|post|monitor`; sysfs sampling for
  `erhai`: cells `qcom-battmgr-bat`, source `qcom-battmgr-usb`, contract
  `charge_contract`; `monitor` uses pyudev), `tablet-charge-display` (JSON snapshot for
  the Shell extension), `tablet-charge-idle` (GNOME SessionManager inhibit while wired
  charging; pyudev), `tablet-charge-behaviour` (`charge_behaviour` `auto`/`inhibit-charge`,
  persisted in `/var/lib/tablet-charge/behaviour`).
- Units: `tablet-charge-events.service` (enabled), `tablet-charge-sample.timer` +
  `.service` (timer enabled), `tablet-charge-sample` in `/usr/lib/systemd/system-sleep/`,
  `tablet-charge-behaviour.service` (started by udev `81-tablet-charge-behaviour.rules`),
  user `tablet-charge-idle.service` (wanted by GSD Power target drop-in),
  `/usr/share/tablet-charge/device` = `erhai`, polkit action
  `org.tablet.charge-behaviour.policy` (pkexec `/usr/libexec/tablet-charge-behaviour`).
- TuneD: `/usr/lib/tuned/profiles/erhai-{power-saver,balanced,performance}/tuned.conf`,
  `/etc/tuned/erhai-ppd.conf`, and drop-in
  `tuned-ppd.service.d/50-erhai-profiles.conf` (`BindReadOnlyPaths=/etc/tuned/erhai-ppd.conf:/etc/tuned/ppd.conf`).
  Debian `tuned-ppd` 2.25.1-1 ships `/etc/tuned/ppd.conf` (same as Ubuntu), so the bind
  target exists; the service's own conffile stays untouched. `tuned.service` and
  `tuned-ppd.service` are enabled by the base rootfs build; `tuned-ppd` Conflicts/Provides
  `power-profiles-daemon`.
- zram: `/usr/lib/systemd/zram-generator.conf.d/50-erhai.conf`
  (`zram-size = min(ram / 2, 8192)`, `compression-algorithm = zstd`, `swap-priority = 100`).
  Kernel has `CONFIG_ZRAM=m` with `ZRAM_BACKEND_ZSTD=y`/`ZRAM_DEF_COMP_ZSTD`; Debian
  `systemd-zram-generator` ships `/usr/lib/modules-load.d/20-zram-generator.conf` (`zram`),
  so no extra modules-load entry is needed.
- `/usr/lib/sysctl.d/50-erhai-uclamp.conf` (`-kernel.sched_util_clamp_min_rt_default = 0`),
  `/usr/lib/systemd/system.conf.d/90-erhai-watchdog.conf`
  (`RuntimeWatchdogSec=off`, `RebootWatchdogSec=off`; opt-in copy under
  `/usr/share/erhai-device-support/watchdog/`), `/etc/systemd/logind.conf.d/90-erhai-power.conf`
  (`HandlePowerKey=ignore`, `HandleLidSwitch=suspend`),
  `/usr/lib/systemd/logind.conf.d/95-tablet-charge.conf` (`HandleLidSwitchExternalPower=lock`).
  `logind` reads drop-ins at start; the two logind dirs mirror Ubuntu (one `/etc`, one
  `/usr/lib`).

**Input quirks**

- `/usr/lib/udev/hwdb.d/99-erhai-pogo-esc.hwdb` (Esc-as-AC-Back remap for the cover's
  consumer control, both pogo name and Bluetooth 22D9:3869 / 21CE:B907).
- `/usr/share/libinput/31-erhai-pogo-keyboard.quirks` (Bluetooth cover touchpad is a
  clickpad: `AttrEventCode=-BTN_RIGHT`, `AttrInputProp=+INPUT_PROP_BUTTONPAD`).
  Debian libinput reads `/usr/share/libinput/*.quirks` at runtime (no compile step).

**Storage visibility**

- `90-erhai-internal-storage.rules` hides non-Linux UFS partitions from udisks clients
  (`UDISKS_IGNORE=1` for partitions whose GPT type is not Linux, below `ufshcd-qcom`).
  Debian's `udisks2` is pulled in by `gnome-disk-utility` in the base rootfs.

**Desktop / GDM / GNOME**

- `/usr/share/gdm/dconf/50-erhai-device-settings` (`[org/gnome/settings-daemon/plugins/power] ambient-enabled=false`).
  Debian gdm3 48 ships `/usr/share/gdm/dconf/` (`00-upstream-settings`,
  `90-debian-settings -> /etc/gdm3/greeter.dconf-defaults`) and compiles the directory
  when GDM starts; the key exists in gsd 48's power schema (and GNOME 48's gsd-power
  still implements ambient brightness). Files sorting before `90-debian-settings` do
  not conflict with it.
- `/usr/share/applications/io.github.erhai.FocusCamera.desktop` + `/usr/libexec/erhai-focus-camera`
  (Gtk4/GStreamer/libcamera focus sweep; see §3.7 for deps).
- Polkit action `org.tablet.charge-behaviour.policy`; no `org.erhai.switch.policy`
  (old switcher not ported).

**Camera IPA**

- `/usr/share/libcamera/ipa/softisp/{sc1300cs,sc820cs}.yaml` and
  `/usr/share/libcamera/ipa/simple/{sc1300cs,sc820cs}.yaml`.
  See §3.7 and §4 for why both directories and the `Adjust`/`Lut` split matter.

**Misc**

- `/etc/chrony/conf.d/90-erhai-nts-bootstrap.conf`
  (`nocerttimecheck 1`, `authselectmode ignore`) — applies to Debian's chrony
  4.6.1-3+deb13u2 (base installs chrony + Ubuntu NTS sources; `chronyd` is enabled). This handles the
  PMIC RTC coming up invalid after a forced reset.
- `/usr/share/mainline-release/version` = `1.0.2` (informational; upstream release
  notifier not ported).
- `/usr/share/erhai-device-support/watchdog/90-erhai-watchdog.conf` (opt-in copy reference).

### 3.6 erhai-video-defaults and erhai-iris-vaapi

**Defaults** (copied, path relocated for Debian):

- `/usr/lib/environment.d/60-erhai-video.conf`:
  `GST_VA_ALL_DRIVERS=1` and
  `GST_PLUGIN_FEATURE_RANK=${GST_PLUGIN_FEATURE_RANK:-vah264dec:512,vah265dec:512,vavp9dec:512}`.
  Debian's GStreamer 1.26.2 `libgstva.so` (from `gstreamer1.0-plugins-bad`) contains
  both `GST_VA_ALL_DRIVERS` and `vah264dec`/`vah265dec` — verified in the package's
  plugin binary. `environment.d` is read by systemd user sessions (GNOME Wayland), same
  as on Ubuntu.
- Firefox preferences: the Ubuntu package ships both `/usr/lib/firefox/...` (snap path)
  and `/usr/lib/firefox-esr/...`. Debian reads `/usr/share/firefox-esr/browser/defaults/preferences/`
  (its `/usr/lib/firefox-esr/browser/defaults` is a symlink to
  `../../../share/firefox-esr/browser/defaults`), so the file is installed at
  `/usr/share/firefox-esr/browser/defaults/preferences/erhai-video.js` only; the Ubuntu
  `/usr/lib/firefox/...` copy is not installed.
  Pref analysis against Debian `firefox-esr` 153.5.1esr in the base rootfs (same
  result on host 153.9; `libxul.so` strings):
  - `media.hardware-video-decoding.enabled` — present in ESR 153.
  - `media.hardware-video-decoding.force-enabled` — present.
  - `media.hardware-video-decoding-vulkan.enabled` — present.
  - `media.ffmpeg.vaapi.enabled` — not present in ESR 153.5.1esr's `libxul.so` (legacy;
    an unknown pref is inert, kept in the file for parity with upstream erhai; harmless).
    The modern gates are `media.hardware-video-decoding.enabled/force-enabled`, which
    are present.
  Hardware VA-API on the device is untested here.

**Iris VA-API driver** — included (`erhai-iris-vaapi` 0.4.0+git.4125b11-2):

- `/usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so` + relative symlink
  `msm_drv_video.so -> v4l2_drv_video.so`; docs in `/usr/share/doc/erhai-iris-vaapi/`
  (including `source.tar.xz` for LGPL source availability).
- Does not collide with Debian's Mesa 26.1.6: base `dri/` has `kgsl_dri.so`/`msm_dri.so`
  but no `v4l2_drv_video.so`/`msm_drv_video.so`.
- **libva 2.22 vs 2.23 decision:** keep the upstream binary, no libva replacement/rebuild.
  Evidence:
  - The driver exports **both** `__vaDriverInit_1_23` (real entry) and a real
    `__vaDriverInit_1_0` alias: disassembly of `__vaDriverInit_1_0` is
    `b 8070 <__vaDriverInit_1_23@plt>` (tail branch to the real init), not a stub.
  - libva 2.22.0's loader (`va/va.c`, `va_openDriver`) builds `compatible_versions`
    from `VA_MINOR_VERSION` down to 0 and probes `__vaDriverInit_1_22` … `__vaDriverInit_1_0`.
    It therefore finds `__vaDriverInit_1_0` and calls the real init.
  - `va/va_backend.h` diff 2.22.0 → 2.23.0: only `VA_DISPLAY_ANDROID` gained a
    deprecation annotation (`va_deprecated_enum`); `VADriverContext`, `VADriverVTable`,
    `VADriverVTableVPP` and `VADriverVTableProt` layouts are identical. The init only
    writes `version_major/minor`, `max_*`, `str_vendor`, `vtable`, `vtable_vpp`,
    `pDriverData`, `error_callback` and `drm_state` fields present in 2.22, and libva
    does not reject a driver reporting 1.23 on a 2.22 loader.
  - Binary ABI needs: GLIBC ≤ 2.38, GLIBCXX ≤ 3.4.30, CXXABI ≤ 1.3.13, GCC_3.0 — all
    provided by Debian 13 (glibc 2.41, libstdc++ 14.2). NEEDED: `libdrm.so.2`,
    `libEGL.so.1`, `libGLESv2.so.2`, `libgbm.so.1`, `libstdc++.so.6`, `libgcc_s.so.1`,
    `libc.so.6` — all in base (mesa 26.1.6 backports, libegl1/libgles2, libdrm2).
  - `vainfo` under qemu in the base rootfs: see §9 (expected hardware probe failure on a
    host without `/dev/video*`/DRM, but libva must open the driver and resolve the init).
- Firefox reaches it through libva's DRM display (`vaGetDisplayDRM` driver name `msm` →
  `msm_drv_video.so`); GStreamer needs `GST_VA_ALL_DRIVERS=1` (in the env file) because
  `v4l2` is not in GStreamer's built-in vendor list.

### 3.7 Camera, GNOME shell extensions, schemas

**Camera IPA**

- `/usr/share/libcamera/ipa/softisp/{sc1300cs,sc820cs}.yaml` (libcamera 0.8.0's IPA name
  is `softisp`; it looks in `/usr/share/libcamera/ipa/softisp/<sensor-model>.yaml`).
- `/usr/share/libcamera/ipa/simple/{sc1300cs,sc820cs}.yaml` (libcamera 0.7.1's IPA name
  is `simple`, config dir `/usr/share/libcamera/ipa/simple/`; trixie's 0.4.0 also uses
  `simple/`).
- `build/driver-work/libcamera-0.4/` holds a `Lut` variant for a libcamera 0.4.0-only
  rootfs (`install-overlay.sh` selects it when only `libcamera.so.0.4` is present):
  erhai YAMLs use `- Adjust:`, which 0.7.1/0.8.0 support but 0.4.0 does not
  (`createAlgorithm` returns `-EINVAL`, "Algorithm 'Adjust' not found", IPA init fails).
  `BlackLevel` key `blackLevel: 4096` and the YAML schema (`version: 1`) are accepted by
  all three.
- Sensor model names match the kernel modules: `sc1300cs.ko`/`sc820cs.ko` `.modinfo`
  `name=sc1300cs`/`name=sc820cs`, OF compatibles `smartsens,sc1300cs`/`smartsens,sc820cs`;
  libcamera derives the tuning filename from the V4L2 subdev model (the driver name).
- Base rootfs has libcamera 0.7.1 + 0.8.0 (backports) and `libcamera-ipa` 0.8.0 →
  the `Adjust` files are used. `gstreamer1.0-libcamera` 0.8.0 (`libcamerasrc`) is the
  supported camera path (used by `erhai-focus-camera` and any GStreamer pipeline).
- **Known split:** `libspa-0.2-libcamera` 1.6.9 links libcamera 0.7.1, but
  `libcamera-ipa` 0.8.0 only ships 0.8.0's `ipa_softisp.so` (0.7.1 expects
  `ipa_soft_simple.so`/IPA name `simple`). PipeWire/libcamera (xdg-desktop-portal camera)
  may therefore not get an IPA unless a 0.7.1 IPA package is available; see §10.

**GNOME Shell extensions (GNOME 48)**

| Extension | Installed | Enabled by default | Decision |
|---|---|---|---|
| `erhai-torch@erhai.local` | yes | yes | metadata already lists 48; **JS patched** to drop GNOME-50-only `menuButtonAccessibleName` param (see §4) |
| `charge-indicator@tablet-linux` | yes | yes | **metadata patched** `["50"]` → `["48","49","50"]`; JS reviewed against GNOME 48 APIs (PanelMenu.Button, PopupSwitchMenuItem(text, active), PopupSeparatorMenuItem, `Main.screenShield.active` + `active-changed`, `Main.panel.addToStatusArea`, `Gio.Subprocess`, `Extension.getSettings`), all present in Debian gnome-shell 48.7's `libshell-16.so` gresource |
| `kimpanel@kde.org` | yes | **no** | metadata already lists 48; imports (`main.js`, `panelMenu`, `popupMenu`, `misc/params.js`, `Main.layoutManager.addChrome`, `Main.pushModal`) exist in GNOME 48 gresource; only useful with Fcitx 5 (not in base) |
| `osk-tablet@tablet-linux` | **no** | — | explicitly targets GNOME Shell 50.1 `keyboard.js` internals; not compatible with 48 |

Ubuntu's other extensions (ding, ubuntu-dock, appindicators, tiling-assistant, snapd-*,
web-search) are not part of the erhai device payload and are not copied.

Enablement: Ubuntu enables its erhai extensions through the Ubuntu session mode
(`/usr/share/ubuntu/gnome-shell/modes/ubuntu.json`, not copied). Debian equivalent:
`/usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override` sets
`[org.gnome.shell] enabled-extensions = ['erhai-torch@erhai.local', 'charge-indicator@tablet-linux']`.
A user's own `gnome-extensions enable/disable` overrides the schema default.

**Schemas**

- `90_erhai-power.gschema.override` — adapted: `power-button-action='lock'` removed
  (GNOME 48's `GsdPowerButtonActionType` only allows nothing/suspend/hibernate/interactive;
  `glib-compile-schemas` ignores the invalid choice and the schema description says
  tablets suspend on the power key). `[org.gnome.desktop.screensaver] lock-enabled=true`
  kept.
- `95_erhai-desktop.gschema.override` — replaced Ubuntu favorites/session override
  (`ubuntu-desktop-bootstrap`, `snap-store`, `[org.gnome.shell:ubuntu]`) with Debian
  favorites: `firefox-esr.desktop`, `org.gnome.Nautilus.desktop`, `org.gnome.Terminal.desktop`,
  `org.gnome.Console.desktop`, `io.github.erhai.FocusCamera.desktop`,
  `org.gnome.Calculator.desktop`, `org.gnome.TextEditor.desktop`, `org.gnome.Software.desktop`,
  `org.gnome.Yelp.desktop`.
- `95_tablet-charge.gschema.override` — copied as-is (`sleep-inactive-ac-type='suspend'`,
  `sleep-inactive-ac-timeout=900`; both valid GNOME 48 keys).
- `org.gnome.shell.extensions.tablet-charge.gschema.xml`,
  `org.gnome.shell.extensions.kimpanel.gschema.xml` — copied (extension settings).
- `io.github.yzddmr6.erhai.desktop.gschema.xml` — **not copied** (only used by the
  gunyahvm-favorite migration, which is not ported).
- Validation: merging the overlay schemas with Debian 13 (host, GNOME 48.1) schemas and
  running `glib-compile-schemas --strict` compiles with **zero warnings**; `gsettings`
  reads back `enabled-extensions`, `favorite-apps`, `lock-enabled=true`,
  `sleep-inactive-ac-timeout=900`, `sleep-inactive-ac-type='suspend'` (§9).

**Other GNOME-side files**

- `/usr/share/gdm/dconf/50-erhai-device-settings` (see §3.5).
- `/usr/share/gnome-settings-daemon/ambient-brightness-curve` — **not copied**: it is the
  Ubuntu GSD 50 stock-panel curve file; Debian `gnome-settings-daemon` 48.1-1 has no
  `ambient-brightness-curve` reader (no such string in `/usr/libexec/gsd-power`). GNOME 48
  still has `ambient-enabled` and its own ambient handling; forcing the stock ROM curve
  would need a patched GSD 50, which is out of scope and would replace Debian GNOME.

### 3.8 Input-method stack (optional, Fcitx 5)

- `/usr/libexec/tablet-input-method`, `tablet-fcitx5.service`,
  `gnome-session.target.d/50-tablet-fcitx5.conf`,
  `org.freedesktop.IBus.session.GNOME.service.d/50-tablet-fcitx5.conf` (Fcitx 5 in the
  place GNOME gives IBus), `kimpanel@kde.org` extension + schema.
- Debian base has no Fcitx 5; `tablet-fcitx5.service` has `ConditionPathExists=/usr/bin/fcitx5`
  and `ExecCondition=/usr/libexec/tablet-input-method`, so the units are inert until the
  user installs `fcitx5`. The helper reads `~/.xinputrc` / `/etc/X11/xinit/xinputrc` /
  `/etc/default/im-config` when present (Debian's `im-config` works), else starts Fcitx 5
  if `/usr/bin/fcitx5` exists. `Documentation=man:im-config(8)` is only a man-page hint.
- IBus 1.5.32 (Debian) is otherwise left as GNOME's default; no Ubuntu IBus patch needed.

---

## 4. Patched / adapted vs copied

### 4.1 Files modified from the Ubuntu source

| Overlay path | Change | Why |
|---|---|---|
| `usr/share/wireplumber/wireplumber.conf.d/51-erhai-speaker.conf` | match `node.name = "~alsa_output.*HiFi__Speaker__sink"` only; removed `alsa.card_name = "OnePlus-Pad-2-Pro"` from `matches` | Debian 13 has WirePlumber 0.5.12; `alsa.*` device properties reach ALSA node rule matching only in 0.5.13 (upstream !761). 0.5.12 copies only `api.alsa.card.*` into node props. The board has one card and the UCM HiFi Speaker sink name is unique, so the node.name match is equivalent. `update-props`/`channelmix.max-volume` work in 0.5.12. |
| `usr/share/gnome-shell/extensions/erhai-torch@erhai.local/extension.js` | removed `menuButtonAccessibleName: 'Open torch menu'` from `super._init({...})` | GNOME 48's `QuickSlider` has no `menu-button-accessible-name` construct property (added in GNOME 49/50); GObject would throw "No property named …" and the extension would fail to enable. GNOME 48's QuickSlider already sets `accessible_name: 'Open menu'` on its own menu button. Metadata already lists 48; `icon-clicked`, `menuEnabled`, `slider`, `menu.setHeader`, `addExternalIndicator` all exist in 48. |
| `usr/share/gnome-shell/extensions/charge-indicator@tablet-linux/metadata.json` | `shell-version`: `["50"]` → `["48","49","50"]` | JS reviewed against GNOME 48's `libshell-16.so` gresource; APIs used exist in 48. |
| `usr/share/glib-2.0/schemas/90_erhai-power.gschema.override` | dropped `power-button-action='lock'`; kept `lock-enabled=true`; added rationale | GNOME 48 enum has no `lock` choice. |
| `usr/share/glib-2.0/schemas/95_erhai-desktop.gschema.override` | Debian favorite list; dropped Ubuntu desktop IDs and `[org.gnome.shell:ubuntu]` | Ubuntu-only IDs/session mode. |
| `usr/lib/systemd/system/iio-sensor-proxy.service.d/80-erhai-ssc.conf` | comments updated for Debian 3.7-3; functional lines unchanged | Documentation accuracy. |
| `usr/lib/systemd/system/tuned-ppd.service.d/50-erhai-profiles.conf` | comment updated ("Debian's tuned-ppd owns /etc/tuned/ppd.conf"); `BindReadOnlyPaths` unchanged | Documentation accuracy. |

### 4.2 New files not present in the Ubuntu overlay

| Overlay path | Purpose |
|---|---|
| `usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override` | enable `erhai-torch` + `charge-indicator` system-wide on GNOME 48 (Ubuntu used the ubuntu session mode) |
| `usr/share/libcamera/ipa/softisp/sc1300cs.yaml`, `sc820cs.yaml` | libcamera 0.8's IPA config directory (Ubuntu 0.7 only needed `ipa/simple/`) |
| `usr/share/firefox-esr/browser/defaults/preferences/erhai-video.js` | Debian Firefox ESR reads the file from `/usr/share/firefox-esr/...` (Ubuntu's copy lives under `/usr/lib/firefox-esr/...`) |
| `etc/systemd/system/*.wants/*`, `etc/systemd/user/graphical-session.target.wants/erhai-speaker-rotation.service` | offline enablement symlinks matching what Ubuntu's postinst had created |
| `etc/systemd/system/timers.target.wants/tablet-charge-sample.timer` | Ubuntu's rootfs had this symlink under `/etc/systemd/system/timers.target.wants`; included |
| `build/overlay/install-overlay.sh` (not copied into rootfs) | host-side installer/verifier |
| `build/driver-work/libcamera-0.4/…` | Lut-compatible IPA YAML variant for a libcamera 0.4-only rootfs |

### 4.3 Relocated paths

| Ubuntu path | Debian overlay path | Reason |
|---|---|---|
| `usr/lib/firefox-esr/browser/defaults/preferences/erhai-video.js` | `usr/share/firefox-esr/browser/defaults/preferences/erhai-video.js` | real file behind Debian's `lib/firefox-esr/browser/defaults` symlink; avoids creating a directory where Debian's symlink belongs |
| `usr/lib/firefox/...` (snap path) | not installed | Debian firefox-esr only |
| `usr/share/erhai-sensors` symlinks | unchanged (`/var/lib/erhai/sensors/...`) | targets are inside the rootfs; runtime state |

### 4.4 Copied verbatim (no content changes)

Everything else in the overlay payload, including all scripts under `/usr/sbin`,
`/usr/libexec`, `/usr/lib/systemd`, `/usr/lib/udev`, `/usr/lib/tuned`, `/etc/chrony`,
`/usr/lib/NetworkManager`, `/usr/lib/sysctl.d`, `/usr/share/libinput`, `/usr/share/polkit-1`,
`/usr/share/gdm/dconf`, `/usr/share/tablet-charge`, `/usr/share/erhai-device-support`,
`/usr/share/erhai-sensors`, `/usr/share/erhai-audio`, `/usr/share/alsa/ucm2`,
`/usr/share/pipewire`, `/usr/share/erhai-sensors`, the erhai-torch/charge-indicator/
kimpanel metadata except the changes above, camera YAMLs in both dirs, and the Iris
driver + docs.

### 4.5 Not copied (Ubuntu-only / out of scope)

- `erhai-switch`, `switch-common.sh`, `erhai-switch-install-ubuntu-images`,
  `org.erhai.switch.policy`, `erhai-switch-to-android.desktop`, `logrotate.d/erhai-switch`,
  `var/lib/erhai/switch`: old A/B triplet switcher; this project uses Skyward dual boot
  and separate scripts (`build/scripts`, switch-scripts agent).
- `erhai-kernel-retention`, `erhai-remove-generic-kernels`, `erhai-retire-legacy-debug`,
  `tmpfiles.d/erhai-kernel-retention.conf`, `erhai-power-key@.service` migration bits:
  Ubuntu APT/kernel-image lifecycle.
- `erhai-firefox` (Ubuntu snap removal service, snapd drop-in, Mozilla apt repo/prefs),
  `erhai-apps` (snap app center), `erhai-archive-keyring`, `erhai-settings`
  (`port-author.ini`, GNOME 50 g-c-c patch), `erhai-mesa` (Ubuntu Mesa 26.2.6),
  `erhai-snap-graphics`, `erhai-device`/`erhai-kernel` meta packages, `erhai-kernel-image`
  boot images.
- `gunyahvm-favorite` + `io.github.yzddmr6.erhai.desktop.gschema.xml` + its autostart
  entry: `io.github.yzddmr6.GunyahVM.desktop` does not exist on Debian.
- `usr/share/ubuntu/gnome-shell/modes/ubuntu.json`, `[org.gnome.shell:ubuntu]`,
  `Ubuntu` favorite IDs, `etc/flash-kernel/machine`, `etc/xdg/apport`, etc.
- `osk-tablet@tablet-linux` (GNOME 50 only), `ambient-brightness-curve` (GSD 50 only),
  `org.gnome.shell.extensions.osk*` (none), `erhai-gunyahvm-favorite.desktop`.
- NPU runtime/demo (`qcom-npu-runtime`, `qcom-npu-demo-model`, `qcom-q6v5-pas`/`fastrpc`/
  `system_heap` modules-load for it); only `/usr/share/qcom/npu-dsp` firmware + conf kept.
- The 201 MiB `/usr/lib/erhai/boot/<release>/` boot images (boot handled separately).

---

## 5. ELF / ABI verification

All custom ELF binaries in the overlay (`hexagonrpcd`, `ssccli`, `iio-sensor-proxy`,
`libssc.so.2`, `libhexagonrpc.so.0.5`, `v4l2_drv_video.so`; the NPU DSP `libc++*.so`
and `fastrpc_shell_*` are DSP/Android-side images and not executed by Debian userspace):

| Binary | NEEDED (excluding `ld-linux-aarch64.so.1`) | Max GLIBC | Max GLIBCXX/CXXABI | Other version needs |
|---|---|---|---|---|
| `hexagonrpcd` | `libhexagonrpc.so.0.5`, `libc.so.6` | 2.34 | — | — |
| `ssccli` | `libssc.so.2`, `libglib-2.0.so.0`, `libgobject-2.0.so.0`, `libqmi-glib.so.5`, `libprotobuf-c.so.1`, `libc.so.6` | 2.34 | — | `LIBSSC_0.4.0` (own lib), `LIBPROTOBUF_C_1.0.0` |
| `libexec/iio-sensor-proxy` | `libgio-2.0.so.0`, `libgobject-2.0.so.0`, `libglib-2.0.so.0`, `libgudev-1.0.so.0`, `libm.so.6`, `libpolkit-gobject-1.so.0`, `libssc.so.2`, `libc.so.6` | 2.38 (`__isoc23_*`) | — | `LIBSSC_0.4.0`, `GLIBC_2.17/2.34/2.38` |
| `libssc.so.2` | `libglib-2.0.so.0`, `libgio-2.0.so.0`, `libgobject-2.0.so.0`, `libqmi-glib.so.5`, `libqrtr-glib.so.0`, `libprotobuf-c.so.1`, `libm.so.6`, `libc.so.6` | 2.17 | — | `LIBPROTOBUF_C_1.0.0`; no versioned qmi/qrtr/glib tags |
| `libhexagonrpc.so.0.5` | `libc.so.6` | 2.38 (`__isoc23_strtol`) | — | — |
| `dri/v4l2_drv_video.so` | `libdrm.so.2`, `libEGL.so.1`, `libGLESv2.so.2`, `libgbm.so.1`, `libstdc++.so.6`, `libgcc_s.so.1`, `libc.so.6` | 2.38 | GLIBCXX 3.4.30; CXXABI 1.3.13 | `GCC_3.0` |

- Debian 13 base provides glibc 2.41, libstdc++ 14.2 (GLIBCXX 3.4.33, CXXABI 1.3.14/1.3.15),
  libgcc_s with GCC_3.0, libprotobuf-c 1.5.1 with `LIBPROTOBUF_C_1.0.0`/`_1.3.0`,
  libqmi-glib5 1.36.0 (`libqmi-glib.so.5`), libqrtr-glib0 1.2.2 (`libqrtr-glib.so.0`),
  libgudev 238, libpolkit 126, glib 2.84, libdrm2, libEGL/libGLESv2/libgbm (mesa 26.1.6
  backports). Every NEEDED soname and every undefined symbol name/version was checked
  against Debian 13 libraries; **no missing symbol or version** (details in §9 for the
  arm64 rootfs; the host amd64 Debian 13 libs have identical symbol/version sets for
  the checked libraries).
- `v4l2_drv_video.so` exports `__vaDriverInit_1_23` and `__vaDriverInit_1_0` (real alias);
  see §3.6 for why libva 2.22.0-3 loads it.
- Private `iio-sensor-proxy` (3.9) D-Bus name `net.hadess.SensorProxy` + `.Compass`
  matches Debian 3.7's D-Bus policy and polkit action.

---

## 6. Module auto-loading and systemd enablement

### 6.1 Modules-load.d: none needed (no `/etc/modules-load.d/erhai.conf`)

The Ubuntu rootfs has no erhai modules-load entry either. Analysis against the provided
kernel config (`build/driver-work/kernel-ubuntu.config`, extracted from the kernel's
embedded IKCONFIG) and `modules.alias`:

- **Built-in (no module needed):** `DRM_MSM=y` (display, DP, DSI), panel `NT36536=y`,
  touch `TOUCHSCREEN_NT36536_SPI=y`, `SCSI_UFS_QCOM=y`, `BATTERY_QCOM_BATTMGR=y`,
  `CHARGER_SC8547A=y`, `OPLUS_WIRELESS_PEN_CPS8601=y`, `QCOM_Q6V5_PAS=y` (ADSP/CDSP),
  `ATH12K=y` (Wi-Fi), `BT_QCA=y` + `BT_HCIUART=y` (Bluetooth), `QRTR=y`, `QCOM_PMIC_GLINK=y`,
  `POWER_SEQUENCING_QCOM_WCN=y` (`qcom,wcn7860-pmu`), `QCOM_RPMH=y`, `QCOM_SCM=y`,
  `ARM_SMMU=y`, `QCOM_LLCC=y`, `QCOM_CPR=y`, `QCOM_TSENS=y`, `QCOM_MPM=y`, `USB_DWC3=y`,
  `TYPEC=y` + `TYPEC_UCSI=y` + `TYPEC_MUX_WCD939X_USBSS=y`, etc.
- **Modules with OF/i2c aliases (udev loads on device add):** `snd-soc-aw88261`
  (`i2c:aw88261`, `awinic,aw88261`), `snd-soc-sc8280xp` (`qcom,sm8750-sndcard`),
  `snd-q6apm`/`q6apm-dai`/`q6prm`/`q6adm`/`q6routing`/`q6asm`/`q6afe*`/`q6core`,
  `snd-soc-wcd939x` (`qcom,wcd9390-codec`), `snd-soc-lpass-{rx,tx,va,wsa}-macro`,
  `fastrpc` (`qcom,fastrpc`), `leds-qcom-flash` (`qcom,spmi-flash-led`, DTS fallback of
  `qcom,pm8550-flash-led`), `leds-qcom-lpg` (`qcom,pm8350c-pwm`/`qcom,pmk8550-pwm`),
  `oneplus-pogo-keyboard` (`oneplus,pad2pro-pogo-keyboard`), `cps8601`
  (`oplus,wls-charger-cps8601`), `sc1300cs`/`sc820cs`/`cn3927` (camera sensors/focus),
  `qcom-iris`, `qcom-camss`, camera clock/PHY modules, `qcom_pmic_tcpm`,
  `fsa4480`/`nb7vpq904m`/`ps883x`/`ptn36502`/`typec_displayport` (USB-C/DP muxes),
  `pcie-qcom`, etc. Spot-checked against `modules.alias` and the erhai DTS.
- **Filesystems** (`f2fs`, `exfat`, `erofs`) are modules but auto-load via
  `fs-f2fs`/`fs-exfat`/`fs-erofs` aliases on mount.
- **zram**: `CONFIG_ZRAM=m`; Debian `systemd-zram-generator` ships
  `/usr/lib/modules-load.d/20-zram-generator.conf` containing `zram` (same as Ubuntu's
  `20-zram-generator.conf`), so `50-erhai.conf` has its module loaded.
- Therefore no erhai-specific modules-load file is installed. If a future kernel moves
  one of the erhai drivers to a module **without** an OF/i2c alias, add it to
  `/etc/modules-load.d/erhai.conf` then. (Do not add `qcom_q6v5_pas`/`fastrpc`/`system_heap`
  like Ubuntu's `qcom-npu.conf`: those are for the NPU demo; ADSP PAS is built-in and
  `fastrpc` loads by OF alias.)

### 6.2 Systemd units

Enabled offline via `/etc/systemd/system/*.wants` symlinks in the overlay (matching the
Ubuntu rootfs' `/etc/systemd` symlinks; absolute targets under `/usr/lib/systemd/...`):

| Target | Units |
|---|---|
| `sysinit.target.wants` | `erhai-physical-platform.service` |
| `multi-user.target.wants` | `erhai-chassis.service`, `erhai-cover.service`, `erhai-pen.service`, `erhai-wifi-address-generate.service`, `tablet-charge-events.service` |
| `bluetooth.service.wants` | `erhai-bt-address-generate.service`, `erhai-bt-address.service` |
| `sleep.target.wants` | `erhai-sensors-sleep.service` |
| `timers.target.wants` | `tablet-charge-sample.timer` |
| user `graphical-session.target.wants` | `erhai-speaker-rotation.service` |

Trigger-only (deliberately **not** enabled; started by udev / drop-ins, as upstream):
`erhai-sensors-rpcd.service` + `erhai-sensors-gate.service` (81-erhai-sensors.rules
`SYSTEMD_WANTS`), `iio-sensor-proxy.service` (80/81 udev rules), `tablet-charge-behaviour.service`
(81-tablet-charge-behaviour.rules), `tablet-charge-idle.service` (GSD Power target
drop-in), `tablet-fcitx5.service` (gnome-session target drop-in), `erhai-power-key@`
(not ported). `tuned.service`, `tuned-ppd.service`, `bluetooth.service`, `gdm3`,
`NetworkManager`, `upower` are enabled by the base rootfs build (upower to be enabled by
rootfs-builder; see §8).

`systemd-analyze verify` / unit binary audit results are in §9.

---

## 7. Installation

### 7.1 Recommended: `build/overlay/install-overlay.sh`

```
sudo build/overlay/install-overlay.sh --root build/debian-rootfs
# or, if the payload was already copied with cp -a / apply-overlay.sh:
sudo build/overlay/install-overlay.sh --root build/debian-rootfs --post-only
# read-only checks:
build/overlay/install-overlay.sh --root build/debian-rootfs --verify-only
```

It is idempotent and refuses to run against `/` or the overlay itself. It:

1. Extracts the payload with `tar --owner=0 --group=0` when root (overlay files land
   root:root; **base `/etc`/`/usr` ownerships such as `root:shadow`, `root:ssl-cert` and
   setuid bits are not touched**). As non-root it warns that ownership needs fixing.
2. Selects the camera IPA variant for the installed libcamera (Adjust for 0.7/0.8, Lut
   for 0.4-only).
3. Creates `/var/lib/erhai`, `/var/lib/erhai/audio`, `/var/lib/tablet-charge` (0700),
   `/var/lib/erhai/sensors` (0750), runs `systemd-sysusers --root` (`fastrpc`),
   `systemd-tmpfiles --root --create erhai-sensors.conf`.
4. Runs `glib-compile-schemas <rootfs>/usr/share/glib-2.0/schemas` and
   `systemd-hwdb --root=<rootfs> update`; optionally `update-desktop-database`.
5. Verifies: critical payload, 1560 modules, firmware count, symlink-escape audit, ELF
   NEEDED + versioned symbol needs against the target rootfs, systemd unit binaries,
   compiled schemas, hwdb keymap, optional `vainfo` probe. Exit non-zero on failures
   (use `--allow-missing` for a partially built rootfs).

`--no-firmware` / `--no-modules` skip the big copies; `--dry-run` prints the plan.

### 7.2 Rootfs-builder's `build/rootfs-work/apply-overlay.sh`

Runs the equivalent post-merge steps (ldconfig, sysusers, tmpfiles,
glib-compile-schemas, systemd-hwdb, update-desktop-database, enable `[Install]` units)
and copies with `tar --no-same-owner`. Because the overlay already contains the wants
symlinks and has no `[Install]`-bearing un-enabled units, both paths converge; the only
post-merge steps that must not be skipped are **`glib-compile-schemas`** and
**`systemd-hwdb update`** (plus sysusers/tmpfiles where available; boot retries them).

### 7.3 Ownership / modes / symlink audit

- Overlay tree: files 644 (scripts and the Iris driver 755), dirs 755, `install-overlay.sh`
  755; firmware/modules files 644 as in the Ubuntu tree (all 5703 files in those trees
  are 644). No world-writable payload entries.
- Overlay tree is owned `root:root` (lead requirement); `install-overlay.sh` forces
  `0:0` in the archive when run as root. `rootfs-builder`'s `tar --no-same-owner` also
  produces root:root.
- Symlink audit: 2543 symlinks in the overlay; 2529 relative (firmware, camera alias,
  ALSA UCM, module dirs) and 14 absolute. The 11 absolute systemd wants symlinks point
  to `/usr/lib/systemd/...`; the 3 erhai-sensors symlinks point to
  `/var/lib/erhai/sensors/...` (inside the rootfs; runtime targets created by the
  importer). **No symlink escapes the rootfs.** The full rootfs audit is in §9.

---

## 8. Extra Debian packages needed

Base package list from rootfs-builder covers almost everything. Required additions:

| Package | Why | Status |
|---|---|---|
| **`upower`** | GNOME Shell battery/power UI and `charge-indicator@tablet-linux` subscribe to `org.freedesktop.UPower` (`OnBattery`); `gnome-core` with `--no-install-recommends` only pulls `gir1.2-upowerglib-1.0` and `libupower-glib3`, not the daemon. Debian upower 1.90.9-1 also implements `CHARGE_LIMIT` (`80-erhai-charge-limit.rules`) and the `charge_control_{start,end}_threshold` handling. | **resolved**: installed in the base (1.90.9-1) and `upower.service` enabled at `graphical.target` (verified in merged tree) |

Optional (only if wanted; units are inert otherwise):

| Package | Effect |
|---|---|
| `fcitx5` (+ frontends, e.g. `fcitx5-frontend-gtk3`, `fcitx5-frontend-gtk4`, `fcitx5-chinese-addons`) | activates `tablet-fcitx5.service`; `kimpanel@kde.org` then draws candidates |
| `im-config` | lets `tablet-input-method` honour `run_im fcitx5`/other choices (otherwise it falls back to "fcitx5 installed") |

Confirmed **not** needed by any overlay script/unit: `jq`, `psutil`, `ethtool` (pulled by
tuned anyway), `python3-yaml`, `evtest`, `libssc` (bundled), `gnome-control-center` patches,
`gnome-shell-extension-*`, `arp-scan`/`nmap`, `flash-kernel`, `snapd`, `power-profiles-daemon`
(must remain absent; `tuned-ppd` provides the virtual package), `libcasilda`,
`qcom-npu-runtime`.

Dependency map for the custom binaries/scripts (all present in the base):

- sensors: `libqmi-glib5`, `libqrtr-glib0`, `libprotobuf-c1`, `libglib2.0-0t64`,
  `libgudev-1.0-0`, `libpolkit-gobject-1-0`, `iio-sensor-proxy`, `systemd`, `udev`,
  `python3`, `python3-gi`, `python3-pyudev`, `bluez`.
- audio: `pipewire` (1.6.9 backports), `pipewire-bin`, `pipewire-pulse`, `wireplumber`
  (0.5.12 backports), `alsa-ucm-conf`, `alsa-utils`, `python3-gi`, `systemd`, `gdm3`/GNOME
  session (Mutter DisplayConfig).
- device support: `tuned`, `tuned-ppd`, `systemd-zram-generator`, `python3`,
  `python3-gi`, `python3-pyudev`, `python3-numpy`, `python3-gst-1.0`, `gir1.2-gtk-4.0`,
  `gir1.2-glib-2.0`, `gstreamer1.0-libcamera`, `gstreamer1.0-gtk4`,
  `gstreamer1.0-plugins-good`, `gstreamer1.0-plugins-bad`, `gstreamer1.0-libav`,
  `bluez`, `network-manager`, `libglib2.0-bin`, `pkexec`, `polkitd`, `chrony`,
  `udisks2` (via gnome-disk-utility), `libinput10`, `gdm3`, `gnome-settings-daemon`,
  `gnome-shell`, `firefox-esr`, `upower` (added), `libva2`/`libva-drm2`/`libegl1`/
  `libgles2`/`libgbm1`/`libdrm2`/`libstdc++6` (iris driver + Firefox).
- camera: `libcamera0.8` + `libcamera-ipa` 0.8 + `gstreamer1.0-libcamera` (backports);
  `libcamera0.7` from backports is present for PipeWire's libcamera SPA (see §10).
- `libcamera-ipa` / `gstreamer1.0-libcamera` from trixie 0.4.0 would **not** work with
  the `Adjust` YAMLs; the backports 0.7.1/0.8.0 set in the base is required.

---

## 9. Verification

### 9.1 Static checks done in this workspace

| Check | Result |
|---|---|
| Modules verbatim | `diff -rq` empty; 1560 `.ko`; 1563/1563 `modules.json` hashes match; vermagic recorded |
| Firmware verbatim | `diff -rq` empty except the 2 excluded base-managed `regulatory.db*` files; 4129 files + 2527 symlinks; 763 MiB; sample SHA256 recorded |
| `modules.alias` / DTS compatible audit | all erhai device modules either built-in or aliased; no modules-load.d needed |
| Script syntax | 12 Python scripts `py_compile` OK; 6 shell scripts `sh -n`/`bash -n` OK; JSON/YAML parse OK |
| Schema compile | merged GNOME 48 schemas + overlay overrides compile with `glib-compile-schemas --strict` (0 warnings); `gsettings` reads `enabled-extensions`, `favorite-apps`, `lock-enabled`, sleep timeout/type |
| GNOME 48 API review | `erhai-torch` patched param verified against GNOME 48 `ui/quickSettings.js`; `charge-indicator` APIs verified against `panelMenu.js`/`popupMenu.js`/`screenShield.js` in Debian `libshell-16.so`; `osk-tablet` rejected |
| Extension metadata | `erhai-torch`: `["48","49","50","51"]`; `charge-indicator`: `["48","49","50"]`; `kimpanel`: `["48","49","50"]` |
| ELF NEEDED/symbols | **verified against the Debian 13 arm64 base rootfs**: 6/6 custom ELF binaries, all NEEDED sonames found, 0 unresolved symbols by name, all versioned needs (GLIBC ≤ 2.38, GLIBCXX ≤ 3.4.30, CXXABI ≤ 1.3.13, GCC_3.0, LIBPROTOBUF_C_1.0.0, LIBSSC_0.4.0) present in target libs — see §9.2 |
| libva loader | **verified under qemu-user with Debian libva 2.22.0**: `VA-API version 1.22.0` → `Trying to open …/v4l2_drv_video.so` → `Found init function __vaDriverInit_1_0` → driver's real init runs (`iris: no /dev/video* node…`); `msm_drv_video.so` alias works too — see §9.2 |
| Unit binary audit | all `ExecStart/ExecStop/ExecCondition` paths resolve in overlay/base except `/dev/erhai-sensors-fastrpc` (runtime udev symlink) and `/usr/bin/fcitx5` (optional, ConditionPathExists) |
| Symlink audit | no symlink escapes the rootfs (overlay: 2543 links; 14 absolute, all inside) |
| Ubuntu-only keyword scan | only comments/documentation mention Ubuntu/snap/piano/gunyah; no residual functional references or binaries |
| Sizes/modes | overlay 871 MiB; payload 290 files/9.6 MiB; files 644/755, dirs 755; no world-writable; owned root:root |
| Base rootfs (assembled) | see §9.2 |

### 9.2 Base-rootfs checks (arm64 Debian 13)

The base rootfs (`build/debian-rootfs`, built by rootfs-builder) was used as the
target for ABI checks from the moment its libraries were installed; the final merged
tree is verified after the overlay is applied (see §9.3).

**ELF / symbol check against the arm64 rootfs** — `build/driver-work/verify-elf-arm64.py`
(log: `build/driver-work/elf-verify-arm64.log`): 6 binaries, **0 failures**:

| Binary | NEEDED resolved | Undefined symbols | Unresolved by name | Versioned needs |
|---|---|---|---|---|
| `usr/lib/erhai/sensors/bin/hexagonrpcd` | 2/2 | 63 | 0 | GLIBC 2.17, 2.33, 2.34 |
| `usr/lib/erhai/sensors/bin/ssccli` | 6/6 | 50 | 0 | GLIBC 2.17, 2.34; LIBPROTOBUF_C_1.0.0; LIBSSC_0.4.0 |
| `usr/lib/erhai/sensors/libexec/iio-sensor-proxy` | 8/8 | 183 | 0 | GLIBC 2.17, 2.34, 2.38; LIBSSC_0.4.0 |
| `usr/lib/erhai/sensors/lib/libssc.so.2` | 8/8 | 121 | 0 | GLIBC 2.17; LIBPROTOBUF_C_1.0.0 |
| `usr/lib/erhai/sensors/lib/libhexagonrpc.so.0.5` | 1/1 | 17 | 0 | GLIBC 2.17, 2.38 |
| `usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so` | 7/7 | 151 | 0 | GLIBC 2.17…2.38; GLIBCXX 3.4…3.4.30; CXXABI 1.3…1.3.13; GCC_3.0 |

Resolved targets include base `libc.so.6`, `libm.so.6`, `libstdc++.so.6`,
`libgcc_s.so.1`, `libglib-2.0.so.0`, `libgobject-2.0.so.0`, `libgio-2.0.so.0`,
`libgudev-1.0.so.0`, `libpolkit-gobject-1.so.0`, `libqmi-glib.so.5`,
`libqrtr-glib.so.0`, `libprotobuf-c.so.1`, `libdrm.so.2`, `libEGL.so.1`,
`libGLESv2.so.2`, `libgbm.so.1`, and the overlay's own `libssc.so.2`/`libhexagonrpc.so.0.5`.

**libva 2.22 loader test** — `build/driver-work/iris-va-libva222-test.log`

`driver-work/va-test/va_test` (a tiny arm64 probe built with `aarch64-linux-gnu-gcc`)
dlopens the base rootfs' `libva.so.2` + `libva-drm.so.2`, opens `/dev/dri/renderD128`
and calls `vaGetDisplayDRM` + `vaInitialize` under `qemu-aarch64 -L <base-rootfs sysroot>`
with `LIBVA_DRIVERS_PATH=build/overlay/usr/lib/aarch64-linux-gnu/dri`:

```
libva info: VA-API version 1.22.0
libva info: User environment variable requested driver 'v4l2'
libva info: Trying to open overlay/usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so
libva info: Found init function __vaDriverInit_1_0
libva error: iris: no /dev/video* node reports iris_driver with a compressed OUTPUT format
libva error: overlay/usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so init failed
libva info: va_openDriver() returns 1
```

Same result with `LIBVA_DRIVER_NAME=msm` through the `msm_drv_video.so` symlink. The
only error is the expected absence of iris V4L2 nodes on this amd64 host; libva 2.22
(VA-API 1.22) opened the driver and resolved/called the real init via the
`__vaDriverInit_1_0` alias. `libva` 2.23 is **not** required.

**Schema compile** — merging the overlay `*.xml`/`*.override` with Debian 13 GNOME 48.1
schemas (host) and running `glib-compile-schemas --strict` produced **0 warnings**;
the compiled database contains `org.gnome.shell.extensions.tablet-charge`,
`org.gnome.shell.extensions.kimpanel`, `erhai-torch@erhai.local`,
`charge-indicator@tablet-linux`; `gsettings` reports
`enabled-extensions=['erhai-torch@erhai.local','charge-indicator@tablet-linux']`,
`favorite-apps=[firefox-esr.desktop, org.gnome.Nautilus.desktop, org.gnome.Terminal.desktop, org.gnome.Console.desktop, io.github.erhai.FocusCamera.desktop, org.gnome.Calculator.desktop, org.gnome.TextEditor.desktop, org.gnome.Software.desktop, org.gnome.Yelp.desktop]`,
`lock-enabled=true`, `sleep-inactive-ac-timeout=900`, `sleep-inactive-ac-type='suspend'`.

**hwdb compile** — `systemd-hwdb --root=<tmp> update` with
`99-erhai-pogo-esc.hwdb`: exit 0, produced `etc/udev/hwdb.bin`. Verification must
**query** the compiled database (`systemd-hwdb --root=… query 'evdev:name:OnePlus Pad 2
Pro Keyboard Consumer Control:*'` → `ID_INPUT_KEYBOARD=1` + `KEYBOARD_KEY_c0224=esc`):
grepping `strings hwdb.bin` is a false negative because the keys/values are
trie-compressed (observed on the merged tree; `install-overlay.sh` now queries).

**Unit binary audit** — all `ExecStart`/`ExecStop`/`ExecCondition`/`BindReadOnlyPaths`
paths in overlay units resolve in overlay+base except two expected optional/runtime
ones: `/dev/erhai-sensors-fastrpc` (created by 81-erhai-sensors.rules at runtime) and
`/usr/bin/fcitx5` (optional; `ConditionPathExists`). Base rootfs units were not
included in this audit (Debian's own rc-local/quotaon reference optional binaries).

**Overlay tree audit** — `install-overlay.sh --verify-only --allow-missing` on the
un-overlaid base correctly reports the payload as not yet installed; the symlink audit
passes both for the overlay tree and the base rootfs (no escape; mount points
`/proc`, `/sys`, `/dev`, `/run` pruned). Final overlay tree: owned **root:root**
(0 non-root entries), all 961 directories 755, 5972 files 644 + 23 files 755 (scripts
and Iris driver), 2543 symlinks (14 absolute, all pointing inside the rootfs:
`/usr/lib/systemd/...` ×11, `/var/lib/erhai/sensors/...` ×3), no world-writable regular
files/dirs. `install-overlay.sh` is 755, root:root, and is excluded from the rootfs
copy.

### 9.3 Merged-tree verification (copy test + lead-applied `build/debian-rootfs`)

Two independent runs were made after the base rootfs was verified (1218 packages,
`rootfs-work/logs/verify.log`: PASS=236 FAIL=0 WARN=1):

1. **Copy test** — `build/driver-work/merged-checks.sh` `cp -a`d the base (4.2 GiB) to
   `build/driver-work/merged-rootfs` (never touching `build/debian-rootfs`), ran
   `build/overlay/install-overlay.sh --root <copy>` (with lead's `libcamera_versions`
   fix in place), then checked schemas, hwdb, units, payload, ELF and `vainfo`.
   Result: `install-overlay` rc=0; full run log `build/driver-work/merged-verify.log`
   (0 failures; its 2 warnings were the hwdb-strings and chroot-`vainfo` false
   negatives fixed below). Re-running `--verify-only` on the copy with the updated
   checks: **0 failures, 0 warnings, 10 checks** (`merged-copy-verify.log`).
   Read-only inspection on the copy: schemas/favorites/enabled-extensions, hwdb
   query, 1560 modules, 4133+2529 firmware entries, `regulatory.db` alternatives
   intact, 6/6 ELF, `systemd-analyze verify` rc=0, merged `vainfo` resolving
   `__vaDriverInit_1_0`.
2. **Lead-applied merged tree** — lead ran `install-overlay.sh` on
   `build/debian-rootfs`; read-only re-verification:
   `install-overlay.sh --root build/debian-rootfs --verify-only` →
   **0 failures, 0 warnings, 10 checks** (`build/driver-work/merged-actual-verify.log`);
   full read-only inspection in `build/driver-work/merged-actual-inspect.log`.

Merged-tree results (`build/debian-rootfs`):

| Check | Result |
|---|---|
| Overlay applied | `overlay-apply.log`: payload copied, post-merge steps ran, rc=0; no `/install-overlay.sh` in rootfs |
| Kernel modules | 1560 `.ko`, 14 index files; ELF check 6/6 binaries, 0 unresolved symbols, all versioned needs satisfied |
| Firmware | 4133 regular files + 2529 symlinks = overlay 4129/2527 + base `wireless-regdb` 4/2; `regulatory.db -> /etc/alternatives/regulatory.db -> /lib/firmware/regulatory.db-debian` (6348 B); Ubuntu's 6308 B `regulatory.db` not present |
| Camera IPA | `ipa/simple/{sc1300cs,sc820cs}.yaml` and `ipa/softisp/{sc1300cs,sc820cs}.yaml` all `- Adjust:` (0.7.1/0.8.0); see fixes below |
| Systemd units | `systemctl --root` enabled: erhai-physical-platform, erhai-chassis, erhai-cover, erhai-pen, erhai-wifi-address-generate, erhai-bt-address, erhai-bt-address-generate, erhai-sensors-sleep, tablet-charge-events, tablet-charge-sample.timer; `upower`, `tuned`, `tuned-ppd`, `bluetooth`, `NetworkManager`, `gdm3` enabled by base. Trigger units `erhai-sensors-rpcd`/`erhai-sensors-gate`/`tablet-charge-behaviour` are `static`; user `erhai-speaker-rotation.service` wanted by `graphical-session.target`; user `tablet-charge-idle.service`/`tablet-fcitx5.service` installed |
| `systemd-analyze verify` | `--man=no --root=build/debian-rootfs` over all 14 erhai/tablet system units: **rc=0, no output** |
| GLib schemas | `gschemas.compiled` (146 KB) contains extension schemas and overrides; `gsettings` on the merged DB: `enabled-extensions=['erhai-torch@erhai.local','charge-indicator@tablet-linux']`, Debian favorites list, `lock-enabled=true`, sleep AC timeout 900 / type `'suspend'`, tablet-charge `show-on-battery=false` |
| hwdb | `systemd-hwdb --root=… query` for the cover consumer-control name, the COOSTART name and `b0005v22D9p3869` returns `ID_INPUT_KEYBOARD=1`, `KEYBOARD_KEY_c0224=esc` |
| GNOME extensions | metadata: `erhai-torch` `['48','49','50','51']`, `charge-indicator` `['48','49','50']`, `kimpanel` `['48','49','50']` |
| fastrpc / state dirs | `fastrpc` uid/gid 986 in `/etc/passwd`+`/etc/group`; `/var/lib/erhai` 0755, `/var/lib/erhai/audio` 0755, `/var/lib/tablet-charge` 0700, `/var/lib/erhai/sensors` 0750 |
| `vainfo` (merged rootfs, qemu) | `VA-API version 1.22.0` → `Trying to open /usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so` → `Found init function __vaDriverInit_1_0` → `iris: no /dev/video* node…` (expected on amd64 host); `msm_drv_video.so` alias likewise; evidence `iris-va-libva222-test.log` |

**Fixes found during merged testing (all applied):**

1. `install-overlay.sh` `libcamera_versions()` originally parsed `libcamera.so.0.7` as
   `7` and therefore mis-selected the Lut (0.4) variant on the 0.7.1/0.8.0 base; lead
   fixed it to `v=0.${f##*.so.0.}` (now `0.7/0.8 → Adjust`), and restored the
   `- Adjust:` YAMLs in `ipa/simple` on the already-applied rootfs. Overlay payload
   itself always had `Adjust` in both dirs; the Lut variant only exists in
   `build/driver-work/libcamera-0.4/` and is only selected on a 0.4-only rootfs.
2. `verify()` hwdb check used `strings hwdb.bin` and warned falsely (trie-compressed
   data); changed to `systemd-hwdb --root=… query` (see §9.2/§9.3).
3. `verify()` `vainfo` check used `chroot` without a display/device and therefore
   always failed before loading the driver; changed to a qemu sysroot mapping the
   rootfs + `/dev` and `vainfo --display drm --device /dev/dri/renderD128`, treating
   `Found init function __vaDriverInit_1_0` as pass and the missing iris V4L2 nodes as
   expected. `merged-checks.sh` performed the same probe.
4. `regulatory.db`/`.p7s` removed from the overlay to preserve the base's newer Debian
   `wireless-regdb` `/etc/alternatives` symlinks (rootfs-builder dry-run finding);
   `install-overlay.sh` warns if the base database is missing.
5. Ownership: copy is done with `tar --owner=0 --group=0` when root (or
   `--no-same-owner` for non-root) — no `chown -R /etc /usr`, so base ownerships
   (`root:shadow`, `root:ssl-cert`, setuid) are preserved.

**One nit in the current merged tree:** `/var/lib/erhai/sensors` is `0750 root:root`
(0:0) after lead's apply, while the copy installed by `install-overlay.sh` ended as
`root:fastrpc` (0:986). The boot-time `systemd-tmpfiles-setup.service` applies
`usr/lib/tmpfiles.d/erhai-sensors.conf` (`d /var/lib/erhai/sensors 0750 root fastrpc -`)
and sets `root:fastrpc` (verified: `systemd-tmpfiles --root` resolves `fastrpc` from
the target `/etc/passwd` and sets 0:986 in a temp root); `erhai-sensors-import-registry`
also creates the subdirectories owned `root:fastrpc`. To fix it in the delivered tree
without waiting for first boot: `sudo systemd-tmpfiles --root=build/debian-rootfs
--create erhai-sensors.conf`. Not run by the driver-port agent (lead asked not to
modify the merged rootfs further).

---

## 10. Known gaps, risks and on-device checks

1. **Sensor registry import is mandatory for sensors.** Run on the tablet:
   `sudo erhai-sensors-import-registry /path/to/persist-sensors-copy [--socinfo /path/to/soc0-copy]`
   (from Android persist `/mnt/vendor/persist/sensors` and `/sys/devices/soc0`), then
   reboot. Until then the stack is intentionally inactive. Verify after reboot:
   `systemctl status erhai-sensors-rpcd.service erhai-sensors-gate.service iio-sensor-proxy.service`,
   `cat /run/erhai-sensors/accel-gate.result`, `ssccli --sensor=accelerometer --timeout=5`,
   `monitor-sensor` (shipped by Debian's `iio-sensor-proxy`), or
   `busctl introspect net.hadess.SensorProxy /net/hadess/SensorProxy`.
2. **PipeWire camera portal (libcamera 0.7.1 without a 0.7 IPA).** GStreamer
   `libcamerasrc` 0.8.0 + `libcamera-ipa` 0.8.0 is the supported camera path
   (`erhai-focus-camera`, GStreamer). `libspa-0.2-libcamera` links libcamera 0.7.1; Debian
   trixie-backports has no `libcamera-ipa` 0.7.1 (`libcamera0.7` package ships no IPA
   module), so the PipeWire/libcamera camera provider (used by GNOME's camera portal) may
   fail to get an IPA. Mitigation options: use GStreamer-based camera apps; or obtain/build
   libcamera 0.7.1's `ipa_soft_simple.so`; or wait for a Debian package that matches
   libcamera0.7 with its IPA. Not tested on device.
3. **Iris VA-API with libva 2.22.** Loadable per static analysis; `vainfo` under qemu is
   in §9.2. On device verify:
   `vainfo` (LIBVA_DRIVER_NAME=v4l2 or default msm), `gst-inspect-1.0 vah264dec`,
   `GST_DEBUG=3 gst-launch-1.0 ...` and Firefox `about:support` (VA-API status). If the
   driver initializes but decode fails, that is a vendor/kernel-driver issue outside
   libva ABI; the `libva2` version is not the blocker.
4. **GNOME 48 extension runtime.** `erhai-torch` and `charge-indicator` were reviewed and
   patched against GNOME 48 source but have not run in a live GNOME 48 session here.
   On device check `gnome-extensions list --enabled`, `journalctl --user -b -u org.gnome.Shell@wayland`
   for extension errors, and the Quick Settings torch slider / charging panel.
   `erhai-torch` writes LEDs through logind `Session.SetBrightness('leds', …)` (systemd 257
   supports the `leds` subsystem).
5. **Power button.** Ubunt's erhai config sets `power-button-action='lock'`; GNOME 48's
   enum has no `lock`. Debian default (tablet → suspend) applies; logind ignores
   `HandlePowerKey` so GSD owns it. Locking on power needs GNOME 49/50.
6. **WirePlumber speaker gain clamp**: now matches node.name only (0.5.12 lacks
   `alsa.card_name` for node rule matching). Verify `wpctl inspect @DEFAULT_AUDIO_SINK@`
   shows `channelmix.max-volume = 1.0` on `alsa_output...HiFi__Speaker__sink` after
   playing to the speakers.
7. **erhai-speaker-rotation**: depends on GNOME Mutter `DisplayConfig.GetCurrentState`
   and PipeWire node names; check `systemctl --user status erhai-speaker-rotation` and
   rotate the tablet, then `pw-dump` the `erhai-speaker-rotation-input` node gains.
8. **Audio safety**: as upstream documents, the vendor DSP speaker protection is absent;
   amplifier ACF + software clamp are not a speaker protection model. Keep GNOME
   over-amplification off; the UCM sets amps to -2.5 dB and DSP stream gain 8192 (Q13 unity).
9. **UCM/pipewire on 1.6.9 + WirePlumber 0.5.12**: not runtime-tested; if the speaker
   profile is missing check `alsactl init`/`alsaucm -c OnePlus-Pad-2-Pro list` (needs
   `alsa-ucm-conf` and the kernel ASoC card), `wpctl status`, `journalctl --user -b -u wireplumber`.
10. **Charge/power**: `tablet-charge-*` expects `qcom-battmgr-bat`/`qcom-battmgr-usb`
    and `charge_behaviour`/`charge_contract` sysfs; check
    `tablet-charge-display --on-battery`, `erhai-audio-speaker status` unrelated, and
    the charge-indicator panel. UPower 1.90.9 supports `CHARGE_LIMIT` 75/80.
11. **NPU**: only DSP firmware + conf; no runtime. Not needed for normal tablet use.
12. **GDM dconf**: `ambient-enabled=false` is applied if GDM compiles
    `/usr/share/gdm/dconf` at start (Debian gdm3 does; verify the greeter brightness
    behaviour). `ambient-brightness-curve` (stock ROM curve) is not applied on GNOME 48.
13. **Firefox ESR VA-API**: prefs installed; `media.ffmpeg.vaapi.enabled` is legacy in
    ESR 153 and harmless. Verify `about:support` → VA-API / hardware decode and
    `MOZ_LOG`/`about:config` on device; Debian ESR may also need its sandbox/VA-API
    defaults adjusted.
14. **BT/WiFi identity**: first boot derives `/var/lib/erhai/{bt-address,wifi-address}`
    from the UFS serial (or machine-id fallback). Verify
    `erhai-bt-address --show`, `erhai-wifi-address --show`, `bluetoothctl show`,
    `ip link show wlan0`. Do not ship/copy those files between units.
15. **Ubuntu-patched GNOME 50 components not used**: Ubuntu's g-c-c/gsd/mutter/ibus
    patches (port-author, GNOME 50 power button lock, GSD ambient curve, OSK tablet
    behaviour) are not in Debian 48; corresponding Ubuntu-only files were skipped.
16. **Boot/initramfs**: overlay has no initramfs/boot images. The boot/Skyward
    workstream keeps the original Ubuntu `vendor_boot` unchanged (it carries the 94
    early firmware files the first-stage drivers need) and a custom initramfs loads
    `dm-mod.ko` before the Skyward map; the overlay's `/usr/lib/modules` +
    `/usr/lib/firmware` cover post-initramfs udev/module loading and the full runtime
    firmware set. The kernel bytes are the provided Ubuntu kernel, unchanged.
17. **`insmod`/`modprobe` signing**: Ubuntu modules are signed by the provided kernel's
    key and the kernel has `CONFIG_MODULE_SIG` (not `FORCE`); no signing changes needed.
18. **UDISKS rule**: depends on `udisks2` (via gnome-disk-utility) and
    `ID_PART_ENTRY_TYPE` from `60-persistent-storage.rules`; verify Android/firmware
    partitions are hidden from Files (expected: only Linux partitions shown).
19. **`erhai-physical-platform`**: requires the tablet's DTB model/chassis and Gunyah
    hypervisor node; on the target kernel the `/sys/firmware/devicetree/base/model`
    contains `erhai`/`OnePlus Pad 2 Pro` and chassis-type `tablet`. Verify
    `systemd-detect-virt --vm` reports none and `systemctl show -p Virtualization` is
    empty after boot.

### On-device smoke test sequence (suggested)

```sh
# identity / boot
systemctl is-enabled erhai-physical-platform erhai-chassis erhai-cover erhai-pen \
  erhai-wifi-address-generate erhai-bt-address erhai-bt-address-generate \
  erhai-sensors-sleep tablet-charge-events tablet-charge-sample.timer
systemctl status erhai-physical-platform erhai-chassis erhai-bt-address erhai-wifi-address-generate
erhai-bt-address --show; erhai-wifi-address --show; hostnamectl

# sensors (after registry import + reboot)
erhai-sensors-import-registry <persist-sensors-copy> [--socinfo <soc0-copy>]
systemctl status erhai-sensors-rpcd erhai-sensors-gate iio-sensor-proxy
cat /run/erhai-sensors/accel-gate.result
ssccli --sensor=accelerometer --timeout=5
erhai-sensors-ssc-delivery status

# audio
alsaucm -c OnePlus-Pad-2-Pro list
systemctl --user status erhai-speaker-rotation
wpctl status; wpctl inspect @DEFAULT_AUDIO_SINK@ | grep -i channelmix
erhai-audio-speaker status   # speaker route/amps/default sink

# video / camera
vainfo; gst-inspect-1.0 vah264dec | head
gst-launch-1.0 libcamerasrc camera-name=... ! videoconvert ! fakesink   # or run FocusCamera
ls /usr/share/libcamera/ipa/softisp/ /usr/share/libcamera/ipa/simple/

# extensions / GNOME
gnome-extensions list --enabled
gsettings get org.gnome.shell enabled-extensions
gsettings get org.gnome.shell favorite-apps
```

---

## 11. Evidence / reproduction

- `build/driver-work/kernel-ubuntu.config` — kernel config extracted from the Ubuntu kernel image (`build/inspect/kernel`, IKCONFIG gzip at offset 23823472; sha256 `ff04c30d…`).
- `build/driver-work/overlay-payload-files.txt` — 305 payload entries (type + path).
- `build/driver-work/firmware-diff.txt` — `diff -rq` Ubuntu vs overlay firmware (empty, exit 0).
- `build/driver-work/copy-modules.log`, `copy-firmware.log` — copy transcripts.
- `build/driver-work/libcamera-0.4/usr/share/libcamera/ipa/simple/*.yaml` — Lut variant.
- `build/driver-work/materialize.sh` — reproducible payload assembly (copies + enablement symlinks); patches are applied on top of it.
- `build/driver-work/merged-checks.sh` — copy-based merged-tree test (cp -a base → apply → verify); `merged-verify.log`, `merged-copy-verify.log`.
- `build/driver-work/merged-actual-inspect.log`, `merged-actual-verify.log` — read-only inspection + `--verify-only` of the lead-applied `build/debian-rootfs`.
- `build/driver-work/verify-elf-arm64.py`, `elf-verify-arm64.log` — arm64 NEEDED/symbol/version check.
- `build/driver-work/va-test/va_test.c` (+ built `va_test`) — arm64 libva loader probe; log `iris-va-libva222-test.log`.
- `build/driver-work/iris-src/` — extracted `erhai-iris-vaapi` corresponding source (`qualcomm-iris-vaapi-4125b11` + erhai-integration patches) used for the libva 2.22 analysis.
- `build/overlay/install-overlay.sh` — installer + verifier (run `--help`).
- Source references: `build/ubuntu-rootfs/var/lib/dpkg/info/erhai-*.list`, `build/ubuntu-rootfs/usr/lib/erhai/boot/<release>/{meta.json,modules.json,SHA256SUMS}`, `build/mainline-src/packaging/*` (control/postinst/tree), `build/mainline-src/docs/*.md` (speakers, power modes, sensors), kernel DTS `build/linux-sm8750/arch/arm64/boot/dts/qcom/sm8750-erhai.dts` (+ `sm8750.dtsi`), Debian packages `gdm3`, `firefox-esr`, `gnome-shell-common`/`gnome-shell`, `gnome-settings-daemon`, `iio-sensor-proxy`, `tuned`, `tuned-ppd`, `systemd-zram-generator`, `libcamera-0.4.0/0.7.1/0.8.0`, `libva-2.22.0`, `wireplumber-0.5.12` sources downloaded to `/tmp` for comparison (not part of the repo).
- No device was touched; all hardware tests are listed for the owner in §10.

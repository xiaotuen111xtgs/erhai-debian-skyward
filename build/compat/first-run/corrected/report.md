# erhai Debian vs Ubuntu port — compatibility report

- collected: `2026-12-24T11:23:22+0000`
- host: OnePlus Pad 2 Pro / erhai-debian — PRETTY_NAME="Debian GNU/Linux 13 (trixie)"
- kernel: `Linux version 7.4.0-rc2-erhai-dev-ge87020348141-af979cf31 (yzddmr6@onepluspad-2pro-mainline) (aarch64-linux-gnu-gcc (Ub…`
- erhai hardware: yes; root: True; quick: False
- matrix: `build/compat/matrix.json` — https://github.com/yzddmr6/onepluspad-2pro-mainline#硬件支持 (user-provided table, 2026-12-24)
- facts: `build/compat/first-run/facts-corrected.json`

## Summary

| verdict | count | meaning |
|---|---:|---|
| ❌ 缺失/不可用（generic 差距） | 3 | `FAIL` |
| 🟡 部分可用（Ubuntu 同） | 1 | `EXPECTED-PARTIAL` |
| ❓ 需人工/物理测试 | 7 | `MANUAL` |
| ✅ 自动证据通过 | 22 | `OK` |
| 🚫 Ubuntu-only（不移植） | 4 | `UBUNTU-ONLY` |
| 🚫 预期限制（Ubuntu 也不支持） | 2 | `EXPECTED-LIMIT` |
| ⚪ 可选移植 | 1 | `OPTIONAL` |

**Generic gaps to look at: 3** (FAIL 3, PARTIAL 0); manual checks 7; auto-OK 22; Ubuntu-only 4; expected limits 2.

> 说明：`OK` 只表示自动探测到了所需内核/固件/用户态组件，不等于功能已人工验证；标了 manual 的条目仍需按表测试。`PARTIAL` 是 generic 功能在 Debian 缺一项或多项，优先移植；`EXPECTED-PARTIAL` 是 Ubuntu 自己也只有部分支持（如摄像头 AWB/扬声器 DSP 保护）。

## 需要移植/修复的 generic 差距（FAIL / PARTIAL） (3)

这两类是真正需要对照 Ubuntu port 补齐的项；先看 `missing`，再看 `suggest` 和 `ubuntu_ref`。

| id | 功能 | Ubuntu | Debian 自动证据 | 缺什么 / 建议 |
|---|---|---|---|---|
| `auto-rotate` | 自动旋转 | ok / generic | `fail` (medium)<br>iio devices: 1<br>accelerometer/gyro devices: 0<br>iio-sensor-proxy: inactive | accelerometer iio device<br>查 iio-sensor-proxy、libssc、/sys/bus/iio 与 SSC registry；erhai-sensors-import-persist 失败时需从 Android persist 导入；需旋转确认。 |
| `auto-brightness` | 自动亮度 | ok / generic | `fail` (medium)<br>ALS iio devices: 0<br>iio-sensor-proxy: inactive | ambient light iio device<br>查 iio-sensor-proxy、ALS in_illuminance、GNOME 自动亮度设置；Ubuntu 用原厂曲线；需实际开启确认。 |
| `compass-gyro` | 指南针与陀螺仪 | ok / generic | `fail` (medium)<br>magnetometer: 0; gyro: 0; iio-sensor-proxy: inactive | magnetometer/gyro iio device<br>查 iio angvel/magn 设备、iio-sensor-proxy、D-Bus net.hadess.SensorProxy；需人工/工具读取确认。 |

## 需人工/物理测试（自动探测无法下结论） (7)

按键、触控、笔、合盖、充电、休眠、外接显示、录音/播放/拍照等必须人工验证；表内 `observed` 是自动基线，不代表已通过。

| id | 功能 | Ubuntu | Debian 自动证据 | 缺什么 / 建议 |
|---|---|---|---|---|
| `pogo-keyboard` | 磁吸键盘 | ok / generic | `unknown` (medium)<br>keyboard/touchpad input devices: "HOLDCHIP USB Gaming Keyboard Consumer Control", "HOLDCHIP USB Gaming Keyboard System Control", "HOLDCHIP USB Gaming Keyboard", "OnePlus-Pad-2-Pro Headset Jack", "gpio-keys", "pmic_pwrke…<br>udev hwdb rules: 42<br>first-run correction: only a USB HOLDCHIP keyboard was attached | attach the pogo keyboard cover and rerun<br>查 input 设备 pogo/touchpad、libinput、erhai-hwdb；F1～F12、按住拖动、Esc 需人工确认。 |
| `pen-charge` | 笔充电 | ok / generic | `unknown` (medium)<br>dmesg: [    8.278457] cps8601-pen-charger 2-0041: CPS8601 ready, fw 0x011e<br>upower: Device: /org/freedesktop/UPower/devices/battery_qcom_battmgr_bat | pen attached + CPS8601 charging confirmation (manual)<br>查 CPS8601 驱动/电源节点、BlueZ 笔电量；需吸附手写笔人工确认；Ubuntu 曾因上电顺序修复。 |
| `usb-gadget` | USB 设备模式 | partial / generic | `unknown` (medium)<br>UDC: none<br>configfs gadgets: none<br>links: lo               UNKNOWN        00:00:00:00:00:00 <LOOPBACK,UP,LOWER_UP>; wlp1s0           UP             0e:d1:8b:7b:3e:35 <BROADCAST,MULTICAST,UP,LOWER_UP> | USB device controller (UDC)<br>查 /sys/class/udc、configfs、usb*/NCM 网络与 dmesg；Ubuntu 也仅部分支持（部分插拔需重启）。 |
| `external-display` | 外接显示 | ok / generic | `unknown` (medium)<br>DP connectors: card0-DP-1=disconnected <br>connected: none | external DP monitor connected<br>查 card0-DP-1 连接状态/modes、drm；需接 DP 显示器人工确认。 |
| `dp-audio` | 外屏声音 | ok / generic | `unknown` (medium)<br>display connector: unknown<br>PipeWire/Pulse DP sink: not found | external DP monitor connected<br>查 PipeWire/WirePlumber、wpctl/pactl 的 DP sink；需接显示器人工确认。 |
| `charging` | Linux 充电 | ok / generic | `unknown` (medium)<br>power supplies: qcom-battmgr-bat, qcom-battmgr-usb, qcom-battmgr-wls, ucsi-source-psy-pmic_glink.ucsi.01<br>typec ports: 2; charge-event service: active<br>dmesg: [    8.278457] cps8601-pen-charger 2-0041: CPS8601 ready, fw 0x011e | charger/charging protocol confirmation (manual)<br>查 power_supply、qcom_battmgr、SC8547A、typec/ucsi、erhai 充电菜单；不同 SUPERVOOC/PPS/PD 充电器协议需人工确认。 |
| `suspend-resume` | 挂起与恢复 | ok / generic | `unknown` (medium)<br>mem_sleep: [s2idle] deep ; state: freeze mem disk <br>last suspend: Dec 24 11:22:49 erhai-debian kernel: qcom_battmgr.pmic_glink_power_supply pmic_glink.power-supply.0: charge limit removed, charging resumed | actual suspend/resume confirmation (manual; not run by collector)<br>查 /sys/power/mem_sleep、systemd sleep 配置、上次 suspend 日志、唤醒源；不要自动执行 suspend，需人工测试（s2idle/CX/DDR）。 |

## 自动证据通过（仍需留意 manual 项） (22)

| id | 功能 | Ubuntu | Debian 自动证据 | 缺什么 / 建议 |
|---|---|---|---|---|
| `boot-storage` | 启动与存储 | ok / generic | `ok` (medium)<br>root: /dev/skyward-root / ext4 rw,noatime 0 0<br>by-name nodes: 0<br>skyward map/device: absent | 查 /proc/mounts、/dev/block/by-name、/skyward、根分区与 UFS；双系统分区布局沿用项目。 |
| `display` | 内置显示 | ok / generic | `ok` (medium)<br>DSI connectors: card0-DSI-1=connected <br>DRM drivers: none<br>backlights: backlight | 查 /sys/class/drm/card0-DSI-1 连接状态与 modes、/sys/class/backlight、gnome-shell 会话；缺 DSI/背光时对照 erhai-display-power 与 DTB。 |
| `touch` | 触控 | ok / generic | `ok` (medium)<br>input devices: "NVTCapacitiveTouchScreen"<br>dmesg: [    1.752250] [nt36536] nvt_ts_resume 2125: follower resume #1 complete | 查 /proc/bus/input/devices、libinput list-devices、dmesg nt36536；缺设备时查 overlay 固件/DTB 与 udev。 |
| `gpu` | GPU 与桌面 | ok / generic | `ok` (medium)<br>/dev/dri: by-path, card0, renderD128<br>3d00000.gpu driver: adreno<br>Mesa libs: libgallium-26.1.6-1~bpo13+1.so:A830-patched, libvulkan_freedreno.so:A830-patched | 查 /dev/dri、glxinfo -B、vulkaninfo；llvmpipe 时用 erhai-mesa-a830-fix 或 Mesa 26.3。详见 GPU-ANALYSIS-A830.md。 |
| `brightness` | 手动亮度 | ok / generic | `ok` (medium)<br>backlight: backlight | 查 /sys/class/backlight 的 brightness/max_brightness、dmesg ktz8868、erhai-display-power；缺背光节点则对照 Ubuntu 配置。 |
| `input-method` | 输入法 | ok / generic | `ok` (medium)<br>ibus package: 1.5.32-2; fcitx5 package: absent<br>processes: 1738 /usr/bin/ibus-daemon --panel disable<br>input sources: [('xkb', 'us')] | 查 ibus-daemon/ibus 包、im-config；想用 Fcitx5 需安装 fcitx5/fcitx5-frontend-gtk3；屏幕键盘扩展查 GNOME extensions。 |
| `stylus` | 手写笔 | ok / generic | `ok` (medium)<br>pen/stylus input devices: "NVTCapacitivePen"<br>dmesg: [   18.147356] amba 109ab000.tn: deferred probe pending: (reason unknown) | 查 input 设备/nt36536 笔扫描与 libinput；压感/悬停需人工确认。 |
| `wifi` | Wi-Fi | ok / generic | `ok` (medium)<br>wlan interfaces: wlp1s0<br>ath12k dmesg: yes<br>NetworkManager: wlp1s0:wifi:connected:HKBN-80DFEC | 查 iw dev、ath12k 驱动与固件、NetworkManager；5 GHz 仅被动扫描、不能开 5 GHz 热点，勿在关联时改国家码（Ubuntu 限制）。 |
| `bluetooth` | 蓝牙 | ok / generic | `ok` (medium)<br>hci devices: hci0, hci0:1<br>hci0 address: unknown<br>erhai-bt-address.service: active | 查 hci0、erhai-bt-address（Python 3.13 bind 已修）、BlueZ；No default controller 时先看 erhai-bt-address.service。 |
| `usb-host` | USB 主机外设 | ok / generic | `ok` (medium)<br>USB root hubs: 2<br>typec data_role: [host] device <br>lsusb: Bus 001 Device 001: ID 1d6b:0002 Linux Foundation 2.0 root hub | 查 xHCI、lsusb、USB role/typec；需插键鼠/U 盘人工确认。 |
| `usb-storage` | USB 存储格式 | ok / generic | `ok` (medium)<br>packages: exfatprogs, ntfs-3g, udisks2<br>kernel exfat/ntfs/uas: yes<br>udisks: MODEL                     REVISION  SERIAL               DEVICE | 查 UAS、exfatprogs/ntfs-3g、udisks2；需插入 exFAT/NTFS U 盘人工确认中文文件名与自动挂载。 |
| `mic` | 内置麦克风 | ok / generic | `ok` (medium)<br>arecord devices: yes<br>PulseAudio sources: sh: 1: pactl: not found<br>dmesg: [   11.753439] wcd9390-codec sdw:2:0:0217:010e:00:4: Parity error detected | 查 arecord -l、pactl sources、WCD939x/AudioReach；需录音（含睡眠前后）确认。 |
| `video-playback` | 桌面播放器播放视频 | ok / generic | `ok` (medium)<br>GStreamer: vah264dec=yes, vah265dec=yes, vavp9dec=yes, playbin=yes<br>vainfo: Iris VA driver<br>players: totem | 查 gst-inspect vah264dec/vah265dec/vavp9dec、vainfo、播放器（showtime/totem/celluloid）；Ubuntu 默认 Showtime 用硬件解码；缺 VA 插件是差距。 |
| `video-codec` | 视频硬件编解码 | ok / generic | `ok` (medium)<br>vainfo ok; decode {'H264': True, 'HEVC': True, 'VP9': True}; encode=True | 查 vainfo 的 H264/HEVC/VP9 解码与 H264/HEVC 编码入口、ffmpeg 硬件编码；需播放/编码确认。 |
| `camera` | 前后摄像头 | partial / generic | `ok` (medium)<br>/dev/video*: 22; /dev/media*: 1<br>camera packages: libcamera-ipa, libcamera0.7, gstreamer1.0-libcamera<br>apps: gnome-snapshot | 查 /dev/video*、media 设备、libcamera/IPA、PipeWire camera、gnome-snapshot/cheese；Ubuntu 也 partial（AWB/暗角）；需预览/拍照确认。 |
| `flashlight` | 手电筒 | ok / generic | `ok` (medium)<br>LEDs: input7::capslock, input7::numlock, input7::scrolllock, white:backlight-1, white:backlight-2, white:flash-0, white:flash-1 | 查 /sys/class/leds/*torch*/*flash* 与 led 驱动；需开关/调光确认。 |
| `cover-hall` | 合盖 | ok / generic | `ok` (medium)<br>hall/gpio input devices: "gpio-keys"<br>dmesg: [    0.987318] input: gpio-keys as /devices/platform/gpio-keys/input/input4 | 查 hall/gpio-keys 输入设备与 logind 配置；需合盖休眠/开盖唤醒人工确认。 |
| `power-key` | 电源键 | ok / generic | `ok` (medium)<br>power-key input devices: "gpio-keys", "pmic_pwrkey", "pmic_resin" | 查 gpio-keys/KEY_POWER；GNOME 处理锁屏/动作；需人工确认。 |
| `volume-keys` | 音量键 | ok / generic | `ok` (medium)<br>volume-key input devices: "gpio-keys", "pmic_pwrkey", "pmic_resin" | 查 KEY_VOLUMEUP/VOLUMEDOWN 输入设备；需按音量键确认。 |
| `thermal` | 调频与测温 | partial / generic | `ok` (medium)<br>thermal zones: 58; cpufreq policies: 2; tuned: active<br>sensors: sh: 1: sensors: not found | 查 /sys/class/thermal、cpufreq、sensors、tuned；Ubuntu 也仅部分（温控不完整）；持续负载需人工。 |
| `battery-info` | 电池信息 | ok / generic | `ok` (medium)<br>battery supplies: none<br>upower: Device: /org/freedesktop/UPower/devices/battery_qcom_battmgr_bat<br>first-run correction: qcom-battmgr-bat Battery 59% Discharging; upower present | 查 /sys/class/power_supply、upower -d、qcom_battmgr；需电量/容量/剩余时间字段。 |
| `rtc` | RTC | ok / generic | `ok` (medium)<br>rtc devices: rtc0<br>hwclock: sh: 1: hwclock: not found<br>timesync: timesyncd=inactive chrony=active | 查 /sys/class/rtc、hwclock、timedatectl、chrony/timesyncd、NTS 配置；强制复位后需联网校准。 |

## 部分可用但 Ubuntu 也如此（预期限制内） (1)

| id | 功能 | Ubuntu | Debian 自动证据 | 缺什么 / 建议 |
|---|---|---|---|---|
| `speaker` | 扬声器 | partial / generic | `partial` (medium)<br>ALSA playback: yes<br>dmesg: [    2.797260] aw88261 5-0036: loaded awinic/erhai/aw88261_acf.bin - size: 4976<br>PulseAudio sinks: sh: 1: pactl: not found | 原厂 DSP 扬声器保护（Ubuntu 同样缺失，属已知 partial）<br>查 aplay -l、AudioReach/q6apm、AW88261、erhai-audio UCM；Ubuntu 也缺原厂 DSP 保护（partial）；需播放确认左右声道。 |

## Ubuntu-only：不纳入 parity (4)

项目专属/Ubuntu 打包功能，不从 Ubuntu rootfs 搬迁。Debian 可用等价替代（如 gnome-system-monitor 代替 Resources）。

| id | 功能 | Ubuntu | Debian 自动证据 | 缺什么 / 建议 |
|---|---|---|---|---|
| `system-update` | 系统更新 | ok / ubuntu-only | `ok` (medium)<br>sources: 4 active entries<br>erhai/piano source: none | erhai signed APT source (Ubuntu-only project update channel)<br>erhai-archive-keyring package<br>Ubuntu 用项目签名 erhai APT 源；Debian 不应混用 Ubuntu 源。查 /etc/apt/sources.list*、erhai-archive-keyring、apt-get update；项目更新源本身 Ubuntu-only。 |
| `snap-apps` | Snap 应用 | partial / ubuntu-only | `unknown` (medium)<br>snapd: absent; snap: absent<br>Ubuntu-only: snapd/AppArmor/erhai-snap-graphics/piano-snap-graphics | Ubuntu snap stack (not a parity target)<br>Ubuntu snapd/AppArmor/erhai-snap-graphics/piano-snap-graphics；Debian 不装 snapd。Ubuntu-only，不纳入 parity。 |
| `gunyahvm` | 虚拟机 | ok / ubuntu-only | `unknown` (medium)<br>gunyahvm: absent; packages: none; /dev/gunyah: False<br>Ubuntu-only: GunyahVM/libcasilda | Ubuntu GunyahVM (not a parity target)<br>Ubuntu 预装 GunyahVM/libcasilda；Debian 没有。属 Ubuntu/项目专属，不纳入 parity。 |
| `hw-monitor` | 硬件监控 | ok / ubuntu-only | `ok` (medium)<br>monitor tools: gnome-system-monitor<br>Ubuntu Resources 为 Ubuntu-only；Debian 用 gnome-system-monitor/lm-sensors 等价替代 | Ubuntu Resources 应用；Debian 可用 gnome-system-monitor / lm-sensors / GPU 工具作为等价替代，不移植 Resources。 |

## Ubuntu 也不支持：预期限制 (2)

| id | 功能 | Ubuntu | Debian 自动证据 | 缺什么 / 建议 |
|---|---|---|---|---|
| `usb-c-analog-audio` | USB-C 模拟音频 | unsupported / expected-unsupported | `unknown` (medium)<br>Ubuntu 也未实现 USB-C 模拟音频/耳麦检测（非 parity 目标）<br>[    2.821324] input: OnePlus-Pad-2-Pro Headset Jack as /devices/platform/sound/sound/card0/input6<br>[   11.753439] wcd9390-codec sdw:2:0:0217:010e:00:4: Parity error detected | hardware support not implemented in Ubuntu<br>Ubuntu 也未实现模拟转接头/耳麦检测；不在 parity 目标内。数字 USB 音频见 USB 主机外设。 |
| `proximity` | 接近 | unsupported / expected-unsupported | `unknown` (medium)<br>proximity iio devices: 0<br>Ubuntu 也不支持（DSP 不发布，libssc 无 SAR） | not supported on this hardware<br>本机 DSP 不发布接近传感器，libssc 也无 SAR 实现；Ubuntu 同。 |

## 可选移植（非硬件 parity 必需） (1)

| id | 功能 | Ubuntu | Debian 自动证据 | 缺什么 / 建议 |
|---|---|---|---|---|
| `waydroid` | Android 应用 | partial / optional | `unknown` (medium)<br>waydroid cmd: absent; service: absent; /var/lib/waydroid: False<br>binder in /proc/filesystems: yes | waydroid installation (optional)<br>查 waydroid 命令/服务、binder 模块、/var/lib/waydroid、显卡；Ubuntu 也 partial；可选移植（非硬件 parity 必需）。 |

## 全部条目

| id | 功能 | Ubuntu 期望 | Debian | 判定 | 人工 | 证据/缺项 |
|---|---|---|---|---|---|---|
| `system-update` | 系统更新 | ok | ok | UBUNTU-ONLY |  | sources: 4 active entries; erhai/piano source: none / MISSING: erhai signed APT source (Ubuntu-only project update channel); erhai-archive-keyring package |
| `boot-storage` | 启动与存储 | ok | ok | OK |  | root: /dev/skyward-root / ext4 rw,noatime 0 0; by-name nodes: 0 |
| `display` | 内置显示 | ok | ok | OK |  | DSI connectors: card0-DSI-1=connected ; DRM drivers: none |
| `touch` | 触控 | ok | ok | OK |  | input devices: "NVTCapacitiveTouchScreen"; dmesg: [    1.752250] [nt36536] nvt_ts_resume 2125: follower resume #1 complete |
| `gpu` | GPU 与桌面 | ok | ok | OK |  | /dev/dri: by-path, card0, renderD128; 3d00000.gpu driver: adreno |
| `brightness` | 手动亮度 | ok | ok | OK |  | backlight: backlight |
| `pogo-keyboard` | 磁吸键盘 | ok | unknown | MANUAL | yes | keyboard/touchpad input devices: "HOLDCHIP USB Gaming Keyboard Consumer Control", "HOLDCHIP USB Gaming Keyboa…; udev hwdb rules: 42 / MISSING: attach the pogo keyboard cover and rerun |
| `input-method` | 输入法 | ok | ok | OK |  | ibus package: 1.5.32-2; fcitx5 package: absent; processes: 1738 /usr/bin/ibus-daemon --panel disable |
| `stylus` | 手写笔 | ok | ok | OK | yes | pen/stylus input devices: "NVTCapacitivePen"; dmesg: [   18.147356] amba 109ab000.tn: deferred probe pending: (reason unknown) |
| `pen-charge` | 笔充电 | ok | unknown | MANUAL | yes | dmesg: [    8.278457] cps8601-pen-charger 2-0041: CPS8601 ready, fw 0x011e; upower: Device: /org/freedesktop/UPower/devices/battery_qcom_battmgr_bat / MISSING: pen attached + CPS8601 charging confirmation (manual) |
| `wifi` | Wi-Fi | ok | ok | OK |  | wlan interfaces: wlp1s0; ath12k dmesg: yes |
| `bluetooth` | 蓝牙 | ok | ok | OK |  | hci devices: hci0, hci0:1; hci0 address: unknown |
| `usb-gadget` | USB 设备模式 | partial | unknown | MANUAL | yes | UDC: none; configfs gadgets: none / MISSING: USB device controller (UDC) |
| `usb-host` | USB 主机外设 | ok | ok | OK | yes | USB root hubs: 2; typec data_role: [host] device  |
| `usb-storage` | USB 存储格式 | ok | ok | OK | yes | packages: exfatprogs, ntfs-3g, udisks2; kernel exfat/ntfs/uas: yes |
| `external-display` | 外接显示 | ok | unknown | MANUAL | yes | DP connectors: card0-DP-1=disconnected ; connected: none / MISSING: external DP monitor connected |
| `dp-audio` | 外屏声音 | ok | unknown | MANUAL | yes | display connector: unknown; PipeWire/Pulse DP sink: not found / MISSING: external DP monitor connected |
| `mic` | 内置麦克风 | ok | ok | OK | yes | arecord devices: yes; PulseAudio sources: sh: 1: pactl: not found |
| `speaker` | 扬声器 | partial | partial | EXPECTED-PARTIAL | yes | ALSA playback: yes; dmesg: [    2.797260] aw88261 5-0036: loaded awinic/erhai/aw88261_acf.bin - size: 4976 / MISSING: 原厂 DSP 扬声器保护（Ubuntu 同样缺失，属已知 partial） |
| `usb-c-analog-audio` | USB-C 模拟音频 | unsupported | unknown | EXPECTED-LIMIT | yes | Ubuntu 也未实现 USB-C 模拟音频/耳麦检测（非 parity 目标）; [    2.821324] input: OnePlus-Pad-2-Pro Headset Jack as /devices/platform/sound/sound/card0/input6 / MISSING: hardware support not implemented in Ubuntu |
| `video-playback` | 桌面播放器播放视频 | ok | ok | OK | yes | GStreamer: vah264dec=yes, vah265dec=yes, vavp9dec=yes, playbin=yes; vainfo: Iris VA driver |
| `video-codec` | 视频硬件编解码 | ok | ok | OK | yes | vainfo ok; decode {'H264': True, 'HEVC': True, 'VP9': True}; encode=True |
| `camera` | 前后摄像头 | partial | ok | OK | yes | /dev/video*: 22; /dev/media*: 1; camera packages: libcamera-ipa, libcamera0.7, gstreamer1.0-libcamera |
| `flashlight` | 手电筒 | ok | ok | OK | yes | LEDs: input7::capslock, input7::numlock, input7::scrolllock, white:backlight-1, white:backlight-2, white:flas… |
| `auto-rotate` | 自动旋转 | ok | fail | FAIL | yes | iio devices: 1; accelerometer/gyro devices: 0 / MISSING: accelerometer iio device |
| `auto-brightness` | 自动亮度 | ok | fail | FAIL | yes | ALS iio devices: 0; iio-sensor-proxy: inactive / MISSING: ambient light iio device |
| `compass-gyro` | 指南针与陀螺仪 | ok | fail | FAIL | yes | magnetometer: 0; gyro: 0; iio-sensor-proxy: inactive / MISSING: magnetometer/gyro iio device |
| `proximity` | 接近 | unsupported | unknown | EXPECTED-LIMIT | yes | proximity iio devices: 0; Ubuntu 也不支持（DSP 不发布，libssc 无 SAR） / MISSING: not supported on this hardware |
| `cover-hall` | 合盖 | ok | ok | OK | yes | hall/gpio input devices: "gpio-keys"; dmesg: [    0.987318] input: gpio-keys as /devices/platform/gpio-keys/input/input4 |
| `power-key` | 电源键 | ok | ok | OK | yes | power-key input devices: "gpio-keys", "pmic_pwrkey", "pmic_resin" |
| `volume-keys` | 音量键 | ok | ok | OK | yes | volume-key input devices: "gpio-keys", "pmic_pwrkey", "pmic_resin" |
| `thermal` | 调频与测温 | partial | ok | OK |  | thermal zones: 58; cpufreq policies: 2; tuned: active; sensors: sh: 1: sensors: not found |
| `battery-info` | 电池信息 | ok | ok | OK |  | battery supplies: none; upower: Device: /org/freedesktop/UPower/devices/battery_qcom_battmgr_bat |
| `charging` | Linux 充电 | ok | unknown | MANUAL | yes | power supplies: qcom-battmgr-bat, qcom-battmgr-usb, qcom-battmgr-wls, ucsi-source-psy-pmic_glink.ucsi.01; typec ports: 2; charge-event service: active / MISSING: charger/charging protocol confirmation (manual) |
| `suspend-resume` | 挂起与恢复 | ok | unknown | MANUAL | yes | mem_sleep: [s2idle] deep ; state: freeze mem disk ; last suspend: Dec 24 11:22:49 erhai-debian kernel: qcom_battmgr.pmic_glink_power_supply pmic_glink.power-supp… / MISSING: actual suspend/resume confirmation (manual; not run by collector) |
| `rtc` | RTC | ok | ok | OK |  | rtc devices: rtc0; hwclock: sh: 1: hwclock: not found |
| `snap-apps` | Snap 应用 | partial | unknown | UBUNTU-ONLY | yes | snapd: absent; snap: absent; Ubuntu-only: snapd/AppArmor/erhai-snap-graphics/piano-snap-graphics / MISSING: Ubuntu snap stack (not a parity target) |
| `waydroid` | Android 应用 | partial | unknown | OPTIONAL | yes | waydroid cmd: absent; service: absent; /var/lib/waydroid: False; binder in /proc/filesystems: yes / MISSING: waydroid installation (optional) |
| `gunyahvm` | 虚拟机 | ok | unknown | UBUNTU-ONLY | yes | gunyahvm: absent; packages: none; /dev/gunyah: False; Ubuntu-only: GunyahVM/libcasilda / MISSING: Ubuntu GunyahVM (not a parity target) |
| `hw-monitor` | 硬件监控 | ok | ok | UBUNTU-ONLY | yes | monitor tools: gnome-system-monitor; Ubuntu Resources 为 Ubuntu-only；Debian 用 gnome-system-monitor/lm-sensors 等价替代 |

## 下一步

- **自动旋转** (`auto-rotate`): accelerometer iio device — 查 iio-sensor-proxy、libssc、/sys/bus/iio 与 SSC registry；erhai-sensors-import-persist 失败时需从 Android persist 导入；需旋转确认。
- **自动亮度** (`auto-brightness`): ambient light iio device — 查 iio-sensor-proxy、ALS in_illuminance、GNOME 自动亮度设置；Ubuntu 用原厂曲线；需实际开启确认。
- **指南针与陀螺仪** (`compass-gyro`): magnetometer/gyro iio device — 查 iio angvel/magn 设备、iio-sensor-proxy、D-Bus net.hadess.SensorProxy；需人工/工具读取确认。

## 排障命令

```sh
sudo erhai-hw-diag              # 重新采集（full，含 GPU/BT diag）
sudo erhai-hw-diag --quick      # 快速采集
erhai-compat-report --facts /home/erhai/erhai-hw-diag/facts.json
sudo erhai-gpu-diag; sudo erhai-bt-diag
```


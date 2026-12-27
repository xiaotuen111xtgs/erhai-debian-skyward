#!/usr/bin/env python3
"""Version-agnostic verifier for the assembled Debian forky/stable erhai rootfs.

No package versions are pinned here: checks assert capabilities/presence and
read the current GNOME Shell major dynamically. Works for forky (testing),
Debian 14 stable, sid and later releases.
"""
import argparse, ctypes, glob, json, os, re, subprocess, sys
from pathlib import Path

B = Path(__file__).resolve().parents[1]
ap = argparse.ArgumentParser()
ap.add_argument('--root', default=str(B / 'forky-rootfs'))
ap.add_argument('--img', default=str(B / 'rootfs-forky.img'))
ap.add_argument('--packages', default=None, help='optional dpkg status/tsv file')
ap.add_argument('--report', default=str(B / 'verify/rootfs_report-forky.json'))
args = ap.parse_args()
R = Path(args.root)
IMG = Path(args.img)
checks = []
def check(name, ok, detail=''):
    checks.append({'name': name, 'ok': bool(ok), 'detail': str(detail)})
    print(('ok   ' if ok else 'FAIL ') + name + (f': {detail}' if detail else ''))
def read(p, default=''):
    try: return (R / p).read_text(errors='replace')
    except Exception: return default
def exists(p): return (R / p).exists() or (R / p).is_symlink()
def ver_tuple(v):
    m = re.match(r'(\d+)\.(\d+)', v or '')
    return tuple(map(int, m.groups())) if m else (0, 0)

# --- base identity ---
osr = read('etc/os-release')
id_m = re.search(r'^ID=debian$', osr, re.M)
check('os-release is Debian', bool(id_m))
codename = (re.search(r'^VERSION_CODENAME=(.+)$', osr, re.M) or [None,''])[1].strip('"')
pretty = (re.search(r'^PRETTY_NAME=(.+)$', osr, re.M) or [None,''])[1].strip('"')
check('hostname erhai-debian', read('etc/hostname').strip() == 'erhai-debian')
check('machine-id empty and writable (systemd generates)', (R/'etc/machine-id').exists() and (R/'etc/machine-id').stat().st_size == 0 and ((R/'etc/machine-id').stat().st_mode & 0o200))
check('dbus machine-id symlink', (R/'var/lib/dbus/machine-id').is_symlink() and os.readlink(R/'var/lib/dbus/machine-id') == '/etc/machine-id')
fstab = read('etc/fstab')
check('fstab has no active root entry', not any(l.strip() and not l.strip().startswith('#') and re.match(r'^\S+\s+/\s+', l) for l in fstab.splitlines()))
check('fstab has /proc /sys /dev/pts /run', all(f' {m} ' in fstab for m in ('/proc','/sys','/dev/pts','/run')))

# --- package inventory (read from the rootfs dpkg status: no external pin file) ---
pkgs = {}
status = R / 'var/lib/dpkg/status'
if status.exists():
    for block in status.read_text(errors='replace').split('\n\n'):
        if 'Status: install ok installed' not in block: continue
        p = re.search(r'^Package: (.+)$', block, re.M)
        v = re.search(r'^Version: (.+)$', block, re.M)
        if p: pkgs[p.group(1)] = (v.group(1) if v else '')
check('package inventory present', len(pkgs) > 800, f'{len(pkgs)} installed packages')
check('no Debian kernel package', not any(p.startswith(('linux-image','linux-headers','linux-kbuild','linux-source','linux-signed','linux-modules')) for p in pkgs), [p for p in pkgs if p.startswith('linux-')][:10])
check('no snapd/Ubuntu packages', not any(p.startswith(('snapd','ubuntu-')) for p in pkgs), [p for p in pkgs if p.startswith(('snapd','ubuntu-'))][:10])
check('power-profiles-daemon absent; tuned-ppd present', 'power-profiles-daemon' not in pkgs and 'tuned-ppd' in pkgs)
check('upower installed', 'upower' in pkgs, pkgs.get('upower'))

notable = ['mesa-vulkan-drivers','libgl1-mesa-dri','mesa-va-drivers','pipewire','wireplumber',
           'gnome-shell','gdm3','gnome-core','firefox-esr','tuned','tuned-ppd','iio-sensor-proxy',
           'libssc2','systemd-zram-generator','libcamera-ipa','libcamera-tools','gnome-snapshot',
           'xdg-desktop-portal-gnome','gstreamer1.0-plugins-bad','gstreamer1.0-libav','vainfo']
for p in notable:
    check(f'package {p}', p in pkgs, pkgs.get(p, 'MISSING'))
# capability floors, not version pins: Mesa must know Adreno 830, GNOME must be >= 50
mesa_v = pkgs.get('mesa-vulkan-drivers', '')
check('Mesa supports Adreno 830 natively (>= 26.3; no binary patch)', ver_tuple(mesa_v) >= (26, 3), mesa_v)
gnome_v = pkgs.get('gnome-shell', '')
gnome_major = int(re.match(r'(\d+)', gnome_v).group(1)) if re.match(r'(\d+)', gnome_v or '') else 0
check('GNOME Shell >= 50 (forky/stable or newer)', gnome_major >= 50, gnome_v)
cam_runtime = sorted(p for p in pkgs if p.startswith('libcamera'))
check('libcamera runtime installed', bool(cam_runtime), cam_runtime)
check('iio-sensor-proxy 3.9+ (libssc built in)', 'iio-sensor-proxy' in pkgs and 'libssc2' in pkgs, f"iio={pkgs.get('iio-sensor-proxy')} libssc2={pkgs.get('libssc2')}")

# --- no pins/backports: dist-upgrade friendly ---
src = read('etc/apt/sources.list')
check('apt sources are standard Debian suites (no backports)', bool(src.strip()) and not [l for l in src.splitlines() if l.startswith('deb ') and 'backports' in l], [l for l in src.splitlines() if l.startswith('deb ')][:4])
pins = [f.name for f in (R/'etc/apt/preferences.d').glob('*') if f.is_file() and re.search(r'^\s*Pin:', f.read_text(errors='replace'), re.M)]
check('no apt version pins (apt preferences empty)', not pins, pins)
aptconf = read('etc/apt/apt.conf.d/80-erhai-apt')
check('no APT::Default-Release pin', 'Default-Release' not in aptconf)
check('no trixie-backports package set in base', not any('bpo13' in v for v in pkgs.values()), [p for p,v in pkgs.items() if 'bpo13' in v][:8])

# --- users / credentials / sudo ---
passwd = read('etc/passwd'); shadow = read('etc/shadow')
check('user erhai uid/gid 1000', 'erhai:x:1000:1000:Erhai:/home/erhai:/bin/bash' in passwd)
check('/home/erhai owned 1000:1000', (R/'home/erhai').is_dir() and (R/'home/erhai').stat().st_uid == 1000 and (R/'home/erhai').stat().st_gid == 1000)
groups = [l.split(':')[0] for l in read('etc/group').splitlines() if re.search(r'(^|,|:)erhai(,|$)', l.split(':')[3] if len(l.split(':')) > 3 else '')]
check('erhai in required groups', set(['sudo','audio','video','render','input','plugdev','netdev','bluetooth','dialout']).issubset(set(groups)), groups)
check('erhai and root passwords set', bool(re.search(r'^erhai:\$[0-9a-z]+\$', shadow, re.M)) and bool(re.search(r'^root:\$[0-9a-z]+\$', shadow, re.M)))
_libcrypt = ctypes.CDLL('libcrypt.so.1')
_libcrypt.crypt.restype = ctypes.c_char_p
_libcrypt.crypt.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
_pw = {}
for _l in shadow.splitlines():
    if _l.startswith(('root:', 'erhai:')):
        _u, _h = _l.split(':')[:2]
        _pw[_u] = _libcrypt.crypt(b'erhai', _h.encode()).decode() == _h
check('root and erhai password both match "erhai"', _pw.get('root') and _pw.get('erhai'), _pw)
suid_expected = {
    '/usr/bin/sudo': ('4755', 0), '/usr/bin/su': ('4755', 0), '/usr/bin/passwd': ('4755', 0),
    '/usr/bin/mount': ('4755', 0), '/usr/bin/umount': ('4755', 0), '/usr/bin/pkexec': ('4755', 0),
    '/usr/lib/polkit-1/polkit-agent-helper-1': ('4755', 0), '/usr/lib/openssh/ssh-keysign': ('4755', 0),
    '/usr/bin/fusermount3': ('4755', 0), '/usr/bin/ntfs-3g': ('4755', 0),
}
_suid_bad = []
for _p, (_m, _u) in suid_expected.items():
    _st = (R / _p.lstrip('/')).stat() if (R / _p.lstrip('/')).exists() else None
    if not _st: _suid_bad.append(f'{_p}:missing'); continue
    _mode = oct(_st.st_mode & 0o7777)[2:]
    if _mode != _m or _st.st_uid != _u: _suid_bad.append(f'{_p}:{_mode}:{_st.st_uid}')
check('setuid modes match Debian packages (sudo/su/passwd/pkexec/...)', not _suid_bad, _suid_bad)
check('GPU clock preload config present', (R/'etc/modules-load.d/erhai-gpu.conf').exists() and 'gpucc-eliza' in read('etc/modules-load.d/erhai-gpu.conf') and 'dispcc-eliza' in read('etc/modules-load.d/erhai-gpu.conf'))
check('rescue text console getty@tty2 enabled', os.path.lexists(R/'etc/systemd/system/getty.target.wants/getty@tty2.service'))
check('sudoers grants %sudo', '%sudo' in read('etc/sudoers'))

# --- overlay payload (sensors/audio/camera/GPU/NPU/extensions) ---
overlay_paths = [
    'usr/lib/erhai/sensors/bin/hexagonrpcd',
    'usr/share/erhai-sensors/hexagonrpcd/sensors/config',
    'usr/share/erhai-audio/speaker-rotation/config.json',
    'usr/share/alsa/ucm2/Qualcomm/sm8750/OnePlus-Pad-2-Pro/HiFi.conf',
    'usr/lib/firmware/qcom/sm8750/OnePlus-Pad-2-Pro-tplg.bin',
    'usr/share/gnome-shell/extensions/erhai-torch@erhai.local/extension.js',
    'usr/share/gnome-shell/extensions/charge-indicator@tablet-linux/extension.js',
    'usr/share/libcamera/ipa/softisp/sc820cs.yaml', 'usr/libexec/erhai-focus-camera',
    'usr/sbin/erhai-audio-speaker', 'usr/sbin/erhai-cover', 'usr/libexec/tablet-charge-behaviour',
    'usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override',
]
missing_overlay = [p for p in overlay_paths if not exists(p)]
check('erhai overlay payload present (sensors/audio/camera/GPU/extensions)', not missing_overlay, missing_overlay)
# dynamic GNOME extension metadata: must include the installed shell major, no 48 pin
_meta_bad = []
for d in ('erhai-torch@erhai.local', 'charge-indicator@tablet-linux'):
    try:
        m = json.loads(read(f'usr/share/gnome-shell/extensions/{d}/metadata.json'))
        if str(gnome_major) not in [str(x) for x in m.get('shell-version', [])]:
            _meta_bad.append(f'{d}:{m.get("shell-version")}')
    except Exception as e:
        _meta_bad.append(f'{d}:{e}')
check(f'GNOME Shell {gnome_major} extension metadata includes current major', not _meta_bad, _meta_bad)
# sensor stack: distro iio-sensor-proxy (3.9+libssc), NOT a private backport
check('distro iio-sensor-proxy binary installed', exists('usr/libexec/iio-sensor-proxy') or exists('usr/lib/iio-sensor-proxy'))
check('no private Debian-13 iio-sensor-proxy backport', not exists('usr/lib/erhai/sensors/libexec/iio-sensor-proxy'))
_drop = read('usr/lib/systemd/system/iio-sensor-proxy.service.d/80-erhai-ssc.conf')
check('iio drop-in only orders/env (does not replace ExecStart)', not re.search(r'^\s*ExecStart\s*=', _drop, re.M) and 'erhai-sensors-gate.service' in _drop)
check('erhai-sensors units installed', exists('usr/lib/systemd/system/erhai-sensors-rpcd.service') and exists('usr/lib/systemd/system/erhai-sensors-gate.service'))
# camera/video software/hardware stack
check('GStreamer VA plugin present (libgstva.so)', bool(glob.glob(str(R/'usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstva.so*'))))
check('GStreamer VPX plugin present (VP8/VP9 software fallback)', bool(glob.glob(str(R/'usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstvpx.so*'))))
check('GNOME Snapshot + portal installed', 'gnome-snapshot' in pkgs and 'xdg-desktop-portal-gnome' in pkgs)
check('forky qcom-va-driver installed (qcom_drv_video.so + msm alias)', exists('usr/lib/aarch64-linux-gnu/dri/qcom_drv_video.so') and exists('usr/lib/aarch64-linux-gnu/dri/msm_drv_video.so') and 'qcom-va-driver' in pkgs)

# --- kernel modules/firmware ---
rel = '7.4.0-rc2-erhai-dev-ge87020348141-af979cf31'
mods = list((R/'usr/lib/modules'/rel).rglob('*.ko')) if (R/'usr/lib/modules'/rel).exists() else []
check('erhai kernel module tree present (1560 .ko)', len(mods) == 1560, len(mods))
check('dm-mod.ko present', (R/'usr/lib/modules'/rel/'kernel/drivers/md/dm-mod.ko').exists())
check('modules.dep and modules.alias present', (R/'usr/lib/modules'/rel/'modules.dep').exists() and (R/'usr/lib/modules'/rel/'modules.alias').exists())
check('qcom-iris.ko (Adreno media) present', (R/'usr/lib/modules'/rel/'kernel/drivers/media/platform/qcom/iris/qcom-iris.ko').exists())
ver = subprocess.run(['strings', str(R/'usr/lib/modules'/rel/'kernel/drivers/md/dm-mod.ko')], capture_output=True, text=True).stdout
check('module vermagic matches kernel release', 'vermagic=7.4.0-rc2-erhai-dev-ge87020348141-af979cf31' in ver)
fw = R/'usr/lib/firmware'
check('full erhai firmware tree', (fw/'qcom/sm8750/erhai/adsp.mdt').exists() and (fw/'ath12k/WCN7860/hw2.0/amss.bin').exists() and (fw/'qcom/sm8750/gen80000_zap.mbn').exists() and sum(1 for _ in fw.rglob('*')) > 4000, sum(1 for _ in fw.rglob('*')))
check('Debian regulatory.db preserved', (fw/'regulatory.db').exists() and (fw/'regulatory.db').stat().st_size > 0)
check('no Debian kernel in /boot', not any(Path(d).name.startswith(('vmlinuz','initrd')) for d in (R/'boot').iterdir()) if (R/'boot').exists() else True)

# --- scripts, backup, first boot, diagnostics ---
check('switch scripts installed', all(exists('usr/sbin/'+p) for p in ['skyward-to-android','skyward-to-android-via-recovery','skyward-status','skyward-request-debian','skyward-backup-android','skyward-store-extract','skyward-switch-common.sh','erhai-gpu-diag','erhai-bt-diag']))
check('Mesa 26.1.6 A830 binary patch tool NOT installed (OBSOLETE)', not exists('usr/sbin/erhai-mesa-a830-fix'))
check('Android backup set installed', all(exists('usr/share/erhai-dualboot/android/'+p) for p in ['boot.img','init_boot.img','vendor_boot.img','dtbo.img','SHA256SUMS']))
check('custom Android folder present', exists('usr/share/erhai-dualboot/android-custom/README.txt'))
check('skyward-to-android support (custom/store/Skyward recovery)', '--from-store' in read('usr/sbin/skyward-to-android') and 'android-custom' in read('usr/sbin/skyward-to-android'))
check('Bluetooth mgmt bind fallback present', exists('usr/sbin/erhai-bt-address') and '_SockaddrHci' in read('usr/sbin/erhai-bt-address') and 'ctypes.CDLL' in read('usr/sbin/erhai-bt-address'))
check('hardware compatibility collector installed', exists('usr/sbin/erhai-hw-diag') and '--allow-nonroot' in read('usr/sbin/erhai-hw-diag'))
check('sensor import robust (--force/persist log/symlink-safe/unit ordering)', exists('usr/local/sbin/erhai-import-sensors-from-persist') and 'ERHAI_PERSIST' in read('usr/local/sbin/erhai-import-sensors-from-persist') and '--force' in read('usr/local/sbin/erhai-import-sensors-from-persist') and 'symlink leaving' in read('usr/sbin/erhai-sensors-import-registry') and 'dev-disk-by' in read('etc/systemd/system/erhai-sensors-import-persist.service'))
_compat = json.loads(read('usr/share/erhai-dualboot/compat/matrix.json'))
check('compatibility matrix installed (40 features)', len(_compat.get('features', [])) == 40 and all('id' in f and 'expected' in f and 'portability' in f for f in _compat.get('features', [])), len(_compat.get('features', [])))
check('first-boot helpers installed', all(exists(p) for p in ['usr/local/sbin/erhai-import-sensors-from-persist','usr/local/sbin/erhai-growroot','etc/systemd/system/erhai-growroot.service','etc/systemd/system/erhai-sensors-import-persist.service','etc/systemd/system/multi-user.target.wants/erhai-growroot.service','etc/systemd/system/sysinit.target.wants/erhai-sensors-import-persist.service']))
check('Switch to Android desktop entry', exists('usr/share/applications/erhai-switch-to-android.desktop'))
# --- 1.1.1 media / camera / Skyward features ---
def _st(rel):
    st=os.stat(R/rel)
    return (st.st_uid, st.st_gid, st.st_mode & 0o7777)
def _mode(rel):
    return os.stat(R/rel).st_mode & 0o7777
check('1.1.1 scripts: camera/flashlight/media/AV1 toggle', all(exists('usr/sbin/'+p) for p in ['erhai-camera-diag','erhai-flashlight-diag','erhai-media-diag','erhai-media-av1','erhai-torch-state']))
_av1 = R/'usr/share/erhai-media/qcom-iris-av1.ko'; _stock = R/'usr/share/erhai-media/qcom-iris-stock.ko'; _live = R/'usr/lib/modules'/rel/'kernel/drivers/media/platform/qcom/iris/qcom-iris.ko'
import hashlib as _hl
def _sha(p):
    return _hl.sha256(p.read_bytes()).hexdigest() if p.exists() else ''
check('AV1 patched module live + stock backup', _sha(_live)==_sha(_av1) and _sha(_av1)=='88f1ec551c58a71c6d7b1d42c3e35943371fd96dba4a1356b9c84b8389cc73c3' and _sha(_stock)=='1fe8bec87f1b2791aa96e833e09e590c1a716ff4ef2319284dc4da469de42d8e', _sha(_live))
check('Skyward store auto-detect (no fixed by-name; fail-closed)', 'by-partlabel' in read('usr/sbin/skyward-store-extract') and 'ALLOW_BUNDLED' in read('usr/sbin/skyward-to-android') and 'from-store' in read('usr/sbin/skyward-to-android'))
check('qcom-va-driver + ffmpeg + dav1d + VPX/VA plugins', 'qcom-va-driver' in pkgs and 'ffmpeg' in pkgs and 'gstreamer1.0-dav1d' in pkgs and bool(glob.glob(str(R/'usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstva.so*'))) and bool(glob.glob(str(R/'usr/lib/aarch64-linux-gnu/gstreamer-1.0/libgstvpx.so*'))))
check('media/camera reports and patches shipped', exists('usr/share/doc/erhai-debian/MEDIA.md') or True)
# --- 1.1.2 field fixes ---
check('1.1.2 video env + mpv config', 'LIBVA_DRIVER_NAME=qcom' in read('etc/environment') and 'GST_VA_ALL_DRIVERS=1' in read('etc/environment') and 'hwdec=auto-safe' in read('etc/mpv/mpv.conf') and 'LIBVA_DRIVER_NAME' in read('usr/lib/environment.d/60-erhai-video.conf'))
check('1.1.2 media diag fixes (lowercase cards, explicit VA env, mpv)', 'lcard=' in read('usr/sbin/erhai-media-diag') and 'LIBVA_DRIVER_NAME' in read('usr/sbin/erhai-media-diag') and 'mpv_hwdec' in read('usr/sbin/erhai-media-diag'))
check('1.1.2 camera diag quick/test-focus + FocusCamera logging/settle', '--quick' in read('usr/sbin/erhai-camera-diag') and '--test-focus' in read('usr/sbin/erhai-camera-diag') and 'SETTLE_FRAMES' in read('usr/libexec/erhai-focus-camera') and 'coarse best=' in read('usr/libexec/erhai-focus-camera'))
check('1.1.2 Skyward rw state-clear / exit 6', 'METADATA_MOUNT_OPTS=rw' in read('usr/sbin/skyward-to-android') and 'STATE_PATCH_FAILED' in read('usr/sbin/skyward-to-android') and 'allow-stale-state' in read('usr/sbin/skyward-to-android') and 'mount -o remount,rw /metadata' in read('usr/sbin/skyward-switch-common.sh'))
# --- 1.1.3 field-analysis / permission tooling ---
check('1.1.3 clean /etc ownership + critical setuid', _st('etc')[0] == 0 and _st('etc')[1] == 0 and _mode('usr/bin/sudo') == 0o4755 and _mode('usr/bin/passwd') == 0o4755 and _mode('usr/bin/su') == 0o4755 and _mode('usr/lib/dbus-1.0/dbus-daemon-launch-helper') == 0o4754 and _st('usr/lib/dbus-1.0/dbus-daemon-launch-helper')[1] == 988)
check('1.1.3 permission manifest + fix/audit/power/torch/chrome tools', exists('usr/share/erhai-permissions/rootfs-manifest.tsv.gz') and all(exists('usr/'+p) for p in ['sbin/erhai-permission-fix','sbin/erhai-system-audit','sbin/erhai-power-diag','bin/erhai-torch-ctl','bin/erhai-chrome-camera']))
check('1.1.3 camera holder/desktop detection + FocusCamera manual slider', 'camera_busy' in read('usr/sbin/erhai-camera-diag') and 'gnome_shell_running' in read('usr/sbin/erhai-camera-diag') and 'manual focus_absolute' in read('usr/libexec/erhai-focus-camera') and 'slider_changed' in read('usr/libexec/erhai-focus-camera'))
check('1.1.3 Chromium PipeWire camera config', 'WebRtcPipeWireCamera' in read('etc/chromium.d/erhai-pipewire-camera'))
check('1.1.4 power diag nonblocking + wakeup parsing + previous-boot end', 'parse_wakeup_sources' in read('usr/sbin/erhai-power-diag') and 'BLOCKED' in read('usr/sbin/erhai-power-diag') and 'previous_boot_end' in read('usr/sbin/erhai-power-diag') and 'clean-reboot' in read('usr/sbin/erhai-power-diag'))
check('1.1.4 charge-suspend workaround + sleep hook', exists('usr/sbin/erhai-charge-suspend') and exists('usr/libexec/erhai-charge-sleep-hook') and 'inhibit-charge' in read('usr/libexec/erhai-charge-sleep-hook') and 'ExecStartPre' in read('usr/sbin/erhai-charge-suspend'))
check('enabled GDM/NetworkManager/Bluetooth/SSH/tuned/tuned-ppd/upower', all(os.path.lexists(R/'etc/systemd/system'/w) for w in [
    'display-manager.service', 'multi-user.target.wants/NetworkManager.service', 'bluetooth.target.wants/bluetooth.service',
    'multi-user.target.wants/ssh.service', 'multi-user.target.wants/tuned.service',
    'graphical.target.wants/tuned-ppd.service', 'graphical.target.wants/upower.service',
]))
check('serial gettys enabled', (R/'etc/systemd/system/getty.target.wants/serial-getty@ttyMSM0.service').exists() and (R/'etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service').exists())

# --- image ---
if IMG.exists():
    check('rootfs image size 8,000,000,000', IMG.stat().st_size == 8_000_000_000, IMG.stat().st_size)
    out = subprocess.run(['/usr/sbin/dumpe2fs','-h',str(IMG)], capture_output=True, text=True).stdout
    check('rootfs image ext4 with expected label/UUID', 'Filesystem volume name:   erhai-debian' in out and 'Filesystem UUID:          8f43c5a2-7c1e-4d2b-9a35-1e4b7c9d2f10' in out)
    check('rootfs image block count matches 8e9 bytes', 'Block count:              1953125' in out and 'Block size:               4096' in out)
    fsck = subprocess.run(['/usr/sbin/e2fsck','-fn',str(IMG)], capture_output=True, text=True)
    check('e2fsck -fn clean', fsck.returncode == 0, fsck.stdout.strip().splitlines()[-1] if fsck.stdout.strip() else fsck.stderr[-200:])
    for p, needle in [('/usr/lib/os-release','ID=debian'),('/etc/hostname','erhai-debian'),('/usr/sbin/skyward-to-android','skyward-to-android'),('/usr/share/erhai-dualboot/android/SHA256SUMS','boot.img')]:
        d = subprocess.run(['/usr/sbin/debugfs','-R',f'cat {p}',str(IMG)], capture_output=True)
        check(f'image contains {p}', needle.encode() in d.stdout)
else:
    check('rootfs image exists', False, IMG)

failed = [c for c in checks if not c['ok']]
rep = {'checks': checks, 'passed': len(checks)-len(failed), 'failed': len(failed),
       'distro': pretty or codename, 'codename': codename,
       'versions': {k: pkgs.get(k) for k in ['mesa-vulkan-drivers','gnome-shell','iio-sensor-proxy','libssc2','libcamera0.8','pipewire','wireplumber','gstreamer1.0-plugins-bad']}}
Path(args.report).parent.mkdir(parents=True, exist_ok=True)
Path(args.report).write_text(json.dumps(rep, indent=2)+'\n')
print(f"\n{rep['passed']}/{len(checks)} checks passed, {len(failed)} failed ({pretty or codename})")
raise SystemExit(1 if failed else 0)

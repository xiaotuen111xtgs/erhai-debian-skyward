#!/usr/bin/env python3
"""Verify the assembled Debian 13 rootfs tree and ext4 image."""
import glob, hashlib, json, os, re, subprocess, sys
from pathlib import Path

B = Path(__file__).resolve().parents[1]
R = B / 'debian-rootfs'
IMG = B / 'rootfs.img'
checks = []
def check(name, ok, detail=''):
    checks.append({'name': name, 'ok': bool(ok), 'detail': str(detail)})
    print(('ok   ' if ok else 'FAIL ') + name + (f': {detail}' if detail else ''))
def read(p):
    return (R / p).read_text(errors='replace')
def exists(p):
    return (R / p).exists() or (R / p).is_symlink()

# --- base identity ---
osr = read('etc/os-release')
check('os-release is Debian 13 trixie', 'ID=debian' in osr and 'VERSION_CODENAME=trixie' in osr, [l for l in osr.splitlines() if l.startswith(('PRETTY_NAME','VERSION_CODENAME'))])
check('hostname erhai-debian', read('etc/hostname').strip() == 'erhai-debian')
check('machine-id empty and writable (systemd generates)', (R/'etc/machine-id').exists() and (R/'etc/machine-id').stat().st_size == 0 and ((R/'etc/machine-id').stat().st_mode & 0o200))
check('dbus machine-id symlink', (R/'var/lib/dbus/machine-id').is_symlink() and os.readlink(R/'var/lib/dbus/machine-id') == '/etc/machine-id')
fstab = read('etc/fstab')
check('fstab has no active root entry', not any(l.strip() and not l.strip().startswith('#') and re.match(r'^\S+\s+/\s+', l) for l in fstab.splitlines()))
check('fstab has /proc /sys /dev/pts /run', all(f' {m} ' in fstab for m in ('/proc','/sys','/dev/pts','/run')))

# --- package inventory ---
tsv = B/'rootfs-work/packages-installed.tsv'
pkgs = {}
if tsv.exists():
    for line in tsv.read_text().splitlines():
        p = line.split('\t')
        if len(p) >= 2: pkgs[p[0]] = p[1]
check('package inventory present', len(pkgs) > 1000, f'{len(pkgs)} packages')
check('no Debian kernel package', not any(p.startswith(('linux-image','linux-headers','linux-kbuild','linux-source','linux-signed','linux-modules')) for p in pkgs), [p for p in pkgs if p.startswith('linux-')][:10])
check('no snapd/Ubuntu packages', not any(p.startswith(('snapd','ubuntu-')) for p in pkgs), [p for p in pkgs if p.startswith(('snapd','ubuntu-'))][:10])
check('power-profiles-daemon absent; tuned-ppd present', 'power-profiles-daemon' not in pkgs and 'tuned-ppd' in pkgs)
check('upower installed', 'upower' in pkgs, pkgs.get('upower'))
for p, v in [('mesa-vulkan-drivers','26.1.6-1~bpo13+1'),('libgl1-mesa-dri','26.1.6-1~bpo13+1'),('pipewire','1.6.9-2~bpo13+1'),('wireplumber','0.5.12-1~bpo13+1'),('libcamera0.7','0.7.1-1~bpo13+1'),('libcamera0.8','0.8.0-4~bpo13+1'),('libcamera-ipa','0.8.0-4~bpo13+1'),('gnome-shell', None),('gdm3', None),('firefox-esr', None),('tuned', None),('tuned-ppd', None),('iio-sensor-proxy', None),('systemd-zram-generator', None)]:
    if not (p in pkgs and (v is None or pkgs[p] == v)):
        check(f'package {p}' + (f' == {v}' if v else ''), False, pkgs.get(p))
    else:
        check(f'package {p}' + (f' == {v}' if v else ''), True, pkgs[p])

# --- users / credentials / sudo ---
passwd = read('etc/passwd'); shadow = read('etc/shadow')
check('user erhai uid/gid 1000', 'erhai:x:1000:1000:Erhai:/home/erhai:/bin/bash' in passwd)
check('/home/erhai owned 1000:1000', (R/'home/erhai').is_dir() and (R/'home/erhai').stat().st_uid == 1000 and (R/'home/erhai').stat().st_gid == 1000)
groups = [l.split(':')[0] for l in read('etc/group').splitlines() if re.search(r'(^|:)erhai(,|$)', l.split(':')[3] if len(l.split(':')) > 3 else '')]
check('erhai in required groups', set(['sudo','audio','video','render','input','plugdev','netdev','bluetooth','dialout']).issubset(set(groups)), groups)
check('erhai and root passwords set', bool(re.search(r'^erhai:\$[0-9a-z]+\$', shadow, re.M)) and bool(re.search(r'^root:\$[0-9a-z]+\$', shadow, re.M)))
# root/erhai password hashes must really be for "erhai" (the GDM root refusal and
# the stripped setuid bits were mistaken for a wrong root password on device).
import ctypes
_libcrypt = ctypes.CDLL('libcrypt.so.1')
_libcrypt.crypt.restype = ctypes.c_char_p
_libcrypt.crypt.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
_pw = {}
for _l in shadow.splitlines():
    if _l.startswith(('root:', 'erhai:')):
        _u, _h = _l.split(':')[:2]
        _pw[_u] = _libcrypt.crypt(b'erhai', _h.encode()).decode() == _h
check('root and erhai password both match "erhai"', _pw.get('root') and _pw.get('erhai'), _pw)
# Setuid/setgid binaries stripped by an earlier chown -R; see restore-setuid.sh.
suid_expected = {
    '/usr/bin/sudo': ('4755', 0, 0), '/usr/bin/su': ('4755', 0, 0), '/usr/bin/passwd': ('4755', 0, 0),
    '/usr/bin/mount': ('4755', 0, 0), '/usr/bin/umount': ('4755', 0, 0), '/usr/bin/pkexec': ('4755', 0, 0),
    '/usr/lib/polkit-1/polkit-agent-helper-1': ('4755', 0, 0), '/usr/lib/openssh/ssh-keysign': ('4755', 0, 0),
    '/usr/bin/fusermount3': ('4755', 0, 0), '/usr/bin/ntfs-3g': ('4755', 0, 0),
    '/usr/lib/dbus-1.0/dbus-daemon-launch-helper': ('4754', 0, 997),
    '/usr/sbin/pppd': ('4754', 0, 30), '/usr/sbin/unix_chkpwd': ('2755', 0, 42),
    '/usr/bin/ssh-agent': ('2755', 0, 104),
}
_suid_bad = []
for _p, (_m, _u, _g) in suid_expected.items():
    _st = (R / _p.lstrip('/')).stat() if (R / _p.lstrip('/')).exists() else None
    if not _st:
        _suid_bad.append(f'{_p}:missing'); continue
    _mode = oct(_st.st_mode & 0o7777)[2:]
    if _mode != _m or _st.st_uid != _u:
        _suid_bad.append(f'{_p}:{_mode}:{_st.st_uid}:{_st.st_gid}')
check('setuid/setgid modes match Debian packages (sudo/su/passwd/pkexec/dbus/pppd/...)', not _suid_bad, _suid_bad)
check('GPU clock preload config present', (R/'etc/modules-load.d/erhai-gpu.conf').exists() and 'gpucc-eliza' in read('etc/modules-load.d/erhai-gpu.conf') and 'dispcc-eliza' in read('etc/modules-load.d/erhai-gpu.conf'))
check('rescue text console getty@tty2 enabled', os.path.lexists(R/'etc/systemd/system/getty.target.wants/getty@tty2.service'))
check('sudoers grants %sudo (no NOPASSWD needed)', '%sudo' in read('etc/sudoers'))
check('cover/sensors/torch/audio/device support overlay present', all(exists(p) for p in [
    'usr/lib/erhai/sensors/bin/hexagonrpcd', 'usr/lib/erhai/sensors/libexec/iio-sensor-proxy',
    'usr/share/erhai-sensors/hexagonrpcd/sensors/config', 'usr/share/erhai-audio/speaker-rotation/config.json',
    'usr/share/alsa/ucm2/Qualcomm/sm8750/OnePlus-Pad-2-Pro/HiFi.conf',
    'usr/lib/firmware/qcom/sm8750/OnePlus-Pad-2-Pro-tplg.bin',
    'usr/share/gnome-shell/extensions/erhai-torch@erhai.local/extension.js',
    'usr/share/gnome-shell/extensions/charge-indicator@tablet-linux/extension.js',
    'usr/share/libcamera/ipa/softisp/sc820cs.yaml', 'usr/libexec/erhai-focus-camera',
    'usr/sbin/erhai-audio-speaker', 'usr/sbin/erhai-cover', 'usr/libexec/tablet-charge-behaviour',
    'usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override',
    'usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so',
]))
check('GNOME 48 extension metadata', ('"48"' in read('usr/share/gnome-shell/extensions/charge-indicator@tablet-linux/metadata.json') and '"48"' in read('usr/share/gnome-shell/extensions/erhai-torch@erhai.local/metadata.json')))

# --- kernel modules and firmware ---
rel = '7.4.0-rc2-erhai-dev-ge87020348141-af979cf31'
mods = list((R/'usr/lib/modules'/rel).rglob('*.ko')) if (R/'usr/lib/modules'/rel).exists() else []
check('exact kernel module tree with 1560 .ko', len(mods) == 1560, len(mods))
check('dm-mod.ko present in rootfs modules', (R/'usr/lib/modules'/rel/'kernel/drivers/md/dm-mod.ko').exists())
check('modules.dep and modules.alias present', (R/'usr/lib/modules'/rel/'modules.dep').exists() and (R/'usr/lib/modules'/rel/'modules.alias').exists())
ver = subprocess.run(['strings', str(R/'usr/lib/modules'/rel/'kernel/drivers/md/dm-mod.ko')], capture_output=True, text=True).stdout
check('module vermagic matches kernel release', 'vermagic=7.4.0-rc2-erhai-dev-ge87020348141-af979cf31' in ver)
fw = R/'usr/lib/firmware'
check('full firmware tree', (fw/'qcom/sm8750/erhai/adsp.mdt').exists() and (fw/'ath12k/WCN7860/hw2.0/amss.bin').exists() and (fw/'qcom/sm8750/gen80000_zap.mbn').exists() and sum(1 for _ in fw.rglob('*')) > 4000, sum(1 for _ in fw.rglob('*')))
check('Debian regulatory.db preserved (not overwritten by Ubuntu)', (fw/'regulatory.db').exists() and (fw/'regulatory.db').stat().st_size > 0)
check('no Debian kernel in /boot', not any(Path(d).name.startswith(('vmlinuz','initrd')) for d in (R/'boot').iterdir()) if (R/'boot').exists() else True)

# --- scripts, backup, first boot ---
check('switch scripts installed', all(exists('usr/sbin/'+p) for p in ['skyward-to-android','skyward-to-android-via-recovery','skyward-status','skyward-request-debian','skyward-backup-android','skyward-store-extract','skyward-switch-common.sh','erhai-gpu-diag','erhai-mesa-a830-fix','erhai-bt-diag']))
check('Android backup set installed', all(exists('usr/share/erhai-dualboot/android/'+p) for p in ['boot.img','init_boot.img','vendor_boot.img','dtbo.img','SHA256SUMS']))
check('custom Android folder present', exists('usr/share/erhai-dualboot/android-custom/README.txt'))
check('skyward-to-android supports custom folder and store fetch', '--from-store' in read('usr/sbin/skyward-to-android') and 'android-custom' in read('usr/sbin/skyward-to-android') and 'android_custom_merge' in read('usr/sbin/skyward-to-android'))
check('GPU diagnostic collector installed', exists('usr/sbin/erhai-gpu-diag'))
check('Mesa A830 chip-ID patch tool installed', exists('usr/sbin/erhai-mesa-a830-fix') and '0xffff44050001' in read('usr/sbin/erhai-mesa-a830-fix'))
check('Bluetooth diagnostic collector installed', exists('usr/sbin/erhai-bt-diag'))
check('erhai-bt-address has Python 3.13 mgmt bind fallback', exists('usr/sbin/erhai-bt-address') and '_SockaddrHci' in read('usr/sbin/erhai-bt-address') and 'ctypes.CDLL' in read('usr/sbin/erhai-bt-address'))
check('hardware compatibility collector installed', exists('usr/sbin/erhai-hw-diag') and '--allow-nonroot' in read('usr/sbin/erhai-hw-diag'))
check('sensor import robust (--force/persist log/symlink-safe/unit ordering)', exists('usr/local/sbin/erhai-import-sensors-from-persist') and 'ERHAI_PERSIST' in read('usr/local/sbin/erhai-import-sensors-from-persist') and '--force' in read('usr/local/sbin/erhai-import-sensors-from-persist') and 'symlink leaving' in read('usr/sbin/erhai-sensors-import-registry') and 'dev-disk-by' in read('etc/systemd/system/erhai-sensors-import-persist.service'))
check('hardware compatibility analyzer installed', exists('usr/sbin/erhai-compat-report') and 'erhai-compat-report' in read('usr/sbin/erhai-compat-report'))
_compat = json.loads(read('usr/share/erhai-dualboot/compat/matrix.json'))
_gallium = glob.glob(str(R/'usr/lib/aarch64-linux-gnu/libgallium-*.so'))
check('Mesa A830 wildcard pre-applied in libgallium + libvulkan_freedreno', bool(_gallium) and bytes.fromhex('01000544ffff0000') in Path(_gallium[0]).read_bytes() and bytes.fromhex('01000544ffff0000') in (R/'usr/lib/aarch64-linux-gnu/libvulkan_freedreno.so').read_bytes() and bytes.fromhex('00000544ffff0000') not in Path(_gallium[0]).read_bytes())
check('compatibility matrix installed (40 features)', len(_compat.get('features', [])) == 40 and all('id' in f and 'expected' in f and 'portability' in f for f in _compat.get('features', [])), len(_compat.get('features', [])))
check('first-boot helpers installed', all(exists(p) for p in ['usr/local/sbin/erhai-import-sensors-from-persist','usr/local/sbin/erhai-growroot','etc/systemd/system/erhai-growroot.service','etc/systemd/system/erhai-sensors-import-persist.service','etc/systemd/system/multi-user.target.wants/erhai-growroot.service','etc/systemd/system/sysinit.target.wants/erhai-sensors-import-persist.service']))
check('Switch to Android desktop entry', exists('usr/share/applications/erhai-switch-to-android.desktop'))
check('enabled GDM/NetworkManager/Bluetooth/SSH/tuned/tuned-ppd/upower', all(os.path.lexists(R/'etc/systemd/system'/w) for w in [
    'display-manager.service',
    'multi-user.target.wants/NetworkManager.service',
    'bluetooth.target.wants/bluetooth.service',
    'multi-user.target.wants/ssh.service',
    'multi-user.target.wants/tuned.service',
    'graphical.target.wants/tuned-ppd.service',
    'graphical.target.wants/upower.service',
]))
check('serial gettys enabled', (R/'etc/systemd/system/getty.target.wants/serial-getty@ttyMSM0.service').exists() and (R/'etc/systemd/system/getty.target.wants/serial-getty@ttyS0.service').exists())

# --- image ---
if IMG.exists():
    check('rootfs.img size 8,000,000,000', IMG.stat().st_size == 8_000_000_000, IMG.stat().st_size)
    out = subprocess.run(['/usr/sbin/dumpe2fs','-h',str(IMG)], capture_output=True, text=True).stdout
    check('rootfs.img ext4 with correct label/UUID', 'Filesystem volume name:   erhai-debian' in out and 'Filesystem UUID:          8f43c5a2-7c1e-4d2b-9a35-1e4b7c9d2f10' in out and 'Filesystem features:' in out)
    check('rootfs.img block count matches 8,000,000,000 bytes', 'Block count:              1953125' in out and 'Block size:               4096' in out)
    fsck = subprocess.run(['/usr/sbin/e2fsck','-fn',str(IMG)], capture_output=True, text=True)
    check('e2fsck -fn clean', fsck.returncode == 0, fsck.stdout.strip().splitlines()[-1] if fsck.stdout.strip() else fsck.stderr[-200:])
    # key files visible through debugfs
    for p, needle in [('/usr/lib/os-release','Debian GNU/Linux 13'),('/etc/hostname','erhai-debian'),('/usr/sbin/skyward-to-android','skyward-to-android'),('/usr/share/erhai-dualboot/android/SHA256SUMS','boot.img')]:
        d = subprocess.run(['/usr/sbin/debugfs','-R',f'cat {p}',str(IMG)], capture_output=True)
        check(f'image contains {p}', needle.encode() in d.stdout)
else:
    check('rootfs.img exists', False)

failed = [c for c in checks if not c['ok']]
rep = {'checks': checks, 'passed': len(checks)-len(failed), 'failed': len(failed)}
(B/'verify/rootfs_report.json').write_text(json.dumps(rep, indent=2)+'\n')
print(f'\n{rep["passed"]}/{len(checks)} checks passed, {len(failed)} failed')
raise SystemExit(1 if failed else 0)

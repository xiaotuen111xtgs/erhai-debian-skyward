#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
#
# Install the erhai (OnePlus Pad 2 Pro) Debian 13 overlay into a rootfs tree.
#
#   sudo build/overlay/install-overlay.sh [--root ROOTFS] [options]
#
# The overlay payload is the directory this script lives in (minus this
# script): /usr/lib/modules/<erhai kernel>, /usr/lib/firmware, the erhai
# userspace stack and the /etc/systemd enablement symlinks. Nothing here
# touches build/ubuntu-rootfs or build/debian-rootfs except the selected ROOTFS.
#
# Options:
#   --root DIR        target rootfs (default: <repo>/debian-rootfs)
#   --post-only       payload already copied; only run the post-merge steps
#   --verify-only     do not modify anything; run the verification only
#   --no-firmware     skip /usr/lib/firmware (saves ~763 MiB)
#   --no-modules      skip /usr/lib/modules
#   --allow-missing   treat unresolved base dependencies/unit binaries as warnings
#   --dry-run         print the plan without changing anything
#   -h|--help         this text
#
# Post-merge steps performed (same as build/rootfs-work/apply-overlay.sh):
#   * camera IPA variant selection for the installed libcamera
#   * /var/lib/erhai and /var/lib/tablet-charge state directories
#   * systemd-sysusers --root  (fastrpc user for the sensor file server)
#   * systemd-tmpfiles --root  (the sensor registry directory)
#   * glib-compile-schemas     (overrides + extension schemas)
#   * systemd-hwdb --root update (pogo/Bluetooth cover Esc keymap)
#   * update-desktop-database  (FocusCamera desktop entry)
#
# Ownership: when run as root the payload is installed root:root. When run as a
# normal user it is owned by that user; fix with `sudo chown -R root:root ROOT`.
set -euo pipefail

SELF=$(readlink -f "${BASH_SOURCE[0]}")
OVERLAY=$(dirname "$SELF")
REPO=$(cd "$OVERLAY/.." && pwd)
ROOT="$REPO/debian-rootfs"
MODE=apply
FIRMWARE=1
MODULES=1
STRICT=1
DRY=0

usage() { sed -n '2,/^set -euo/p' "$SELF" | sed 's/^# \{0,1\}//; /^set -euo/d'; }

while [ $# -gt 0 ]; do
	case "$1" in
	--root) ROOT=$2; shift 2 ;;
	--root=*) ROOT=${1#*=}; shift ;;
	--post-only) MODE=post; shift ;;
	--verify-only) MODE=verify; shift ;;
	--no-firmware) FIRMWARE=0; shift ;;
	--no-modules) MODULES=0; shift ;;
	--allow-missing) STRICT=0; shift ;;
	--dry-run) DRY=1; shift ;;
	-h|--help) usage; exit 0 ;;
	*) echo "install-overlay: unknown option $1" >&2; usage >&2; exit 2 ;;
	esac
done

say()  { printf '[overlay] %s\n' "$*"; }
warn() { printf '[overlay] WARNING: %s\n' "$*" >&2; }
die()  { printf '[overlay] ERROR: %s\n' "$*" >&2; exit 1; }
run()  {
	if [ "$DRY" = 1 ]; then printf '[overlay] dry-run: %s\n' "$*"; return 0; fi
	"$@"
}

# ---------------------------------------------------------------- sanity ----
[ -d "$OVERLAY/usr/lib/systemd" ] || die "not running from the overlay tree: $OVERLAY"
[ -d "$ROOT" ] || die "rootfs not found: $ROOT"
ROOT=$(readlink -f "$ROOT")
[ "$ROOT" != "/" ] || die "refusing to operate on /"
[ "$ROOT" != "$OVERLAY" ] || die "rootfs and overlay are the same directory"
[ -f "$ROOT/etc/os-release" ] || die "$ROOT does not look like a rootfs (no etc/os-release)"
if ! grep -qE '^ID=debian' "$ROOT/etc/os-release"; then
	warn "$ROOT/etc/os-release is not Debian; continuing anyway"
fi
if [ "$(id -u)" -ne 0 ]; then
	warn "not running as root: copied files will be owned by $(id -un); run with sudo for root:root"
fi

# ------------------------------------------------------- camera IPA variant --
# The erhai YAMLs use the `Adjust` algorithm, which libcamera 0.7.1 and 0.8.0
# support (Debian trixie-backports, both in the base rootfs). trixie's 0.4.0
# only knows `Lut` and fails IPA init on `Adjust`, so when 0.4 is the only
# libcamera installed install the Lut variant instead.
libcamera_versions() {
	local f v out=""
	for f in "$ROOT"/usr/lib/*/libcamera.so.0.*; do
		[ -e "$f" ] || continue
		v=0.${f##*.so.0.}
		case " $out " in *" $v "*) ;; *) out="$out $v" ;; esac
	done
	echo "${out# }"
}
install_camera_ipa() {
	local vers variant=""
	vers=$(libcamera_versions)
	say "libcamera sonames in rootfs: ${vers:-none}"
	if [ -z "$vers" ]; then
		warn "no libcamera installed: camera IPA tuning left in both softisp/ and simple/; install libcamera-ipa 0.8 (or 0.7)"
		return 0
	fi
	case " $vers " in
	*" 0.7 "*|*" 0.8 "*) variant=adjust ;;
	*) variant=lut ;;
	esac
	if [ "$variant" = lut ]; then
		local src="$REPO/driver-work/libcamera-0.4/usr/share/libcamera/ipa/simple"
		if [ -d "$src" ]; then
			say "libcamera 0.4 only: installing Lut-compatible IPA YAMLs"
			run install -d -m 0755 "$ROOT/usr/share/libcamera/ipa/simple"
			run install -m 0644 "$src/sc1300cs.yaml" "$src/sc820cs.yaml" \
				"$ROOT/usr/share/libcamera/ipa/simple/"
		else
			warn "libcamera 0.4 only, but $src is missing; the Adjust YAMLs will fail IPA init"
		fi
	else
		say "libcamera 0.7/0.8 present: keeping Adjust IPA YAMLs in ipa/softisp (0.8) and ipa/simple (0.7)"
	fi
}

# ------------------------------------------------------------- apply phase --
apply_payload() {
	local excludes=() p
	excludes+=(--exclude=./install-overlay.sh)
	[ "$FIRMWARE" = 1 ] || excludes+=(--exclude=./usr/lib/firmware)
	[ "$MODULES" = 1 ] || excludes+=(--exclude=./usr/lib/modules)
	say "copying payload from $OVERLAY into $ROOT (firmware=$FIRMWARE modules=$MODULES)"
	if [ "$DRY" = 1 ]; then
		du -sh "$OVERLAY" 2>/dev/null || true
		printf '[overlay] dry-run: tar -C %q -cf - . | tar -C %q -xpf -\n' "$OVERLAY" "$ROOT"
		return 0
	fi
	# Ownership: as root, force archive ownership to 0:0 (root:root) so every
	# OVERLAY file lands root:root while BASE files keep their existing owners
	# (/etc/shadow root:shadow, /etc/ssl/private root:ssl-cert, setuid sudo,
	# etc.). Do NOT chown -R /etc or /usr afterwards: that would break those
	# base ownerships. As a non-root user, extract without restoring ownership
	# and leave the resulting user ownership to be fixed with sudo chown on the
	# overlay paths only.
	if [ "$(id -u)" -eq 0 ]; then
		tar -C "$OVERLAY" "${excludes[@]}" --owner=0 --group=0 -cf - . | tar -C "$ROOT" -xpf -
	else
		tar -C "$OVERLAY" "${excludes[@]}" -cf - . | tar -C "$ROOT" --no-same-owner -xpf -
		warn "installed as $(id -un); overlay files not root:root (fix with: sudo chown -R root:root \"$ROOT/usr/lib/erhai\" ... or re-run as root)"
	fi
}

# -------------------------------------------------------------- post phase --
post_merge() {
	local fastrpc_gid
	say "post-merge: state directories"
	run install -d -m 0755 "$ROOT/var/lib/erhai"
	run install -d -m 0755 "$ROOT/var/lib/erhai/audio"
	run install -d -m 0700 "$ROOT/var/lib/tablet-charge"
	run install -d -m 0750 "$ROOT/var/lib/erhai/sensors"

	say "post-merge: sysusers (fastrpc)"
	if command -v systemd-sysusers >/dev/null 2>&1; then
		run systemd-sysusers --root="$ROOT" erhai-sensors.conf || warn "systemd-sysusers failed; boot will retry (fastrpc user)"
	else
		warn "systemd-sysusers not found on host; boot will create fastrpc"
	fi
	fastrpc_gid=$(awk -F: '$1=="fastrpc"{print $3}' "$ROOT/etc/group" 2>/dev/null || true)
	if [ -n "${fastrpc_gid:-}" ]; then
		run chown "0:$fastrpc_gid" "$ROOT/var/lib/erhai/sensors"
		run chmod 0750 "$ROOT/var/lib/erhai/sensors"
	else
		warn "fastrpc group not present yet; /var/lib/erhai/sensors left root:root (boot sysusers+tmpfiles fix it)"
	fi
	if command -v systemd-tmpfiles >/dev/null 2>&1; then
		run systemd-tmpfiles --root="$ROOT" --create erhai-sensors.conf || warn "systemd-tmpfiles failed (non-fatal)"
	fi

	install_camera_ipa

	say "post-merge: glib-compile-schemas"
	if command -v glib-compile-schemas >/dev/null 2>&1; then
		run glib-compile-schemas "$ROOT/usr/share/glib-2.0/schemas" || die "glib-compile-schemas failed"
	else
		warn "glib-compile-schemas not found on host; run it inside the rootfs or the overrides/schemas are not active"
	fi

	say "post-merge: systemd-hwdb update (pogo/Bluetooth Esc keymap)"
	if command -v systemd-hwdb >/dev/null 2>&1; then
		run systemd-hwdb --root="$ROOT" update || warn "systemd-hwdb update failed; run it on the device"
	else
		warn "systemd-hwdb not found on host; run it on the device"
	fi

	if command -v update-desktop-database >/dev/null 2>&1; then
		run update-desktop-database -q "$ROOT/usr/share/applications" || true
	fi
}

# ------------------------------------------------------------ verify phase --
verify() {
	local python=python3
	[ "$DRY" = 1 ] && { say "dry-run: skipping verification"; return 0; }
	"$python" - "$ROOT" "$OVERLAY" "$STRICT" "$OVERLAY/install-overlay.sh" <<'PY'
import os, re, shutil, subprocess, sys, tempfile, glob

root, overlay, strict, self_path = sys.argv[1], sys.argv[2], sys.argv[3] == '1', sys.argv[4]
fails, warns, infos = [], [], []
def fail(m): fails.append(m)
def warn(m): warns.append(m)
def info(m): infos.append(m)

def rootpath(p):  # p relative to rootfs
    return os.path.join(root, p.lstrip('/'))

def exists_in_root(p):
    return os.path.lexists(rootpath(p))

# 1) critical payload present
rel = '7.4.0-rc2-erhai-dev-ge87020348141-af979cf31'
checks = {
    f'usr/lib/modules/{rel}/modules.dep': 'kernel modules index',
    f'usr/lib/modules/{rel}/modules.alias': 'kernel module aliases',
    'usr/lib/firmware/qcom/sm8750/OnePlus-Pad-2-Pro-tplg.bin': 'audio topology',
    'usr/lib/firmware/qcom/sm8750/erhai/adsp.mdt': 'ADSP firmware',
    'usr/lib/firmware/ath12k/WCN7860/hw2.0/amss.bin': 'Wi-Fi firmware',
    'usr/lib/erhai/sensors/bin/hexagonrpcd': 'sensor file server',
    'usr/lib/erhai/sensors/bin/ssccli': 'sensor CLI',
    'usr/lib/erhai/sensors/libexec/iio-sensor-proxy': 'private iio-sensor-proxy',
    'usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so': 'Iris VA driver',
    'usr/share/erhai-sensors/hexagonrpcd/sensors/config/json.lst': 'sensor configs',
    'usr/share/alsa/ucm2/conf.d/sm8750/OnePlus-Pad-2-Pro.conf': 'ALSA UCM',
    'usr/share/wireplumber/wireplumber.conf.d/51-erhai-speaker.conf': 'speaker gain clamp',
    'usr/sbin/erhai-bt-address': 'BT address tool',
    'usr/sbin/erhai-wifi-address': 'Wi-Fi address tool',
    'usr/libexec/erhai-physical-platform': 'physical-platform check',
    'etc/systemd/system/sysinit.target.wants/erhai-physical-platform.service': 'unit symlink',
    'etc/systemd/system/bluetooth.service.wants/erhai-bt-address.service': 'unit symlink',
    'etc/systemd/system/sleep.target.wants/erhai-sensors-sleep.service': 'unit symlink',
    'etc/systemd/system/timers.target.wants/tablet-charge-sample.timer': 'unit symlink',
    'etc/systemd/user/graphical-session.target.wants/erhai-speaker-rotation.service': 'unit symlink',
    'usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override': 'extension override',
}
for p, what in checks.items():
    if not exists_in_root(p):
        fail(f'missing {what}: /{p}')
# The kernel's wireless regulatory database comes from the BASE (newer Debian
# wireless-regdb, /etc/alternatives). The overlay intentionally does not ship it.
if not exists_in_root('usr/lib/firmware/regulatory.db'):
    warn('base has no /usr/lib/firmware/regulatory.db (install wireless-regdb; ath12k/kernel read it)')
else:
    info('base regulatory.db present (Debian wireless-regdb; overlay does not overwrite it)')

nko = len(glob.glob(rootpath(f'usr/lib/modules/{rel}/kernel/**/*.ko'), recursive=True))
if nko != 1560:
    fail(f'expected 1560 kernel modules, found {nko}')
else:
    info(f'kernel modules: {nko} .ko')
nfile = sum(len(f) for _, _, f in os.walk(rootpath('usr/lib/firmware'))) if os.path.isdir(rootpath('usr/lib/firmware')) else 0
info(f'firmware files: {nfile}')

# 2) symlink audit: no symlink may escape the rootfs
escapes = []
for dp, dns, fns in os.walk(root):
    # /proc, /sys, /dev and /run may be bind-mounted while the rootfs is being
    # assembled; never walk them (they are not part of the image).
    if dp == root:
        dns[:] = [d for d in dns if d not in ('proc', 'sys', 'dev', 'run')]
    for n in dns + fns:
        p = os.path.join(dp, n)
        if not os.path.islink(p):
            continue
        t = os.readlink(p)
        if t.startswith('/'):
            target = os.path.normpath(root + t)
        else:
            target = os.path.normpath(os.path.join(dp, t))
        if not (target == root or target.startswith(root + os.sep)):
            escapes.append((os.path.relpath(p, root), t))
if escapes:
    fail(f'{len(escapes)} symlink(s) escape the rootfs, e.g. {escapes[:3]}')
else:
    info('symlink audit: no symlink escapes the rootfs')

# 3) ELF NEEDED + GLIBC/GLIBCXX version needs, for every ELF in the overlay payload
def elf_files():
    for dp, _, fns in os.walk(overlay):
        rel = os.path.relpath(dp, overlay)
        # Firmware/modules are not ELF; docs are text; /usr/share/qcom/npu-dsp
        # holds DSP-side images and Android-runtime shared objects that are
        # never executed by the Debian userspace (no qcom-npu-runtime here).
        if rel.startswith(('usr/lib/firmware', 'usr/lib/modules', 'usr/share')):
            continue
        for f in fns:
            p = os.path.join(dp, f)
            if os.path.islink(p):
                continue
            try:
                with open(p, 'rb') as fh:
                    if fh.read(4) != b'\x7fELF':
                        continue
            except OSError:
                continue
            yield p

# libraries available in the target rootfs
libdirs = ['usr/lib/aarch64-linux-gnu', 'lib/aarch64-linux-gnu', 'usr/lib', 'lib',
           'usr/lib/erhai/sensors/lib', 'usr/lib/aarch64-linux-gnu/libcamera/ipa',
           'usr/libexec', 'usr/lib/systemd', 'usr/lib/aarch64-linux-gnu/gstreamer-1.0']
avail_libs = {}
for d in libdirs:
    dp = rootpath(d)
    if not os.path.isdir(dp):
        continue
    for f in os.listdir(dp):
        if '.so' in f:
            avail_libs.setdefault(f, os.path.join(dp, f))

def readelf(args, p):
    try:
        return subprocess.run(['readelf'] + args + [p], capture_output=True, text=True).stdout
    except FileNotFoundError:
        return ''

elfs = list(elf_files())
missing_needed, version_missing = {}, {}
for p in elfs:
    out = readelf(['-dW'], p)
    needed = re.findall(r'\(NEEDED\).*\[([^\]]+)\]', out)
    for n in needed:
        if n.startswith('ld-linux'):
            continue
        if n not in avail_libs:
            missing_needed.setdefault(os.path.relpath(p, overlay), []).append(n)
    # version needs from .gnu.version_r
    vout = readelf(['-VW'], p)
    cur = None
    for line in vout.splitlines():
        m = re.search(r'File: (\S+)\s+Cnt:', line)
        if m:
            cur = m.group(1)
            continue
        m = re.search(r'Name: (GLIBC_|GLIBCXX_|CXXABI_|GCC_|LIBPROTOBUF_C_)(\S+)\s+Flags:', line)
        if m and cur and not cur.startswith('libssc'):
            version_missing.setdefault(cur, set()).add(m.group(0).split()[1])
# check version names against the target libs
for lib, vers in sorted(version_missing.items()):
    target = avail_libs.get(lib)
    if not target:
        continue
    vout = readelf(['-VW'], target)
    have = set(re.findall(r'Name: (\S+)\s+Flags:', vout))
    # version definitions in the target are listed as 'Name: GLIBC_2.38  Flags: none  Index: ...'
    have |= set(re.findall(r'Name: ((?:GLIBC|GLIBCXX|CXXABI|GCC|LIBPROTOBUF_C)_\S+)\s+Flags:', vout))
    # also catch the plain 'Name: X' lines from the version definition section
    have |= set(re.findall(r'Name: ((?:GLIBC|GLIBCXX|CXXABI|GCC|LIBPROTOBUF_C)_[0-9.]+)', vout))
    missing = sorted(v for v in vers if v not in have)
    if missing:
        fail(f'{lib}: binary needs version symbols not in target: {missing}')
if missing_needed:
    msg = f'{len(missing_needed)} ELF(s) have NEEDED libraries absent from the rootfs: ' + \
          '; '.join(f'{k}: {v}' for k, v in list(missing_needed.items())[:6])
    fail(msg)
else:
    info(f'ELF dependency check: {len(elfs)} binaries, all NEEDED sonames resolve in the rootfs')
if version_missing:
    info('versioned symbol needs checked against target libc/libstdc++/protobuf-c/libgcc')

# 4) unit ExecStart binaries resolve (or are known runtime/optional paths)
known_optional = {'/dev/erhai-sensors-fastrpc', '/usr/bin/fcitx5'}
missing_units = []
# Only units the overlay ships (base Debian units such as rc-local/quotaon
# legitimately reference optional binaries that are not installed).
for base in ['etc/systemd/system', 'usr/lib/systemd/system', 'usr/lib/systemd/user']:
    bp = os.path.join(overlay, base)
    if not os.path.isdir(bp):
        continue
    for dp, _, fns in os.walk(bp):
        for f in fns:
            p = os.path.join(dp, f)
            if os.path.islink(p) or not f.endswith(('.service', '.timer', '.conf', '.socket')):
                continue
            try:
                txt = open(p, errors='replace').read()
            except OSError:
                continue
            for m in re.finditer(r'^(ExecStart|ExecStop|ExecStopPost|ExecCondition|BindReadOnlyPaths)=(.*)$', txt, re.M):
                val = m.group(2).strip()
                if not val:
                    continue
                tok = val.split()[0].split(':')[0]
                if not tok.startswith('/'):
                    continue
                if tok in known_optional:
                    continue
                if not exists_in_root(tok):
                    missing_units.append((os.path.relpath(p, overlay), tok))
if missing_units:
    fail(f'unit(s) reference binaries absent from rootfs: {missing_units[:8]}')
else:
    info('systemd unit binaries: all ExecStart/ExecStop/ExecCondition paths resolve (fcitx5 optional, fastrpc node runtime)')

# 5) compiled schemas + hwdb
gs = rootpath('usr/share/glib-2.0/schemas/gschemas.compiled')
if os.path.exists(gs):
    blob = open(gs, 'rb').read()
    for schema in (b'org.gnome.shell.extensions.tablet-charge', b'org.gnome.shell.extensions.kimpanel'):
        if schema not in blob:
            fail(f'schema {schema.decode()} missing from gschemas.compiled (run glib-compile-schemas)')
    if b'erhai-torch@erhai.local' not in blob:
        warn('enabled-extensions override not visible in gschemas.compiled (run glib-compile-schemas)')
    info('gschemas.compiled contains the tablet-charge/kimpanel extension schemas')
else:
    fail('usr/share/glib-2.0/schemas/gschemas.compiled missing (run glib-compile-schemas)')

hwdb_candidates = [rootpath('etc/udev/hwdb.bin'), rootpath('usr/lib/udev/hwdb.bin'), rootpath('var/lib/systemd/hwdb/hwdb.bin')]
hw = next((h for h in hwdb_candidates if os.path.exists(h)), None)
if hw:
    # Do not grep hwdb.bin: its keys/values are trie-compressed and plain
    # strings are missing even when the entry is present (false negative seen
    # on the merged tree). Query the compiled database instead.
    qout = ''
    try:
        for pattern in ('evdev:name:OnePlus Pad 2 Pro Keyboard Consumer Control:*',
                        'evdev:name:COOSTART-OP132 Consumer Control:*',
                        'evdev:input:b0005v22D9p3869*'):
            q = subprocess.run(['systemd-hwdb', '--root=' + root, 'query', pattern],
                               capture_output=True, text=True, timeout=30)
            qout += q.stdout + q.stderr
        if 'KEYBOARD_KEY_c0224=esc' in qout and 'ID_INPUT_KEYBOARD=1' in qout:
            info(f'hwdb query: pogo/Bluetooth cover keymap resolves '
                 f'(ID_INPUT_KEYBOARD=1, KEYBOARD_KEY_c0224=esc) from {os.path.relpath(hw, root)}')
        else:
            warn(f'hwdb query did not return the cover keymap: {qout.strip()[:160]!r} (run systemd-hwdb update)')
    except (OSError, subprocess.SubprocessError) as e:
        warn(f'systemd-hwdb query failed ({e}); cannot verify cover keymap')
else:
    warn('no compiled hwdb.bin found (run systemd-hwdb update)')

# 6) optional: run the rootfs' own arm64 vainfo under qemu-user with --display
#    drm --device /dev/dri/renderD128, mapping the rootfs and /dev into a
#    temporary sysroot. The host has no iris /dev/video*, so the driver init is
#    expected to fail at its V4L2 probe; what must show up is libva 1.22 opening
#    v4l2_drv_video.so and resolving __vaDriverInit_1_0.
if os.geteuid() == 0 and os.path.exists(rootpath('usr/bin/vainfo')) and         shutil.which('qemu-aarch64') and os.path.exists('/dev/dri/renderD128'):
    sysroot = tempfile.mkdtemp(prefix='erhai-vainfo-')
    try:
        for name, target in (('usr', root + '/usr'), ('lib', root + '/usr/lib'),
                             ('etc', root + '/etc'), ('dev', '/dev')):
            os.symlink(target, os.path.join(sysroot, name))
        env = dict(os.environ, LIBVA_MESSAGING_LEVEL='2', LIBVA_DRIVER_NAME='v4l2',
                   LIBVA_DRIVERS_PATH='/usr/lib/aarch64-linux-gnu/dri',
                   LD_LIBRARY_PATH='/lib/aarch64-linux-gnu:/usr/lib/aarch64-linux-gnu',
                   PATH='/usr/bin:/bin', HOME='/tmp')
        r = subprocess.run(['qemu-aarch64', '-L', sysroot, rootpath('usr/bin/vainfo'),
                            '--display', 'drm', '--device', '/dev/dri/renderD128'],
                           capture_output=True, text=True, timeout=90, env=env)
        out = r.stdout + r.stderr
        loaded = 'v4l2_drv_video.so' in out and (
            'Found init function __vaDriverInit_1_0' in out or
            'Found init function __vaDriverInit_1_23' in out)
        if loaded:
            info('vainfo: libva 1.22 (VA-API 1.22) opened v4l2_drv_video.so and resolved the driver init '
                 '(__vaDriverInit_1_0 alias); the probe then fails only because this host has '
                 'no iris /dev/video* nodes (expected)')
        else:
            warn('vainfo did not show the Iris driver init; output tail: ' +
                 ' | '.join(out.strip().splitlines()[-4:]))
    except (OSError, subprocess.SubprocessError) as e:
        warn(f'vainfo check skipped: {e}')
    finally:
        shutil.rmtree(sysroot, ignore_errors=True)
else:
    info('vainfo probe skipped (needs root + /dev/dri/renderD128 + qemu-aarch64; '
         'driver loading is verified in driver-work/iris-va-libva222-test.log)')

for m in infos: print(f'[verify] INFO: {m}')
for m in warns: print(f'[verify] WARN: {m}')
for m in fails: print(f'[verify] FAIL: {m}')
print(f'[verify] summary: {len(fails)} failures, {len(warns)} warnings, {len(infos)} checks')
if fails and strict:
    sys.exit(1)
sys.exit(0)
PY
}

say "rootfs: $ROOT"
say "overlay: $OVERLAY"
case "$MODE" in
apply)
	apply_payload
	[ "$DRY" = 1 ] || post_merge
	verify
	;;
post)
	post_merge
	verify
	;;
verify)
	verify
	;;
esac

say "done."
cat <<EOF
[overlay] notes:
  * Sensor registry is per-unit data and is not shipped. Until it is imported the
    sensor stack stays inactive by design:
      erhai-sensors-import-registry <copy of /mnt/vendor/persist/sensors> [--socinfo <copy of /sys/devices/soc0>]
      then reboot.
  * Bluetooth/Wi-Fi identities are derived on first boot into /var/lib/erhai/.
  * GNOME 48: erhai-torch and charge-indicator are enabled system-wide by
    99_erhai-extensions.gschema.override; kimpanel is installed but needs Fcitx 5.
  * Run "erhai-audio-speaker status" / "erhai-bt-address --show" / "erhai-wifi-address --show"
    on the device to inspect the stack.
EOF

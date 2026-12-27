#!/usr/bin/env bash
# Apply the device overlay + switch scripts + Android backup to the Debian
# forky base, add small first-boot helpers, and build the ext4 rootfs image.
# The same script works for Debian 14 stable once SUITE=stable is used; no
# package-version-specific patch is applied here (the old Debian 13 Mesa 26.1.6
# A830 fix moved to OBSOLETE/).
# Run as root (qemu binfmt is available on this host).
set -euo pipefail
cd -- "$(dirname -- "$0")"
BUILD=$PWD
ROOTFS=${ROOTFS:-$BUILD/forky-rootfs}
OVERLAY=$BUILD/overlay
SCRIPTS=$BUILD/scripts
IMG=${IMG:-$BUILD/rootfs-forky.img}
IMG_SIZE=${IMG_SIZE:-8000000000}
ROOT_UUID=${ROOT_UUID:-8f43c5a2-7c1e-4d2b-9a35-1e4b7c9d2f10}
ASSETS=$BUILD/assets

[ "$(id -u)" -eq 0 ] || { echo "run as root: echo dsh | sudo -S $0" >&2; exit 1; }
[ -f "$ROOTFS/etc/os-release" ] || { echo "base rootfs missing: $ROOTFS" >&2; exit 1; }
grep -q '^ID=debian' "$ROOTFS/etc/os-release" || { echo "not a Debian rootfs" >&2; exit 1; }
[ -f "$SCRIPTS/skyward-to-android" ] || { echo "scripts missing: $SCRIPTS" >&2; exit 1; }
[ -d "$OVERLAY/usr/lib/modules" ] || { echo "overlay missing modules: $OVERLAY" >&2; exit 1; }

echo "== applying overlay =="
"$OVERLAY/install-overlay.sh" --root "$ROOTFS"

echo "== refreshing module dependency metadata =="
if command -v depmod >/dev/null 2>&1; then
	for md in "$ROOTFS"/usr/lib/modules/*/; do
		[ -d "$md" ] || continue
		depmod -b "$ROOTFS" "$(basename "$md")" 2>/dev/null || echo "WARN: depmod failed for $md" >&2
	done
fi

echo "== installing switch scripts =="
install -m 0755 "$SCRIPTS/skyward-to-android" "$ROOTFS/usr/sbin/skyward-to-android"
install -m 0755 "$SCRIPTS/skyward-to-android-via-recovery" "$ROOTFS/usr/sbin/skyward-to-android-via-recovery"
install -m 0755 "$SCRIPTS/skyward-status" "$ROOTFS/usr/sbin/skyward-status"
install -m 0755 "$SCRIPTS/skyward-request-debian" "$ROOTFS/usr/sbin/skyward-request-debian"
install -m 0755 "$SCRIPTS/skyward-backup-android" "$ROOTFS/usr/sbin/skyward-backup-android"
install -m 0755 "$SCRIPTS/skyward-store-extract" "$ROOTFS/usr/sbin/skyward-store-extract"
install -m 0755 "$SCRIPTS/erhai-gpu-diag" "$ROOTFS/usr/sbin/erhai-gpu-diag"
install -m 0755 "$SCRIPTS/erhai-bt-diag" "$ROOTFS/usr/sbin/erhai-bt-diag"
install -m 0755 "$SCRIPTS/erhai-hw-diag" "$ROOTFS/usr/sbin/erhai-hw-diag"
install -m 0755 "$SCRIPTS/erhai-compat-report" "$ROOTFS/usr/sbin/erhai-compat-report"
for extra in erhai-camera-diag erhai-flashlight-diag erhai-media-diag erhai-media-av1 erhai-torch-state \
	erhai-permission-fix erhai-system-audit erhai-power-diag erhai-charge-suspend; do
	[ -f "$SCRIPTS/$extra" ] && install -m 0755 "$SCRIPTS/$extra" "$ROOTFS/usr/sbin/$extra"
done
# user-facing helpers (default user PATH has /usr/bin, not /usr/sbin)
for extra in erhai-torch-ctl erhai-chrome-camera; do
	[ -f "$SCRIPTS/$extra" ] && install -m 0755 "$SCRIPTS/$extra" "$ROOTFS/usr/bin/$extra"
done
install -d -m 0755 "$ROOTFS/usr/share/erhai-dualboot/compat"
install -m 0644 "$BUILD/compat/matrix.json" "$ROOTFS/usr/share/erhai-dualboot/compat/matrix.json"

echo "== installing shared switch helpers =="
install -m 0644 "$SCRIPTS/skyward-switch-common.sh" "$ROOTFS/usr/sbin/skyward-switch-common.sh"
# forky Mesa 26.3+ supports the Adreno 830 speedbin ID natively; the Debian 13
# Mesa 26.1.6 binary patch now lives in OBSOLETE/debian13-backports/.

echo "== installing Android restore set =="
install -d -m 0755 "$ROOTFS/usr/share/erhai-dualboot/android"
for f in boot.img init_boot.img vendor_boot.img dtbo.img SHA256SUMS; do
	[ -f "$SCRIPTS/android-backup/$f" ] || { echo "missing Android image $f" >&2; exit 1; }
	install -m 0644 "$SCRIPTS/android-backup/$f" "$ROOTFS/usr/share/erhai-dualboot/android/$f"
done
install -d -m 0755 "$ROOTFS/usr/share/erhai-dualboot/android-custom"
install -m 0644 "$ASSETS/android-custom-README.txt" "$ROOTFS/usr/share/erhai-dualboot/android-custom/README.txt"

echo "== installing first-boot helpers and desktop entries =="
install -m 0755 "$ASSETS/erhai-growroot" "$ROOTFS/usr/local/sbin/erhai-growroot"
install -m 0644 "$ASSETS/erhai-growroot.service" "$ROOTFS/etc/systemd/system/erhai-growroot.service"
mkdir -p "$ROOTFS/etc/systemd/system/multi-user.target.wants" "$ROOTFS/etc/systemd/system/sysinit.target.wants"
ln -sfn /etc/systemd/system/erhai-growroot.service "$ROOTFS/etc/systemd/system/multi-user.target.wants/erhai-growroot.service"
install -m 0644 "$ASSETS/erhai-switch-to-android.desktop" "$ROOTFS/usr/share/applications/erhai-switch-to-android.desktop"
install -m 0755 "$ASSETS/erhai-import-sensors-from-persist" "$ROOTFS/usr/local/sbin/erhai-import-sensors-from-persist"
install -m 0644 "$ASSETS/erhai-sensors-import-persist.service" "$ROOTFS/etc/systemd/system/erhai-sensors-import-persist.service"
ln -sfn /etc/systemd/system/erhai-sensors-import-persist.service "$ROOTFS/etc/systemd/system/sysinit.target.wants/erhai-sensors-import-persist.service"
# GPU/display clock modules are loaded before udev coldplug so built-in msm
# can complete its deferred probe.
install -d -m 0755 "$ROOTFS/etc/modules-load.d"
install -m 0644 "$ASSETS/erhai-gpu.conf" "$ROOTFS/etc/modules-load.d/erhai-gpu.conf"
# QEMU test console; inert on erhai where ttyAMA0 does not exist.
mkdir -p "$ROOTFS/etc/systemd/system/getty.target.wants"
ln -sfn /usr/lib/systemd/system/serial-getty@.service "$ROOTFS/etc/systemd/system/getty.target.wants/serial-getty@ttyAMA0.service"
# A local text console for rescue/root login (GDM owns tty1).
ln -sfn /usr/lib/systemd/system/getty@.service "$ROOTFS/etc/systemd/system/getty.target.wants/getty@tty2.service"

echo "== optional upower check =="
if ! chroot "$ROOTFS" dpkg-query -W -f='${Status}\n' upower 2>/dev/null | grep -q 'install ok installed'; then
	echo "upower missing; attempting install inside chroot"
	if [ ! -s "$ROOTFS/etc/resolv.conf" ] && [ ! -L "$ROOTFS/etc/resolv.conf" ]; then
		printf 'nameserver 1.1.1.1\n' > "$ROOTFS/etc/resolv.conf"
	fi
	mountpoint -q "$ROOTFS/proc" || mount -t proc proc "$ROOTFS/proc"
	mountpoint -q "$ROOTFS/sys" || mount -t sysfs sysfs "$ROOTFS/sys"
	mountpoint -q "$ROOTFS/dev" || mount --bind /dev "$ROOTFS/dev"
	chroot "$ROOTFS" env DEBIAN_FRONTEND=noninteractive apt-get update -qq || true
	chroot "$ROOTFS" env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq upower || echo "WARNING: upower install failed; battery UI may be degraded" >&2
	umount "$ROOTFS/dev" 2>/dev/null || true
	umount "$ROOTFS/sys" 2>/dev/null || true
	umount "$ROOTFS/proc" 2>/dev/null || true
fi

echo "== post-install fixes =="
# An empty writable machine-id lets systemd generate and persist a unique ID on
# first boot; a read-only empty file only yields a transient one.
[ -f "$ROOTFS/etc/machine-id" ] && chmod 0644 "$ROOTFS/etc/machine-id"
# Do NOT chown -R /etc or /usr here: chown(2) clears setuid/setgid bits and
# capabilities, which breaks sudo/su/passwd/pkexec/ssh-agent etc. Package and
# overlay files are already root-owned; only fix the state directories.
chown -R root:root "$ROOTFS/var/lib/erhai" "$ROOTFS/var/lib/tablet-charge" 2>/dev/null || true
# Restore the setuid/setgid set of the Debian packages (idempotent; see the
# script for the list and the incident that motivated it).
sh "$BUILD/restore-setuid.sh" "$ROOTFS" >/dev/null
# Clean package caches/lists to reduce image size.
rm -rf "$ROOTFS/var/cache/apt/archives"/*.deb "$ROOTFS/var/lib/apt/lists"/* "$ROOTFS/var/cache/apt/pkgcache.bin" "$ROOTFS/var/cache/apt/srcpkgcache.bin" 2>/dev/null || true
mkdir -p "$ROOTFS/var/cache/apt/archives/partial" "$ROOTFS/var/lib/apt/lists/partial"
# A copy of this README for the installed system.
install -d -m 0755 "$ROOTFS/usr/share/doc/erhai-debian"
install -m 0644 "$ASSETS/README.firstboot.md" "$ROOTFS/usr/share/doc/erhai-debian/FIRSTBOOT.md"
[ -f "$BUILD/../README.md" ] && install -m 0644 "$BUILD/../README.md" "$ROOTFS/usr/share/doc/erhai-debian/README.md" || true

echo "== generating rootfs permission manifest =="
install -d -m 0755 "$ROOTFS/usr/share/erhai-permissions"
python3 "$BUILD/gen-permission-manifest.py" "$ROOTFS" "$ROOTFS/usr/share/erhai-permissions/rootfs-manifest.tsv.gz"

echo "== checking tree size =="
TREE_BYTES=$(du -sb --one-file-system "$ROOTFS" | awk '{print $1}')
echo "tree bytes: $TREE_BYTES"
echo "image size: $IMG_SIZE"

echo "== building ext4 image =="
case "$IMG_SIZE" in *[!0-9]*|'') echo "IMG_SIZE must be a decimal byte count (currently $IMG_SIZE)" >&2; exit 1 ;; esac
[ $((IMG_SIZE % 4096)) -eq 0 ] || { echo "IMG_SIZE must be a multiple of 4096" >&2; exit 1; }
BLOCKS=$((IMG_SIZE / 4096))
rm -f "$IMG"
/usr/sbin/mke2fs -q -t ext4 -b 4096 -m 0 -L erhai-debian -U "$ROOT_UUID" \
	-E lazy_itable_init=0,lazy_journal_init=0,root_owner=0:0 \
	-d "$ROOTFS" "$IMG" "$BLOCKS"
/usr/sbin/e2fsck -fn "$IMG" > "$BUILD/e2fsck-rootfs.log" 2>&1 || { cat "$BUILD/e2fsck-rootfs.log"; exit 1; }
/usr/sbin/dumpe2fs -h "$IMG" > "$BUILD/dumpe2fs-rootfs.txt" 2>&1
sha256sum "$IMG" > "$BUILD/rootfs.img.sha256"
ls -lh "$IMG"
cat "$BUILD/rootfs.img.sha256"
echo "done. next: pack/build-skyward-pack.sh $IMG"

#!/bin/bash
# One-time post-build addition of `upower` to the delivered base rootfs.
#
# Why: driver-port's overlay needs the UPower daemon for GNOME Shell battery /
# power UI and the charge-indicator extension. In Debian 13 upower is a hard
# Depends of gnome-session-bin (1.90.9-1), so it is installed by the main
# mmdebstrap pass; packages.list also names it explicitly and customize.sh
# enables upower.service (WantedBy=graphical.target).
# This script is the idempotent post-build safety net: if upower is present it
# just ensures upower.service is enabled; if a future dependency change ever
# drops it, it installs upower via apt (and enables the service).
#
# Usage (as root): echo dsh | sudo -S ./finalize-upower.sh [ROOTFS]
set -euo pipefail

WORKDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BUILD_DIR=$(cd "$WORKDIR/.." && pwd)
ROOTFS=${1:-$BUILD_DIR/debian-rootfs}
LOG=$WORKDIR/logs/upower-install.log
export ROOTFS LOG
mkdir -p "$WORKDIR/logs"
log() { printf '[erhai-upower] %s\n' "$*"; }
exec > >(tee -a "$LOG") 2>&1

[ "$(id -u)" -eq 0 ] || { echo "must run as root" >&2; exit 1; }
[ -d "$ROOTFS/etc" ] || { echo "rootfs not found: $ROOTFS" >&2; exit 1; }
if chroot "$ROOTFS" dpkg-query -W upower >/dev/null 2>&1; then
  log "upower already installed ($(chroot "$ROOTFS" dpkg-query -W -f='${Version}' upower)); ensuring upower.service is enabled"
  systemctl --root="$ROOTFS" enable upower.service
  log "upower.service: $(systemctl --root="$ROOTFS" is-enabled upower.service 2>/dev/null || true)"
  exit 0
fi

mounted_proc=0; mounted_sys=0; mounted_dev=0
resolv_target=$(readlink "$ROOTFS/etc/resolv.conf" 2>/dev/null || true)
cleanup() {
  set +e
  if [ -n "$resolv_target" ]; then
    rm -f "$ROOTFS/etc/resolv.conf"
    ln -s "$resolv_target" "$ROOTFS/etc/resolv.conf"
  fi
  [ "$mounted_dev" = 1 ] && umount "$ROOTFS/dev"
  [ "$mounted_proc" = 1 ] && umount "$ROOTFS/proc"
  [ "$mounted_sys" = 1 ] && umount "$ROOTFS/sys"
}
trap cleanup EXIT

log "mounting /proc /sys /dev for the apt run"
mount -t proc proc "$ROOTFS/proc"; mounted_proc=1
mount -t sysfs sysfs "$ROOTFS/sys"; mounted_sys=1
mount --bind /dev "$ROOTFS/dev"; mounted_dev=1

# /etc/resolv.conf points at systemd-resolved's stub (not running in chroot);
# use the host resolver just for this apt run, then restore the symlink.
log "temporarily using host resolv.conf for apt (${resolv_target:-regular})"
rm -f "$ROOTFS/etc/resolv.conf"
cp /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

chroot "$ROOTFS" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  DEBIAN_FRONTEND=noninteractive LC_ALL=C apt-get update
chroot "$ROOTFS" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  DEBIAN_FRONTEND=noninteractive LC_ALL=C apt-get install -y --no-install-recommends upower
log "installed upower $(chroot "$ROOTFS" dpkg-query -W -f='${Version}' upower)"

log "enabling upower.service (WantedBy=graphical.target)"
systemctl --root="$ROOTFS" enable upower.service
chroot "$ROOTFS" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin apt-get clean
rm -rf "$ROOTFS"/var/lib/apt/lists/* 2>/dev/null || true
find "$ROOTFS/var/lib/apt/lists" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null || true

# Refresh inventory now that upower + deps are installed.
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W \
  -f='${Package}\t${Version}\t${Architecture}\n' 2>/dev/null \
  | LC_ALL=C sort > "$WORKDIR/packages-installed.tsv"
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W \
  -f='${Package}\t${Version}\n' 2>/dev/null \
  | LC_ALL=C sort > "$WORKDIR/packages-installed.txt"
log "inventory refreshed: $(wc -l < "$WORKDIR/packages-installed.tsv") packages"
log "upower addition done"

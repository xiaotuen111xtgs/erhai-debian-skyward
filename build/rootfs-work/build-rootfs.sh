#!/bin/bash
# Reproducible Debian forky (testing, Debian 14) arm64 rootfs builder for the OnePlus Pad 2
# Pro ("erhai") Debian + Skyward dual-boot project.
#
# What it builds
#   A Debian forky (testing) arm64 rootfs directory (build/forky-build/forky-rootfs):
#   GNOME 51 + GDM + Firefox ESR, NetworkManager, BlueZ, PipeWire 1.6 /
#   WirePlumber 0.5 / libcamera 0.8 / Mesa 26.3.x and the erhai userspace
#   dependencies (tuned/tuned-ppd, systemd-zram-generator, iio-sensor-proxy 3.9
#   with libssc, libqmi/libqrtr/libprotobuf-c, python3-pyudev/numpy/gst, ...).
#   Standard forky suites only: NO backports and NO version pins, so the
#   installed system keeps working across Debian 14 stable, sid and later
#   releases. No Debian kernel, no firmware packages: /usr/lib/modules,
#   /usr/lib/firmware and the erhai-specific /usr/share and /usr/libexec payload
#   come from build/overlay (applied separately).
#
# Usage (from anywhere, as root):
#   echo dsh | sudo -S ./build-rootfs.sh
#   ROOTFS=/some/dir ./build-rootfs.sh        # override output directory
#   LOG_DIR=... ./build-rootfs.sh             # override log directory
#
# Requirements: mmdebstrap, qemu-user binfmt for aarch64, root (chroot mode),
# network access to deb.debian.org, >= 4 GiB free disk for the rootfs.
#
# Outputs:
#   build/debian-rootfs/                       extracted rootfs tree
#   build/rootfs-work/logs/mmdebstrap.log      full mmdebstrap transcript
#   build/rootfs-work/logs/build-*.log         this script's transcript
#   build/rootfs-work/packages-installed.tsv   dpkg-query package+version list
#   build/rootfs-work/packages-installed.txt   human-readable package list
#   build/rootfs-work/build-result.txt         summary (versions, size, rc)
set -euo pipefail

WORKDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BUILD_DIR=$(cd "$WORKDIR/.." && pwd)
ROOTFS=${ROOTFS:-$BUILD_DIR/forky-rootfs}
LOG_DIR=${LOG_DIR:-$WORKDIR/logs}
MMDEBSTRAP_LOG=${MMDEBSTRAP_LOG:-$LOG_DIR/mmdebstrap.log}
BUILD_LOG=${BUILD_LOG:-$LOG_DIR/build-$(date +%Y%m%d-%H%M%S).log}
export ROOTFS_WORK="$WORKDIR"
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8

mkdir -p "$LOG_DIR"
# Transcript of the orchestrator (mmdebstrap has its own log below).
exec > >(tee -a "$BUILD_LOG") 2>&1

log() { printf '[erhai-rootfs] %s\n' "$*"; }
die() { printf '[erhai-rootfs] ERROR: %s\n' "$*" >&2; exit 1; }

log "start $(date -Is); workdir=$WORKDIR rootfs=$ROOTFS"
log "logs: build=$BUILD_LOG mmdebstrap=$MMDEBSTRAP_LOG"

# --- preconditions ---------------------------------------------------------
[ "$(id -u)" -eq 0 ] || die "must run as root (mmdebstrap chroot mode); use: echo dsh | sudo -S $0"
command -v mmdebstrap >/dev/null || die "mmdebstrap not installed"
command -v qemu-aarch64-static >/dev/null || die "qemu-aarch64-static not installed"
[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ] || die "qemu-aarch64 binfmt is not registered"
for f in sources.list apt-preferences packages.list hooks/setup.sh hooks/customize.sh; do
  [ -e "$WORKDIR/$f" ] || die "missing $WORKDIR/$f"
done
[ -x "$WORKDIR/hooks/setup.sh" ] || chmod +x "$WORKDIR/hooks/setup.sh"
[ -x "$WORKDIR/hooks/customize.sh" ] || chmod +x "$WORKDIR/hooks/customize.sh"

# Refuse dangerous ROOTFS overrides before rm -rf.
case "$ROOTFS" in
  /|/home|/home/deepseekharness|"$BUILD_DIR"|"$WORKDIR"|"$HOME"|"") die "refusing unsafe ROOTFS='$ROOTFS'" ;;
esac
case "$ROOTFS" in
  "$BUILD_DIR"/*) ;;
  *) die "ROOTFS must live under $BUILD_DIR (got $ROOTFS)" ;;
esac

avail_kb=$(df -Pk "$BUILD_DIR" | awk 'NR==2 {print $4}')
log "free disk under $BUILD_DIR: $((avail_kb / 1024 / 1024)) GiB"
[ "$avail_kb" -gt 6000000 ] || die "less than ~6 GiB free for the rootfs build"

# --- fresh target ----------------------------------------------------------
if [ -e "$ROOTFS" ]; then
  log "removing previous rootfs at $ROOTFS"
  rm -rf --one-file-system "$ROOTFS"
fi

# --- package list ----------------------------------------------------------
mapfile -t PKGS < <(sed -e 's/#.*//' -e 's/[[:space:]]*$//' "$WORKDIR/packages.list" | grep -v '^$')
[ "${#PKGS[@]}" -gt 100 ] || die "package list looks wrong (${#PKGS[@]} entries)"
log "package list: ${#PKGS[@]} explicit entries from packages.list"

# --- build -----------------------------------------------------------------
log "starting mmdebstrap $(mmdebstrap --version) at $(date -Is)"
log "command: mmdebstrap --mode=root --arch=arm64 --variant=apt --components=main,contrib,non-free-firmware --include=<${#PKGS[@]} pkgs> forky $ROOTFS http://deb.debian.org/debian"

set +e
mmdebstrap \
  --mode=root \
  --arch=arm64 \
  --variant=apt \
  --components=main,contrib,non-free-firmware \
  --include="${PKGS[*]}" \
  --setup-hook="$WORKDIR/hooks/setup.sh" \
  --customize-hook="$WORKDIR/hooks/customize.sh" \
  forky "$ROOTFS" http://deb.debian.org/debian 2>&1 | tee -a "$MMDEBSTRAP_LOG"
rc=${PIPESTATUS[0]}
set -e
log "mmdebstrap finished with rc=$rc at $(date -Is)"
[ "$rc" -eq 0 ] || die "mmdebstrap failed (rc=$rc); see $MMDEBSTRAP_LOG"

# --- post-build fixups -----------------------------------------------------
# mmdebstrap cleanup empties /etc/machine-id and removes
# /var/lib/dbus/machine-id (its reproducibility cleanup). Restore the dbus
# symlink so D-Bus and systemd agree from first boot; the empty
# /etc/machine-id makes systemd generate a unique ID on the tablet.
log "post: restoring /var/lib/dbus/machine-id -> /etc/machine-id symlink"
install -d -m 0755 "$ROOTFS/var/lib/dbus"
rm -f "$ROOTFS/var/lib/dbus/machine-id"
ln -s /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"
rm -f "$ROOTFS/etc/machine-id"
: > "$ROOTFS/etc/machine-id"
chmod 0444 "$ROOTFS/etc/machine-id"

# /etc/resolv.conf symlink and /etc/hostname are written by customize.sh and
# survive mmdebstrap cleanup; make sure the symlink did not get clobbered.
if [ ! -L "$ROOTFS/etc/resolv.conf" ]; then
  log "post: restoring /etc/resolv.conf symlink to systemd-resolved stub"
  rm -f "$ROOTFS/etc/resolv.conf"
  ln -s ../run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"
fi

install -d -m 0755 "$ROOTFS/usr/lib/modules" "$ROOTFS/usr/lib/firmware" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys"

# --- package inventory (dpkg-query) ---------------------------------------
log "post: writing package inventory with dpkg-query"
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W \
  -f='${Package}\t${Version}\t${Architecture}\n' 2>/dev/null \
  | LC_ALL=C sort > "$WORKDIR/packages-installed.tsv"
if [ ! -s "$WORKDIR/packages-installed.tsv" ]; then
  log "post: host dpkg-query --admindir returned nothing; retrying inside chroot"
  chroot "$ROOTFS" dpkg-query -W -f='${Package}\t${Version}\t${Architecture}\n' \
    | LC_ALL=C sort > "$WORKDIR/packages-installed.tsv"
fi
[ -s "$WORKDIR/packages-installed.tsv" ] || die "package inventory is empty"
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W \
  -f='${Package}\t${Version}\n' 2>/dev/null \
  | LC_ALL=C sort > "$WORKDIR/packages-installed.txt" || true
log "post: packages installed: $(wc -l < "$WORKDIR/packages-installed.tsv")"

# --- summary ---------------------------------------------------------------
size_bytes=$(du -sb --one-file-system "$ROOTFS" | awk '{print $1}')
size_human=$(du -sh --one-file-system "$ROOTFS" | awk '{print $1}')
log "rootfs size: $size_human ($size_bytes bytes)"

{
  echo "rootfs=$ROOTFS"
  echo "built_at=$(date -Is)"
  echo "mmdebstrap_rc=$rc"
  echo "package_count=$(wc -l < "$WORKDIR/packages-installed.tsv")"
  echo "rootfs_bytes=$size_bytes"
  echo "rootfs_size=$size_human"
} > "$WORKDIR/build-result.txt"

# --- verification ----------------------------------------------------------
if [ -x "$WORKDIR/verify-rootfs.sh" ]; then
  log "running verify-rootfs.sh"
  set +e
  "$WORKDIR/verify-rootfs.sh" "$ROOTFS" 2>&1 | tee -a "$WORKDIR/logs/verify.log"
  vrc=${PIPESTATUS[0]}
  set -e
  log "verify-rootfs.sh rc=$vrc"
  echo "verify_rc=$vrc" >> "$WORKDIR/build-result.txt"
else
  log "verify-rootfs.sh not present; skipping verification"
fi

log "done at $(date -Is); rootfs=$ROOTFS ($size_human)"
log "next: apply build/overlay and build/verify/verify_rootfs.py; see docs/BUILDING.md"

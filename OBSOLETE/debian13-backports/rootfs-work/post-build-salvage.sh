#!/bin/bash
set -euo pipefail
WORKDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BUILD=$(cd "$WORKDIR/.." && pwd)
ROOTFS=${ROOTFS:-$BUILD/debian-rootfs}
install -d -m 0755 "$ROOTFS/var/lib/dbus"
rm -f "$ROOTFS/var/lib/dbus/machine-id"
ln -s /etc/machine-id "$ROOTFS/var/lib/dbus/machine-id"
rm -f "$ROOTFS/etc/machine-id"
: > "$ROOTFS/etc/machine-id"
chmod 0444 "$ROOTFS/etc/machine-id"
if [ ! -L "$ROOTFS/etc/resolv.conf" ]; then
  rm -f "$ROOTFS/etc/resolv.conf"
  ln -s ../run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"
fi
install -d -m 0755 "$ROOTFS/usr/lib/modules" "$ROOTFS/usr/lib/firmware" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys"
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Package}\t${Version}\t${Architecture}\n' 2>/dev/null | LC_ALL=C sort > "$WORKDIR/packages-installed.tsv"
dpkg-query --admindir="$ROOTFS/var/lib/dpkg" -W -f='${Package}\t${Version}\n' 2>/dev/null | LC_ALL=C sort > "$WORKDIR/packages-installed.txt"
size_bytes=$(du -sb --one-file-system "$ROOTFS" | awk '{print $1}')
size_human=$(du -sh --one-file-system "$ROOTFS" | awk '{print $1}')
{
  echo "rootfs=$ROOTFS"
  echo "built_at=$(date -Is)"
  echo "note=salvaged after customize hook update-locale path fix; packages from mmdebstrap install phase reused"
  echo "package_count=$(wc -l < "$WORKDIR/packages-installed.tsv")"
  echo "rootfs_bytes=$size_bytes"
  echo "rootfs_size=$size_human"
} > "$WORKDIR/build-result.txt"
echo "rootfs size: $size_human ($size_bytes bytes); packages: $(wc -l < "$WORKDIR/packages-installed.tsv")"

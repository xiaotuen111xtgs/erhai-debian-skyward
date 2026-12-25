#!/bin/bash
# mmdebstrap customize hook for the erhai Debian forky (testing) arm64 rootfs.
#
# Runs on the host, as root, with $1 = new rootfs directory, after all
# packages are installed and before mmdebstrap cleanup. Everything here is
# host-side file writing or chroot commands executed through qemu-user
# binfmt (e.g. locale-gen, useradd, chpasswd).
#
# Design notes:
#  * /etc/fstab intentionally has NO root entry: the erhai/Skyward initramfs
#    mounts the root ext4 image (inside the userdata area) read-write before
#    switch_root, so a root line could race systemd-remount-fs/udev.
#  * /usr/lib/modules, /usr/lib/firmware and the erhai-specific /usr/share
#    and /usr/libexec payload are left for build/overlay. Nothing here writes
#    erhai firmware, kernel modules, UCM, tuned profiles, or erhai services.
set -euo pipefail

root="$1"
work="${ROOTFS_WORK:?ROOTFS_WORK must point at build/rootfs-work}"
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

log() { printf '[erhai-rootfs:customize] %s\n' "$*"; }
die() { printf '[erhai-rootfs:customize] ERROR: %s\n' "$*" >&2; exit 1; }
in_chroot() { chroot "$root" env PATH="$PATH" DEBIAN_FRONTEND=noninteractive LC_ALL=C "$@"; }

# ---------------------------------------------------------------------------
# hostname / hosts
# ---------------------------------------------------------------------------
log "hostname erhai-debian and /etc/hosts"
printf 'erhai-debian\n' > "$root/etc/hostname"
cat > "$root/etc/hosts" <<'EOF'
127.0.0.1	localhost
127.0.1.1	erhai-debian

# The following lines are desirable for IPv6 capable hosts
::1     localhost ip6-localhost ip6-loopback
ff02::1 ip6-allnodes
ff02::2 ip6-allrouters
EOF

# ---------------------------------------------------------------------------
# locales: en_US.UTF-8 default, zh_CN.UTF-8 generated for Chinese input
# ---------------------------------------------------------------------------
log "locales: generating en_US.UTF-8 and zh_CN.UTF-8"
if [ -f "$root/etc/locale.gen" ]; then
  sed -i -E \
    -e 's/^# *en_US\.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' \
    -e 's/^# *zh_CN\.UTF-8 UTF-8/zh_CN.UTF-8 UTF-8/' \
    "$root/etc/locale.gen"
fi
in_chroot /usr/sbin/locale-gen
in_chroot /usr/sbin/update-locale LANG=en_US.UTF-8 LANGUAGE=en_US:en

# ---------------------------------------------------------------------------
# user erhai (uid 1000), groups, passwords
# ---------------------------------------------------------------------------
log "groups and user erhai (uid 1000, gid 1000)"
for g in adm systemd-journal sudo audio video render input plugdev netdev bluetooth dialout; do
  if ! grep -q "^${g}:" "$root/etc/group"; then
    log "creating missing group $g"
    in_chroot /usr/sbin/groupadd --system "$g"
  fi
done
if ! grep -q '^erhai:' "$root/etc/group"; then
  in_chroot /usr/sbin/groupadd --gid 1000 erhai
fi
if ! grep -q '^erhai:' "$root/etc/passwd"; then
  if grep -q ':1000:' "$root/etc/passwd"; then
    die "uid 1000 is already used by another account"
  fi
  in_chroot /usr/sbin/useradd \
    --uid 1000 --gid 1000 --create-home --shell /bin/bash \
    --comment 'Erhai' \
    --groups sudo,audio,video,render,input,plugdev,netdev,bluetooth,dialout,adm,systemd-journal \
    erhai
fi

# Passwords: erhai / erhai for the user and for root (recovery console).
# Normal password-required sudo: no NOPASSWD rule is installed. Debian's
# default /etc/sudoers already grants %sudo ALL=(ALL:ALL) ALL.
log "setting passwords (erhai, root: erhai; SHA-crypt via chpasswd/libxcrypt)"
printf 'root:erhai\nerhai:erhai\n' | in_chroot /usr/sbin/chpasswd
grep -q '^%sudo[[:space:]]*ALL=(ALL:ALL)[[:space:]]*ALL' "$root/etc/sudoers" \
  || die "/etc/sudoers does not grant %sudo; sudo group members would not be able to sudo"

# ---------------------------------------------------------------------------
# fstab: root is mounted by the initramfs, so no root entry; API filesystems
# are also mounted by systemd, entries here are harmless and explicit.
# ---------------------------------------------------------------------------
log "writing /etc/fstab (NO root entry; initramfs mounts root rw)"
cat > "$root/etc/fstab" <<'EOF'
# /etc/fstab: static file system information for erhai-debian.
#
# The root filesystem is mounted read-write by the erhai/Skyward initramfs
# before switch_root: it is an ext4 image inside the userdata area, not a GPT
# partition. There is deliberately NO root entry here; a root line would let
# systemd-remount-fs or udev interfere with the initramfs mount. Do not add one.
#
# For a standalone boot where the kernel mounts root itself, an active line
# would look like:
#   UUID=<root-uuid>  /  ext4  defaults,noatime  0 1
#
# <file system> <mount point> <type> <options> <dump> <pass>
proc            /proc           proc    defaults                        0 0
sysfs           /sys            sysfs   defaults                        0 0
devpts          /dev/pts        devpts  rw,nosuid,noexec,relatime,gid=5,mode=620,ptmxmode=000 0 0
tmpfs           /run            tmpfs   rw,nosuid,nodev,mode=755        0 0
EOF

# ---------------------------------------------------------------------------
# DNS: systemd-resolved owns /etc/resolv.conf; NetworkManager feeds resolved
# ---------------------------------------------------------------------------
log "DNS: /etc/resolv.conf -> systemd-resolved stub; NetworkManager dns=systemd-resolved"
rm -f "$root/etc/resolv.conf"
ln -s ../run/systemd/resolve/stub-resolv.conf "$root/etc/resolv.conf"
install -d -m 0755 "$root/etc/NetworkManager/conf.d"
cat > "$root/etc/NetworkManager/conf.d/10-erhai.conf" <<'EOF'
# erhai-debian: NetworkManager uses the keyfile plugin only (ifupdown is not
# installed) and hands DNS to systemd-resolved. /etc/resolv.conf is a symlink
# to /run/systemd/resolve/stub-resolv.conf and systemd-resolved.service is
# enabled, so NetworkManager never rewrites resolv.conf itself.
[main]
plugins=keyfile
dns=systemd-resolved
EOF

# ---------------------------------------------------------------------------
# chrony: NTS bootstrap config for erhai (RTC can come up months in the past,
# so NTS certificate time checks must be relaxed by the overlay's
# 90-erhai-nts-bootstrap.conf; these are the matching NTS sources and CA that
# Ubuntu's chrony package ships). Copied from build/ubuntu-rootfs.
# ---------------------------------------------------------------------------
log "chrony: installing NTS bootstrap CA + NTS sources (Ubuntu-compatible)"
[ -f "$root/etc/chrony/chrony.conf" ] || die "chrony default config missing"
install -d -m 0755 "$root/etc/chrony/conf.d" "$root/etc/chrony/sources.d"
install -m 0644 "$work/misc/chrony/nts-bootstrap-ubuntu.crt" "$root/etc/chrony/nts-bootstrap-ubuntu.crt"
install -m 0644 "$work/misc/chrony/nts-bootstrap-staging-ubuntu.crt" "$root/etc/chrony/nts-bootstrap-staging-ubuntu.crt"
install -m 0644 "$work/misc/chrony/ubuntu-nts.conf" "$root/etc/chrony/conf.d/ubuntu-nts.conf"
install -m 0644 "$work/misc/chrony/ubuntu-ntp-pools.sources" "$root/etc/chrony/sources.d/ubuntu-ntp-pools.sources"

# ---------------------------------------------------------------------------
# zram: systemd-zram-generator is a boot-time generator, not a service. Its
# erhai config ships in erhai-device-support as
# /usr/lib/systemd/zram-generator.conf.d/50-erhai.conf; install the same file
# here so the base is self-contained, and let the overlay overwrite it if the
# driver-port agent changes it.
# ---------------------------------------------------------------------------
log "zram-generator: installing 50-erhai.conf (same as erhai-device-support payload)"
install -d -m 0755 "$root/usr/lib/systemd/zram-generator.conf.d"
install -m 0644 "$work/misc/zram-generator/50-erhai.conf" "$root/usr/lib/systemd/zram-generator.conf.d/50-erhai.conf"

# ---------------------------------------------------------------------------
# GDM: Wayland enabled, interactive login only (no autologin)
# ---------------------------------------------------------------------------
log "GDM: Wayland enabled, no autologin"
install -d -m 0755 "$root/etc/gdm3"
cat > "$root/etc/gdm3/daemon.conf" <<'EOF'
# GDM configuration for erhai-debian.
# GNOME on Wayland is the default session; login is interactive (no autologin).
# GDM 51 renamed WaylandEnable to XorgEnable; older GDM ignores the unknown key,
# so both are written to stay version-agnostic across Debian 13/14/15.
# See /usr/share/gdm/gdm.schemas for available settings.
[daemon]
WaylandEnable=true
XorgEnable=false

[security]

[debug]
EOF

# ---------------------------------------------------------------------------
# serial getty: ttyMSM0 (Qualcomm mainline console) and ttyS0. Enable the
# serial-getty@ instances so systemd's BindsTo=dev-%i.device makes them inert
# when the device node does not exist; getty@tty1 stays enabled for a VT.
# ---------------------------------------------------------------------------
log "enabling serial getty on ttyMSM0 and ttyS0 (plus getty@tty1)"
gdir="$root/etc/systemd/system/getty.target.wants"
install -d -m 0755 "$gdir"
[ -e "$root/usr/lib/systemd/system/serial-getty@.service" ] || die "serial-getty@.service missing"
[ -e "$root/usr/lib/systemd/system/getty@.service" ] || die "getty@.service missing"
ln -sfn /usr/lib/systemd/system/serial-getty@.service "$gdir/serial-getty@ttyMSM0.service"
ln -sfn /usr/lib/systemd/system/serial-getty@.service "$gdir/serial-getty@ttyS0.service"
ln -sfn /usr/lib/systemd/system/getty@.service "$gdir/getty@tty1.service"

# ---------------------------------------------------------------------------
# enable services (host systemctl --root does an offline enable, no qemu)
# ---------------------------------------------------------------------------
log "enabling services: gdm3, NetworkManager, bluetooth, ssh, resolved, chrony, tuned, tuned-ppd, switcheroo-control, accounts-daemon, ModemManager, upower"
units=(
  gdm3.service
  NetworkManager.service
  NetworkManager-dispatcher.service
  bluetooth.service
  ssh.service
  systemd-resolved.service
  chrony.service
  tuned.service
  tuned-ppd.service
  switcheroo-control.service
  accounts-daemon.service
  ModemManager.service
  upower.service
)
for u in "${units[@]}"; do
  if [ ! -e "$root/usr/lib/systemd/system/$u" ] && [ ! -e "$root/etc/systemd/system/$u" ]; then
    die "unit $u not found in rootfs"
  fi
done
systemctl --root="$root" enable "${units[@]}"

# ---------------------------------------------------------------------------
# persistent journal (device debugging over serial/SSH)
# ---------------------------------------------------------------------------
log "enabling persistent journal in /var/log/journal"
install -d -m 2755 "$root/var/log/journal"
if grep -q '^systemd-journal:' "$root/etc/group"; then
  chown root:systemd-journal "$root/var/log/journal"
else
  chown root:root "$root/var/log/journal"
fi

# ---------------------------------------------------------------------------
# directories that the overlay fills / expects
# ---------------------------------------------------------------------------
# /proc and /sys may be read-only bind mounts during mmdebstrap; do not chmod
# them (or install -d over them). They are empty directories in the image.
install -d -m 0755 "$root/usr/lib/modules" "$root/usr/lib/firmware" "$root/dev" "$root/run" "$root/tmp"
for d in proc sys; do mkdir -p "$root/$d"; done
chmod 1777 "$root/tmp"

# ---------------------------------------------------------------------------
# machine-id: mmdebstrap cleanup empties /etc/machine-id and removes
# /var/lib/dbus/machine-id; build-rootfs.sh recreates the dbus symlink after
# mmdebstrap finishes. Nothing to do here beyond leaving the files alone.
# ---------------------------------------------------------------------------
log "customize hook done"

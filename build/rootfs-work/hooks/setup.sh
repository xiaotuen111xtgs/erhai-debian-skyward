#!/bin/bash
# mmdebstrap setup hook for the erhai Debian 13 arm64 rootfs.
#
# Runs on the host, as root, with $1 = new rootfs directory, BEFORE
# "apt-get update". It replaces the sources.list that mmdebstrap generated
# from the mirror argument with the erhai sources (trixie + updates + security
# + backports) and installs the apt pinning used to select Mesa 26.1.6 and the
# PipeWire/WirePlumber/libcamera stack from trixie-backports.
set -euo pipefail

root="$1"
work="${ROOTFS_WORK:?ROOTFS_WORK must point at build/rootfs-work}"

log() { printf '[erhai-rootfs:setup] %s\n' "$*"; }

log "installing /etc/apt/sources.list (trixie, updates, security, backports)"
install -m 0644 "$work/sources.list" "$root/etc/apt/sources.list"

install -d -m 0755 "$root/etc/apt/preferences.d" "$root/etc/apt/apt.conf.d"
log "installing apt pinning (mesa 26.1.6 + pipewire/wireplumber/libcamera backports)"
install -m 0644 "$work/apt-preferences" "$root/etc/apt/preferences.d/10-erhai-rootfs"

cat > "$root/etc/apt/apt.conf.d/80-erhai-apt" <<'EOF'
// erhai Debian rootfs: keep ordinary installs/upgrades on trixie; the
// pinned packages in /etc/apt/preferences.d/10-erhai-rootfs stay on their
// trixie-backports versions.
Acquire::Retries "3";
Acquire::http::Timeout "30";
APT::Default-Release "trixie";
EOF

log "setup hook done"

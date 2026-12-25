#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# erhai update-pack installer.
#
# Default action depends on the pack: 1.0.0 -> 1.1.0 updates scripts only;
# 1.1.0 -> 1.1.1 installs scripts + the forky overlay delta.
# --dist-upgrade-forky is available in the 1.0.0 -> 1.1.0 pack (in-place trixie
# -> forky conversion; opt-in, fresh Skyward install recommended).
set -euo pipefail

DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$DIR/pack-info.env"

ROOT=/
MODE=auto
DRY=0
YES=0
DIST_UPGRADE=0
FORCE=0

log() { printf '[erhai-update] %s\n' "$*"; }
die() { printf '[erhai-update] ERROR: %s\n' "$*" >&2; exit 1; }
usage() {
	cat <<'USAGE'
Usage: sudo ./install.sh [OPTIONS]

Options:
  --scripts-only        install/update scripts, diagnostics, matrix and docs only
  --overlay             install scripts + forky overlay delta (GNOME Shell 51
                        extensions, distro iio drop-in, IPA YAMLs, erhai units)
  --dist-upgrade-forky  (1.0.0 -> 1.1.0 pack only) opt-in in-place Debian 13
                        (trixie) -> forky full-upgrade, then install overlay+scripts
  --root DIR            operate on an offline root (testing; no systemd/apt)
  --dry-run             show what would be done; do not write
  --yes                 assume yes for --dist-upgrade-forky
  --force               allow --overlay on a Debian 13/trixie root (not advised)
  -h, --help            this help

Pack: ${PACK_FROM} -> ${PACK_TO} (target: ${PACK_TARGET})
USAGE
}

while [ $# -gt 0 ]; do
	case "$1" in
		--scripts-only) MODE=scripts ;;
		--overlay|--full) MODE=overlay ;;
		--dist-upgrade-forky) MODE=overlay; DIST_UPGRADE=1 ;;
		--root) [ $# -ge 2 ] || die "--root needs a directory"; ROOT=$2; shift ;;
		--dry-run) DRY=1 ;;
		--yes|-y) YES=1 ;;
		--force) FORCE=1 ;;
		-h|--help) usage; exit 0 ;;
		*) die "unknown option: $1 (try --help)" ;;
	esac
	shift
done
[ -n "$ROOT" ] || die "empty --root"
ROOT=$(CDPATH= cd -- "$ROOT" 2>/dev/null && pwd) || die "root '$ROOT' does not exist"
case "$ROOT" in /) : ;; *) ROOT=${ROOT%/} ;; esac
case "$ROOT" in /|/*) : ;; *) die "root must be absolute" ;; esac

os_field() {
	[ -f "$ROOT/etc/os-release" ] || return 0
	sed -n "s/^$1=//p" "$ROOT/etc/os-release" | head -1 | tr -d '"'
}
OS_ID=$(os_field ID)
OS_CODENAME=$(os_field VERSION_CODENAME)
OS_VERSION=$(os_field VERSION_ID)

if [ "$MODE" = auto ]; then
	if [ "$PACK_DEFAULT" = overlay ]; then MODE=overlay; else MODE=scripts; fi
fi

if [ "$DIST_UPGRADE" = 1 ]; then
	[ "$PACK_DIST_UPGRADE" = 1 ] || die "--dist-upgrade-forky is not part of the ${PACK_FROM} -> ${PACK_TO} pack"
	[ "$DRY" = 1 ] || [ "$(id -u)" -eq 0 ] || die "--dist-upgrade-forky must run as root (sudo)"
	case "$OS_CODENAME" in
		trixie) ;;
		*) die "--dist-upgrade-forky expects Debian 13 (trixie); found '${OS_CODENAME:-unknown}'" ;;
	esac
	[ -f "$ROOT/etc/apt/sources.list" ] || die "missing $ROOT/etc/apt/sources.list"
fi

if [ "$MODE" = overlay ] && [ "$DIST_UPGRADE" = 0 ] && [ "$ROOT" = / ]; then
	case "$OS_CODENAME" in
		trixie) [ "$FORCE" = 1 ] || die "overlay forky delta on a Debian 13 root; use --dist-upgrade-forky or a 1.1.x rootfs (or --force)" ;;
	esac
fi

if [ "$ROOT" = / ] && [ "$DRY" = 0 ]; then
	[ "$(id -u)" -eq 0 ] || die "must run as root (sudo)"
fi

TAR_OWNER=()
if [ "$(id -u)" -ne 0 ]; then TAR_OWNER=(--no-same-owner); fi
BACKUP_ROOT="$ROOT/var/backups/erhai-update-${PACK_FROM}-to-${PACK_TO}"

backup_tree() { # backup existing files from a payload tree before overwriting
	local src=$1 rel
	[ "$DRY" = 1 ] && return 0
	[ -d "$src" ] || return 0
	while IFS= read -r rel; do
		rel=${rel#./}
		[ -e "$ROOT/$rel" ] || continue
		[ -L "$ROOT/$rel" ] && continue
		mkdir -p "$BACKUP_ROOT/$(dirname "$rel")"
		cp -a "$ROOT/$rel" "$BACKUP_ROOT/$rel" 2>/dev/null || true
	done < <(cd "$src" && find . -type f)
}

install_root_files() {
	local src="$DIR/payload/root"
	[ -d "$src" ] || die "payload/root missing from pack"
	log "installing scripts/tools/docs into $ROOT"
	if [ "$DRY" = 1 ]; then
		tar -C "$src" -cf - . | tar -tf - | sed -n '1,80p'
		return 0
	fi
	backup_tree "$src"
	tar -C "$src" -cf - . | tar -C "$ROOT" -xpf - "${TAR_OWNER[@]}"
}

install_extra_packages() {
	[ -s "$DIR/payload/packages.txt" ] || return 0
	[ "$ROOT" = / ] || { log "offline root: skipping extra package install"; return 0; }
	[ "$DRY" = 1 ] && { log "dry-run: would install packages: $(tr '\n' ' ' < "$DIR/payload/packages.txt")"; return 0; }
	log "installing extra packages: $(tr '\n' ' ' < "$DIR/payload/packages.txt")"
	DEBIAN_FRONTEND=noninteractive apt-get update -qq -o Acquire::Retries=3 || true
	# shellcheck disable=SC2046
	DEBIAN_FRONTEND=noninteractive apt-get install -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" $(cat "$DIR/payload/packages.txt") || log "WARN: some extra packages failed to install"
}

install_overlay_files() {
	local src="$DIR/payload/overlay"
	[ -d "$src" ] || die "payload/overlay missing from pack"
	log "installing forky overlay delta into $ROOT"
	if [ "$DRY" = 1 ]; then
		tar -C "$src" -cf - . | tar -tf - | sed -n '1,80p'
		return 0
	fi
	backup_tree "$src"
	tar -C "$src" -cf - . | tar -C "$ROOT" -xpf - "${TAR_OWNER[@]}"
	# Remove the Debian-13 / pre-1.1 compatibility artifacts explicitly.
	rm -f "$ROOT/usr/lib/erhai/sensors/libexec/iio-sensor-proxy" \
	      "$ROOT/usr/sbin/erhai-mesa-a830-fix" 2>/dev/null || true
	rm -rf "$ROOT/var/lib/erhai/mesa-a830-backup" 2>/dev/null || true
}

post_install() {
	[ "$ROOT" = / ] || { log "offline root: skipping systemd/post hooks"; return 0; }
	[ "$DRY" = 1 ] && return 0
	log "refreshing caches and systemd units"
	glib-compile-schemas /usr/share/glib-2.0/schemas 2>/dev/null || log "WARN: glib-compile-schemas failed"
	systemd-hwdb update 2>/dev/null || true
	update-desktop-database -q /usr/share/applications 2>/dev/null || true
	systemctl daemon-reload 2>/dev/null || true
	for u in iio-sensor-proxy.service erhai-sensors-rpcd.service erhai-sensors-gate.service \
	         erhai-sensors-import-persist.service erhai-growroot.service; do
		[ -e "/usr/lib/systemd/system/$u" ] || [ -e "/etc/systemd/system/$u" ] || continue
		systemctl enable "$u" >/dev/null 2>&1 || true
	done
	log "installed: $(cat "$ROOT/usr/share/doc/erhai-update-pack/VERSION" 2>/dev/null || echo unknown)"
	log "backups of replaced files (if any): $BACKUP_ROOT"
	log "REBOOT to activate the new scripts/overlay. Then run: sudo erhai-hw-diag"
}

if [ "$DIST_UPGRADE" = 1 ]; then
	log "in-place Debian 13 (trixie) -> forky upgrade requested"
	if [ "$DRY" = 1 ]; then
		log "dry-run: would back up apt state, write forky sources, remove pins, run apt-get full-upgrade, install overlay+scripts"
		log "  current OS: ${OS_ID} ${OS_VERSION} (${OS_CODENAME})"
		log "  free space: $(df -Pk / | awk 'NR==2 {printf "%.1f GiB", $4/1048576}')"
		install_root_files
		install_extra_packages
		install_overlay_files
		exit 0
	fi
	[ "$YES" = 1 ] || die "this replaces Debian 13 with forky packages; re-run with --yes after reading the README"
	exec "$DIR/erhai-dist-upgrade-forky" --yes
fi

install_root_files
if [ "$MODE" = overlay ]; then install_extra_packages; install_overlay_files; fi
post_install
log "done. Reboot recommended. Check: erhai-update-pack-info; sudo erhai-hw-diag"

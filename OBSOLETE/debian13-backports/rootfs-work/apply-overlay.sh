#!/bin/bash
# Apply the driver-port overlay (build/overlay) onto the verified Debian base
# rootfs, and report what it replaced.
#
# Usage (as root; base should be verified first):
#   echo dsh | sudo -S ./apply-overlay.sh                 # apply build/overlay
#   ./apply-overlay.sh --dry-run                          # only list collisions
#   ./apply-overlay.sh [OVERLAY_DIR] [ROOTFS]
#
# Behaviour:
#   * Copies overlay payload over the base with tar (preserves symlinks/modes,
#     files become root:root; the base /usr/lib/modules and /usr/lib/firmware
#     directories are empty so the overlay fills them without losing base
#     files, and directories are merged, never deleted).
#   * Records every overlay path that already exists in the base (collisions)
#     in logs/overlay-collisions.txt so overwritten base files are reviewable.
#   * Runs the target's ldconfig (arm64 under qemu binfmt) so new libraries in
#     standard paths get into /etc/ld.so.cache.
#   * Enables erhai-*/tablet-* system units whose [Install] section asks for it
#     and that are not already enabled (the overlay may already carry the
#     /etc/systemd/system/*.wants symlinks; enabling is idempotent).
#   * Does NOT run depmod: the module set must ship its own modules.dep or the
#     merge step must run depmod; this script only reports module directories.
#   * Does NOT touch /etc/fstab, /etc/resolv.conf, /etc/hostname, users or
#     passwords: those are base-owned. Overlay files win where they overlap
#     (e.g. /etc/tuned/erhai-ppd.conf, /etc/chrony/conf.d/90-erhai-*.conf).
set -euo pipefail

WORKDIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BUILD_DIR=$(cd "$WORKDIR/.." && pwd)
LOG_DIR=${LOG_DIR:-$WORKDIR/logs}
mkdir -p "$LOG_DIR"

DRY_RUN=0
args=()
for a in "$@"; do
  case "$a" in
    --dry-run) DRY_RUN=1 ;;
    -h|--help) sed -n '2,25p' "$0"; exit 0 ;;
    *) args+=("$a") ;;
  esac
done
OVERLAY=${args[0]:-$BUILD_DIR/overlay}
ROOTFS=${args[1]:-$BUILD_DIR/debian-rootfs}
STAMP=$(date +%Y%m%d-%H%M%S)
LOG=$LOG_DIR/overlay-apply-$STAMP.log
COLLISIONS=$LOG_DIR/overlay-collisions.txt
export OVERLAY ROOTFS LOG COLLISIONS

log() { printf '[erhai-overlay] %s\n' "$*"; }
die() { printf '[erhai-overlay] ERROR: %s\n' "$*" >&2; exit 1; }
exec > >(tee -a "$LOG") 2>&1

[ "$(id -u)" -eq 0 ] || die "must run as root (copy into root-owned rootfs)"
[ -d "$OVERLAY" ] || die "overlay directory not found: $OVERLAY"
[ -d "$ROOTFS" ] || die "rootfs directory not found: $ROOTFS"
[ -s "$ROOTFS/etc/os-release" ] || die "$ROOTFS does not look like a rootfs"
grep -q '^ID=debian' "$ROOTFS/etc/os-release" || die "$ROOTFS is not Debian"
# Paths that must NOT be copied from the overlay onto the base:
#  * install-overlay.sh: the overlay's own installer, not rootfs payload;
#  * usr/lib/firmware/regulatory.db{,.p7s}: base wireless-regdb 2026.09.03
#    (trixie) is newer than the Ubuntu 2026.02.04 copy in the overlay and
#    manages these via /etc/alternatives. Keep the base's newer regdb; skip
#    the overlay copies (override with KEEP_OVERLAY_REGD=1).
SKIP_RELS=( "install-overlay.sh" )
if [ "${KEEP_OVERLAY_REGD:-0}" != 1 ] && [ -e "$ROOTFS/etc/alternatives/regulatory.db" ]; then
  SKIP_RELS+=( "usr/lib/firmware/regulatory.db" "usr/lib/firmware/regulatory.db.p7s" )
fi
is_skipped() { local r=$1 x; for x in "${SKIP_RELS[@]}"; do [ "$r" = "$x" ] && return 0; done; return 1; }
tar_excludes=(); for x in "${SKIP_RELS[@]}"; do tar_excludes+=( "--exclude=./$x" ); done

n=0
while IFS= read -r -d '' p; do
  is_skipped "${p#"$OVERLAY"/}" || n=$((n+1))
done < <(find "$OVERLAY" -mindepth 1 -print0)
[ "$n" -gt 0 ] || die "overlay $OVERLAY is empty"
log "overlay=$OVERLAY ($(du -shx "$OVERLAY" 2>/dev/null | awk '{print $1}'), $n payload paths; skipping: ${SKIP_RELS[*]}) rootfs=$ROOTFS"

# --- collision report -------------------------------------------------------
log "scanning overlay paths that already exist in the base (dry-run mode=$DRY_RUN)"
{
  echo "# overlay paths that exist in the base rootfs ($(date -Is))"
  echo "# overlay=$OVERLAY rootfs=$ROOTFS"
  echo "# format: <type> <path>"
} > "$COLLISIONS"
collisions=0
while IFS= read -r -d '' p; do
  rel=${p#"$OVERLAY"/}
  is_skipped "$rel" && continue
  if [ -e "$ROOTFS/$rel" ] || [ -L "$ROOTFS/$rel" ]; then
    if [ -L "$p" ]; then t=symlink; elif [ -d "$p" ]; then t=dir; else t=file; fi
    printf '%-7s %s\n' "$t" "$rel" >> "$COLLISIONS"
    if [ "$t" != dir ]; then
      collisions=$((collisions+1))
      log "COLLISION: overlay $t overwrites base path /$rel"
    fi
  fi
done < <(find "$OVERLAY" -mindepth 1 -print0)
log "non-directory collisions: $collisions (full list: $COLLISIONS)"

if [ "$DRY_RUN" -eq 1 ]; then
  log "dry run: not copying; review $COLLISIONS and re-run without --dry-run"
  exit 0
fi

# --- copy -------------------------------------------------------------------
log "copying overlay over base (tar, root:root ownership, dirs merged; skipping: ${SKIP_RELS[*]})"
tar -C "$OVERLAY" "${tar_excludes[@]}" -cf - . | tar -C "$ROOTFS" -xf - --no-same-owner
log "copy done"

# --- post-merge fixups ------------------------------------------------------
# Files created directly by the overlay author can carry a restrictive umask
# (e.g. 0600 gschema overrides). System payload under /usr/share, /usr/lib and
# /etc must be world-readable; normalise those before compiling caches.
mapfile -t priv_files < <(
  find "$OVERLAY" \( -path "$OVERLAY/usr/lib/firmware" -o -path "$OVERLAY/usr/lib/modules" \) -prune -o \
    -type f ! -perm -o=r -print 2>/dev/null
)
if [ "${#priv_files[@]}" -gt 0 ]; then
  log "normalising world-readability of ${#priv_files[@]} overlay file(s) that arrived without o+r:"
  for p in "${priv_files[@]}"; do
    rel=${p#"$OVERLAY"/}
    log "  chmod a+r /$rel"
    chmod a+r "$ROOTFS/$rel"
  done
fi

log "running target ldconfig (arm64 via qemu binfmt)"
chroot "$ROOTFS" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin ldconfig
log "ldconfig done"

# Overlay ownership is root:root (tar --no-same-owner); add the sysusers and
# tmpfiles entries it ships (e.g. the fastrpc user, /var/lib/erhai/sensors).
log "applying overlay sysusers.d entries (systemd-sysusers --root)"
systemd-sysusers --root="$ROOTFS" || log "WARNING: systemd-sysusers --root reported errors"
log "applying overlay tmpfiles.d entries (systemd-tmpfiles --root --create)"
systemd-tmpfiles --root="$ROOTFS" --create || log "WARNING: systemd-tmpfiles --root reported errors"

# Overlay ships GNOME Shell extensions + gschema overrides and a udev hwdb
# rule: compile them, since a raw overlay copy does not run dpkg triggers.
log "compiling GLib schemas (overlay gschema xml/override)"
chroot "$ROOTFS" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  glib-compile-schemas /usr/share/glib-2.0/schemas
log "updating udev hwdb (overlay 99-erhai-pogo-esc.hwdb)"
chroot "$ROOTFS" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  systemd-hwdb update
log "updating desktop application database"
chroot "$ROOTFS" env PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
  update-desktop-database -q /usr/share/applications || log "WARNING: update-desktop-database reported errors"
log "cache rebuilds done"

# Enable system units shipped by the overlay whose [Install] section asks for it.
mapfile -t units < <(
  for d in "$ROOTFS/usr/lib/systemd/system" "$ROOTFS/etc/systemd/system"; do
    [ -d "$d" ] || continue
    for u in "$d"/erhai-*.service "$d"/tablet-*.service "$d"/tablet-*.timer "$d"/erhai-*.timer; do
      [ -f "$u" ] || continue
      if grep -q '^\[Install\]' "$u"; then basename "$u"; fi
    done
  done | sort -u
)
if [ "${#units[@]}" -gt 0 ]; then
  log "enabling overlay system units with [Install]: ${units[*]}"
  systemctl --root="$ROOTFS" enable "${units[@]}"
  for u in "${units[@]}"; do
    st=$(systemctl --root="$ROOTFS" is-enabled "$u" 2>/dev/null || true)
    log "  $u: ${st:-unknown}"
  done
else
  log "no overlay system units with [Install] found"
fi

# Report user units (user manager enablement is session-time).
user_units=()
for d in "$ROOTFS/usr/lib/systemd/user"; do
  [ -d "$d" ] || continue
  for u in "$d"/erhai-*.service "$d"/tablet-*.service; do
    [ -f "$u" ] || continue
    user_units+=("$(basename "$u")")
  done
done
if [ "${#user_units[@]}" -gt 0 ]; then
  log "overlay user units (need user-session enablement or existing /etc/systemd/user symlinks): ${user_units[*]}"
fi

# Module / firmware inventory (no depmod here).
if [ -d "$ROOTFS/usr/lib/modules" ]; then
  moddirs=$(find "$ROOTFS/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f ' 2>/dev/null || true)
  if [ -n "${moddirs// /}" ]; then
    log "module directories: $moddirs"
    for md in $moddirs; do
      if [ -e "$ROOTFS/usr/lib/modules/$md/modules.dep" ]; then
        log "  $md: modules.dep present (size $(stat -c %s "$ROOTFS/usr/lib/modules/$md/modules.dep"))"
      else
        log "  WARNING: $md has no modules.dep; run depmod before boot"
      fi
    done
  fi
fi
fw_n=$(find "$ROOTFS/usr/lib/firmware" -mindepth 1 2>/dev/null | wc -l)
log "firmware entries under /usr/lib/firmware: $fw_n"

# Marker in the rootfs-work scope (not part of the rootfs).
{
  echo "overlay=$OVERLAY"
  echo "rootfs=$ROOTFS"
  echo "applied_at=$(date -Is)"
  echo "overlay_paths=$n"
  echo "overlay_files_colliding_with_base=$collisions"
  echo "system_units_enabled=${units[*]:-}"
  echo "user_units=${user_units[*]:-}"
  echo "log=$LOG"
  echo "collisions=$COLLISIONS"
} > "$WORKDIR/overlay-applied.txt"
log "overlay applied; marker: $WORKDIR/overlay-applied.txt"
log "run verify-rootfs.sh against the merged tree; erhai-* packages are tracked here, not in dpkg"

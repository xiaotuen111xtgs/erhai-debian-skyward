#!/bin/bash
# Verification checklist: prove no Debian-13/backport/package-version-specific
# code remains in active (non-OBSOLETE) paths.
#
# Usage: build/audit/proposed/check-no-version-pins.sh [--repo DIR] [--github]
# Exit 0 only when no FAIL is found. WARN items are documentation/cleanup debt
# that does not by itself re-introduce a version pin.
#
# The old trixie work is expected under OBSOLETE/ (or release/ for the published
# v1.0.0 assets); those paths are excluded here.
set -uo pipefail

REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
GITHUB=0
while [ $# -gt 0 ]; do
	case "$1" in
		--repo) REPO=$(cd "$2" && pwd); shift 2 ;;
		--github) GITHUB=1; shift ;;
		-h|--help) sed -n '2,12p' "$0"; exit 0 ;;
		*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
cd "$REPO" || exit 2

pass=0; fail=0; warn=0
ok()   { pass=$((pass+1)); printf 'PASS  %s\n' "$*"; }
bad()  { fail=$((fail+1)); printf 'FAIL  %s\n' "$*"; }
warning() { warn=$((warn+1)); printf 'WARN  %s\n' "$*"; }
sec()  { printf '\n== %s ==\n' "$*"; }

# Active (non-OBSOLETE, non-release-evidence, non-rootfs) textual paths.
ACTIVE_DIRS=(
	build/scripts
	build/verify
	build/overlay/install-overlay.sh
	build/overlay/usr/lib/systemd
	build/overlay/usr/share/glib-2.0
	build/overlay/usr/share/gnome-shell
	build/overlay/usr/share/wireplumber
	build/overlay/usr/share/pipewire
	build/overlay/usr/share/libcamera
	build/overlay/usr/sbin
	build/overlay/usr/libexec
	build/overlay/usr/lib/erhai
	build/overlay/etc
	build/build-rootfs-image.sh
	build/pack
	build/compat/matrix.json
	build/assets
	build/forky-build/rootfs-work
	README.md
)
# Exclude generated/evidence/fixture paths inside those dirs.
EXCLUDES=(
	--exclude-dir=tests --exclude-dir=android-backup --exclude-dir=logs
	--exclude='*.log' --exclude='*.json' --exclude='erhai-mesa-a830-fix'
	--exclude='*.pyc' --exclude-dir=__pycache__
	--exclude='verify_rootfs.log' --exclude='verify_boot.log' --exclude='rootfs_report*.json'
	--exclude='package_report*.json' --exclude='package_verify.log'
	--exclude='README.md' --exclude='README.*.md'
	--exclude='build.json' --exclude='source.json' --exclude='copyright'
)
# NOTE: scripts/README.md and overlay READMEs are documentation; they are checked
# in the separate docs sweep below so a comment does not mask a code issue.

grep_active() { # pattern description
	local pat=$1 desc=$2 hits
	hits=$(grep -RInE "${EXCLUDES[@]}" -- "$pat" "${ACTIVE_DIRS[@]}" 2>/dev/null | grep -vE 'OBSOLETE|/usr/share/erhai-sensors/|/usr/share/doc/' | head -30 || true)
	if [ -n "$hits" ]; then
		bad "$desc"
		printf '%s\n' "$hits" | sed 's/^/      /'
	else
		ok "$desc"
	fi
}
grep_active_warn() {
	local pat=$1 desc=$2 hits
	hits=$(grep -RInE "${EXCLUDES[@]}" -- "$pat" "${ACTIVE_DIRS[@]}" 2>/dev/null | grep -vE 'OBSOLETE|/usr/share/erhai-sensors/|/usr/share/doc/' | head -20 || true)
	if [ -n "$hits" ]; then
		warning "$desc"
		printf '%s\n' "$hits" | sed 's/^/      /'
	else
		ok "$desc"
	fi
}

sec "1. No trixie/backports/version pins in active apt config"
APT_CFG=(build/forky-build/rootfs-work/sources.list build/forky-build/rootfs-work/apt-preferences \
         build/forky-build/rootfs-work/hooks/setup.sh build/rootfs-work/sources.list \
         build/rootfs-work/apt-preferences build/rootfs-work/hooks/setup.sh)
apt_hits=""
for f in "${APT_CFG[@]}"; do
	[ -f "$f" ] || continue
	hits=$(grep -nE 'trixie-backports|trixie-updates|trixie-security|deb[[:space:]]+[^#]*[[:space:]]trixie([[:space:]]|$)|Pin:[[:space:]]*version|Pin-Priority:[[:space:]]*990|APT::Default-Release[[:space:]]*"|\[.*trixie-backports\]' "$f" || true)
	[ -n "$hits" ] && apt_hits="$apt_hits$f:$hits"$'\n'
done
if [ -n "${apt_hits//$'\n'/}" ]; then
	bad "trixie/backports/version pin in active apt config"
	printf '%s' "$apt_hits" | sed 's/^/      /'
else
	ok "no trixie/backports/version pin in active apt config (forky builder configs)"
fi
grep_active 'Pin:[[:space:]]*version|Pin-Priority:[[:space:]]*990|APT::Default-Release[[:space:]]*"' "no exact version pin / Default-Release assignments in active scripts"

# packages.list: no suite suffix and no versioned soname packages
for list in build/forky-build/rootfs-work/packages.list build/rootfs-work/packages.list; do
	[ -f "$list" ] || continue
	sec "2. packages.list: $list"
	if grep -qE '/trixie-backports|/trixie' "$list"; then
		bad "$list has trixie-backports entries"
		grep -nE '/trixie-backports|/trixie' "$list" | sed 's/^/      /'
	else
		ok "$list has no trixie-backports entries"
	fi
	if grep -qE '^[[:space:]]*libcamera0\.[0-9]+[[:space:]]*$|^[[:space:]]*libssc[0-9]+[[:space:]]*$' "$list"; then
		warning "$list names versioned soname packages explicitly (redundant with dependencies; prefer libcamera-ipa/gstreamer1.0-libcamera and iio-sensor-proxy)"
		grep -nE '^[[:space:]]*libcamera0\.[0-9]+[[:space:]]*$|^[[:space:]]*libssc[0-9]+[[:space:]]*$' "$list" | sed 's/^/      /'
	else
		ok "$list has no explicit versioned libcamera/libssc soname packages"
	fi
done

sec "3. No private Debian-13 backports/payloads in active paths"
grep_active 'erhai-mesa-a830-fix|mesa-a830-backup|0xffff44050001' "no A830 patcher/backup references in active code"
grep_active 'libcamera0\.[0-9]|libcamera-0\.[0-9]|libcamera 0\.[0-9]|ipa/simple' "no libcamera 0.x/ipa-simple version pins in active code"
grep_active 'libssc[0-9][^0-9]|libssc\.so\.2|libssc 0\.4' "no libssc soname/backport pin in active code"
grep_active 'SSC_SUSPEND_MODE|SSC_BATCH_PERIOD_US|SSC_FLUSH_PERIOD_US|erhai-sensors-ssc-delivery' "no private-libssc env overrides in active code"
grep_active 'GNOME 48|GNOME-48|shell-version.*"48"' "no GNOME 48 hard requirement in active code"

sec "4. Active overlay payload must not ship private iio/libssc or 0.7-only IPA"
for p in \
	build/overlay/usr/lib/erhai/sensors/libexec/iio-sensor-proxy \
	build/overlay/usr/lib/erhai/sensors/lib/libssc.so.2 \
	build/overlay/usr/share/libcamera/ipa/simple/sc1300cs.yaml \
	build/overlay/usr/share/libcamera/ipa/simple/sc820cs.yaml \
	build/overlay/usr/sbin/erhai-sensors-ssc-delivery; do
	if [ -e "$p" ]; then
		bad "obsolete payload still in active overlay: $p (move to OBSOLETE/debian13-backports/)"
	else
		ok "active overlay does not ship $p"
	fi
done
if grep -qE '^[[:space:]]*ExecStart[[:space:]]*=' build/overlay/usr/lib/systemd/system/iio-sensor-proxy.service.d/80-erhai-ssc.conf 2>/dev/null; then
	bad "iio drop-in still overrides ExecStart (must use distro iio-sensor-proxy binary)"
else
	ok "iio drop-in does not override ExecStart"
fi
if grep -qE '^[[:space:]]*EnvironmentFile=.*run/erhai-sensors-ssc' build/overlay/usr/lib/systemd/system/iio-sensor-proxy.service.d/80-erhai-ssc.conf 2>/dev/null; then
	bad "iio drop-in still reads obsolete /run/erhai-sensors-ssc/env (private libssc only)"
else
	ok "iio drop-in has no obsolete private-libssc EnvironmentFile"
fi

sec "5. GNOME extension metadata must include the installed forky major (51)"
for m in build/overlay/usr/share/gnome-shell/extensions/*/metadata.json; do
	[ -f "$m" ] || continue
	if grep -q '"51"\|"52"\|"53"' "$m"; then
		ok "$(basename "$(dirname "$m")") metadata covers GNOME 51+"
	else
		bad "$(basename "$(dirname "$m")") metadata does not include GNOME 51"
	fi
done

sec "6. Forky work dir must not have stale Debian-13 paths or wording"
for f in build/forky-build/rootfs-work/*.sh build/forky-build/rootfs-work/hooks/*.sh; do
	[ -f "$f" ] || continue
	if grep -qE 'Debian 13|trixie|\$BUILD_DIR/debian-rootfs|\$BUILD/debian-rootfs|\$BUILD_DIR/overlay' "$f"; then
		warning "$f has stale Debian-13 path/wording:"
		grep -nE 'Debian 13|trixie|\$BUILD_DIR/debian-rootfs|\$BUILD/debian-rootfs|\$BUILD_DIR/overlay' "$f" | sed 's/^/      /'
	fi
done
# For a forky rootfs-work dir (github copy or renamed builder), verify paths.
if [ -f build/rootfs-work/sources.list ] && grep -q 'trixie' build/rootfs-work/sources.list; then
	warning "build/rootfs-work is still the trixie workdir; after the forky build move it to OBSOLETE/debian13-backports/rootfs-work and install the forky builder (github copy is already forky)"
fi

sec "7. Active docs/README must reflect forky policy and not present trixie as current"
DOCS=(README.md docs github/erhai-debian-skyward/README.md github/erhai-debian-skyward/docs github/erhai-debian-skyward/CHANGELOG.md github/erhai-debian-skyward/release-notes)
if [ "$GITHUB" = 1 ]; then DOCS+=(github/erhai-debian-skyward); fi
for f in README.md docs/BUILDING.md docs/STATUS.md docs/COMPATIBILITY.md docs/DETAILED-GUIDE.md github/erhai-debian-skyward/README.md; do
	[ -f "$f" ] || continue
	if grep -qE 'Debian 13|trixie|Mesa 26\.1\.6|GNOME 48|erhai-mesa-a830-fix' "$f"; then
		warning "$f still presents Debian-13/GNOME-48/Mesa-26.1.6/A830-fix content (rewrite for forky; archive v1.0.0 text in OBSOLETE/)"
	fi
done
for f in README.md docs/BUILDING.md README.md; do
	[ -f "$f" ] || continue
	if grep -qE 'full-upgrade|dist-upgrade' "$f" && grep -qE 'forky' "$f" && grep -qE 'stable' "$f"; then
		ok "$f documents forky + full-upgrade/dist-upgrade + stable switch"
		break
	fi
done

sec "8. OBSOLETE/ must exist and hold the trixie backport history"
OBS=""
for c in OBSOLETE github/erhai-debian-skyward/OBSOLETE; do [ -d "$c" ] && OBS=$c && break; done
if [ -z "$OBS" ]; then
	bad "no OBSOLETE/ directory found (expected at repo root or in github tree)"
else
	ok "OBSOLETE directory present: $OBS"
	for item in \
		debian13-backports/rootfs-work \
		debian13-backports/erhai-mesa-a830-fix \
		debian13-backports/iio-sensor-proxy \
		README.md; do
		if [ -e "$OBS/$item" ]; then ok "$OBS/$item present"; else warning "$OBS/$item missing (recommended in OBSOLETE layout)"; fi
	done
fi

sec "9. Verification/build scripts must be capability-based, not version-based"
grep_active '== [^#]*(26\.1|26\.2|1\.6\.9|0\.5\.12|0\.7\.1|0\.8\.0)|grep -qx .*(26\.|0\.7|1\.6)|libcamera0\.7|GNOME 48 extension' "no exact package-version asserts in active verify/build scripts"
grep_active_warn 'Mesa 2[0-9]\.[0-9]+|GNOME 5[0-9]|libcamera 0\.[0-9]|iio-sensor-proxy 3\.[0-9]|libssc[0-9]' "version numbers appear in active code (review: capability floor/comment is OK; pin/assert is not)"

printf '\n== SUMMARY ==\nPASS=%d FAIL=%d WARN=%d\n' "$pass" "$fail" "$warn"
if [ "$fail" -gt 0 ]; then echo "RESULT: FAIL"; exit 1; fi
echo "RESULT: PASS (with $warn warnings)"
exit 0

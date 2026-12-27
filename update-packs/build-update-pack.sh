#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-only
# Build an erhai update pack (scripts + forky overlay delta + optional in-place
# trixie->forky dist-upgrade helper). Outputs under update-packs/dist/.
#
#   ./build-update-pack.sh 1.0.0 1.1.0
#   ./build-update-pack.sh 1.1.0 1.1.1
#   ./build-update-pack.sh 1.1.1 1.1.2
set -euo pipefail
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
FROM=${1:-}; TO=${2:-}
[ -n "$FROM" ] && [ -n "$TO" ] || { echo "usage: $0 FROM TO (1.0.0 1.1.0 | 1.1.0 1.1.1 | 1.1.1 1.1.2 | 1.1.2 1.1.3 | 1.1.3 1.1.4)" >&2; exit 2; }
case "$FROM-$TO" in
	1.0.0-1.1.0) DEFAULT=scripts; DIST=1 ;;
	1.1.0-1.1.1) DEFAULT=overlay; DIST=0 ;;
	1.1.1-1.1.2) DEFAULT=overlay; DIST=0 ;;
	1.1.2-1.1.3) DEFAULT=overlay; DIST=0 ;;
	1.1.3-1.1.4) DEFAULT=overlay; DIST=0 ;;
	*) echo "unsupported pack: $FROM -> $TO" >&2; exit 2 ;;
esac
NAME="erhai-update-pack-${FROM}-to-${TO}"
STAGE=${STAGE:-$ROOT/update-packs/stage/$NAME}
OUT=${OUT:-$ROOT/update-packs/dist}
BUILD="$ROOT/build"
SCRIPTS="$BUILD/scripts"
OVERLAY="$BUILD/overlay"
ASSETS="$BUILD/assets"
COMMIT=$(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || echo unknown)
BUILT=$(date -u +%Y-%m-%dT%H:%M:%SZ)
rm -rf "$STAGE"; mkdir -p "$STAGE/payload/root/usr/sbin" "$STAGE/payload/root/usr/local/sbin" \
	"$STAGE/payload/root/etc/systemd/system" "$STAGE/payload/root/usr/share/erhai-dualboot/compat" \
	"$STAGE/payload/root/usr/share/doc/erhai-update-pack" "$STAGE/payload/overlay" "$OUT"

# --- runtime scripts (root payload) ---------------------------------------
copy_script() { # src dest-name [mode]
	local src=$1 name=$2 mode=${3:-0755}
	[ -f "$src" ] || return 0
	install -m "$mode" "$src" "$STAGE/payload/root/usr/sbin/$name"
}
for f in skyward-to-android skyward-to-android-via-recovery skyward-status \
         skyward-request-debian skyward-backup-android skyward-store-extract \
         skyward-switch-common.sh erhai-gpu-diag erhai-bt-diag erhai-hw-diag \
         erhai-compat-report erhai-camera-diag erhai-media-diag erhai-flashlight-diag erhai-media-av1 \
         erhai-permission-fix erhai-system-audit erhai-power-diag erhai-charge-suspend; do
	copy_script "$SCRIPTS/$f" "$f"
done
# user-facing helpers live in /usr/bin (default user PATH)
mkdir -p "$STAGE/payload/root/usr/bin"
for f in erhai-torch-ctl erhai-chrome-camera; do
	[ -f "$SCRIPTS/$f" ] && install -m 0755 "$SCRIPTS/$f" "$STAGE/payload/root/usr/bin/$f"
done
# Android/Bluetooth/sensor helpers live in overlay or assets in the build tree.
[ -f "$OVERLAY/usr/sbin/erhai-bt-address" ] && copy_script "$OVERLAY/usr/sbin/erhai-bt-address" erhai-bt-address
[ -f "$OVERLAY/usr/sbin/erhai-sensors-import-registry" ] && copy_script "$OVERLAY/usr/sbin/erhai-sensors-import-registry" erhai-sensors-import-registry
[ -f "$OVERLAY/usr/sbin/erhai-sensors-ssc-delivery" ] && copy_script "$OVERLAY/usr/sbin/erhai-sensors-ssc-delivery" erhai-sensors-ssc-delivery
[ -f "$ASSETS/erhai-import-sensors-from-persist" ] && install -m 0755 "$ASSETS/erhai-import-sensors-from-persist" "$STAGE/payload/root/usr/local/sbin/"
[ -f "$ASSETS/erhai-sensors-import-persist.service" ] && install -m 0644 "$ASSETS/erhai-sensors-import-persist.service" "$STAGE/payload/root/etc/systemd/system/"
[ -f "$BUILD/compat/matrix.json" ] && install -m 0644 "$BUILD/compat/matrix.json" "$STAGE/payload/root/usr/share/erhai-dualboot/compat/matrix.json"
[ -f "$SCRIPTS/erhai-bt-address" ] && copy_script "$SCRIPTS/erhai-bt-address" erhai-bt-address
[ -f "$OVERLAY/usr/libexec/erhai-sensors/ssc-sample-gate" ] && install -D -m 0755 "$OVERLAY/usr/libexec/erhai-sensors/ssc-sample-gate" "$STAGE/payload/root/usr/libexec/erhai-sensors/ssc-sample-gate"

# --- pack metadata/docs ----------------------------------------------------
install -m 0755 "$ROOT/update-packs/templates/install.sh" "$STAGE/install.sh"
install -m 0755 "$ROOT/update-packs/templates/erhai-update-pack-info" "$STAGE/erhai-update-pack-info"
install -m 0755 "$ROOT/update-packs/templates/erhai-update-pack-info" "$STAGE/payload/root/usr/sbin/erhai-update-pack-info"
if [ "$DIST" = 1 ]; then
	install -m 0755 "$ROOT/update-packs/templates/erhai-dist-upgrade-forky" "$STAGE/erhai-dist-upgrade-forky"
fi
README_SRC="$ROOT/update-packs/$FROM-to-$TO/README.md"
[ -f "$README_SRC" ] || README_SRC="$ROOT/update-packs/templates/README-$FROM-to-$TO.md"
install -m 0644 "$README_SRC" "$STAGE/README.md"
install -m 0644 "$README_SRC" "$STAGE/payload/root/usr/share/doc/erhai-update-pack/README.md"
echo "$TO" > "$STAGE/payload/root/usr/share/doc/erhai-update-pack/VERSION"
install -m 0644 "$ROOT/update-packs/templates/erhai-update-pack-info" "$STAGE/payload/root/usr/share/doc/erhai-update-pack/erhai-update-pack-info"
cat > "$STAGE/pack-info.env" <<ENV
PACK_FROM=$FROM
PACK_TO=$TO
PACK_TARGET=forky
PACK_DEFAULT=$DEFAULT
PACK_DIST_UPGRADE=$DIST
PACK_BUILT=$BUILT
PACK_COMMIT=$COMMIT
PACK_INSTALLED=$TO
ENV
cp "$STAGE/pack-info.env" "$STAGE/payload/root/usr/share/doc/erhai-update-pack/pack-info.env"
# optional extra packages for this transition
if [ -s "$ROOT/update-packs/$FROM-to-$TO/packages.txt" ]; then
	cp "$ROOT/update-packs/$FROM-to-$TO/packages.txt" "$STAGE/payload/packages.txt"
fi

# --- forky overlay delta (no modules/firmware; kernel unchanged) -----------
rsync -a --exclude='usr/lib/modules' --exclude='usr/lib/firmware' --exclude='install-overlay.sh' \
	"$OVERLAY/" "$STAGE/payload/overlay/"
# 1.1.0 -> 1.1.1 ships the patched AV1-capable qcom-iris.ko (and keeps the stock
# module under /usr/share/erhai-media for erhai-media-av1 disable). Modules and
# firmware are otherwise unchanged by Debian releases and stay out of git.
if [ "$FROM-$TO" = "1.1.0-1.1.1" ]; then
	REL=7.4.0-rc2-erhai-dev-ge87020348141-af979cf31
	MLIVE=usr/lib/modules/$REL/kernel/drivers/media/platform/qcom/iris/qcom-iris.ko
	install -D -m 0644 "$ROOT/build/media/kernel/qcom-iris-av1.ko" "$STAGE/payload/overlay/$MLIVE"
fi
chmod -R u+rwX,go+rX "$STAGE"

# --- manifest / checksums --------------------------------------------------
python3 - "$STAGE" "$NAME" "$FROM" "$TO" "$DEFAULT" "$DIST" "$BUILT" "$COMMIT" <<'PY'
import hashlib, json, pathlib, sys
stage, name, frm, to, default, dist, built, commit = sys.argv[1:]
root=pathlib.Path(stage)
files={}
for p in sorted(root.rglob('*')):
    if p.is_file() and p.name not in ('SHA256SUMS','pack-info.json'):
        files[str(p.relative_to(root))]={'bytes': p.stat().st_size, 'sha256': hashlib.sha256(p.read_bytes()).hexdigest()}
info={'schema':1,'name':name,'from':frm,'to':to,'target':'forky','default':default,
      'dist_upgrade': bool(int(dist)), 'built':built,'commit':commit,
      'overlay':'forky (no modules/firmware; kernel unchanged)',
      'files':files}
(root/'pack-info.json').write_text(json.dumps(info,indent=2)+'\n')
PY
( cd "$STAGE" && find . -type f ! -name SHA256SUMS -print0 | LC_ALL=C sort -z | xargs -0 sha256sum > SHA256SUMS )
tar -C "$(dirname "$STAGE")" -czf "$OUT/$NAME.tar.gz" "$NAME"
( cd "$OUT" && sha256sum "$NAME.tar.gz" > "$NAME.tar.gz.sha256" )
ls -lh "$OUT/$NAME.tar.gz" "$OUT/$NAME.tar.gz.sha256"
echo "pack: $STAGE"
echo "asset: $OUT/$NAME.tar.gz"

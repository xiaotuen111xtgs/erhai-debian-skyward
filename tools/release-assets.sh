#!/bin/sh
# Assemble, verify and upload the GitHub release assets (1.0.0-era helper;
# 1.1.x release assets are assembled from build/pack + update-packs/dist +
# release-1.1.x/assets and documented in release/ASSETS-1.1.x.md).
# SPDX-License-Identifier: GPL-2.0-only
#
#   tools/release-assets.sh prepare
#   tools/release-assets.sh verify
#   GH_TOKEN=... tools/release-assets.sh upload v1.0.0
#
# `prepare` is for maintainers with the full build tree (release artifacts
# present); it splits the 2.34 GB zip into <2 GiB parts, archives Android
# backup/scripts/tools, and writes SHA256SUMS.assets. Large binaries are not
# committed to git.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RELEASE=${RELEASE_DIR:-$ROOT/release}
OUT=${ASSET_DIR:-$ROOT/dist/release-assets}
REPO=${REPO:-xiaotuen111xtgs/erhai-debian-skyward}
ZIP_SHA=95465d672706f04568a7963e88a71c0d01cfd655196a4fcc9710e0f85dacbb7b
SPLIT_BYTES=${SPLIT_BYTES:-1800M}

usage() { sed -n '2,13p' "$0"; exit "${1:-2}"; }

prepare() {
	[ -f "$RELEASE/debian13-skyward-erhai.zip" ] || {
		echo "prepare: missing $RELEASE/debian13-skyward-erhai.zip (use the full build tree)" >&2
		exit 1
	}
	[ -f "$RELEASE/skyward_erhai_los24_vendor.img" ] || {
		echo "prepare: missing $RELEASE/skyward_erhai_los24_vendor.img" >&2
		exit 1
	}
	rm -rf "$OUT"
	mkdir -p "$OUT"
	split -b "$SPLIT_BYTES" -d -a 2 "$RELEASE/debian13-skyward-erhai.zip" "$OUT/debian13-skyward-erhai.zip.part-"
	cp "$RELEASE/skyward_erhai_los24_vendor.img" "$OUT/"
	cp "$RELEASE/init_boot.img" "$OUT/"
	cp "$RELEASE/debian13-skyward-erhai.manifest.json" "$OUT/"
	cp "$RELEASE/skyward-vendor-boot.patch" "$OUT/"
	cp "$RELEASE/SHA256SUMS" "$OUT/release-SHA256SUMS"
	tar -C "$RELEASE/erhai-dualboot-scripts" --exclude=android-backup -czf "$OUT/erhai-dualboot-scripts.tar.gz" .
	tar -C "$RELEASE/tools" -czf "$OUT/erhai-tools.tar.gz" .
	tar -C "$RELEASE/erhai-dualboot-scripts/android-backup" -I 'zstd -19 -T0' -cf "$OUT/android-backup.tar.zst" .
	( cd "$OUT" && sha256sum android-backup.tar.zst debian13-skyward-erhai.manifest.json \
		debian13-skyward-erhai.zip.part-* erhai-dualboot-scripts.tar.gz \
		erhai-tools.tar.gz init_boot.img release-SHA256SUMS \
		skyward_erhai_los24_vendor.img skyward-vendor-boot.patch > SHA256SUMS.assets )
	verify
}

verify() {
	[ -d "$OUT" ] || { echo "verify: no $OUT; run prepare" >&2; exit 1; }
	( cd "$OUT" && sha256sum -c SHA256SUMS.assets )
	[ -f "$OUT/debian13-skyward-erhai.zip.part-00" ] || { echo "verify: no zip parts" >&2; exit 1; }
	got=$(cat "$OUT"/debian13-skyward-erhai.zip.part-* | sha256sum | cut -d' ' -f1)
	[ "$got" = "$ZIP_SHA" ] || { echo "verify: reassembled zip sha mismatch: $got" >&2; exit 1; }
	echo "verify: OK (zip $got, assets $(wc -l < "$OUT/SHA256SUMS.assets") checks)"
}

upload() {
	tag=${1:-}
	[ -n "$tag" ] || usage 2
	[ -n "${GH_TOKEN:-}" ] || { echo "upload: set GH_TOKEN" >&2; exit 1; }
	verify
	notes=$ROOT/release-notes/$tag.md
	[ -f "$notes" ] || { echo "upload: missing $notes" >&2; exit 1; }
	if ! gh release view "$tag" --repo "$REPO" >/dev/null 2>&1; then
		gh release create "$tag" --repo "$REPO" \
			--title "erhai Debian 13 + Skyward dual boot $tag" \
			--notes-file "$notes" --target main
	fi
	gh release upload "$tag" "$OUT"/* --repo "$REPO" --clobber
	echo "upload: done: https://github.com/$REPO/releases/tag/$tag"
}

case ${1:-} in
	prepare) prepare ;;
	verify) verify ;;
	upload) shift; upload "$@" ;;
	-h|--help|'') usage 0 ;;
	*) usage 2 ;;
esac

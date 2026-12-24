#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for the staged Android restore set in android-backup/.
#
# It does not talk to a tablet. It checks that the four images, their sizes,
# their SHA-256 digests in SHA256SUMS, and the expected digests from the
# LineageOS 24 erhai payload manifest (recorded below) agree; that the
# images still match the copies extracted in build/los-images; and that the
# boot/vendor_boot/dtbo headers are the expected Android image types.

set -u
. "$(dirname -- "$0")/lib.sh"

# Digests from the payload.bin manifest (DeltaArchiveManifest new_partition_info)
# for LineageOS 24 erhai. build/los-images was verified byte-for-byte against
# the manifest when it was extracted; these are the expected values.
EXPECT_BOOT_SHA=b487848dcec2d901a131db660fd8838f7d076c02e6861570478fb3dbe945f850
EXPECT_INIT_SHA=5a8ee6f034228482586c89d6753d4881070cb15af9788f41b7d0cccfca6f5ced
EXPECT_VENDOR_SHA=5fdc2e9a0ef3289baa875b1d3fc76ff1c9816958e9629971c28a1e0eaeade7c6
EXPECT_DTBO_SHA=23c5b7868cb1151e5281698f52af567f6a74c4d2807be6e85a990ba69cab0bb8
# Partition sizes from the same manifest (and the images are whole-partition
# sized, so the restore script's exact-size check accepts them by default).
EXPECT_BOOT_SIZE=100663296
EXPECT_INIT_SIZE=8388608
EXPECT_VENDOR_SIZE=100663296
EXPECT_DTBO_SIZE=25165824

printf '\n== staged Android restore set ==\n'

check "backup directory exists" "$([ -d "$ANDROID_BACKUP" ] && printf yes || printf no)" "yes"
check "SHA256SUMS exists" "$([ -f "$ANDROID_BACKUP/SHA256SUMS" ] && printf yes || printf no)" "yes"

if [ -d "$ANDROID_BACKUP" ] && [ -f "$ANDROID_BACKUP/SHA256SUMS" ]; then
	# The directory holds exactly the four images and the manifest.
	set -- $(LC_ALL=C ls "$ANDROID_BACKUP")
	check "backup directory file count" "$#" "5"
	check "backup directory is sorted/documented set" \
		"$(LC_ALL=C ls "$ANDROID_BACKUP" | tr '\n' ' ')" "SHA256SUMS boot.img dtbo.img init_boot.img vendor_boot.img "

	# sha256sum -c validates the manifest itself.
	man_out=$(cd "$ANDROID_BACKUP" && sha256sum -c SHA256SUMS 2>&1)
	man_rc=$?
	check "SHA256SUMS verifies with sha256sum -c" "$man_rc" "0"
	case $man_out in
		*'boot.img: OK'*) ok "sha256sum -c: boot.img OK" ;;
		*) no "sha256sum -c: boot.img OK missing" ;;
	esac
	case $man_out in
		*'init_boot.img: OK'*) ok "sha256sum -c: init_boot.img OK" ;;
		*) no "sha256sum -c: init_boot.img OK missing" ;;
	esac
	case $man_out in
		*'vendor_boot.img: OK'*) ok "sha256sum -c: vendor_boot.img OK" ;;
		*) no "sha256sum -c: vendor_boot.img OK missing" ;;
	esac
	case $man_out in
		*'dtbo.img: OK'*) ok "sha256sum -c: dtbo.img OK" ;;
		*) no "sha256sum -c: dtbo.img OK missing" ;;
	esac

	# Manifest shape: four lines, "<64 hex>  <name>.img".
	check "SHA256SUMS line count" "$(wc -l < "$ANDROID_BACKUP/SHA256SUMS" | tr -d ' ')" "4"
	bad_lines=$(awk '!/^[0-9a-f]{64}  (boot|init_boot|vendor_boot|dtbo)\.img$/ { n++ } END { print n + 0 }' "$ANDROID_BACKUP/SHA256SUMS")
	check "SHA256SUMS format (sha256sum default, 4 known names)" "$bad_lines" "0"

	# Sizes and hashes against the payload manifest values.
	check "boot.img size" "$(stat -c %s "$ANDROID_BACKUP/boot.img")" "$EXPECT_BOOT_SIZE"
	check "init_boot.img size" "$(stat -c %s "$ANDROID_BACKUP/init_boot.img")" "$EXPECT_INIT_SIZE"
	check "vendor_boot.img size" "$(stat -c %s "$ANDROID_BACKUP/vendor_boot.img")" "$EXPECT_VENDOR_SIZE"
	check "dtbo.img size" "$(stat -c %s "$ANDROID_BACKUP/dtbo.img")" "$EXPECT_DTBO_SIZE"

	check "boot.img SHA-256 (payload manifest)" "$(sum "$ANDROID_BACKUP/boot.img")" "$EXPECT_BOOT_SHA"
	check "init_boot.img SHA-256 (payload manifest)" "$(sum "$ANDROID_BACKUP/init_boot.img")" "$EXPECT_INIT_SHA"
	check "vendor_boot.img SHA-256 (payload manifest)" "$(sum "$ANDROID_BACKUP/vendor_boot.img")" "$EXPECT_VENDOR_SHA"
	check "dtbo.img SHA-256 (payload manifest)" "$(sum "$ANDROID_BACKUP/dtbo.img")" "$EXPECT_DTBO_SHA"

	# Image headers: restore set must be real Android boot/vendor_boot/dtbo
	# images, not arbitrary partition dumps.
	check "boot.img magic ANDROID!" "$(dd if="$ANDROID_BACKUP/boot.img" bs=1 count=8 2>/dev/null)" "ANDROID!"
	check "init_boot.img magic ANDROID!" "$(dd if="$ANDROID_BACKUP/init_boot.img" bs=1 count=8 2>/dev/null)" "ANDROID!"
	check "vendor_boot.img magic VNDRBOOT" "$(dd if="$ANDROID_BACKUP/vendor_boot.img" bs=1 count=8 2>/dev/null)" "VNDRBOOT"
	check "dtbo.img magic d7b7ab1e" "$(dd if="$ANDROID_BACKUP/dtbo.img" bs=1 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')" "d7b7ab1e"

	# The staged copies must equal the extracted payload images.
	if [ -d "$LOS_IMAGES" ]; then
		for n in boot init_boot vendor_boot dtbo; do
			if cmp -s "$ANDROID_BACKUP/$n.img" "$LOS_IMAGES/$n.img"; then
				ok "$n.img identical to build/los-images/$n.img"
			else
				no "$n.img differs from build/los-images/$n.img"
			fi
		done
	else
		ok "build/los-images not present; staged-copy comparison skipped"
	fi
fi

finish_test "test-backup-set"

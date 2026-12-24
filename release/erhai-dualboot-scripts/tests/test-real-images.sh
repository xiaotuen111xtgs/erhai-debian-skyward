#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# End-to-end test of skyward-to-android and skyward-status against the real
# staged Android restore set (build/scripts/android-backup: boot 96 MiB,
# init_boot 8 MiB, vendor_boot 96 MiB, dtbo 24 MiB) using --dev-dir fixtures
# of the real partition sizes. No host partition, /metadata or reboot path is
# touched; the fixtures live in a temporary directory and are removed.
#
# This proves that the exact-size default accepts the real images, that the
# whole-partition writes and SHA-256 read-backs work at real sizes, that the
# Skyward state patch handles the real saved hashes, and that skyward-status
# then reports a consistent Android-in-the-slot state.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work real

if [ ! -f "$ANDROID_BACKUP/SHA256SUMS" ] || [ ! -f "$ANDROID_BACKUP/boot.img" ]; then
	printf 'real images: %s is incomplete; run test-backup-set.sh first\n' "$ANDROID_BACKUP"
	finish_test "test-real-images"
	exit 1
fi

state_rel=metadata/skyward/systems.toml
rb_boot=$(sum "$ANDROID_BACKUP/boot.img")
rb_init=$(sum "$ANDROID_BACKUP/init_boot.img")
rb_vendor=$(sum "$ANDROID_BACKUP/vendor_boot.img")
rb_dtbo=$(sum "$ANDROID_BACKUP/dtbo.img")
R_BOOT=100663296
R_INIT=8388608
R_VENDOR=100663296
R_DTBO=25165824

printf '\n== real restore set through a full --dev-dir restore ==\n'

dev=$work/dev-real
mkdir -p "$dev/metadata/skyward"
truncate -s "$R_BOOT" "$dev/boot_a"
truncate -s "$R_INIT" "$dev/init_boot_a"
truncate -s "$R_VENDOR" "$dev/vendor_boot_a"
truncate -s "$R_DTBO" "$dev/dtbo_a"
truncate -s "$R_BOOT" "$dev/boot_b"
truncate -s "$R_INIT" "$dev/init_boot_b"
truncate -s "$R_VENDOR" "$dev/vendor_boot_b"
truncate -s "$R_DTBO" "$dev/dtbo_b"
printf '_a\n' > "$dev/slot"
write_flags "$dev" 0x0004000000000000 0x0000000000000000

old_boot=$(sum "$dev/boot_a")
old_init=$(sum "$dev/init_boot_a")
old_vendor=$(sum "$dev/vendor_boot_a")
write_state "$dev/$state_rel" debian _a "$old_boot" "$old_init" "$rb_boot" "$rb_init" installed "$old_vendor" "$rb_vendor" "$R_VENDOR"
chmod 600 "$dev/$state_rel"

reset_calls
run "$SWITCH" --dev-dir "$dev" --from "$ANDROID_BACKUP" --no-reboot --log-file "$work/real.log"
check_rc "real restore: succeeds" 0
check_no_host_calls "real restore: no host-mutating commands"
out_not_contains "real restore: no warnings" "warning:"
check "real restore: boot_a equals real boot.img" "$(sum "$dev/boot_a")" "$rb_boot"
check "real restore: init_boot_a equals real init_boot.img" "$(sum "$dev/init_boot_a")" "$rb_init"
check "real restore: vendor_boot_a equals real vendor_boot.img" "$(sum "$dev/vendor_boot_a")" "$rb_vendor"
check "real restore: dtbo_a equals real dtbo.img" "$(sum "$dev/dtbo_a")" "$rb_dtbo"
check "real restore: boot_a bytes equal boot.img" "$(cmp -s "$dev/boot_a" "$ANDROID_BACKUP/boot.img" && printf yes || printf no)" "yes"
check "real restore: vendor_boot_a bytes equal vendor_boot.img" "$(cmp -s "$dev/vendor_boot_a" "$ANDROID_BACKUP/vendor_boot.img" && printf yes || printf no)" "yes"
out_contains "real restore: read-back verified" "verified boot_a read-back: sha256 $rb_boot matches boot.img"
out_contains "real restore: state cleared" "cleared Skyward state in"
file_not_contains "real restore: occupied removed" "$dev/$state_rel" "occupied ="
file_not_contains "real restore: [written] removed" "$dev/$state_rel" "[written]"
file_not_contains "real restore: [switching] removed" "$dev/$state_rel" "[switching]"
file_contains "real restore: saved hashes preserved" "$dev/$state_rel" "boot = \"$rb_boot\""
file_contains "real restore: saved init_boot preserved" "$dev/$state_rel" "init_boot = \"$rb_init\""
file_contains "real restore: system id preserved" "$dev/$state_rel" 'id = "debian"'
file_contains "real restore: new vendor_boot key preserved" "$dev/$state_rel" 'vendor_boot_image = "keep-this-new-key"'

printf '\n== status after the real restore ==\n'

reset_calls
run "$STATUS" --dev-dir "$dev" --store "$ANDROID_BACKUP"
check_rc "real status: succeeds" 0
check_no_host_calls "real status: no host-mutating commands"
out_contains "real status: boot marker and match" "boot_a: sha256=$rb_boot size=$R_BOOT marker=android-boot header_version=4"
out_contains "real status: boot matches backup" "backup=MATCH(boot.img)"
out_contains "real status: init_boot matches backup" "init_boot_a: sha256=$rb_init size=$R_INIT marker=android-boot"
out_contains "real status: init_boot backup match" "backup=MATCH(init_boot.img)"
out_contains "real status: vendor_boot marker and match" "vendor_boot_a: sha256=$rb_vendor size=$R_VENDOR marker=vendor-boot header_version=4"
out_contains "real status: vendor_boot backup match" "backup=MATCH(vendor_boot.img)"
out_contains "real status: dtbo marker and match" "dtbo_a: sha256=$rb_dtbo size=$R_DTBO marker=dtbo backup=MATCH(dtbo.img)"
out_contains "real status: overall set matches" "android-boot-set: MATCH (boot=1 init_boot=1 vendor_boot=1 dtbo=1)"
out_contains "real status: saved vs backup matches" "saved-vs-backup: matches Android backup set (3 hashes)"
out_contains "real status: state and partitions consistent" "state-vs-partitions: consistent — Android backup set is in the slot and occupied is unset"
out_contains "real status: occupied absent" "occupied: <absent>"

printf '\n== idempotence at real sizes ==\n'

before_state=$(sum "$dev/$state_rel")
run "$SWITCH" --dev-dir "$dev" --from "$ANDROID_BACKUP" --no-reboot --log-file "$work/real.log"
check_rc "real idempotence: second run succeeds" 0
out_contains "real idempotence: boot already matches" "boot_a already matches boot.img"
out_contains "real idempotence: state already clear" "Skyward state (system 'debian') is already clear"
check "real idempotence: state unchanged" "$(sum "$dev/$state_rel")" "$before_state"

finish_test "test-real-images"

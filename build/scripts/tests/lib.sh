# SPDX-License-Identifier: GPL-2.0-only
#
# Shared helpers for the skyward switch self-tests.
#
# Every test uses --dev-dir fixtures (plain files in a temporary directory).
# PATH is prefixed with stubs for host-mutating commands (systemctl, reboot,
# mount, umount, blockdev, lsblk, blkid, flock, svc, setprop, fastboot) that
# record any invocation and fail; tests assert that no such command was
# called. No test touches real partitions, /metadata, /var/log or the reboot
# path.

TESTS_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SCRIPTS_DIR=$(CDPATH= cd -- "$TESTS_DIR/.." && pwd)
SWITCH=$SCRIPTS_DIR/skyward-to-android
RECOVERY=$SCRIPTS_DIR/skyward-to-android-via-recovery
STATUS=$SCRIPTS_DIR/skyward-status
ANDROID_HELPER=$SCRIPTS_DIR/skyward-request-debian
ANDROID_BACKUP_TOOL=$SCRIPTS_DIR/skyward-backup-android
STORE_EXTRACT=$SCRIPTS_DIR/skyward-store-extract
ANDROID_BACKUP=$SCRIPTS_DIR/android-backup
LOS_IMAGES=$SCRIPTS_DIR/../los-images

# Small partition-sized fixtures: every size is a multiple of 4096 so headers
# and whole-partition writes behave like the real partitions, just smaller.
BOOT_SIZE=$((256 * 1024))
INIT_SIZE=$((64 * 1024))
VENDOR_SIZE=$((256 * 1024))
DTBO_SIZE=$((32 * 1024))
MISC_SIZE=4096

pass=0
fail=0
RC=0
work=
backup=
stub_dir=

ok() {
	pass=$((pass + 1))
	printf 'ok   %s\n' "$*"
}

no() {
	fail=$((fail + 1))
	printf 'FAIL %s\n' "$*"
}

check() { # <label> <got> <want>
	if [ "$2" = "$3" ]; then
		ok "$1"
	else
		no "$1 (got '$2', want '$3')"
	fi
}

check_rc() { # <label> <want-rc>; uses $RC
	check "$1 exit code" "$RC" "$2"
}

# Read the combined output of the last run() into $OUT_TEXT.
out() { cat "$work/out" 2>/dev/null; }
OUT_TEXT=
out_contains() { # <label> <needle>
	if printf '%s' "$OUT_TEXT" | grep -Fq -- "$2"; then
		ok "$1"
	else
		no "$1 (output did not contain: $2)"
	fi
}
out_not_contains() { # <label> <needle>
	if printf '%s' "$OUT_TEXT" | grep -Fq -- "$2"; then
		no "$1 (output unexpectedly contained: $2)"
	else
		ok "$1"
	fi
}

file_contains() { # <label> <file> <needle>
	if grep -Fq -- "$3" "$2" 2>/dev/null; then
		ok "$1"
	else
		no "$1 (file $2 did not contain: $3)"
	fi
}
file_not_contains() { # <label> <file> <needle>
	if grep -Fq -- "$3" "$2" 2>/dev/null; then
		no "$1 (file $2 unexpectedly contained: $3)"
	else
		ok "$1"
	fi
}

sum() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }

dev_parts_sha() { # <dev-dir>: one digest over all boot-set fixtures
	(
		cd "$1" 2>/dev/null || exit 1
		for n in boot_a boot_b init_boot_a init_boot_b vendor_boot_a vendor_boot_b dtbo_a dtbo_b; do
			[ -e "$n" ] && sha256sum "$n"
		done
	) | sha256sum | cut -d' ' -f1
}

tree_sha() { # <dir>: one digest over every file path and content
	(
		cd "$1" 2>/dev/null || exit 1
		find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
	) | sha256sum | cut -d' ' -f1
}

slice_sha() { # <file> <offset> <length>
	dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null | sha256sum | cut -d' ' -f1
}

# Count bytes in a field that are not NUL (0 means the field is all zeros).
nonzero_bytes() { # <file> <offset> <length>
	dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null | tr -d '\000' | wc -c | tr -d ' \t\r\n'
}

# Run a command with combined output captured in $work/out and status in $RC.
run() {
	: > "$work/out"
	"$@" > "$work/out" 2>&1
	RC=$?
	OUT_TEXT=$(cat "$work/out" 2>/dev/null)
	return 0
}

reset_calls() { : > "$HOST_CALL_LOG"; }

check_no_host_calls() { # <label>
	if [ -s "$HOST_CALL_LOG" ]; then
		no "$1 (host commands called: $(tr '\n' ';' < "$HOST_CALL_LOG"))"
	else
		ok "$1"
	fi
}

setup_work() { # <name>
	work=$(mktemp -d "${TMPDIR:-/tmp}/skyward-test-$1.XXXXXX") ||
		{ printf 'lib: cannot create a temporary directory\n' >&2; exit 1; }
	trap 'rm -rf "$work"' EXIT
	stub_dir=$work/stubs
	mkdir -p "$stub_dir" || exit 1
	export HOST_CALL_LOG=$work/host-calls
	: > "$HOST_CALL_LOG"
	for c in systemctl reboot mount umount blockdev lsblk blkid flock svc setprop fastboot; do
		printf '#!/bin/sh\nprintf "%%s %%s\\n" "%s" "$*" >> "$HOST_CALL_LOG"\nexit 99\n' "$c" > "$stub_dir/$c"
		chmod +x "$stub_dir/$c"
	done
	PATH=$stub_dir:$PATH
	export PATH
	backup=$work/android-backup
	make_backup_set "$backup" fixture || exit 1
}

# ---------------------------------------------------------------------------
# Fixture builders

part_size_for() {
	case $1 in
		boot) printf '%s\n' "$BOOT_SIZE" ;;
		init_boot) printf '%s\n' "$INIT_SIZE" ;;
		vendor_boot) printf '%s\n' "$VENDOR_SIZE" ;;
		dtbo) printf '%s\n' "$DTBO_SIZE" ;;
		*) return 1 ;;
	esac
}

# A fixed-size "partition" file, zero-filled with a marker at offset 0.
make_part() { # <file> <size> <marker>
	mp_file=$1
	mp_size=$2
	mp_marker=$3
	[ "$mp_size" -gt 0 ] && [ $((mp_size % 4096)) -eq 0 ] || return 1
	dd if=/dev/zero of="$mp_file" bs=4096 count=$((mp_size / 4096)) 2>/dev/null || return 1
	printf '%s' "$mp_marker" | dd of="$mp_file" bs=1 conv=notrunc 2>/dev/null || return 1
	return 0
}

# Write an Android boot image header (v4): magic, os_version, header_size,
# header_version at 40, cmdline at 44.
write_boot_header() { # <file> <cmdline>
	printf 'ANDROID!' | dd of="$1" bs=1 seek=0 conv=notrunc 2>/dev/null
	printf '\004\000\000\000' | dd of="$1" bs=1 seek=40 conv=notrunc 2>/dev/null
	printf '%s' "$2" | dd of="$1" bs=1 seek=44 conv=notrunc 2>/dev/null
}

# init_boot: ANDROID! magic, kernel_size 0, header_version 4, cmdline at 44.
write_init_boot_header() { # <file> <cmdline>
	printf 'ANDROID!' | dd of="$1" bs=1 seek=0 conv=notrunc 2>/dev/null
	printf '\004\000\000\000' | dd of="$1" bs=1 seek=40 conv=notrunc 2>/dev/null
	printf '%s' "$2" | dd of="$1" bs=1 seek=44 conv=notrunc 2>/dev/null
}

# vendor_boot v4: VNDRBOOT magic, header_version 4 at 8, cmdline at 28.
write_vendor_boot_header() { # <file> <cmdline>
	printf 'VNDRBOOT' | dd of="$1" bs=1 seek=0 conv=notrunc 2>/dev/null
	printf '\004\000\000\000' | dd of="$1" bs=1 seek=8 conv=notrunc 2>/dev/null
	printf '%s' "$2" | dd of="$1" bs=1 seek=28 conv=notrunc 2>/dev/null
}

write_dtbo_magic() { # <file>
	printf '\327\267\253\036' | dd of="$1" bs=1 seek=0 conv=notrunc 2>/dev/null
}

# A small Android backup set with real headers and a SHA256SUMS manifest.
make_backup_set() { # <dir> <tag>
	mb_dir=$1
	mb_tag=$2
	mkdir -p "$mb_dir" || return 1
	make_part "$mb_dir/boot.img" "$BOOT_SIZE" "ANDROID!$mb_tag" || return 1
	write_boot_header "$mb_dir/boot.img" "androidboot.hardware=erhai androidboot.slot_suffix=_a erhai.test=$mb_tag"
	make_part "$mb_dir/init_boot.img" "$INIT_SIZE" "ANDROID!$mb_tag" || return 1
	write_init_boot_header "$mb_dir/init_boot.img" "androidboot.hardware=erhai erhai.test=$mb_tag"
	make_part "$mb_dir/vendor_boot.img" "$VENDOR_SIZE" "VNDRBOOT$mb_tag" || return 1
	write_vendor_boot_header "$mb_dir/vendor_boot.img" "androidboot.hardware=erhai erhai.test=$mb_tag"
	make_part "$mb_dir/dtbo.img" "$DTBO_SIZE" "DTBO$mb_tag" || return 1
	write_dtbo_magic "$mb_dir/dtbo.img"
	(
		cd "$mb_dir" || exit 1
		sha256sum boot.img init_boot.img vendor_boot.img dtbo.img > SHA256SUMS
	)
}

# Two full slots of "Debian boot set" content, plus a slot fixture. The
# slot file can be removed for GPT-only or conflicting-evidence tests.
make_dev() { # <dir> [slot]
	md_dir=$1
	md_slot=${2:-_a}
	mkdir -p "$md_dir" || return 1
	for s in _a _b; do
		for n in boot init_boot vendor_boot dtbo; do
			make_part "$md_dir/$n$s" "$(part_size_for "$n")" "DEBIAN-$n$s" || return 1
		done
	done
	printf '%s\n' "$md_slot" > "$md_dir/slot"
}

write_flags() { # <dev-dir> <boot_a flags> <boot_b flags>; '-' omits that fixture
	wf_dir=$1
	[ "$2" = - ] || printf '%s\n' "$2" > "$wf_dir/boot_a.flags"
	[ "$3" = - ] || printf '%s\n' "$3" > "$wf_dir/boot_b.flags"
}

# A 4096-byte misc fixture: zeros, sentinel status (32..63), stage (832..863),
# reserved dots (864..2047) and a tail sentinel after the 2048-byte BCB.
make_misc() { # <file> [status-char] [stage-char] [tail-char]
	mm_file=$1
	mm_status=${2:-S}
	mm_stage=${3:-T}
	mm_tail=${4:-Z}
	dd if=/dev/zero of="$mm_file" bs=4096 count=1 2>/dev/null || return 1
	printf '%32s' '' | tr ' ' "$mm_status" | dd of="$mm_file" bs=1 seek=32 conv=notrunc 2>/dev/null
	printf '%32s' '' | tr ' ' "$mm_stage" | dd of="$mm_file" bs=1 seek=832 conv=notrunc 2>/dev/null
	printf '%1184s' '' | tr ' ' '.' | dd of="$mm_file" bs=1 seek=864 conv=notrunc 2>/dev/null
	printf '%2048s' '' | tr ' ' "$mm_tail" | dd of="$mm_file" bs=1 seek=2048 conv=notrunc 2>/dev/null
	return 0
}

# Lay an arbitrary BCB command/recovery message into a misc fixture at the
# defined offsets, preserving everything else.
write_bcb() { # <file> <command> <message>
	wb_file=$1
	wb_cmd=$2
	wb_msg=$3
	dd if=/dev/zero of="$wb_file" bs=1 seek=0 count=32 conv=notrunc 2>/dev/null
	printf '%s' "$wb_cmd" | dd of="$wb_file" bs=1 seek=0 conv=notrunc 2>/dev/null
	dd if=/dev/zero of="$wb_file" bs=1 seek=64 count=768 conv=notrunc 2>/dev/null
	printf '%s' "$wb_msg" | dd of="$wb_file" bs=1 seek=64 conv=notrunc 2>/dev/null
}

# Skyward state fixture in the shape toml::to_string produces for State, plus
# a comment and vendor_boot keys (from the erhai vendor_boot extension) that
# must survive a patch. Empty fields omit the corresponding key/section.
# Usage: write_state <file> <system-id> <occupied> <written-boot> <written-init> <saved-boot> <saved-init> [switching-to] [written-vendor-boot] [saved-vendor-boot] [store-vendor-boot-size]
# The last two model the erhai vendor_boot extension: Saved.vendor_boot and
# Store.vendor_boot. They are omitted when empty, as older Skyward states do.
write_state() {
	ws_file=$1
	ws_id=$2
	ws_occ=$3
	ws_wb=$4
	ws_wi=$5
	ws_sb=$6
	ws_si=$7
	ws_sw=${8:-}
	ws_wv=${9:-}
	ws_svb=${10:-}
	ws_stvb=${11:-}
	mkdir -p "$(dirname -- "$ws_file")" || return 1
	{
		printf '# fixture Skyward state: this comment must survive a text edit\n'
		if [ -n "$ws_occ" ]; then
			printf 'occupied = "%s"\n' "$ws_occ"
		fi
		printf '\n[store]\nboot = %s\ninit_boot = %s\n' "$BOOT_SIZE" "$INIT_SIZE"
		if [ -n "$ws_stvb" ]; then
			printf 'vendor_boot = %s\n' "$ws_stvb"
		fi
		printf '\n'
		printf '[store.area]\npartition = "userdata"\nfile = "/data/skyward/systems/store"\nid = "00112233445566778899aabbccddeeff"\nsize = 268435456\nextents = [[1048576, 268435456]]\n\n'
		if [ -n "$ws_sb" ]; then
			printf '[saved]\nentry = 1\nboot = "%s"\ninit_boot = "%s"\n' "$ws_sb" "$ws_si"
			if [ -n "$ws_svb" ]; then
				printf 'vendor_boot = "%s"\n' "$ws_svb"
			fi
			printf '\n'
		fi
		if [ -n "$ws_id" ]; then
			printf '[system]\nid = "%s"\nname = "Debian 13"\nversion = "13"\nfilesystem = "ext4"\ninit = "/sbin/init"\nvendor_boot = "1111111111111111111111111111111111111111111111111111111111111111"\ndtbo = "2222222222222222222222222222222222222222222222222222222222222222"\nvendor_boot_image = "keep-this-new-key"\n\n' "$ws_id"
			printf '[system.root]\npartition = "userdata"\nfile = "/data/skyward/systems/debian"\nid = "00112233445566778899aabbccddeeff"\nsize = 10737418240\nextents = [[1048576, 10737418240]]\n\n'
			printf '[system.set]\nentry = 2\nboot = "3333333333333333333333333333333333333333333333333333333333333333"\ninit_boot = "4444444444444444444444444444444444444444444444444444444444444444"\n\n'
		fi
		if [ -n "$ws_wb" ]; then
			printf '[written]\nboot = "%s"\ninit_boot = "%s"\n' "$ws_wb" "$ws_wi"
			if [ -n "$ws_wv" ]; then
				printf 'vendor_boot = "%s"\n' "$ws_wv"
			fi
			printf '\n'
		fi
		if [ -n "$ws_sw" ]; then
			printf '[switching]\nto = "%s"\nslot = "_a"\nsaved = false\n\n' "$ws_sw"
		fi
	} > "$ws_file"
}

# Bootloader-control-block field helpers used by the BCB tests.
bcb_cmd_text() { # <misc>
	dd if="$1" bs=1 skip=0 count=32 2>/dev/null | tr '\0' '\n' | awk 'NF == 0 { exit } { print }'
}
bcb_msg_text() { # <misc>
	dd if="$1" bs=1 skip=64 count=768 2>/dev/null | tr '\0' '\n' | awk 'NF == 0 { exit } { print }'
}

# Verify the standard BCB layout against a pre-image and an expected
# recovery-message file (which must start with "recovery\n").
# check_bcb_layout <label-prefix> <misc> <pre> <expected-message-file>
check_bcb_layout() {
	cbl_lbl=$1
	cbl_file=$2
	cbl_pre=$3
	cbl_em=$4
	cbl_em_len=$(wc -c < "$cbl_em" | tr -d ' \t\r\n')
	printf 'boot-recovery' > "$work/exp.cmd"
	if dd if="$cbl_file" bs=1 count=13 2>/dev/null | cmp -s - "$work/exp.cmd"; then
		ok "$cbl_lbl command field starts with boot-recovery"
	else
		no "$cbl_lbl command field does not start with boot-recovery"
	fi
	check "$cbl_lbl command field NUL-padded through byte 31" "$(nonzero_bytes "$cbl_file" 13 19)" "0"
	if dd if="$cbl_file" bs=1 skip=64 count="$cbl_em_len" 2>/dev/null | cmp -s - "$cbl_em"; then
		ok "$cbl_lbl recovery message begins at offset 64"
	else
		no "$cbl_lbl recovery message does not begin at offset 64"
	fi
	check "$cbl_lbl recovery field NUL-padded through byte 831" \
		"$(nonzero_bytes "$cbl_file" "$((64 + cbl_em_len))" "$((768 - cbl_em_len))")" "0"
	check "$cbl_lbl status field (32..63) preserved" "$(slice_sha "$cbl_file" 32 32)" "$(slice_sha "$cbl_pre" 32 32)"
	check "$cbl_lbl stage field (832..863) preserved" "$(slice_sha "$cbl_file" 832 32)" "$(slice_sha "$cbl_pre" 832 32)"
	check "$cbl_lbl reserved field (864..2047) preserved" "$(slice_sha "$cbl_file" 864 1184)" "$(slice_sha "$cbl_pre" 864 1184)"
	check "$cbl_lbl bytes after the 2048-byte BCB preserved" "$(slice_sha "$cbl_file" 2048 2048)" "$(slice_sha "$cbl_pre" 2048 2048)"
}

# Report and exit for one test file.
finish_test() { # <name>
	printf '\n%s: %d passed, %d failed\n' "$1" "$pass" "$fail"
	[ "$fail" = 0 ]
}

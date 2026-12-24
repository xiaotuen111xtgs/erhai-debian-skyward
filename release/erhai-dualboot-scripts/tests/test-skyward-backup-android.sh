#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for the Android-side skyward-backup-android helper (refresh the
# Android boot set used by skyward-to-android). The helper runs with `sh`
# (its shebang is /system/bin/sh for Android) against --dev-dir fixtures;
# host-mutating commands are stubbed and asserted never to run.
#
# Covers: slot detection (slot fixture, --slot, conflicts), copying the
# active slot's boot/init_boot/vendor_boot/dtbo with per-copy SHA-256
# verification, SHA256SUMS generation, dry-run, existing-output refusal and
# --force, optional dtbo, missing required partitions, and a round trip where
# skyward-to-android restores from the freshly backed-up directory.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work backuphelper

BACKUP_TOOL=$ANDROID_BACKUP_TOOL

run_backup() { # <dev-dir> [args...]
	dev=$1
	shift
	reset_calls
	run sh "$BACKUP_TOOL" --dev-dir "$dev" "$@"
}

# A dev fixture whose active slot holds the fixture Android backup set.
make_backup_dev() { # <dev-dir> [slot]
	mbd_dev=$1
	mbd_slot=${2:-_a}
	mkdir -p "$mbd_dev" || return 1
	for mbd_n in boot init_boot vendor_boot dtbo; do
		cp "$backup/$mbd_n.img" "$mbd_dev/${mbd_n}${mbd_slot}" || return 1
	done
	printf '%s\n' "$mbd_slot" > "$mbd_dev/slot"
}

printf '\n== back up the active slot ==\n'

dev=$work/dev-a
make_backup_dev "$dev" _a
dev_before=$(tree_sha "$dev")
out=$work/backup-a
run_backup "$dev" --out "$out"
check_rc "backup: succeeds" 0
check_no_host_calls "backup: no host-mutating commands"
check "backup: source partitions untouched" "$(tree_sha "$dev")" "$dev_before"
out_contains "backup: reports slot from fixture" "active slot: _a (evidence: slot file)"
out_contains "backup: reports the output directory" "output directory: $out"
out_contains "backup: reports boot copy" "copied boot_a"
out_contains "backup: reports init_boot copy" "copied init_boot_a"
out_contains "backup: reports vendor_boot copy" "copied vendor_boot_a"
out_contains "backup: reports dtbo copy" "copied dtbo_a"
out_contains "backup: reports completion" "backup complete: $out"
out_contains "backup: explains the next step" "usr/share/erhai-dualboot/android/"
check "backup: directory contains exactly 5 files" "$(LC_ALL=C ls "$out" | tr '\n' ' ')" "SHA256SUMS boot.img dtbo.img init_boot.img vendor_boot.img "
for n in boot init_boot vendor_boot dtbo; do
	check "backup: $n.img bytes equal source" "$(cmp -s "$out/$n.img" "$backup/$n.img" && printf yes || printf no)" "yes"
	check "backup: $n.img SHA-256 equals source" "$(sum "$out/$n.img")" "$(sum "$backup/$n.img")"
done
check "backup: SHA256SUMS bytes equal the backup set manifest" "$(cmp -s "$out/SHA256SUMS" "$backup/SHA256SUMS" && printf yes || printf no)" "yes"
check "backup: SHA256SUMS verifies" "$(cd "$out" && sha256sum -c SHA256SUMS >/dev/null 2>&1 && printf yes || printf no)" "yes"
check "backup: no SHA256SUMS temp left beside output" "$(ls "$work" | grep -c '^backup-a\.new\.' || true)" "0"

printf '\n== dry-run ==\n'

dev=$work/dev-dry
make_backup_dev "$dev" _a
out=$work/backup-dry
run_backup "$dev" --out "$out" --dry-run
check_rc "dry-run: succeeds" 0
check_no_host_calls "dry-run: no host-mutating commands"
out_contains "dry-run: plans boot" "dry-run: would back up boot_a"
out_contains "dry-run: plans init_boot" "dry-run: would back up init_boot_a"
out_contains "dry-run: plans vendor_boot" "dry-run: would back up vendor_boot_a"
out_contains "dry-run: plans dtbo" "dry-run: would back up dtbo_a"
out_contains "dry-run: says nothing written" "dry-run: nothing was written"
check "dry-run: output directory not created" "$([ -e "$out" ] && printf yes || printf no)" "no"

printf '\n== existing output and --force ==\n'

dev=$work/dev-force
make_backup_dev "$dev" _a
out=$work/backup-force
mkdir -p "$out"
printf 'stale' > "$out/old-file"
run_backup "$dev" --out "$out"
check_rc "existing output without --force: refused" 1
out_contains "existing output: explains" "output directory already exists"
check "existing output: left untouched" "$(cat "$out/old-file" 2>/dev/null)" "stale"
check_no_host_calls "existing output: no host-mutating commands"

run_backup "$dev" --out "$out" --force
check_rc "existing output with --force: succeeds" 0
out_contains "--force: reports replacement" "replacing existing output directory"
check "--force: old file removed" "$([ -e "$out/old-file" ] && printf yes || printf no)" "no"
check "--force: backup installed" "$(cmp -s "$out/boot.img" "$backup/boot.img" && printf yes || printf no)" "yes"
check "--force: SHA256SUMS installed" "$(cmp -s "$out/SHA256SUMS" "$backup/SHA256SUMS" && printf yes || printf no)" "yes"

printf '\n== nested output path and side effects ==\n'

dev=$work/dev-nested
make_backup_dev "$dev" _a
out=$work/nested/deeper/backup
run_backup "$dev" --out "$out"
check_rc "nested output: succeeds" 0
out_contains "nested output: reports completion" "backup complete: $out"
check "nested output: images installed" "$(cmp -s "$out/vendor_boot.img" "$backup/vendor_boot.img" && printf yes || printf no)" "yes"

printf '\n== slot variants ==\n'

# Slot B fixture: only the B partitions exist and B is selected.
dev=$work/dev-b
make_backup_dev "$dev" _b
out=$work/backup-b
run_backup "$dev" --out "$out"
check_rc "slot B: succeeds" 0
out_contains "slot B: evidence is the fixture" "active slot: _b (evidence: slot file)"
out_contains "slot B: backed up boot_b" "copied boot_b"
check "slot B: boot.img equals backup" "$(cmp -s "$out/boot.img" "$backup/boot.img" && printf yes || printf no)" "yes"
check "slot B: SHA256SUMS verifies" "$(cd "$out" && sha256sum -c SHA256SUMS >/dev/null 2>&1 && printf yes || printf no)" "yes"

# --slot disagrees with the slot fixture: refused.
dev=$work/dev-conflict
make_backup_dev "$dev" _a
out=$work/backup-conflict
run_backup "$dev" --out "$out" --slot _b
check_rc "--slot conflict: refused" 2
out_contains "--slot conflict: explains" "slot evidence conflicts"
check "--slot conflict: no output directory" "$([ -e "$out" ] && printf yes || printf no)" "no"
check_no_host_calls "--slot conflict: no host-mutating commands"

# No evidence at all: refused.
dev=$work/dev-noslot
make_backup_dev "$dev" _a
rm -f "$dev/slot"
out=$work/backup-noslot
run_backup "$dev" --out "$out"
check_rc "no slot evidence: refused" 2
out_contains "no slot evidence: explains" "cannot determine the active boot slot"
check "no slot evidence: no output directory" "$([ -e "$out" ] && printf yes || printf no)" "no"

# --slot fills in when there is no fixture.
dev=$work/dev-slotopt
make_backup_dev "$dev" _a
rm -f "$dev/slot"
out=$work/backup-slotopt
run_backup "$dev" --out "$out" --slot _a
check_rc "--slot fallback: succeeds" 0
out_contains "--slot fallback: evidence is --slot" "active slot: _a (evidence: --slot)"
check "--slot fallback: backup installed" "$(cmp -s "$out/boot.img" "$backup/boot.img" && printf yes || printf no)" "yes"

printf '\n== missing partitions ==\n'

# A required partition missing: refused, no output.
dev=$work/dev-missing
make_backup_dev "$dev" _a
rm -f "$dev/vendor_boot_a"
out=$work/backup-missing
run_backup "$dev" --out "$out"
check_rc "missing vendor_boot: refused" 3
out_contains "missing vendor_boot: explains" "required partition vendor_boot_a is missing or unreadable"
check "missing vendor_boot: no output directory" "$([ -e "$out" ] && printf yes || printf no)" "no"
check_no_host_calls "missing vendor_boot: no host-mutating commands"

# dtbo is optional: a backup without it is valid and has a 3-line manifest.
dev=$work/dev-nodtbo
make_backup_dev "$dev" _a
rm -f "$dev/dtbo_a"
out=$work/backup-nodtbo
run_backup "$dev" --out "$out"
check_rc "missing dtbo: succeeds" 0
out_contains "missing dtbo: reports optional" "dtbo_a is absent (optional)"
check "missing dtbo: no dtbo.img" "$([ -e "$out/dtbo.img" ] && printf yes || printf no)" "no"
check "missing dtbo: SHA256SUMS has 3 lines" "$(wc -l < "$out/SHA256SUMS" | tr -d ' ')" "3"
check "missing dtbo: SHA256SUMS verifies" "$(cd "$out" && sha256sum -c SHA256SUMS >/dev/null 2>&1 && printf yes || printf no)" "yes"

printf '\n== round trip: restored from a freshly backed-up set ==\n'

# Use the backup produced from dev-a as the restore source for skyward-to-android.
target=$work/dev-target
make_dev "$target" _a
reset_calls
run "$SWITCH" --dev-dir "$target" --from "$work/backup-a" --no-reboot --log-file "$work/roundtrip.log"
check_rc "round trip: restore from fresh backup succeeds" 0
check_no_host_calls "round trip: no host-mutating commands"
out_contains "round trip: boot read-back verified" "verified boot_a read-back: sha256 $(sum "$backup/boot.img") matches boot.img"
out_contains "round trip: state absent handled" "no Skyward state at"
check "round trip: boot_a equals backup" "$(cmp -s "$target/boot_a" "$backup/boot.img" && printf yes || printf no)" "yes"
check "round trip: vendor_boot_a equals backup" "$(cmp -s "$target/vendor_boot_a" "$backup/vendor_boot.img" && printf yes || printf no)" "yes"
check "round trip: dtbo_a equals backup" "$(cmp -s "$target/dtbo_a" "$backup/dtbo.img" && printf yes || printf no)" "yes"

printf '\n== refusal paths and usage ==\n'

# Non-root without fixtures (only observable as non-root).
if [ "$(id -u)" != 0 ]; then
	reset_calls
	run sh "$BACKUP_TOOL" --out "$work/should-not-exist"
	check_rc "non-root without fixtures: refused" 1
	out_contains "non-root without fixtures: explains root requirement" "must run as root on Android"
	check "non-root without fixtures: no output" "$([ -e "$work/should-not-exist" ] && printf yes || printf no)" "no"
	check_no_host_calls "non-root without fixtures: no host-mutating commands"
else
	ok "non-root without fixtures: skipped (running as root)"
fi

# invalid --out / --slot / --dev-dir.
reset_calls
run sh "$BACKUP_TOOL" --dev-dir "$work/dev-force" --out=
check_rc "empty --out: usage error" 1
out_contains "empty --out: explains" "--out must not be empty"
reset_calls
run sh "$BACKUP_TOOL" --dev-dir "$work/dev-force" --out "$work/x" --slot q
check_rc "bad --slot: usage error" 1
reset_calls
run sh "$BACKUP_TOOL" --dev-dir "$work/no-such-dir" --out "$work/x"
check_rc "missing --dev-dir: usage error" 1
reset_calls
run sh "$BACKUP_TOOL" --dev-dir "$work/dev-force" --out "$work/x" --no-such-option
check_rc "unknown option: usage error" 1
out_contains "unknown option: mentions --help" "see --help"
reset_calls
run sh "$BACKUP_TOOL" --help
check_rc "--help: exit 0" 0
out_contains "--help: prints usage" "Usage: skyward-backup-android"
out_contains "--help: documents refreshing the restore set" "refresh the Android restore set"

finish_test "test-skyward-backup-android"

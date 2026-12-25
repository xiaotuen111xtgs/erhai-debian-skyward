#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for skyward-to-android. Every partition, the metadata state, misc
# and the Android backup set are ordinary files in a temporary --dev-dir;
# host-mutating commands are stubbed and asserted never to run. No real
# partition, /metadata, /var/log or reboot path is touched.
#
# What this covers: slot detection and refusal paths, SHA256SUMS preflight,
# default --force zero padding / --no-force exact-size enforcement, whole-partition writes and
# SHA-256 read-back, Skyward state patching (matching/missing/different ids,
# preservation of new keys and comments, strict failure by default with
# --allow-stale-state override), idempotence, --dry-run, --no-reboot,
# reboot-command override, and --clear-bcb.
#
# What it does NOT cover: UFS/block-device behaviour, the real bootloader,
# AVB footers, or whether the tablet boots. Those are device experiments.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work toandroid

state_rel=metadata/skyward/systems.toml

run_on() { # <dev-dir> [args...]; uses $backup as --from
	dev=$1
	shift
	reset_calls
	run "$SWITCH" --dev-dir "$dev" --from "$backup" --log-file "$work/switch.log" "$@"
}

run_from() { # <from-dir> <dev-dir> [args...]
	rf_from=$1
	dev=$2
	shift 2
	reset_calls
	run "$SWITCH" --dev-dir "$dev" --from "$rf_from" --log-file "$work/switch.log" "$@"
}

make_state() { # <dev-dir> <id> <occupied> <written-boot> <written-init> <saved-boot> <saved-init> [switching] [written-vendor] [saved-vendor] [store-vendor-size]
	mkdir -p "$1/metadata/skyward"
	write_state "$1/$state_rel" "$2" "$3" "$4" "$5" "$6" "$7" "${8:-}" "${9:-}" "${10:-}" "${11:-}"
}

backup_boot=$(sum "$backup/boot.img")
backup_init=$(sum "$backup/init_boot.img")
backup_vendor=$(sum "$backup/vendor_boot.img")
backup_dtbo=$(sum "$backup/dtbo.img")

printf '\n== slot detection ==\n'

# --- slot file only, slot B -------------------------------------------------
dev=$work/dev-slot-b
make_dev "$dev" _b
a_before=$(sum "$dev/boot_a")
run_on "$dev" --no-reboot
check_rc "slot B: restore succeeds" 0
check "slot B: boot_b gets backup boot" "$(sum "$dev/boot_b")" "$backup_boot"
check "slot B: init_boot_b gets backup init_boot" "$(sum "$dev/init_boot_b")" "$backup_init"
check "slot B: vendor_boot_b gets backup vendor_boot" "$(sum "$dev/vendor_boot_b")" "$backup_vendor"
check "slot B: dtbo_b gets backup dtbo" "$(sum "$dev/dtbo_b")" "$backup_dtbo"
check "slot B: boot_a untouched" "$(sum "$dev/boot_a")" "$a_before"
out_contains "slot B: evidence is the slot fixture" "active slot: _b (evidence: slot-file)"
check_no_host_calls "slot B: no host-mutating commands"

# --- no evidence: refuse ---------------------------------------------------
dev=$work/dev-slot-none
make_dev "$dev" _a
rm -f "$dev/slot"
before=$(dev_parts_sha "$dev")
run_on "$dev" --no-reboot
check_rc "no slot evidence: refused" 2
out_contains "no slot evidence: explains why" "cannot determine the active boot slot"
check "no slot evidence: nothing written" "$(dev_parts_sha "$dev")" "$before"
check_no_host_calls "no slot evidence: no host-mutating commands"

# --- two active slots: refuse ----------------------------------------------
dev=$work/dev-slot-both
make_dev "$dev" _a
rm -f "$dev/slot"
write_flags "$dev" 0x0004000000000000 0x0004000000000000
before=$(dev_parts_sha "$dev")
run_on "$dev" --no-reboot
check_rc "two active GPT slots: refused" 2
out_contains "two active GPT slots: explains ambiguity" "both boot_a and boot_b carry the GPT active attribute"
check "two active GPT slots: nothing written" "$(dev_parts_sha "$dev")" "$before"

# --- GPT and slot file disagree: refuse ------------------------------------
dev=$work/dev-slot-conflict
make_dev "$dev" _a
write_flags "$dev" 0x0000000000000000 0x0004000000000000
before=$(dev_parts_sha "$dev")
run_on "$dev" --no-reboot
check_rc "GPT vs slot file conflict: refused" 2
out_contains "GPT vs slot file conflict: explains conflict" "slot evidence conflicts"
check "GPT vs slot file conflict: nothing written" "$(dev_parts_sha "$dev")" "$before"

# --- --slot disagrees with detected evidence: refuse -----------------------
dev=$work/dev-slot-opt-conflict
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
run_on "$dev" --slot _b --no-reboot
check_rc "--slot disagreement: refused" 2
out_contains "--slot disagreement: explains conflict" "slot evidence conflicts"
check "--slot disagreement: nothing written" "$(dev_parts_sha "$dev")" "$before"

# --- --slot fills in when nothing else is readable -------------------------
dev=$work/dev-slot-opt
make_dev "$dev" _b
rm -f "$dev/slot"
run_on "$dev" --slot _b --no-reboot
check_rc "--slot fallback: restore succeeds" 0
check "--slot fallback: writes slot B" "$(sum "$dev/boot_b")" "$backup_boot"
out_contains "--slot fallback: evidence is --slot" "active slot: _b (evidence: --slot)"

# --- androidboot.slot_suffix on the command line ---------------------------
dev=$work/dev-slot-cmdline
make_dev "$dev" _b
rm -f "$dev/slot"
printf 'console=ttynull androidboot.slot_suffix=_b erhai.test=1\n' > "$dev/cmdline"
run_on "$dev" --no-reboot
check_rc "cmdline fallback: restore succeeds" 0
check "cmdline fallback: writes slot B" "$(sum "$dev/boot_b")" "$backup_boot"
out_contains "cmdline fallback: evidence is cmdline" "active slot: _b (evidence: cmdline)"

# --- bootconfig androidboot.slot_suffix (quoted form) ----------------------
dev=$work/dev-slot-bootconfig
make_dev "$dev" _a
rm -f "$dev/slot"
printf 'androidboot.slot_suffix = "_a"\n' > "$dev/bootconfig"
run_on "$dev" --no-reboot
check_rc "bootconfig fallback: restore succeeds" 0
check "bootconfig fallback: writes slot A" "$(sum "$dev/boot_a")" "$backup_boot"
out_contains "bootconfig fallback: evidence is cmdline" "active slot: _a (evidence: cmdline)"

# --- malformed evidence: refuse --------------------------------------------
dev=$work/dev-slot-malformed
make_dev "$dev" _a
printf 'nope\n' > "$dev/slot"
before=$(dev_parts_sha "$dev")
run_on "$dev" --no-reboot
check_rc "malformed slot file: refused" 2
out_contains "malformed slot file: explains" "malformed slot file"
check "malformed slot file: nothing written" "$(dev_parts_sha "$dev")" "$before"

dev=$work/dev-cmdline-malformed
make_dev "$dev" _a
rm -f "$dev/slot"
printf 'androidboot.slot_suffix=zz\n' > "$dev/cmdline"
before=$(dev_parts_sha "$dev")
run_on "$dev" --no-reboot
check_rc "malformed cmdline suffix: refused" 2
out_contains "malformed cmdline suffix: explains" "malformed androidboot.slot_suffix"
check "malformed cmdline suffix: nothing written" "$(dev_parts_sha "$dev")" "$before"

# --- an active-but-unbootable other slot is not ambiguity ------------------
dev=$work/dev-slot-unbootable
make_dev "$dev" _a
rm -f "$dev/slot"
write_flags "$dev" 0x0004000000000000 0x0084000000000000
run_on "$dev" --no-reboot
check_rc "unbootable other slot: restore succeeds" 0
check "unbootable other slot: writes slot A" "$(sum "$dev/boot_a")" "$backup_boot"
out_contains "unbootable other slot: reports state" "active+unbootable"

printf '\n== dry-run ==\n'

dev=$work/dev-dry
make_dev "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
make_state "$dev" debian _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed "$(sum "$dev/vendor_boot_a")" "$backup_vendor" "$VENDOR_SIZE"
chmod 600 "$dev/$state_rel"
before=$(dev_parts_sha "$dev")
state_before=$(sum "$dev/$state_rel")
misc_before=$(sum "$dev/misc" 2>/dev/null || true)
run_on "$dev" --dry-run
check_rc "dry-run: succeeds" 0
check_no_host_calls "dry-run: no host-mutating commands"
out_contains "dry-run: plans the boot write" "plan: boot_a <- boot.img"
out_contains "dry-run: plans the state patch" "plan: clear Skyward state"
out_contains "dry-run: says nothing was written" "dry-run: no partitions, BCB, or Skyward state were written; no reboot"
check "dry-run: partitions unchanged" "$(dev_parts_sha "$dev")" "$before"
check "dry-run: state unchanged" "$(sum "$dev/$state_rel")" "$state_before"
check "dry-run: no leftover temp state" "$(ls "$dev/metadata/skyward" | tr '\n' ' ')" "systems.toml "

printf '\n== write, read-back and state patch ==\n'

dev=$work/dev-main
make_dev "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
make_state "$dev" debian _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed "$(sum "$dev/vendor_boot_a")" "$backup_vendor" "$VENDOR_SIZE"
chmod 600 "$dev/$state_rel"
old_written_boot=$(sum "$dev/boot_a")
old_written_vendor=$(sum "$dev/vendor_boot_a")
rm -f "$work/switch.log"
b_before=$(
	for n in boot init_boot vendor_boot dtbo; do sum "$dev/${n}_b"; done | sha256sum | cut -d' ' -f1
)
run_on "$dev" --no-reboot
check_rc "restore: succeeds" 0
check_no_host_calls "restore: no host-mutating commands"
check "restore: boot_a equals backup boot.img" "$(sum "$dev/boot_a")" "$backup_boot"
check "restore: init_boot_a equals backup init_boot.img" "$(sum "$dev/init_boot_a")" "$backup_init"
check "restore: vendor_boot_a equals backup vendor_boot.img" "$(sum "$dev/vendor_boot_a")" "$backup_vendor"
check "restore: dtbo_a equals backup dtbo.img" "$(sum "$dev/dtbo_a")" "$backup_dtbo"
b_after=$(
	for n in boot init_boot vendor_boot dtbo; do sum "$dev/${n}_b"; done | sha256sum | cut -d' ' -f1
)
check "restore: slot B untouched" "$b_after" "$b_before"
check "restore: read-back verified before success" "$(grep -c 'verified boot_a read-back' "$work/out" 2>/dev/null)" "1"
check "restore: boot_a read-back matches backup digest" "$(grep -o 'verified boot_a read-back: sha256 [0-9a-f]*' "$work/out" | sed 's/.*sha256 //')" "$backup_boot"
check "restore: vendor_boot read-back verified" "$(grep -c 'verified vendor_boot_a read-back' "$work/out")" "1"
check "restore: dtbo read-back verified" "$(grep -c 'verified dtbo_a read-back' "$work/out")" "1"
out_contains "restore: reports completion" "Android restore complete for slot _a"
out_contains "restore: state cleared message" "cleared Skyward state in"
check "restore: state file mode preserved" "$(stat -c %a "$dev/$state_rel")" "600"
file_not_contains "restore: occupied removed" "$dev/$state_rel" "occupied ="
file_not_contains "restore: [written] removed" "$dev/$state_rel" "[written]"
file_not_contains "restore: [switching] removed" "$dev/$state_rel" "[switching]"
file_not_contains "restore: old written boot hash removed" "$dev/$state_rel" "$old_written_boot"
file_not_contains "restore: old written vendor_boot hash removed" "$dev/$state_rel" "vendor_boot = \"$old_written_vendor\""
file_contains "restore: [system] id preserved" "$dev/$state_rel" 'id = "debian"'
file_contains "restore: new vendor_boot key preserved" "$dev/$state_rel" 'vendor_boot_image = "keep-this-new-key"'
file_contains "restore: [system] vendor_boot hash preserved" "$dev/$state_rel" 'vendor_boot = "1111111111111111111111111111111111111111111111111111111111111111"'
file_contains "restore: [saved] preserved" "$dev/$state_rel" '[saved]'
file_contains "restore: saved boot hash preserved" "$dev/$state_rel" "boot = \"$backup_boot\""
file_contains "restore: saved vendor_boot hash preserved" "$dev/$state_rel" "vendor_boot = \"$backup_vendor\""
file_contains "restore: [store] preserved" "$dev/$state_rel" '[store]'
file_contains "restore: store vendor_boot size preserved" "$dev/$state_rel" "vendor_boot = $VENDOR_SIZE"
file_contains "restore: [store.area] preserved" "$dev/$state_rel" '[store.area]'
file_contains "restore: [system.root] preserved" "$dev/$state_rel" '[system.root]'
file_contains "restore: [system.set] preserved" "$dev/$state_rel" '[system.set]'
file_contains "restore: comment preserved" "$dev/$state_rel" '# fixture Skyward state: this comment must survive a text edit'
check "restore: no temp state left behind" "$(ls "$dev/metadata/skyward" | tr '\n' ' ')" "systems.toml "
file_contains "restore: log records the slot" "$work/switch.log" "active slot: _a"
file_contains "restore: log records the state patch" "$work/switch.log" "cleared Skyward state in"

# --- idempotence: a second run skips writes and reports the state clear ----
parts_after=$(dev_parts_sha "$dev")
state_after=$(sum "$dev/$state_rel")
run_on "$dev" --no-reboot
check_rc "idempotence: second run succeeds" 0
check_no_host_calls "idempotence: no host-mutating commands"
out_contains "idempotence: reports boot already matches" "boot_a already matches boot.img"
out_contains "idempotence: skips the write" "skipping write"
out_contains "idempotence: reports state already clear" "Skyward state (system 'debian') is already clear"
check "idempotence: partitions unchanged" "$(dev_parts_sha "$dev")" "$parts_after"
check "idempotence: state unchanged" "$(sum "$dev/$state_rel")" "$state_after"
check "idempotence: log has both runs" "$(grep -c '=== skyward-to-android start' "$work/switch.log")" "2"

printf '\n== reboot handling (host-safe) ==\n'

# dev-dir without an override never reboots.
run_on "$dev"
check_rc "dev-dir reboot: succeeds" 0
out_contains "dev-dir reboot: suppressed" "dev-dir: reboot suppressed (host safety)"
check_no_host_calls "dev-dir reboot: no host-mutating commands"

# SKYWARD_REBOOT_CMD override is how tests observe the reboot request.
export SKYWARD_REBOOT_CMD="printf rebooted > '$work/rebooted'"
run_on "$dev"
check_rc "reboot override: succeeds" 0
check "reboot override: command ran" "$(cat "$work/rebooted" 2>/dev/null)" "rebooted"
out_contains "reboot override: logs the command" "rebooting via SKYWARD_REBOOT_CMD"
check_no_host_calls "reboot override: no host-mutating commands"
unset SKYWARD_REBOOT_CMD

export SKYWARD_REBOOT_CMD='exit 7'
run_on "$dev"
check_rc "reboot override failure: exit 5" 5
out_contains "reboot override failure: explains images are safe" "images are restored and verified, but the reboot command failed"
check_no_host_calls "reboot override failure: no host-mutating commands"
unset SKYWARD_REBOOT_CMD

printf '\n== SHA256SUMS preflight ==\n'

# Corrupted manifest entry.
bad=$work/backup-badsums
cp -R "$backup" "$bad"
grep -v '  boot.img$' "$bad/SHA256SUMS" > "$bad/SHA256SUMS.tmp"
printf '%064d  boot.img\n' 0 >> "$bad/SHA256SUMS.tmp"
mv "$bad/SHA256SUMS.tmp" "$bad/SHA256SUMS"
dev=$work/dev-sha-badsums
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
run_from "$bad" "$dev" --no-reboot
check_rc "SHA manifest mismatch: refused" 3
out_contains "SHA manifest mismatch: explains" "SHA-256 mismatch for boot.img"
check "SHA manifest mismatch: nothing written" "$(dev_parts_sha "$dev")" "$before"

# Missing manifest entry.
bad=$work/backup-nosumline
cp -R "$backup" "$bad"
grep -v '  boot.img$' "$bad/SHA256SUMS" > "$bad/SHA256SUMS.tmp"
mv "$bad/SHA256SUMS.tmp" "$bad/SHA256SUMS"
dev=$work/dev-sha-nosumline
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
run_from "$bad" "$dev" --no-reboot
check_rc "SHA manifest missing entry: refused" 3
out_contains "SHA manifest missing entry: explains" "SHA256SUMS has no entry for boot.img"
check "SHA manifest missing entry: nothing written" "$(dev_parts_sha "$dev")" "$before"

# Corrupted image with an unchanged manifest.
bad=$work/backup-badimage
cp -R "$backup" "$bad"
printf 'X' | dd of="$bad/boot.img" bs=1 seek=100 conv=notrunc 2>/dev/null
dev=$work/dev-sha-badimage
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
run_from "$bad" "$dev" --no-reboot
check_rc "corrupted image: refused" 3
out_contains "corrupted image: explains SHA mismatch" "SHA-256 mismatch for boot.img"
check "corrupted image: nothing written" "$(dev_parts_sha "$dev")" "$before"

# No manifest at all: allowed with a warning (the images themselves are the
# only reference), as documented.
nom=$work/backup-nomanifest
cp -R "$backup" "$nom"
rm -f "$nom/SHA256SUMS"
dev=$work/dev-nomanifest
make_dev "$dev" _a
run_from "$nom" "$dev" --no-reboot
check_rc "missing SHA256SUMS: allowed" 0
out_contains "missing SHA256SUMS: warns" "no SHA256SUMS in"
check "missing SHA256SUMS: still writes and verifies" "$(sum "$dev/boot_a")" "$backup_boot"

# Missing image directory.
dev=$work/dev-nodir
make_dev "$dev" _a
run_from "$work/no-such-images" "$dev" --no-reboot
check_rc "missing image directory: refused" 3
out_contains "missing image directory: explains" "Android image directory not found"

printf '\n== size handling and --force zero padding ==\n'

small=$work/backup-small
cp -R "$backup" "$small"
truncate -s "$((BOOT_SIZE / 2))" "$small/boot.img"
(
	cd "$small" || exit 1
	sha256sum boot.img init_boot.img vendor_boot.img dtbo.img > SHA256SUMS
)
padded_expected=$(
	{ cat "$small/boot.img"; head -c "$((BOOT_SIZE / 2))" /dev/zero; } | sha256sum | cut -d' ' -f1
)

# --no-force restores the old exact-size requirement.
dev=$work/dev-small
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
run_from "$small" "$dev" --no-force --no-reboot
check_rc "short image with --no-force: refused" 3
out_contains "short image with --no-force: explains size mismatch" "size mismatch: boot.img is"
out_contains "short image with --no-force: mentions --no-force" "--no-force is active"
out_contains "short image with --no-force: mentions --force" "use --force to zero-pad"
check "short image with --no-force: nothing written" "$(dev_parts_sha "$dev")" "$before"

# Zero-padding is the default now (no --force needed).
dev=$work/dev-default
make_dev "$dev" _a
run_from "$small" "$dev" --dry-run
check_rc "short image default dry-run: succeeds" 0
out_contains "short image default dry-run: plans zero padding" "zero-padded to $BOOT_SIZE bytes"
check "short image default dry-run: nothing written" "$(dev_parts_sha "$dev")" "$before"
run_from "$small" "$dev" --no-reboot
check_rc "short image default: succeeds" 0
out_contains "short image default: reports zero padding" "zero-padding"
out_contains "short image default: reports zero-padded read-back" "verified boot_a read-back: sha256 $padded_expected matches boot.img (zero-padded)"
check "short image default: boot_a is image + zeros" "$(sum "$dev/boot_a")" "$padded_expected"
check "short image default: padding bytes are zero" "$(nonzero_bytes "$dev/boot_a" "$((BOOT_SIZE / 2))" "$((BOOT_SIZE / 2))")" "0"
check "short image default: init_boot exact write" "$(sum "$dev/init_boot_a")" "$backup_init"
check "short image default: vendor_boot exact write" "$(sum "$dev/vendor_boot_a")" "$backup_vendor"
check "short image default: dtbo exact write" "$(sum "$dev/dtbo_a")" "$backup_dtbo"

# Explicit --force is still accepted and idempotent.
run_from "$small" "$dev" --force --no-reboot
check_rc "padded second run (--force): succeeds" 0
out_contains "padded second run (--force): skips the write" "boot_a already matches boot.img"
out_contains "padded second run (--force): mentions padding in plan" "zero-padded to the partition"
check "padded second run (--force): digest unchanged" "$(sum "$dev/boot_a")" "$padded_expected"

# --no-force accepts exact-size images.
dev=$work/dev-exact
make_dev "$dev" _a
run_from "$backup" "$dev" --no-force --no-reboot
check_rc "exact image with --no-force: succeeds" 0
check "exact image with --no-force: boot_a exact" "$(sum "$dev/boot_a")" "$backup_boot"

# An image larger than its partition is refused even with --force.
big=$work/backup-big
cp -R "$backup" "$big"
truncate -s "$((INIT_SIZE * 2))" "$big/init_boot.img"
(
	cd "$big" || exit 1
	sha256sum boot.img init_boot.img vendor_boot.img dtbo.img > SHA256SUMS
)
dev=$work/dev-big
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
run_from "$big" "$dev" --force --no-reboot
check_rc "oversized image: refused even with --force" 3
out_contains "oversized image: explains" "larger than partition init_boot_a"
check "oversized image: nothing written" "$(dev_parts_sha "$dev")" "$before"

# dtbo.img is optional; when absent the dtbo partition is left alone.
nodtbo=$work/backup-nodtbo
cp -R "$backup" "$nodtbo"
rm -f "$nodtbo/dtbo.img"
(
	cd "$nodtbo" || exit 1
	sha256sum boot.img init_boot.img vendor_boot.img > SHA256SUMS
)
dev=$work/dev-nodtbo
make_dev "$dev" _a
dtbo_before=$(sum "$dev/dtbo_a")
run_from "$nodtbo" "$dev" --no-reboot
check_rc "dtbo absent: restore succeeds" 0
out_contains "dtbo absent: says it is optional" "dtbo.img is not in"
out_contains "dtbo absent: says partition untouched" "dtbo partition will be left untouched"
check "dtbo absent: dtbo_a untouched" "$(sum "$dev/dtbo_a")" "$dtbo_before"
check "dtbo absent: boot_a still restored" "$(sum "$dev/boot_a")" "$backup_boot"
out_not_contains "dtbo absent: no dtbo read-back" "verified dtbo_a read-back"

printf '\n== Skyward state handling ==\n'

# A state belonging to another system is left untouched, restore still works.
dev=$work/dev-state-other
make_dev "$dev" _a
make_state "$dev" ubuntu _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed "$(sum "$dev/vendor_boot_a")"
state_before=$(sum "$dev/$state_rel")
run_on "$dev" --no-reboot
check_rc "other-id state: restore still succeeds" 0
out_contains "other-id state: warns about the id" "belongs to system 'ubuntu', not 'debian'"
out_contains "other-id state: notes state not updated" "Skyward state was not updated"
check "other-id state: state untouched" "$(sum "$dev/$state_rel")" "$state_before"
file_contains "other-id state: occupied still present" "$dev/$state_rel" 'occupied = "_a"'
file_contains "other-id state: [written] still present" "$dev/$state_rel" '[written]'
file_contains "other-id state: [switching] still present" "$dev/$state_rel" '[switching]'
check "other-id state: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"

# --system-id overrides the expected id and patches it.
dev=$work/dev-state-override
make_dev "$dev" _a
make_state "$dev" ubuntu _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed "$(sum "$dev/vendor_boot_a")"
run_on "$dev" --system-id ubuntu --no-reboot
check_rc "--system-id override: succeeds" 0
out_contains "--system-id override: clears the state" "cleared Skyward state in"
file_not_contains "--system-id override: occupied cleared" "$dev/$state_rel" "occupied ="
file_contains "--system-id override: id preserved" "$dev/$state_rel" 'id = "ubuntu"'
file_contains "--system-id override: new key preserved" "$dev/$state_rel" 'vendor_boot_image = "keep-this-new-key"'

# A state without [system].id is not patched.
dev=$work/dev-state-noid
make_dev "$dev" _a
make_state "$dev" "" _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed
state_before=$(sum "$dev/$state_rel")
run_on "$dev" --no-reboot
check_rc "no-id state: restore succeeds" 0
out_contains "no-id state: warns" "has no [system].id"
check "no-id state: state untouched" "$(sum "$dev/$state_rel")" "$state_before"
check "no-id state: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"

# An already-clear state is reported and byte-identical afterwards.
dev=$work/dev-state-clear
make_dev "$dev" _a
make_state "$dev" debian "" "" "" "$backup_boot" "$backup_init" ""
state_before=$(sum "$dev/$state_rel")
run_on "$dev" --no-reboot
check_rc "already-clear state: succeeds" 0
out_contains "already-clear state: reported" "Skyward state (system 'debian') is already clear"
check "already-clear state: unchanged" "$(sum "$dev/$state_rel")" "$state_before"
check "already-clear state: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"

# --no-state never even reads or patches the state.
dev=$work/dev-state-nostate
make_dev "$dev" _a
make_state "$dev" debian _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed "$(sum "$dev/vendor_boot_a")"
state_before=$(sum "$dev/$state_rel")
run_on "$dev" --no-state --no-reboot
check_rc "--no-state: succeeds" 0
out_contains "--no-state: reports skip" "Skyward state patch skipped (--no-state)"
check "--no-state: state untouched" "$(sum "$dev/$state_rel")" "$state_before"
check "--no-state: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"

# No metadata at all: write and reboot path still succeeds.
dev=$work/dev-state-absent
make_dev "$dev" _a
run_on "$dev" --no-reboot
check_rc "absent metadata: succeeds" 0
out_contains "absent metadata: says nothing to patch" "no Skyward state at"
check "absent metadata: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"

# State occupied slot disagrees with the detected active slot: warn and clear.
dev=$work/dev-state-occ-mismatch
make_dev "$dev" _a
make_state "$dev" debian _b "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed "$(sum "$dev/vendor_boot_a")"
run_on "$dev" --no-reboot
check_rc "occupied-slot mismatch: succeeds" 0
out_contains "occupied-slot mismatch: warns" "occupies slot _b, but the active slot is _a; clearing it anyway"
file_not_contains "occupied-slot mismatch: cleared" "$dev/$state_rel" "occupied ="

# Skyward's saved Android hashes differing from the backup set are reported.
dev=$work/dev-state-saved-mismatch
make_dev "$dev" _a
bad_saved=ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff
make_state "$dev" debian _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$bad_saved" "$bad_saved" installed "$(sum "$dev/vendor_boot_a")"
run_on "$dev" --no-reboot
check_rc "saved-hash mismatch: succeeds" 0
out_contains "saved-hash mismatch: warns" "differs from the backup image being restored"
out_contains "saved-hash mismatch: still clears state" "cleared Skyward state in"

# Only [switching] (no occupied/written): still cleared.
dev=$work/dev-state-switching
make_dev "$dev" _a
make_state "$dev" debian "" "" "" "$backup_boot" "$backup_init" installed
run_on "$dev" --no-reboot
check_rc "switching-only state: succeeds" 0
out_contains "switching-only state: plan notes switching" "switching=yes"
file_not_contains "switching-only state: [switching] removed" "$dev/$state_rel" "[switching]"
file_contains "switching-only state: [saved] preserved" "$dev/$state_rel" '[saved]'

# A state patch failure stops before rebooting (exit 6, 1.1.2): the images are
# restored and verified, but recovery would otherwise keep showing the other
# system. --allow-stale-state restores the old boot-anyway behaviour.
if [ "$(id -u)" != 0 ]; then
	dev=$work/dev-state-readonly
	make_dev "$dev" _a
	make_state "$dev" debian _a "$(sum "$dev/boot_a")" "$(sum "$dev/init_boot_a")" "$backup_boot" "$backup_init" installed "$(sum "$dev/vendor_boot_a")"
	chmod 600 "$dev/$state_rel"
	state_before=$(sum "$dev/$state_rel")
	chmod 555 "$dev/metadata/skyward"
	run_on "$dev" --no-reboot
	check_rc "state patch failure: stops before reboot" 6
	out_contains "state patch failure: warns" "could not replace Skyward state"
	out_contains "state patch failure: says state was not cleared" "the Android boot set is restored and verified"
	out_contains "state patch failure: does not reboot" "not rebooting"
	check_no_host_calls "state patch failure: no reboot attempted"
	check "state patch failure: state untouched" "$(sum "$dev/$state_rel")" "$state_before"
	check "state patch failure: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"
	check "state patch failure: no temp file left" "$(ls "$dev/metadata/skyward" | tr '\n' ' ')" "systems.toml "
	# The opt-in escape hatch boots anyway and still warns.
	run_on "$dev" --allow-stale-state --no-reboot
	check_rc "--allow-stale-state: succeeds" 0
	out_contains "--allow-stale-state: warns" "could not replace Skyward state"
	out_contains "--allow-stale-state: notes state not updated" "Skyward state was not updated"
	check "state patch failure with --allow-stale-state: state untouched" "$(sum "$dev/$state_rel")" "$state_before"
	chmod 755 "$dev/metadata/skyward"
else
	ok "state patch failure: skipped (running as root, cannot make directory unwritable)"
fi

printf '\n== stale BCB handling and --clear-bcb ==\n'

# A pending BCB is reported but not touched unless --clear-bcb is given.
dev=$work/dev-bcb-stale
make_dev "$dev" _a
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-recovery 'recovery
--wipe_data
'
misc_before=$(sum "$dev/misc")
run_on "$dev" --no-reboot
check_rc "stale BCB: restore succeeds" 0
out_contains "stale BCB: warns about pending command" "misc holds a pending bootloader command 'boot-recovery'"
out_contains "stale BCB: suggests --clear-bcb" "--clear-bcb"
check "stale BCB: misc untouched without the flag" "$(sum "$dev/misc")" "$misc_before"

# --clear-bcb zeroes the 2048-byte BCB and preserves everything after it.
dev=$work/dev-bcb-clear
make_dev "$dev" _a
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-recovery 'recovery
--wipe_data
'
tail_before=$(slice_sha "$dev/misc" 2048 2048)
run_on "$dev" --clear-bcb --no-reboot
check_rc "--clear-bcb: restore succeeds" 0
out_contains "--clear-bcb: reports clear and verify" "bootloader control block in"
out_contains "--clear-bcb: verification message" "cleared and verified"
check "--clear-bcb: first 2048 bytes all zero" "$(nonzero_bytes "$dev/misc" 0 2048)" "0"
check "--clear-bcb: bytes after 2048 preserved" "$(slice_sha "$dev/misc" 2048 2048)" "$tail_before"
check "--clear-bcb: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"

# --clear-bcb with no misc fixture is a preflight refusal (nothing written).
dev=$work/dev-bcb-nomisc
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
run_on "$dev" --clear-bcb --no-reboot
check_rc "--clear-bcb missing misc: refused" 3
out_contains "--clear-bcb missing misc: explains" "partition misc not found"
check "--clear-bcb missing misc: nothing written" "$(dev_parts_sha "$dev")" "$before"

# --dry-run --clear-bcb plans the clear but writes nothing.
dev=$work/dev-bcb-dry
make_dev "$dev" _a
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-recovery 'recovery
--wipe_data
'
misc_before=$(sum "$dev/misc")
run_on "$dev" --clear-bcb --dry-run
check_rc "--clear-bcb dry-run: succeeds" 0
out_contains "--clear-bcb dry-run: plans the clear" "would clear the bootloader control block"
check "--clear-bcb dry-run: misc unchanged" "$(sum "$dev/misc")" "$misc_before"
check_no_host_calls "--clear-bcb dry-run: no host-mutating commands"

printf '\n== defaults, logging and usage ==\n'

# Script-adjacent android-backup/ is the host fallback when --from is omitted.
if [ ! -e /usr/share/erhai-dualboot/android ]; then
	inst=$work/installed
	mkdir -p "$inst"
	cp "$SWITCH" "$SCRIPTS_DIR/skyward-switch-common.sh" "$inst/"
	cp -R "$backup" "$inst/android-backup"
	dev=$work/dev-installed
	make_dev "$dev" _a
	reset_calls
	run "$inst/skyward-to-android" --dev-dir "$dev" --no-reboot --log-file "$work/installed.log"
	check_rc "installed fallback: succeeds" 0
	out_contains "installed fallback: finds script-adjacent android-backup" "android-backup"
	out_contains "installed fallback: uses the fallback directory" "using Android image directory:"
	check "installed fallback: partitions restored" "$(sum "$dev/boot_a")" "$backup_boot"
	check_no_host_calls "installed fallback: no host-mutating commands"
else
	ok "installed fallback: skipped (/usr/share/erhai-dualboot/android exists on this host)"
fi

# --- custom Android overlay: only boot.img, other images from bundled set ----
printf '\n== custom Android image folder ==\n'
custom=$work/android-custom
mkdir -p "$custom"
make_part "$custom/boot.img" "$BOOT_SIZE" "CUSTOM-KERNEL" || exit 1
write_boot_header "$custom/boot.img" "androidboot.hardware=erhai erhai.test=custom-kernel"
custom_boot=$(sum "$custom/boot.img")
dev=$work/dev-custom
make_dev "$dev" _a
reset_calls
run env SKYWARD_CUSTOM_ANDROID_DIR="$custom" SKYWARD_ANDROID_BASE_DIR="$backup" "$SWITCH" --dev-dir "$dev" --no-reboot --log-file "$work/custom.log"
check_rc "custom overlay: succeeds" 0
out_contains "custom overlay: reports the custom set" "custom Android set"
out_contains "custom overlay: names the folder" "$custom"
check "custom overlay: boot_a gets custom boot.img" "$(sum "$dev/boot_a")" "$custom_boot"
check "custom overlay: init_boot_a falls back to bundled init_boot" "$(sum "$dev/init_boot_a")" "$backup_init"
check "custom overlay: vendor_boot_a falls back to bundled vendor_boot" "$(sum "$dev/vendor_boot_a")" "$backup_vendor"
check "custom overlay: dtbo_a falls back to bundled dtbo" "$(sum "$dev/dtbo_a")" "$backup_dtbo"
check_no_host_calls "custom overlay: no host-mutating commands"

# custom SHA256SUMS mismatch is refused.
badcustom=$work/android-custom-bad
mkdir -p "$badcustom"
cp "$custom/boot.img" "$badcustom/boot.img"
( cd "$badcustom" && sha256sum boot.img | sed 's/^[0-9a-f]*/0000000000000000000000000000000000000000000000000000000000000000/' > SHA256SUMS )
dev=$work/dev-custom-bad
make_dev "$dev" _a
before=$(dev_parts_sha "$dev")
reset_calls
run env SKYWARD_CUSTOM_ANDROID_DIR="$badcustom" SKYWARD_ANDROID_BASE_DIR="$backup" "$SWITCH" --dev-dir "$dev" --no-reboot --log-file "$work/custom-bad.log"
check_rc "custom overlay: bad SHA256SUMS refused" 3
check "custom overlay: bad SHA256SUMS writes nothing" "$(dev_parts_sha "$dev")" "$before"

# explicit --from wins over the custom folder.
dev=$work/dev-custom-from
make_dev "$dev" _a
reset_calls
run env SKYWARD_CUSTOM_ANDROID_DIR="$custom" SKYWARD_ANDROID_BASE_DIR="$backup" "$SWITCH" --dev-dir "$dev" --from "$backup" --no-reboot --log-file "$work/custom-from.log"
check_rc "custom overlay: explicit --from wins" 0
check "custom overlay: --from restores bundled boot" "$(sum "$dev/boot_a")" "$backup_boot"

# SKYWARD_SWITCH_LOG is honoured when --log-file is not given.
dev=$work/dev-envlog
make_dev "$dev" _a
export SKYWARD_SWITCH_LOG="$work/env-switch.log"
reset_calls
run "$SWITCH" --dev-dir "$dev" --from "$backup" --no-reboot
unset SKYWARD_SWITCH_LOG
check_rc "env log file: succeeds" 0
check "env log file: created" "$([ -s "$work/env-switch.log" ] && printf yes || printf no)" "yes"
file_contains "env log file: records the slot" "$work/env-switch.log" "active slot: _a"

# Usage errors.
reset_calls
run "$SWITCH" --definitely-not-an-option
check_rc "usage: unknown option -> 1" 1
out_contains "usage: mentions --help" "see --help"
reset_calls
run "$SWITCH" --slot q
check_rc "usage: bad --slot -> 1" 1
out_contains "usage: explains bad slot" "invalid --slot"
reset_calls
run "$SWITCH" --dev-dir "$work/does-not-exist" --from "$backup"
check_rc "usage: missing --dev-dir -> 1" 1
reset_calls
run "$SWITCH" --help
check_rc "usage: --help -> 0" 0
out_contains "usage: --help prints usage" "Usage: skyward-to-android"

finish_test "test-skyward-to-android"

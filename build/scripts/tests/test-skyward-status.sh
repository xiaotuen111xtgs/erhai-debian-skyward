#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for skyward-status. All partitions, metadata and misc are plain
# files under --dev-dir; host-mutating commands are stubbed and asserted
# never to run. The read-only promise is checked by hashing the entire
# fixture tree before and after every report.
#
# Covers: slot evidence (GPT, cmdline, slot file, --slot, conflicts), image
# markers (android-boot, vendor-boot, dtbo, mainline hint), whole-partition
# SHA-256, MATCH/DIFFERS against the Android backup set, Skyward state
# display (including vendor_boot keys) and consistency verdicts, stale state
# detection, backup manifest mismatch, missing/incomplete backup sets, misc
# BCB display, unavailable state, missing partitions, and read-only
# behaviour.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work status

state_rel=metadata/skyward/systems.toml
backup_boot=$(sum "$backup/boot.img")
backup_init=$(sum "$backup/init_boot.img")
backup_vendor=$(sum "$backup/vendor_boot.img")
backup_dtbo=$(sum "$backup/dtbo.img")
zero_hash=$(printf '%064d' 0)
one_hash=$(printf '%064d' 1)
bad_saved=ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff

run_status() { # <dev-dir> [args...]
	dev=$1
	shift
	reset_calls
	run "$STATUS" --dev-dir "$dev" --store "$backup" "$@"
}

# Copy the fixture backup set into the active slot of a dev dir.
install_android() { # <dev-dir> [slot]
	ia_dev=$1
	ia_slot=${2:-_a}
	mkdir -p "$ia_dev"
	for ia_n in boot init_boot vendor_boot dtbo; do
		cp "$backup/$ia_n.img" "$ia_dev/${ia_n}${ia_slot}" || return 1
	done
}

# A Debian-in-the-slot fixture: mainline cmdline in boot, Skyward-style
# init_boot, VNDRBOOT vendor_boot, a dtbo, and GPT flags for slot A.
make_debian_dev() { # <dev-dir>
	md_dev=$1
	mkdir -p "$md_dev" || return 1
	make_part "$md_dev/boot_a" "$BOOT_SIZE" "DEBIAN-boot" || return 1
	write_boot_header "$md_dev/boot_a" 'rdinit=/init erhai.boot=mainline erhai.root=PARTLABEL=linux_rootfs'
	make_part "$md_dev/init_boot_a" "$INIT_SIZE" "DEBIAN-init" || return 1
	write_init_boot_header "$md_dev/init_boot_a" 'androidboot.hardware=erhai erhai.boot=mainline'
	make_part "$md_dev/vendor_boot_a" "$VENDOR_SIZE" "DEBIAN-vendor" || return 1
	write_vendor_boot_header "$md_dev/vendor_boot_a" 'androidboot.hardware=erhai erhai.test=debian'
	make_part "$md_dev/dtbo_a" "$DTBO_SIZE" "DEBIAN-dtbo" || return 1
	write_dtbo_magic "$md_dev/dtbo_a"
	write_flags "$md_dev" 0x0004000000000000 0x0000000000000000
}

printf '\n== Debian in the slot: markers, state and consistency ==\n'

dev=$work/dev-debian
make_debian_dev "$dev"
dens=$(sum "$dev/boot_a")
dins=$(sum "$dev/init_boot_a")
dven=$(sum "$dev/vendor_boot_a")
ddtbo=$(sum "$dev/dtbo_a")
mkdir -p "$dev/metadata/skyward"
write_state "$dev/$state_rel" debian _a "$dens" "$dins" "$backup_boot" "$backup_init" "" "$dven" "$backup_vendor" "$VENDOR_SIZE"
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-recovery 'recovery
--switch_system=installed
'
before=$(tree_sha "$dev")
store_before=$(tree_sha "$backup")
run_status "$dev"
check_rc "debian: status succeeds" 0
check_no_host_calls "debian: no host-mutating commands"
check "debian: read-only (dev tree unchanged)" "$(tree_sha "$dev")" "$before"
check "debian: read-only (backup store unchanged)" "$(tree_sha "$backup")" "$store_before"
out_contains "debian: title says read-only" "Skyward dual-boot status (read-only)"
out_contains "debian: reports GPT evidence" "gpt: boot_a=0x0004000000000000 (active); boot_b=0x0000000000000000 (inactive)"
out_contains "debian: active slot from GPT" "active slot: _a (evidence: GPT)"
out_contains "debian: boot hash and marker" "boot_a: sha256=$dens size=$BOOT_SIZE marker=android-boot header_version=4"
out_contains "debian: boot cmdline and mainline hint" 'cmdline="rdinit=/init erhai.boot=mainline erhai.root=PARTLABEL=linux_rootfs" linux_hint=yes'
out_contains "debian: boot differs from backup" "boot_a: sha256=$dens size=$BOOT_SIZE marker=android-boot header_version=4 cmdline=\"rdinit=/init erhai.boot=mainline erhai.root=PARTLABEL=linux_rootfs\" linux_hint=yes backup=DIFFERS(boot.img)"
out_contains "debian: init_boot differs from backup" "init_boot_a: sha256=$dins size=$INIT_SIZE marker=android-boot"
out_contains "debian: vendor_boot marker" "vendor_boot_a: sha256=$dven size=$VENDOR_SIZE marker=vendor-boot header_version=4"
out_contains "debian: vendor_boot differs from backup" "backup=DIFFERS(vendor_boot.img)"
out_contains "debian: dtbo marker and mismatch" "dtbo_a: sha256=$ddtbo size=$DTBO_SIZE marker=dtbo backup=DIFFERS(dtbo.img)"
out_contains "debian: overall set differs" "android-boot-set: DIFFERS (boot=0 init_boot=0 vendor_boot=0 dtbo=0)"
out_contains "debian: backup set path" "Android backup set: $backup"
out_contains "debian: manifest ok" "SHA256SUMS: ok"
out_contains "debian: backup image digest" "boot.img: size=$BOOT_SIZE sha256=$backup_boot sums=ok"
out_contains "debian: state path" "Skyward state: $dev/$state_rel"
out_contains "debian: occupied shown" "occupied: _a"
out_contains "debian: system table shown" "[system] id=debian name=Debian 13 version=13"
out_contains "debian: new vendor_boot key shown" "vendor_boot_image=keep-this-new-key"
out_contains "debian: saved table shown" "[saved] entry=1 boot=$backup_boot init_boot=$backup_init vendor_boot=$backup_vendor"
out_contains "debian: written table shown" "[written] boot=$dens init_boot=$dins vendor_boot=$dven"
out_contains "debian: switching absent" "[switching] absent"
out_contains "debian: store sizes shown" "[store] boot=$BOOT_SIZE init_boot=$INIT_SIZE vendor_boot=$VENDOR_SIZE"
out_contains "debian: written matches partitions" "written: matches active-slot partitions (3 hashes)"
out_contains "debian: saved matches backup" "saved-vs-backup: matches Android backup set (3 hashes)"
out_contains "debian: state says other system occupies slot" "state-vs-slot: state says the other system occupies slot _a"
out_contains "debian: consistent with Debian in slot" "state-vs-partitions: consistent — slot _a does not hold the Android backup set"
out_contains "debian: reads misc BCB" "misc BCB: command='boot-recovery' recovery='recovery|--switch_system=installed'"
out_contains "debian: reports no writes" "status complete (read-only; nothing was written)"

printf '\n== Android in the slot with stale Skyward state ==\n'

dev=$work/dev-stale
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
mkdir -p "$dev/metadata/skyward"
write_state "$dev/$state_rel" debian _a "$zero_hash" "$one_hash" "$backup_boot" "$backup_init" "" "$zero_hash" "$backup_vendor" "$VENDOR_SIZE"
before=$(tree_sha "$dev")
run_status "$dev"
check_rc "stale: status succeeds" 0
check_no_host_calls "stale: no host-mutating commands"
check "stale: read-only (dev tree unchanged)" "$(tree_sha "$dev")" "$before"
out_contains "stale: Android boot matches backup" "boot_a: sha256=$backup_boot size=$BOOT_SIZE marker=android-boot header_version=4 cmdline=\"androidboot.hardware=erhai androidboot.slot_suffix=_a erhai.test=fixture\" backup=MATCH(boot.img)"
out_contains "stale: Android init_boot matches backup" "init_boot_a: sha256=$backup_init size=$INIT_SIZE marker=android-boot"
out_contains "stale: vendor_boot marker and match" "vendor_boot_a: sha256=$backup_vendor size=$VENDOR_SIZE marker=vendor-boot header_version=4"
out_contains "stale: vendor_boot matches backup" "backup=MATCH(vendor_boot.img)"
out_contains "stale: dtbo matches backup" "dtbo_a: sha256=$backup_dtbo size=$DTBO_SIZE marker=dtbo backup=MATCH(dtbo.img)"
out_contains "stale: overall Android set matches" "android-boot-set: MATCH (boot=1 init_boot=1 vendor_boot=1 dtbo=1)"
out_contains "stale: written hashes mismatch" "written: does NOT match active-slot partitions (3 of 3 differ; partitions were changed outside Skyward)"
out_contains "stale: saved matches backup" "saved-vs-backup: matches Android backup set (3 hashes)"
out_contains "stale: state still says other system" "state-vs-slot: state says the other system occupies slot _a"
out_contains "stale: verdict flags stale state" "state-vs-partitions: STALE — state says the other system occupies slot _a, but boot/init_boot/vendor_boot match the Android backup set"
out_contains "stale: suggests skyward-to-android" "skyward-to-android"

printf '\n== Clear state with Android in the slot ==\n'

dev=$work/dev-clear
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
mkdir -p "$dev/metadata/skyward"
write_state "$dev/$state_rel" debian "" "" "" "$backup_boot" "$backup_init" "" "" "$backup_vendor" "$VENDOR_SIZE"
before=$(tree_sha "$dev")
run_status "$dev"
check_rc "clear: status succeeds" 0
check "clear: read-only (dev tree unchanged)" "$(tree_sha "$dev")" "$before"
out_contains "clear: occupied absent" "occupied: <absent>"
out_contains "clear: written absent" "[written] absent"
out_contains "clear: switching absent" "[switching] absent"
out_contains "clear: written verdict absent" "written: absent"
out_contains "clear: state says installed system" "state-vs-slot: state says the installed (Android) system is in the slot"
out_contains "clear: consistent verdict" "state-vs-partitions: consistent — Android backup set is in the slot and occupied is unset"
out_contains "clear: overall set matches" "android-boot-set: MATCH"
out_contains "clear: saved matches backup" "saved-vs-backup: matches Android backup set (3 hashes)"

printf '\n== State saved-hash mismatch, empty and bad backup sets ==\n'

# [saved] does not match the backup set.
dev=$work/dev-saved
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
mkdir -p "$dev/metadata/skyward"
write_state "$dev/$state_rel" debian _a "$backup_boot" "$backup_init" "$bad_saved" "$bad_saved" "" "" "$backup_vendor" "$VENDOR_SIZE"
run_status "$dev"
check_rc "saved-mismatch: status succeeds" 0
out_contains "saved-mismatch: written still matches" "written: matches active-slot partitions (2 hashes)"
out_contains "saved-mismatch: saved differs" "saved-vs-backup: DIFFERS from Android backup set (2 of 3 hashes differ)"

# Backup directory exists but has no images.
dev=$work/dev-emptystore
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
mkdir -p "$dev/metadata/skyward" "$work/empty-store"
write_state "$dev/$state_rel" debian _a "$backup_boot" "$backup_init" "$backup_boot" "$backup_init"
reset_calls
run "$STATUS" --dev-dir "$dev" --store "$work/empty-store"
check_rc "empty store: status succeeds" 0
check_no_host_calls "empty store: no host-mutating commands"
out_contains "empty store: names the directory" "Android backup set: $work/empty-store"
out_contains "empty store: reports missing boot image" "boot.img: MISSING"
out_contains "empty store: partition comparison says MISSING" "backup=MISSING"
out_contains "empty store: overall unknown" "android-boot-set: UNKNOWN"
out_contains "empty store: saved comparison unavailable" "saved-vs-backup: backup set unavailable (missing or incomplete)"
out_contains "empty store: state comparison cannot run" "state-vs-partitions: cannot compare (no usable Android backup set)"

# Backup manifest with a corrupted boot.img entry: the report flags it, while
# comparing partitions still uses the image bytes themselves.
badstore=$work/bad-sums-store
cp -R "$backup" "$badstore"
grep -v '  boot.img$' "$badstore/SHA256SUMS" > "$badstore/SHA256SUMS.tmp"
printf '%064d  boot.img\n' 0 >> "$badstore/SHA256SUMS.tmp"
mv "$badstore/SHA256SUMS.tmp" "$badstore/SHA256SUMS"
dev=$work/dev-badsums
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
reset_calls
run "$STATUS" --dev-dir "$dev" --store "$badstore"
check_rc "bad manifest: status succeeds" 0
check_no_host_calls "bad manifest: no host-mutating commands"
out_contains "bad manifest: flags SHA256SUMS mismatch" "SHA256SUMS: MISMATCH (boot.img)"
out_contains "bad manifest: flags the image line" "boot.img: size=$BOOT_SIZE sha256=$backup_boot sums=MISMATCH"
out_contains "bad manifest: explains the mismatch" "SHA256SUMS error: SHA-256 mismatch for boot.img"
out_contains "bad manifest: partition comparison still matches image bytes" "backup=MATCH(boot.img)"
out_contains "bad manifest: Android set still matches bytes" "android-boot-set: MATCH"

# No backup set at all: report says not found, no comparison is claimed.
if [ ! -e /usr/share/erhai-dualboot/android ]; then
	nostore=$work/nostore
	mkdir -p "$nostore"
	cp "$STATUS" "$SCRIPTS_DIR/skyward-switch-common.sh" "$nostore/"
	dev=$work/dev-nostore
	install_android "$dev" _a
	write_flags "$dev" 0x0004000000000000 0x0000000000000000
	mkdir -p "$dev/metadata/skyward"
	write_state "$dev/$state_rel" debian _a "$backup_boot" "$backup_init" "$backup_boot" "$backup_init"
	reset_calls
	run "$nostore/skyward-status" --dev-dir "$dev"
	check_rc "no store: status succeeds" 0
	check_no_host_calls "no store: no host-mutating commands"
	out_contains "no store: reports not found" "Android backup set: not found"
	out_contains "no store: partition comparison says no backup set" "backup=no-backup-set"
	out_contains "no store: state comparison cannot run" "state-vs-partitions: cannot compare (no usable Android backup set)"
else
	ok "no store: skipped (/usr/share/erhai-dualboot/android exists on this host)"
fi

# --from is accepted as an alias for --store.
dev=$work/dev-from
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
reset_calls
run "$STATUS" --dev-dir "$dev" --from "$backup"
check_rc "--from alias: status succeeds" 0
out_contains "--from alias: names the backup set" "Android backup set: $backup"

# A missing --store directory is a usage error.
reset_calls
run "$STATUS" --dev-dir "$dev" --store "$work/no-such-store"
check_rc "missing --store: usage error" 1
out_contains "missing --store: explains" "backup set directory not found"

printf '\n== Slot evidence variants ==\n'

# cmdline fallback with no GPT flags or slot file.
dev=$work/dev-cmdline
install_android "$dev" _a
printf 'console=ttynull androidboot.slot_suffix=_a erhai.test=1\n' > "$dev/cmdline"
run_status "$dev"
check_rc "cmdline: status succeeds" 0
out_contains "cmdline: evidence line" "cmdline: androidboot.slot_suffix=_a ($dev/cmdline)"
out_contains "cmdline: active slot from cmdline" "active slot: _a (evidence: cmdline)"
out_contains "cmdline: no GPT flags line" "gpt: no boot_a/boot_b partition flags readable"

# slot fixture only.
dev=$work/dev-slotfile
install_android "$dev" _b
printf '_b\n' > "$dev/slot"
run_status "$dev"
check_rc "slot file: status succeeds" 0
out_contains "slot file: evidence line" "slot file: slot file=_b ($dev/slot)"
out_contains "slot file: active slot from fixture" "active slot: _b (evidence: slot-file)"
out_contains "slot file: boot_b matches backup" "boot_b: sha256=$backup_boot"

# --slot fills in when nothing else is readable.
dev=$work/dev-slotopt
install_android "$dev" _a
run_status "$dev" --slot _a
check_rc "--slot fallback: status succeeds" 0
out_contains "--slot fallback: evidence line" "--slot: _a"
out_contains "--slot fallback: active slot from option" "active slot: _a (evidence: --slot)"

# --slot disagreeing with GPT is refused.
dev=$work/dev-slotconflict
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
run_status "$dev" --slot _b
check_rc "--slot conflict: refused" 2
out_contains "--slot conflict: explains" "slot evidence conflicts"

# No evidence at all: refused.
dev=$work/dev-slotnone
install_android "$dev" _a
run_status "$dev"
check_rc "no slot evidence: refused" 2
out_contains "no slot evidence: explains" "cannot determine the active boot slot"

# Two active slots: refused.
dev=$work/dev-slotboth
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0004000000000000
run_status "$dev"
check_rc "two active slots: refused" 2
out_contains "two active slots: explains" "both boot_a and boot_b carry the GPT active attribute"

# Active plus unbootable other slot is not ambiguity.
dev=$work/dev-unbootable
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0084000000000000
run_status "$dev"
check_rc "unbootable other slot: status succeeds" 0
out_contains "unbootable other slot: reports state" "active+unbootable"
out_contains "unbootable other slot: picks A" "active slot: _a (evidence: GPT)"

printf '\n== Missing partitions, unavailable state, usage ==\n'

# A required partition missing -> exit 3 after still reporting what it can.
dev=$work/dev-missing
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
rm -f "$dev/vendor_boot_a"
run_status "$dev"
check_rc "missing vendor_boot: status exits 3" 3
out_contains "missing vendor_boot: marks MISSING" "vendor_boot_a: MISSING"
out_contains "missing vendor_boot: explains at end" "one or more required boot partitions of slot _a are missing or unreadable"

# dtbo absent is optional.
dev=$work/dev-nodtbo
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
rm -f "$dev/dtbo_a"
run_status "$dev"
check_rc "missing dtbo: status succeeds" 0
out_contains "missing dtbo: optional note" "dtbo_a: absent (optional)"
out_contains "missing dtbo: Android set still matches" "android-boot-set: MATCH"

# No metadata fixture at all.
dev=$work/dev-nostate
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
run_status "$dev"
check_rc "unavailable state: status succeeds" 0
out_contains "unavailable state: says so" "Skyward state: unavailable (no state file at"
out_not_contains "unavailable state: no state-vs lines" "state-vs-slot:"

# Explicit --metadata-dir overrides the dev-dir metadata location.
meta=$work/meta-explicit
mkdir -p "$meta/skyward"
write_state "$meta/skyward/systems.toml" debian _a "$backup_boot" "$backup_init" "$backup_boot" "$backup_init" "" "" "$backup_vendor" "$VENDOR_SIZE"
dev=$work/dev-metadir
install_android "$dev" _a
write_flags "$dev" 0x0004000000000000 0x0000000000000000
reset_calls
run "$STATUS" --dev-dir "$dev" --store "$backup" --metadata-dir "$meta"
check_rc "--metadata-dir: status succeeds" 0
out_contains "--metadata-dir: state path is the override" "Skyward state: $meta/skyward/systems.toml"
out_contains "--metadata-dir: occupied read" "occupied: _a"

# usage errors
reset_calls
run "$STATUS" --definitely-not-an-option
check_rc "unknown option: usage error" 1
out_contains "unknown option: mentions --help" "see --help"
reset_calls
run "$STATUS" --dev-dir "$work/no-such-dir"
check_rc "missing --dev-dir: usage error" 1
reset_calls
run "$STATUS" --slot q
check_rc "bad --slot: usage error" 1
reset_calls
run "$STATUS" --help
check_rc "--help: exit 0" 0
out_contains "--help: prints usage" "Usage: skyward-status"
out_contains "--help: says read-only" "Writes nothing"

finish_test "test-skyward-status"

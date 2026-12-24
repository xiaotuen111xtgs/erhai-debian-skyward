#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for skyward-to-android-via-recovery. misc is a plain file
# fixture under --dev-dir; host-mutating commands are stubbed and asserted
# never to run. No real misc partition or reboot is touched.
#
# Covers: the exact 2048-byte BCB layout (command at 0..31, recovery message
# at 64..831, status/stage/reserved and everything after byte 2048
# preserved), dry-run, idempotence, replacing an unrelated request,
# --no-reboot, --reboot-argument acceptance, reboot-command override, and
# missing/too-small misc refusal.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work recovery

MSG_INSTALLED='recovery
--switch_system=installed
'

run_bcb() { # <dev-dir> [args...]
	dev=$1
	shift
	reset_calls
	run "$RECOVERY" --dev-dir "$dev" --log-file "$work/recovery.log" "$@"
}

printf '\n== write, layout and read-back ==\n'

dev=$work/dev-write
mkdir -p "$dev"
make_misc "$dev/misc"
cp "$dev/misc" "$work/pre.misc"
printf '%s' "$MSG_INSTALLED" > "$work/exp.installed"

run_bcb "$dev" --no-reboot
check_rc "BCB write: succeeds" 0
check_no_host_calls "BCB write: no host-mutating commands"
out_contains "BCB write: reports writing" "writing bootloader control block to"
out_contains "BCB write: reports read-back verification" "wrote and verified bootloader control block in"
out_contains "BCB write: reports preserved fields" "status/stage/reserved preserved"
out_contains "BCB write: reports no reboot" "not rebooting (--no-reboot); misc now requests boot-recovery --switch_system=installed"
check_bcb_layout "BCB write:" "$dev/misc" "$work/pre.misc" "$work/exp.installed"
check "BCB write: misc size unchanged" "$(stat -c %s "$dev/misc")" "$MISC_SIZE"
check "BCB write: command field has no data past byte 32" "$(nonzero_bytes "$dev/misc" 32 32)" "$(nonzero_bytes "$work/pre.misc" 32 32)"
file_contains "BCB write: log records the request" "$work/recovery.log" "bootloader control block in"

printf '\n== dry-run ==\n'

dev=$work/dev-dry
mkdir -p "$dev"
make_misc "$dev/misc" A B C
cp "$dev/misc" "$work/pre.dry.misc"
before=$(sum "$dev/misc")
run_bcb "$dev" --dry-run
check_rc "dry-run: succeeds" 0
check_no_host_calls "dry-run: no host-mutating commands"
out_contains "dry-run: shows the current empty BCB" "current misc BCB: command='<empty>'"
out_contains "dry-run: plans the write" "dry-run: would write the bootloader control block to"
out_contains "dry-run: says misc was not written" "dry-run: misc was not written; no reboot"
check "dry-run: misc unchanged" "$(sum "$dev/misc")" "$before"
check "dry-run: no write happened" "$(nonzero_bytes "$dev/misc" 0 32)" "0"

printf '\n== idempotence ==\n'

dev=$work/dev-idem
mkdir -p "$dev"
make_misc "$dev/misc"
cp "$dev/misc" "$work/pre.idem.misc"
write_bcb "$dev/misc" boot-recovery "$MSG_INSTALLED"
before=$(sum "$dev/misc")
run_bcb "$dev" --no-reboot
check_rc "idempotence: second run succeeds" 0
out_contains "idempotence: reports already set" "misc already requests boot-recovery with --switch_system=installed; no write needed"
out_contains "idempotence: reports verified" "bootloader control block in"
check "idempotence: misc unchanged" "$(sum "$dev/misc")" "$before"
check_no_host_calls "idempotence: no host-mutating commands"
check_bcb_layout "idempotence:" "$dev/misc" "$work/pre.idem.misc" "$work/exp.installed"

# dry-run on an already-set BCB also says nothing to write.
run_bcb "$dev" --dry-run
check_rc "dry-run on set BCB: succeeds" 0
out_contains "dry-run on set BCB: reports already set" "is already set; nothing to write"
out_contains "dry-run on set BCB: no reboot" "dry-run: misc was not written; no reboot"
check "dry-run on set BCB: misc unchanged" "$(sum "$dev/misc")" "$before"

printf '\n== replacing another request ==\n'

dev=$work/dev-other
mkdir -p "$dev"
make_misc "$dev/misc" A B C
write_bcb "$dev/misc" boot-fastboot 'recovery
--sideload
'
cp "$dev/misc" "$work/pre.other.misc"
run_bcb "$dev" --no-reboot
check_rc "replace other request: succeeds" 0
out_contains "replace other request: shows the old command" "current misc BCB: command='boot-fastboot'"
out_contains "replace other request: warns about replacement" "replaces the command and recovery fields"
check_bcb_layout "replace other request:" "$dev/misc" "$work/pre.other.misc" "$work/exp.installed"
check_no_host_calls "replace other request: no host-mutating commands"

# Same command, different arguments: replaced silently (no warning needed).
dev=$work/dev-otherargs
mkdir -p "$dev"
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-recovery 'recovery
--wipe_data
'
cp "$dev/misc" "$work/pre.otherargs.misc"
run_bcb "$dev" --no-reboot
check_rc "replace other args: succeeds" 0
out_not_contains "replace other args: no wrong-command warning" "replaces the command and recovery fields"
check_bcb_layout "replace other args:" "$dev/misc" "$work/pre.otherargs.misc" "$work/exp.installed"
out_contains "replace other args: shows old recovery message" "recovery='recovery|--wipe_data'"

printf '\n== reboot handling ==\n'

# dev-dir never reboots unless SKYWARD_REBOOT_CMD is set.
dev=$work/dev-noreboot
mkdir -p "$dev"
make_misc "$dev/misc"
run_bcb "$dev"
check_rc "dev-dir reboot: succeeds" 0
out_contains "dev-dir reboot: suppressed" "dev-dir: reboot suppressed (host safety)"
check_no_host_calls "dev-dir reboot: no host-mutating commands"

# --reboot-argument is accepted; still no host reboot under --dev-dir.
dev=$work/dev-rebootarg
mkdir -p "$dev"
make_misc "$dev/misc"
run_bcb "$dev" --reboot-argument=recovery
check_rc "--reboot-argument accepted: succeeds" 0
out_contains "--reboot-argument accepted: dev-dir suppresses reboot" "dev-dir: reboot suppressed (host safety)"
check_no_host_calls "--reboot-argument accepted: no host-mutating commands"

# Reboot request observed through the test override.
export SKYWARD_REBOOT_CMD="printf rebooted > '$work/rebooted'"
run_bcb "$dev"
check_rc "reboot override: succeeds" 0
check "reboot override: command ran" "$(cat "$work/rebooted" 2>/dev/null)" "rebooted"
out_contains "reboot override: logs the command" "rebooting via SKYWARD_REBOOT_CMD"
check_no_host_calls "reboot override: no host-mutating commands"
unset SKYWARD_REBOOT_CMD

# A failed reboot command is a distinct exit code and a clear message.
dev=$work/dev-rebootfail
mkdir -p "$dev"
make_misc "$dev/misc"
export SKYWARD_REBOOT_CMD='exit 7'
run_bcb "$dev"
check_rc "reboot failure: exit 5" 5
out_contains "reboot failure: explains BCB is safe" "the BCB is written and verified, but the reboot command failed"
check_bcb_layout "reboot failure:" "$dev/misc" "$work/pre.misc" "$work/exp.installed"
check_no_host_calls "reboot failure: no host-mutating commands"
unset SKYWARD_REBOOT_CMD

printf '\n== refusal paths and usage ==\n'

# misc is too small for a BCB.
dev=$work/dev-short
mkdir -p "$dev"
dd if=/dev/zero of="$dev/misc" bs=1024 count=1 2>/dev/null
before=$(sum "$dev/misc")
run_bcb "$dev" --no-reboot
check_rc "too-small misc: refused" 3
out_contains "too-small misc: explains" "smaller than the 2048-byte bootloader control block"
check "too-small misc: misc unchanged" "$(sum "$dev/misc")" "$before"
check_no_host_calls "too-small misc: no host-mutating commands"

# misc missing.
dev=$work/dev-nomisc
mkdir -p "$dev"
run_bcb "$dev" --no-reboot
check_rc "missing misc: refused" 3
out_contains "missing misc: explains" "misc fixture not found"

# --dev-dir missing.
reset_calls
run "$RECOVERY" --dev-dir "$work/no-such-dir"
check_rc "missing --dev-dir: usage error" 1
out_contains "missing --dev-dir: explains" "--dev-dir is not a directory"

# unknown option / unexpected argument.
reset_calls
run "$RECOVERY" --definitely-not-an-option
check_rc "unknown option: usage error" 1
out_contains "unknown option: mentions --help" "see --help"
reset_calls
run "$RECOVERY" extra-argument
check_rc "unexpected argument: usage error" 1

# --help.
reset_calls
run "$RECOVERY" --help
check_rc "--help: exit 0" 0
out_contains "--help: prints usage" "Usage: skyward-to-android-via-recovery"
out_contains "--help: documents the caveat" "may not start"

finish_test "test-skyward-to-android-via-recovery"

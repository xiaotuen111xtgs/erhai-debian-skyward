#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for the Android-side skyward-request-debian helper. The helper is
# run with `sh` (its shebang is /system/bin/sh for Android) against --dev-dir
# misc fixtures; host-mutating commands are stubbed and asserted never to
# run. No real misc partition or reboot is touched.
#
# Covers: default id debian and --id, exact 2048-byte BCB layout, status/
# stage/reserved and post-BCB preservation, replacing an old request,
# dry-run, idempotence, --no-reboot, --misc fixture override, reboot-command
# override and failure, --reboot-mode validation, and refusal paths.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work request

MSG_DEBIAN='recovery
--switch_system=debian
'
MSG_CUSTOM='recovery
--switch_system=custom-13
'

run_helper() { # <dev-dir> [args...]
	dev=$1
	shift
	reset_calls
	run sh "$ANDROID_HELPER" --dev-dir "$dev" "$@"
}

printf '\n== default id and BCB layout ==\n'

dev=$work/dev-default
mkdir -p "$dev"
make_misc "$dev/misc"
cp "$dev/misc" "$work/pre.default"
printf '%s' "$MSG_DEBIAN" > "$work/exp.debian"

run_helper "$dev" --no-reboot
check_rc "request: succeeds" 0
check_no_host_calls "request: no host-mutating commands"
out_contains "request: reports the misc node" "misc: $dev/misc"
out_contains "request: reports old empty BCB" "current BCB: command='<empty>'"
out_contains "request: reports write" "writing BCB to"
out_contains "request: reports verified write" "wrote and verified BCB in"
out_contains "request: reports preserved fields" "status/stage/reserved preserved"
out_contains "request: reports no reboot" "not rebooting (--no-reboot); misc now requests boot-recovery --switch_system=debian"
out_contains "request: prints manual reboot options" "reboot into recovery (Skyward) to apply the switch"
check_bcb_layout "request:" "$dev/misc" "$work/pre.default" "$work/exp.debian"
check "request: misc size unchanged" "$(stat -c %s "$dev/misc")" "$MISC_SIZE"

printf '\n== --id ==\n'

dev=$work/dev-custom
mkdir -p "$dev"
make_misc "$dev/misc"
cp "$dev/misc" "$work/pre.custom"
printf '%s' "$MSG_CUSTOM" > "$work/exp.custom"
run_helper "$dev" --id custom-13 --no-reboot
check_rc "--id custom: succeeds" 0
out_contains "--id custom: plans the custom request" "recovery='recovery|--switch_system=custom-13|'"
check_bcb_layout "--id custom:" "$dev/misc" "$work/pre.custom" "$work/exp.custom"
check_no_host_calls "--id custom: no host-mutating commands"

# Allowed id characters: letters, digits, dot, underscore, hyphen.
dev=$work/dev-idchars
mkdir -p "$dev"
make_misc "$dev/misc"
printf 'recovery\n--switch_system=debian-13_test.v1\n' > "$work/exp.idchars"
run_helper "$dev" --id debian-13_test.v1 --no-reboot
check_rc "--id with allowed punctuation: succeeds" 0
check_bcb_layout "--id with allowed punctuation:" "$dev/misc" "$work/pre.default" "$work/exp.idchars"

# Invalid ids are refused before any write.
for badid in 'installed' 'bad id' 'semi;colon' 'slash/id' ''; do
	dev=$work/dev-badid
	rm -rf "$dev"
	mkdir -p "$dev"
	make_misc "$dev/misc"
	before=$(sum "$dev/misc")
	if [ -n "$badid" ]; then
		run_helper "$dev" --id "$badid" --no-reboot
	else
		run_helper "$dev" --id "" --no-reboot
	fi
	check_rc "invalid --id '$badid': refused" 1
	check "invalid --id '$badid': misc unchanged" "$(sum "$dev/misc")" "$before"
done
dev=$work/dev-idmissing
mkdir -p "$dev"
make_misc "$dev/misc"
reset_calls
run sh "$ANDROID_HELPER" --dev-dir "$dev" --id
check_rc "--id without value: refused" 1
out_contains "--id without value: explains" "--id needs a value"
check_no_host_calls "--id without value: no host-mutating commands"

printf '\n== dry-run ==\n'

dev=$work/dev-dry
mkdir -p "$dev"
make_misc "$dev/misc"
cp "$dev/misc" "$work/pre.dry"
before=$(sum "$dev/misc")
run_helper "$dev" --dry-run
check_rc "dry-run: succeeds" 0
check_no_host_calls "dry-run: no host-mutating commands"
out_contains "dry-run: shows current empty BCB" "current BCB: command='<empty>'"
out_contains "dry-run: plans the write" "dry-run: would write the 2048-byte BCB to"
out_contains "dry-run: says no write or reboot" "dry-run: no write; no reboot"
check "dry-run: misc unchanged" "$(sum "$dev/misc")" "$before"
check "dry-run: command field still empty" "$(nonzero_bytes "$dev/misc" 0 32)" "0"

printf '\n== idempotence ==\n'

dev=$work/dev-idem
mkdir -p "$dev"
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-recovery "$MSG_DEBIAN"
cp "$dev/misc" "$work/pre.idem"
before=$(sum "$dev/misc")
run_helper "$dev" --no-reboot
check_rc "idempotence: second run succeeds" 0
out_contains "idempotence: reports already set" "misc already requests boot-recovery --switch_system=debian; no write needed"
out_contains "idempotence: reports verified" "BCB in"
out_contains "idempotence: reports already set and verified" "already set and verified"
check "idempotence: misc unchanged" "$(sum "$dev/misc")" "$before"
check_no_host_calls "idempotence: no host-mutating commands"
check_bcb_layout "idempotence:" "$dev/misc" "$work/pre.idem" "$work/exp.debian"

# dry-run on an already-set BCB.
run_helper "$dev" --dry-run
check_rc "dry-run on set BCB: succeeds" 0
out_contains "dry-run on set BCB: reports already set" "dry-run: BCB already set; nothing to write"
out_contains "dry-run on set BCB: no reboot" "dry-run: no write; no reboot"
check "dry-run on set BCB: misc unchanged" "$(sum "$dev/misc")" "$before"

printf '\n== replacing an existing request ==\n'

dev=$work/dev-replace
mkdir -p "$dev"
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-fastboot 'recovery
--sideload
'
cp "$dev/misc" "$work/pre.replace"
run_helper "$dev" --no-reboot
check_rc "replace old command: succeeds" 0
out_contains "replace old command: shows the old request" "current BCB: command='boot-fastboot'"
out_contains "replace old command: says it replaces it" "replacing existing bootloader command 'boot-fastboot'"
check_bcb_layout "replace old command:" "$dev/misc" "$work/pre.replace" "$work/exp.debian"
check_no_host_calls "replace old command: no host-mutating commands"

# Same command, different arguments: replaced without a wrong-command note.
dev=$work/dev-replace-args
mkdir -p "$dev"
make_misc "$dev/misc"
write_bcb "$dev/misc" boot-recovery 'recovery
--wipe_battery
'
cp "$dev/misc" "$work/pre.replaceargs"
run_helper "$dev" --no-reboot
check_rc "replace old args: succeeds" 0
out_contains "replace old args: shows old recovery message" "recovery='recovery|--wipe_battery'"
out_not_contains "replace old args: no wrong-command note" "replacing existing bootloader command"
check_bcb_layout "replace old args:" "$dev/misc" "$work/pre.replaceargs" "$work/exp.debian"

printf '\n== reboot handling ==\n'

# --dev-dir suppresses a real reboot even without --no-reboot.
dev=$work/dev-reboot
mkdir -p "$dev"
make_misc "$dev/misc"
run_helper "$dev"
check_rc "dev-dir reboot: succeeds" 0
out_contains "dev-dir reboot: suppressed" "dev-dir: reboot suppressed (host safety)"
check_no_host_calls "dev-dir reboot: no host-mutating commands"
check_bcb_layout "dev-dir reboot:" "$dev/misc" "$work/pre.default" "$work/exp.debian"

# Reboot request observed through the test override.
dev=$work/dev-override
mkdir -p "$dev"
make_misc "$dev/misc"
export SKYWARD_REBOOT_CMD="printf rebooted > '$work/rebooted'"
run_helper "$dev"
check_rc "reboot override: succeeds" 0
check "reboot override: command ran" "$(cat "$work/rebooted" 2>/dev/null)" "rebooted"
out_contains "reboot override: logs the command" "rebooting via SKYWARD_REBOOT_CMD"
check_no_host_calls "reboot override: no host-mutating commands"
unset SKYWARD_REBOOT_CMD

# --reboot-mode normal is accepted and also uses the override when set.
dev=$work/dev-normal
mkdir -p "$dev"
make_misc "$dev/misc"
export SKYWARD_REBOOT_CMD="printf rebooted-normal > '$work/rebooted-normal'"
run_helper "$dev" --reboot-mode normal
check_rc "--reboot-mode normal: succeeds" 0
check "--reboot-mode normal: command ran" "$(cat "$work/rebooted-normal" 2>/dev/null)" "rebooted-normal"
check_bcb_layout "--reboot-mode normal:" "$dev/misc" "$work/pre.default" "$work/exp.debian"
unset SKYWARD_REBOOT_CMD

# Invalid --reboot-mode is refused before any write.
dev=$work/dev-badmode
mkdir -p "$dev"
make_misc "$dev/misc"
before=$(sum "$dev/misc")
run_helper "$dev" --reboot-mode sideways --no-reboot
check_rc "--reboot-mode sideways: refused" 1
out_contains "--reboot-mode sideways: explains" "invalid --reboot-mode"
check "--reboot-mode sideways: misc unchanged" "$(sum "$dev/misc")" "$before"

# A failed reboot command is a distinct exit code and a clear message.
dev=$work/dev-rebootfail
mkdir -p "$dev"
make_misc "$dev/misc"
export SKYWARD_REBOOT_CMD='exit 7'
run_helper "$dev"
check_rc "reboot failure: exit 5" 5
out_contains "reboot failure: explains BCB is safe" "the BCB is written and verified, but the reboot command failed"
check_bcb_layout "reboot failure:" "$dev/misc" "$work/pre.default" "$work/exp.debian"
check_no_host_calls "reboot failure: no host-mutating commands"
unset SKYWARD_REBOOT_CMD

printf '\n== fixtures, refusal paths and usage ==\n'

# --misc overrides the --dev-dir misc path (fixture use).
dev=$work/dev-misc-override
mkdir -p "$dev"
make_misc "$work/alt.misc"
cp "$work/alt.misc" "$work/pre.alt"
run sh "$ANDROID_HELPER" --dev-dir "$dev" --misc "$work/alt.misc" --no-reboot
check_rc "--misc override: succeeds" 0
check_bcb_layout "--misc override:" "$work/alt.misc" "$work/pre.alt" "$work/exp.debian"
check "--misc override: dev-dir misc not created" "$([ -e "$dev/misc" ] && printf yes || printf no)" "no"

# misc fixture missing.
dev=$work/dev-nomisc
mkdir -p "$dev"
run_helper "$dev" --no-reboot
check_rc "missing misc: refused" 3
out_contains "missing misc: explains" "misc not found:"

# misc too small for a 2048-byte BCB.
dev=$work/dev-short
mkdir -p "$dev"
dd if=/dev/zero of="$dev/misc" bs=1024 count=1 2>/dev/null
before=$(sum "$dev/misc")
run_helper "$dev" --no-reboot
check_rc "too-small misc: refused" 3
out_contains "too-small misc: explains short read" "short read from"
check "too-small misc: misc unchanged" "$(sum "$dev/misc")" "$before"

# --dev-dir missing.
reset_calls
run sh "$ANDROID_HELPER" --dev-dir "$work/no-such-dir"
check_rc "missing --dev-dir: usage error" 1
out_contains "missing --dev-dir: explains" "--dev-dir is not a directory"

# Root check when not using fixtures (only observable as non-root).
if [ "$(id -u)" != 0 ]; then
	reset_calls
	run sh "$ANDROID_HELPER" --no-reboot
	check_rc "non-root without fixtures: refused" 1
	out_contains "non-root without fixtures: explains root requirement" "must run as root on Android"
	check_no_host_calls "non-root without fixtures: no host-mutating commands"
else
	ok "non-root without fixtures: skipped (running as root)"
fi

# unknown option / unexpected argument / --help.
reset_calls
run sh "$ANDROID_HELPER" --definitely-not-an-option
check_rc "unknown option: usage error" 1
out_contains "unknown option: mentions --help" "see --help"
reset_calls
run sh "$ANDROID_HELPER" extra-argument
check_rc "unexpected argument: usage error" 1
reset_calls
run sh "$ANDROID_HELPER" --help
check_rc "--help: exit 0" 0
out_contains "--help: prints usage" "Usage: skyward-request-debian"
out_contains "--help: documents the --id request" "to the Debian system"

finish_test "test-skyward-request-debian"

# SPDX-License-Identifier: GPL-2.0-only
#
# Shared helpers for the erhai Skyward dual-boot switch scripts.
# POSIX sh (dash / BusyBox ash). Sourced, never executed.
#
# Owned by build/scripts and installed next to the scripts in /usr/sbin.
# Keep this file dependency-free: no python, no jq, no toml library. On the
# tablet the scripts run from a Debian rootfs (and, for the BCB helpers, from
# an Android root shell) where only base utilities are guaranteed.

SWITCH_COMMON_VERSION=1

# Partition labels of one system's boot set. dtbo is optional in the image
# directory, and is written when its image is present.
BOOT_LABELS_ANDROID="boot init_boot vendor_boot"
BOOT_LABEL_DTBO=dtbo

# GPT attribute bits, as the reference erhai-switch uses them: bit 50 is the
# bootloader's active slot, bit 55 marks an unbootable slot.
GPT_ACTIVE_BIT=0x0004000000000000
GPT_UNBOOTABLE_BIT=0x0080000000000000

# Where the Android restore set is installed by the rootfs/zip package, and
# the fallback next to the scripts for host-side runs from build/scripts.
ANDROID_IMAGE_DIR_INSTALLED=/usr/share/erhai-dualboot/android
ANDROID_IMAGE_DIR_LOCAL=android-backup
ANDROID_IMAGE_NAMES="boot init_boot vendor_boot dtbo"

DEFAULT_SWITCH_LOG=/var/log/skyward-switch.log
DEFAULT_SYSTEM_ID=debian

# Bootloader control block, as Android and Skyward's bcb.rs define it:
# command[32], status[32], recovery[768], stage[32], reserved[1184].
BCB_SIZE=2048
BCB_COMMAND_OFFSET=0
BCB_COMMAND_LEN=32
BCB_RECOVERY_OFFSET=64
BCB_RECOVERY_LEN=768
BCB_SWITCH_INSTALLED_MESSAGE='recovery
--switch_system=installed
'

# ---------------------------------------------------------------------------
# Logging, cleanup and exit

PROG=${PROG:-skyward-switch}
LOG_FILE=
LOG_ENABLED=0

log_append() {
	[ "$LOG_ENABLED" = 1 ] || return 0
	printf '%s %s[%s]: %s\n' \
		"$(date -u '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || echo unknown)" \
		"$PROG" "$$" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

# log: progress/result line on stdout, mirrored to the log file when enabled.
log() {
	printf '%s\n' "$*"
	log_append "$*"
}

# warn: non-fatal warning on stderr, mirrored to the log file when enabled.
warn() {
	printf '%s: warning: %s\n' "$PROG" "$*" >&2
	log_append "WARNING $*"
}

# fail: fatal error on stderr, mirrored to the log file, then cleanup + exit.
fail() {
	fail_code=$1
	shift
	printf '%s: error: %s\n' "$PROG" "$*" >&2
	log_append "ERROR $*"
	cleanup
	exit "$fail_code"
}

die() { fail 1 "$@"; }

# Scripts override cleanup and trap it on EXIT; the default is a no-op so
# fail() can be used before the override is defined.
cleanup() { :; }

# Open the log file. Empty path disables file logging (stderr/stdout only).
log_init() {
	LOG_FILE=${1:-}
	LOG_ENABLED=0
	[ -n "$LOG_FILE" ] || return 0
	if ( : >> "$LOG_FILE" ) 2>/dev/null; then
		LOG_ENABLED=1
	else
		printf '%s: warning: cannot write log file %s; logging to stderr only\n' \
			"$PROG" "$LOG_FILE" >&2
		LOG_FILE=
	fi
}

# Default log path: --log-file if given, otherwise /var/log on a real root
# run and no file at all for --dev-dir or unprivileged runs.
log_file_default() {
	if [ -n "${LOG_FILE_OPT:-}" ]; then
		printf '%s\n' "$LOG_FILE_OPT"
	elif [ "${DRY_RUN:-0}" = 1 ]; then
		# --dry-run writes nothing by default, including a log file.
		return 0
	elif [ -n "${DEV_DIR:-}" ] || [ "$(id -u)" != 0 ]; then
		return 0
	else
		printf '%s\n' "$DEFAULT_SWITCH_LOG"
	fi
}

# ---------------------------------------------------------------------------
# Files, sizes and digests

# Size in bytes of a regular file or a block device.
file_size() {
	fs_path=$1
	if [ -b "$fs_path" ]; then
		fs_out=$(blockdev --getsize64 "$fs_path" 2>/dev/null) && [ -n "$fs_out" ] && {
			printf '%s\n' "$fs_out"
			return 0
		}
		fs_out=$(lsblk -dno SIZE --bytes "$fs_path" 2>/dev/null | head -n 1 | tr -d '[:space:]')
		[ -n "$fs_out" ] && {
			printf '%s\n' "$fs_out"
			return 0
		}
		fs_out=$(cat "/sys/class/block/${fs_path##*/}/size" 2>/dev/null)
		[ -n "$fs_out" ] && {
			printf '%s\n' "$((fs_out * 512))"
			return 0
		}
		return 1
	fi
	fs_out=$(stat -c %s "$fs_path" 2>/dev/null) || return 1
	[ -n "$fs_out" ] || return 1
	printf '%s\n' "$fs_out"
}

# SHA-256 of a whole file or whole partition (the device's full byte range).
sha_of_file() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }
sha_of_part() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }

# SHA-256 of <image> followed by zero padding up to <total> bytes. Used only
# with --force when an image is shorter than its partition.
sha_of_padded() {
	sp_img=$1
	sp_total=$2
	sp_size=$(file_size "$sp_img") || return 1
	[ "$sp_size" -le "$sp_total" ] || return 1
	sp_pad=$((sp_total - sp_size))
	if [ "$sp_pad" -gt 0 ]; then
		{ cat "$sp_img" || exit 1; head -c "$sp_pad" /dev/zero || exit 1; } |
			sha256sum | cut -d' ' -f1
	else
		sha_of_file "$sp_img"
	fi
}

# Look up a file's digest in a SHA256SUMS file. Accepts the usual
# "<hex>  <name>", "<hex> *<name>" and "./<name>" forms; prints the first
# matching digest (lowercase) or nothing.
sums_lookup() {
	sl_file=$1
	sl_want=$2
	[ -r "$sl_file" ] || return 0
	awk -v want="$sl_want" '
		{ line = $0; sub(/\r$/, "", line) }
		line ~ /^[0-9a-fA-F]+[ \t]/ {
			split(line, f, /[ \t]+/)
			name = f[2]
			sub(/^\*/, "", name)
			sub(/^\.\//, "", name)
			if (name == want) { print tolower(f[1]); exit }
		}
	' "$sl_file"
}

# Validate a SHA256SUMS entry for <image> inside <dir>. On success sets
# SUMS_DIGEST to the image's SHA-256 (the digest to write, before any
# --force padding) and returns 0. On failure sets SUMS_ERROR to a
# human-readable reason and returns 1. If SHA256SUMS is absent, SUMS_DIGEST
# is the image's own digest and SUMS_ERROR stays empty; callers warn about
# the missing manifest themselves.
# Usage: sums_check <dir> <image-name>
sums_check() {
	sc_dir=$1
	sc_name=$2
	sc_sums=$sc_dir/SHA256SUMS
	sc_img=$sc_dir/$sc_name
	SUMS_DIGEST=
	SUMS_ERROR=
	[ -f "$sc_img" ] || { SUMS_ERROR="$sc_img is missing"; return 1; }
	sc_actual=$(sha_of_file "$sc_img")
	[ -n "$sc_actual" ] || { SUMS_ERROR="cannot hash $sc_img"; return 1; }
	if [ ! -f "$sc_sums" ]; then
		SUMS_DIGEST=$sc_actual
		return 0
	fi
	sc_want=$(sums_lookup "$sc_sums" "$sc_name")
	if [ -z "$sc_want" ]; then
		SUMS_ERROR="SHA256SUMS has no entry for $sc_name"
		return 1
	fi
	case $sc_want in
		*[!0-9a-f]* | '') SUMS_ERROR="SHA256SUMS entry for $sc_name is not a lowercase SHA-256"; return 1 ;;
	esac
	[ "${#sc_want}" = 64 ] || { SUMS_ERROR="SHA256SUMS entry for $sc_name is not 64 hex digits"; return 1; }
	if [ "$sc_want" != "$sc_actual" ]; then
		SUMS_ERROR="SHA-256 mismatch for $sc_name: SHA256SUMS says $sc_want, image is $sc_actual"
		return 1
	fi
	SUMS_DIGEST=$sc_actual
	return 0
}

# ---------------------------------------------------------------------------
# Partitions

# Resolve a partition label to its node. With --dev-dir the label is a plain
# file inside that directory (tests never touch real partitions).
resolve_part() {
	rp_label=$1
	if [ -n "${DEV_DIR:-}" ]; then
		[ -e "$DEV_DIR/$rp_label" ] || return 1
		printf '%s\n' "$DEV_DIR/$rp_label"
		return 0
	fi
	for rp_base in /dev/disk/by-partlabel /dev/block/by-name /dev/block/bootdevice/by-name; do
		if [ -e "$rp_base/$rp_label" ]; then
			rp_real=$(readlink -f "$rp_base/$rp_label" 2>/dev/null) ||
				rp_real=$rp_base/$rp_label
			printf '%s\n' "$rp_real"
			return 0
		fi
	done
	for rp_uevent in /sys/class/block/*/uevent; do
		[ -e "$rp_uevent" ] || continue
		grep -qx "PARTNAME=$rp_label" "$rp_uevent" 2>/dev/null || continue
		rp_dir=${rp_uevent%/uevent}
		printf '/dev/%s\n' "${rp_dir##*/}"
		return 0
	done
	return 1
}

# GPT partition attributes of a block device, as hex (e.g. 0x0004000000000000).
part_flags() {
	pf_dev=$1
	pf_out=$(lsblk -dno PARTFLAGS "$pf_dev" 2>/dev/null | head -n 1 | tr -d '[:space:]')
	if [ -n "$pf_out" ]; then
		printf '%s\n' "$pf_out"
		return 0
	fi
	pf_out=$(blkid -p -s PART_ENTRY_FLAGS -o value "$pf_dev" 2>/dev/null |
		head -n 1 | tr -d '[:space:]')
	[ -n "$pf_out" ] && printf '%s\n' "$pf_out"
}

# ---------------------------------------------------------------------------
# Active slot detection
#
# Evidence, all of which must agree (any conflict or malformed claim refuses):
#   GPT   - boot_a / boot_b partition attribute bit 50 (active, bootable).
#           The mainline kernel on erhai gets no androidboot.slot_suffix, so
#           this is the primary evidence on Debian.
#   cmdline/bootconfig - androidboot.slot_suffix, for Android and kernels
#           that pass it.
#   slot file - --dev-dir fixture only: $DEV_DIR/slot.
#   --slot  - operator assertion; fills in when nothing else is readable,
#           and is refused when it disagrees with any other evidence.

normalize_slot() {
	case ${1:-} in
		_a | a) printf '%s\n' _a ;;
		_b | b) printf '%s\n' _b ;;
		*) return 1 ;;
	esac
}

# Extract androidboot.slot_suffix claims from a cmdline-style file (tokens
# separated by spaces/NULs). Prints raw values, one per line.
slot_values_from_cmdline() {
	[ -r "$1" ] || return 0
	tr -d '\000' < "$1" 2>/dev/null | tr ' \t\r\n' '\n' |
		awk -F= '/^androidboot\.slot_suffix=/ {
			v = $2; gsub(/"/, "", v)
			if (v == "") print "<empty>"; else print v
		}'
}

# Extract androidboot.slot_suffix claims from a bootconfig-style file
# ("androidboot.slot_suffix = \"_a\""). Prints raw values, one per line.
slot_values_from_bootconfig() {
	[ -r "$1" ] || return 0
	awk '
		/^[ \t]*androidboot\.slot_suffix[ \t]*=/ {
			line = $0
			sub(/^[^=]*=[ \t]*/, "", line)
			sub(/[ \t\r]*$/, "", line)
			gsub(/"/, "", line)
			if (line == "") print "<empty>"; else print line
		}
	' "$1"
}

# Parse one raw suffix claim into SLOT_CLAIM; returns 0 for _a/_b, 1 otherwise.
slot_claim_value() {
	case ${1:-} in
		_a | _b) SLOT_CLAIM=$1; return 0 ;;
		*) return 1 ;;
	esac
}

# AND a GPT flags value with a mask. Handles 0x-prefixed hex and decimal
# (stripping leading zeros so dash never treats a decimal as octal).
flags_and() {
	fa_flags=$1
	fa_mask=$2
	case $fa_flags in
		0x* | 0X*)
			fa_digits=${fa_flags#0[xX]}
			case $fa_digits in '' | *[!0-9a-fA-F]*) return 1 ;; esac
			printf '%s\n' "$((0x$fa_digits & fa_mask))"
			;;
		*)
			case $fa_flags in '' | *[!0-9]*) return 1 ;; esac
			fa_digits=$fa_flags
			while :; do
				case $fa_digits in
					0?*) fa_digits=${fa_digits#0} ;;
					*) break ;;
				esac
			done
			printf '%s\n' "$((fa_digits & fa_mask))"
			;;
	esac
}

# Collect slot evidence into EV_* globals. Never exits; sets EV_ERROR for
# malformed/ambiguous evidence. Sets EV_COLLECTED=1.
collect_slot_evidence() {
	EV_COLLECTED=1
	EV_ERROR=
	EV_GPT_SLOT=
	EV_CMDLINE_SLOT=
	EV_SLOTFILE_SLOT=
	EV_OPT_SLOT=
	EV_GPT_DETAIL=
	EV_CMDLINE_DETAIL=
	EV_SLOTFILE_DETAIL=

	# --slot (validated by the caller; tolerate unset here)
	if [ -n "${SLOT_OPT:-}" ]; then
		EV_OPT_SLOT=$SLOT_OPT
	fi

	# GPT attributes (real device) or boot_*.flags fixtures (--dev-dir).
	ev_found_gpt=
	ev_two_active=
	for ev_c in _a _b; do
		ev_flags=
		ev_src=
		if [ -n "${DEV_DIR:-}" ]; then
			if [ -f "$DEV_DIR/boot$ev_c.flags" ]; then
				ev_flags=$(tr -d ' \t\r\n' < "$DEV_DIR/boot$ev_c.flags" 2>/dev/null)
				ev_src="boot$ev_c.flags"
			fi
		else
			ev_dev=$(resolve_part "boot$ev_c") || continue
			ev_flags=$(part_flags "$ev_dev")
			ev_src="boot$ev_c"
		fi
		[ -n "$ev_flags" ] || continue
		ev_act=$(flags_and "$ev_flags" "$GPT_ACTIVE_BIT") || {
			EV_ERROR="cannot parse GPT flags for $ev_src: '$ev_flags'"
			return 0
		}
		ev_dead=$(flags_and "$ev_flags" "$GPT_UNBOOTABLE_BIT") || {
			EV_ERROR="cannot parse GPT flags for $ev_src: '$ev_flags'"
			return 0
		}
		ev_state="inactive"
		if [ "$ev_act" != 0 ] && [ "$ev_dead" = 0 ]; then
			ev_state="active"
			if [ -n "$ev_found_gpt" ]; then
				ev_two_active=1
			fi
			ev_found_gpt=$ev_c
		elif [ "$ev_act" != 0 ]; then
			ev_state="active+unbootable"
		fi
		EV_GPT_DETAIL="${EV_GPT_DETAIL}${EV_GPT_DETAIL:+; }boot$ev_c=$ev_flags ($ev_state)"
	done
	if [ "$ev_two_active" = 1 ]; then
		EV_ERROR="both boot_a and boot_b carry the GPT active attribute; refusing to guess the active slot"
		return 0
	fi
	EV_GPT_SLOT=$ev_found_gpt

	# androidboot.slot_suffix (bootconfig then cmdline/bootargs).
	ev_cmd_values=
	ev_cmd_sources=
	if [ -n "${DEV_DIR:-}" ]; then
		for ev_f in bootconfig cmdline; do
			[ -r "$DEV_DIR/$ev_f" ] || continue
			case $ev_f in
				bootconfig) ev_vals=$(slot_values_from_bootconfig "$DEV_DIR/$ev_f") ;;
				cmdline) ev_vals=$(slot_values_from_cmdline "$DEV_DIR/$ev_f") ;;
			esac
			[ -n "$ev_vals" ] || continue
			ev_cmd_values="$ev_cmd_values $ev_vals"
			ev_cmd_sources="${ev_cmd_sources}${ev_cmd_sources:+, }$DEV_DIR/$ev_f"
		done
	else
		for ev_f in /proc/bootconfig /proc/cmdline /proc/device-tree/chosen/bootargs; do
			[ -r "$ev_f" ] || continue
			case $ev_f in
				/proc/bootconfig) ev_vals=$(slot_values_from_bootconfig "$ev_f") ;;
				*) ev_vals=$(slot_values_from_cmdline "$ev_f") ;;
			esac
			[ -n "$ev_vals" ] || continue
			ev_cmd_values="$ev_cmd_values $ev_vals"
			ev_cmd_sources="${ev_cmd_sources}${ev_cmd_sources:+, }$ev_f"
		done
	fi
	ev_cmd_seen=
	set -f
	for ev_v in $ev_cmd_values; do
		if ! slot_claim_value "$ev_v"; then
			EV_ERROR="malformed androidboot.slot_suffix='$ev_v' (in $ev_cmd_sources)"
			break
		fi
		if [ -z "$ev_cmd_seen" ]; then
			ev_cmd_seen=$SLOT_CLAIM
		elif [ "$ev_cmd_seen" != "$SLOT_CLAIM" ]; then
			EV_ERROR="conflicting androidboot.slot_suffix values ($ev_cmd_seen vs $SLOT_CLAIM) in $ev_cmd_sources"
			break
		fi
	done
	set +f
	[ -z "$EV_ERROR" ] || return 0
	EV_CMDLINE_SLOT=$ev_cmd_seen
	[ -n "$ev_cmd_seen" ] && EV_CMDLINE_DETAIL="androidboot.slot_suffix=$ev_cmd_seen ($ev_cmd_sources)"

	# --dev-dir slot fixture, e.g. "$DEV_DIR/slot" containing _a.
	if [ -n "${DEV_DIR:-}" ] && [ -e "$DEV_DIR/slot" ]; then
		ev_raw=$(tr -d ' \t\r\n' < "$DEV_DIR/slot" 2>/dev/null)
		if slot_claim_value "$ev_raw"; then
			EV_SLOTFILE_SLOT=$SLOT_CLAIM
			EV_SLOTFILE_DETAIL="slot file=$SLOT_CLAIM ($DEV_DIR/slot)"
		else
			EV_ERROR="malformed slot file $DEV_DIR/slot: '$ev_raw' (expected _a or _b)"
			return 0
		fi
	fi
	return 0
}

# Resolve the active slot from collected evidence. Sets SLOT and SLOT_SOURCES.
# Refuses ambiguity/conflicts with exit code 2. Must be called after
# collect_slot_evidence (calls it if not yet collected).
resolve_slot() {
	[ "${EV_COLLECTED:-0}" = 1 ] || collect_slot_evidence
	[ -z "$EV_ERROR" ] || fail 2 "$EV_ERROR"

	rs_slot=
	rs_sources=
	for rs_pair in \
		"GPT:$EV_GPT_SLOT" \
		"cmdline:$EV_CMDLINE_SLOT" \
		"slot-file:$EV_SLOTFILE_SLOT" \
		"--slot:$EV_OPT_SLOT"; do
		rs_name=${rs_pair%%:*}
		rs_val=${rs_pair#*:}
		[ -n "$rs_val" ] || continue
		if [ -z "$rs_slot" ]; then
			rs_slot=$rs_val
			rs_sources=$rs_name
		elif [ "$rs_slot" != "$rs_val" ]; then
			fail 2 "slot evidence conflicts: $rs_sources says $rs_slot but $rs_name says $rs_val; refusing to guess (nothing written)"
		else
			rs_sources="$rs_sources+$rs_name"
		fi
	done
	if [ -z "$rs_slot" ]; then
		fail 2 "cannot determine the active boot slot: no GPT active bit on boot_a/boot_b, no androidboot.slot_suffix, and no --slot; refusing to guess (nothing written)"
	fi
	SLOT=$rs_slot
	SLOT_SOURCES=$rs_sources
	if [ "${SLOT_EVIDENCE_QUIET:-0}" != 1 ]; then
		[ -n "$EV_GPT_DETAIL" ] && log "slot evidence: gpt: $EV_GPT_DETAIL"
		[ -n "$EV_CMDLINE_DETAIL" ] && log "slot evidence: cmdline: $EV_CMDLINE_DETAIL"
		[ -n "$EV_SLOTFILE_DETAIL" ] && log "slot evidence: slot file: $EV_SLOTFILE_DETAIL"
	fi
	log "active slot: $SLOT (evidence: $SLOT_SOURCES)"
}

# Human-readable evidence lines for skyward-status.
slot_evidence_lines() {
	[ "${EV_COLLECTED:-0}" = 1 ] || collect_slot_evidence
	[ -n "$EV_GPT_DETAIL" ] && printf '  gpt: %s\n' "$EV_GPT_DETAIL" || printf '  gpt: no boot_a/boot_b partition flags readable\n'
	[ -n "$EV_CMDLINE_DETAIL" ] && printf '  cmdline: %s\n' "$EV_CMDLINE_DETAIL" || printf '  cmdline: no androidboot.slot_suffix\n'
	[ -n "$EV_SLOTFILE_DETAIL" ] && printf '  slot file: %s\n' "$EV_SLOTFILE_DETAIL"
	[ -n "${SLOT_OPT:-}" ] && printf '  --slot: %s\n' "$SLOT_OPT"
	[ -n "$EV_ERROR" ] && printf '  conflict/error: %s\n' "$EV_ERROR"
	return 0
}

# ---------------------------------------------------------------------------
# Minimal TOML reading for Skyward's /metadata/skyward/systems.toml.
#
# The file is generated by Skyward's toml crate: top-level scalars first,
# then [store], [saved], [system] (with [system.root], [system.set]) and
# optionally [written] and [switching]. Reading by section/key line is
# enough for the fields the switch scripts check, and leaves every other byte
# (including keys added for vendor_boot) untouched.

# toml_get_top <file> <key>: value of a top-level string key before any table.
toml_get_top() {
	tg_file=$1
	tg_key=$2
	[ -r "$tg_file" ] || return 0
	awk -v key="$tg_key" '
		/^[ \t]*\[/ { exit }
		$0 ~ "^[ \t]*" key "[ \t]*=" {
			line = $0
			sub(/^[^=]*=[ \t]*/, "", line)
			sub(/[ \t\r]*$/, "", line)
			sub(/[ \t]+#.*$/, "", line)
			gsub(/^"|"$/, "", line)
			gsub(/^'\''|'\''$/, "", line)
			print line
			exit
		}
	' "$tg_file"
}

# toml_get_section <file> <section> <key>: value of key inside [section].
# Matches the section header exactly (so "system" does not match
# [system.root]).
toml_get_section() {
	tg_file=$1
	tg_sec=$2
	tg_key=$3
	[ -r "$tg_file" ] || return 0
	awk -v sec="$tg_sec" -v key="$tg_key" '
		/^[ \t]*\[/ {
			hdr = $0
			sub(/^[ \t]*\[+/, "", hdr)
			sub(/\].*$/, "", hdr)
			gsub(/[ \t]/, "", hdr)
			insec = (hdr == sec)
			next
		}
		insec && $0 ~ "^[ \t]*" key "[ \t]*=" {
			line = $0
			sub(/^[^=]*=[ \t]*/, "", line)
			sub(/[ \t\r]*$/, "", line)
			sub(/[ \t]+#.*$/, "", line)
			gsub(/^"|"$/, "", line)
			gsub(/^'\''|'\''$/, "", line)
			print line
			exit
		}
	' "$tg_file"
}

# toml_has_section <file> <section>
toml_has_section() {
	[ -r "$1" ] || return 1
	awk -v sec="$2" '
		/^[ \t]*\[/ {
			hdr = $0
			sub(/^[ \t]*\[+/, "", hdr)
			sub(/\].*$/, "", hdr)
			gsub(/[ \t]/, "", hdr)
			if (hdr == sec) { found = 1; exit }
		}
		END { exit found ? 0 : 1 }
	' "$1"
}

# toml_clear_switch_state <in> <out>: copy <in> to <out> dropping top-level
# occupied and the [written] / [switching] tables, preserving everything else
# (store, saved, system and any vendor_boot extensions) byte for byte.
# Prints "changed" or "unchanged" on stdout; returns non-zero on failure.
toml_clear_switch_state() {
	tc_in=$1
	tc_out=$2
	[ -r "$tc_in" ] || return 1
	tc_tmp="$tc_out.awk.$$"
	if ! awk -v report="$tc_tmp.report" '
		BEGIN { skip = 0; changed = 0; insec = 0 }
		/^[ \t]*\[/ {
			hdr = $0
			sub(/^[ \t]*\[+/, "", hdr)
			sub(/\].*$/, "", hdr)
			gsub(/[ \t]/, "", hdr)
			if (hdr == "written" || hdr == "switching" ||
			    hdr ~ /^(written|switching)\./) {
				skip = 1
				changed = 1
				next
			}
			skip = 0
			insec = 1
			print
			next
		}
		skip { next }
		!insec && /^[ \t]*occupied[ \t]*=/ { changed = 1; next }
		!insec && /^[ \t]*(written|switching)[ \t]*=/ { changed = 1; next }
		!insec && /^[ \t]*(written|switching)\.[A-Za-z0-9_-]+[ \t]*=/ { changed = 1; next }
		{ print }
		END { print (changed ? "changed" : "unchanged") > report }
	' "$tc_in" > "$tc_tmp"; then
		rm -f "$tc_tmp" "$tc_tmp.report" 2>/dev/null
		return 1
	fi
	tc_state=unchanged
	[ -r "$tc_tmp.report" ] && tc_state=$(cat "$tc_tmp.report" 2>/dev/null)
	rm -f "$tc_tmp.report" 2>/dev/null
	[ -n "$tc_state" ] || tc_state=unchanged
	# Ensure the result ends in a newline and has no leftover temp marker.
	if [ -s "$tc_tmp" ] && [ "$(tail -c 1 "$tc_tmp" 2>/dev/null | od -An -tu1 2>/dev/null | tr -d '[:space:]')" != 10 ]; then
		printf '\n' >> "$tc_tmp"
	fi
	mv -f "$tc_tmp" "$tc_out" || {
		rm -f "$tc_tmp" 2>/dev/null
		return 1
	}
	printf '%s\n' "$tc_state"
}

# ---------------------------------------------------------------------------
# /metadata mount handling
#
# Metadata is f2fs, normally not mounted on Debian. A --metadata-dir wins
# (tests); --dev-dir defaults to $DEV_DIR/metadata; otherwise /metadata is
# used, mounted read-write (or read-only for status) when it is not mounted.
# Mount failure is never fatal: callers warn and continue.

METADATA_ROOT=
METADATA_OWN_MOUNT=0
METADATA_ERROR=
METADATA_MOUNTED_AT=
# What the last metadata_root call found: a partition (or an explicit
# override) and, when it could not be used, why. Callers that only treat
# "no metadata partition on this device" as a fallback (skyward-to-android's
# automatic store detection) can tell that apart from an unreadable state.
METADATA_FOUND=0
METADATA_FAILURE=none
METADATA_DEVICE=

metadata_root() {
	METADATA_ERROR=
	METADATA_FOUND=0
	METADATA_FAILURE=none
	METADATA_ROOT=
	METADATA_DEVICE=
	if [ -n "${METADATA_DIR:-}" ]; then
		METADATA_ROOT=$METADATA_DIR
		METADATA_FOUND=1
		return 0
	fi
	if [ -n "${DEV_DIR:-}" ]; then
		METADATA_ROOT=$DEV_DIR/metadata
		METADATA_FOUND=1
		return 0
	fi
	if grep -qs ' /metadata ' /proc/mounts; then
		METADATA_ROOT=/metadata
		METADATA_FOUND=1
		return 0
	fi
	if [ "${METADATA_NO_MOUNT:-0}" = 1 ]; then
		METADATA_FAILURE=no-mount
		return 1
	fi
	mr_dev=$(resolve_part metadata) || {
		METADATA_FAILURE=no-partition
		METADATA_ERROR="no metadata partition found"
		return 1
	}
	METADATA_FOUND=1
	METADATA_DEVICE=$mr_dev
	mr_point=${METADATA_MOUNTPOINT:-/metadata}
	mkdir -p "$mr_point" 2>/dev/null || {
		METADATA_FAILURE=mkdir
		METADATA_ERROR="cannot create $mr_point"
		return 1
	}
	if mr_out=$(mount -t f2fs -o "${METADATA_MOUNT_OPTS:-rw}" "$mr_dev" "$mr_point" 2>&1); then
		METADATA_ROOT=$mr_point
		METADATA_OWN_MOUNT=1
		METADATA_MOUNTED_AT=$mr_point
		return 0
	fi
	# f2fs is what Skyward formats metadata with; if a device uses another
	# filesystem, let mount probe it before giving up.
	if mr_out2=$(mount -o "${METADATA_MOUNT_OPTS:-rw}" "$mr_dev" "$mr_point" 2>&1); then
		METADATA_ROOT=$mr_point
		METADATA_OWN_MOUNT=1
		METADATA_MOUNTED_AT=$mr_point
		return 0
	fi
	METADATA_FAILURE=mount
	METADATA_ERROR=$mr_out
	[ "$mr_point" = /metadata ] || rmdir "$mr_point" 2>/dev/null || true
	return 1
}

metadata_state_path() {
	[ -n "$METADATA_ROOT" ] || return 1
	printf '%s/skyward/systems.toml\n' "$METADATA_ROOT"
}

# Ensure an already mounted /metadata is read-write for the direct restore.
# 1.1.2: the actual restore mounts /metadata rw from the start; this also
# covers a /metadata that was already mounted read-only (e.g. by the user or
# fstab). Returns non-zero if it is still read-only, so the caller can stop
# instead of silently leaving Skyward's "other system starts" state behind.
# Ignored for tests and explicit --metadata-dir/--dev-dir.
metadata_ensure_rw() {
	[ -z "${DEV_DIR:-}" ] && [ -z "${METADATA_DIR:-}" ] || return 0
	[ "$METADATA_ROOT" = /metadata ] || return 0
	mr_opts=$(awk '$2 == "/metadata" { print $4; exit }' /proc/mounts 2>/dev/null)
	case ",$mr_opts," in
		*,ro,*) ;;
		*) return 0 ;;
	esac
	if mount -o remount,rw /metadata 2>/dev/null; then
		mr_opts=$(awk '$2 == "/metadata" { print $4; exit }' /proc/mounts 2>/dev/null)
		case ",$mr_opts," in *,ro,*) ;; *) return 0 ;; esac
	fi
	if mount -t f2fs -o remount,rw /metadata 2>/dev/null; then
		mr_opts=$(awk '$2 == "/metadata" { print $4; exit }' /proc/mounts 2>/dev/null)
		case ",$mr_opts," in *,ro,*) ;; *) return 0 ;; esac
	fi
	# Last resort for a mount this script owns: unmount and mount rw anew.
	if [ "${METADATA_OWN_MOUNT:-0}" = 1 ] && [ -n "${METADATA_DEVICE:-}" ]; then
		umount /metadata 2>/dev/null || return 1
		if mount -t f2fs -o rw "$METADATA_DEVICE" /metadata 2>/dev/null ||
		   mount -o rw "$METADATA_DEVICE" /metadata 2>/dev/null; then
			METADATA_OWN_MOUNT=1
			METADATA_MOUNTED_AT=/metadata
			return 0
		fi
	fi
	return 1
}

metadata_cleanup() {
	if [ "$METADATA_OWN_MOUNT" = 1 ]; then
		sync 2>/dev/null || true
		umount "$METADATA_MOUNTED_AT" 2>/dev/null || umount -l "$METADATA_MOUNTED_AT" 2>/dev/null || true
		if [ -n "$METADATA_MOUNTED_AT" ] && [ "$METADATA_MOUNTED_AT" != /metadata ]; then
			rmdir "$METADATA_MOUNTED_AT" 2>/dev/null || true
		fi
		METADATA_OWN_MOUNT=0
		METADATA_MOUNTED_AT=
	fi
}

# ---------------------------------------------------------------------------
# Bootloader control block (misc)

# Print a NUL-terminated BCB text field (newlines preserved) from a file.
# bcb_field <file> <offset> <length>
bcb_field() {
	dd if="$1" bs=1 skip="$2" count="$3" 2>/dev/null |
		tr '\0' '\n' | awk 'NF == 0 { exit } { print }'
}

# Same field, with bytes outside printable ASCII/newline shown as '.', for
# display only (a stale or unknown BCB can hold arbitrary bytes).
bcb_field_display() {
	bcb_field "$1" "$2" "$3" | tr -c '[:print:]\n' '.'
}

# Copy the first 2048 bytes of <misc> into <out>; 0 on success. Fails when
# the node is missing, unreadable, smaller than a BCB, or the read is short.
bcb_peek_into() {
	bp_misc=$1
	bp_out=$2
	[ -e "$bp_misc" ] || return 1
	[ -r "$bp_misc" ] || return 1
	bp_size=$(file_size "$bp_misc" 2>/dev/null) || return 1
	[ -n "$bp_size" ] && [ "$bp_size" -ge "$BCB_SIZE" ] || return 1
	dd if="$bp_misc" of="$bp_out" bs="$BCB_SIZE" count=1 2>/dev/null || return 1
	[ "$(file_size "$bp_out" 2>/dev/null)" = "$BCB_SIZE" ] || return 1
	return 0
}

# Build the 2048-byte BCB image <out> from the current 2048 bytes in <pre>,
# replacing only command (0..32) and recovery (64..832). Status, stage and
# reserved bytes are preserved from <pre>, and bytes after 2048 are never
# touched by the caller. Returns non-zero if the fields do not fit.
# bcb_build_expected <pre> <out> <command> <message>
bcb_build_expected() {
	be_pre=$1
	be_out=$2
	be_cmd=$3
	be_msg=$4
	[ -f "$be_pre" ] || return 1
	case $be_cmd in
		*'
'*) return 1 ;;
	esac
	[ "${#be_cmd}" -lt "$BCB_COMMAND_LEN" ] || return 1
	[ "${#be_msg}" -lt "$BCB_RECOVERY_LEN" ] || return 1
	cp "$be_pre" "$be_out" || return 1
	if ! dd if=/dev/zero of="$be_out" bs=1 seek="$BCB_COMMAND_OFFSET" \
		count="$BCB_COMMAND_LEN" conv=notrunc 2>/dev/null ||
		! printf '%s' "$be_cmd" | dd of="$be_out" bs=1 seek="$BCB_COMMAND_OFFSET" \
			conv=notrunc 2>/dev/null ||
		! dd if=/dev/zero of="$be_out" bs=1 seek="$BCB_RECOVERY_OFFSET" \
			count="$BCB_RECOVERY_LEN" conv=notrunc 2>/dev/null ||
		! printf '%s' "$be_msg" | dd of="$be_out" bs=1 seek="$BCB_RECOVERY_OFFSET" \
			conv=notrunc 2>/dev/null; then
		return 1
	fi
	[ "$(file_size "$be_out")" = "$BCB_SIZE" ] || return 1
	return 0
}

# ---------------------------------------------------------------------------
# Reboot
#
# Plain `systemctl reboot` (or `reboot -f`) by default. REBOOT_ARGUMENT, when
# set via an explicit flag, adds --reboot-argument=... to systemctl. With
# --dev-dir nothing is rebooted unless SKYWARD_REBOOT_CMD is set (used by the
# tests to observe the reboot request without touching the host).
reboot_now() {
	rn_label=${1:-}
	if [ "${DRY_RUN:-0}" = 1 ]; then
		log "dry-run: would reboot${rn_label:+ ($rn_label)}"
		return 0
	fi
	if [ "${NO_REBOOT:-0}" = 1 ]; then
		log "not rebooting (--no-reboot)${rn_label:+; $rn_label}"
		return 0
	fi
	if [ -n "${SKYWARD_REBOOT_CMD:-}" ]; then
		log "rebooting via SKYWARD_REBOOT_CMD: $SKYWARD_REBOOT_CMD"
		if sh -c "$SKYWARD_REBOOT_CMD"; then
			return 0
		fi
		rn_rc=$?
		warn "SKYWARD_REBOOT_CMD failed (exit $rn_rc)"
		return 1
	fi
	if [ -n "${DEV_DIR:-}" ]; then
		log "dev-dir: reboot suppressed (host safety)"
		return 0
	fi
	sync 2>/dev/null || true
	if command -v systemctl >/dev/null 2>&1; then
		if [ -n "${REBOOT_ARGUMENT:-}" ]; then
			log "rebooting: systemctl reboot --reboot-argument=$REBOOT_ARGUMENT"
			if systemctl reboot --reboot-argument="$REBOOT_ARGUMENT"; then
				return 0
			fi
			warn "systemctl reboot --reboot-argument failed; trying plain systemctl reboot"
		else
			log "rebooting: systemctl reboot"
			if systemctl reboot; then
				return 0
			fi
			warn "systemctl reboot failed; trying reboot -f"
		fi
	fi
	if command -v reboot >/dev/null 2>&1; then
		log "rebooting: reboot -f"
		if reboot -f; then
			return 0
		fi
	fi
	warn "could not reboot automatically; reboot manually"
	return 1
}

# ---------------------------------------------------------------------------
# Environment helpers

# Serialize mutating switch runs on a real device with an advisory flock.
# --dev-dir runs unprivileged against fixtures and does not touch the host.
acquire_switch_lock() {
	[ -z "${DEV_DIR:-}" ] || return 0
	# A dry run reads only: keep it free of lock-file writes and of any
	# contention with an actual switch it is only inspecting.
	[ "${DRY_RUN:-0}" != 1 ] || return 0
	command -v flock >/dev/null 2>&1 || {
		warn "flock not found; continuing without a switch lock"
		return 0
	}
	asl_lock=/run/lock/skyward-dualboot.lock
	[ -d /run/lock ] || asl_lock=/tmp/skyward-dualboot.lock
	if ! ( : >> "$asl_lock" ) 2>/dev/null; then
		warn "cannot open lock file $asl_lock; continuing without a switch lock"
		return 0
	fi
	exec 9>"$asl_lock"
	flock -n 9 || fail 1 "another skyward switch is already running (lock $asl_lock); nothing was written"
}

# True when --dev-dir is active: fixtures only, never real partitions.
is_dev_dir() { [ -n "${DEV_DIR:-}" ]; }

# Refuse to touch real partitions/state as a non-root user. --dev-dir runs
# unprivileged against plain files.
require_root_unless_dev_dir() {
	if [ -z "${DEV_DIR:-}" ] && [ "$(id -u)" != 0 ]; then
		fail 1 "must run as root${1:+ ($1)}; use sudo, or --dev-dir DIR for file fixtures"
	fi
}

# Default Android image directory: --from wins; then the installed location;
# then the script-adjacent checkout copy for host runs. Prints nothing if none.
android_image_dir_default() {
	if [ -n "${SCRIPT_DIR:-}" ]; then
		aid_here=$SCRIPT_DIR
	else
		aid_here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
	fi
	if [ -d "$ANDROID_IMAGE_DIR_INSTALLED" ]; then
		printf '%s\n' "$ANDROID_IMAGE_DIR_INSTALLED"
	elif [ -d "$aid_here/$ANDROID_IMAGE_DIR_LOCAL" ]; then
		printf '%s\n' "$aid_here/$ANDROID_IMAGE_DIR_LOCAL"
	else
		return 1
	fi
}

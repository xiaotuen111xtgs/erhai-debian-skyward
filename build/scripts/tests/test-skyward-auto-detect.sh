#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for automatic detection of the Android boot set Skyward recovery
# saves in its userdata store: store extraction, userdata resolution, legacy
# stores, custom overlays, strict fallback policy and corrupt/stale stores.
# Everything runs on plain files under a temporary --dev-dir; no partition,
# /metadata, /dev, /var/log or reboot path on the host is touched.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work autodetect

state_rel=metadata/skyward/systems.toml

# A copy of the scripts with a small bundled android-backup next to them, so a
# bundled fallback never reaches the real 100 MiB images in build/scripts.
inst=$work/installed
mkdir -p "$inst" || exit 1
cp "$SWITCH" "$STORE_EXTRACT" "$SCRIPTS_DIR/skyward-switch-common.sh" "$inst/" || exit 1
cp -R "$backup" "$inst/android-backup" || exit 1
INST_SWITCH=$inst/skyward-to-android
chmod +x "$INST_SWITCH" "$inst/skyward-store-extract"

backup_boot=$(sum "$backup/boot.img")
backup_init=$(sum "$backup/init_boot.img")
backup_vendor=$(sum "$backup/vendor_boot.img")
backup_dtbo=$(sum "$backup/dtbo.img")

# Fixture builder: partitions and a synthetic Skyward userdata store + state.
# Usage: python3 "$work/mkstore.py" DIR [options]
cat > "$work/mkstore.py" <<'PY'
import argparse, hashlib, shutil
from pathlib import Path

BS, IS, VS, DS = 256 * 1024, 64 * 1024, 256 * 1024, 32 * 1024
DEFAULT_AREA_ID = "00112233445566778899aabbccddeeff"


def part_bytes(marker, size, mod):
    return (marker + bytes((i % mod) + 1 for i in range(size)))[:size]


def build(root, *, slot="_a", entry=0, extents="single", legacy=False, saved=True,
          occupied="_a", corrupt=None, store_sizes=None, state_vendor=None,
          no_userdata=False, partition="userdata", saved_entry=None,
          state_saved_entry=None):
    root = Path(root)
    if root.exists():
        shutil.rmtree(root)
    root.mkdir(parents=True)
    for s in ("_a", "_b"):
        for n, sz, marker, mod in (
            ("boot", BS, b"DEBIAN-boot", 251),
            ("init_boot", IS, b"DEBIAN-init", 241),
            ("vendor_boot", VS, b"DEBIAN-vendor", 239),
            ("dtbo", DS, b"DEBIAN-dtbo", 233),
        ):
            (root / f"{n}{s}").write_bytes(part_bytes(marker, sz, mod))
    (root / "slot").write_text(slot + "\n")

    sb, si, sv = store_sizes or (BS, IS, VS)
    sb = BS if sb is None else sb
    si = IS if si is None else si
    sv = VS if sv is None else sv
    if legacy:
        sv = 0
    boot = part_bytes(b"ANDROID!STOREBOOT!", sb, 191)
    init = part_bytes(b"ANDROID!STOREINIT!", si, 181)
    vendor = part_bytes(b"VNDRBOOTSTOREVNDR", sv, 179) if sv else b""
    imgs = [("boot", boot), ("init_boot", init)]
    if sv:
        imgs.append(("vendor_boot", vendor))
    entry_size = sum(len(x[1]) for x in imgs)
    area_off = 1 << 20
    store_size = 4096 + 3 * entry_size
    aid = bytes.fromhex(DEFAULT_AREA_ID)

    def header():
        h = bytearray(4096)
        h[:16] = b"SKYWARD AREA\x00\x00\x00\x01"
        h[16:32] = aid
        h[32:40] = store_size.to_bytes(8, "little")
        return h

    logical = bytearray(store_size)
    logical[:4096] = header()
    at = 4096 + entry * entry_size
    for _, img in imgs:
        logical[at:at + len(img)] = img
        at += len(img)

    if extents == "split":
        first = min(8192, store_size)
        rest = store_size - first
        off2 = 64 << 20
        data = bytearray(max(area_off + first, off2 + rest) + 4096)
        data[area_off:area_off + first] = logical[:first]
        data[off2:off2 + rest] = logical[first:]
        extents_val = [[area_off, first], [off2, rest]]
    else:
        data = bytearray(area_off + store_size + 4096)
        data[area_off:area_off + store_size] = logical
        extents_val = [[area_off, store_size]]

    if corrupt == "magic":
        data[area_off:area_off + 8] = b"BADMAGIC"
    elif corrupt == "id":
        data[area_off + 16:area_off + 32] = b"\xff" * 16
    elif corrupt == "hash":
        data[area_off + 4096 + entry * entry_size] ^= 0x01
    (root / "userdata").write_bytes(data)

    (root / "metadata" / "skyward").mkdir(parents=True)
    st = []
    if occupied:
        st.append(f'occupied = "{occupied}"\n')
    st.append(f"[store]\nboot = {sb}\ninit_boot = {si}\n")
    if sv:
        st.append(f"vendor_boot = {sv}\n")
    st.append(
        f'\n[store.area]\npartition = "{partition}"\nfile = "/data/skyward/systems/store"\n'
        f'id = "{DEFAULT_AREA_ID}"\nsize = {store_size}\nextents = {extents_val}\n\n'
    )
    entry_val = entry if saved_entry is None else saved_entry
    if saved:
        st.append(f"[saved]\nentry = {entry_val}\nboot = \"{hashlib.sha256(boot).hexdigest()}\"\n")
        st.append(f'init_boot = "{hashlib.sha256(init).hexdigest()}"\n')
        if sv:
            st.append(f'vendor_boot = "{hashlib.sha256(vendor).hexdigest()}"\n')
        st.append("\n")
    current_vendor = hashlib.sha256((root / "vendor_boot_a").read_bytes()).hexdigest()
    current_dtbo = hashlib.sha256((root / "dtbo_a").read_bytes()).hexdigest()
    st.append(
        "[system]\nid = \"debian\"\nname = \"Debian 13\"\nversion = \"13\"\n"
        "filesystem = \"ext4\"\ninit = \"/sbin/init\"\n"
        f'vendor_boot = "{state_vendor or current_vendor}"\ndtbo = "{current_dtbo}"\n\n'
    )
    sys_entry = 2 if state_saved_entry is None else state_saved_entry
    st.append(
        f'[system.set]\nentry = {sys_entry}\nboot = "aaaa"\ninit_boot = "bbbb"\nvendor_boot = "cccc"\n\n'
        '[written]\nboot = "aaaa"\ninit_boot = "bbbb"\nvendor_boot = "cccc"\n'
    )
    (root / "metadata" / "skyward" / "systems.toml").write_text("".join(st))
    if no_userdata:
        (root / "userdata").unlink()
    # Expected images for tests (hashes of what the store actually holds).
    exp = [
        f"STORE_BOOT_SHA={hashlib.sha256(boot).hexdigest()}",
        f"STORE_INIT_SHA={hashlib.sha256(init).hexdigest()}",
        f"STORE_VENDOR_SHA={hashlib.sha256(vendor).hexdigest() if sv else ''}",
        f"STORE_ENTRY_SIZE={entry_size}",
    ]
    (root / "expected.env").write_text("\n".join(exp) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("--slot", default="_a")
    ap.add_argument("--entry", type=int, default=0)
    ap.add_argument("--extents", default="single", choices=("single", "split"))
    ap.add_argument("--legacy", action="store_true")
    ap.add_argument("--no-saved", action="store_true")
    ap.add_argument("--corrupt", choices=("magic", "id", "hash"))
    ap.add_argument("--store-boot", type=int)
    ap.add_argument("--store-init", type=int)
    ap.add_argument("--store-vendor", type=int)
    ap.add_argument("--state-vendor")
    ap.add_argument("--no-userdata", action="store_true")
    ap.add_argument("--partition", default="userdata")
    ap.add_argument("--saved-entry", type=int)
    ap.add_argument("--state-saved-entry", type=int)
    a = ap.parse_args()
    build(
        a.root, slot=a.slot, entry=a.entry, extents=a.extents, legacy=a.legacy,
        saved=not a.no_saved, corrupt=a.corrupt,
        store_sizes=(a.store_boot, a.store_init, a.store_vendor),
        state_vendor=a.state_vendor, no_userdata=a.no_userdata,
        partition=a.partition, saved_entry=a.saved_entry,
        state_saved_entry=a.state_saved_entry,
    )


if __name__ == "__main__":
    main()
PY

mkstore() { # <name> [mkstore options...]
	mk_name=$1
	shift
	python3 "$work/mkstore.py" "$work/$mk_name" "$@" || exit 1
}

load_expected() { # <fixture-dir>
	STORE_BOOT_SHA=
	STORE_INIT_SHA=
	STORE_VENDOR_SHA=
	. "$1/expected.env"
}

run_auto() { # <installed-switch> <dev-dir> [args...]
	ra_sw=$1
	ra_dev=$2
	shift 2
	reset_calls
	run "$ra_sw" --dev-dir "$ra_dev" --no-reboot --log-file "$work/auto.log" "$@"
}

printf '\n== skyward-store-extract: resolution, validation, legacy ==\n'

mkstore st-extract
load_expected "$work/st-extract"
out=$work/extracted
run "$STORE_EXTRACT" --state "$work/st-extract/$state_rel" --userdata "$work/st-extract/userdata" --out "$out"
check_rc "extract: succeeds" 0
check "extract: boot.img hash" "$(sum "$out/boot.img")" "$STORE_BOOT_SHA"
check "extract: init_boot.img hash" "$(sum "$out/init_boot.img")" "$STORE_INIT_SHA"
check "extract: vendor_boot.img hash" "$(sum "$out/vendor_boot.img")" "$STORE_VENDOR_SHA"
check "extract: manifest verifies" "$( (cd "$out" && sha256sum -c SHA256SUMS >/dev/null 2>&1) && printf yes || printf no)" "yes"

# Debian-like block tree: no /dev/block/by-name, but /dev/disk/by-partlabel.
fake=$work/fake-root
mkdir -p "$fake/dev/disk/by-partlabel" "$fake/sys/class/block/sda15" || exit 1
ln -s "$work/st-extract/userdata" "$fake/dev/sda15"
ln -s ../../sda15 "$fake/dev/disk/by-partlabel/userdata"
printf 'DEVTYPE=partition\nPARTNAME=userdata\n' > "$fake/sys/class/block/sda15/uevent"
run "$STORE_EXTRACT" --state "$work/st-extract/$state_rel" --dev-root "$fake/dev" --sys-root "$fake/sys" --out "$work/extracted-by-label"
check_rc "resolve: by-partlabel works" 0
check "resolve: same boot image" "$(sum "$work/extracted-by-label/boot.img")" "$STORE_BOOT_SHA"

rm -f "$fake/dev/disk/by-partlabel/userdata"
run "$STORE_EXTRACT" --state "$work/st-extract/$state_rel" --dev-root "$fake/dev" --sys-root "$fake/sys" --out "$work/extracted-by-sysfs"
check_rc "resolve: sysfs PARTNAME works without by-name" 0
check "resolve: same init_boot image" "$(sum "$work/extracted-by-sysfs/init_boot.img")" "$STORE_INIT_SHA"

# A state whose extents point past the end of the userdata image is refused.
mkstore st-short-userdata
cp "$work/st-short-userdata/userdata" "$work/userdata-truncated"
truncate -s $(( (1024 * 1024) + 4096 )) "$work/userdata-truncated" 2>/dev/null ||
	dd if=/dev/zero of="$work/userdata-truncated" bs=4096 count=257 2>/dev/null
run "$STORE_EXTRACT" --state "$work/st-short-userdata/$state_rel" --userdata "$work/userdata-truncated" --out "$work/out-truncated"
check_rc "extract: extents past device refused" 3
out_contains "extract: explains extents past device" "run past the end"

# Area id mismatch (stale state pointing at another Skyward area) is refused.
mkstore st-bad-id --corrupt id
run "$STORE_EXTRACT" --state "$work/st-bad-id/$state_rel" --userdata "$work/st-bad-id/userdata" --out "$work/out-bad-id"
check_rc "extract: area id mismatch refused" 3
out_contains "extract: explains area id mismatch" "header id does not match"

# saved.entry pointing at the second system's entry is refused.
mkstore st-saved-other --saved-entry 2 --state-saved-entry 2
run "$STORE_EXTRACT" --state "$work/st-saved-other/$state_rel" --userdata "$work/st-saved-other/userdata" --out "$work/out-saved-other"
check_rc "extract: saved entry = other system refused" 2
out_contains "extract: explains saved entry conflict" "second system's entry"

# Legacy store: no vendor_boot key; only boot + init_boot are extracted.
mkstore st-legacy --legacy
load_expected "$work/st-legacy"
run "$STORE_EXTRACT" --state "$work/st-legacy/$state_rel" --userdata "$work/st-legacy/userdata" --out "$work/extracted-legacy"
check_rc "extract legacy: succeeds" 0
check "extract legacy: boot present" "$(sum "$work/extracted-legacy/boot.img")" "$STORE_BOOT_SHA"
check "extract legacy: init_boot present" "$(sum "$work/extracted-legacy/init_boot.img")" "$STORE_INIT_SHA"
check "extract legacy: no vendor_boot.img" "$([ -e "$work/extracted-legacy/vendor_boot.img" ] && printf yes || printf no)" "no"
out_contains "extract legacy: says no vendor_boot saved" "legacy"
check_no_host_calls "extract: no host-mutating commands"

printf '\n== auto-detection: Skyward saved set is the default source ==\n'

mkstore auto-ok
load_expected "$work/auto-ok"
boot_before=$(sum "$work/auto-ok/boot_a")
dtbo_before=$(sum "$work/auto-ok/dtbo_a")
run_auto "$INST_SWITCH" "$work/auto-ok" --dry-run
check_rc "auto dry-run: succeeds" 0
out_contains "auto dry-run: reports Skyward store source" "Skyward saved in its store"
out_contains "auto dry-run: would write boot_a" "plan: boot_a <- boot.img"
check "auto dry-run: boot_a unchanged" "$(sum "$work/auto-ok/boot_a")" "$boot_before"
check "auto dry-run: dtbo unchanged" "$(sum "$work/auto-ok/dtbo_a")" "$dtbo_before"
check_no_host_calls "auto dry-run: no host-mutating commands"

run_auto "$INST_SWITCH" "$work/auto-ok"
check_rc "auto: succeeds" 0
out_contains "auto: reports Skyward store source" "using the Android boot set Skyward saved in its store"
check "auto: boot_a from Skyward store" "$(sum "$work/auto-ok/boot_a")" "$STORE_BOOT_SHA"
check "auto: init_boot_a from Skyward store" "$(sum "$work/auto-ok/init_boot_a")" "$STORE_INIT_SHA"
check "auto: vendor_boot_a from Skyward store" "$(sum "$work/auto-ok/vendor_boot_a")" "$STORE_VENDOR_SHA"
check "auto: dtbo_a untouched (not in store)" "$(sum "$work/auto-ok/dtbo_a")" "$dtbo_before"
check "auto: boot_a is not the bundled stock boot" "$([ "$(sum "$work/auto-ok/boot_a")" != "$backup_boot" ] && printf yes || printf no)" "yes"
check "auto: state cleared" "$(grep -c 'occupied =' "$work/auto-ok/$state_rel")" "0"
file_contains "auto: saved hashes preserved" "$work/auto-ok/$state_rel" "$STORE_BOOT_SHA"
file_contains "auto: store preserved" "$work/auto-ok/$state_rel" '[store]'
check_no_host_calls "auto: no host-mutating commands"

# entry 1 and a fragmented (two-extent) store area.
mkstore auto-split --entry 1 --extents split
load_expected "$work/auto-split"
run_auto "$INST_SWITCH" "$work/auto-split"
check_rc "split extents/entry 1: succeeds" 0
out_contains "split extents/entry 1: reports entry 1" "entry 1"
check "split extents/entry 1: boot_a from store" "$(sum "$work/auto-split/boot_a")" "$STORE_BOOT_SHA"
check "split extents/entry 1: init_boot_a from store" "$(sum "$work/auto-split/init_boot_a")" "$STORE_INIT_SHA"
check "split extents/entry 1: vendor_boot_a from store" "$(sum "$work/auto-split/vendor_boot_a")" "$STORE_VENDOR_SHA"
check_no_host_calls "split extents/entry 1: no host-mutating commands"

printf '\n== auto-detection: bundled fallback only when Skyward has no saved set ==\n'

mkstore auto-nosaved --no-saved
run_auto "$INST_SWITCH" "$work/auto-nosaved"
check_rc "no [saved]: falls back to bundled" 0
out_contains "no [saved]: explains fallback" "no Skyward saved Android boot set"
out_contains "no [saved]: uses bundled set" "bundled stock fallback"
check "no [saved]: boot_a from bundled set" "$(sum "$work/auto-nosaved/boot_a")" "$backup_boot"
check "no [saved]: init_boot_a from bundled set" "$(sum "$work/auto-nosaved/init_boot_a")" "$backup_init"
check_no_host_calls "no [saved]: no host-mutating commands"

dev=$work/dev-no-metadata
make_dev "$dev" _a
run_auto "$INST_SWITCH" "$dev"
check_rc "no metadata: falls back to bundled" 0
out_contains "no metadata: explains fallback" "no Skyward saved Android boot set"
check "no metadata: boot_a from bundled set" "$(sum "$dev/boot_a")" "$backup_boot"
check_no_host_calls "no metadata: no host-mutating commands"

printf '\n== auto-detection: advertised but unusable saved sets are refused ==\n'

for c in magic id hash; do
	mkstore "auto-bad-$c" --corrupt "$c"
	dev=$work/auto-bad-$c
	before=$(dev_parts_sha "$dev")
	run_auto "$INST_SWITCH" "$dev"
	check_rc "corrupt store ($c): refused" 3
	out_contains "corrupt store ($c): names the store/extract failure" "Skyward"
	out_contains "corrupt store ($c): refuses bundled fallback" "refusing to fall back"
	check "corrupt store ($c): nothing written" "$(dev_parts_sha "$dev")" "$before"
	check_no_host_calls "corrupt store ($c): no host-mutating commands"
done

# --from-store also refuses, with the extractor's reason.
dev=$work/auto-bad-magic
before=$(dev_parts_sha "$dev")
run_auto "$INST_SWITCH" "$dev" --from-store
check_rc "--from-store corrupt: refused" 3
out_contains "--from-store corrupt: reports saved set extraction" "could not extract Skyward's saved Android boot set"
check "--from-store corrupt: nothing written" "$(dev_parts_sha "$dev")" "$before"

# Missing userdata fixture with an advertised saved set: refuse, unless the
# explicit escape hatches are used.
mkstore auto-no-userdata --no-userdata
before=$(dev_parts_sha "$work/auto-no-userdata")
run_auto "$INST_SWITCH" "$work/auto-no-userdata"
check_rc "missing userdata: refused" 3
out_contains "missing userdata: refuses bundled fallback" "refusing to fall back"
check "missing userdata: nothing written" "$(dev_parts_sha "$work/auto-no-userdata")" "$before"

mkstore auto-allow-bundled --no-userdata
run_auto "$INST_SWITCH" "$work/auto-allow-bundled" --allow-bundled
check_rc "--allow-bundled: falls back" 0
out_contains "--allow-bundled: says saved set unavailable" "saved Android boot set unavailable"
out_contains "--allow-bundled: uses bundled set" "bundled stock fallback"
check "--allow-bundled: boot_a from bundled set" "$(sum "$work/auto-allow-bundled/boot_a")" "$backup_boot"

mkstore auto-no-store --corrupt hash
run_auto "$INST_SWITCH" "$work/auto-no-store" --no-store
check_rc "--no-store: skips broken store" 0
out_contains "--no-store: says skipped" "Skyward store detection skipped"
check "--no-store: boot_a from bundled set" "$(sum "$work/auto-no-store/boot_a")" "$backup_boot"

# Skyward state records a smaller store partition than the real partition:
# whole-partition saves must not be zero-padded to hide a stale store.
mkstore auto-short-store --store-boot 131072
before=$(dev_parts_sha "$work/auto-short-store")
run_auto "$INST_SWITCH" "$work/auto-short-store"
check_rc "store smaller than partition: refused" 3
out_contains "store smaller than partition: explains stale state" "the saved store is stale"
check "store smaller than partition: nothing written" "$(dev_parts_sha "$work/auto-short-store")" "$before"

printf '\n== legacy Skyward store: verify and leave vendor_boot untouched ==\n'

mkstore auto-legacy --legacy
load_expected "$work/auto-legacy"
v_before=$(sum "$work/auto-legacy/vendor_boot_a")
dtbo_before=$(sum "$work/auto-legacy/dtbo_a")
run_auto "$INST_SWITCH" "$work/auto-legacy"
check_rc "legacy store: succeeds" 0
out_contains "legacy store: reports legacy layout" "legacy Skyward store layout"
out_contains "legacy store: records vendor_boot left untouched" "leaving it untouched"
check "legacy store: boot_a from store" "$(sum "$work/auto-legacy/boot_a")" "$STORE_BOOT_SHA"
check "legacy store: init_boot_a from store" "$(sum "$work/auto-legacy/init_boot_a")" "$STORE_INIT_SHA"
check "legacy store: vendor_boot_a untouched" "$(sum "$work/auto-legacy/vendor_boot_a")" "$v_before"
check "legacy store: dtbo_a untouched" "$(sum "$work/auto-legacy/dtbo_a")" "$dtbo_before"
out_contains "legacy store: completion says vendor_boot left" "vendor_boot_a verified and left untouched"
check_no_host_calls "legacy store: no host-mutating commands"

mkstore auto-legacy-mismatch --legacy --state-vendor 0000000000000000000000000000000000000000000000000000000000000000
before=$(dev_parts_sha "$work/auto-legacy-mismatch")
run_auto "$INST_SWITCH" "$work/auto-legacy-mismatch"
check_rc "legacy store mismatched vendor_boot: refused" 3
out_contains "legacy store mismatched vendor_boot: explains" "does not match the installed Android vendor_boot"
check "legacy store mismatched vendor_boot: nothing written" "$(dev_parts_sha "$work/auto-legacy-mismatch")" "$before"

printf '\n== custom overlay over the auto-detected store ==\n'

custom=$work/custom-boot
mkdir -p "$custom"
make_part "$custom/boot.img" "$BOOT_SIZE" "ANDROID!CUSTOMBOOT" || exit 1
write_boot_header "$custom/boot.img" "androidboot.hardware=erhai erhai.test=custom-auto-base"
custom_boot=$(sum "$custom/boot.img")

mkstore custom-over-store
dtbo_before=$(sum "$work/custom-over-store/dtbo_a")
reset_calls
run env SKYWARD_CUSTOM_ANDROID_DIR="$custom" "$INST_SWITCH" --dev-dir "$work/custom-over-store" --no-reboot --log-file "$work/custom-auto.log"
check_rc "custom over store: succeeds" 0
out_contains "custom over store: base is the Skyward saved set" "custom Android set base: Skyward saved Android boot set"
out_contains "custom over store: reports merged custom set" "custom Android set"
load_expected "$work/custom-over-store"
check "custom over store: boot_a is custom boot" "$(sum "$work/custom-over-store/boot_a")" "$custom_boot"
check "custom over store: init_boot_a from Skyward base" "$(sum "$work/custom-over-store/init_boot_a")" "$STORE_INIT_SHA"
check "custom over store: vendor_boot_a from Skyward base" "$(sum "$work/custom-over-store/vendor_boot_a")" "$STORE_VENDOR_SHA"
check "custom over store: dtbo_a untouched" "$(sum "$work/custom-over-store/dtbo_a")" "$dtbo_before"
check_no_host_calls "custom over store: no host-mutating commands"

# Legacy store base + custom boot.img: still leaves vendor_boot untouched.
mkstore custom-over-legacy --legacy
load_expected "$work/custom-over-legacy"
v_before=$(sum "$work/custom-over-legacy/vendor_boot_a")
reset_calls
run env SKYWARD_CUSTOM_ANDROID_DIR="$custom" "$INST_SWITCH" --dev-dir "$work/custom-over-legacy" --no-reboot --log-file "$work/custom-legacy.log"
check_rc "custom over legacy store: succeeds" 0
check "custom over legacy store: boot_a is custom boot" "$(sum "$work/custom-over-legacy/boot_a")" "$custom_boot"
check "custom over legacy store: init_boot_a from store" "$(sum "$work/custom-over-legacy/init_boot_a")" "$STORE_INIT_SHA"
check "custom over legacy store: vendor_boot_a untouched" "$(sum "$work/custom-over-legacy/vendor_boot_a")" "$v_before"
out_contains "custom over legacy store: leaves vendor_boot untouched" "left untouched"

# A fully custom set needs no base at all (and does not fail on a bad store).
custom_all=$work/custom-all
mkdir -p "$custom_all"
for n in boot init_boot vendor_boot; do
	make_part "$custom_all/$n.img" "$(part_size_for "$n")" "CUSTOM-$n" || exit 1
done
c_all_boot=$(sum "$custom_all/boot.img")
c_all_init=$(sum "$custom_all/init_boot.img")
c_all_vendor=$(sum "$custom_all/vendor_boot.img")
mkstore custom-all-dev --corrupt hash
dtbo_before=$(sum "$work/custom-all-dev/dtbo_a")
reset_calls
run env SKYWARD_CUSTOM_ANDROID_DIR="$custom_all" "$INST_SWITCH" --dev-dir "$work/custom-all-dev" --no-reboot --log-file "$work/custom-all.log"
check_rc "fully custom set: succeeds despite broken store" 0
out_contains "fully custom set: says no base needed" "no base images needed"
check "fully custom set: boot_a custom" "$(sum "$work/custom-all-dev/boot_a")" "$c_all_boot"
check "fully custom set: init_boot_a custom" "$(sum "$work/custom-all-dev/init_boot_a")" "$c_all_init"
check "fully custom set: vendor_boot_a custom" "$(sum "$work/custom-all-dev/vendor_boot_a")" "$c_all_vendor"
check "fully custom set: dtbo_a untouched" "$(sum "$work/custom-all-dev/dtbo_a")" "$dtbo_before"

# Partial custom set with an unusable saved base is refused unless
# --allow-bundled is explicit (never silently base a custom kernel on stock).
mkstore custom-bad-base --corrupt hash
before=$(dev_parts_sha "$work/custom-bad-base")
reset_calls
run env SKYWARD_CUSTOM_ANDROID_DIR="$custom" "$INST_SWITCH" --dev-dir "$work/custom-bad-base" --no-reboot --log-file "$work/custom-bad-base.log"
check_rc "custom over broken store: refused" 3
out_contains "custom over broken store: refuses stock fallback" "needs the remaining images"
check "custom over broken store: nothing written" "$(dev_parts_sha "$work/custom-bad-base")" "$before"

mkstore custom-allow-bundled --corrupt hash
run env SKYWARD_CUSTOM_ANDROID_DIR="$custom" "$INST_SWITCH" --dev-dir "$work/custom-allow-bundled" --no-reboot --allow-bundled --log-file "$work/custom-ab.log"
check_rc "custom over broken store with --allow-bundled: succeeds" 0
out_contains "custom over broken store with --allow-bundled: warns" "--allow-bundled given"
out_contains "custom over broken store with --allow-bundled: uses bundled base" "using bundled stock images for missing files"
check "custom over broken store with --allow-bundled: boot_a custom" "$(sum "$work/custom-allow-bundled/boot_a")" "$custom_boot"
check "custom over broken store with --allow-bundled: init_boot_a bundled" "$(sum "$work/custom-allow-bundled/init_boot_a")" "$backup_init"
check_no_host_calls "custom over broken store with --allow-bundled: no host-mutating commands"

# --from still wins over both custom and the store.
mkstore from-wins
run_auto "$INST_SWITCH" "$work/from-wins" --from "$backup"
check_rc "--from wins: succeeds" 0
check "--from wins: uses requested backup" "$(sum "$work/from-wins/boot_a")" "$backup_boot"
out_not_contains "--from wins: did not read Skyward store" "Skyward saved in its store"

# --from-store still works and refuses a state without [saved].
mkstore from-store-ok
load_expected "$work/from-store-ok"
run_auto "$INST_SWITCH" "$work/from-store-ok" --from-store
check_rc "--from-store: succeeds" 0
check "--from-store: boot_a from store" "$(sum "$work/from-store-ok/boot_a")" "$STORE_BOOT_SHA"

mkstore from-store-no-saved --no-saved
before=$(dev_parts_sha "$work/from-store-no-saved")
run_auto "$INST_SWITCH" "$work/from-store-no-saved" --from-store
check_rc "--from-store no saved: refused" 3
out_contains "--from-store no saved: explains" "no saved Android boot set"
check "--from-store no saved: nothing written" "$(dev_parts_sha "$work/from-store-no-saved")" "$before"

finish_test "test-skyward-auto-detect"

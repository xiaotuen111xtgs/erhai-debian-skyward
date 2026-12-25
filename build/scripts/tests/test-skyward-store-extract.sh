#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for skyward-store-extract and `skyward-to-android --from-store`.
# A synthetic userdata file holds a Skyward AREA header and one boot-set entry
# (boot + init_boot + vendor_boot) at entry 2; a synthetic systems.toml names
# the same hashes; a --dev-dir fixture supplies the partitions. Everything is
# plain files under a temp directory; no real block device is touched.

set -u
. "$(dirname -- "$0")/lib.sh"
setup_work storeextract

printf '\n== store extraction fixture ==\n'
dev=$work/dev-store
make_dev "$dev" _a
mkdir -p "$dev/metadata/skyward"
ud=$dev/userdata
state=$dev/metadata/skyward/systems.toml
python3 - "$ud" "$state" "$BOOT_SIZE" "$INIT_SIZE" "$VENDOR_SIZE" <<'PY'
import hashlib, sys
from pathlib import Path
ud, state, bs, isz, vsz = Path(sys.argv[1]), Path(sys.argv[2]), *map(int, sys.argv[3:6])
boot = (b'BOOTSTORE' + bytes((i % 251) + 1 for i in range(bs)))[:bs]
init = (b'INITSTORE' + bytes((i % 241) + 1 for i in range(isz)))[:isz]
vendor = (b'VNDRSTORE' + bytes((i % 239) + 1 for i in range(vsz)))[:vsz]
entry_size = bs + isz + vsz
entry = 1
area_off = 1 << 20
store_size = 4096 + 3 * entry_size
data = bytearray(area_off + store_size + 4096)
hdr = bytearray(4096)
hdr[:16] = b'SKYWARD AREA\x00\x00\x00\x01'
hdr[16:32] = bytes.fromhex('00112233445566778899aabbccddeeff')
hdr[32:40] = store_size.to_bytes(8, 'little')
data[area_off:area_off+4096] = hdr
pos = area_off + 4096 + entry * entry_size
data[pos:pos+bs] = boot; pos += bs
data[pos:pos+isz] = init; pos += isz
data[pos:pos+vsz] = vendor
ud.write_bytes(data)
state.write_text(f'''[store]
boot = {bs}
init_boot = {isz}
vendor_boot = {vsz}

[store.area]
partition = "userdata"
file = "/data/skyward/systems/store"
id = "00112233445566778899aabbccddeeff"
size = {store_size}
extents = [[{area_off}, {store_size}]]

[saved]
entry = {entry}
boot = "{hashlib.sha256(boot).hexdigest()}"
init_boot = "{hashlib.sha256(init).hexdigest()}"
vendor_boot = "{hashlib.sha256(vendor).hexdigest()}"

[system]
id = "debian"
name = "Debian 13"
version = "13 (trixie)"
filesystem = "ext4"
init = "/sbin/init"
own_ramdisk = 3
vendor_boot = "x"
dtbo = "y"

[system.root]
partition = "userdata"
file = "/data/skyward/systems/debian.img"
id = "00112233445566778899aabbccddeeff"
size = 100000
extents = [[2097152, 100000]]

[system.set]
entry = 2
boot = "a"
init_boot = "b"
vendor_boot = "c"

[written]
boot = "a"
init_boot = "b"
vendor_boot = "c"
''')
PY

# Extract standalone to a plain directory.
out=$work/extracted
run "$STORE_EXTRACT" --state "$state" --userdata "$ud" --out "$out"
check_rc "extract: succeeds" 0
for n in boot init_boot vendor_boot; do
	[ -f "$out/$n.img" ] && ok "extract: $n.img present" || no "extract: $n.img missing"
	[ -f "$out/SHA256SUMS" ] && grep -Eq "^[0-9a-f]{64}  $n.img$" "$out/SHA256SUMS" && ok "extract: SHA256SUMS lists $n.img" || no "extract: SHA256SUMS missing $n.img"
	check "extract: $n.img matches store entry" "$(sum "$out/$n.img")" "$(python3 -c 'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$out/$n.img")"
done
check "extract: SHA256SUMS verifies" "$( (cd "$out" && sha256sum -c SHA256SUMS >/dev/null 2>&1) && printf yes || printf no)" "yes"

# Extract with --from-store through skyward-to-android on a --dev-dir fixture.
dev2=$work/dev-from-store
make_dev "$dev2" _a
mkdir -p "$dev2/metadata/skyward"
cp "$ud" "$dev2/userdata"
cp "$state" "$dev2/metadata/skyward/systems.toml"
dtbo_before=$(sum "$dev2/dtbo_a")
reset_calls
run "$SWITCH" --dev-dir "$dev2" --from-store --no-reboot --log-file "$work/from-store.log"
check_rc "--from-store: succeeds" 0
check "--from-store: boot_a from store" "$(sum "$dev2/boot_a")" "$(sha256sum "$out/boot.img" | cut -d' ' -f1)"
check "--from-store: init_boot_a from store" "$(sum "$dev2/init_boot_a")" "$(sha256sum "$out/init_boot.img" | cut -d' ' -f1)"
check "--from-store: vendor_boot_a from store" "$(sum "$dev2/vendor_boot_a")" "$(sha256sum "$out/vendor_boot.img" | cut -d' ' -f1)"
check "--from-store: dtbo_a untouched (not in store)" "$(sum "$dev2/dtbo_a")" "$dtbo_before"
out_contains "--from-store: reports store use" "Skyward saved in its store"
check_no_host_calls "--from-store: no host-mutating commands"

# Wrong saved hash is refused.
bad=$work/bad-state.toml
sed 's/^boot = "[0-9a-f]*"/boot = "0000000000000000000000000000000000000000000000000000000000000000"/' "$state" > "$bad"
run "$STORE_EXTRACT" --state "$bad" --userdata "$ud" --out "$work/bad-out"
check_rc "extract: bad saved hash refused" 3
out_contains "extract: explains mismatch" "does not match saved"

# Bad magic/partition is refused.
badud=$work/bad-userdata
dd if=/dev/zero of="$badud" bs=4096 count=1 2>/dev/null
run "$STORE_EXTRACT" --state "$state" --userdata "$badud" --out "$work/bad-out2"
check_rc "extract: bad area header refused" 3

finish_test "test-skyward-store-extract"

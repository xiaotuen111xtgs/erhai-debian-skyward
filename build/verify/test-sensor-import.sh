#!/bin/sh
# Test the hardened erhai sensor registry import helpers with synthetic
# persist fixtures (no device, no mount, no root-service calls).
set -u
BUILD=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
OUT=${1:-$BUILD/verify/sensor-import-test.log}
IMPORT=$BUILD/overlay/usr/sbin/erhai-sensors-import-registry
HELPER=$BUILD/assets/erhai-import-sensors-from-persist
UNIT=$BUILD/assets/erhai-sensors-import-persist.service
T=$(mktemp -d "${TMPDIR:-/tmp}/erhai-sensor-test.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT INT TERM
pass=0; fail=0
ok() { pass=$((pass+1)); printf 'ok   %s\n' "$*"; }
no() { fail=$((fail+1)); printf 'FAIL %s\n' "$*"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (got '$2', want '$3')"; fi; }
: > "$OUT"

# 1. Normal registry with a symlink inside the source, one bad socinfo attr.
mkdir -p "$T/sensors/registry/registry" "$T/socinfo" "$T/root1"
printf 'a\n' > "$T/sensors/registry/registry/sns_reg_a"
printf 'b\n' > "$T/sensors/registry/registry/sns_reg_b"
ln -s sns_reg_a "$T/sensors/registry/registry/sns_reg_link"
printf 'v1\n' > "$T/sensors/registry/sns_reg_version"
printf 'SM8750\n' > "$T/socinfo/soc_id"
printf '0\n' > "$T/socinfo/hw_platform"
printf '\000\377\001' > "$T/socinfo/platform_version"
python3 "$IMPORT" --force --root "$T/root1" --socinfo "$T/socinfo" "$T/sensors" >"$T/out1" 2>&1
RC=$?
check "normal import exit 0" "$RC" "0"
grep -q 'skipping non-text socinfo platform_version' "$T/out1" && ok "bad socinfo attribute skipped" || no "bad socinfo not skipped"
check "regular registry file imported" "$([ -f "$T/root1/var/lib/erhai/sensors/persist/registry/sns_reg_a" ] && echo yes || echo no)" "yes"
check "symlinked registry file imported" "$([ -f "$T/root1/var/lib/erhai/sensors/persist/registry/sns_reg_link" ] && echo yes || echo no)" "yes"
check "sns_reg_version imported" "$([ -f "$T/root1/var/lib/erhai/sensors/persist/sns_reg_version" ] && echo yes || echo no)" "yes"
check "bad socinfo omitted, good retained" "$(ls "$T/root1/var/lib/erhai/sensors/socinfo" | tr '\n' ' ')" "hw_platform soc_id "
check "import.json records registry" "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(",".join(sorted(d["registry"])))' "$T/root1/var/lib/erhai/sensors/import.json" 2>/dev/null)" "sns_reg_a,sns_reg_b,sns_reg_link"
cat "$T/out1" >> "$OUT"

# 2. Alternate one-level registry layout (files directly under sensors/registry).
mkdir -p "$T/sensors2/registry" "$T/root2"
printf 'reg\n' > "$T/sensors2/registry/sns_reg_flat"
printf 'v2\n' > "$T/sensors2/registry/sns_reg_version"
python3 "$IMPORT" --force --root "$T/root2" "$T/sensors2" >"$T/out2" 2>&1
RC=$?
check "one-level registry layout accepted" "$RC" "0"
check "flat registry file imported" "$([ -f "$T/root2/var/lib/erhai/sensors/persist/registry/sns_reg_flat" ] && echo yes || echo no)" "yes"
cat "$T/out2" >> "$OUT"

# 3. Symlink escaping the source tree is still rejected.
mkdir -p "$T/sensors3/registry/registry" "$T/root3"
ln -s /etc/hostname "$T/sensors3/registry/registry/sns_reg_escape"
python3 "$IMPORT" --force --root "$T/root3" "$T/sensors3" >"$T/out3" 2>&1
RC=$?
[ "$RC" != 0 ] && grep -q 'symlink leaving the source tree' "$T/out3" && ok "escaping symlink rejected" || no "escaping symlink not rejected"
cat "$T/out3" >> "$OUT"

# 4. Static checks: helper options/logging and unit ordering.
grep -q 'ERHAI_PERSIST' "$HELPER" && ok "helper supports PERSIST override" || no "helper PERSIST override"
grep -q -- '--force' "$HELPER" && ok "helper imports with --force (race-safe)" || no "helper --force"
grep -q 'erhai-sensors-persist.log' "$HELPER" && ok "helper logs to /run" || no "helper log"
grep -q 'dev-disk-by' "$UNIT" && ok "import unit ordered after persist device" || no "unit ordering"
sh -n "$HELPER" && ok "helper shell syntax" || no "helper syntax"

printf 'test-sensor-import: %d passed, %d failed\n' "$pass" "$fail" >> "$OUT"
cat "$OUT"
[ "$fail" = 0 ]

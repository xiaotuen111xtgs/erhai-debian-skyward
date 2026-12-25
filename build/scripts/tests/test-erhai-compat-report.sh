#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Self-test for erhai-compat-report and a quick erhai-hw-diag collection.
# Uses a synthetic facts.json (matrix coverage + verdict mapping) and a
# host-side quick collector run; no hardware is touched.
set -u
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
scripts=$(CDPATH= cd -- "$here/.." && pwd)
build=$(CDPATH= cd -- "$scripts/.." && pwd)
report=$scripts/erhai-compat-report
collector=$scripts/erhai-hw-diag
matrix=$build/compat/matrix.json
work=$(mktemp -d "${TMPDIR:-/tmp}/erhai-compat-test.XXXXXX") || exit 1
trap 'rm -rf "$work"' EXIT INT TERM
pass=0; fail=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$*"; }
no() { fail=$((fail + 1)); printf 'FAIL %s\n' "$*"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else no "$1 (got '$2', want '$3')"; fi; }

[ -x "$report" ] || { echo "missing $report" >&2; exit 1; }
[ -x "$collector" ] || { echo "missing $collector" >&2; exit 1; }
[ -f "$matrix" ] || { echo "missing $matrix" >&2; exit 1; }

# 1. Build a synthetic facts.json covering every matrix entry. All generic
# expected-ok features pass, all expected-partial features are partial;
# overrides exercise FAIL/PARTIAL/MANUAL/UBUNTU-ONLY/EXPECTED-LIMIT/OPTIONAL.
python3 - "$matrix" "$work/facts.json" <<'PY'
import json, sys
matrix = json.load(open(sys.argv[1]))
facts = {}
for f in matrix['features']:
    port, exp = f['portability'], f['expected']
    if port == 'ubuntu-only':
        st = 'fail'
    elif port == 'expected-unsupported':
        st = 'unknown'
    elif port == 'optional':
        st = 'unknown'
    elif exp == 'partial':
        st = 'partial'
    else:
        st = 'ok'
    facts[f['id']] = {'status': st, 'confidence': 'high', 'evidence': [f"synthetic {f['id']}:{st}"], 'missing': [], 'details': {}}
# targeted overrides
facts['brightness'] = {'status': 'fail', 'confidence': 'high', 'evidence': ['synthetic: no backlight'], 'missing': ['backlight device'], 'details': {}}
facts['gpu'] = {'status': 'partial', 'confidence': 'medium', 'evidence': ['synthetic: no Vulkan'], 'missing': ['Vulkan Turnip'], 'details': {}}
facts['camera'] = {'status': 'fail', 'confidence': 'medium', 'evidence': ['synthetic: no /dev/video'], 'missing': ['/dev/video*'], 'details': {}}
facts['touch'] = {'status': 'unknown', 'confidence': 'low', 'evidence': ['synthetic: not tested'], 'missing': ['touch device'], 'details': {}}
facts['snap-apps'] = {'status': 'ok', 'confidence': 'high', 'evidence': ['synthetic: snap present'], 'missing': [], 'details': {}}
facts['proximity'] = {'status': 'ok', 'confidence': 'low', 'evidence': ['synthetic: unexpected'], 'missing': [], 'details': {}}
facts['waydroid'] = {'status': 'partial', 'confidence': 'low', 'evidence': ['synthetic: optional'], 'missing': [], 'details': {}}
doc = {'schema': 1, 'collector': 'synthetic', 'collected_at': '2026-12-24T19:00:00+0800', 'root': True, 'quick': True,
       'baseline': {'model': 'OnePlus Pad 2 Pro', 'hostname': 'erhai-debian', 'os_release': 'PRETTY_NAME="Debian GNU/Linux 13 (trixie)"', 'uname': 'Linux erhai-debian 7.4.0', 'erhai_hardware': True},
       'features': facts, 'extra_diags': {}}
json.dump(doc, open(sys.argv[2], 'w'), ensure_ascii=False, indent=2)
PY
check "synthetic facts generated" "$([ -s "$work/facts.json" ] && echo yes || echo no)" "yes"

# 2. Run analyzer.
"$report" --facts "$work/facts.json" --matrix "$matrix" --out-dir "$work/out" >"$work/out.txt" 2>&1
RC=$?
check "analyzer exit 0" "$RC" "0"
check "report.md generated" "$([ -s "$work/out/report.md" ] && echo yes || echo no)" "yes"
check "report.json generated" "$([ -s "$work/out/report.json" ] && echo yes || echo no)" "yes"
grep -q 'erhai Debian vs Ubuntu port' "$work/out/report.md" && ok "report title" || no "report title missing"
grep -q '需要移植/修复' "$work/out/report.md" && ok "gap section present" || no "gap section missing"
grep -q 'Ubuntu-only' "$work/out/report.md" && ok "ubuntu-only section present" || no "ubuntu-only section missing"
grep -q '需人工' "$work/out/report.md" && ok "manual section present" || no "manual section missing"

python3 - "$work/out/report.json" <<'PY' >"$work/counts.txt"
import json, sys
r = json.load(open(sys.argv[1]))
c = r['counts']
print(' '.join(f'{k}={c.get(k, 0)}' for k in ['FAIL','PARTIAL','EXPECTED-PARTIAL','MANUAL','OK','UBUNTU-ONLY','EXPECTED-LIMIT','OPTIONAL']))
print('entries', len(r['entries']))
bad = [e['id'] for e in r['entries'] if not e['verdict']]
print('bad', len(bad))
PY
cat "$work/counts.txt"
check "exact verdict counts" "$(sed -n 1p "$work/counts.txt")" "FAIL=1 PARTIAL=2 EXPECTED-PARTIAL=3 MANUAL=1 OK=26 UBUNTU-ONLY=4 EXPECTED-LIMIT=2 OPTIONAL=1"
check "all 40 matrix entries classified" "$(sed -n 2p "$work/counts.txt")" "entries 40"
check "no unclassified entries" "$(sed -n 3p "$work/counts.txt")" "bad 0"

python3 - "$work/out/report.json" <<'PY' >"$work/verdicts.txt"
import json, sys
r = {e['id']: e['verdict'] for e in json.load(open(sys.argv[1]))['entries']}
for k in ['brightness','gpu','camera','touch','snap-apps','proximity','waydroid','usb-gadget','speaker','thermal','display','system-update']:
    print(k, r.get(k))
PY
check "brightness FAIL" "$(grep '^brightness ' "$work/verdicts.txt" | cut -d' ' -f2)" "FAIL"
check "gpu PARTIAL" "$(grep '^gpu ' "$work/verdicts.txt" | cut -d' ' -f2)" "PARTIAL"
check "camera PARTIAL (expected partial, observed fail)" "$(grep '^camera ' "$work/verdicts.txt" | cut -d' ' -f2)" "PARTIAL"
check "touch MANUAL" "$(grep '^touch ' "$work/verdicts.txt" | cut -d' ' -f2)" "MANUAL"
check "snap-apps UBUNTU-ONLY even if present" "$(grep '^snap-apps ' "$work/verdicts.txt" | cut -d' ' -f2)" "UBUNTU-ONLY"
check "proximity EXPECTED-LIMIT even if present" "$(grep '^proximity ' "$work/verdicts.txt" | cut -d' ' -f2)" "EXPECTED-LIMIT"
check "waydroid OPTIONAL" "$(grep '^waydroid ' "$work/verdicts.txt" | cut -d' ' -f2)" "OPTIONAL"
check "usb-gadget EXPECTED-PARTIAL" "$(grep '^usb-gadget ' "$work/verdicts.txt" | cut -d' ' -f2)" "EXPECTED-PARTIAL"
check "thermal EXPECTED-PARTIAL" "$(grep '^thermal ' "$work/verdicts.txt" | cut -d' ' -f2)" "EXPECTED-PARTIAL"
check "display OK" "$(grep '^display ' "$work/verdicts.txt" | cut -d' ' -f2)" "OK"
check "system-update UBUNTU-ONLY" "$(grep '^system-update ' "$work/verdicts.txt" | cut -d' ' -f2)" "UBUNTU-ONLY"

# 3. fail-on-incompatible and quiet.
"$report" --facts "$work/facts.json" --matrix "$matrix" --out-dir "$work/out2" --fail-on-incompatible --quiet >/dev/null 2>&1
RC=$?
check "--fail-on-incompatible exits 2 on FAIL" "$RC" "2"
"$report" --facts "$work/facts.json" --matrix "$matrix" --out-dir "$work/out3" --quiet >/dev/null 2>&1
RC=$?
check "quiet run exits 0" "$RC" "0"

# 4. Error handling.
"$report" --facts "$work/nope.json" --matrix "$matrix" >"$work/err1.txt" 2>&1
RC=$?
[ "$RC" != 0 ] && grep -q 'facts not found' "$work/err1.txt" && ok "missing facts rejected" || no "missing facts did not error"
"$report" --facts "$work/facts.json" --matrix "$work/nope-matrix.json" >"$work/err2.txt" 2>&1
RC=$?
[ "$RC" != 0 ] && grep -q 'matrix not found' "$work/err2.txt" && ok "missing matrix rejected" || no "missing matrix did not error"

# 5. CLI basics.
"$report" --version >"$work/v.txt" 2>&1 && grep -q 'erhai-compat-report' "$work/v.txt" && ok "analyzer --version" || no "analyzer --version"
"$collector" --version >"$work/cv.txt" 2>&1 && grep -q 'erhai-hw-diag' "$work/cv.txt" && ok "collector --version" || no "collector --version"
"$collector" --help >"$work/ch.txt" 2>&1 && grep -q -- '--allow-nonroot' "$work/ch.txt" && ok "collector --help" || no "collector --help"

# 6. Quick host-side collection (partial; no hardware needed). It must finish
# and produce all 40 feature facts plus a tar even on non-erhai hardware.
"$collector" --allow-nonroot --quick --no-extra --no-report --out "$work/hw" >"$work/collect.txt" 2>&1
RC=$?
check "quick host collection exits 0" "$RC" "0"
check "collector produced facts.json" "$([ -s "$work/hw/facts.json" ] && echo yes || echo no)" "yes"
check "collector produced raw.log" "$([ -s "$work/hw/raw.log" ] && echo yes || echo no)" "yes"
check "collector produced tar" "$([ -s "$work/hw.tar.gz" ] && echo yes || echo no)" "yes"
python3 - "$work/hw/facts.json" <<'PY' >"$work/hwcounts.txt"
import json, sys
f = json.load(open(sys.argv[1]))
print('features', len(f.get('features', {})))
print('has_erhai', bool(f.get('baseline', {}).get('erhai_hardware')))
print('statuses_ok', all(v.get('status') in ('ok','partial','fail','unknown') for v in f['features'].values()))
PY
check "quick facts cover 40 features" "$(sed -n 1p "$work/hwcounts.txt")" "features 40"
check "quick facts valid statuses" "$(sed -n 3p "$work/hwcounts.txt")" "statuses_ok True"
# Analyzer must accept the quick facts too.
"$report" --facts "$work/hw/facts.json" --matrix "$matrix" --out-dir "$work/hwout" --quiet >/dev/null 2>&1
RC=$?
check "analyzer accepts quick facts" "$RC" "0"

# 7. Static source checks.
grep -q 'struct sockaddr_hci' "$scripts/../overlay/usr/sbin/erhai-bt-address" 2>/dev/null && ok "bt-address fallback present" || no "bt-address fallback missing"
grep -q 'erhai-compat-report' "$scripts/erhai-hw-diag" && ok "collector invokes analyzer" || no "collector analyzer reference"
grep -q 'Mesa ≥ 26.3' "$matrix" && ok "gpu matrix documents forky Mesa 26.3+ (no binary patch)" || no "gpu matrix update missing"

printf 'test-erhai-compat: %d passed, %d failed\n' "$pass" "$fail"
[ "$fail" = 0 ]

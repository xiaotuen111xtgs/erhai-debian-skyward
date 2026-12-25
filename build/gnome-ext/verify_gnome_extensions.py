#!/usr/bin/env python3
"""Version-agnostic GNOME Shell extension verification for the erhai overlay.

The installed GNOME Shell major is read from the target rootfs
(var/lib/dpkg/status, or an explicit packages TSV).  Every overlay extension's
metadata.json shell-version list is then checked against that major; there is
no hard-coded "48" (or any other) checks anywhere in this script.

Also checked:
  * metadata.json validity and required fields (uuid/name/description/shell-version)
  * enabled-extensions in 99_erhai-extensions.gschema.override resolves and
    every enabled extension supports the installed shell major
  * extension.js (and other key JS files) exist
  * settings-schema referenced by metadata exists in the overlay schemas
    (and is present in gschemas.compiled when the rootfs has it)
  * GNOME 51 removal traps (StBoxLayout:vertical / set_vertical) when the
    installed major is >= 51

Usage:
    python3 build/gnome-ext/verify/verify_gnome_extensions.py \
        [--rootfs DIR] [--overlay DIR] [--report JSON]
        [--shell-version VERSION] [--packages FILE]

Exit status: 0 if all checks pass, 1 otherwise.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
BUILD = HERE.parents[1]                    # build/
DEFAULT_OVERLAY = BUILD / 'overlay'
DEFAULT_ROOTFS_CANDIDATES = [
    BUILD / 'forky-build' / 'forky-rootfs',
    BUILD / 'debian-rootfs',
]
OVERRIDE_REL = Path('usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override')
EXPECTED_ENABLED = ['erhai-torch@erhai.local', 'charge-indicator@tablet-linux']


class Checker:
    def __init__(self):
        self.checks = []

    def check(self, name, ok, detail=''):
        ok = bool(ok)
        self.checks.append({'name': name, 'ok': ok, 'detail': str(detail)})
        print(('ok   ' if ok else 'FAIL ') + name + (f': {detail}' if detail else ''))
        return ok

    def warn(self, name, detail=''):
        self.checks.append({'name': name, 'ok': True, 'warn': True,
                            'detail': str(detail)})
        print(('WARN ' if detail else 'ok   ') + name + (f': {detail}' if detail else ''))

    def info(self, name, detail=''):
        self.checks.append({'name': name, 'ok': True, 'info': True,
                            'detail': str(detail)})
        print('INFO ' + name + (f': {detail}' if detail else ''))


def version_major(version: str):
    """'1:51.0-4+b1' -> 51; returns int or None."""
    if not version:
        return None
    v = re.sub(r'^\d+:', '', version.strip())   # strip dpkg epoch
    m = re.match(r'(\d+)', v)
    return int(m.group(1)) if m else None


def read_dpkg_status(path: Path):
    pkgs = {}
    try:
        text = path.read_text(errors='replace')
    except OSError:
        return pkgs
    for block in text.split('\n\n'):
        if not re.search(r'^Status: install ok (installed|unpacked|triggers-pending|half-configured)$',
                         block, re.M):
            continue
        p = re.search(r'^Package: (.+)$', block, re.M)
        v = re.search(r'^Version: (.+)$', block, re.M)
        if p:
            pkgs[p.group(1).strip()] = v.group(1).strip() if v else ''
    return pkgs


def read_packages_tsv(path: Path):
    pkgs = {}
    try:
        for line in path.read_text(errors='replace').splitlines():
            parts = line.split('\t')
            if len(parts) >= 2 and parts[0]:
                pkgs[parts[0]] = parts[1]
    except OSError:
        pass
    return pkgs


def detect_rootfs(explicit):
    if explicit:
        return Path(explicit)
    for c in DEFAULT_ROOTFS_CANDIDATES:
        if (c / 'var/lib/dpkg/status').is_file():
            return c
    return None


def parse_enabled_extensions(override_path: Path):
    """Read [org.gnome.shell] enabled-extensions from the gschema override."""
    if not override_path.is_file():
        return None
    lines = []
    in_section = False
    for raw in override_path.read_text(errors='replace').splitlines():
        # Strip comments only outside quotes (the list itself has no '#').
        line = raw.split('#', 1)[0]
        if line.strip().startswith('[') and line.strip().endswith(']'):
            in_section = line.strip() == '[org.gnome.shell]'
            continue
        if in_section:
            lines.append(line)
    text = '\n'.join(lines)
    m = re.search(r'enabled-extensions\s*=\s*\[(.*?)\]', text, re.S)
    if not m:
        return None
    return [a or b for a, b in re.findall(r"'([^']+)'|\"([^\"]+)\"", m.group(1))]


def find_schema_xmls(overlay: Path, rootfs):
    dirs = [overlay / 'usr/share/glib-2.0/schemas']
    if rootfs:
        dirs.append(rootfs / 'usr/share/glib-2.0/schemas')
    xmls = {}
    for d in dirs:
        if d.is_dir():
            for f in d.glob('*.gschema.xml'):
                xmls.setdefault(f.name, f)
    return xmls


def gschemas_has(rootfs, schema_id):
    if not rootfs:
        return None
    compiled = rootfs / 'usr/share/glib-2.0/schemas/gschemas.compiled'
    if not compiled.is_file():
        return None
    try:
        return schema_id.encode() in compiled.read_bytes()
    except OSError:
        return None


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--rootfs', help='target rootfs (default: auto-detect build/forky-build/forky-rootfs or build/debian-rootfs)')
    ap.add_argument('--overlay', default=str(DEFAULT_OVERLAY), help='overlay tree to verify')
    ap.add_argument('--report', help='write JSON report here')
    ap.add_argument('--packages', help='package TSV (name<TAB>version) instead of rootfs dpkg status')
    ap.add_argument('--shell-version', help='explicit gnome-shell version (only for fixtures; prefer reading rootfs)')
    ap.add_argument('--future-major', type=int, default=52,
                    help='informational next GNOME major expected in metadata (default: 52)')
    args = ap.parse_args()

    overlay = Path(args.overlay).resolve()
    rootfs = detect_rootfs(args.rootfs)
    rootfs = Path(rootfs).resolve() if rootfs else None
    c = Checker()

    # ---- 1. installed GNOME Shell version, read dynamically ----------------
    pkgs = {}
    source = 'explicit --shell-version'
    if args.packages:
        pkgs = read_packages_tsv(Path(args.packages))
        source = f'packages TSV {args.packages}'
    elif rootfs and (rootfs / 'var/lib/dpkg/status').is_file():
        pkgs = read_dpkg_status(rootfs / 'var/lib/dpkg/status')
        source = str(rootfs / 'var/lib/dpkg/status')
    shell_version = args.shell_version or pkgs.get('gnome-shell', '')
    major = version_major(shell_version)
    c.check('installed gnome-shell version discovered dynamically',
            major is not None, f'{shell_version or "MISSING"} (major {major}) from {source}')
    if major is None:
        c.check('cannot continue without a GNOME Shell version', False,
                'pass --rootfs with var/lib/dpkg/status or --shell-version for a fixture')
        report(args, c, overlay, rootfs, shell_version, major)
        return 1
    if args.shell_version:
        c.warn('GNOME major supplied explicitly (fixture mode)', f'{major}')

    # ---- 2. overlay extension metadata -------------------------------------
    ext_root = overlay / 'usr/share/gnome-shell/extensions'
    ext_dirs = sorted(p for p in ext_root.iterdir() if p.is_dir()) if ext_root.is_dir() else []
    c.check('overlay extension directories present', bool(ext_dirs),
            [p.name for p in ext_dirs])

    metadata = {}
    for d in ext_dirs:
        uuid = d.name
        mp = d / 'metadata.json'
        if not mp.is_file():
            c.check(f'{uuid}: metadata.json present', False)
            continue
        try:
            meta = json.loads(mp.read_text(errors='replace'))
        except (json.JSONDecodeError, OSError) as e:
            c.check(f'{uuid}: metadata.json valid JSON', False, e)
            continue
        metadata[uuid] = meta
        problems = []
        for prop in ('uuid', 'name', 'description', 'shell-version'):
            if prop not in meta:
                problems.append(f'missing {prop}')
        if meta.get('uuid') != uuid:
            problems.append(f'uuid={meta.get("uuid")!r} != dirname')
        sv = meta.get('shell-version')
        if not (isinstance(sv, list) and sv and all(isinstance(x, str) for x in sv)):
            problems.append(f'shell-version not a non-empty string array: {sv!r}')
        else:
            majors = [str(x) for x in sv]
            if str(major) not in majors:
                problems.append(f'shell-version {majors} lacks installed major {major}')
            bad = [x for x in majors if not re.fullmatch(r'\d+', x)]
            if bad:
                problems.append(f'non-major shell-version entries {bad} (GNOME matches by prefix, not range)')
        c.check(f'{uuid}: metadata valid and lists GNOME {major}', not problems, problems or sv)

    # ---- 3. enabled-extensions consistency ---------------------------------
    override_path = overlay / OVERRIDE_REL
    enabled = parse_enabled_extensions(override_path)
    c.check('enabled-extensions parsed from 99_erhai-extensions override',
            enabled is not None, enabled)
    if enabled is not None:
        missing = [u for u in enabled if u not in metadata]
        c.check('every enabled extension has overlay metadata', not missing, missing)
        bad_enabled = []
        for u in enabled:
            sv = metadata.get(u, {}).get('shell-version', [])
            if str(major) not in [str(x) for x in sv]:
                bad_enabled.append(f'{u}:{sv}')
        c.check(f'every enabled extension metadata supports GNOME {major}',
                not bad_enabled, bad_enabled)
        c.check('expected erhai extensions are enabled',
                all(u in enabled for u in EXPECTED_ENABLED), enabled)
        for u in enabled:
            js = (ext_root / u / 'extension.js').is_file()
            c.check(f'enabled extension {u}: extension.js present', js)
        dup = sorted({u for u in enabled if enabled.count(u) > 1})
        c.check('enabled-extensions has no duplicates', not dup, dup)

    # ---- 4. settings schemas ------------------------------------------------
    xmls = find_schema_xmls(overlay, rootfs)
    for uuid, meta in metadata.items():
        schema = meta.get('settings-schema')
        if not schema:
            continue
        xml_name = f'{schema}.gschema.xml'
        present = xml_name in xmls
        c.check(f'{uuid}: settings schema {schema} XML present', present,
                xmls.get(xml_name, 'not found'))
        compiled = gschemas_has(rootfs, schema) if rootfs else None
        if compiled is not None:
            c.check(f'{uuid}: schema {schema} present in gschemas.compiled', compiled)

    # ---- 5. GNOME 51 API removal traps (only for target major >= 51) --------
    if major >= 51:
        trap_js = []
        for f in sorted(ext_root.glob('*/*.js')):
            text = f.read_text(errors='replace')
            if re.search(r'\.set_vertical\s*\(', text):
                trap_js.append(f'{f.relative_to(ext_root)}: set_vertical() removed in GNOME 51')
            if re.search(r'new\s+St\.BoxLayout\s*\(\s*\{[^}]*\bvertical\s*:', text, re.S):
                trap_js.append(f'{f.relative_to(ext_root)}: St.BoxLayout vertical property removed in GNOME 51')
        c.check(f'no GNOME 51 StBoxLayout:vertical/set_vertical traps (target GNOME {major})',
                not trap_js, trap_js)
    else:
        c.info(f'StBoxLayout:vertical trap check skipped (target GNOME {major} < 51; property still present)')

    # ---- 6. version-agnostic metadata policy (informational) ----------------
    for uuid, meta in metadata.items():
        sv = [str(x) for x in meta.get('shell-version', [])]
        if str(args.future_major) not in sv:
            c.warn(f'{uuid}: shell-version does not pre-list next major {args.future_major}',
                   f'install on GNOME {args.future_major} would be OUT_OF_DATE until metadata is extended')
        if len(sv) < 2:
            c.warn(f'{uuid}: narrow shell-version list', sv)

    # ---- 7. installed rootfs extensions (if present) -----------------------
    if rootfs:
        inst_root = rootfs / 'usr/share/gnome-shell/extensions'
        inst_dirs = sorted(p for p in inst_root.iterdir() if p.is_dir()) if inst_root.is_dir() else []
        if inst_dirs:
            bad = []
            for d in inst_dirs:
                mp = d / 'metadata.json'
                if not mp.is_file():
                    bad.append(f'{d.name}:missing metadata')
                    continue
                try:
                    sv = [str(x) for x in json.loads(mp.read_text(errors='replace')).get('shell-version', [])]
                except (json.JSONDecodeError, OSError) as e:
                    bad.append(f'{d.name}:invalid metadata ({e})')
                    continue
                if str(major) not in sv:
                    bad.append(f'{d.name}:{sv}')
            c.check(f'installed rootfs extensions support GNOME {major}', not bad, bad)
        else:
            c.info('no installed extensions in rootfs yet (overlay-only check)')

    return report(args, c, overlay, rootfs, shell_version, major)


def report(args, c, overlay, rootfs, shell_version, major):
    failed = [x for x in c.checks if not x['ok']]
    warns = [x for x in c.checks if x.get('warn')]
    rep = {
        'overlay': str(overlay),
        'rootfs': str(rootfs) if rootfs else None,
        'gnome_shell_version': shell_version,
        'gnome_shell_major': major,
        'checks': c.checks,
        'passed': len(c.checks) - len(failed),
        'failed': len(failed),
        'warnings': len(warns),
    }
    if args.report:
        p = Path(args.report)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(json.dumps(rep, indent=2) + '\n')
    print(f"\n{rep['passed']}/{len(c.checks)} checks passed, {len(failed)} failed, {len(warns)} warnings")
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())

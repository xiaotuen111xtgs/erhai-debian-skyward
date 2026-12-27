#!/usr/bin/python3
# SPDX-License-Identifier: GPL-2.0-only
"""Generate the rootfs permission manifest (mode uid gid path, gzipped).

Run after the overlay/scripts are installed and before the image is built:
  gen-permission-manifest.py ROOTFS OUTPUT.gz
Keeps every /etc path, every non-root/setuid/setgid/sticky path in the system
trees, and the top-level directories.  /home user data and /var user data are
not recorded beyond the top directory.
"""
import gzip, os, stat, sys
from pathlib import Path

def main():
    if len(sys.argv) != 3:
        sys.exit('usage: gen-permission-manifest.py ROOTFS OUTPUT.gz')
    R = Path(sys.argv[1]).resolve(); out = Path(sys.argv[2]); entries = {}
    def add(rel, st):
        entries[rel] = (stat.S_IMODE(st.st_mode), st.st_uid, st.st_gid)
    critical = ['', 'etc', 'usr', 'var', 'home', 'home/erhai', 'root', 'tmp', 'var/tmp',
                'run', 'dev', 'proc', 'sys', 'boot', 'bin', 'sbin', 'lib', 'lib64',
                'opt', 'srv', 'var/lib', 'var/log', 'var/cache', 'var/spool']
    for p in critical:
        full = R / p if p else R
        try: add('/' + p if p else '/', full.lstat())
        except FileNotFoundError: pass
    for dirpath, dirnames, filenames in os.walk(R / 'etc', followlinks=False):
        for name in dirnames + filenames:
            full = Path(dirpath) / name
            try: add('/' + str(full.relative_to(R)), full.lstat())
            except OSError: pass
    for root in ('usr', 'bin', 'sbin', 'lib', 'lib64', 'opt', 'srv', 'boot', 'var', 'root'):
        base = R / root
        if not base.exists(): continue
        for dirpath, dirnames, filenames in os.walk(base, followlinks=False):
            for name in dirnames + filenames:
                full = Path(dirpath) / name
                try: st = full.lstat()
                except OSError: continue
                if st.st_uid != 0 or st.st_gid != 0 or (st.st_mode & 0o7000):
                    add('/' + str(full.relative_to(R)), st)
    out.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(out, 'wt') as f:
        for p, (m, u, g) in sorted(entries.items()):
            f.write(f'{m:04o}\t{u}\t{g}\t{p}\n')
    print(f'permission manifest: {len(entries)} entries -> {out} ({out.stat().st_size} bytes)', file=sys.stderr)

if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Deep verification of the Skyward second-system package zip."""
import hashlib, json, subprocess, sys, tomllib, zipfile
from pathlib import Path

B = Path(__file__).resolve().parents[1]
P = B/'pack/debian13-skyward-erhai.zip'
M = B/'pack/debian13-skyward-erhai.manifest.json'
R = B/'rootfs.img'
checks=[]
def ck(name, ok, detail=''):
    checks.append({'name':name,'ok':bool(ok),'detail':str(detail)})
    print(('ok   ' if ok else 'FAIL ')+name+(f': {detail}' if detail else ''))
def sha_stream(f, n=1<<20):
    h=hashlib.sha256()
    while True:
        b=f.read(n)
        if not b: break
        h.update(b)
    return h.hexdigest()

man=json.loads(M.read_text())
zip_sha=sha_stream(P.open('rb'))
ck('zip SHA-256 matches manifest', zip_sha==man['zip']['sha256'], zip_sha)
ck('zip size matches manifest', P.stat().st_size==man['zip']['bytes'], P.stat().st_size)
expected={'system.toml','boot.img','init_boot.img','vendor_boot.img','rootfs.img'}
with zipfile.ZipFile(P) as z:
    names=z.namelist()
    ck('exactly the 5 expected entries', set(names)==expected and len(names)==5, names)
    for n in sorted(expected):
        info=z.getinfo(n)
        ck(f'entry {n} size', info.file_size==(359 if n=='system.toml' else man['files'][n]['bytes']), info.file_size)
    cfg=tomllib.loads(z.read('system.toml').decode())
    ck('system.toml id/name/version', cfg['id']=='debian' and cfg['name']=='Debian 13' and cfg['version']=='13 (trixie)', cfg)
    ck('system.toml filesystem/init/minimum', cfg['filesystem']=='ext4' and cfg['init']=='/sbin/init' and cfg['minimum']==8000000000, cfg)
    # deep hashes, streaming
    for n in ['boot.img','init_boot.img','vendor_boot.img','rootfs.img']:
        h=hashlib.sha256()
        with z.open(n) as f:
            while True:
                b=f.read(1<<20)
                if not b: break
                h.update(b)
        got=h.hexdigest(); want=man['files'][n]['sha256']
        ck(f'entry {n} SHA-256 matches manifest', got==want, got)
        if n=='rootfs.img':
            ck('rootfs entry matches build/rootfs.img', got==sha_stream(R.open('rb')), got)
ck('boot.img unchanged Ubuntu boot', man['files']['boot.img']['sha256']=='784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1')
ck('vendor_boot.img unchanged Ubuntu vendor_boot', man['files']['vendor_boot.img']['sha256']=='76898966f15294106a01eb00aaa3ad4aafef2a5910fac6a42b6fc27a2e836931')
ck('init_boot.img matches our init_boot', man['files']['init_boot.img']['sha256']=='729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3')
ck('manifest rootfs minimum 8 GB', man['rootfs']=={'filesystem':'ext4','minimum':8000000000}, man['rootfs'])
failed=[c for c in checks if not c['ok']]
rep={'checks':checks,'passed':len(checks)-len(failed),'failed':len(failed),'zip_sha256':zip_sha}
(B/'verify/package_report.json').write_text(json.dumps(rep,indent=2)+'\n')
print(f'\n{rep["passed"]}/{len(checks)} checks passed, {len(failed)} failed')
raise SystemExit(1 if failed else 0)

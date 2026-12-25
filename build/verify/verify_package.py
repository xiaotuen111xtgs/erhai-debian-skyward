#!/usr/bin/env python3
"""Deep verification of the Skyward second-system package zip (forky/stable or any Debian suite)."""
import argparse, hashlib, json, tomllib, zipfile
from pathlib import Path

B = Path(__file__).resolve().parents[1]
ap = argparse.ArgumentParser()
ap.add_argument('--zip', default=str(B/'pack/debian14-forky-skyward-erhai.zip'))
ap.add_argument('--manifest', default=str(B/'pack/debian14-forky-skyward-erhai.manifest.json'))
ap.add_argument('--rootfs', default=str(B/'rootfs-forky.img'))
ap.add_argument('--report', default=str(B/'verify/package_report-forky.json'))
ap.add_argument('--skip-boot-hashes', action='store_true')
args = ap.parse_args()
P = Path(args.zip); M = Path(args.manifest); R = Path(args.rootfs)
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
        want = man['files'][n]['bytes'] if n in man['files'] else len(z.read('system.toml'))
        ck(f'entry {n} size', info.file_size==want, info.file_size)
    cfg=tomllib.loads(z.read('system.toml').decode())
    ck('system.toml id=debian, ext4, /sbin/init, 8 GB minimum',
       cfg.get('id')=='debian' and cfg.get('filesystem')=='ext4' and cfg.get('init')=='/sbin/init' and cfg.get('minimum')==8000000000, cfg)
    ck('system.toml name/version match manifest', cfg.get('name')==man.get('name') and cfg.get('version')==man.get('version'), f"{cfg.get('name')} / {cfg.get('version')}")
    ck('manifest carries codename and Debian label', bool(man.get('codename')) and 'Debian' in man.get('name',''), f"{man.get('name')} ({man.get('codename')})")
    ck('system.toml label is not Debian 13/trixie', '13' not in cfg.get('version','') and 'trixie' not in (cfg.get('version','')+cfg.get('name','')).lower(), cfg.get('version'))
    for n in ['boot.img','init_boot.img','vendor_boot.img','rootfs.img']:
        got=sha_stream(z.open(n)); want=man['files'][n]['sha256']
        ck(f'entry {n} SHA-256 matches manifest', got==want, got)
        if n=='rootfs.img':
            ck('rootfs entry matches image file', got==sha_stream(R.open('rb')), got)
if not args.skip_boot_hashes:
    ck('boot.img unchanged Ubuntu boot', man['files']['boot.img']['sha256']=='784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1')
    ck('vendor_boot.img unchanged Ubuntu vendor_boot', man['files']['vendor_boot.img']['sha256']=='76898966f15294106a01eb00aaa3ad4aafef2a5910fac6a42b6fc27a2e836931')
    ck('init_boot.img matches our init_boot template', man['files']['init_boot.img']['sha256']=='729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3')
ck('manifest rootfs minimum 8 GB', man['rootfs']=={'filesystem':'ext4','minimum':8000000000}, man['rootfs'])
failed=[c for c in checks if not c['ok']]
rep={'checks':checks,'passed':len(checks)-len(failed),'failed':len(failed),'zip_sha256':zip_sha,'name':man.get('name'),'version':man.get('version'),'codename':man.get('codename')}
Path(args.report).parent.mkdir(parents=True, exist_ok=True)
Path(args.report).write_text(json.dumps(rep,indent=2)+'\n')
print(f'\n{rep["passed"]}/{len(checks)} checks passed, {len(failed)} failed')
raise SystemExit(1 if failed else 0)

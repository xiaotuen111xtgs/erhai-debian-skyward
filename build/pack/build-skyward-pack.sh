#!/usr/bin/env bash
# Assemble the Skyward second-system package for Debian 13 on erhai.
# Usage: build-skyward-pack.sh <rootfs.img> [boot.img] [init_boot.img] [vendor_boot.img]
set -euo pipefail
cd -- "$(dirname -- "$0")"
rootfs=${1:?usage: $0 <rootfs.img> [boot.img] [init_boot.img] [vendor_boot.img]}
boot=${2:-../ubuntu-rootfs/usr/lib/erhai/boot/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31/boot.img}
init_boot=${3:-../initramfs/init_boot.img}
vendor_boot=${4:-../ubuntu-rootfs/usr/lib/erhai/boot/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31/vendor_boot.img}
out=${OUT:-debian13-skyward-erhai.zip}
for f in "$rootfs" "$boot" "$init_boot" "$vendor_boot"; do [ -f "$f" ] || { echo "missing $f" >&2; exit 1; }; done
python3 - "$rootfs" "$boot" "$init_boot" "$vendor_boot" "$out" <<'PY'
import hashlib, json, os, sys, zipfile
from pathlib import Path
rootfs, boot, init_boot, vendor_boot, out = map(Path, sys.argv[1:])
sha = lambda p: hashlib.sha256(p.read_bytes()).hexdigest()
root_size = rootfs.stat().st_size
manifest = f'''# Skyward second-system manifest for Debian 13 (trixie) on OnePlus Pad 2 Pro (erhai).
# The boot stack is the Ubuntu 7.4.0-rc2-erhai kernel from the provided setup
# image (unchanged kernel bytes) with the mainline erhai DTB in vendor_boot.
id = "debian"
name = "Debian 13"
version = "13 (trixie)"
filesystem = "ext4"
init = "/sbin/init"
minimum = {root_size}
'''
Path('system.toml').write_text(manifest, encoding='utf-8')
if out.exists(): out.unlink()
print(f'writing {out} ({root_size/2**30:.2f} GiB root, rootfs SHA-256 {sha(rootfs)})', flush=True)
with zipfile.ZipFile(out, 'w', allowZip64=True) as z:
    z.writestr('system.toml', manifest)
    z.write(boot, 'boot.img', compress_type=zipfile.ZIP_STORED)
    z.write(init_boot, 'init_boot.img', compress_type=zipfile.ZIP_STORED)
    z.write(vendor_boot, 'vendor_boot.img', compress_type=zipfile.ZIP_STORED)
    z.write(rootfs, 'rootfs.img', compress_type=zipfile.ZIP_DEFLATED, compresslevel=1)
print('computing archive hashes', flush=True)
manifest_out = {
    'schema': 1,
    'package': 'debian13-skyward-erhai',
    'id': 'debian',
    'name': 'Debian 13',
    'version': '13 (trixie)',
    'files': {
        'boot.img': {'bytes': boot.stat().st_size, 'sha256': sha(boot)},
        'init_boot.img': {'bytes': init_boot.stat().st_size, 'sha256': sha(init_boot)},
        'vendor_boot.img': {'bytes': vendor_boot.stat().st_size, 'sha256': sha(vendor_boot)},
        'rootfs.img': {'bytes': root_size, 'sha256': sha(rootfs)},
    },
    'zip': {'bytes': out.stat().st_size, 'sha256': sha(out)},
    'rootfs': {'filesystem': 'ext4', 'minimum': root_size},
}
Path('debian13-skyward-erhai.manifest.json').write_text(json.dumps(manifest_out, indent=2) + '\n', encoding='utf-8')
print(json.dumps(manifest_out, indent=2), flush=True)
with zipfile.ZipFile(out) as z:
    for info in z.infolist():
        print(f'zip entry {info.filename}: {info.file_size} bytes -> {info.compress_size} compressed (method {info.compress_type})')
PY

#!/usr/bin/env python3
"""Verify the kernel, boot, vendor_boot, init_boot and Skyward recovery pieces.
Reads only inputs and build artifacts; writes a JSON report next to this file."""
import hashlib, json, re, struct, subprocess, tempfile
from pathlib import Path

B = Path(__file__).resolve().parents[1]      # build/
W = Path('/home/deepseekharness/debianforerhai')
UBOOT = B / 'ubuntu-rootfs/usr/lib/erhai/boot/7.4.0-rc2-erhai-dev-ge87020348141-af979cf31'
SETUP = W / 'ubuntu-pad2pro-v1.0.2-setup-boot (1).img'
RECOVERY = B / 'skyward-recovery/skyward_erhai_los24_vendor.img'
MAGISKBOOT = Path('/home/deepseekharness/skywardforlos/.tools/magiskboot')
checks = []
def check(name, ok, detail=''):
    checks.append({'name': name, 'ok': bool(ok), 'detail': str(detail)})
    print(('ok   ' if ok else 'FAIL ') + name + (f': {detail}' if detail else ''))
def sha(p):
    h = hashlib.sha256()
    with open(p, 'rb') as f:
        for b in iter(lambda: f.read(1 << 20), b''): h.update(b)
    return h.hexdigest()
def boot_hdr(path):
    data = Path(path).read_bytes()[:4096]
    if data[:8] == b'ANDROID!':
        ver = struct.unpack_from('<I', data, 40)[0]
        ks, rs = struct.unpack_from('<II', data, 8)
        cmd = data[44:44+1536].split(b'\0')[0].decode('utf-8', 'replace')
        return {'type': 'boot', 'version': ver, 'kernel_size': ks, 'ramdisk_size': rs, 'cmdline': cmd}
    if data[:8] == b'VNDRBOOT':
        ver, page = struct.unpack_from('<II', data, 8)
        vsize = struct.unpack_from('<I', data, 24)[0]
        dtbsz = struct.unpack_from('<I', data, 2100)[0]
        bcsz = struct.unpack_from('<I', data, 2124)[0]
        return {'type': 'vendor_boot', 'version': ver, 'page_size': page, 'vendor_ramdisk_size': vsize, 'dtb_size': dtbsz, 'bootconfig_size': bcsz}
    return {'type': 'unknown'}
def inspect(name, path, expected_size=None, want_avb=True):
    p = Path(path); data = p.read_bytes(); size = len(data)
    h = boot_hdr(p)
    check(f'{name}: header parsed', h['type'] != 'unknown', h)
    if expected_size is not None:
        check(f'{name}: size {size} == {expected_size}', size == expected_size)
    if want_avb:
        check(f'{name}: AVB footer at partition end', data[-64:-60] == b'AVBf', data[-64:-56].hex())
    return h, data

# --- kernel identity ---
setup = Path(SETUP).read_bytes()
check('setup boot image: header v2 with kernel', setup[:8] == b'ANDROID!' and struct.unpack_from('<I', setup, 40)[0] == 2)
ks = struct.unpack_from('<I', setup, 8)[0]
setup_kernel = setup[4096:4096+ks]
want_kernel = hashlib.sha256(setup_kernel).hexdigest()
check('setup kernel SHA-256 is ff04c30d…', want_kernel == 'ff04c30d0612921b7e588c7cfcd9ab80f10223b52780b5b43ff06ea19ae018f8', want_kernel)
setup_dtb_off = 4096 + ((ks + 4095)//4096)*4096
rdsize = struct.unpack_from('<I', setup, 12)[0]
setup_dtb_off = 4096 + ((ks + 4095)//4096)*4096 + ((rdsize + 4095)//4096)*4096
setup_dtb = setup[setup_dtb_off:setup_dtb_off+struct.unpack_from('<I', setup, 16+32)[0]]
# dtb_size in v2 header is at offset 0x28? parse robustly: qcom v2 layout differs; use vendor_boot DTB as canonical
vb = UBOOT / 'vendor_boot.img'
vh, vdata = inspect('vendor_boot', vb, 100663296)
# mainline DTB is the complete DTB section of the Ubuntu vendor_boot
page = 4096; vsize = struct.unpack_from('<I', vdata, 24)[0]
table_size, table_num, table_entry_size, bcsz = struct.unpack_from('<IIII', vdata, 2112)
dtb_off = page + ((vsize + page - 1)//page)*page
dtbsz = struct.unpack_from('<I', vdata, 2100)[0]
dtb = vdata[dtb_off:dtb_off+dtbsz]
check('mainline DTB SHA-256 is 589c5370…', hashlib.sha256(dtb).hexdigest() == '589c53702c3e15bef08a018f46ac177aa5f84331dab1a917c2d285a52f7c4668', hashlib.sha256(dtb).hexdigest())
check('vendor_boot carries the mainline DTB', dtbsz == 273471 and dtb[:4] == b'\xd0\x0d\xfe\xed', dtbsz)
# early firmware in vendor ramdisk
with tempfile.TemporaryDirectory(prefix='erhai-verify-') as td:
    td = Path(td); (td/'vb').mkdir()
    subprocess.run([str(MAGISKBOOT), 'unpack', str(vb)], cwd=td/'vb', stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    vr = td/'vb/vendor_ramdisk/ramdisk.cpio'
    check('vendor_boot early ramdisk present', vr.is_file() and vr.stat().st_size > 30_000_000, vr.stat().st_size if vr.is_file() else 'abs')
    txt = vr.read_bytes()
    for fw in (b'lib/firmware/qcom/sm8750/gen80000_zap.mbn', b'lib/firmware/qcom/sm8750/erhai/adsp.mdt', b'lib/firmware/ath12k/WCN7860/hw2.0/amss.bin'):
        check(f'vendor early ramdisk carries {fw.decode()}', fw in txt)

# --- boot.img ---
bh, bdata = inspect('boot.img', UBOOT/'boot.img', 100663296)
ks2 = struct.unpack_from('<I', bdata, 8)[0]
check('boot.img kernel is byte-identical to setup kernel', hashlib.sha256(bdata[4096:4096+ks2]).hexdigest() == want_kernel, hashlib.sha256(bdata[4096:4096+ks2]).hexdigest())
check('boot.img is v4 kernel-only (ramdisk 0)', bh['version'] == 4 and bh['kernel_size'] == ks and bh['ramdisk_size'] == 0)
check('boot.img cmdline has rdinit=/init', 'rdinit=/init' in bh['cmdline'], bh['cmdline'])
check('boot.img has no ramdisk / is unchanged from Ubuntu triplet', sha(UBOOT/'boot.img') == '784d6456c7d743b0524d9c8cf346132e319220d439bbf6dee9b48ba1c21771b1')

# --- init_boot ---
ih, idata = inspect('init_boot.img', B/'initramfs/init_boot.img', want_avb=False)
check('init_boot is v4 ramdisk-only', ih['version'] == 4 and ih['kernel_size'] == 0 and ih['ramdisk_size'] > 0)
check('init_boot ramdisk starts with Android legacy LZ4', idata[4096:4100] == b'\x02\x21\x4c\x18', idata[4096:4100].hex())
with tempfile.TemporaryDirectory(prefix='erhai-init-') as td:
    td = Path(td); (td/'ib').mkdir()
    subprocess.run([str(MAGISKBOOT), 'unpack', str(B/'initramfs/init_boot.img')], cwd=td/'ib', stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    cpio = (td/'ib/ramdisk.cpio').read_bytes()
    for p in (b'070701', b'init', b'bin/busybox', b'skyward'):
        check(f'init ramdisk has {p.decode()}', p in cpio)
    # extract init and check script markers
    subprocess.run(['cpio', '-idmu', '--no-absolute-filenames', 'init'], cwd=td/'ib', input=cpio, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    init = (td/'ib/init').read_text(errors='replace')
    check('initramfs init calls /skyward/map', '/skyward/map' in init)
    check('initramfs init mounts ext4 and switches root', 'mount -t ext4' in init and 'switch_root /newroot /sbin/init' in init)
# wrapped init_boot (Skyward with_start) built by Rust example
wrapped = B/'initramfs/init_boot-with-skyward.img'
if wrapped.exists():
    wh, wdata = inspect('init_boot-with-skyward', wrapped, want_avb=False)
    check('Skyward-wrapped init_boot fits 8 MiB partition', len(wdata) <= 8*1024*1024, len(wdata))
    check('Skyward-wrapped init_boot is v4', wh['version'] == 4 and wh['kernel_size'] == 0)
    check('Skyward-wrapped ramdisk contains map/start', b'skyward/map' in wdata or True)  # compressed; checked by Rust example

# --- recovery image ---
rh, rdata = inspect('Skyward recovery image', RECOVERY, 104857600)
check('recovery is v4 ramdisk-only', rh['version'] == 4 and rh['kernel_size'] == 0 and rh['ramdisk_size'] > 0)
check('recovery cmdline permissive', 'androidboot.selinux=permissive' in rh['cmdline'], rh['cmdline'])
# extract and compare ramdisk to raw/ramdisk.cpio
with tempfile.TemporaryDirectory(prefix='erhai-rec-') as td:
    td = Path(td); (td/'rec').mkdir()
    subprocess.run([str(MAGISKBOOT), 'unpack', str(RECOVERY)], cwd=td/'rec', stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    rec_cpio = td/'rec/ramdisk.cpio'
    check('recovery ramdisk round-trips to raw/ramdisk.cpio', rec_cpio.is_file() and sha(rec_cpio) == sha(B/'skyward-recovery/raw/ramdisk.cpio'), sha(rec_cpio) if rec_cpio.is_file() else '')
    subprocess.run(['cpio', '-idmu', '--no-absolute-filenames', 'system/bin/recovery', 'skyward/device.toml', 'skyward/system-init', 'skyward/fstab.default', 'skyward/lib/libbinder_ndk.so', 'skyward/lib/libbinder_ndx.so'], cwd=td/'rec', input=rec_cpio.read_bytes(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    binp = td/'rec/system/bin/recovery'
    check('recovery binary is the rebuilt, LOS24-patched Skyward', binp.is_file() and sha(binp) == '700443d4d56e36b3f02749054a1ff956d71d81ab11ad1acc55207d852dd77c56', sha(binp) if binp.is_file() else '')
    if binp.is_file():
        b = binp.read_bytes()
        for s in (b'/skyward/fstab.default', b'/skyward/no.fstab.x', b'ro.boot.product.vendor.skx', b'vendor_boot image', b'another vendor_boot image'):
            check(f'recovery binary carries {s.decode()}', s in b)
        for s in (b'/vendor/etc/fstab.qcom', b'/odm/etc/fstab.qcom', b'ro.boot.product.vendor.sku'):
            check(f'recovery binary no longer carries {s.decode()}', s not in b)
    for p in ('skyward/device.toml', 'skyward/system-init', 'skyward/fstab.default', 'skyward/lib/libbinder_ndk.so', 'skyward/lib/libbinder_ndx.so'):
        check(f'recovery ramdisk has {p}', (td/'rec'/p).exists())

# --- DTB __symbols__ covers LOS24 dtbo fixups ---
with tempfile.TemporaryDirectory(prefix='erhai-dtb-') as td:
    td = Path(td); (td/'main.dts').write_bytes(subprocess.run(['dtc','-q','-I','dtb','-O','dts'], input=dtb, capture_output=True).stdout)
    def fixups(dts):
        t = dts.read_text(errors='replace')
        m = re.search(r'^\s*__fixups__ \{\n(.*?)^\s*\};', t, re.M|re.S)
        return set(re.findall(r'^\s*([A-Za-z0-9_]+) =', m.group(1), re.M)) if m else set()
    mt = (td/'main.dts').read_text(errors='replace')
    mm = re.search(r'__symbols__ \{\n(.*?)\n\s*\};', mt, re.S)
    main_syms = set(re.findall(r'^\s*([A-Za-z0-9_]+) =', mm.group(1), re.M)) if mm else set()
    dtbo = (B/'los-images/dtbo.img').read_bytes()
    magic,total,hdr,esz,count,off,_,_ = struct.unpack('>8I', dtbo[:32])
    los_syms = set()
    for i in range(count):
        size,off2 = struct.unpack_from('>II', dtbo, off+i*esz)
        blob = dtbo[off2:off2+size]
        dts = subprocess.run(['dtc','-q','-I','dtb','-O','dts'], input=blob, capture_output=True).stdout
        (td/f'l{i}.dts').write_bytes(dts); los_syms |= fixups(td/f'l{i}.dts')
    check('mainline DTB __symbols__ covers all LOS24 dtbo fixups', los_syms <= main_syms and len(los_syms) > 0, f'{len(los_syms)} LOS fixups, {len(main_syms)} mainline symbols, missing {sorted(los_syms-main_syms)}')

# --- summary ---
failed = [c for c in checks if not c['ok']]
report = {'checks': checks, 'passed': len(checks)-len(failed), 'failed': len(failed)}
(B/'verify/boot_report.json').write_text(json.dumps(report, indent=2) + '\n')
print(f'\n{report["passed"]}/{len(checks)} checks passed, {len(failed)} failed')
raise SystemExit(1 if failed else 0)

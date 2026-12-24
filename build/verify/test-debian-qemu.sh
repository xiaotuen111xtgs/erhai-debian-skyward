#!/usr/bin/env bash
# Boot the Debian 13 rootfs image under QEMU virt with the Ubuntu erhai kernel
# and our generic initramfs + fake map (returning /dev/vda). This validates
# initramfs, ext4 root, systemd and the Debian userspace, not erhai hardware.
# It stops and succeeds when the serial login prompt or multi-user target is
# reached; a timeout or kernel panic is a failure.
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
IMG=${IMG:-$PWD/rootfs.img}
KERNEL=${KERNEL:-$PWD/inspect/kernel}
LOGFILE=${LOGFILE:-$PWD/qemu-debian.log}
TIMEOUT=${TIMEOUT:-240}
[ -f "$IMG" ] || { echo "missing $IMG" >&2; exit 1; }
rm -rf qemu-debian-init; cp -a initramfs/root qemu-debian-init
mkdir -p qemu-debian-init/skyward
cat > qemu-debian-init/skyward/map <<'MAP'
#!/bin/busybox sh
echo /dev/vda
MAP
chmod 0750 qemu-debian-init/skyward/map
python3 initramfs/mknewc.py qemu-debian-init qemu-debian-init.cpio
lz4 -l -c qemu-debian-init.cpio > qemu-debian-init.cpio.lz4
cat "$PWD/qemu-test/vendor_ramdisk.gz" qemu-debian-init.cpio.lz4 > qemu-debian-initrd
echo "booting $IMG (TCG; waiting for login prompt or multi-user target)..."
: > "$LOGFILE"
qemu-system-aarch64 -snapshot \
	-M virt -cpu max -m 4096 -smp 4 -nographic -no-reboot \
	-kernel "$KERNEL" -initrd qemu-debian-initrd \
	-drive "file=$IMG,if=virtio,format=raw,readonly=off" \
	-append 'console=ttyAMA0 rdinit=/init loglevel=7 panic=-1 systemd.unit=multi-user.target systemd.mask=gdm3.service' \
	> "$LOGFILE" 2>&1 &
qpid=$!
start=$(date +%s)
result=timeout
while kill -0 "$qpid" 2>/dev/null; do
	if grep -aqE 'erhai-debian login:|Reached target multi-user.target' "$LOGFILE"; then
		result=ok; break
	fi
	if grep -aqE 'Kernel panic|Attempted to kill init' "$LOGFILE"; then result=panic; break; fi
	if [ $(( $(date +%s) - start )) -ge "$TIMEOUT" ]; then break; fi
	sleep 1
done
# give the prompt a moment to be flushed
sleep 2
kill "$qpid" 2>/dev/null || true
wait "$qpid" 2>/dev/null || true
echo "result=$result after $(( $(date +%s) - start ))s; log=$LOGFILE"
grep -aE 'skyward-debian|device-mapper|EXT4-fs|Reached target|erhai-debian login|Linux version|Kernel panic|Failed to start' "$LOGFILE" | tail -40 || true
[ "$result" = ok ]

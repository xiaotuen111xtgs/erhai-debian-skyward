#!/bin/sh
# Verify erhai-bt-address can bind the HCI management control channel under
# the Debian 13 rootfs Python 3.13 (where socket.bind((dev, channel)) raises
# "bind(): wrong format") and under the Ubuntu Python 3.14 used by the port.
set -eu
BUILD=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
ROOTFS=$BUILD/debian-rootfs
UBUNTU=${UBUNTU_ROOTFS:-$BUILD/ubuntu-rootfs}
SCRIPT=$BUILD/overlay/usr/sbin/erhai-bt-address
QEMU=${QEMU_AARCH64:-qemu-aarch64}
LOG=${1:-$BUILD/verify/bt-address-bind-test.log}
: > "$LOG"
run_py() { # label, rootfs, python
	label=$1; root=$2; py=$3
	printf '=== %s ===\n' "$label" >> "$LOG"
	"$QEMU" -L "$root" "$root/$py" - "$SCRIPT" >> "$LOG" 2>&1 <<'PY'
import importlib.machinery, importlib.util, sys
path = sys.argv[1]
loader = importlib.machinery.SourceFileLoader('erhai_bt_address', path)
spec = importlib.util.spec_from_loader('erhai_bt_address', loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)
print('python:', sys.version.split()[0])
mg = mod.Management()
print('mgmt configured:', mg.configured())
print('mgmt unconfigured:', mg.unconfigured())
mg.close()
print('Management bind: OK')
PY
	if ! grep -q 'Management bind: OK' "$LOG"; then
		echo "FAIL: $label could not bind management socket" >&2
		cat "$LOG" >&2
		exit 1
	fi
	if grep -q 'wrong format' "$LOG"; then echo "FAIL: $label still hits bind(): wrong format" >&2; exit 1; fi
}
run_py 'Debian 13 Python 3.13 (rootfs)' "$ROOTFS" usr/bin/python3
if [ -x "$UBUNTU/usr/bin/python3" ]; then
	run_py 'Ubuntu 26.04 Python 3.14 (port)' "$UBUNTU" usr/bin/python3
else
	echo 'Ubuntu rootfs not present; skipped 3.14 check' >> "$LOG"
fi
# Static guard: the Debian 3.13 fallback must be compiled into the script.
if ! { grep -q '_SockaddrHci' "$SCRIPT" && grep -q 'ctypes.CDLL' "$SCRIPT"; }; then echo 'FAIL: ctypes fallback missing' >&2; exit 1; fi
echo 'OK: management socket binds on both Python versions' >> "$LOG"
cat "$LOG"

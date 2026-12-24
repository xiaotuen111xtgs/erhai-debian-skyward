# Bluetooth on erhai Debian: kernel is working; collect user-space logs

Status after first on-device run (`gpudebugging.txt`, 2026-04-13): **the
Bluetooth kernel stack and WCN7860 firmware are working**; Bluetooth is not
usable because the user-space side did not complete its per-unit address /
BlueZ setup. A driver dump from the Ubuntu rootfs is **not** the right fix.

## What the log already proves

`gpudebugging.txt` contains:

```
Bluetooth: hci0: setting up wcn7860
Bluetooth: hci0: QCA Product ID   :0x00000021
Bluetooth: hci0: QCA SOC Version  :0x40210200
Bluetooth: hci0: QCA ROM Version  :0x00000200
Bluetooth: hci0: QCA Patch Version:0x00006d58
Bluetooth: hci0: QCA Downloading qca/gngbtfw20.mbn
Bluetooth: hci0: QCA Downloading qca/gngbtnv20.bin
Bluetooth: hci0: QCA FW build version: BTFW.GANGES.2.0.0-00343-PATCHZ-1_DEF ...
Bluetooth: hci0: QCA setup on UART is completed
Bluetooth: hci0: HFP non-HCI data transport is supported
```

and:

```
● erhai-bt-address.service             loaded failed failed Give this tablet's Bluetooth controller its address
```

So `hci_uart`/`btqca` are built in, the firmware is present and the QCA
controller downloads it and reaches "setup completed". The Ubuntu overlay
already provides the same firmware (`qca/gngbtfw20.mbn`, `qca/gngbtnv20.bin`)
and the same `erhai-bt-address` helper and units; there is no missing kernel
driver to copy from the Ubuntu rootfs.

The failure is in **user space**, and the one concrete failed unit is
`erhai-bt-address.service` (the service that hands `/var/lib/erhai/bt-address`
to the controller before BlueZ starts). `erhai-bt-address.service` is
`WantedBy=bluetooth.service`, `Before=bluetooth.service`, and the generator
runs before it; a failure here leaves hci0 unconfigured (or configured with
the shared vendor NVM address), so BlueZ does not expose a usable adapter.

Candidates to distinguish with logs:

* stored address missing or invalid (`/var/lib/erhai/bt-address`);
* `erhai-bt-address --apply` raced/saw the controller already configured, or
  did not see index 0 in time;
* BlueZ 5.82 (Debian) vs 5.85 (Ubuntu) behavior around an unconfigured
  controller / `HCI_QUIRK_USE_BDADDR_PROPERTY`;
* rfkill soft-block (GNOME RFKill daemon) or `bluetooth.service` state.

## First: try the manual address application

On Debian, as root:

```sh
cat /var/lib/erhai/bt-address          # if MISSING:
# sudo erhai-bt-address --generate
sudo erhai-bt-address --show
sudo erhai-bt-address --apply          # capture exact output
```

If `--apply` succeeds:

```sh
sudo systemctl restart bluetooth
sudo rfkill unblock bluetooth
bluetoothctl power on
bluetoothctl list
bluetoothctl show
```

If `--apply` fails, copy its exact message (and the `journalctl` below). The
usual messages mean different things:

* `no controller at index 0 after 20s`: hci0 was not registered; check dmesg;
* `hci0 is already configured as ...`: something (likely BlueZ) got to the
  controller before the address was set; need a boot-time ordering fix and
  possibly a controller reset;
* `no address in /var/lib/erhai/bt-address`: run `--generate` first (or
  pre-seed a locally administered address);
* `the controller refused the address (mgmt status 0x..)`: capture full
  configured/unconfigured lists printed by the tool.

Do not run `--generate --force` unless the stored address is known bad; the
address is machine-specific and should be preserved.

## If it still fails: collect the Bluetooth diagnostics

`erhai-bt-diag` (root, in `release/erhai-dualboot-scripts/`; not yet in the
released rootfs image) writes `/home/erhai/erhai-bt-diag.txt`:

```sh
cp erhai-bt-diag /home/erhai/   # transfer from release via USB etc.
sudo sh /home/erhai/erhai-bt-diag
```

It collects: hci0/QCA/Bluetooth dmesg + kernel journal, /sys/class/bluetooth
attributes, lsmod, firmware hashes, BlueZ version, `erhai-bt-address` and
`bluetooth.service` status/cat/journal, `/var/lib/erhai/bt-address` and
`--show`, rfkill, bluetoothctl/btmgmt views, `/etc/bluetooth/main.conf`, and
failed units. It is read-only apart from writing the output file and does not
set an address or restart services. Send `erhai-bt-diag.txt`, plus the output
of the manual `--apply` command above.

## Why not dump the Ubuntu driver

* Bluetooth is built into the kernel (`BT_QCA=y`, `BT_HCIUART=y`); there is no
  separate erhai BT module in the Ubuntu rootfs to dump.
* The firmware files and `erhai-bt-address`/units are already taken from the
  Ubuntu rootfs into the Debian overlay; the log shows the firmware loading and
  the controller completing setup.
* The only visible difference in this area is the distro BlueZ version
  (Debian 5.82 vs Ubuntu 5.85) and the user-space service that failed. Those
  are the things to inspect; a kernel driver copy would not touch them.

---

## Root cause found from `erhai-bt-diag.txt` (2026-12-24)

`erhai-bt-address --apply` and `--show` both fail with:

```
erhai-bt-address: the Bluetooth management interface is unreachable: bind(): wrong format
```

while the address file itself is valid:

```
$ cat /var/lib/erhai/bt-address
AA:BB:CC:DD:EE:FF
$ erhai-bt-address --show
erhai-bt-address: derived from ufs-serial
```

`erhai-bt-diag.txt` also shows rfkill unblocked (hci0 soft/hard blocked: no),
`bluetooth.service` active with BlueZ 5.82 ("management interface 1.23
initialized"), hci0 present in sysfs, and `erhai-bt-address.service` failing
with exactly the same `bind(): wrong format`. The generated address unit is
skipped because the address file already exists (correct).

### Why: Python 3.13 vs 3.14 AF_BLUETOOTH bind format

`erhai-bt-address` opens a raw HCI socket and binds the management **control
channel**:

```python
self.socket.bind((HCI_DEV_NONE, HCI_CHANNEL_CONTROL))   # (0xffff, 3)
```

Ubuntu 26.04 ships Python **3.14**, whose `socket.bind()` accepts the
`(hci_dev, hci_channel)` tuple for `BTPROTO_HCI`. Debian 13 ships Python
**3.13**, where `BTPROTO_HCI` bind only accepts a one-element tuple
`(hci_dev,)` — and that binds the raw HCI channel, *not* the management
control channel. Passing two elements in 3.13 raises `OSError('bind(): wrong
format')` (errno `None`), which the tool reports as "management interface is
unreachable". This is a Python-runtime API difference, not a Bluetooth
kernel/driver, firmware, rfkill or BlueZ-version problem; the Ubuntu helper
was written and tested on Python 3.14.

Verified locally with the two rootfs Pythons:

```
Debian 13  3.13.5: bind((0xffff, 3)) -> OSError('bind(): wrong format')
Ubuntu 26.04 3.14.4: bind((0xffff, 3)) -> OK
```

### Fix: libc bind(2) with `struct sockaddr_hci` fallback

`erhai-bt-address` now tries the normal tuple bind first (keeps Ubuntu 3.14
working), catches only the 3.13 "wrong format" error, and falls back to
`libc.bind()` on the same socket with:

```c
struct sockaddr_hci {
    sa_family_t hci_family;   /* AF_BLUETOOTH = 31 */
    unsigned short hci_dev;   /* HCI_DEV_NONE = 0xffff */
    unsigned short hci_channel; /* HCI_CHANNEL_CONTROL = 3 */
};
```

`build/verify/test-bt-address-bind.sh` loads the fixed `Management` class with
each rootfs Python and confirms it can bind and issue mgmt index-list
commands:

```
=== Debian 13 Python 3.13 (rootfs) ===  python: 3.13.5  Management bind: OK
=== Ubuntu 26.04 Python 3.14 (port) === python: 3.14.4  Management bind: OK
```

Other errors are not swallowed: if the tuple bind fails with an errno, or a
libc bind fails, the error is still reported.

### Fix an already-installed Debian (no reinstall)

The rebuilt rootfs already contains the fixed `/usr/sbin/erhai-bt-address`
and `erhai-bt-diag`. For the current install, copy the fixed script from
`release/erhai-dualboot-scripts/erhai-bt-address` into Debian and run:

```sh
sudo install -m 0755 erhai-bt-address /usr/sbin/erhai-bt-address
sudo systemctl start erhai-bt-address.service
sudo erhai-bt-address --show           # should not print "unreachable"
sudo systemctl restart bluetooth
bluetoothctl list                      # should list hci0 / AA:BB:CC:DD:EE:FF
bluetoothctl show
```

Or simply reboot; the enabled `erhai-bt-address.service` will apply the
stored address before `bluetooth.service` on the next boot.

Do **not** run `erhai-bt-address --generate --force`: the stored
`AA:BB:CC:DD:EE:FF` is valid and derived from the UFS serial; the generator
was correctly skipped because the file exists.

Expected success: `erhai-bt-address` prints `hci0 answers to
AA:BB:CC:DD:EE:FF` (or `hci0 already answers to ...`), and `bluetoothctl
list`/`show` exposes the controller. If a new error appears, send the output;
the driver/firmware side is already proven good.

### New artifacts

* `erhai-bt-address` — fixed helper (also `/usr/sbin` in rootfs `0b55198a…`).
* `erhai-bt-diag` — now installed in the new rootfs; collector unchanged.
* `build/verify/test-bt-address-bind.sh` + `release/evidence/bt-address-bind-test.log`.
* `BT-DIAG.md` updated; no driver dump from Ubuntu needed.

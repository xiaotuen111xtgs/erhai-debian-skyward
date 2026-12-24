# Post-delivery incident: stripped setuid bits; root password; GPU

Reported on first boot of the released image (2026-12-24):

1. root password "not erhai";
2. `/usr/bin/sudo must be owned by uid 0 and have the setuid bit set`;
3. GPU driver "wasn't loaded".

## Root cause (confirmed)

- **Root/erhai password hashes are both `erhai`.** Verified against
  `/etc/shadow` with libcrypt (`$y$` yescrypt) and `passwd -S root` → `P`;
  root account is not expired/locked. GDM's default `AllowRoot=false` and the
  broken `su`/`sudo` explain why root seemed to reject the password.
- **All setuid/setgid bits were stripped by the image assembly script.**
  `build-rootfs-image.sh` ran `chown -R root:root /etc /usr`, and `chown(2)`
  clears setuid/setgid bits. `sudo`, `su`, `passwd`, `mount`, `pkexec`,
  `polkit-agent-helper-1`, `dbus-daemon-launch-helper`, `ssh-keysign`,
  `fusermount3`, `ntfs-3g`, `pppd`, `unix_chkpwd`, `ssh-agent`, etc. all became
  0755/0755/0754. That is exactly the sudo error; `su`/`passwd`/`pkexec` were
  similarly unusable.
- The release image's `sudo` inode was `Mode: 0755`; the fixed image has
  `Mode: 04755`, `su` 04755, `passwd` 04755, `dbus-daemon-launch-helper` 04754
  root:messagebus, `ssh-agent` 02755 root:_ssh, etc.

## Fix

- `build/restore-setuid.sh` restores the Debian 13 setuid/setgid set (derived
  from .deb modes, package postinst scripts and `dpkg-statoverride`).
- `build-rootfs-image.sh` no longer runs `chown -R` on `/etc` or `/usr`; it only
  fixes `/var/lib/erhai` and `/var/lib/tablet-charge`, then calls
  `restore-setuid.sh`.
- `verify/verify_rootfs.py` now checks 15 setuid/setgid modes, the root/erhai
  password hashes and the GPU preload config (57/57 on the fixed image).
- `getty@tty2.service` is enabled as a local rescue text console (GDM owns tty1).
- The old `rootfs.img` (sha `9e91e4d9…`) is superseded by
  `ebab755e…`; the old zip (`a043b0ea…`) is superseded by `82944a76…`.
  Recovery (`f9358523…`), boot, vendor_boot and init_boot are unchanged.

## Immediate rescue on the old image

If you can reach a **root text console** (tty1 if GDM failed, or the serial
getty on ttyMSM0/ttyS0) — not GDM — log in as `root` / `erhai`, then run:

```sh
for p in /usr/bin/sudo /usr/bin/su /usr/bin/passwd /usr/bin/chfn /usr/bin/chsh \
         /usr/bin/gpasswd /usr/bin/newgrp /usr/bin/mount /usr/bin/umount \
         /usr/bin/pkexec /usr/lib/polkit-1/polkit-agent-helper-1 \
         /usr/lib/openssh/ssh-keysign /usr/bin/fusermount3 /usr/bin/ntfs-3g \
         /usr/lib/aarch64-linux-gnu/gstreamer1.0/gstreamer-1.0/gst-ptp-helper; do
  chown root:root "$p"; chmod 4755 "$p"
done
chown root:dip /usr/sbin/pppd; chmod 4754 /usr/sbin/pppd
chown root:messagebus /usr/lib/dbus-1.0/dbus-daemon-launch-helper; chmod 4754 /usr/lib/dbus-1.0/dbus-daemon-launch-helper
chown root:shadow /usr/sbin/unix_chkpwd /usr/bin/chage /usr/bin/expiry; chmod 2755 /usr/sbin/unix_chkpwd /usr/bin/chage /usr/bin/expiry
chown root:_ssh /usr/bin/ssh-agent; chmod 2755 /usr/bin/ssh-agent
```

Then `sudo` works for `erhai`. Otherwise reinstall the fixed zip from Skyward
(remove the old Debian system first, then install, then Dual boot → Debian 13).
GDM does not allow root login; log in as `erhai` (password `erhai`) and use
`sudo`, or use a local text console (`tty2`) for root.

## GPU

**`msm` is built-in (`CONFIG_DRM_MSM=y`)**, so `lsmod | grep msm` is always
empty even when the GPU driver is working. What matters:

```sh
ls -l /dev/dri                 # expect card0 and renderD128
lsmod | grep -E 'gpucc|dispcc' # Eliza clock modules
dmesg | grep -iE 'msm|adreno|a8xx|gen80000|gmu|zap|gpucc|dispcc|drm'
```

GPU firmware is present both in the unchanged Ubuntu `vendor_boot` (early
firmware) and in `/usr/lib/firmware` (`qcom/gen80000_sqe.fw`, `gen80000_aqe.fw`,
`gen80000_gmu.bin`, `qcom/sm8750/erhai/gen80000_zap.mbn`). The mainline DTB has
`gpu@3d00000` (`qcom,adreno-44050001`) and `gmu@3d6c000` (`qcom,adreno-gmu-830.1`).

The fixed image adds `/etc/modules-load.d/erhai-gpu.conf` with `gpucc-eliza` and
`dispcc-eliza`, so the built-in `msm` driver's deferred probe can bind even if
udev coldplug is late. To try without reinstalling, from a root console:

```sh
modprobe gpucc-eliza
modprobe dispcc-eliza
ls -l /dev/dri
dmesg | tail -60
```

If `/dev/dri` is still absent, send the `dmesg` lines (especially any
`msm`/`adreno`/`zap`/`gmu`/`gpucc` errors) and `ls /sys/bus/platform/drivers/msm`
so the next fix targets the actual probe failure. On QEMU there is no erhai GPU
so this path could not be validated here.

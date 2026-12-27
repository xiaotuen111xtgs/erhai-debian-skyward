# Ownership and permissions — audit and repair (1.1.3)

## What a clean image looks like

The clean forky rootfs image (1.1.0–1.1.3) has:

- `/` root:root 0755, `/etc` **root:root 0755**, `/usr` root:root 0755,
  `/var` root:root 0755, `/home` root:root 0755, `/root` 0700 root:root,
  `/tmp` and `/var/tmp` 1777 root:root.
- `/home/erhai` 0700, owned by uid 1000 **erhai** (a user account, not root).
  A second account such as `lai92` (uid 1001) is created locally and its home
  is owned by that user; that is normal.
- Special non-root owners in `/etc`: `/etc/shadow`/`gshadow` root:shadow 0640,
  `/etc/ssl/private` root:ssl-cert 0710, `/etc/polkit-1/rules.d` root:polkitd
  0750, `/etc/gnome-remote-desktop` (gnome-remote-desktop), etc.
- setuid/setgid binaries in `/usr/bin`/`/usr/lib` (`sudo` 4755, `su` 4755,
  `passwd` 4755, `pkexec` 4755, `dbus-daemon-launch-helper` 4754
  root:messagebus, `ssh-keysign` 4755, `polkit-agent-helper-1` 4755, …).

The update packs only copy overlay/scripts as root; they do **not** chown
`/etc` or `/usr`. A clean 1.1.2 rootfs has `/etc` root:root. If `/etc` is
`erhai:erhai` on your tablet, a local command (e.g. a recursive `chown`) or an
unpack-as-erhai step changed it; it is not produced by the release image.

## Audit and repair

1.1.3 ships `/usr/share/erhai-permissions/rootfs-manifest.tsv.gz` (mode, uid,
gid, path for every `/etc` path, every non-root/setuid/setgid path in the
system trees, and the top-level directories of the clean image) plus:

```sh
sudo erhai-permission-fix --audit     # read-only: show mismatches + setuid check
sudo erhai-permission-fix --apply     # restore owner/group/mode from manifest
sudo erhai-permission-fix --check     # exit 1 while anomalies remain
```

`--root DIR` works on an offline rootfs (tests). What `--apply` does:

- restores owner/group/mode for every manifest path that still exists
  (including `/etc` itself and the non-root exceptions above);
- restores the setuid/setgid bits on the known critical binaries from the
  manifest (`sudo`, `su`, `passwd`, `pkexec`, `mount`, `umount`,
  `dbus-daemon-launch-helper`, `ssh-keysign`, `polkit-agent-helper-1`,
  `fusermount3`, `chrome-sandbox`, …), because `chown` clears those bits;
- puts unknown non-root-owned paths under `/etc` back to root:root (unless in
  the shadow/ssl-cert/polkitd/sudoers/credstore exception trees; mode is
  preserved) and unknown non-root-owned paths under `/usr`, `/bin`, `/sbin`,
  `/lib*`, `/opt`, `/srv`, `/boot` back to root:root (mode/setuid preserved);
- **does not** touch user homes (`/home/*` contents), `/root`, `/var` user
  data or missing files.

**Never** run `chown -R root:root /etc /usr` as a shortcut: it clears setuid
bits (`sudo` breaks with “must be owned by uid 0 and have the setuid bit set”),
changes `/etc/shadow` to root:root (PAM/login breakage), and breaks
`ssl-cert`, `polkitd`, `messagebus` group ownership. Use the manifest tool.

## What else to check on a modified install

```sh
sudo erhai-system-audit
```

It reports:

- `/etc` owner and the manifest/setuid audit result;
- **Debian 13/trixie-backports leftovers** — the clean 1.1.x image has
  `libcamera0.8` only and **no** `gstreamer1.0-vaapi`; a 1.1.2 field system had
  `libcamera0.7 0.7.1-1~bpo13+1` and `gstreamer1.0-vaapi 1.26.2-1` (from an
  in-place upgrade or a trixie repo). Clean camera/media leftovers with:
  `sudo apt purge libcamera0.7 gstreamer1.0-vaapi && sudo apt autoremove`;
- apt sources mentioning trixie/bookworm/backports (a clean 1.1.x uses forky
  only; in-place upgrades should have converted them);
- the active desktop session and whether GNOME Shell is running
  (`erhai-torch` extension requires GNOME; KDE Plasma/Hyprland is supported as
  a desktop but has no erhai-torch UI — use `erhai-torch-ctl`);
- camera holders (libcamera is single-owner) and installed browsers/players;
- charger/USB power-supply online/wakeup state.

If the system was upgraded in place from 1.0.0 and carries trixie/backports
packages, a **fresh 1.1.3 install** is the clean baseline; purging leftovers
fixes media/desktop residue but does not restore every removed package.

## Why `/etc` ownership matters

`/etc` itself being 0755 erhai:erhai usually still lets root read it (root
bypasses permissions), but many tools check ownership/modes and root-owned
configs can stop being writable by package upgrades; combined with a cleared
setuid bit it breaks `sudo`, `passwd`, `pkexec`, polkit, PAM and login. Restore
with the manifest tool rather than a blanket chown.

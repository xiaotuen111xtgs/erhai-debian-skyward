# OBSOLETE — Debian 13 (trixie) backports and compatibility history

**These files are not used by the 1.1.x Debian forky builds.** They are kept for
reproducing the Debian 13 (trixie) 1.0.0 build, for rollback/reference, and to
document which workarounds were Debian-13-specific.

Since 1.1.0 the project targets **Debian forky (testing, Debian 14)** using
standard forky suites only (no backports, no package-version pins), so that the
rootfs dist-upgrades cleanly to Debian 14 stable, sid and later releases. When
Debian 14 becomes stable, builds switch back to stable (see `docs/BUILDING.md`).

## `debian13-backports/`

| Path | What it was | Why it is obsolete |
|---|---|---|
| `rootfs-work/` | trixie mmdebstrap builder, `packages.list` with `/trixie-backports`, `apt-preferences` pinning Mesa 26.1.6 / PipeWire 1.6.9 / WirePlumber 0.5.12 / libcamera 0.8 | forky provides Mesa 26.3.x, GNOME 51, PipeWire 1.6.12, WirePlumber 0.5.21, libcamera 0.8 and iio-sensor-proxy 3.9 natively; pins/backports block dist-upgrade |
| `rootfs-work/verify-rootfs.sh` | 314-check trixie verifier with exact `26.1.6-1~bpo13+1`, `0.7.1-1~bpo13+1`, GNOME 48 checks | replaced by version-agnostic `build/verify/verify_rootfs.py` (dynamic GNOME major, no version pins) |
| `erhai-mesa-a830-fix` | 8-byte Adreno 830 speedbin-ID patch for Debian Mesa **26.1.6** | forky's Mesa 26.3.2+ knows the A830 ID natively; no binary patching |
| `iio-sensor-proxy/` | private Ubuntu 3.9 `iio-sensor-proxy` backport + `80-erhai-ssc.conf` drop-in that replaced Debian 3.7's binary (Debian 3.7 was built without libssc) | forky's `iio-sensor-proxy` 3.9 depends on `libssc2`; the distribution binary is used with a small ordering/address-family drop-in only |
| `verify-rootfs.sh` | top-level copy of the trixie verifier | see above |
| `rootfs-work/{logs,packages-installed.*}` | 1.0.0 trixie build evidence | historical; current evidence is in `release/evidence/` |

The **1.0.0 release assets** (Debian 13, Mesa 26.1.6 backports) remain available at
<https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.0.0>.
A 1.0.0 user who wants 1.1.x should use the update pack published with 1.1.0
(`erhai-update-pack-1.0.0-to-1.1.0.tar.gz`): it updates the scripts, and its
`--dist-upgrade-forky` path converts the existing rootfs to forky in place;
a fresh 1.1.x Skyward install is the safer path for a clean forky base.

## What is intentionally *not* in OBSOLETE

- `build/scripts/erhai-bt-address` — the Python 3.13 HCI-bind fallback is
  version-agnostic and still useful on forky (`AF_BLUETOOTH`/libc fallback).
- `build/scripts/erhai-hw-diag`, `erhai-compat-report`, `matrix.json` — generic
  probes, updated for forky.
- Ubuntu kernel/firmware/modules and Skyward recovery — unchanged by the Debian
  release; see `build/overlay`, `build/skyward-ours`, `skyward-vendor-boot.patch`.

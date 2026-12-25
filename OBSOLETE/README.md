# OBSOLETE — Debian 13 (trixie) backports and compatibility history

**These files are not used by the 1.1.x Debian forky builds.** They are kept to
reproduce the Debian 13 (trixie) 1.0.0 build and to show which workarounds were
Debian-13/package-version-specific.

Since 1.1.0 the project targets **Debian forky (testing, Debian 14)** using
standard forky suites only (no backports, no package-version pins). The builder
is version-agnostic (`SUITE`/`UPDATE_SUITE`/`SECURITY_SUITE`); set `SUITE=stable`
when Debian 14 becomes stable.

## `debian13-backports/`

| Path | What it was | Why it is obsolete |
|---|---|---|
| `rootfs-work/` | trixie mmdebstrap builder, `/trixie-backports` package entries, apt pinning of Mesa 26.1.6 / PipeWire 1.6.9 / WirePlumber 0.5.12 / libcamera 0.8, trixie verifier, logs/inventory | forky provides GNOME 51, Mesa 26.3.2, PipeWire 1.6.12, WirePlumber 0.5.21, libcamera 0.8, iio-sensor-proxy 3.9 natively; pins/backports block dist-upgrade |
| `verify-rootfs.sh` / `verify_rootfs.py` | trixie verifier with exact `26.1.6-1~bpo13+1`, libcamera 0.7 checks, GNOME 48 checks | replaced by version-agnostic `build/verify/verify_rootfs.py` (dynamic GNOME major, no version pins) |
| `verify_package.py` | Debian 13 package verifier | replaced by `build/verify/verify_package.py` (forky label) |
| `rootfs-work/verify-rootfs.sh` | 314-check trixie verifier | see above |
| `erhai-mesa-a830-fix` | 8-byte Adreno 830 speedbin-ID patch for Debian Mesa **26.1.6** only | forky Mesa 26.3.2 knows `0xffff44050001` natively and contains both old/new IDs; no binary patch |
| `iio-sensor-proxy/` | private Ubuntu 3.9 `iio-sensor-proxy` + `80-erhai-ssc.conf` that replaced Debian 3.7 (built without libssc) | forky `iio-sensor-proxy` 3.9 depends on `libssc2`; distribution binary is used with an ordering/env drop-in. Stock libssc2 lacks the overlay's SSC suspend/batch tuning: `erhai-sensors-ssc-delivery` is a no-op (wake-up delivery) — accepted for 1.1.x; re-evaluate if power use matters |
| `erhai-iris-vaapi/` | custom `v4l2_drv_video.so`/`msm_drv_video.so` + docs (0.4.0, AV1 boundary patch) | forky ships **`qcom-va-driver` 1.1.0** (`qcom_drv_video.so` + `msm` alias); installing both conflicts on `msm_drv_video.so` |
| `overlay/install-overlay.sh` | trixie overlay installer with libcamera 0.4/Lut fallback and private iio/v4l2 checks | active `build/overlay/install-overlay.sh` is version-agnostic |
| `verify-rootfs_report-old.json` | 1.0.0 rootfs report | historical evidence |
| `rootfs-work/{logs,packages-installed.*}` | 1.0.0 trixie build evidence | historical; 1.0.0 release stays online |

The **1.0.0 release** (Debian 13, Mesa 26.1.6) remains at
<https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.0.0>.
1.0.0 users should use `erhai-update-pack-1.0.0-to-1.1.0.tar.gz`:
`--scripts-only` updates tools on Debian 13; `erhai-dist-upgrade-forky --yes`
converts in place (opt-in, backup, 20–40 min); a fresh 1.1.x install is safer.

## Intentionally not in OBSOLETE

- `erhai-bt-address` — Python 3.13/3.14 HCI bind fallback is version-agnostic.
- `erhai-hw-diag`, `erhai-compat-report`, matrix — generic; forky-aware.
- Ubuntu kernel/firmware/modules and Skyward recovery — unchanged by the Debian
  release (`build/overlay`, `build/skyward-ours`, `skyward-vendor-boot.patch`).
- GNOME 51 extension behaviour: active extensions carry 48–52 metadata; the
  kimpanel GNOME 51 patches are in the live overlay, not OBSOLETE.
- Camera/flashlight log observers (new in 1.1.1) and media patches
  (`build/media/`), not Debian 13 backports.

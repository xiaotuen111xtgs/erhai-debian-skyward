# Version-specific / Debian-13 backport audit — erhai Debian forky 1.1.0

**Auditor:** `version-audit` subagent  
**Workspace audited:** `/home/deepseekharness/debianforerhai` (read-only; only `build/audit/` written)  
**Snapshot time:** 2026-12-25 15:40–15:55 +08:00 (the workspace is being edited concurrently by other teammates; see §1.1)  
**Target release:** 1.1.0 — Debian forky (testing, Debian 14), GNOME 51, Mesa 26.3.x, libcamera 0.8, iio-sensor-proxy 3.9 + libssc2  
**User requirements audited against:**
1. After the forky build, create an `OBSOLETE/` folder with the old Debian 13 backporting scripts.
2. No scripts may be written for a specific version of packages (e.g. the GNOME 48 sensor backport), so users can `dist-upgrade` to Debian 14 stable, sid, 15+.
3. Future builds target forky testing until Debian 14 stable, then stable.

**Deliverables in this directory**

| File | Purpose |
|---|---|
| `build/audit/REPORT.md` | This report: full inventory, OBSOLETE layout/README, concrete rewrites, checklist. |
| `build/audit/proposed/OBSOLETE-README.md` | Draft `OBSOLETE/README.md` (extends the current `github/.../OBSOLETE/README.md`). |
| `build/audit/proposed/docs-forky-policy.md` | Drop-in wording for README/docs: forky policy, dist-upgrade, future stable switch, line map. |
| `build/audit/proposed/verify_rootfs.py` | Full version-agnostic reference rewrite of the final rootfs/image verifier (capability-based, `--base-only`, etc.). |
| `build/audit/proposed/verify-rootfs.sh` | Full generic shell verifier for the rootfs builder (replacement for the trixie 314-check script). |
| `build/audit/proposed/verify_rootfs.py.patch` | Gap patch against the **current** `build/verify/verify_rootfs.py` (as of 15:52). |
| `build/audit/proposed/install-overlay.sh.patch` | Patch against current `build/overlay/install-overlay.sh` (camera/IPA, distro iio/libssc, VA, notes). |
| `build/audit/proposed/erhai-hw-diag.patch` | Patch for remaining A830-patch wording/probe and `libcamera0.7` in `build/scripts/erhai-hw-diag`. |
| `build/audit/proposed/overlay-wording.patch` | Remaining GNOME/Debian-13/WirePlumber/tuned/bt-address wording + obsolete sensor env/drop-in cleanup. |
| `build/audit/proposed/check-no-version-pins.sh` | Executable verification checklist (§5). |

> **Patch base hashes (for rebase):**
> `install-overlay.sh` `af0b00438c00` (15:52), `verify_rootfs.py` `0e25baf4ae61` (15:52),
> `erhai-hw-diag` `2ab3a2164e84` (15:45), overlay wording files as of 15:50–15:52.
> `patch -p1 --dry-run` passed for all four patches at snapshot time. If another
> teammate edits those files first, re-run the dry-run and rebase (or use the full
> proposed scripts for `verify_rootfs.py`/`verify-rootfs.sh`).

---

## 0. Top actions (what to do, in order)

1. **Recover/finish the forky build and freeze the active tree.** The 15:39 forky build failed at **15:56** inside `hooks/customize.sh` (`install -d -m 0755 …/proc …/sys` → `Read-only file system`; mmdebstrap had `/proc`/`/sys` mounted during the hook). A teammate fixed `hooks/customize.sh:223-227` at 15:56:44 (`mkdir -p` for `proc`/`sys`, chmod only non-mounted dirs) and a customise rerun + `/tmp/forky-extras.sh` recovery (installing `qcom-va-driver`, `ffmpeg`, `gstreamer1.0-dav1d`, `ptyxis`, `lz4`, `gnome-terminal`, `gnome-shell`, purging xfce-polkit) completed/was in progress at 15:58. A clean rebuild (or finalisation of the recovered tree) is still required before treating the forky image as verified. `build/rootfs-work` in the workspace root is still the trixie builder; `github/erhai-debian-skyward/build/rootfs-work` is already forky. Move the workspace trixie dir to `OBSOLETE/debian13-backports/rootfs-work/` (or sync the github forky copy over it) before running the audit checklist.
2. **Apply/finish the active verifier fixes.** Current `build/verify/verify_rootfs.py` (15:52) is mostly version-agnostic but still hardcodes `libssc2`/`libcamera0.8`, requires `ipa/softisp`, checks only `sources.list`/`bpo13`, and does not reject private `libssc`/unit ExecStart overrides. Apply `verify_rootfs.py.patch` (or use the fuller `proposed/verify_rootfs.py`). Add the generic shell verifier `proposed/verify-rootfs.sh` to the forky builder (currently `verify-rootfs.sh` is absent, so `build-rootfs.sh` skips verification).
3. **Move the remaining Debian-13 payloads out of the active overlay:** `build/overlay/usr/lib/erhai/sensors/lib/libssc.so.2`, `build/overlay/usr/share/libcamera/ipa/simple/{sc1300cs,sc820cs}.yaml`, `build/overlay/usr/sbin/erhai-sensors-ssc-delivery` (and the `EnvironmentFile` in `80-erhai-ssc.conf`). **Verified:** forky's distro `libssc2`/`iio-sensor-proxy 3.9` does **not** read `SSC_SUSPEND_MODE`/`SSC_BATCH_PERIOD_US`/`SSC_FLUSH_PERIOD_US` (those strings exist only in the old private `libssc.so.2`), so keeping the env override would be a silent no-op. **Keep** `libhexagonrpc.so.0.5`, `hexagonrpcd`, `ssccli`, `ssc-sample-gate`, `sleep-streams`, and a drop-in that only adds `Requires/After=erhai-sensors-gate.service` (forky's unit already has `ExecStart=/usr/libexec/iio-sensor-proxy` and `AF_QIPCRTR`).
4. **Remove the remaining A830-patch semantics from `erhai-hw-diag`** (lines 378–390, 431, 441 report `:A830-patched`/`:unpatched`; line 702 hardcodes `libcamera0.7`). Apply `erhai-hw-diag.patch`. `build/scripts/erhai-mesa-a830-fix` is already out of the active tree (release v1.0.0 copy remains in `release/erhai-dualboot-scripts/`, which is historical).
5. **Fix the forky builder leftovers** (low risk, wrong paths otherwise): `build/forky-build/rootfs-work/apply-overlay.sh:43-44` defaults to `build/forky-build/{overlay,debian-rootfs}` (neither exists; overlay is `build/overlay`, rootfs is `forky-build/forky-rootfs`), `finalize-upower.sh:5,18` and `post-build-salvage.sh:5` default to `debian-rootfs`/trixie wording, `build-rootfs.sh:26-29` header still lists `build/debian-rootfs`/`build/rootfs-work`. `build/forky-build/rootfs-work/packages.list:143,178` explicitly names `libcamera0.8` and `libssc2`; both are already pulled by `libcamera-ipa`/`gstreamer1.0-libcamera`/`pipewire-libcamera` and `iio-sensor-proxy → libssc2`, so drop them to avoid versioned package names (recommended, not blocking).
6. **Align the new scripts' default paths and labels:** `build/build-rootfs-image.sh:11,14` and `build/verify/verify_rootfs.py:13-14` expect `build/forky-rootfs` and `build/rootfs-forky.img`; the actual forky tree is `build/forky-build/forky-rootfs` (copy/symlink it or pass `ROOTFS`/`--root`). `build/pack/build-skyward-pack.sh:14-17` and `verify_package.py:8-10` correctly parameterise forky labels but need docs for the `stable` switch (`DISTRO_NAME`/`DISTRO_VERSION`/`DISTRO_CODENAME`/`PACKAGE_NAME`).
7. **Generalise/extend GNOME extension metadata beyond 52.** Teammate `gnome-ext` updated all three metadata files to `["48","49","50","51","52"]` and fixed `kimpanel` for GNOME 51. For Debian 15+ dist-upgrade, either extend the range (e.g. 48–55) or update metadata at build/overlay-install time from the installed `gnome-shell` major; otherwise extensions silently stop loading after a future GNOME bump. `90_erhai-power`/`95_erhai-desktop`/WirePlumber/comments still say Debian 13/GNOME 48; `overlay-wording.patch` fixes those. **Important:** forky GNOME 51's `GsdPowerButtonActionType` enum still has only `nothing/suspend/hibernate/interactive` (verified in `usr/share/glib-2.0/schemas/org.gnome.settings-daemon.enums.xml`), so **do not** set `power-button-action='lock'`; keep the current default and only update the comment.
8. **Move the trixie evidence/reports/docs to OBSOLETE and regenerate forky evidence.** `release/evidence/*`, `build/verify/{rootfs_report.json,verify_rootfs.log,package_report.json,package_verify.log}`, `build/rootfs-report.md`, `build/overlay-report.md`, `build/scripts-report.md`, `build/compat/{ubuntu-vs-debian-gap.md,ubuntu-debian-package-diff.txt,first-run/}`, `build/rootfs-work/{logs,packages-installed.*}`, `build/driver-work/libcamera-0.4` and the v1.0.0 docs must not be presented as current 1.1.0 evidence. See §7/§2.
9. **Rewrite README/docs for forky policy + dist-upgrade + future stable switch** using `proposed/docs-forky-policy.md`. Currently `README.md`, `release/README.md`, `github/.../README.md`, all `docs/*.md`, `BUILD_REPORT.md`, `build/scripts/README.md` and `CHANGELOG`/`release-notes` are still v1.0.0 Debian-13 text (mtime 2026-12-24).
10. **Sync the published GitHub tree and CI:** `github/erhai-debian-skyward` has commit `328a3f6` (forky rootfs-work + initial OBSOLETE) plus uncommitted work; `build/overlay`, `build/verify`, `build/scripts`, `docs`, `README`, `.github/workflows/ci.yml` there are still the old/trixie copies. `ci.yml:38` still lists removed `build/scripts/erhai-mesa-a830-fix`. Tests were already updated (`test-erhai-compat-report.sh` passes 39/39 and checks the matrix's forky GPU wording), but `build/scripts/tests/{lib.sh:311,test-skyward-status.sh:100,test-skyward-store-extract.sh:62-63}` still use synthetic `Debian 13` fixtures (harmless; optionally refresh).

---

## 1. Current state and concurrent work

### 1.1 What changed while this audit ran (15:39–15:55)

Other teammates are actively editing the shared tree. Observed at snapshot time:

- `github/erhai-debian-skyward` commit `328a3f6` ("forky: add Debian forky rootfs builder; move Debian 13 backports to OBSOLETE"): forky `build/rootfs-work`, `OBSOLETE/debian13-backports/{rootfs-work,erhai-mesa-a830-fix,iio-sensor-proxy,overlay/install-overlay.sh,verify-rootfs.sh}`, `OBSOLETE/README.md`; uncommitted: `OBSOLETE/debian13-backports/{overlay,verify_rootfs.py,verify_package.py,verify-rootfs_report-old.json}`, forky adjustments to `build/rootfs-work/{build-rootfs.sh,hooks/setup.sh,packages.list,sources.list}`. `docs/` and `README.md` there are still v1.0.0.
- `build/verify/verify_rootfs.py` was rewritten (15:45/15:52); `build/verify/verify_gnome_extensions.py` added (15:52); `build/verify/verify_package.py`, `build/scripts/erhai-hw-diag` (line 427 only), `build/compat/matrix.json` (GPU + sensor rows), `build/build-rootfs-image.sh`, `build/pack/build-skyward-pack.sh`, `build/scripts/tests/test-erhai-compat-report.sh` were updated.
- `build/overlay/install-overlay.sh` camera 0.4/Lut fallback removed, private iio check removed (15:43–15:52); `build/overlay/usr/lib/erhai/sensors/libexec/iio-sensor-proxy` removed; drop-in updated (still has obsolete `EnvironmentFile`); all three extension metadata files extended to 48–52; `kimpanel` patched for GNOME 51; `99_erhai-extensions` updated.
- `build/scripts/erhai-mesa-a830-fix` moved out of active (release v1.0.0 copy remains); `build/rootfs-work` in workspace is still trixie; `build/forky-build/rootfs-work` is the forky builder; `update-packs/` added at workspace root; `build/boot-assets/` added.
- **Forky build status:** the 15:39 build failed at 15:56 in `hooks/customize.sh` (`install -d` over mounted read-only `/proc`/`/sys`); `customize.sh:223-227` was fixed at 15:56:44 (use `mkdir -p` for `proc`/`sys`; chmod only the other dirs). The existing rootfs was customised by a rerun and `/tmp/forky-extras.sh` was adding `qcom-va-driver`, `ffmpeg`, `gstreamer1.0-dav1d`, `ptyxis`, `lz4`, `gnome-terminal`, `gnome-shell` and purging `xfce-polkit` at 15:58 (mounts `/proc`,`/sys`,`/dev` were still active). A clean rebuild/finalisation is needed before verification. Key forky package facts below were verified from the unpacked rootfs and the forky apt `Packages` list; re-check once finalised.

### 1.2 Verified forky facts used by the recommendations

| Component | Forky (observed) | Consequence |
|---|---|---|
| os-release | `PRETTY_NAME="Debian GNU/Linux forky/sid"`, `VERSION_CODENAME=forky`, **no `VERSION_ID`**, `/etc/debian_version=forky/sid` | Do not require `VERSION_ID`; check `ID=debian` + codename; pack labels must be parameterised (already done). |
| GNOME Shell / GDM / GSD | `gnome-shell 51.0-4+b1`, `gdm3 51.2-1`, `gnome-settings-daemon 51.0-2` | Dynamic major = 51; extension metadata must include 51+; `GsdPowerButtonActionType` still lacks `lock`. |
| Mesa | `26.3.2-2`; `libgallium-26.3.2-2.so` and `libvulkan_freedreno.so` contain **both** `0xffff44050000` and `0xffff44050001` | Require the A830 wildcard **present**, not "old ID absent"; do not install the patcher. |
| iio-sensor-proxy / libssc | `iio-sensor-proxy 3.9-1` depends on `libssc2 (>= 0.4.2)`; `libssc2 0.4.4-2.1`; unit `ExecStart=/usr/libexec/iio-sensor-proxy`, `RestrictAddressFamilies=AF_UNIX AF_LOCAL AF_NETLINK AF_QIPCRTR` | Use distro binary + libssc2; drop-in only needs `Requires/After=erhai-sensors-gate.service`; no private iio/libssc. |
| Private libssc env | distro `libssc.so.2`/`iio-sensor-proxy` contain no `SSC_SUSPEND_MODE` / `SSC_BATCH_PERIOD_US` / `SSC_FLUSH_PERIOD_US`; only the old overlay `libssc.so.2` does | Archive `erhai-sensors-ssc-delivery` + `EnvironmentFile`; they would silently do nothing. |
| libcamera | only `libcamera0.8 0.8.0-4`, `libcamera-ipa 0.8.0-4`, `libcamera-tools`, `gstreamer1.0-libcamera`, `pipewire-libcamera`; `ipa/` has `mali-c55,rkisp1,rpi,softisp,vimc` (no `simple`) | `ipa/simple` and the 0.4/Lut fallback are obsolete; verify YAMLs in detected `soft*` dirs. |
| PipeWire / WirePlumber | `pipewire 1.6.12-1+b1`, `wireplumber 0.5.21-1` | No exact-version asserts; `node.name` speaker rule still valid. |
| Python / libc | Python `3.14.8-1`, libc6 `2.44-6` | BT helper uses native tuple bind; libc fallback is harmless for Python < 3.14. |
| GStreamer / VA | `gstreamer1.0-plugins-bad 1.28.10-3` provides `libgstva.so`; `gstreamer1.0-vaapi` **absent**; `gnome-session-xsession` **absent** | Do not require `gstreamer1.0-vaapi` or `gnome-session-xsession` (old trixie verifier did); `libgstva.so` check is valid. |
| libva / iris VA | `libva2 2.24.1-2` (VA-API 1.24); overlay driver exports `__vaDriverInit_1_0` and `__vaDriverInit_1_23` | Accept any `__vaDriverInit_1_*` in vainfo output; retest the driver against libva 2.24 on device/build. |
| Other | `systemd-zram-generator 1.2.1-2+b2` at `usr/lib/systemd/system-generators/zram-generator`; no `libhexagonrpc` in Debian; `libglib2.0-0t64`, `libqmi-glib5`, etc. still current names | Keep private hexagonrpc payload; zram check path unchanged; avoid duplicating `t64`-named packages in verifier lists where a family/`packages.list` check suffices. |

### 1.3 Path/layout mismatches to settle before integration

- Forky rootfs: actual `build/forky-build/forky-rootfs`; new `build/build-rootfs-image.sh` defaults to `build/forky-rootfs`, new `build/verify/verify_rootfs.py` defaults to `build/forky-rootfs`. Either move/symlink the forky tree to `build/forky-rootfs` or pass `ROOTFS=`/`--root`; the proposed verifier auto-detects both.
- Forky builder: `build/forky-build/rootfs-work`; published forky copy: `build/rootfs-work` (github repo); workspace `build/rootfs-work` still trixie. Decide one active location (recommended: `build/rootfs-work` = forky, trixie under `OBSOLETE/debian13-backports/rootfs-work/`; keep `build/forky-build/` as scratch/output).
- OBSOLETE location: currently only `github/erhai-debian-skyward/OBSOLETE/`. For consistency create the same `OBSOLETE/` at the workspace/repo root (or make the github tree the single source of truth and copy it into the release/workspace build); do not let two divergent OBSOLETE copies exist.
- `build/rootfs-work` workspace copy is root-owned/executable-masked; moving requires sudo.

---

## 2. Full inventory of Debian-13 / backport / version-specific items

Legend: **Move** = move to `OBSOLETE/debian13-backports/...`; **Generalize** = keep active, remove version pin/assert/backport; **Delete** = remove; **Keep** = not Debian-package-version-specific (project kernel/firmware/asset); **Done** = already handled at snapshot time (still listed so the next reviewer can verify).

### 2.1 `build/rootfs-work/` (workspace copy: still trixie; move after forky freeze)

| Path:line | Why version-specific | Action |
|---|---|---|
| `build/rootfs-work/build-rootfs.sh:2-13` | "Debian 13 (trixie)"; GNOME/PipeWire 1.6/WirePlumber 0.5.12/libcamera 0.7+0.8/Mesa 26.1.6 from `trixie-backports` | Move dir → `OBSOLETE/debian13-backports/rootfs-work/`; forky builder is `build/forky-build/rootfs-work` (github copy already forky) |
| `build/rootfs-work/build-rootfs.sh:88,99` | `trixie` mmdebstrap suite | Move (forky copy uses forky) |
| `build/rootfs-work/build-rootfs.sh:26-29,171-172` | Output/next docs hardcode `build/debian-rootfs`, `build/rootfs-work` | Move; forky copy needs header path update (`build/forky-build/rootfs-work/build-rootfs.sh:26-29`) |
| `build/rootfs-work/sources.list:1-7` | `trixie`, `trixie-updates`, `trixie-backports`, `trixie-security` | Move; forky sources.list is clean (no backports) |
| `build/rootfs-work/apt-preferences:1-9` | `Pin: version 26.1.6-1~bpo13+1`, `Pin-Priority: 990`, `Pin: release n=trixie-backports` | Move; forky `apt-preferences` is intentionally empty (comments only) |
| `build/rootfs-work/packages.list:1-3,110-120,125-132,146,155-159,174` | `/trixie-backports` suffixes; exact `libcamera0.7`, `libcamera0.8`; `gstreamer1.0-vaapi`; `gnome-session-xsession` | Move; forky list already dropped `libcamera0.7`/`vaapi`/`xsession`; drop `libcamera0.8` + `libssc2` (see §2.7) |
| `build/rootfs-work/hooks/setup.sh:2,7-8,16-21,23-30` | Installs trixie sources + pins + `APT::Default-Release "trixie"` | Move; forky hooks/setup.sh clean |
| `build/rootfs-work/hooks/customize.sh:2` | "Debian 13" wording only (logic generic) | Move with dir; forky copy already reused |
| `build/rootfs-work/verify-rootfs.sh` (480 lines; key: 2,73-76,128-131,151-165,168-170,174,184-191,331,378-381,428-440,455-456) | trixie os-release; exact Mesa 26.1.6, PipeWire 1.6.9, WirePlumber 0.5.12, libcamera 0.7.1/0.8.0 asserts; trixie sources/pins; GNOME 48 checks; `gstreamer1.0-vaapi`/`gnome-session-xsession`; 0.8/0.7 IPA asserts; exact Mesa chroot smoke | Move to OBSOLETE; replace with `proposed/verify-rootfs.sh` (or unified verifier) |
| `build/rootfs-work/finalize-upower.sh:5-8,18` | Debian-13 upower dependency rationale; default `debian-rootfs` | Move; forky copy (`build/forky-build/rootfs-work/finalize-upower.sh:5,18`) needs wording/default fix |
| `build/rootfs-work/post-build-salvage.sh:5,17-18,24` | Default `debian-rootfs`; trixie salvage note | Move; forky copy defaults/path fix |
| `build/rootfs-work/apply-overlay.sh:43-44,59-64` | Default `debian-rootfs`; trixie wireless-regdb comment | Move; forky copy has wrong defaults (`build/forky-build/rootfs-work/apply-overlay.sh:43-44`) |
| `build/rootfs-work/misc/` (chrony NTS certs/sources, zram) | Generic; already copied to `build/forky-build/rootfs-work/misc/` | Move with rootfs-work (or keep generic copy active) |
| `build/rootfs-work/{logs,packages-installed.tsv,packages-installed.txt,build-result.txt}` | trixie build evidence | Move to `OBSOLETE/debian13-backports/rootfs-work/` or `evidence/` |

### 2.2 `build/verify/` and other verifier/build scripts

| Path:line | Why version-specific | Action |
|---|---|---|
| `build/verify/verify_rootfs.py` (current 211 lines; key 13-16, 58-74, 78-83, 119-131, 134-149, 151-154, 157-164, 171-172, 179-180, 191-202, 206) | **Still current active issues:** defaults `build/forky-rootfs`/`rootfs-forky.img`; `notable` includes `libssc2` (line 62); Mesa `>= 26.3`/GNOME `>= 50` floors (ok as capability floors); `iio-sensor-proxy 3.9+ (libssc built in)` requires literal `libssc2` (line 74); checks only `sources.list` (not `sources.list.d`), only `bpo13` (line 83), only `preferences.d/Pin:` (line 79), only `80-erhai-apt` (line 81); hardcodes `ipa/softisp/sc820cs.yaml` (line 127); `iio` only checks two binary paths and drop-in lacks ExecStart (no distro `Depends`/unit/AF_QIPCRTR/private-`libssc` check); report `versions` hardcodes `libssc2`/`libcamera0.8` (line 206); `--packages` unused; image is mandatory | Apply `proposed/verify_rootfs.py.patch`; or replace with `proposed/verify_rootfs.py` (fuller, capability-based, auto-detect paths, `--base-only`, dynamic libcamera/IPA, generic libssc, no private backports) |
| `build/rootfs-work/verify-rootfs.sh` (workspace) / absence in forky | trixie-only 314-check script; `build-rootfs.sh` calls `$WORKDIR/verify-rootfs.sh` if present, so forky base verification is silently skipped | Move old script to OBSOLETE; install `proposed/verify-rootfs.sh` in active forky builder; run it from `build-rootfs.sh` |
| `build/verify/verify_package.py:8-10,40-44,51-54` | Defaults `debian14-forky-skyward-erhai.zip`; checks 8 GB min, `not Debian 13/trixie` via `'13' not in version`; hardcoded boot/vendor/init hashes (has `--skip-boot-hashes`) | Keep parameterisation; optionally derive label check from manifest `codename` instead of substring `'13'`; document `--skip-boot-hashes`; update evidence |
| `build/verify/test-bt-address-bind.sh:2-4,37,39,43` | Labels/comment "Debian 13 Python 3.13" / "Ubuntu 26.04 Python 3.14"; static guard requires ctypes fallback | Generalize labels: "rootfs Python (forky 3.14 / trixie 3.13 fallback)"; keep static fallback guard (code is version-agnostic) |
| `build/verify/test-debian-qemu.sh:2` | Comment "Debian 13 rootfs image"; image path defaults `rootfs.img` | Update comment/path to forky image (`rootfs-forky.img` or env); behavior generic |
| `build/verify/verify_boot.py`, `test-sensor-import.sh`, `verify_gnome_extensions.py` | Generic/project assets (kernel hashes, sensor registry, GNOME 51 extension lint); `verify_gnome_extensions.py` intentionally mentions GNOME 51 | Keep |
| `build/verify/{rootfs_report.json,verify_rootfs.log,package_report.json,package_verify.log,boot_report.json,verify_boot.log,bt-address-bind-test.log,sensor-import-test.log,skyward-parser-check.log}` | v1.0.0 trixie evidence (exact versions/GNOME 48 in rootfs/package reports) | Move to `OBSOLETE/debian13-backports/verify-trixie/` or `evidence/`; regenerate forky reports |

### 2.3 `build/overlay/` (installer + payload + GNOME)

| Path:line | Why version-specific | Action |
|---|---|---|
| `build/overlay/install-overlay.sh:4` | "Debian 13 overlay" | Generalize ("Debian forky/testing or later; Debian 13 workarounds in OBSOLETE") — in `install-overlay.sh.patch` |
| `build/overlay/install-overlay.sh:11,14,23-24` | `build/debian-rootfs` default; "camera IPA … libcamera >= 0.7" | Generalize + mention `--root build/forky-build/forky-rootfs`; patch |
| `build/overlay/install-overlay.sh:85-107` | `libcamera_versions` parses exact `libcamera.so.0.*`; says `0.7+`, `ipa/softisp and ipa/simple`; no dynamic IPA dir selection | Replace with `libcamera_ipa_dirs` (soft*/simple) + copy `softisp/*.yaml` into detected dirs; remove version floor; patch |
| `build/overlay/install-overlay.sh:203` | Hardcoded kernel release `7.4.0-rc2-erhai-dev-…` in verify | Derive from single `usr/lib/modules/*` dir (project asset); patch |
| `build/overlay/install-overlay.sh:204-333` | Checks **no distro iio/libssc**, **no private libssc**, **no ExecStart override**, **no camera IPA YAMLs**; unit ExecStart scan is generic | Add §1b/1c checks (camera Adjust YAMLs, distro iio + libssc, private payloads, unit ExecStart); patch |
| `build/overlay/install-overlay.sh:425-456` | `__vaDriverInit_1_0`/`_1_23`, "libva 1.22", `driver-work/iris-va-libva222-test.log` | Accept any `__vaDriverInit_1_*`; generic message; remove `driver-work` path; patch |
| `build/overlay/install-overlay.sh:492-495` | Notes mention GNOME Shell extensions (updated); add distro iio note | Patch adds sensor note |
| `build/overlay/usr/lib/erhai/sensors/libexec/iio-sensor-proxy` | Private Ubuntu 3.9 iio backport | **Done:** removed from active; in `github/.../OBSOLETE/debian13-backports/iio-sensor-proxy/bin/` |
| `build/overlay/usr/lib/erhai/sensors/lib/libssc.so.2` | Private libssc 0.4.4 with erhai delivery/batching env patches; distro `libssc2` now provides `libssc.so.2` | **Move** to `OBSOLETE/debian13-backports/libssc-0.4.4/`; active overlay must not ship it |
| `build/overlay/usr/lib/systemd/system/iio-sensor-proxy.service.d/80-erhai-ssc.conf:1-28` | Updated to no ExecStart override, but still has `EnvironmentFile=-/run/erhai-sensors-ssc/env` and comments referencing private backport | Patch (`overlay-wording.patch`): keep only `Requires/After=erhai-sensors-gate.service`; remove env file; update comment |
| `build/overlay/usr/sbin/erhai-sensors-ssc-delivery` | Writes `SSC_SUSPEND_MODE`/`SSC_BATCH_PERIOD_US`/`SSC_FLUSH_PERIOD_US`; only the private libssc reads them | **Move** to `OBSOLETE/debian13-backports/libssc-0.4.4/` (removing it also removes its 0.4.4 comment) |
| `build/overlay/usr/share/libcamera/ipa/simple/{sc1300cs,sc820cs}.yaml` | libcamera 0.7-only `ipa/simple`; forky has only `softisp` | **Move** to `OBSOLETE/debian13-backports/libcamera-0.4-and-0.7/ipa-simple-0.7/`; active overlay keeps `ipa/softisp` |
| `build/overlay/usr/share/libcamera/ipa/softisp/{sc1300cs,sc820cs}.yaml` | Active 0.8/camera Adjust YAMLs | Keep |
| `build/overlay/usr/share/doc/erhai-sensors/build.json`, `copyright` | List private `libssc 0.4.4`, `iio-sensor-proxy 3.9` as bundled sources; still list many Ubuntu build packages | Update provenance to "hexagonrpc bundled; iio-sensor-proxy/libssc from Debian"; move old copies to OBSOLETE (optional) |
| `build/overlay/usr/share/gnome-shell/extensions/{charge-indicator,kimpanel,erhai-torch}/metadata.json` | `charge-indicator`/`kimpanel` were 48-50; **teammate updated to 48-52**; `erhai-torch` 48-52 | Keep 51; **extend range** (e.g. 48–55) or auto-update at build time for Debian 15+; current `48-52` will disable extensions on GNOME 53+ |
| `build/overlay/usr/share/gnome-shell/extensions/erhai-torch@erhai.local/extension.js:38,365-370` | GNOME 48 workaround (`menuButtonAccessibleName` omitted) + GNOME-48 comment; forky GNOME 51 port done by gnome-ext | Keep code; generalize comment (or document in OBSOLETE); verify on GNOME 51 |
| `build/overlay/usr/share/gnome-shell/extensions/kimpanel@kde.org/extension.js` | GNOME 51 `StBoxLayout:vertical` / `Meta.lock_layout_group` patches added by gnome-ext | Keep; archive v1.0.0 copy in `OBSOLETE/.../gnome-48/` |
| `build/overlay/usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override:1-29` | Updated by gnome-ext; still says "Debian 13 trixie ships 48, Debian 14 forky ships 51" (historical wording OK) and lists 48-52 | Keep; update comment to "current GNOME 51+, metadata range through 55" if range extended |
| `build/overlay/usr/share/glib-2.0/schemas/90_erhai-power.gschema.override:1-15` | "Debian 13 / GNOME 48"; says locking is 49/50 behaviour; actually forky GSD 51 enum **still** lacks `lock` | Patch `overlay-wording.patch`: keep `lock-enabled=true` only, generalize comment, note forky GSD 51 enum check; move old copy to OBSOLETE/gnome-48 |
| `build/overlay/usr/share/glib-2.0/schemas/95_erhai-desktop.gschema.override:1-7` | "Debian 13 / GNOME 48" header | Patch header to current release (content generic) |
| `build/overlay/usr/share/wireplumber/wireplumber.conf.d/51-erhai-speaker.conf:6-14` | "Debian 13 ships WirePlumber 0.5.12 (trixie-backports)"; forky 0.5.21 matches `alsa.card_name` too | Patch comment (rule unchanged; works on 0.5.x); move old comment copy not needed |
| `build/overlay/usr/lib/systemd/system/tuned-ppd.service.d/50-erhai-profiles.conf:6-9` | "Debian 13 ships tuned-ppd 2.25.1"; forky 2.27.0 still owns `/etc/tuned/ppd.conf` | Patch comment (generic 2.25/2.27); verify bind target in forky |
| `build/overlay/usr/sbin/erhai-bt-address:60-68,209-212` | Python 3.13 / Debian 13 comments; code is version-agnostic fallback | Patch comments; keep code (forky Python 3.14 uses native tuple) |
| `build/overlay/usr/share/erhai-sensors/hexagonrpcd/sensors/...`, `libhexagonrpc.so.0.5`, `bin/hexagonrpcd`, `bin/ssccli`, `erhai-sensors-gate/rpcd/sleep`, `ssc-sample-gate`, `sleep-streams`, `81-erhai-sensors.rules` | Payload/hardware/SSC stack; no distro replacement | Keep |
| `build/overlay/usr/share/doc/erhai-iris-vaapi/source.json` | `"version": "0.4.0+git.4125b11-2"` is the Iris VA project version, not a Debian package | Keep; retest driver with forky libva 2.24 |
| `build/driver-work/libcamera-0.4/` | Lut-compatible IPA fallback for libcamera 0.4 (referenced by old installer) | **Move** to `OBSOLETE/debian13-backports/libcamera-0.4-and-0.7/driver-work/libcamera-0.4/`; archive `driver-work/{materialize.sh,merged-checks.sh,verify-elf-arm64.py,merged-rootfs}` with trixie evidence; keep `iris-src`/`va-test` if needed for VA rebuilds |

### 2.4 `build/scripts/` (active diagnostics, removed A830 fix, tests, README)

| Path:line | Why version-specific | Action |
|---|---|---|
| `build/scripts/erhai-mesa-a830-fix` | Patches Mesa **26.1.6** tables; error strings require "Debian Mesa 26.1.6"; `0xffff44050001`; backups under `/var/lib/erhai/mesa-a830-backup` | **Done:** absent from active workspace (`release/erhai-dualboot-scripts/` still has v1.0.0 copy; archive); remove from README/CI/release scripts list |
| `build/scripts/erhai-hw-diag:378-390` | Detects "Mesa A830 wildcard patch on disk" and labels `:A830-patched`/`:unpatched`; assumes binary patching | Patch: report Mesa package version + `:A830-wildcard`/`:no-A830-wildcard`; patch file `erhai-hw-diag.patch` |
| `build/scripts/erhai-hw-diag:427` | Message updated (15:45) to "forky Mesa 26.3+ supports Adreno 830 natively; run erhai-gpu-diag" | Keep; patch refines to "check /dev/dri, adreno driver, Mesa version and GPU firmware" |
| `build/scripts/erhai-hw-diag:431,441` | Uses `patched` variable for `partial` status and `mesa=` detail | Patch to `a830` list + `mesa_version` |
| `build/scripts/erhai-hw-diag:702` | `ipa = self.present(['libcamera-ipa','libcamera0.7','gstreamer1.0-libcamera'])` — hardcoded `libcamera0.7`; forky has 0.8 only | Patch: dynamic `pkgs_matching(r'^libcamera[0-9]')` + libcamera-ipa/gstreamer; add helper |
| `build/scripts/erhai-gpu-diag`, `erhai-bt-diag`, `erhai-compat-report`, `skyward-*` | Generic diagnostics/switch scripts; no Debian package pin found | Keep (generic); `erhai-gpu-diag` can stay as-is |
| `build/scripts/erhai-hw-diag:29` `VERSION='1.0'` | Release version label (not Debian); bump to `1.1` optional | Optional generalize |
| `build/scripts/tests/test-erhai-compat-report.sh` | Updated: line 149 now checks matrix forky GPU wording, not `erhai-mesa-a830-fix`; test passes 39/39 | Keep; optionally update synthetic `os_release` trixie baseline at line 54 to forky |
| `build/scripts/tests/lib.sh:311`, `test-skyward-status.sh:100`, `test-skyward-store-extract.sh:62-63` | Synthetic Skyward manifest fixtures use `Debian 13`/`13 (trixie)` | Keep or refresh to forky labels; parser tests are label-agnostic |
| `build/scripts/tests/test-skyward-request-debian.sh:22,60,70-71` | `custom-13`/`debian-13_test.v1` are arbitrary ids testing parser char set | Keep |
| `build/scripts/README.md:5,554-563,571-574` | Debian 13 intro; GPU `erhai-mesa-a830-fix` section; "Debian 13/Python 3.13" wording | Rewrite per `docs-forky-policy.md` §8; archive v1.0.0 copy under OBSOLETE/docs-v1.0.0 |
| `release/erhai-dualboot-scripts/{erhai-mesa-a830-fix,README.md,tests/*,compat/matrix.json}` | v1.0.0 release copies (`erhai-mesa-a830-fix`; README still Debian 13; tests old copies) | Historical v1.0.0 release assets; do not ship in 1.1.0; either keep release/ as v1.0.0 archive or move to `OBSOLETE/debian13-backports/release-v1.0.0/` |

### 2.5 `build/build-rootfs-image.sh`, `build/pack/`, `build/verify/verify_package.py`, `github/.../tools/`

| Path:line | Why version-specific | Action |
|---|---|---|
| `build/build-rootfs-image.sh:2-6` | Comment now says forky + "old Debian 13 Mesa 26.1.6 A830 fix moved to OBSOLETE" (updated 15:53) | Done (docs wording fine) |
| `build/build-rootfs-image.sh:11,14` | Defaults `build/forky-rootfs`, `build/rootfs-forky.img`; actual forky tree `build/forky-build/forky-rootfs` | Fix path (or move/copy forky tree); document `ROOTFS=` |
| `build/build-rootfs-image.sh:39-40` | Installs new optional `erhai-camera-diag`/`erhai-flashlight-diag`/`erhai-media-diag`/`erhai-torch-state`; no `erhai-mesa-a830-fix` | Keep; verify files exist before expecting them (loop guards `[ -f ]` — fine) |
| `build/build-rootfs-image.sh:47-48` | A830 comment; no patch applied | Done; remove historical comment if desired (or keep pointing to OBSOLETE) |
| `build/build-rootfs-image.sh:110-111` | Copies `build/assets/README.firstboot.md` and root `README.md` into image | Update `README.firstboot.md:1` ("Debian 13 + Skyward") and the README content before building 1.1.0 image |
| `build/pack/build-skyward-pack.sh:14-17` | Defaults `PACKAGE_NAME=debian14-forky-skyward-erhai`, `DISTRO_NAME=Debian 14 (forky)`, `DISTRO_VERSION=14 (forky)`, `DISTRO_CODENAME=forky` (parameterised; 15:44) | Keep; document `DISTRO_*`/`PACKAGE_NAME` overrides for stable switch; archive old `system.toml`/manifest in OBSOLETE |
| `build/pack/build-skyward-pack.sh:31-32` | Manifest comment "dist-upgrades to Debian 14 stable/sid/later" — good; slight wording (rootfs is forky testing now) | OK; optionally rewrite "forky/testing now; Debian 14 stable later" |
| `build/pack/build-skyward-pack.sh:11-13` | Boot assets default `../boot-assets/{boot,init_boot,vendor_boot}.img`; `build/boot-assets/` exists | Keep (project assets) |
| `build/pack/system.toml:1,5-6` | Old v1.0.0 `Debian 13`/`13 (trixie)`; regenerated by new pack script | Move old to OBSOLETE/pack-v1.0.0; regenerate |
| `build/pack/debian13-skyward-erhai.manifest.json`, `build-pack.log` | v1.0.0 artifacts | Move/archive; regenerate `debian14-forky-...` |
| `build/verify/verify_package.py:8-10,44,50-54` | Defaults forky names; `'13' not in version` label check; boot hashes; 8 GB min | Keep parameterised; optionally replace `'13'` substring check with manifest/codename consistency; update report output |
| `github/erhai-debian-skyward/tools/release-assets.sh:24,34,37,43-44,53-54,68` | Hardcodes `debian13-skyward-erhai.zip`, `v1.0.0`, title "erhai Debian 13 + Skyward …" | Parameterise package name/tag (or use manifest `package`); for 1.1.0 use `debian14-forky-...`/`v1.1.0`; keep v1.0.0 assets untouched |
| `github/erhai-debian-skyward/release/ASSETS.md`, `release-notes/v1.0.0.md`, `CHANGELOG.md:3-43` | v1.0.0 asset/version history | Keep v1.0.0 as history; add `v1.1.0.md` + CHANGELOG entry; update `ASSETS.md`/release tooling for 1.1.0 |

### 2.6 `build/compat/` (matrix active; gap study/first-run trixie evidence)

| Path:line | Why version-specific | Action |
|---|---|---|
| `build/compat/matrix.json:54-60` | GPU row updated (15:45): `suggest` says "确认 Mesa ≥ 26.3（forky 原生支持 Adreno 830；无二进制补丁）"; `ubuntu` says "Debian forky 26.3+ 原生支持 A830（旧 26.1.6 补丁已移入 OBSOLETE）" | **Done** for the GPU message/row; optionally reword "Mesa ≥ 26.3" to "当前 Mesa 原生支持" and update `详见 GPU-ANALYSIS-A830.md` to point to OBSOLETE/evidence; no `erhai-mesa-a830-fix` remains |
| `build/compat/matrix.json:274-279` | Sensor rows updated (15:45): `suggest` says "发行版 iio-sensor-proxy 3.9（内置 libssc）"; `ubuntu` says "forky 使用发行版 3.9 + libssc2，不用私有 backport" | Good; optionally drop exact `3.9`/`libssc2` from user-facing wording (say "distro iio-sensor-proxy + libssc") |
| `build/compat/matrix.json:37,268,289,333` etc. | "GNOME 50", "GNOME 快捷设置/电源键处理" refer to the **Ubuntu 26.04 reference**, not Debian; keep as upstream description | Keep (upstream reference); clarify in COMPATIBILITY docs |
| `build/compat/ubuntu-vs-debian-gap.md` (66 KB) | Debian 13 vs Ubuntu 26.04 gap study; A830 patch, Mesa 26.1.6, GNOME 48, private iio 3.9/libssc 0.4.0 | Move to `OBSOLETE/debian13-backports/compat-trixie/`; optionally regenerate a forky gap study |
| `build/compat/ubuntu-debian-package-diff.txt` | Same, Debian 13.8 vs Ubuntu package diff | Move to OBSOLETE/compat-trixie |
| `build/compat/first-run/{README.md,ANALYSIS.md,facts-corrected.json,corrected/report.md,corrected/report.json}` | On-device v1.0.0 trixie first-run analysis (host `Debian GNU/Linux 13 (trixie)`, Mesa 26.1.6, libcamera0.7, `iio-sensor-proxy: inactive`, etc.) | Move to OBSOLETE/compat-trixie/first-run; list as v1.0.0 evidence; run a new forky `erhai-hw-diag` |
| `build/compat/matrix.json` copies in `release/erhai-dualboot-scripts/compat/` and `github/.../release/erhai-dualboot-scripts/compat/` | Must match active matrix (currently v1.0.0 copies) | Sync active matrix to 1.1.0 release copies; old copies under v1.0.0 archive |

### 2.7 Forky work-in-progress (`build/forky-build/rootfs-work/`, `update-packs/`)

| Path:line | Issue | Action |
|---|---|---|
| `build/forky-build/rootfs-work/packages.list:143` | Explicit `libcamera0.8` (soname package; already pulled by `libcamera-ipa`, `libcamera-tools`, `gstreamer1.0-libcamera`, `pipewire-libcamera`) | Remove; add comment that the current libcamera soname is pulled by its parents (same for `libssc2`) |
| `build/forky-build/rootfs-work/packages.list:178` | Explicit `libssc2` (forky `iio-sensor-proxy 3.9` depends on `libssc2 >= 0.4.2`) | Remove; rely on `iio-sensor-proxy` dependency |
| `build/forky-build/rootfs-work/packages.list:1-3` | Comment says "No backports and no package-version pins" (good); descriptive forky versions (Mesa 26.3.x etc.) are comments only | Keep; optionally avoid listing exact versions in comments |
| `build/forky-build/rootfs-work/build-rootfs.sh:26-29` | Header Outputs still says `build/debian-rootfs/`, `build/rootfs-work/logs/...` (actual: `build/forky-build/forky-rootfs`, `build/forky-build/rootfs-work/logs`) | Fix header paths |
| `build/forky-build/rootfs-work/apply-overlay.sh:43-44` | Defaults `OVERLAY=$BUILD_DIR/overlay` (`build/forky-build/overlay`, missing; actual `build/overlay`) and `ROOTFS=$BUILD_DIR/debian-rootfs` (actual `build/forky-build/forky-rootfs`) | Fix defaults (`OVERLAY=${args[0]:-$WORKDIR/../../overlay}` or `ERHAI_OVERLAY`, `ROOTFS=${args[1]:-$BUILD_DIR/forky-rootfs}`) or pass args; fix `:62` trixie wireless-regdb comment |
| `build/forky-build/rootfs-work/finalize-upower.sh:5,18` | "In Debian 13 upower is a hard Depends"; default `$BUILD_DIR/debian-rootfs` | Generalize wording; default `forky-rootfs` |
| `build/forky-build/rootfs-work/post-build-salvage.sh:5,24` | Default `debian-rootfs`; trixie `update-locale` salvage note | Fix default; generalize note |
| `build/forky-build/rootfs-work/hooks/setup.sh:20` | Comment "drop the old Debian 13 pin file" — valid migration note; keep | Keep |
| `build/forky-build/rootfs-work/hooks/customize.sh:220-230` | 15:56 failure: `install -d -m 0755 …/proc …/sys` over mmdebstrap read-only mounts; fixed at 15:56:44 with `mkdir -p` + chmod on non-mounted dirs | Keep fix; ensure `/proc`,`/sys` mounts from the failed run are unmounted before rebuild; verify customize completes cleanly |
| `build/forky-build/rootfs-work/packages.list:179-184` | New `qcom-va-driver`, `qcom-va-driver-tests`, `ffmpeg`, `gstreamer1.0-dav1d`, `gnome-shell`, `ptyxis` added during recovery | Keep (verify they are in forky repository/available; `qcom-va-driver` is a new media dependency — ensure package entries are intentional, not versioned names) |
| `build/forky-build/rootfs-work/build-rootfs.sh:161-170` | Calls `verify-rootfs.sh` if present; none exists in forky workdir → verification skipped | Add `proposed/verify-rootfs.sh` (or call `build/verify/verify_rootfs.py --base-only`) |
| `update-packs/templates/erhai-dist-upgrade-forky` | Intentionally version-specific migration 1.0.0 (trixie) → 1.1.0 (forky): checks `CODENAME=trixie`, removes trixie pins/backports, switches sources, full-upgrade, overlay delta | **Keep** in `update-packs/` (not active rootfs, not OBSOLETE); document it as the only trixie-specific code allowed outside OBSOLETE; do not install it into the 1.1.0 rootfs; verify its script syntax/behavior |
| `update-packs/templates/install.sh` | Default scripts-only; `--overlay` for forky; `--dist-upgrade-forky` opt-in; comments mention forky/trixie | Keep; ensure update-pack artifacts are built from active `build/scripts`, `build/overlay` delta, and tested |

### 2.8 Docs and README (all still v1.0.0 at snapshot; line numbers from mtime 2026-12-24)

| Path:lines | Why version-specific | Action |
|---|---|---|
| `README.md:1-11,17-29,31-68,74-76,152,207-208,213,240,283,418-452,454-481,528-531,536-577,633-685,693-768,802,832-833` | Title/intro "Debian 13 (trixie)"; debian13 artifacts; v1.0.0 hashes/post-release fix; "Dual boot → Debian 13"; Mesa 26.1.6 A830 fix section; Python 3.13; GNOME 48 deviations; trixie validation; trixie-backports footer | Rewrite for 1.1.0 per `proposed/docs-forky-policy.md` §2-3 (add release policy, dist-upgrade, stable switch); archive old README in `OBSOLETE/.../docs-v1.0.0/` |
| `release/README.md` (833 lines, path-adjusted copy of README) | Same content; `release/debian13-*` names | Regenerate from new README; keep path stripping |
| `github/erhai-debian-skyward/docs/DETAILED-GUIDE.md` (833 lines; README with redacted MAC at 474, 490, 518) | Same as README + v1.0.0 specifics | Regenerate from new README with MAC redaction; archive old |
| `github/erhai-debian-skyward/README.md:1-3,9,12,19-43,53-54,100-136` | "erhai Debian 13 + Skyward dual boot"; v1.0.0 release section/split instructions; "Debian 13 rootfs (GNOME 48…)"; Mesa 26.1.6 A830 fix; GNOME 48 vs 50 | Rewrite for 1.1.0; update release asset names/split/hashes; keep v1.0.0 link; archive old |
| `github/erhai-debian-skyward/docs/BUILDING.md:13-14,28-35,36-43,44-56,57-63,64-70,71-89,91-109` | Debian 13/backports pipeline, Mesa A830 pre-apply, 68/68/19/19 counts, debian13 package name, v1.0.0 hashes | Rewrite per `docs-forky-policy.md` §4; add forky→stable policy; update commands/counts |
| `github/erhai-debian-skyward/docs/COMPATIBILITY.md:1,8-14,48-71,64-67,76,101-115,119-123` | "Debian 13 vs Ubuntu"; v1.0.0 first-run; Mesa A830 fix; libcamera 0.7/0.8; GNOME 48 vs 50 | Rewrite per §5; move first-run to OBSOLETE/evidence |
| `github/erhai-debian-skyward/docs/STATUS.md:1-5,12-18,27,29,32,38-39,47-70,88-97` | v1.0.0 date/tester report; GPU A830 fix; Python 3.13; libcamera 0.7/0.8; GNOME 48; `erhjaidiag_1` report; GNOME 48 limitations | Rewrite for 1.1.0/forky per §6; run forky validation; archive old |
| `github/erhai-debian-skyward/docs/FLASHING.md:3,15,31-32,75-81,133,169` | v1.0.0 release note; debian13 zip names; "Dual boot → Debian 13"; GNOME 48 vs 50 gaps | Update package names/label; forky notes; archive old |
| `github/erhai-debian-skyward/docs/{CUSTOM-ANDROID.md,RECOVERY.md}` | No Debian-13/package-version text found; recovery examples reference `debian13-...`? (only generic `/skyward/map`; check release file names) | Keep; refresh any package-name examples to 1.1.0 |
| `github/erhai-debian-skyward/CHANGELOG.md:3-54` | v1.0.0 entry: Debian 13/GNOME 48/Mesa 26.1.6/A830 fix/GNOME 48 limits | Add `v1.1.0` entry at top; keep v1.0.0 as history |
| `github/erhai-debian-skyward/release-notes/v1.0.0.md:1-118` | v1.0.0 notes (correct as history) | Keep; add `v1.1.0.md`; update release links |
| `github/erhai-debian-skyward/BUILD_REPORT.md:1,9,193-253,409,433-450,472,513-514,528-529` | Debian 13 build report; GNOME 48 adaptations; A830; trixie validation | Archive v1.0.0; write forky build report |
| `BUILD_REPORT.md`, `release/BUILD_REPORT.md` (identical; 578 lines) | Debian 13 build report | Archive both; write new |
| `build/rootfs-report.md`, `build/overlay-report.md`, `build/scripts-report.md` | v1.0.0 trixie build reports (Mesa 26.1.6, GNOME 48, libcamera 0.7/0.8) | Move to OBSOLETE/debian13-backports/evidence; write forky equivalents |
| `github/erhai-debian-skyward/NOTICE:181` | Mentions "Mesa A830 / Bluetooth / sensor compatibility work" (generic attribution) | Keep (generic) |
| `build/assets/README.firstboot.md:1` | "# erhai first-boot notes (Debian 13 + Skyward)" | Update to forky/current; packaged into image by `build-rootfs-image.sh:110` |

### 2.9 `release/evidence/` (v1.0.0 trixie evidence; 30 files)

Classification (full detail in §7): all are v1.0.0 evidence. **Archive** the trixie/backport-specific ones to `OBSOLETE/debian13-backports/evidence/` (or keep under a clearly versioned `release/evidence/v1.0.0/`): `rootfs_report.json`, `rootfs-report.md`, `rootfs-verify-final.log`, `package_report.json`, `package_verify.log`, `verify_rootfs.log`, `overlay-report.md`, `overlay-merged-verify.log`, `scripts-report.md`, `scripts-tests.log`, `qemu-debian.log`, `qemu-debian-run.log`, `skyward-parser-check.log`, `bt-address-bind-test.log`, `ubuntu-vs-debian-gap.md`, `ubuntu-debian-package-diff.txt`, `COMPAT-DIAG.md`, `FIRST-RUN-ANALYSIS.md`, `first-run-report.md`, `GPU-ANALYSIS-A830.md`, `INCIDENT-setuid-gpu.md`, `BT-DIAG.md`, `CUSTOM-ANDROID-GPU.md`, `RECOVERY-map-missing.md`, `SENSORS-FIX.md`, `boot_report.json`, `verify_boot.log`, `e2fsck-rootfs.log`, `image-sudo-stat.log`, `sensor-import-test.log`, `unzip-test.log`. Some (BT-DIAG, SENSORS-FIX, RECOVERY, CUSTOM-ANDROID) remain useful history/procedures; keep them under the archived tree and link from docs as "v1.0.0 history". **Regenerate** forky evidence (rootfs/package/verify/boot/qemu/overlay/scripts/compat/sensors) after the forky image is built.

### 2.10 Published GitHub tree, release, CI

| Path | Issue | Action |
|---|---|---|
| `github/erhai-debian-skyward/build/{verify,overlay,scripts,pack,build-rootfs-image.sh,compat/matrix.json}` | Still v1.0.0 copies (only `build/rootfs-work` was converted in 328a3f6); `OBSOLETE/debian13-backports/verify_trixie` files are untracked | Sync all active files from workspace after integration; keep old copies only in OBSOLETE/release v1.0.0 |
| `github/erhai-debian-skyward/docs/*`, `README.md`, `CHANGELOG.md`, `release-notes/` | v1.0.0 (see §2.8) | Rewrite/append for 1.1.0 |
| `github/erhai-debian-skyward/.github/workflows/ci.yml:38` | Python compile list includes removed `build/scripts/erhai-mesa-a830-fix` (`[ -f ]` not checked there → `py_compile` fails) | Remove; add `verify_gnome_extensions.py`, `build/overlay/usr/sbin/erhai-bt-address`; update `build/verify/*.sh` list if adding `verify-rootfs.sh`; add OBSOLETE/active version-pin checklist job |
| `github/erhai-debian-skyward/.github/workflows/ci.yml:22,48,51` | Shell syntax + tests + sensor import; fine | Add `proposed/check-no-version-pins.sh` (or equivalent greps) and `verify_rootfs.py --base-only` when a base tree is available in CI; ensure no OBSOLETE referenced by active scripts |
| `github/erhai-debian-skyward/release/*` | v1.0.0 assets/evidence/scripts/README | Keep v1.0.0 archive; publish 1.1.0 assets separately; regenerate SHA256SUMS |
| `github/erhai-debian-skyward/release/erhai-dualboot-scripts/compat/matrix.json` and `release/erhai-dualboot-scripts/README.md` | v1.0.0 copies | Sync active matrix/README/tests for 1.1.0; keep v1.0.0 copies archived |
| `OBSOLETE/` existing (github) | Good start; missing `libssc-0.4.4/`, `libcamera-0.4-and-0.7/`, `gnome-48/`, `trixie-compat/`, `evidence/`, `docs-v1.0.0/`, `pack-v1.0.0/`; README says `build/scripts/erhai-bt-address` (actual `build/overlay/usr/sbin/erhai-bt-address`); README typo/paths | Complete per `proposed/OBSOLETE-README.md`; fix path; verify no active references |

---

## 3. Recommended `OBSOLETE/` layout and README contents

### 3.1 Location

Put `OBSOLETE/` at the repository root (`github/erhai-debian-skyward/OBSOLETE/` is where it already is; mirror it at `/home/deepseekharness/debianforerhai/OBSOLETE/` or make the workspace inherit the published tree). It must **not** be copied into the rootfs/ext4/zip. The current github `OBSOLETE/` already has `README.md` and `debian13-backports/{rootfs-work,erhai-mesa-a830-fix,iio-sensor-proxy,overlay/install-overlay.sh,verify-rootfs.sh}` — keep that structure and add the missing items below.

### 3.2 Final tree (recommended)

```
OBSOLETE/
├── README.md                                  # draft: proposed/OBSOLETE-README.md
└── debian13-backports/
    ├── rootfs-work/                           # existing: trixie builder, hooks, sources/pins, verify-rootfs.sh, logs/inventory
    ├── erhai-mesa-a830-fix                    # existing: Mesa 26.1.6 8-byte A830 patch
    ├── iio-sensor-proxy/                      # existing: private Ubuntu 3.9 binary + old 80-erhai-ssc.conf
    ├── libssc-0.4.4/                          # ADD: libssc.so.2, erhai-sensors-ssc-delivery,
    │                                          #      old erhai-sensors build.json/copyright
    ├── libcamera-0.4-and-0.7/                 # ADD: driver-work/libcamera-0.4 Lut YAMLs,
    │                                          #      ipa-simple-0.7/{sc1300cs,sc820cs}.yaml
    ├── gnome-48/                              # ADD: v1.0.0 extension dirs/metadata/JS snapshots,
    │                                          #      90/95/99 gschema overrides + README of 48 changes
    ├── overlay/install-overlay.sh             # existing: v1.0.0 overlay installer
    ├── verify-trixie/                         # existing + ADD: verify_rootfs.py, verify_package.py,
    │                                          #      rootfs_report.json, package_report.json, verify_rootfs.log
    ├── compat-trixie/                         # ADD: matrix.json(v1.0.0), ubuntu-vs-debian-gap.md,
    │                                          #      ubuntu-debian-package-diff.txt, first-run/
    ├── pack-v1.0.0/                           # ADD: system.toml, manifest, build-pack.log,
    │                                          #      v1.0.0 build-skyward-pack.sh/verify_package.py if changed
    ├── docs-v1.0.0/                           # ADD: README, DETAILED-GUIDE, BUILD_REPORT,
    │                                          #      scripts README, release README, v1.0.0 notes
    └── evidence/                              # ADD: release/evidence/*, build/{rootfs,overlay,scripts}-report.md,
                                               #      driver-work merged checks/logs (not rootfs payload)
```

Move list (run as root where files are root-owned; verify destination before moving):

```sh
cd /home/deepseekharness/debianforerhai   # or the github repo root
# after the forky build is complete and active copies are synced:
sudo mv build/rootfs-work OBSOLETE/debian13-backports/rootfs-work
sudo mv build/driver-work/libcamera-0.4 OBSOLETE/debian13-backports/libcamera-0.4-and-0.7/
sudo mv build/overlay/usr/share/libcamera/ipa/simple OBSOLETE/debian13-backports/libcamera-0.4-and-0.7/ipa-simple-0.7
sudo mv build/overlay/usr/lib/erhai/sensors/lib/libssc.so.2 OBSOLETE/debian13-backports/libssc-0.4.4/
sudo mv build/overlay/usr/sbin/erhai-sensors-ssc-delivery OBSOLETE/debian13-backports/libssc-0.4.4/
# then update overlay docs/build.json (hexagonrpc only; distro iio/libssc)
# archive old GNOME-48 files before applying gnome-ext/current versions (copy, not move, if current differs)
# archive v1.0.0 docs/evidence/reports and verify reports listed in §2.8/§2.9/§7
```

### 3.3 README contents

The full draft is `build/audit/proposed/OBSOLETE-README.md`. It contains:

- Purpose/policy (forky target, no backports/pins, dist-upgrade, future stable switch, v1.0.0 availability).
- Layout tree with all subdirectories.
- Table "What was Debian-13/backport-specific" covering rootfs-work, trixie verifiers, `erhai-mesa-a830-fix`, private iio 3.9, private libssc 0.4.4 + delivery env, libcamera 0.4/0.7, GNOME-48 adaptations, old overlay installer.
- Explicit "Kept active (not obsolete)" list: BT Python fallback, hexagonrpc/hexagonrpcd/ssccli payload, generic diagnostics/matrix, Ubuntu kernel/firmware/Skyward recovery, generic verifiers.
- "Reproducing the v1.0.0 Debian 13 build" steps and update-pack note.
- Rules: never source/copy OBSOLETE from active scripts; never re-introduce pins/backports; keep README in sync (source tag `v1.0.0`, `73ebce3`).

Two corrections to the **existing** `github/.../OBSOLETE/README.md`:
1. It says `build/scripts/erhai-bt-address`; the active path is `build/overlay/usr/sbin/erhai-bt-address` (github `build/scripts/` has no such file).
2. Add `libssc-0.4.4/` (private `libssc.so.2`, `erhai-sensors-ssc-delivery`), `libcamera-0.4-and-0.7/`, `gnome-48/`, `trixie evidence/docs`; note the private iio/libssc provenance update.

---

## 4. Concrete version-agnostic rewrites

### 4.1 `build/verify/verify_rootfs.py` (current active assessment + patch)

**Current active (15:52, `0e25baf4ae61`)** is a good start: reads `dpkg status`, checks `ID=debian`, uses capability floors (Mesa ≥ 26.3, GNOME ≥ 50), dynamic GNOME major for extension metadata, forbids `erhai-mesa-a830-fix`, checks 40-feature matrix, no trixie-backports pins. Remaining problems (all in `proposed/verify_rootfs.py.patch`):

| Current line | Problem | Proposed fix (in patch) |
|---|---|---|
| 13-14, 15 | Default `--root build/forky-rootfs` (actual `build/forky-build/forky-rootfs`); `--img build/rootfs-forky.img`; `--packages` unused | Auto-detect `forky-build/forky-rootfs` then `forky-rootfs`; add `--require-image` (skip image with info when absent); drop unused `--packages` |
| 60-65 | `notable` includes literal `libssc2`; `libcamera` runtime uses `p.startswith('libcamera')` | Dynamic `libssc_pkgs = [p for p in pkgs if p.startswith('libssc')]`; `cam_runtime = ^libcamera[0-9]`; report versions dynamically |
| 67-74 | `iio-sensor-proxy 3.9+ (libssc built in)` requires literal `libssc2` and does not check `Depends`; no `libssc` private check | Check `iio-sensor-proxy` installed, `libssc*` installed, `Depends` contains `libssc`; no `libssc.so*` under `/usr/lib/erhai` |
| 78-83 | Checks only `sources.list` for `backports`, only `preferences.d` `Pin:`, only `80-erhai-apt` for Default-Release, only `bpo13` | Read `sources.list` + `sources.list.d/*` active lines; reject any `backports`/`trixie`; require `forky|stable|testing|sid`; check `preferences` + `preferences.d` `Pin(-Priority)?`; check all `apt.conf*` for Default-Release; reject any `bpo` version |
| 119-131 | Hardcodes `usr/share/libcamera/ipa/softisp/sc820cs.yaml`; no YAML/Adjust check | Remove fixed path; detect `soft*`/`simple` IPA dirs and require `sc1300cs.yaml`/`sc820cs.yaml` with `- Adjust:`; report dirs |
| 143-149 | `iio` binary only two paths; `'ExecStart' not in _drop` (comment "Do NOT replace ExecStart" could also trip; no unit ExecStart/AF_QIPCRTR/private-libssc check) | Derive ExecStart from `iio-sensor-proxy.service`, reject `/usr/lib/erhai` binary; require `AF_QIPCRTR` in unit/drop-ins; check no private `libssc`; check distro binary exists |
| 171 | `Mesa 26.1.6 A830 binary patch tool NOT installed (OBSOLETE)` wording | Rename "obsolete A830 binary patch tool NOT installed"; keep check |
| 179 | `json.loads(read(...))` crashes on missing matrix | Guard with try/except |
| 191-202 | Image mandatory if missing (path default mismatch) | Skip with `skip` unless `--require-image`; update default image path |
| 206 | Report `versions` hardcodes `libssc2`, `libcamera0.8` | Dynamic `libssc`/`libcamera` dicts |

**If you prefer a stronger reference implementation**, `build/audit/proposed/verify_rootfs.py` is a complete rewrite that also:

- Checks **all entries of the builder's `packages.list`** (so the active package list is the single source of truth; no duplicate hardcoded package list).
- Detects the kernel release from the single `usr/lib/modules/<rel>` tree (no hardcoded `7.4.0-rc2-…`; the 1560-module count is a configurable project-asset check).
- Checks Mesa A830 wildcard **bytes** (`0xffff44050001`) in `libgallium-*.so` + `libvulkan_freedreno.so` (allows the old ID to remain, as it does in native Mesa 26.3.2), plus absence of patcher/backup.
- Sets `--expect-codename forky` (default for 1.1.0; `any` for generic; change at stable switch) and never asserts `VERSION_ID` (forky has none).
- Checks distro `iio-sensor-proxy` + `libssc` via `Depends`, unit `ExecStart`, `AF_QIPCRTR`, and no private iio/libssc/ExecStart override.
- Checks libcamera family + IPA dirs/YAMLs dynamically (no `libcamera0.8`/`softisp` hardcode).
- Checks GNOME major vs enabled extension metadata, no private A830 patch, no version pins/backports, all users/services/overlay payload/image checks.
- Supports `--base-only`, `--no-image`/`--require-image`, `--expect-modules`, `--expect-image-size`, `--expect-uuid`, `--report`.

Example dynamic checks (from that script):

```python
# Mesa: capability, not version pin
galliums = sorted(glob.glob(str(R / 'usr/lib/*/libgallium-*.so')))
vulkan = R / 'usr/lib/aarch64-linux-gnu/libvulkan_freedreno.so'
a830_ok = any(A830_WILDCARD in Path(p).read_bytes() for p in [*galliums, vulkan] if Path(p).is_file())
check(f'Mesa {mesa_ver} freedreno ID table has A830 speedbin wildcard (native in Mesa >= 26.3; no private patch allowed)', a830_ok)

# Distro sensors: iio-sensor-proxy depends on libssc; no private backport
iio_deps = fields.get('iio-sensor-proxy', {}).get('Depends', '')
libssc_pkgs = sorted(p for p in pkgs if p.startswith('libssc'))
check('distro iio-sensor-proxy depends on libssc (SSC support)',
      'iio-sensor-proxy' in pkgs and (re.search(r'\blibssc', iio_deps) or libssc_pkgs),
      f'deps={iio_deps[:140]!r} libssc={libssc_pkgs}')

# GNOME: dynamic major vs extension metadata
gs_major = version_major(pkgs.get('gnome-shell', ''))
for uuid in enabled_extensions:
    meta = json.loads((R / 'usr/share/gnome-shell/extensions' / uuid / 'metadata.json').read_text())
    assert gs_major in [str(v) for v in meta['shell-version']]
```

### 4.2 `verify-rootfs.sh` (replace the trixie 314-check script)

The old `build/rootfs-work/verify-rootfs.sh` must go to OBSOLETE. The forky builder has **no** `verify-rootfs.sh`, so `build-rootfs.sh:159-170` skips verification. `build/audit/proposed/verify-rootfs.sh` is a complete generic replacement (tested: `bash -n` clean; on the trixie rootfs it flags exactly the expected 12 trixie/backport items; on the recovered forky base at 16:00 it reported **123 PASS, 2 FAIL, 3 WARN** — the 2 FAILs were transient `libc-bin` mid-apt during `/tmp/forky-extras.sh` and the `00mmdebstrap` leftover from the failed run; the 3 WARNs were setuid modes that `restore-setuid.sh` fixes at image build — use `STRICT_SETUID=1` after that). Rootfs checks need root for shadow/sudoers/chroot smoke. It:

- Reads the installed package inventory via `dpkg-query --admindir` (fallback status); checks all `packages.list` entries.
- Checks `ID=debian` + `EXPECTED_CODENAME` (default `forky`; `any` allowed; os-release `VERSION_CODENAME` only — no `VERSION_ID` requirement).
- Rejects any `-backports`/`trixie` suite, `Pin:`/`Pin-Priority`/`Default-Release`, and any installed `~bpo` version.
- Requires the stable core packages (GNOME Shell/GDM/GSD/Control Center, UPower, tuned/tuned-ppd, PipeWire/WirePlumber, Mesa, distro iio/libssc, libcamera/ipa/gstreamer, Python, Firefox) without exact versions.
- Mesa: A830 wildcard bytes in libgallium + libvulkan_freedreno; no `erhai-mesa-a830-fix`/backup.
- iio/libssc: `iio-sensor-proxy` depends on `libssc*`; distro binary; no private iio/libssc; no ExecStart override; `AF_QIPCRTR` allowed; hexagonrpcd/ssccli/libhexagonrpc present.
- libcamera: any `libcamera[0-9]*` + `libcamera-ipa` + `libgstreamer1.0-libcamera` + PipeWire libcamera; IPA YAMLs `Adjust` in detected `soft*`/`simple` dirs; no `0.7`/`0.8` or `gstreamer1.0-vaapi`/`gnome-session-xsession` requirement.
- GNOME: major parsed from `gnome-shell`; if overlay applied, every enabled extension's metadata must list that major (current forky 51).
- Keeps the useful trixie checks: users/groups/sudo/passwords, setuid/setgid modes, fstab/no root entry, resolved/NetworkManager/GDM, enabled services, zram generator, chrony NTS, overlay payload/units/gschemas/hwdb, locale/chroot smoke, size.
- Kernel release/firmware checks are project-asset checks, derived from the module dir (not Debian package versions).

`build-rootfs.sh` already calls `"$WORKDIR/verify-rootfs.sh" "$ROOTFS"` if executable; drop the script in and `chmod +x`.

### 4.3 `build/overlay/install-overlay.sh`

Apply `build/audit/proposed/install-overlay.sh.patch` (dry-run clean against current `af0b00438c00`). Summary of changes:

1. Header/usage: "Debian forky/testing or later; Debian 13 workarounds in OBSOLETE", `--root build/forky-build/forky-rootfs` example, camera wording without `>= 0.7`.
2. Replace `libcamera_versions()`/0.4-0.7 selection with generic IPA-dir handling:

```bash
libcamera_ipa_dirs() {
	local d out=""
	for d in "$ROOT"/usr/share/libcamera/ipa/*; do
		[ -d "$d" ] || continue
		case "${d##*/}" in soft*|simple) out="$out ${d##*/}" ;; esac
	done
	echo "${out# }"
}
install_camera_ipa() {
	local src="$OVERLAY/usr/share/libcamera/ipa/softisp" dirs d
	dirs=$(libcamera_ipa_dirs)
	[ -n "$dirs" ] || { warn "no libcamera IPA dir; install distro libcamera-ipa"; return 0; }
	for d in $dirs; do
		run install -d -m 0755 "$ROOT/usr/share/libcamera/ipa/$d"
		run install -m 0644 "$src"/*.yaml "$ROOT/usr/share/libcamera/ipa/$d/"
	done
}
```
   (No version comparison, no `driver-work/libcamera-0.4`, no `ipa/simple` requirement; forky only has `softisp`, trixie/repro has `simple` + `softisp`.)
3. Embedded verify:
   - Derive kernel release from `usr/lib/modules/*` (fail unless exactly one).
   - Verify Adjust YAMLs in every detected `soft*`/`simple` IPA dir.
   - Verify distro `iio-sensor-proxy` + `libssc*` (package status + `Depends`), no private `iio-sensor-proxy`, no private `libssc`, distro unit `ExecStart` exists/not `/usr/lib/erhai`, no drop-in `ExecStart=`.
   - VA probe accepts any `__vaDriverInit_1_\d+`; removes "libva 1.22" and `driver-work/iris-va-libva222-test.log`.
   - Notes mention distro iio/libssc; private 1.0.0 backport in OBSOLETE only.
4. GNOME extension metadata range (beyond 52) and remaining wording are handled by `overlay-wording.patch` + gnome-ext; `install-overlay.sh` no longer says "GNOME 48".

**Caveat:** the active installer at 15:52 no longer checks `v4l2_drv_video.so` in the critical payload list (was removed). If intentional, fine; recommend keeping a check that `usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so` and `msm_drv_video.so` resolve (the full verifier does).

### 4.4 `erhai-hw-diag`, `compat/matrix.json`, GNOME-48 wording

**`erhai-hw-diag`** (`proposed/erhai-hw-diag.patch`; current `2ab3a2164e84`):
- Add `pkgs_matching(pattern)` helper (`dpkg-query -W` + regex).
- GPU probe lines 378-390: replace `patched` / `:A830-patched` with `mesa_ver = self.pkg('mesa-libgallium') or self.pkg('libgl1-mesa-dri')` and `a830` entries `:A830-wildcard` / `:no-A830-wildcard`; evidence `Mesa: <ver>; <libs>`.
- Line 427: "check /dev/dri, adreno driver, Mesa version and GPU firmware; Mesa >= 26.3 supports A830 natively; run erhai-gpu-diag".
- Lines 431, 441: `a830` list + `mesa_version`; partial when wildcard missing.
- Line 702: `cam_runtime = self.pkgs_matching(r'^libcamera[0-9]')`; `ipa = present(['libcamera-ipa','gstreamer1.0-libcamera']) + cam_runtime` (no `libcamera0.7`).

**`compat/matrix.json`** (already updated at 15:45): GPU row lines 54-60 now says Mesa ≥ 26.3 native and "旧 26.1.6 补丁已移入 OBSOLETE"; sensor rows lines 274-279 say distro iio 3.9 + libssc2, no private backport. Remaining optional polish:
- Remove/retarget `详见 GPU-ANALYSIS-A830.md` (that file becomes v1.0.0 evidence under OBSOLETE; point to `OBSOLETE/debian13-backports/evidence/GPU-ANALYSIS-A830.md` or say "v1.0.0 history").
- Prefer "distro iio-sensor-proxy + libssc" over exact "3.9 + libssc2" in user-facing text (not a functional pin).
- Keep Ubuntu-column "GNOME 50" references (upstream reference), but document that forky provides GNOME 51.

**GNOME-48 wording** (current state after gnome-ext): metadata 48-52, kimpanel patched for GNOME 51, `99_erhai-extensions` updated (mentions GNOME 48-52 and Debian 13/14; acceptable historical wording but could simplify); `erhai-torch/extension.js` still has the GNOME 48 comment; `90_erhai-power`/`95_erhai-desktop`/wireplumber/tuned/bt-address comments still trixie/48. `proposed/overlay-wording.patch` fixes the remaining six files. For future Debian 15+: extend metadata ranges (e.g. 48→55) or regenerate metadata from the installed shell major; add a note in `99_erhai-extensions`.

### 4.5 `build/pack`, `build-rootfs-image.sh`, `verify_package.py` (current state + remaining)

Already updated concurrently; remaining recommendations:
- `build-rootfs-image.sh:11,14`: default `build/forky-rootfs`/`build/rootfs-forky.img` vs actual `build/forky-build/forky-rootfs`; fix or document `ROOTFS=`/`IMG=`. It no longer installs/patches Mesa A830 (good); extra diagnostics loop is fine; update `README.firstboot.md`/README before image build.
- `build/pack/build-skyward-pack.sh`: parameterised labels (`DISTRO_*`, `PACKAGE_NAME`); for stable switch pass e.g. `DISTRO_NAME='Debian 14' DISTRO_VERSION='14 (forky)'` or generic label; add this to docs/BUILDING. `manifest` includes `codename` (good). `boot-assets/` path exists. Old v1.0.0 `system.toml`/manifest → OBSOLETE/pack-v1.0.0.
- `verify_package.py`: replace substring check `'13' not in version` (line 44) with manifest `codename`/`name` consistency check (e.g. `cfg['name']==man['name']` already at 42; add `man['codename'] == ('trixie' if '13' in ...)` is not needed; simpler: require `man['codename']` non-empty and `'trixie' not in (name+version).lower()`; accept any Debian label). Keep `--skip-boot-hashes`; update forky hashes when building.
- `tools/release-assets.sh`: replace hardcoded `debian13-skyward-erhai.zip`/`v1.0.0` with package name from manifest or env; title from label; keep v1.0.0 assets.

### 4.6 Docs/README policy (see `proposed/docs-forky-policy.md`)

Required content in `README.md` + `docs/BUILDING.md` (and summaries in `docs/STATUS.md`/`COMPATIBILITY.md`/`FLASHING.md`):
- **Target:** 1.1.x = Debian forky (testing, Debian 14), GNOME 51, Mesa 26.3.x, libcamera 0.8, iio-sensor-proxy 3.9 + libssc2; standard forky suites, no backports/pins.
- **Dist-upgrade:** `sudo apt update && sudo apt full-upgrade` supported; forky remains Debian 14 codename at stable; existing installs follow forky into Debian 14 stable; later point sources at next testing/sid without pin surgery; no private backports.
- **Future stable switch:** when forky becomes Debian 14 stable, new builds switch targets to `stable`/`stable-updates`/`stable-security`; rootfs/overlay/scripts otherwise unchanged; pack labels via `DISTRO_*`/`PACKAGE_NAME`; verify `EXPECTED_CODENAME` if set; update docs/build commands. Existing 1.1.x forky installs need no action.
- **OBSOLETE:** link `OBSOLETE/debian13-backports/` for trixie history; state active paths contain no version-specific backports; `erhai-mesa-a830-fix`, private iio/libssc, libcamera 0.4/0.7 and GNOME-48 adaptations are archived.
- **User-facing label:** "Dual boot → Debian 14 (forky)" (or Skyward manifest `name`), package `debian14-forky-skyward-erhai.zip`; note configurable names for stable switch.
- **Validation:** regenerate 1.1.0 evidence; don't reuse v1.0.0 counts (68/68, 19/19, 826 tests) as forky results.

---

## 5. Verification checklist

### 5.1 Automated checklist script

Run:

```sh
cd /home/deepseekharness/debianforerhai
bash build/audit/proposed/check-no-version-pins.sh            # workspace active paths
bash build/audit/proposed/check-no-version-pins.sh --github   # also inspect github tree (optional)
```

Snapshot result (before applying the patches/moves above): **PASS=14 FAIL=12 WARN=9**. Expected remaining FAILs at snapshot time were real open items: trixie `build/rootfs-work` still active (sources/packages/apt-prefs), `verify_rootfs.py` `libssc2`/`libcamera0.8` hardcodes, `erhai-hw-diag:702` `libcamera0.7`, active overlay `libssc.so.2` + `ipa/simple` + `erhai-sensors-ssc-delivery` + drop-in env file, and old GNOME-48 wording. Re-run after applying patches/moves; expected PASS with only documentation warnings until docs are rewritten (and 0 warnings after `docs-forky-policy`).

What the script proves (`§1-9`):
1. No `trixie*`/`-backports`/`Pin: version`/`Pin-Priority: 990`/`APT::Default-Release` in active apt configs/scripts.
2. `packages.list` (forky) has no `/trixie-backports`, no explicit `libcamera0.x`/`libsscN` (warn if present).
3. Active code has no `erhai-mesa-a830-fix`/`mesa-a830-backup`/`0xffff44050001`, no `libcamera0.x`/`ipa/simple`, no `libssc.so.2`/`libssc 0.4`, no `SSC_SUSPEND_MODE`/`erhai-sensors-ssc-delivery`, no GNOME-48 hard requirement.
4. Active overlay does not ship private iio/libssc, 0.7 `ipa/simple`, or `erhai-sensors-ssc-delivery`; drop-in has no `ExecStart=` override and no private env `EnvironmentFile`.
5. Extension metadata includes GNOME 51+ (we also recommend extending beyond 52).
6. Forky workdir has no stale `Debian 13`/`trixie`/wrong default paths (`debian-rootfs`, `$BUILD_DIR/overlay`).
7. Active docs/README show forky policy + `full-upgrade`/`dist-upgrade` + stable switch; no trixie/Mesa 26.1.6/GNOME 48/A830-fix as current.
8. `OBSOLETE/` exists with rootfs-work, A830 fix, iio backport, README.
9. Verify/build scripts have no exact package-version asserts; version strings only in capability floors/comments.

### 5.2 Direct grep sweep (copy/paste)

```sh
cd /home/deepseekharness/debianforerhai
# 1. Forbidden backports/pins outside OBSOLETE, release v1.0.0, logs, update-packs
grep -RInE 'trixie-backports|bpo13|~bpo|Pin:[[:space:]]*version|Pin-Priority:[[:space:]]*990|APT::Default-Release[[:space:]]*"' \
  build/scripts build/verify build/overlay/install-overlay.sh build/overlay/usr/lib/systemd \
  build/overlay/usr/share/glib-2.0 build/overlay/usr/share/gnome-shell build/overlay/usr/share/wireplumber \
  build/forky-build/rootfs-work build/pack build/build-rootfs-image.sh build/compat/matrix.json README.md docs \
  --exclude='*.log' --exclude='*.json' --exclude='README.md' 2>/dev/null

# 2. Removed A830 patcher / private iio / 0.7 IPA / private libssc in active paths
grep -RInE 'erhai-mesa-a830-fix|mesa-a830-backup|libcamera0\.[0-9]|ipa/simple|libssc\.so\.2|SSC_SUSPEND_MODE|erhai-sensors-ssc-delivery' \
  build/scripts build/verify build/overlay build/rootfs-work build/forky-build/rootfs-work build/pack README.md docs \
  --exclude-dir=tests --exclude-dir=android-backup --exclude-dir=logs --exclude-dir=firmware --exclude-dir=modules \
  --exclude='*.log' --exclude='*.json' 2>/dev/null | grep -v OBSOLETE

# 3. Expected OBSOLETE payloads must not exist in active overlay
for p in usr/lib/erhai/sensors/libexec/iio-sensor-proxy usr/lib/erhai/sensors/lib/libssc.so.2 \
         usr/share/libcamera/ipa/simple/sc1300cs.yaml usr/share/libcamera/ipa/simple/sc820cs.yaml \
         usr/sbin/erhai-sensors-ssc-delivery; do
  [ -e "build/overlay/$p" ] && echo "STILL ACTIVE: $p"
done

# 4. A830 tool must not be installed/installed by image build or verify
test ! -e build/scripts/erhai-mesa-a830-fix && test ! -e build/overlay/usr/sbin/erhai-mesa-a830-fix

# 5. Extension metadata covers current forky GNOME (51) and beyond
for m in build/overlay/usr/share/gnome-shell/extensions/*/metadata.json; do
  printf '%s: ' "$m"; grep -o '"shell-version".*' "$m"
done

# 6. For all package-version numbers in active scripts, ensure they are floors/comments:
grep -RInE 'GNOME 48|Mesa 26\.1\.6|libcamera 0\.7|libcamera0\.7|1\.6\.9-2|0\.5\.12-1|0\.7\.1-1|0\.8\.0-4~bpo|26\.1\.6-1~bpo' \
  build/scripts build/verify build/overlay/install-overlay.sh build/overlay/usr/lib/systemd \
  build/overlay/usr/share/glib-2.0 build/overlay/usr/share/gnome-shell build/overlay/usr/share/wireplumber \
  build/forky-build/rootfs-work build/pack build/build-rootfs-image.sh build/compat/matrix.json README.md docs \
  --exclude='*.log' --exclude='*.json' 2>/dev/null
```

### 5.3 Build/integration verification (after forky build)

1. `build/forky-build/rootfs-work/build-rootfs.sh` completes; `build-rootfs.sh` runs the generic `verify-rootfs.sh` (or `build/verify/verify_rootfs.py --base-only`).
2. Apply overlay (`build/overlay/install-overlay.sh --root build/forky-build/forky-rootfs` — or the fixed `apply-overlay.sh`); run `build-rootfs-image.sh` with `ROOTFS=build/forky-build/forky-rootfs IMG=build/rootfs-forky.img`; run `python3 build/verify/verify_rootfs.py --root build/forky-build/forky-rootfs --img build/rootfs-forky.img --require-image`.
3. `python3 build/verify/verify_gnome_extensions.py` (GNOME 51); confirm the three metadata files include 51 (and extend to future range); boot to GNOME on device/QEMU.
4. `erhai-hw-diag` on device: GPU `glxinfo -B` = Adreno 830 / `Accelerated: yes`; Vulkan GPU0 Adreno; camera packages show dynamic `libcamera0.8`; sensors via distro iio + libssc2 (`monitor-sensor`, `ssccli`); matrix GPU row reports no A830 fix; no `erhai-mesa-a830-fix` installed.
5. `build/pack/build-skyward-pack.sh build/rootfs-forky.img` (with boot-assets) and `python3 build/verify/verify_package.py`; verify manifest labels; inspect `system.toml` on device (Skyward shows `Debian 14 (forky)` or chosen stable label).
6. Dist-upgrade test in a copy/QEMU: `apt update && apt full-upgrade` on the forky rootfs (then optionally switch sources to `stable` once forky is stable; and to `sid`/next testing in a scratch copy) — no pin conflicts, no backports held.
7. 1.0.0→1.1.0 update pack `--dist-upgrade-forky` dry-run + test in a copy if retained; scripts-only/overlay path on forky.
8. `build/scripts/tests/run-tests.sh`; `build/verify/test-sensor-import.sh`; `build/verify/test-bt-address-bind.sh` (rootfs Python 3.14 native; trixie fallback optional).
9. Re-run `check-no-version-pins.sh` → 0 FAIL; docs warnings addressed.
10. Publish: sync github tree, CI, OBSOLETE, evidence, release notes, release assets; ensure no OBSOLETE/ or v1.0.0 evidence shipped in the 1.1.0 zip.

---

## 6. Proposed files: how to apply

```sh
cd /home/deepseekharness/debianforerhai
# review first (all are read-only-safe dry-runs)
for p in verify_rootfs.py.patch install-overlay.sh.patch erhai-hw-diag.patch overlay-wording.patch; do
  patch -p1 --dry-run < "build/audit/proposed/$p" || echo "REBASE NEEDED: $p"
done
# apply as root (some overlay files are root-owned)
sudo patch -p1 < build/audit/proposed/verify_rootfs.py.patch
sudo patch -p1 < build/audit/proposed/install-overlay.sh.patch
sudo patch -p1 < build/audit/proposed/erhai-hw-diag.patch
sudo patch -p1 < build/audit/proposed/overlay-wording.patch
# generic shell verifier for the forky builder
sudo install -m 0755 build/audit/proposed/verify-rootfs.sh build/forky-build/rootfs-work/verify-rootfs.sh
# optional: full reference verifier instead of the patch
# sudo install -m 0755 build/audit/proposed/verify_rootfs.py build/verify/verify_rootfs.py
# OBSOLETE README draft
# review cp build/audit/proposed/OBSOLETE-README.md <repo>/OBSOLETE/README.md
```

`proposed/verify_rootfs.py` and `proposed/verify-rootfs.sh` are self-contained (tested: `python3 -m py_compile`, `bash -n`; the Python reference ran against the trixie rootfs without errors and flagged the expected old backports; the shell script likewise flagged 12 expected trixie/backport items). Re-run them on the finished forky rootfs after overlay/image.

---

## 7. Evidence classification (`release/evidence/` and build reports)

| Evidence file(s) | Status | Action for 1.1.0 |
|---|---|---|
| `rootfs_report.json`, `rootfs-report.md`, `rootfs-verify-final.log`, `verify_rootfs.log`, `package_report.json`, `package_verify.log`, `skyward-parser-check.log` | v1.0.0 trixie exact-version/GNOME-48 checks | Archive to `OBSOLETE/debian13-backports/evidence/` (or `evidence/v1.0.0/`); regenerate forky reports |
| `overlay-report.md`, `overlay-merged-verify.log`, `scripts-report.md`, `scripts-tests.log` | v1.0.0 trixie overlay/scripts reports (Mesa 26.1.6, GNOME 48, private iio/libssc) | Archive; regenerate forky overlay/scripts reports |
| `qemu-debian.log`, `qemu-debian-run.log`, `boot_report.json`, `verify_boot.log`, `e2fsck-rootfs.log` | v1.0.0 boot/image evidence (kernel asset checks generic, but logs contain Debian 13/trixie) | Archive with v1.0.0; regenerate forky QEMU/boot/image evidence |
| `ubuntu-vs-debian-gap.md`, `ubuntu-debian-package-diff.txt`, `COMPAT-DIAG.md`, `FIRST-RUN-ANALYSIS.md`, `first-run-report.md`, `bt-address-bind-test.log`, `sensor-import-test.log`, `image-sudo-stat.log`, `unzip-test.log` | v1.0.0 trixie gap/first-run/script evidence | Archive; run new forky `erhai-hw-diag`/compat report; keep `sensor-import-test.log`/`bt-address-bind-test.log` only after re-running |
| `GPU-ANALYSIS-A830.md`, `INCIDENT-setuid-gpu.md`, `BT-DIAG.md`, `SENSORS-FIX.md`, `CUSTOM-ANDROID-GPU.md`, `RECOVERY-map-missing.md` | v1.0.0 incident/recovery/procedure history; some still useful background | Archive under v1.0.0/evidence; link as history from docs; update BT/SENSORS wording for forky (Python 3.14/distro iio) if kept current |
| `build/{rootfs-report.md,overlay-report.md,scripts-report.md}` and `build/verify/*` logs | v1.0.0 build reports/logs | Move/archive; keep active `build/verify` only for new reports |
| `build/driver-work/{merged-rootfs,materialize.sh,merged-checks.sh,verify-elf-arm64.py,*.log}` | trixie driver-port work/evidence | Archive (keep `iris-src`/`va-test` if Iris VA rebuilds are needed) |

---

## 8. Risks, gaps and coordination notes

- **Concurrent edits:** several active files changed between 15:39 and 15:53 (some improvements were overwritten/reverted, e.g. `verify_rootfs.py` at 15:52 is the shorter variant). Re-check mtimes/hashes before applying patches; the patches in `proposed/` were dry-run clean at snapshot time. The full reference scripts are safer if the active tree keeps moving.
- **Forky build failure/recovery:** the initial build failed in `hooks/customize.sh` at 15:56 (EROFS on `/proc`,`/sys`); `customize.sh` was fixed at 15:56:44, a customize rerun succeeded, and `/tmp/forky-extras.sh` was adding packages at 15:58. Clean up `/proc`,`/sys`,`/dev` mounts, then rebuild or finalise the recovered tree; re-run `proposed/verify-rootfs.sh` and `verify_rootfs.py` on the completed tree. The forky package facts in §1.2 were confirmed from unpacked files and the forky `Packages` list.
- **Path mismatches:** `build/forky-rootfs` vs `build/forky-build/forky-rootfs`; workspace `build/rootfs-work` (trixie) vs github forky copy; `build/forky-build/rootfs-work/apply-overlay.sh` wrong defaults. Settle before running the build/verify commands in §5.3.
- **GNOME extension range:** metadata ends at 52; Debian 15 will likely ship GNOME 53+, which would disable the extensions on `dist-upgrade` unless the range is extended or metadata is regenerated. This is the main remaining `dist-upgrade` risk not covered by package pins.
- **GNOME 51 runtime:** `gnome-ext` added `verify_gnome_extensions.py` and `kimpanel` fixes; runtime verification on forky GNOME 51 (charge-indicator, erhai-torch, kimpanel, 99 override) is still required on device/QEMU.
- **Iris VA driver:** built against Ubuntu libva 2.23; forky has libva 2.24.1 (VA-API 1.24) and the driver exports `__vaDriverInit_1_0`/`_1_23`. The overlay install verify accepts any `_1_*`; hardware decode/encode must be retested on device. If libva 2.24 rejects the driver, rebuild from `driver-work/iris-src` (keep that source out of OBSOLETE).
- **Tests/CI:** `test-erhai-compat-report.sh` passes (39/39) and now checks the matrix GPU wording; CI still lists removed `erhai-mesa-a830-fix` and lacks the version-pin checklist; synthetic `Debian 13` fixtures remain (harmless).
- **OBSOLETE duplication:** `github/.../OBSOLETE` is the only OBSOLETE currently; creating a second at workspace root risks divergence. Prefer one source of truth and copy on publish.
- **`update-packs/`:** intentionally contains trixie→forky migration (`CODENAME=trixie`, remove pins/backports). It is **not** active rootfs code and should not be moved to OBSOLETE; exclude it from the version-pin sweep, test it separately, and don't install it into 1.1.0.
- **No device/sudo used:** this audit did not run privileged commands, did not modify active files/git, and did not test hardware. On-device checks remain for GPU/Vulkan, iio/libssc sensors, camera, GNOME 51, and dist-upgrade.

---

## 9. Exit criteria for "no Debian-13/backport/version-specific active code"

- [ ] `build/rootfs-work` (active) is forky; trixie workdir is under `OBSOLETE/debian13-backports/rootfs-work`.
- [ ] `build/forky-build/rootfs-work` builds forky with standard suites; `customize.sh` completes cleanly (no EROFS); `sources.list` has no `-backports`/`trixie`; `apt-preferences` empty; `packages.list` has no `libcamera0.x`/`libsscN` explicit entries (or justified).
- [ ] `check-no-version-pins.sh` exits 0 (0 FAIL) on active paths; all documented warnings addressed or explicitly waived.
- [ ] `verify_rootfs.py`/`verify-rootfs.sh` check capabilities (Mesa A830 wildcard, GNOME major vs metadata, distro iio+libssc, libcamera IPA dirs, no pins/backports, no private backports) and pass on the finished forky image. In particular, re-check the clean-rebuild result: the recovered rootfs had `00mmdebstrap` leftover and transient apt state; `STRICT_SETUID=1` after `restore-setuid.sh`, and confirm `packages.list` check passes on the finalised tree.
- [ ] Rootfs verification result recorded: `proposed/verify-rootfs.sh` on the recovered forky base at 16:00 = 123 PASS / 2 FAIL (both recovery artifacts) / 3 WARN (setuid, expected before image build); on the trixie rootfs = 158 PASS / 12 expected trixie/backport FAILs.
- [ ] `install-overlay.sh` uses distro iio/libssc and dynamic IPA dirs; no private iio/libssc/ipa-simple/0.4 fallback in active overlay.
- [ ] `erhai-hw-diag`/`compat/matrix.json` report Mesa 26.3 native A830 and no `erhai-mesa-a830-fix`; `erhai-mesa-a830-fix` is only in OBSOLETE/v1.0.0 archive.
- [ ] `OBSOLETE/README.md` + layout complete; active scripts never reference OBSOLETE; OBSOLETE not in rootfs/zip.
- [ ] README/docs state forky policy, `full-upgrade`/`dist-upgrade`, future stable switch, and link OBSOLETE; v1.0.0 docs/evidence archived.
- [ ] 1.1.0 evidence regenerated (rootfs, package, boot/QEMU, overlay, scripts, compat, device run) and published with v1.1.0 release notes/assets.

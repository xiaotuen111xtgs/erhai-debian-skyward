# Debian forky (testing, Debian 14) analysis for the erhai rootfs

**Prepared:** 2026-12-25 ~15:35–15:58 Asia/Singapore (against `deb.debian.org` as of
2026-12-25 02:29 UTC). See **Late updates** below for decisions landed by parallel work at 15:50–15:56.
**Scope:** read-only analysis of the trixie builder/verifier/scripts + network queries of
the forky archive; writes are only under `build/forky/`.
**Deliverables in this directory:**

| File | Purpose |
|---|---|
| `packages-forky.list` | Proposed forky package list (**178 active entries**: 174 planned + 4 appended at 15:52 by parallel work: `qcom-va-driver`, `qcom-va-driver-tests`, `ffmpeg`, `gstreamer1.0-dav1d`). Plain package names, no backports, no pins. |
| `sources-forky.list` | Proposed forky + forky-updates + forky-security sources (no forky-backports). |
| `apt-preferences-forky` | Comment-only; **no pins are needed** (explains why + migration warning for old 1.0.x pin file). |
| `package-map-forky.tsv` | Every one of the 171 entries in `build/rootfs-work/packages.list` → forky package/version/status/note, plus added/optional packages. |
| `REPORT.md` | This file: exact diffs, removed/renamed packages, risky changes, version-specific code to obsolete, recommended versions, OBSOLETE layout, validation evidence. |

> **Workspace timing note.** While this analysis ran, parallel work landed in the workspace
> and in `github/erhai-debian-skyward` (commit `328a3f6`, 15:42; overlay/verify/script edits
> 15:42–15:56; a live build in `build/forky-build/forky-rootfs`, started 15:39).
> Sections 1–7 describe the **original trixie state** and the forky target; §8–§10 record
> the in-progress state and the remaining gaps. The late updates below supersede matching
> status lines in §5 and §9.

### Late updates (observed 15:50–15:58, after my first draft)

* **GNOME 51 extensions fixed in overlay:** `charge-indicator` metadata now lists 48–52,
  `erhai-torch` 48–52, `kimpanel` 48–52 + its JS patched for GNOME 51 (GNOME 51
  `StBoxLayout:vertical` removal / `Meta.Backend.lock_layout_group` guard);
  `99_erhai-extensions.gschema.override` rewritten for GNOME 48–52; new
  `build/verify/verify_gnome_extensions.py`. → **R1 resolved** (device test still required).
* **VA driver decision made:** `qcom-va-driver 1.1.0-1` is now active (repo list and this
  directory's list, appended 15:52, together with `qcom-va-driver-tests`, `ffmpeg`,
  `gstreamer1.0-dav1d`); overlay `erhai-iris-vaapi` (`dri/v4l2_drv_video.so` +
  `msm_drv_video.so` symlink) moved to `OBSOLETE/debian13-backports/erhai-iris-vaapi/`;
  `verify_rootfs.py` now checks `qcom_drv_video.so` + `msm_drv_video.so` + package;
  `60-erhai-video.conf` updated for the qcom driver and VA encoders. → **R4 decided**;
  cleanup left: `install-overlay.sh` still has a dead `vainfo` probe for `v4l2_drv_video.so`
  (it will emit a harmless WARN on forky).
* **List counts changed:** `packages-forky.list` is now **178 active entries** (174 planned
  + 4 appended) → simulation **1176 packages, rc=0, no xfce-polkit**. Repo's current list
  (178 entries: same + `totem`, no explicit `gnome-shell`) simulates to **1199 packages
  incl. xfce-polkit** (+7 Xfce packages). The live forky build (started 15:39 with the older
  172-entry list) already shows `xfce-polkit` + `totem` in `/var/lib/dpkg/status`, and has
  no `qcom-va-driver`/`ffmpeg`/`gstreamer1.0-dav1d`/`gnome-terminal` — it predates the late
  additions and will either need those packages added/installed or a rebuild before
  `verify_rootfs.py` passes its qcom-va check.
* **Still open at 15:58:** GDM `WaylandEnable=true` in `customize.sh`; explicit `gnome-shell`
  missing from repo list (xfce-polkit fallback); sensor option A/B/C vs stock libssc2;
  `erhai-hw-diag` line 702 `libcamera0.7` + line 554 Python 3.13 hint; `erhai-mesa-a830-fix`
  still in `build/scripts` + CI; docs/tools/test fixtures still Debian 13; workspace vs repo
  OBSOLETE sync (repo also has untracked `OBSOLETE/debian13-backports/erhai-iris-vaapi/`).

---

## 1. TL;DR / top deltas

* **171** explicit entries in trixie `packages.list`: **168 exist in forky** at newer
  versions, **3 were removed**: `gstreamer1.0-vaapi`, `libcamera0.7`, `gnome-session-xsession`.
* **All 15 `/trixie-backports` entries are in forky main** and newer:
  Mesa **26.3.2-2** (was 26.1.6-1~bpo13+1), PipeWire **1.6.12-1+b1** (was 1.6.9),
  WirePlumber **0.5.21-1** (was 0.5.12), libcamera **0.8.0-4** (same version as the
  backport), `gstreamer1.0-libcamera` 0.8.0-4. **No forky-backports and no pins are needed.**
* **Mesa 26.3.2 already contains the Adreno 830 speedbin wildcard** `0xffff44050001` in both
  `libgallium-26.3.2-2.so` and `libvulkan_freedreno.so` → `erhai-mesa-a830-fix` is obsolete
  and **would fail/refuse** on 26.3.2 (both old `0xffff44050000` and new `0xffff44050001`
  occur once; the tool requires old==1 and new==0).
* **GNOME is 51, not 50/48**: `gnome-shell 51.0-4+b1`, `gnome-core 1:51+2`, `gdm3 51.2-1`,
  `gnome-session 51.0-2`, `nautilus 51.0.1-3`, `gnome-control-center 1:51.1-2`,
  `gnome-terminal 3.60.0-6`, `gnome-snapshot 51.0-2`, `showtime 50.1.1-1`. GNOME 51 is
  **Wayland-only**; `gnome-session-xsession` is gone and GDM 51 renamed `WaylandEnable` to
  `XorgEnable` in `/usr/share/gdm/gdm.schemas`.
* **Camera gap from trixie closes**: forky has only libcamera **0.8** (+ IPA 0.8), so
  GStreamer, PipeWire (`libspa-0.2-libcamera` → `libcamera0.8`), `gnome-snapshot` and the
  portal all agree on 0.8; the trixie "PipeWire libcamera 0.7 has no 0.7 IPA" gap disappears.
* **`iio-sensor-proxy 3.9-1` is now built with SSC** (Depends `libssc2 0.4.4-2.1`). See R6:
  the private patched libssc/accelerometer-delivery behavior is *not* in the distro libssc2.
* **GStreamer**: `gstreamer1.0-vaapi` was removed upstream; the new VA elements
  (`vah264dec`, `vah265dec`, `vavp9dec`, `vaav1dec`, encoders) live in
  `gstreamer1.0-plugins-bad`'s `libgstva.so` (present in both trixie 1.26 and forky 1.28).
  The old `vaapih264dec`/`vaapipostproc`/`vaapisink` elements are gone.
* **New in forky main:** `qcom-va-driver 1.1.0-1` (packaged Iris V4L2 VA driver), plus
  native-for-SSC `libssc2`/`hexagonrpcd 0.4.0-2`, `qcom-phone-utils`, `rmtfs`, `tqftpserv`,
  `hexagon-dsp-binaries-qualcomm-sm8750-mtp` (not needed: overlay supplies firmware).
* **Proposed list validated**: `apt-get update` against forky/-updates/-security works and
  `apt-get -s --no-install-recommends install <178 entries>` resolves for arm64 with
  **rc=0, 1176 packages, no unmet deps, no conflicts** (174 planned → 1167, +9 for the
  appended qcom/ffmpeg/dav1d packages; trixie rootfs had 1218, incl. 36 `~bpo13` packages
  and 21 stale Qt6/QML6 + Hyprland packages from an earlier experiment).
* **Extra pitfall found**: without an explicit `gnome-shell` entry, apt picks `xfce-polkit`
  as the `polkit-1-auth-agent` provider for `nm-connection-editor` (because
  `policykit-1-gnome` no longer exists), pulling 7 unneeded Xfce packages. Adding
  `gnome-shell` explicitly (it is installed anyway) makes apt pick it: 1174 → 1167 packages.
* **Top risks before an on-device forky image** (details in §5; status at 15:58):
  `customize.sh` still writes obsolete GDM `WaylandEnable=true`; sensor stream-delivery
  patches are lost with stock libssc2 (R6); repo list lacks explicit `gnome-shell` so apt
  pulls `xfce-polkit`; overlay `install-overlay.sh` still probes the removed
  `v4l2_drv_video.so`; GNOME 51 favorites still point at `gnome-terminal`/`gnome-console`;
  pack/system.toml/docs/tests still say Debian 13; `build/scripts/erhai-hw-diag` still names
  `libcamera0.7`/Python 3.13. Extension metadata (R1) and the VA driver choice (R4) were
  fixed at 15:50–15:52.

---

## 2. Suite facts (verified 2026-12-25)

| Item | Result |
|---|---|
| `dists/forky/Release` | `Suite: testing`, `Codename: forky`, `Date: Fri, 25 Dec 2026 02:29:30 UTC`, `Components: main contrib non-free-firmware non-free`, `Architectures: … arm64 …`; Debian 14 is **not released yet** (trixie is 13.8 stable) |
| `dists/forky-updates/Release` | Exists, `Suite: testing-updates`, `Codename: forky-updates`; **Packages indices empty** (0-byte `Packages`, 32-byte `Packages.xz`) — safe to enable; will fill when forky becomes stable |
| `dists/forky-security` (deb.debian.org/debian-security) | Exists, `Suite: testing-security`, `Codename: forky-security`; **empty** today |
| `dists/forky-backports` | Exists, `Suite: testing-backports`, **empty**; intentionally omitted from our sources |
| forky `/usr/lib/os-release` (base-files 14.2) | `PRETTY_NAME="Debian GNU/Linux forky/sid"`, `VERSION_CODENAME=forky`, **no `VERSION_ID`**; ID=debian |
| Archive signing keys | `apt-get update` for forky/-updates/-security succeeded with the host's trixie `debian-archive-keyring` (2025.1) |
| Mirror URLs | `http://deb.debian.org/debian` and `http://deb.debian.org/debian-security` (http works; https also verified) |

Consequence for checks: match `ID=debian` and `VERSION_CODENAME=forky` (or a dynamic
capability check), **not** `VERSION_ID=14`/`Debian GNU/Linux 14` and not `trixie`.

---

## 3. Exact config diffs (trixie → forky)

### 3.1 `sources.list`

```diff
-# Debian 13 (trixie) arm64 sources for the erhai Debian rootfs.
-# trixie-backports is used for Mesa (26.1.6, Adreno 830) and the
-# PipeWire/WirePlumber/libcamera audio/camera stack; see apt-preferences.
-deb http://deb.debian.org/debian trixie main contrib non-free-firmware
-deb http://deb.debian.org/debian trixie-updates main contrib non-free-firmware
-deb http://deb.debian.org/debian trixie-backports main contrib non-free-firmware
-deb http://deb.debian.org/debian-security trixie-security main contrib non-free-firmware
+# Debian forky (testing, Debian 14) arm64 sources; no backports, no pins.
+deb http://deb.debian.org/debian forky main contrib non-free-firmware
+deb http://deb.debian.org/debian forky-updates main contrib non-free-firmware
+deb http://deb.debian.org/debian-security forky-security main contrib non-free-firmware
```

`forky-backports` must **not** be added. For `SUITE=sid` use only `deb ... sid main contrib
non-free-firmware`; for `SUITE=stable` (once forky is 14) use `stable`, `stable-updates`,
`stable-security` — codename suites (`forky`, `forky-updates`, `forky-security`) also keep
working unchanged after the release. See `sources-forky.list` for migration notes.

### 3.2 `apt-preferences`

```diff
-Explanation: erhai Debian rootfs: Mesa 26.1.6 from trixie-backports (Adreno 830 / freedreno a8xx)
-Package: libgl1-mesa-dri libegl-mesa0 libgbm1 libglx-mesa0 mesa-libgallium mesa-vulkan-drivers mesa-va-drivers
-Pin: version 26.1.6-1~bpo13+1
-Pin-Priority: 990
-
-Explanation: ... PipeWire 1.6 / WirePlumber 0.5.12 / libcamera 0.7+0.8 from trixie-backports
-Package: pipewire ... libcamera0.7 libcamera0.8 libcamera-ipa libcamera-tools libcamera-v4l2 gstreamer1.0-libcamera
-Pin: release n=trixie-backports
-Pin-Priority: 990
+# intentionally EMPTY: no Pin: stanzas (comment-only file, see apt-preferences-forky)
```

Also **remove `APT::Default-Release "trixie"`** from `hooks/setup.sh`'s
`/etc/apt/apt.conf.d/80-erhai-apt`. With only forky/-updates/-security, default priorities
(500) pick the newest available version and need no default release; keeping a default
release would fight a later move to sid/15. Also delete the old
`/etc/apt/preferences.d/10-erhai-rootfs` on dist-upgrade from 1.0.x (the 990 pin would
otherwise hold Mesa 26.1.6/PipeWire 1.6.9 back).

### 3.3 `packages.list`

Active entry count: **178** = 174 planned (171 − 3 removed + 6 added: `lz4`,
`gnome-shell`, `gnome-snapshot`, `showtime`, `gnome-terminal`, `libssc2`; `gnome-snapshot` was
already a gnome-core 48 dependency, installed as 48.0.1-1 in trixie, listed explicitly for
clarity/verification) + 4 appended at 15:52 (`qcom-va-driver`, `qcom-va-driver-tests`,
`ffmpeg`, `gstreamer1.0-dav1d`). Removed lines and new entries (full file in
`packages-forky.list`):

```diff
-pipewire/trixie-backports            +pipewire
-pipewire-bin/trixie-backports        +pipewire-bin
-pipewire-audio/trixie-backports      +pipewire-audio
-pipewire-pulse/trixie-backports      +pipewire-pulse
-pipewire-alsa/trixie-backports       +pipewire-alsa
-wireplumber/trixie-backports         +wireplumber
-libspa-0.2-bluetooth/trixie-backports +libspa-0.2-bluetooth
-libspa-0.2-libcamera/trixie-backports +libspa-0.2-libcamera
-pipewire-libcamera/trixie-backports  +pipewire-libcamera
-gstreamer1.0-pipewire/trixie-backports +gstreamer1.0-pipewire
-mesa-libgallium/trixie-backports     +mesa-libgallium
-libgl1-mesa-dri/trixie-backports     +libgl1-mesa-dri
-libegl-mesa0/trixie-backports        +libegl-mesa0
-libgbm1/trixie-backports             +libgbm1
-libglx-mesa0/trixie-backports        +libglx-mesa0
-mesa-vulkan-drivers/trixie-backports +mesa-vulkan-drivers
-mesa-va-drivers/trixie-backports     +mesa-va-drivers        # now a transitional meta; VA drivers live in mesa-libgallium
-gstreamer1.0-libcamera/trixie-backports +gstreamer1.0-libcamera
-libcamera0.8/trixie-backports        +libcamera0.8
-libcamera-ipa/trixie-backports       +libcamera-ipa
-libcamera-tools/trixie-backports     +libcamera-tools
 # removed from forky:
-gstreamer1.0-vaapi                    # no package; libgstva.so in gstreamer1.0-plugins-bad
-libcamera0.7                          # only libcamera0.8 exists
-gnome-session-xsession                # GNOME 51 Wayland-only
 # added (174 planned):
+lz4                                   # also in repo's in-progress list; small CLI
+gnome-shell                           # explicit: Provides polkit-1-auth-agent; avoids xfce-polkit fallback
+gnome-snapshot                        # gnome-core 51 dep; camera app
+showtime                              # gnome-core 51 dep; replaces totem
+gnome-terminal                        # compatibility with overlay favorites; ptyxis is gnome-core 51 default
+libssc2                               # explicit; iio-sensor-proxy 3.9 Depends it
 # appended at 15:52 (active; aligned with repo's in-progress list):
+qcom-va-driver                        # packaged Iris V4L2 VA driver (R4); overlay erhai-iris-vaapi -> OBSOLETE
+qcom-va-driver-tests                  # upstream VA driver tests (on-device validation)
+ffmpeg                                # software decode/encode fallback + CLI/libs
+gstreamer1.0-dav1d                    # GStreamer dav1d AV1 decoder (software fallback)
```

Ordering matters for one apt choice: `gnome-shell` must be an explicit target (position in
the list did not matter in testing; explicit `gnome-shell` last or first both worked), see R7.

### 3.4 `hooks/setup.sh`

| Trixie | Forky |
|---|---|
| installs `sources.list` with trixie + updates + security + backports | generate/install forky + forky-updates + forky-security (or SUITE/UPDATE_SUITE/SECURITY_SUITE variables) |
| installs `apt-preferences` with two 990 pins | install comment-only file (or none); keep `/etc/apt/preferences.d/10-erhai-rootfs` empty so an old pin file is replaced |
| `APT::Default-Release "trixie"` | **omit** `APT::Default-Release` |
| header/log text "mesa 26.1.6 + pipewire … backports" | no version strings |

The current repo `hooks/setup.sh` (15:47) already implements the SUITE/UPDATE_SUITE/
SECURITY_SUITE generation; keep that, but fix the `ROOTFS_WORK` error message which still
says `build/forky-build/rootfs-work` while callers set `ROOTFS_WORK` to the actual workdir.

### 3.5 `build-rootfs.sh`

* Suite argument `trixie` → `forky` (or `$SUITE`, default `forky`; `sid` implies empty
  updates/security; `stable` gets `-updates`/`-security`).
* Header/output comments: rootfs is `build/forky-rootfs`, image `build/rootfs-forky.img`
  (comments still say `build/debian-rootfs` in places; repo's current version has mixed
  paths: `ROOTFS=$BUILD_DIR/forky-rootfs` vs docs `build/forky-build/forky-rootfs`).
* No package-version or backport text; package count assertion `>100` still fine.
* `verify-rootfs.sh` hook at end: trixie `build/rootfs-work/verify-rootfs.sh` is obsolete;
  either drop it (new verifier is `build/verify/verify_rootfs.py --root … --img …`) or keep
  an optional capability-only script. Repo removed it from `build/rootfs-work`, so the
  `[ -x … ]` branch is now skipped.
* The current `build/rootfs-work/build-rootfs.sh` still says `RT: 4 GiB` etc. fine; disk
  check `>6 GiB` fine (trixie rootfs 4.2 GiB; forky approximately similar, see §7).
* `--variant=apt` with no `--no-install-recommends`: in practice trixie inventory shows
  Recommends were **not** installed (gnome-tour/locales-all/rygel absent) though the comment
  claims `--no-install-recommends`; forky `gnome-core` Recommends are all either explicit
  (firefox-esr, gnome-remote-desktop, network-manager) or installed as hard deps
  (`gnome-software-plugin-deb` via gnome-software Depends). Still, explicitly passing
  `--aptopt='APT::Install-Recommends "false"'` would make the intent unambiguous.

### 3.6 `hooks/customize.sh`

* **GDM config**: forky GDM 51.2-1's `/usr/share/gdm/gdm.schemas` has **no `WaylandEnable`**
  key; it was replaced by `daemon/XorgEnable` (default `true`, "Allow X11 sessions to be
  started … requires GDM built with x11-support"). `/etc/gdm3/daemon.conf` default has no
  `WaylandEnable`. Change:
  ```diff
  -WaylandEnable=true
  +XorgEnable=false
  ```
  (or omit both; no X11 session package exists in forky). `customize.sh` still writes
  `WaylandEnable=true` (workspace trixie copy and current repo copy).
* `/etc/gdm3/daemon.conf`, `/etc/gdm3/greeter.dconf-defaults`, `/usr/share/gdm/dconf/…`
  paths still exist in gdm3 51.2 (filelist verified).
* `/etc/chrony/chrony.conf` exists after `chrony` 4.9-3 postinst (from
  `/usr/share/chrony/chrony.conf`) and still has `makestep 1 3`, `confdir /etc/chrony/conf.d`,
  `sourcedir /etc/chrony/sources.d` → NTS bootstrap config works unchanged.
* Service units enabled by `customize.sh` all exist in forky packages: `gdm3.service`,
  `NetworkManager.service`, `NetworkManager-dispatcher.service` (D-Bus alias),
  `bluetooth.service`, `ssh.service`, `systemd-resolved.service`, `chrony.service`,
  `tuned.service`, `tuned-ppd.service`, `switcheroo-control.service`,
  `accounts-daemon.service`, `ModemManager.service`, `upower.service`.
* `/etc/NetworkManager/conf.d/10-erhai.conf` (`plugins=keyfile`, `dns=systemd-resolved`)
  still valid for NetworkManager 1.58.1.
* Locale/user/fstab/machine-id logic is version-agnostic. `update-locale` is at
  `/usr/bin/update-locale` (first trixie build failed because it called `/usr/sbin/update-locale`;
  fixed in the salvaged tree — keep the fix).

### 3.7 Verifiers

Trixie `build/rootfs-work/verify-rootfs.sh` (480 lines) is obsolete: it pins
`26.1.6-1~bpo13+1`, `1.6.9-2~bpo13+1`, `0.5.12-1~bpo13+1`, `0.7.1-1~bpo13+1`,
`0.8.0-4~bpo13+1`, checks `VERSION_CODENAME=trixie`, trixie sources + pins, GNOME 48
metadata, `erhai-mesa-a830-fix` presence and `libcamera0.7`. Move to
`OBSOLETE/debian13-backports/`.

Trixie `build/verify/verify_rootfs.py` (still in repo; workspace file was replaced at 15:45
by the version-agnostic verifier) had these forky-breaking checks:

| Old check | Why it fails on forky | Fix (already in workspace rewrite) |
|---|---|---|
| `os-release is Debian 13 trixie` | forky os-release says `forky/sid`, no VERSION_ID | check `ID=debian` + report codename |
| exact pins in `for p,v in [...]` | `libcamera0.7` absent, `~bpo13` pins gone | capability floors / presence only |
| `GNOME 48 extension metadata` (`"48"` in metadata) | GNOME is 51; metadata must include 51 | read installed `gnome-shell` major, require it in metadata |
| `Mesa A830 wildcard pre-applied`: `old-bytes not in libgallium` | forky 26.3.2 contains **both** old and new patterns → `old not in` is False | require new pattern `01000544ffff0000`; do **not** require old absent |
| `erhai-mesa-a830-fix` installed | obsolete; new verifier asserts it is NOT installed | remove script + check |
| `libcamera0.7` / `0.8` version pins | only 0.8 exists | generic `libcamera*` presence + `libcamera-ipa` |
| image `os-release` needle `Debian GNU/Linux 13` | forky says `Debian GNU/Linux forky/sid` | needle `ID=debian` |
| overlay path `usr/lib/erhai/sensors/libexec/iio-sensor-proxy` | private binary removed for forky | distro `usr/libexec/iio-sensor-proxy`, no private binary |
| overlay path `dri/v4l2_drv_video.so` + `dri/msm_drv_video.so` | kept only if overlay Iris VA is kept; collides with `qcom-va-driver` | decide R4 and keep checks in sync |

Also `build/verify/verify_package.py` old version hard-coded `Debian 13`/`13 (trixie)` and
`debian13-skyward-erhai.zip`; updated workspace version is suite-agnostic and defaults to
`debian14-forky-skyward-erhai.{zip,manifest.json}`.

### 3.8 `build/build-rootfs-image.sh`

Old version installed `erhai-mesa-a830-fix` and ran `erhai-mesa-a830-fix --root "$ROOTFS"`
to pre-patch Mesa 26.1.6. **That fails on forky Mesa 26.3.2**: old count == 1 and new count
== 1 → the tool exits with "does not have exactly one 0xffff44050000 entry … refusing"
(`set -e` would abort the image build). Current workspace version already removes the
install/run and documents it in `OBSOLETE/`; keep that.

`build/pack/system.toml` (old trixie artifact) still says `name="Debian 13"`,
`version="13 (trixie)"`; `build/pack/build-skyward-pack.sh` has already been parameterised
(`debian14-forky-skyward-erhai`, `DISTRO_NAME="Debian 14 (forky)"`, `DISTRO_VERSION="14 (forky)"`).
Update `tools/release-assets.sh` (still hard-codes `debian13-skyward-erhai.*`) and the
`test-skyward-store-extract.sh` fixture (`version = "13 (trixie)"`).

---

## 4. Package availability, versions, removed/renamed

**Method:** downloaded and parsed forky `main`, `contrib`, `non-free-firmware`
`binary-arm64` + `binary-all` `Packages.xz` (2026-12-25); all 171 trixie list entries
checked; full mapping in `package-map-forky.tsv`.

* **168 / 171 present** in forky (all at newer versions except `libcamera-ipa`,
  `gstreamer1.0-libcamera`, `libcamera0.8`, `fonts-noto-cjk`, `fonts-liberation`,
  `wireless-regdb` which are the same/older-looking upstream versions).
* **3 removed**: see table below.
* **All 15 `/trixie-backports` entries resolve to forky main**; forky-backports unnecessary.

### 4.1 Removed / renamed (need a decision or replacement)

| Trixie entry | Forky status | Replacement / notes |
|---|---|---|
| `gstreamer1.0-vaapi` | **removed** from testing+unstable (`1.26.8-2` last; tracker: "gstreamer-vaapi REMOVED from testing") | No package. `gstreamer1.0-plugins-bad` (1.28.10-3) ships `libgstva.so` with `vah264dec/enc`, `vah265dec/enc`, `vah266dec`, `vavp9dec/enc`, `vavp8dec/enc`, `vaav1dec/enc`, `vajpegdec`, `vampeg2dec`. The legacy `libgstvaapi.so` elements (`vaapidecodebin`, `vaapih264dec`, `vaapih265dec`, `vaapipostproc`, `vaapisink`, `vaapijpegenc`) are gone; GStreamer 1.28 puts the new `va` plugin in `gst-plugins-bad`. |
| `libcamera0.7` | **removed** (trixie-backports only; 0.7.1) | Only `libcamera0.8` **0.8.0-4** in forky. Keep `libcamera0.8`, `libcamera-ipa` 0.8.0-4, `libcamera-tools`, `gstreamer1.0-libcamera` 0.8.0-4; `pipewire-libcamera`/`libspa-0.2-libcamera` 1.6.12 link `libcamera0.8`. |
| `gnome-session-xsession` | **removed** | GNOME 51 is Wayland-only: `gnome-session 51.0-2` ships `/usr/share/wayland-sessions/gnome.desktop` only; `xwayland 2:26.1.0-1` is a Depends of gnome-session and still runs X11 apps. |
| `gnome-terminal` (implicit via gnome-core 48) | still packaged (`3.60.0-6`) but **no longer pulled** | gnome-core 51 Depends `ptyxis 50.1-1` only (trixie: `gnome-terminal \| gnome-console \| ptyxis`). Listed explicitly in `packages-forky.list` for overlay-favorites compatibility; drop it if switching favorites to `org.gnome.Ptyxis.desktop`. |
| `totem` (implicit via gnome-core 48) | still packaged (`43.2-12`) but **no longer pulled** | gnome-core 51 Depends `showtime 50.1.1-1` only (trixie: `totem \| showtime`). `showtime` listed explicitly. |
| `evince` (implicit via gnome-core 48) | not pulled by gnome-core 51 | gnome-core 51 Depends `papers 51.x` (trixie: `evince \| papers`). |
| `gnome-system-monitor` (implicit) | not pulled by gnome-core 51 | gnome-core 51 Depends `resources 51.x`. |
| `tracker`/`tracker-extract` (implicit) | not pulled | `nautilus` now Depends `localsearch`. |
| `gnome-console` (implicit alternative) | still packaged (`51.0-2`) but **not pulled** | ptyxis is default; optional. |
| `libcamera-v4l2` | present (`0.8.0-4`), pulled automatically | was installed in trixie via backports; forky pulls it via `libcamera-tools`. |
| `xserver-xorg*` / `x11-*` | all present in forky (xserver-xorg `1:7.7+26`, xserver-xorg-core `2:21.1.26-1`, video-fbdev `1:0.5.0-2+b3`, input-libinput `1.5.0-1+b1`) | GNOME 51 has no X11 session; gdm3 51 still **Depends** `x11-xserver-utils`, `x11-common` and Recommends `x11-xkb-utils`. Keep `x11-*`; the `xserver-xorg*` trio is legacy/optional (sim: dropping all three + `libpciaccess0`/`xserver-xorg-core` saves 5 packages only). |
| `mesa-va-drivers` | present `26.3.2-2`, now transitional (`Depends: mesa-libgallium`, empty) | VA drivers (`*_drv_video.so`) moved into `mesa-libgallium` 26.3.2-2; `mesa-libgallium` Provides `mesa-va-drivers`/`va-driver`. Keeping the entry is harmless. |
| `libcamera0.7` etc. | — | — |

### 4.2 New / optional forky packages worth knowing

| Package | Forky version | Note |
|---|---|---|
| `gnome-snapshot` | 51.0-2 | Camera app; already a gnome-core 48/51 Depends; Depends `gstreamer1.0-libcamera`, `gstreamer1.0-pipewire`, `gstreamer1.0-plugins-bad`; Recommends `libcamera-ipa`, `libspa-0.2-libcamera`. |
| `showtime` | 50.1.1-1 | GNOME video player; gnome-core 51 Depends. |
| `ptyxis` | 50.1-1 | Default terminal in gnome-core 51; provides `x-terminal-emulator`; desktop `org.gnome.Ptyxis.desktop`. |
| `papers` / `loupe` / `resources` / `localsearch` | 51.x / 51.x / 51.x / 51.x | evince/eog/gnome-system-monitor/tracker replacements. |
| `gnome-shell-extension-kimpanel` | 0.0~git20261101.b91a977-1 | Forky package, Depends `gnome-shell (>=51~, <<52~)`, pulls `fcitx5` + `fcitx5-module-kimpanel` (+11 pkgs). Ships the same `/usr/share/gnome-shell/extensions/kimpanel@kde.org` path as the overlay copy. Optional. |
| `qcom-va-driver` | 1.1.0-1 | Debian-packaged Iris V4L2 VA driver (upstream radxa-pkg/qcom-va-driver, libva-v4l2 contributors). Installs `dri/qcom_drv_video.so` + `dri/msm_drv_video.so`, **no** `v4l2_drv_video.so`. **Now ACTIVE** in forky list (15:52); overlay Iris VA archived to OBSOLETE. See R4. |
| `qcom-va-driver-tests` | 1.1.0-1 | Upstream driver test binaries; active in forky list (optional, small). |
| `ffmpeg` | 7:9.1-3+b1 | Software decode/encode + CLI/libs; active in forky list (adds libavdevice63, libavc1394-0, libiec61883-0, libxcb-shape0, libxv1). |
| `gstreamer1.0-dav1d` | 0.15.4-2 | GStreamer dav1d AV1 decoder (software fallback; Iris has no AV1 decode); active in forky list. |
| `hexagonrpcd` / `libhexagonrpc0.4` | 0.4.0-2 | Forky packages; overlay ships newer `hexagonrpc 0.5.0-g598b591` + 6 erhai patches at `/usr/lib/erhai/sensors/bin/hexagonrpcd`. Not needed as packages. |
| `libssc2` / `libssc-bin` | 0.4.4-2.1 | Forky libssc; `iio-sensor-proxy` 3.9-1 Depends `libssc2`; `libssc-bin` not pulled. See R6. |
| `qcom-phone-utils`, `rmtfs`, `tqftpserv`, `libqrtr1`, `qrtr-tools`, `fastrpc-support`/`libfastrpc1` (contrib), `hexagon-dsp-binaries-qualcomm-sm8750-mtp` (non-free-firmware) | forky main/contrib/non-free-firmware | Available for a future upstream-stack cleanup; not needed with the overlay. |
| `libcamera-v4l2` | 0.8.0-4 | Pulled by `libcamera-tools`. |

### 4.3 Key version table (forky, 2026-12-25; trixie in parentheses)

| Area | Forky versions |
|---|---|
| Mesa / graphics | `mesa-libgallium` **26.3.2-2**, `libgl1-mesa-dri` 26.3.2-2, `mesa-vulkan-drivers` 26.3.2-2, `mesa-va-drivers` 26.3.2-2 (transitional), `libegl-mesa0`/`libgbm1`/`libglx-mesa0` 26.3.2-2; deps: `libllvm22 1:22.1.8-4+b1`, `libdrm2`/`libdrm-amdgpu1`/`libdrm-common` **2.4.134-3** (trixie 2.4.124), `libc6 2.44-6` (trixie 2.41); `libvulkan1 1.4.363.0-1`, `libegl1`/`libgles2`/`libgl1` 1.7.0-3+b1; `libva2`/`libva-drm2`/`libva-x11-2` **2.24.1-2**, `vainfo 2.23.0-1`, `vulkan-tools 1.4.341.0+dfsg1-1`, `mesa-utils 9.0.0-2+b3` |
| Audio | `pipewire`/`pipewire-bin`/`pipewire-pulse`/`pipewire-alsa`/`libspa-0.2-bluetooth`/`libspa-0.2-libcamera`/`gstreamer1.0-pipewire` **1.6.12-1+b1**, `pipewire-audio`/`pipewire-libcamera` 1.6.12-1, `wireplumber`/`libwireplumber-0.5-0` **0.5.21-1**, `alsa-ucm-conf 1.2.16.1-1`, `alsa-utils 1.2.16-1`, `pavucontrol 6.1-1+b1` |
| Camera | `libcamera0.8` **0.8.0-4**, `libcamera-ipa` 0.8.0-4 (Depends `libtensorflow-lite2.14.1`), `libcamera-tools` 0.8.0-4, `libcamera-v4l2` 0.8.0-4, `gstreamer1.0-libcamera` 0.8.0-4; **`libcamera0.7` absent** |
| GStreamer | `gstreamer1.0-plugins-bad` **1.28.10-3**, plugins-base/good/libav/gl/alsa/tools **1.28.10-1**, `gstreamer1.0-gtk4 0.15.2-4`, `python3-gst-1.0 1.28.10-1`; **`gstreamer1.0-vaapi` absent**; `plugins-good` ships `libgstvpx.so` + `libgstvideo4linux2.so`, `plugins-bad` ships `libgstva.so` |
| GNOME | `gnome-shell` **51.0-4+b1**, `gnome-shell-common` 51.0-4, `gnome-core` **1:51+2**, `gdm3` **51.2-1**, `gnome-session`/`-bin`/`-common` **51.0-2**, `gnome-settings-daemon` 51.0-2, `gnome-control-center` 1:51.1-2, `nautilus` 51.0.1-3, `gnome-terminal` 3.60.0-6, `ptyxis` 50.1-1, `gnome-snapshot` 51.0-2, `showtime` 50.1.1-1, `gnome-software` 51.1-1 (+plugin-deb), `gnome-remote-desktop` 51.1-1, `gnome-tweaks` 49.0-1, `yelp` 49.2-1, `gnome-calculator` 1:51.1-1, `gnome-disk-utility` 46.1-3, `upower` 1.91.6-1, `at-spi2-core` 2.62.2-1, `desktop-base` 14.0.0~pre3, `gsettings-desktop-schemas` 51.0-2, `gjs` 1.90.1-1, `xdg-desktop-portal-gnome` 51.0-2, `xwayland 2:26.1.0-1` |
| Sensors / power | `iio-sensor-proxy` **3.9-1** (+ `libssc2` 0.4.4-2.1), `tuned`/`tuned-ppd` **2.27.0-1**, `systemd-zram-generator` 1.2.1-2+b2, `libinput10`/`-bin`/`-tools` 1.33.1-1, `evtest` 1:1.36-1+b1, `switcheroo-control 3.0-4`, `bolt 0.9.11-1` |
| Networking / BT | `network-manager` **1.58.1-1+b1**, `nm-connection-editor 1.36.0-5`, `modemmanager 1.24.2-2+b1`, `bluez`/`bluez-obexd` **5.88-1+b1**, `wpasupplicant 2:2.11-10`, `iw 6.17-1+b1`, `rfkill 2.42.4-1`, `wireless-regdb 2026.09.03-1`, `libqmi-glib5`/`-proxy`/`-utils` 1.38.0-1+b1, `libmbim-glib4` 1.34.0-1+b1, `libqrtr-glib0 1.4.0-1+b1` |
| Base / Python | `systemd` **262.2-1**, `dbus` 1.16.6-2, `chrony` 4.9-3, `openssh` 1:10.6p2-1, `firefox-esr` **153.8.0esr-2**, `python3` **3.14.8-1**, `python3-gi` 3.58.1-1+b1, `python3-dbus` 1.5.1-2, `python3-numpy` 1:2.4.6+ds-5+b1, `libglib2.0-0t64` 2.90.2-1, `gir1.2-gtk-4.0` 4.24.1+ds-1, `gir1.2-gtk-3.0` 3.24.52-3, `libqmi`/`qmi` above, `libprotobuf-c1` 1.5.1-1+b2 |
| Fonts / i18n | `fonts-noto-color-emoji 2.051-1`, `fonts-noto-cjk 1:20240730+repack1-1`, `fonts-dejavu-core 2.37-9`, `fonts-liberation 1:2.1.5-3`, `ibus 1.5.35-1`, `ibus-gtk3/gtk4`, `ibus-libpinyin 1.16.6-1` |

Full 171-entry mapping — including `libssc2`, `qcom-va-driver` etc. — is in
`package-map-forky.tsv`. The simulation's complete installed set and trixie-vs-forky delta
are summarized in §7.

---

## 5. Risky changes & version-specific code paths

Each item: **what I found / evidence → what to change**. "Already" means I saw a parallel
agent do it by ~15:47; "open" means it was still present when I checked.

### R1. GNOME 51 extension metadata — **RESOLVED at 15:50 (keep verifying on device)**
* Finding (my draft): forky `gnome-shell 51.0-4+b1` validates metadata `shell-version`
  against the installed major (`51`); at 15:47 `charge-indicator` and `kimpanel` overlay
  metadata listed only `["48","49","50"]` → would not load on GNOME 51 (`erhai-torch`
  already had 51). Forky has a `disable-extension-version-validation` key as an override.
* API check on extracted GNOME Shell 51 JS (`libshell-51.so` gresource): `QuickSlider` still
  has `icon-name`, `gicon`, `icon-reactive`, `icon-label`, `menu-enabled`,
  `menu-button-accessible-name`, `icon-clicked`, `this.slider`, `this.menu`; `PanelMenu`
  still exports `Button`/`ButtonBox` with `_init(menuAlignment, nameText, dontCreateMenu)`;
  `PopupMenu` still exports `PopupMenuItem`, `PopupBaseMenuItem`, `PopupSeparatorMenuItem`,
  `PopupSwitchMenuItem`, …; `SystemIndicator.quickSettingsItems` exists;
  `addExternalIndicator` still exists in `ui/panel.js:423`; `Extension` base class unchanged.
* Update 15:50: overlay metadata now lists **48–52** for all three extensions;
  `kimpanel@kde.org` JS patched for GNOME 51 (`StBoxLayout:vertical` removal /
  `Meta.Backend.lock_layout_group` guard); `99_erhai-extensions.gschema.override` rewritten
  for GNOME 48–52; new `build/verify/verify_gnome_extensions.py` (version-agnostic; note its
  docstring usage path mentions `build/gnome-ext/verify/…` — update to `build/verify/…`).
* Remaining: on-device smoke test (`erhai-torch` torch control + `charge-indicator` panel);
  keep `verify_rootfs.py` dynamic-major check.

### R2. GDM 51 `WaylandEnable` → `XorgEnable` — **open**
* Evidence: forky `gdm3 51.2-1` `/usr/share/gdm/gdm.schemas` defines `daemon/XorgEnable`
  (default true) and has **no** `daemon/WaylandEnable`; default `/etc/gdm3/daemon.conf` has
  no `WaylandEnable`; GDM NEWS says X11 support removed upstream except launching other
  desktops' X11 sessions. `customize.sh` (both workspace trixie copy and current repo copy)
  still writes `WaylandEnable=true`. `verify_rootfs.py` (new) does not check it.
* Action: write `XorgEnable=false` (or nothing) instead of `WaylandEnable=true`; update
  comments; if keeping a check, assert no `AutomaticLoginEnable=true` and (optionally)
  `XorgEnable=false`.

### R3. Mesa 26.3.2 makes `erhai-mesa-a830-fix` obsolete and breaks the old "old-bytes absent" check — **partially done**
* Evidence: forky `libgallium-26.3.2-2.so` (52,365,328 B) contains old `0xffff44050000` ×1
  **and** new `0xffff44050001` ×1; `libvulkan_freedreno.so` (15,024,888 B) same. Patched
  trixie rootfs: old ×0, new ×1. `erhai-mesa-a830-fix` refuses unless old==1 and new==0.
* Already: workspace `build-rootfs-image.sh` stopped installing/running the patch;
  workspace `verify_rootfs.py` asserts new bytes present and tool absent.
* Still open: workspace `build/scripts/erhai-mesa-a830-fix` was removed at ~15:53, but the
  repo (`github/erhai-debian-skyward`) still has it in `build/scripts/` (its copy is in
  `OBSOLETE/debian13-backports/`, untracked); `.github/workflows/ci.yml` still `py_compile`s
  it; `build/scripts/tests/test-erhai-compat-report.sh` no longer checks it (updated 15:45);
  `build/scripts/README.md` still documents 26.1.6.
* Action: move `build/scripts/erhai-mesa-a830-fix` to `OBSOLETE/debian13-backports/` (remove
  from `build/scripts`), drop from CI + README; update `erhai-hw-diag` labels (R13).

### R4. VA-API driver: overlay `erhai-iris-vaapi` vs new `qcom-va-driver 1.1.0-1` — **DECIDED at 15:52: qcom-va-driver**
* Finding (my draft): overlay shipped `/usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so` +
  `msm_drv_video.so -> v4l2_drv_video.so` (hand-built `erhai-iris-vaapi`); fork `libva2
  2.24.1-2` is VA-API 1.24 and the overlay driver exports `__vaDriverInit_1_23` +
  `__vaDriverInit_1_0` (so it would load on 1.24 too). Forky main has **`qcom-va-driver
  1.1.0-1`** (upstream radxa-pkg/qcom-va-driver): installs `qcom_drv_video.so` +
  `msm_drv_video.so`, **no `v4l2_drv_video.so`**; `LIBVA_DRIVER_NAME=qcom` if explicit.
  Its README notes some features need newer `qcom-iris` kernel patches (decode-order
  output, larger capture pools, encoder deblocking filters, error timestamps, NOSHOW
  recycling) not in mainline/7.4.0-rc2; GStreamer VA plugin allowlist needs
  `GST_VA_ALL_DRIVERS=1` (already set).
* Decision/state at 15:52: **`qcom-va-driver` is active** in repo list + this directory's
  list (with `qcom-va-driver-tests`, `ffmpeg`, `gstreamer1.0-dav1d`); overlay
  `erhai-iris-vaapi` (`dri/v4l2_drv_video.so` + symlink) moved to
  `OBSOLETE/debian13-backports/erhai-iris-vaapi/`; `verify_rootfs.py` now checks
  `dri/qcom_drv_video.so` + `dri/msm_drv_video.so` + package `qcom-va-driver`;
  `60-erhai-video.conf` updated for qcom + VA encoder ranks. **My earlier recommendation
  (keep overlay driver first) is superseded by this decision** — fine, but:
  * clean up the remaining dead VA probe in `build/overlay/install-overlay.sh` (lines ~423–456
    still set `LIBVA_DRIVER_NAME=v4l2` and look for `v4l2_drv_video.so`; on forky it will
    WARN because the file is gone — switch to `qcom`/`msm_drv_video.so` or drop it);
  * test on device: `vainfo` (H.264/HEVC/VP9 decode + H.264/HEVC encode), `vulkaninfo`,
    `glxinfo -B`, GStreamer `vah264dec`/`vah265dec`/`vavp9dec`/`vaav1dec` vs `v4l2h264dec`;
    if the 7.4.0-rc2 kernel lacks the qcom-iris patches, expect some VPP/decode-order
    limitations (the overlay's pinned driver had the same dependency, so likely similar);
  * `qcom-va-driver-tests` is active; if you prefer a leaner image, it is optional (1 package).

### R5. Camera stack with libcamera 0.8 only — **mostly resolved by forky**
* Forky `libcamera0.8 0.8.0-4` + `libcamera-ipa 0.8.0-4` are the same source version as
  trixie-backports. `libcamera-ipa` ships `ipa_softisp.so` + `/usr/share/libcamera/ipa/softisp/uncalibrated.yaml`;
  overlay YAMLs (`sc1300cs.yaml`, `sc820cs.yaml`, `Adjust` algorithm) go to `ipa/softisp`
  (0.8) and `ipa/simple` (0.7 path; harmless leftover in forky). `gstreamer1.0-libcamera`
  and `libspa-0.2-libcamera` both link `libcamera0.8`; `gnome-snapshot 51.0-2` Depends on
  `gstreamer1.0-libcamera` and `gstreamer1.0-pipewire` and Recommends `libcamera-ipa` +
  `libspa-0.2-libcamera` (all in list). `pipewire-libcamera` is now a valid metapackage
  (`Depends: libspa-0.2-libcamera`). The trixie "PipeWire camera 0.7 has no IPA 0.7" gap
  is gone. `install-overlay.sh` already loosened its libcamera version logic (no hard 0.7
  string) and still preserves the Adjust YAMLs.

### R6. Sensors: distro `iio-sensor-proxy 3.9` + `libssc2` vs overlay's patched stack — **risky, decide**
* Evidence:
  * Forky `iio-sensor-proxy 3.9-1` Depends `libssc2 (>= 0.4.2)`; binary
    `/usr/libexec/iio-sensor-proxy` NEEDED `libssc.so.2`; distro unit already has
    `RestrictAddressFamilies=… AF_QIPCRTR`, `ExecStart=/usr/libexec/iio-sensor-proxy`.
  * Overlay's `build.json`: private stack = `iio-sensor-proxy 3.9` + patched
    `libssc 0.4.4` (11 patches; notably 0001 "select the delivery and batching of streams
    at run time" and 0002 "choose the stream delivery by sensor type") + `hexagonrpc
    0.5.0-g598b591` (6 erhai patches) — overlay ships those at
    `/usr/lib/erhai/sensors/lib{,exec,bin}` and `/run/erhai-sensors-ssc/env`.
  * Forky's `libssc2 0.4.4-2.1` is stock 0.4.4 (+ CPU-usage patches); binary strings show
    **no** `SSC_SUSPEND_MODE`/`SSC_BATCH_PERIOD_US`/`SSC_FLUSH_PERIOD_US` env support.
    Overlay's patched libssc *does* (`strings` confirms).
  * `erhai-sensors-ssc-delivery` writes `SSC_SUSPEND_MODE`/`SSC_BATCH_PERIOD_US`/
    `SSC_FLUSH_PERIOD_US` to `/run/erhai-sensors-ssc/env`, read by the drop-in
    `EnvironmentFile=-/run/erhai-sensors-ssc/env`.
* Consequence: if forky uses the **distro binary + stock libssc2** (current workspace
  direction: private binary removed, drop-in no longer overrides ExecStart, per updated
  `verify_rootfs.py`), sensors should still work via stock libssc, **but**:
  1. `erhai-sensors-ssc-delivery` becomes a no-op (env ignored) — and the stock libssc
     requests wake-up delivery/batching for the accelerometer (overlay comment: "the
     requests of libssc 0.4.4"), costing power / changing suspend behavior;
  2. the private `libssc`/`iio-sensor-proxy` 3.9 patches (serialize accel polling, quiesce
     callbacks, delivery by sensor type) are lost.
* Options (pick one, test on device):
  * **(A) Keep private binary + private libssc** (trixie-known-good; overlay's 3.9 is the
    same upstream as forky's 3.9 + erhai patches). Revert the drop-in to `ExecStart=`
    override, restore `usr/lib/erhai/sensors/libexec/iio-sensor-proxy` from
    `OBSOLETE/debian13-backports/iio-sensor-proxy/bin/`; keep forky `iio-sensor-proxy` +
    `libssc2` installed (they provide the unit/policy; drop-in overrides ExecStart).
  * **(B) Distro binary + overlays' patched libssc**: add to the drop-in
    `Environment=LD_LIBRARY_PATH=/usr/lib/erhai/sensors/lib` (and verify the stock 3.9
    binary loads patched libssc 0.4.4 via `ldd`/`LD_DEBUG`); keeps `erhai-sensors-ssc-delivery`.
  * **(C) Distro binary + stock libssc2**: simplest; remove/mark the ssc-delivery env as
    no-op; accept stock delivery behavior; keep overlay's `hexagonrpcd 0.5.0` + patches
    (erhai-sensors-rpcd.service still runs `/usr/lib/erhai/sensors/bin/hexagonrpcd`).
* Note forky's `hexagonrpcd 0.4.0-2` is older than overlay's 0.5.0 + patches; keep the
  overlay binary. The OBSOLETE README currently says "distribution binary is used …" — if
  that stands, use option B or C and document the delivery tradeoff.
* **Status at 15:52:** workspace overlay private binary removed; drop-in no longer sets
  `ExecStart`; `verify_rootfs.py` explicitly asserts distro `/usr/libexec/iio-sensor-proxy`
  and "no private Debian-13 iio-sensor-proxy backport" → **option C is the current
  implementation**. If sensors/accelerometer suspend behavior matters, implement B
  (`Environment=LD_LIBRARY_PATH=/usr/lib/erhai/sensors/lib` in the drop-in, quick to test on
  device) or revert to A from OBSOLETE; otherwise remove the now-misleading
  `EnvironmentFile=-/run/erhai-sensors-ssc/env` line and `/usr/sbin/erhai-sensors-ssc-delivery`
  documentation (or keep the tool for future use).

### R7. `gnome-shell` explicit entry avoids `xfce-polkit` fallback — **open (repo list)**
* Evidence: `nm-connection-editor` Depends `policykit-1-gnome | polkit-1-auth-agent`;
  `policykit-1-gnome` does not exist in forky. Simulated install of the repo's current
  ordered list pulls `xfce-polkit` + `xfconf` + `libxfce4ui*` (7 packages). Current
  simulation: repo list (178 entries, incl. `totem`, no `gnome-shell`) → **1199 packages,
  xfce-polkit included**; my list (178 entries, +`gnome-shell`, no `totem`) → **1176
  packages, no Xfce**. Position of `gnome-shell` did not matter (first, mid, last all
  worked). **Live evidence:** the forky build launched 15:39 with the older 172-entry list
  already has `xfce-polkit` (plus `xfconf`/`libxfce4ui*` dependencies) in
  `/var/lib/dpkg/status`, and lacks `gnome-terminal`/`qcom-va-driver`/`ffmpeg`/
  `gstreamer1.0-dav1d`.
* Action: add `gnome-shell` to repo's `packages.list` (my `packages-forky.list` does);
  also note `totem` in repo's list adds 17 packages and is optional now that showtime is
  default. Alternatively rebuild/reconcile the 15:39 rootfs after updating the list.

### R8. GNOME 51 desktop defaults: favorites, apps, schema keys — **open**
* Verified in forky schemas: `org.gnome.desktop.screensaver lock-enabled` exists;
  `org.gnome.settings-daemon.plugins.power ambient-enabled` exists;
  `power-button-action` enum still **only** `nothing/suspend/hibernate/interactive` (no
  `lock`), so overlay's `90_erhai-power` decision to leave it unset is still right (comments
  say "Debian 13 / GNOME 48" — update wording); `enabled-extensions`, `favorite-apps`
  exist. GNOME 51's built-in default favorites are
  `Epiphany, Calendar, Nautilus, Software, TextEditor, Calculator`.
* Overlay `95_erhai-desktop.gschema.override` currently lists
  `org.gnome.Terminal.desktop`, `org.gnome.Console.desktop`, `org.gnome.Yelp.desktop`,
  `io.github.erhai.FocusCamera.desktop`, … In forky: `gnome-terminal` only if kept explicit
  (I kept it); `gnome-console` is **not** installed; `ptyxis` is (`org.gnome.Ptyxis.desktop`);
  `yelp` installed (`org.gnome.Yelp.desktop`); `gnome-snapshot` installed
  (`org.gnome.Snapshot.desktop`); `showtime` installed (`org.gnome.Showtime.desktop`);
  `papers` (`org.gnome.Papers.desktop`), `loupe`.
* Action: update favorites to forky IDs (at minimum replace `org.gnome.Console.desktop`
  with `org.gnome.Ptyxis.desktop`; consider adding `org.gnome.Snapshot.desktop` and
  `org.gnome.Showtime.desktop`); update comments from "Debian 13 / GNOME 48" to GNOME 51.
* `50-erhai-device-settings` uses `[org/gnome/settings-daemon/plugins/power] ambient-enabled=false`
  — key exists in gsd 51 ✅. `95_tablet-charge` uses `sleep-inactive-ac-type='suspend'` ✅.
* `erhai-torch` still avoids passing `menuButtonAccessibleName` (GNOME 48 compat); GNOME 51
  still works without it (default `_('Open menu')` exists in 51), so no change required.

### R9. Python 3.14 & `erhai-bt-address` — **works; comments/tests stale**
* Forky `python3 3.14.8-1`; `erhai-bt-address` tries `socket.bind((0xffff, 3))` first
  (valid on 3.14 per its comment/Ubuntu 3.14), and only falls back to ctypes on
  `EINVAL`/"wrong format". On forky it will take the tuple path and succeed; fallback
  remains harmless. `test-bt-address-bind.sh` still points at `build/debian-rootfs`
  (trixie, Python 3.13) and labels it "Debian 13 Python 3.13"; forky rootfs is
  `build/forky-rootfs` / `build/forky-build/forky-rootfs` (Python 3.14). Update the test to
  check the forky rootfs (Python 3.14 native tuple) and keep the 3.13 fallback check only
  if the trixie rootfs is retained; drop "Debian 13" from labels.
* `erhai-hw-diag` line 554 hint still says "Python 3.13 bind fix required" → make
  version-agnostic ("see erhai-bt-address.service; bind fallback present on 3.13, native
  tuple bind on 3.14+").

### R10. tuned 2.27 — **compatible; comment stale**
* Forky `tuned`/`tuned-ppd 2.27.0-1`; service units `tuned.service` (WantedBy
  multi-user.target) and `tuned-ppd.service` (WantedBy graphical.target, BusNames
  `org.freedesktop.UPower.PowerProfiles` + `net.hadess.PowerProfiles`) unchanged.
  Profile dirs still `/usr/lib/tuned/profiles` (system) + `/etc/tuned/profiles` (user);
  `tuned-ppd` still ships `/etc/tuned/ppd.conf`, so overlay's
  `BindReadOnlyPaths=/etc/tuned/erhai-ppd.conf:/etc/tuned/ppd.conf` target exists;
  `ppd.conf` parser still accepts `[main] default/battery_detection`, `[profiles]`,
  `[battery]` and validates profile names against `tuned.profiles()`. Overlay profiles
  `erhai-{balanced,performance,power-saver}` are picked up.
* Drop-in comment says "TuneD 2.25.1 has no CLI option for the PPD configuration path" —
  update to "Debian 13/14 tuned-ppd 2.2x" or verify 2.27; no functional change needed.
* `tuned-ppd` pulls `python3-pyinotify`, `tuned` pulls `python3-linux-procfs`/`virt-what`
  (all resolve in forky; `virt-what` installed in sim).

### R11. GStreamer VA decode ("vah264dec/vah265dec missing") — **explained; no package needed**
* Trixie rootfs had both `libgstva.so` (new VA elements) and `libgstvaapi.so` (legacy
  gst-vaapi). Both trixie 1.26 and forky 1.28 `libgstva.so` strings include
  `vah264dec/vah265dec/vavp9dec/vaav1dec`; the old failure was the GStreamer VA plugin
  **allowlist** rejecting the Iris V4L2 driver ("Unsupported driver: Iris V4L2 stateful
  VA-API backend"). Overlay `60-erhai-video.conf` already sets `GST_VA_ALL_DRIVERS=1` and
  `GST_PLUGIN_FEATURE_RANK=vah264dec:512,vah265dec:512,vavp9dec:512` (beats V4L2 stateful
  decoders at rank 257). Forky `gstreamer1.0-plugins-good` has `libgstvideo4linux2.so`
  (`v4l2h264dec`/`v4l2h265dec`/`v4l2vp9dec`) and `libgstvpx.so`.
* Action: drop `gstreamer1.0-vaapi`; keep `gstreamer1.0-plugins-bad/good`; no new package.
  Firefox ESR 153.8 still accepts the VA prefs in `erhai-video.js`; prefs path
  `/usr/share/firefox-esr/browser/defaults/preferences/` is unchanged in forky (filelist
  verified).

### R12. GStreamer / libcamera / PipeWire soname/Package transitions
* `libcamera0.7` removed (R5). `gstreamer1.0-libcamera`/`libcamera-ipa`/`libcamera-tools`
  are 0.8.0-4. `pipewire-libcamera` is now a metapackage (Depends `libspa-0.2-libcamera`);
  keep both or just `libspa-0.2-libcamera` (both fine; `packages-forky.list` keeps both).
* `mesa-va-drivers` is now transitional (R3/R4); if you prefer strict minimalism, drop it
  (mesa-libgallium provides `va-driver`), but keeping it costs 0 bytes and preserves parity.

### R13. Stale trixie references left in scripts/tests (as of 15:52)
* `build/scripts/erhai-hw-diag`:
  * line 702 `ipa = self.present(['libcamera-ipa', 'libcamera0.7', 'gstreamer1.0-libcamera'])`
    → drop `libcamera0.7` or match `libcamera0*`;
  * line 554 hint "Python 3.13 bind fix required" → version-agnostic;
  * line 378–390: on 26.3.2 both old+new bytes exist → reports `:A830-patched` even though
    it's stock; rename label to `:A830-native` / "A830 ID present";
  * line 427 was updated to "forky Mesa 26.3+ supports Adreno 830 natively" ✅.
* `build/compat/matrix.json`: GPU entry updated (15:45, `Mesa ≥ 26.3`); camera entry still
  mentions `gnome-snapshot/cheese` — fine; re-run
  `sh build/scripts/tests/test-erhai-compat-report.sh` → 39/39 passes with current matrix.
* `build/scripts/README.md` still documents Mesa 26.1.6 + `erhai-mesa-a830-fix` + "Debian 13
  Python 3.13"; update.
* `build/scripts/tests/test-skyward-store-extract.sh` fixture `version = "13 (trixie)"`;
  `build/pack/system.toml` old artifact; `github/.../tools/release-assets.sh` still
  `debian13-skyward-erhai.*`; `release/` docs 1.0.0.
* `github/erhai-debian-skyward/docs/{BUILDING,COMPATIBILITY,DETAILED-GUIDE,FLASHING,STATUS}.md`,
  `release/README.md`, `release/BUILD_REPORT.md`, root `README.md`/`BUILD_REPORT.md`,
  `build/{rootfs,overlay,scripts}-report.md` — all still trixie/GNOME 48/Mesa 26.1.6.
  (`release/evidence/GPU-ANALYSIS-A830.md` "next step Mesa 26.3 needs newer libc/drm/LLVM"
  is now satisfied by forky; keep as historical 1.0.0 evidence or move under OBSOLETE.)

### R14. `verify_rootfs.py` assumptions to keep in sync
* **Updated 15:52:** the overlay payload list no longer requires `dri/v4l2_drv_video.so`
  and line 153 now checks `qcom_drv_video.so` + `msm_drv_video.so` + `qcom-va-driver` (matches
  the qcom decision). `install-overlay.sh` VA probe still references v4l2 → see R4.
* `no private Debian-13 iio-sensor-proxy backport`, drop-in must not contain `ExecStart`,
  distro `/usr/libexec/iio-sensor-proxy` → matches option C/B; conflicts with option A.
* `erhai-sensors-rpcd.service` + `erhai-sensors-gate.service` presence — both exist in
  overlay ✅.
* `Mesa supports Adreno 830 natively (>= 26.3)` uses `ver_tuple(mesa-vulkan-drivers)`;
  forky 26.3.2 passes; on stable/sid future versions still passes; on a hypothetical Mesa
  `26.3~rc` `ver_tuple` returns (26,3) ✓.
* `GNOME Shell >= 50` dynamic check; `GNOME <major> extension metadata includes current
  major` for **both** erhai-torch and charge-indicator — currently fails for
  charge-indicator until R1 is fixed.
* `no trixie-backports package set in base`: `not any('bpo13' in v …)` — forky clean ✅;
  also fails if someone patches binaries without version change? fine.
* image check `--img default build/rootfs-forky.img` matches `build-rootfs-image.sh`
  (`IMG=$BUILD/rootfs-forky.img`); `--root default build/forky-rootfs` matches
  `build-rootfs.sh` (`ROOTFS=$BUILD/forky-rootfs`) — **but** the live build directory is
  `build/forky-build/forky-rootfs`; pass `--root` explicitly or align the default.
* `suid_expected` list is shorter than old trixie script (dropped samba/pppd/unix_chkpwd etc.);
  forky packages may differ slightly (`pppd`/`unix_chkpwd` groups uid/gid change with
  systemd 262); it only asserts the remaining core binaries; re-check on a built rootfs.

### R15. systemd / host tooling
* Forky `systemd 262.2-1`. Host build environment is systemd 257 (Debian 13). `customize.sh`
  uses `systemctl --root="$root" enable …` (offline symlink creation) — works across
  versions, but the unit files are 262's. `systemd-analyze verify` was run on trixie only;
  re-run on forky units. `erhai-sensors-rpcd.service` uses `BindsTo=dev-erhai\x2dsensors\x2dfastrpc.device`
  etc.; syntax unchanged.
* `systemd-resolved` is still a separate package in forky ✅; `/etc/resolv.conf` symlink
  handling unchanged.
* `mmdebstrap` installs `systemd` etc. with `--variant=apt`; no `usrmerge` issue observed
  (forky has `usr-is-merged`).
* No Debian kernel: forky still has `linux-image-*`; our list excludes them; overlay
  provides the Ubuntu 7.4.0-rc2 modules (1560 `.ko`) + firmware. `qcom-iris.ko` present in
  overlay.

### R16. Rootfs size / package count
* Trixie rootfs tree: 4,260,500,260 B / 4.2 GiB, 1218 packages (36 `~bpo13` packages
  including stale `hyprpolkitagent 0.1.3-2~bpo13+1` + Qt6/QML6/libhypr* from an earlier
  experiment; `policykit-1-gnome` alternative). Forky sim: 1167 packages; estimated similar
  or slightly smaller (old Qt6/QML6/hypr and evince/totem/gnome-system-monitor/tracker
  gone; new GNOME 51 apps/papers/loupe/showtime/resources/localsearch, libssc2, GNOME 51
  libs added). Budget check `<=7.5 GiB` should still pass, but verify on the built rootfs.

### R17. `build/overlay/usr/share/gnome-shell/extensions/kimpanel@kde.org` vs forky package
* Overlay ships `kimpanel@kde.org` with metadata `["48","49","50"]`; forky package
  `gnome-shell-extension-kimpanel` (for 51) installs the same path. Do not install both.
  Either add `"51"` to overlay metadata (keeps no fcitx5 dependency) or drop overlay copy
  and add the package (pulls fcitx5 + 11 deps; needs enabling/configuring for input method
  use). Not enabled by default either way.

### R18. `iio-sensor-proxy` drop-in wording / unit
* Forky distro unit already includes `AF_QIPCRTR`, so the overlay drop-in's
  `RestrictAddressFamilies=AF_QIPCRTR` is a harmless duplicate; keep `Requires=/
  After=erhai-sensors-gate.service` and (option B) `LD_LIBRARY_PATH` or (option A)
  `ExecStart=` + private binary. Current workspace drop-in (15:42) has no `ExecStart` and
  mentions "Debian forky ships iio-sensor-proxy 3.9 built with libssc2" ✅ for option C,
  but its `EnvironmentFile=-/run/erhai-sensors-ssc/env` comment implies the patched libssc
  behavior; either implement option B or note the env is a no-op under stock libssc.

---

## 6. Recommended forky versions (summary for release notes / docs)

| Component | Recommended forky version (2026-12-25) |
|---|---|
| Mesa / DRM / VA / Vulkan | Mesa 26.3.2-2 (libgallium, libgl1-mesa-dri, vulkan, EGL/GBM/GLX), libdrm 2.4.134-3, libva 2.24.1-2, libvulkan 1.4.363.0-1, LLVM 22.1.8, glibc 2.44-6 |
| PipeWire / WirePlumber | 1.6.12-1+b1 / 0.5.21-1 |
| libcamera stack | 0.8.0-4 (libcamera0.8, libcamera-ipa, libcamera-tools, libcamera-v4l2, gstreamer1.0-libcamera) |
| GStreamer | 1.28.10-3 (plugins-bad) / 1.28.10-1 (base/good/libav/gl/alsa/tools), gtk4 0.15.2-4; no gstreamer1.0-vaapi |
| GNOME | Shell 51.0-4+b1, core 1:51+2, GDM 51.2-1, session 51.0-2, Nautilus 51.0.1-3, Control Center 1:51.1-2, Terminal 3.60.0-6, Snapshot 51.0-2, Showtime 50.1.1-1, Ptyxis 50.1-1, Software 51.1-1, Remote Desktop 51.1-1, Tweaks 49.0-1, Yelp 49.2-1, Calculator 1:51.1-1, Disk Utility 46.1-3 |
| Sensors / power | iio-sensor-proxy 3.9-1 + libssc2 0.4.4-2.1, tuned/tuned-ppd 2.27.0-1, systemd-zram-generator 1.2.1-2+b2, libinput 1.33.1-1 |
| Networking / BT | NetworkManager 1.58.1-1+b1, ModemManager 1.24.2-2+b1, BlueZ 5.88-1+b1, wpa_supplicant 2:2.11-10, libqmi 1.38.0, libmbim 1.34.0, libqrtr-glib 1.4.0 |
| Base / desktop apps | systemd 262.2-1, Python 3.14.8-1, Firefox ESR 153.8.0esr-2, OpenSSH 1:10.6p2-1, chrony 4.9-3, GJS 1.90.1-1, GLib 2.90.2-1 |
| Kernel / firmware | **unchanged**: Ubuntu 7.4.0-rc2-erhai kernel + modules (1560 .ko) + erhai firmware from overlay; no Debian kernel/firmware packages |

---

## 7. Validation evidence & exact commands

All commands below are non-root, did not build a rootfs, and touched only `/tmp` plus
`build/forky/`.

### 7.1 Suite/index checks

```sh
# forky Release/InRelease, forky-updates, forky-security (all 200)
curl -fsSL https://deb.debian.org/debian/dists/forky/Release        # Suite: testing, Codename: forky
curl -fsSL https://deb.debian.org/debian/dists/forky-updates/Release
curl -fsSL https://deb.debian.org/debian-security/dists/forky-security/Release
# Packages.xz sizes: forky main arm64 10,300,196 B; forky-updates / security / backports = 32 B (empty)
```

### 7.2 apt update + simulation (authoritative dependency check)

```sh
A=/tmp/forky-apt; mkdir -p "$A"/etc/apt "$A"/var/lib/apt/lists/partial \
  "$A"/var/cache/apt/archives/partial "$A"/var/lib/dpkg; : > "$A"/var/lib/dpkg/status
export APT_OPTS="-o Dir=$A \
  -o Dir::Etc::sourcelist=$PWD/build/forky/sources-forky.list -o Dir::Etc::sourceparts=- \
  -o Dir::Etc::preferences=$PWD/build/forky/apt-preferences-forky \
  -o Dir::Etc::preferencesparts=$A/etc/apt/preferences.d \
  -o Dir::Etc::trustedparts=/etc/apt/trusted.gpg.d -o Dir::Etc::trusted=/etc/apt/trusted.gpg \
  -o Dir::State::status=$A/var/lib/dpkg/status \
  -o APT::Architecture=arm64 -o APT::Architectures::=arm64 \
  -o APT::Sandbox::User=$(id -un)"
apt-get $APT_OPTS update
apt-get $APT_OPTS -s --no-install-recommends install \
  $(grep -vE '^\s*(#|$)' build/forky/packages-forky.list)
```

Result: `update` rc=0 (forky, forky-updates, forky-security fetched); simulation **rc=0,
1176 packages**, no E:/unmet lines.

| Scenario | Entries | Installed | Note |
|---|---|---|---|
| `packages-forky.list` as of 15:58 (178 entries: 174 planned + qcom/ffmpeg/dav1d, with `gnome-shell`) | 178 | **1176** | no xfce-polkit; +9 vs 1167 for qcom-va-driver, qcom-va-driver-tests, ffmpeg, gstreamer1.0-dav1d + libav* |
| 174-entry planned list (before late appends) | 174 | 1167 | no xfce-polkit |
| same minus explicit `gnome-shell` | 173 | 1174 | pulls xfce-polkit + 7 Xfce pkgs |
| repo's current list (178 entries: +`totem`, no `gnome-shell`, +qcom/ffmpeg/dav1d) | 178 | 1199 | xfce-polkit + totem extras |
| repo's 15:39 build list (172 entries, pre-qcom/ffmpeg) | 172 | ~1191 | live build shows xfce-polkit + totem; no qcom/ffmpeg/gnome-terminal |
| drop `xserver-xorg`,`-input-libinput`,`-video-fbdev` | — | −5 pkgs | only libpciaccess0+xserver-xorg-core+meta |
| add `gnome-shell-extension-kimpanel` | +1 | +13 | pulls fcitx5, fcitx5-data/modules, fcitx5-module-kimpanel, libxcb-imdkit1, plasma-wayland-protocols… |
| drop `gnome-terminal` | −1 | −3 | gnome-terminal, gnome-terminal-data, libvte-2.91-0; ptyxis stays |
| add `totem` | +1 | +17 | totem, grilo-plugins, libtotem0, gstreamer1.0-x, … |

### 7.3 Binary / API evidence

* **Mesa A830**: `python3` byte scan of extracted forky debs (downloaded from
  `pool/main/m/mesa/…26.3.2-2`): `libgallium-26.3.2-2.so` old=1, new=1;
  `libvulkan_freedreno.so` old=1, new=1; trixie rootfs patched: old=0, new=1.
  `readelf -d libgallium-26.3.2-2.so` → NEEDED `libLLVM.so.22.1`, `libdrm.so.2`, …
* **libcamera/IPA**: `libcamera-ipa` filelist has `ipa_softisp.so` and
  `/usr/share/libcamera/ipa/softisp/uncalibrated.yaml`; `libcamera0.8` Depends libcamera-ipa
  (Recommends); `iio-sensor-proxy` 3.9-1 NEEDED `libssc.so.2`.
* **GNOME Shell 51 JS** extracted from `/usr/lib/gnome-shell/libshell-51.so` with
  `gresource`: `QuickSlider` constructor/properties, `PanelMenu.Button(menuAlignment,
  nameText, dontCreateMenu)`, `PopupMenu` exports, `SystemIndicator`, `addExternalIndicator`
  (`ui/panel.js:423`), `Extension` class — all present.
* **GDM 51**: `/usr/share/gdm/gdm.schemas` has `daemon/XorgEnable`, no `WaylandEnable`;
  unit `gdm3.service`, `/etc/gdm3/daemon.conf`, `/usr/share/gdm/dconf/` exist.
* **GStreamer**: forky `libgstva.so` strings: `vaav1dec`, `vah264dec`, `vah265dec`,
  `vavp9dec`, `vajpegdec`, `vampeg2dec`, encoders; forky `gstreamer1.0-plugins-bad`
  filelist has only `libgstva.so` (no `libgstvaapi.so`); `plugins-good` has `libgstvpx.so`,
  `libgstvideo4linux2.so`.
* **os-release**: forky base-files 14.2 → `PRETTY_NAME="Debian GNU/Linux forky/sid"`,
  `VERSION_CODENAME=forky`, no VERSION_ID.
* **Configs**: forky chrony 4.9-3 config has `makestep 1 3`, `confdir`, `sourcedir`
  (via `/usr/share/chrony/chrony.conf` + postinst); tuned-ppd 2.27 ships
  `/etc/tuned/ppd.conf` + `tuned-ppd.service`; upower ships `/usr/libexec/upowerd` +
  `upower.service`; unit names for gdm/NM/BlueZ/ssh/tuned/accounts/ModemManager/
  switcheroo verified in forky filelists.
* **Tests**: `sh build/scripts/tests/test-erhai-compat-report.sh` → 39/39 pass with the
  updated matrix (15:45); `bash -n`/`python3 -m py_compile` on updated overlay/verify/hw-diag
  pass.

### 7.4 Package-set deltas (trixie rootfs inventory → forky simulation)

Trixie rootfs 1218 packages vs forky sim 1167 (174-entry planned list; the 178-entry list
adds 9: `qcom-va-driver`, `qcom-va-driver-tests`, `ffmpeg`, `gstreamer1.0-dav1d`, libav*):
186 only-trixie, 135 only-forky (many are renamed library sonames). Headline:

* Removed/renamed groups: `gstreamer1.0-vaapi`, `libcamera0.7`, `gnome-session-xsession`;
  `evince`→`papers`, `totem`→`showtime`, `gnome-system-monitor`→`resources`,
  `tracker-extract`→`localsearch`, `gnome-console`/`gnome-terminal`→`ptyxis`,
  `libmutter-16`→`libmutter-51`, `libllvm19`→`libllvm22`, `libavcodec61`→`libavcodec63`,
  `libicu76`→`libicu78`, `libvpx9`→`libvpx12`, `python3.13`→`python3.14`,
  `gir1.2-girepository-2.0`→`-3.0`, `libsoup2.4` gone; 21 stale Qt6/QML6 + Hyprland
  packages (`hyprpolkitagent 0.1.3-2~bpo13+1`, `libhypr*`, `qml6-*`, `libqt6*`) present in
  trixie rootfs but not in forky sim.
* New in forky sim: `libssc2`, `libglycin*`, `gir1.2-gly-2`, `gir1.2-gnomeqr-4.0`,
  `gst-audio-thumbnailer`, `gst-video-thumbnailer`, `libspice-client-*` (gnome-connections),
  `libxfce*` only in the no-gnome-shell variant, `papers*`, `loupe`, `resources`,
  `localsearch`, `ptyxis`, `showtime`, `libpython3.14*`, `python3.14*`, `xdg-terminal-exec`.
* Trixie rootfs had 36 `~bpo13` packages (the pinned Mesa/PipeWire/WirePlumber/libcamera
  set, plus transitive backport pulls `libasound2t64 1.2.16.1`, `libwayland-client0 1.26.0`,
  `libdw1t64`/`libelf1t64 0.196`, `libcamera-v4l2`, and the stale `hyprpolkitagent` +
  `libhyprlang2`/`libhyprutils13`/`qml6-module-org-hyprland-style`). Forky sim has **zero**
  `bpo13` versions.

---

## 8. OBSOLETE/ plan (Debian 13 / backports / version-pinned artifacts)

The repo already started `OBSOLETE/debian13-backports/` (commit `328a3f6`; at 15:51 the
overlay copy and old verifier files were still untracked). Recommended final layout —
extend the existing directory rather than inventing a second one:

```
OBSOLETE/
  README.md                              # explain 1.0.x vs 1.1.x; "not used by forky builds"
  debian13-backports/
    rootfs-work/                         # trixie builder + sources.list + apt-preferences
                                         #   + packages.list + hooks + logs + packages-installed.*
    rootfs-work/verify-rootfs.sh         # 480-line version-pinned verifier (already copied)
    erhai-mesa-a830-fix                  # Mesa 26.1.6 A830 8-byte patch tool (from build/scripts)
    iio-sensor-proxy/                    # private Ubuntu 3.9 binary + old ExecStart drop-in
    erhai-iris-vaapi/                    # hand-built Iris V4L2 VA driver (v4l2_drv_video.so + msm symlink); replaced by forky qcom-va-driver
    verify-rootfs.py                     # trixie-pinned verifier (old build/verify copy)
    verify_package.py                    # trixie Debian-13 zip verifier (old copy)
    verify-rootfs_report-old.json        # old evidence
    compat/                              # ubuntu-vs-debian-gap.md, ubuntu-debian-package-diff.txt,
                                         #   first-run/* (trixie gap study; matrix.json stays in build/compat)
    docs/                                # trixie README/BUILD_REPORT/reports snapshots if rewritten in place
  debian13-1.0.0/                        # (optional) keep release notes/evidence only; release assets stay in release/
```

What moves vs stays vs is rewritten:

| Path | Action |
|---|---|
| `build/rootfs-work/` (trixie builder, `sources.list`, `apt-preferences`, `packages.list`, `verify-rootfs.sh`, logs, `packages-installed.*`) | **Move to OBSOLETE** (repo already has a copy; workspace still trixie). Generic helpers `apply-overlay.sh`/`finalize-upower.sh`/`post-build-salvage.sh` were copied there too — keep a maintained copy wherever the forky builder/tooling lives (repo's forky builder lives in `build/rootfs-work`, so those helpers should remain available under `build/` too, or be moved to `build/scripts/`). |
| `build/scripts/erhai-mesa-a830-fix` | **Move to OBSOLETE**; remove from `build/scripts`, CI (`py_compile`), build image scripts, tests that assert presence (test-erhai-compat-report updated 15:45), README. |
| `build/verify/verify_rootfs.py` (old), `verify_package.py` (old), `rootfs_report.json`, `package_report.json`, `verify_rootfs.log`, `package_verify.log`, `verify_boot*` old outputs? | Old trixie verifiers/reports → OBSOLETE; new suite-agnostic verifiers live in `build/verify/` and write `*-forky.json`. `verify_boot.py` / boot reports are kernel/Skyward-specific and stay (not Debian-version-specific). |
| `build/overlay/usr/lib/erhai/sensors/libexec/iio-sensor-proxy` + old `80-erhai-ssc.conf` (`ExecStart=` version) | Already moved to OBSOLETE (workspace drop-in updated 15:42; private binary only in repo OBSOLETE). Keep under OBSOLETE for option A rollback. |
| `build/compat/ubuntu-vs-debian-gap.md`, `ubuntu-debian-package-diff.txt`, `first-run/` | Trixie gap study → OBSOLETE or `docs/history/`; `matrix.json` stays in `build/compat` (runtime payload) and is updated for forky (done 15:45). |
| `build/pack/debian13-skyward-erhai.{zip,manifest.json}` (old artifacts), `build/pack/system.toml` (old template) | Archive/remove old trixie package artifacts; keep 1.0.0 assets only under `release/`/GitHub release. New: `debian14-forky-skyward-erhai.*` (pack script already parameterised). |
| `build/rootfs-report.md`, `overlay-report.md`, `scripts-report.md`, root `README.md`, `BUILD_REPORT.md` (trixie editions) | Snapshot under `OBSOLETE/debian13-backports/docs/` then rewrite for forky; keep 1.0.0 evidence in `release/` for the published release. |
| `github/.../release/README.md`, `release/BUILD_REPORT.md`, `docs/DETAILED-GUIDE.md`, `docs/BUILDING.md`, `docs/STATUS.md`, `docs/COMPATIBILITY.md`, `docs/FLASHING.md`, repo `README.md` | Rewrite for 1.1.x/forky or mark trixie sections historical; at minimum fix BUILDING.md (still says Debian 13 trixie + pre-applies A830 patch), release README/GPU analysis "next step Mesa 26.3" (now in forky), Docker/pipeline paths. |
| `github/.../release/evidence/GPU-ANALYSIS-A830.md`, `INCIDENT-setuid-gpu.md`, etc. | Historical 1.0.0 evidence. Keep in `release/evidence/` for the 1.0.0 release; link as historical from new docs. |
| `build/scripts/README.md` (Mesa 26.1.6, GNOME 48, Python 3.13 sections) | Rewrite for forky; remove `erhai-mesa-a830-fix` section or point to OBSOLETE. |
| `build/scripts/tests/test-skyward-store-extract.sh` fixture `13 (trixie)` | Update to `14 (forky)` or make fixture suite-neutral; `test-bt-address-bind.sh` rootfs path/labels; `test-real-images.sh` if it assumes trixie image. |
| `.github/workflows/ci.yml` | Remove `build/scripts/erhai-mesa-a830-fix` from py_compile; add forky verifier/script checks; ensure paths still exist after OBSOLETE moves (shell syntax loop includes `build/back/scripts/skyward-*`, `erhai-gpu-diag`, `erhai-bt-diag`, `erhai-bt-address` (latter is overlay, not scripts), tests, verify, pack, tools). |
| `github/.../tools/release-assets.sh` | Still hard-codes `debian13-skyward-erhai.*` / v1.0.0; parameterise for `debian14-forky-skyward-erhai.*` or take names from manifest. |
| **Keep (not OBSOLETE)**: `build/overlay/` (erhai payload/configs — except trixie-only bits), `build/compat/matrix.json`, `build/scripts/{erhai-bt-diag,erhai-bt-address (overlay),erhai-gpu-diag,erhai-hw-diag,erhai-compat-report,skyward-*,tests/*}`, `build/verify/{verify_boot.py,test-*sh,test-debian-qemu.sh}`, `build/initramfs/`, `build/linux-sm8750`, `build/skyward-*`, kernel/firmware docs. | Forky is a userspace-rootfs change only; kernel/modules/firmware/init_boot/recovery stay. |

Workspace vs repo: the canonical tree appears to be `github/erhai-debian-skyward` (already
has OBSOLETE/), while `/home/deepseekharness/debianforerhai/build/` is the build workspace
(still trixie `rootfs-work`, plus a live `forky-build/`). Sync OBSOLETE to whichever tree
is canonical and avoid two diverging copies; commit the untracked
`OBSOLETE/debian13-backports/{overlay,erhai-iris-vaapi,verify_rootfs.py,verify_package.py,verify-rootfs_report-old.json}`.
`build/scripts/erhai-mesa-a830-fix` is still present in `build/scripts/` (see R3) and
`build/overlay/install-overlay.sh` still has the old v4l2 VA probe (see R4).

---

## 9. In-progress state & remaining gaps (revised at 15:58)

Resolved since my first draft (no action needed, verify in the final image):
* GNOME 51 extension metadata + kimpanel JS patch + `verify_gnome_extensions.py` (R1).
* `qcom-va-driver` decision: active in list, overlay `erhai-iris-vaapi` -> OBSOLETE,
  `verify_rootfs.py` checks `qcom_drv_video.so`/`msm_drv_video.so`, `60-erhai-video.conf` updated (R4).
* `erhai-torch` metadata already had 51; now all three extensions list 48–52.
* Camera 0.8-only stack and `install-overlay.sh` libcamera logic (R5).
* `build-rootfs-image.sh` no longer installs/pre-applies `erhai-mesa-a830-fix`; verifier
  asserts it is absent; compat matrix/test updated to "Mesa ≥ 26.3" (R3).
* `build/pack/build-skyward-pack.sh` and `verify_package.py` parameterised for
  `debian14-forky`; `matrix.json` GPU entry updated.
* Forky builder `SUITE`/`UPDATE_SUITE`/`SECURITY_SUITE` generation in repo `hooks/setup.sh`.

Remaining gaps/risks to close before the forky image is final (ordered by impact):
1. **GDM 51 config:** `customize.sh` still writes `WaylandEnable=true`; forky GDM 51 uses
   `XorgEnable`. Change to `XorgEnable=false` (or omit) and update comments/checks (R2).
   No verifier check exists for it yet.
2. **`gnome-shell` explicit entry:** repo `packages.list` has 178 entries (includes `totem`,
   `gnome-terminal`, `lz4`, `qcom-*`, `ffmpeg`, `dav1d`; **no `gnome-shell`**) → apt pulls
   `xfce-polkit` + 7 Xfce packages. The live 15:39 build (172-entry list) already installed
   xfce-polkit; add `gnome-shell` and rebuild/reconcile (R7).
3. **Live build is stale vs current list:** the 15:39 build predates `qcom-va-driver`,
   `qcom-va-driver-tests`, `ffmpeg`, `gstreamer1.0-dav1d`, `gnome-terminal`, `gnome-shell`;
   `verify_rootfs.py`'s qcom check will fail on it. Either install the missing packages in
   the built rootfs or rebuild from the updated list. (Also note build-rootfs.sh default
   `ROOTFS=$BUILD_DIR/forky-rootfs` vs live `build/forky-build/forky-rootfs`, and
   `verify_rootfs.py` default `--root build/forky-rootfs`; pass `--root` explicitly or
   align defaults.)
4. **Sensor delivery (R6):** current overlay/verify = option C (distro 3.9 + stock libssc2);
   `erhai-sensors-ssc-delivery` env (`SSC_SUSPEND_MODE`/`SSC_BATCH_PERIOD_US`/
   `SSC_FLUSH_PERIOD_US`) is only read by the patched libssc, so under stock libssc2 it is
   a no-op and the accelerometer uses stock wake-up/batching delivery. Either add
   `Environment=LD_LIBRARY_PATH=/usr/lib/erhai/sensors/lib` to the drop-in (option B),
   restore the private binary (A), or document/remove the no-op env (C).
5. **Overlay installer cleanup:** `build/overlay/install-overlay.sh` still contains the dead
   `v4l2_drv_video.so`/`LIBVA_DRIVER_NAME=v4l2` vainfo probe (WARN on forky) and sensor
   sections that may mention the removed private binary; check an overlay apply on the
   forky rootfs end-to-end.
6. **Desktop favorites/comments (R8):** `95_erhai-desktop.gschema.override` still lists
   `org.gnome.Terminal.desktop`, `org.gnome.Console.desktop`; in forky with current list
   `gnome-terminal` is installed (explicit), `gnome-console` is not, `ptyxis` is. Add
   `org.gnome.Ptyxis.desktop`, consider `org.gnome.Snapshot.desktop`/`org.gnome.Showtime.desktop`;
   update "Debian 13 / GNOME 48" comments in 90/95/99 overrides and
   `50-erhai-device-settings`/tuned/wireplumber comments.
7. **`erhai-hw-diag`** still has `libcamera0.7` (line 702), "Python 3.13 bind fix required"
   (line 554), and `:A830-patched` label (stock 26.3.2 has both old+new bytes; rename to
   native/ok); `build/scripts/README.md` still documents 26.1.6/GNOME 48/Python 3.13.
8. **`erhai-mesa-a830-fix`**: workspace copy removed, but the **repo still has it in
   `build/scripts/`** and `.github/workflows/ci.yml` still `py_compile`s it (OBSOLETE copy
   is untracked) — delete from repo `build/scripts`, drop from CI, sync OBSOLETE (R3).
9. **`test-bt-address-bind.sh`** points at `build/debian-rootfs` + trixie labels; add forky
   rootfs/Python 3.14 path or parameterise; `test-skyward-store-extract.sh` fixture still
   `version = "13 (trixie)"`; `build/pack/system.toml` old artifact; repo
   `tools/release-assets.sh` still `debian13-skyward-erhai.*`; `test-real-images.sh` check.
10. **Docs**: root `README.md`, `BUILD_REPORT.md`, `build/{rootfs,overlay,scripts}-report.md`,
    repo `README.md`, `docs/{BUILDING,COMPATIBILITY,DETAILED-GUIDE,FLASHING,STATUS}.md`,
    `release/README.md`, `release/BUILD_REPORT.md` still describe Debian 13/GNOME 48/Mesa
    26.1.6; repo `docs/BUILDING.md` still says trixie pipeline + A830 pre-apply. Update for
    1.1.x or mark trixie sections historical (OBSOLETE snapshot).
11. **OBSOLETE sync**: repo has untracked `OBSOLETE/debian13-backports/{overlay,
    erhai-iris-vaapi,verify_rootfs.py,verify_package.py,verify-rootfs_report-old.json}`;
    workspace has no `OBSOLETE/` and still a trixie `build/rootfs-work/verify-rootfs.sh`.
    Commit and sync; make sure forky builder dirs do not contain the old trixie verifier
    (build-rootfs.sh would run it if executable).
12. **`erhai-mesa-a830-fix`-related matrix/README/docs** in repo `release/evidence/` remain
    as historical 1.0.0 evidence; link as historical, don't present as forky instructions.
13. **`build/claim` for `qcom-va-driver-tests`**: active in list but optional; confirm it is
    wanted in the shipped rootfs (small, 1 package) or drop to keep image lean.
14. **SUID/size re-check on built forky rootfs:** rewritten verifier dropped pppd/unix_chkpwd
    SUID entries; run `verify_rootfs.py` + `verify_gnome_extensions.py` + `du` on the final
    rootfs (trixie was 4.2 GiB; budget ≤7.5 GiB). `systemd 262` units vs host systemd 257
    (`systemctl --root`) worked in the 15:39 build so far (configure phase at 15:53).
15. **`verify_rootfs.py` / `verify_gnome_extensions.py` docstring paths** are inconsistent
    (`build/gnome-ext/verify/…` vs `build/verify/…`); minor.

## 10. Open decisions for the lead

1. **GNOME 51 desktop identity**: keep `gnome-terminal` explicitly (my list) and add
   `org.gnome.Ptyxis.desktop` to favorites, or drop `gnome-terminal` and switch overlay
   favorites/verify to ptyxis? (Recommend: keep `gnome-terminal` for now; add ptyxis to
   favorites; drop gnome-terminal in a later cleanup.)
2. **`totem`**: keep in forky list (repo has it; +17 packages) or rely on `showtime`
   (gnome-core 51 default)? Recommend drop `totem` (optional) unless a user workflow needs it.
3. **VA driver** — **decided at 15:52**: `qcom-va-driver` active, overlay `erhai-iris-vaapi`
   archived. Remaining: clean up dead v4l2 probe in `install-overlay.sh`, device-test
   decode/encode/VPP against 7.4.0-rc2 kernel patches.
4. **Sensor stack** (R6): A (private binary+libssc, parity), B (distro binary +
   `LD_LIBRARY_PATH` to patched libssc, minimal change), or C (distro stock; current
   implementation — accept wake-up delivery and make ssc-delivery env a documented no-op).
   Recommend at least B for the accelerometer power behavior, or explicitly sign off on C.
5. **Rootfs path**: standardise on `build/forky-rootfs` + `build/rootfs-forky.img` (script/
   verifier defaults) or `build/forky-build/forky-rootfs` (live build); update docs and
   `verify_rootfs.py` defaults. Decide whether the 15:39 build is patched in place or
   rebuilt with the current 178+ entry list.
6. **Workspace vs repo**: confirm canonical location so OBSOLETE and forky files aren't
   duplicated inconsistently (repo already has OBSOLETE + untracked erhai-iris-vaapi; workspace
   `build/` still trixie + `build/forky-build/`). Commit untracked OBSOLETE files.
7. **`totem` / `gnome-terminal` / `qcom-va-driver-tests` in shipped rootfs**: repo list has
   `totem` (+17 pkgs) and `gnome-terminal`; my list keeps `gnome-terminal` but drops `totem`.
   Pick one and align repo list ↔ `packages-forky.list` ↔ favorite-apps.

---

## 11. Evidence index (quick lookup)

| Evidence | Where |
|---|---|
| Full 171-entry mapping + added/optional/active packages | `build/forky/package-map-forky.tsv` |
| Proposed list / sources / preferences | `packages-forky.list` (178 active), `sources-forky.list`, `apt-preferences-forky` |
| forky versions (all entries, exact strings) | `package-map-forky.tsv`; §4.3 key table |
| Apt resolution: 178 entries → 1176 pkgs rc=0 (1167 for 174 planned; 1199 repo current) | §7.2; logs in `/tmp/forky-apt/` (ephemeral) |
| Mesa A830 patterns (old/new counts), libgstva elements, GDM schemas, GNOME Shell 51 API, iio/libssc linkage, overlay libssc env strings, qcom-va-driver README | §7.3; extracted packages under `/tmp/forky-debs/` (ephemeral) |
| Live forky build state (15:39 list, 172 entries; xfce-polkit + totem; no qcom/ffmpeg/gnome-terminal; configure phase 15:53) | `build/forky-build/forky-rootfs/var/lib/dpkg/status`; `build/forky-build/rootfs-work/logs/` |
| trixie rootfs state (1218 pkgs, 36 `~bpo13`, stale Qt6/QML6/hypr) | `build/rootfs-work/packages-installed.tsv`; §7.4 |
| In-progress edits / OBSOLETE | repo commit `328a3f6` + uncommitted 15:50–15:56 edits; `OBSOLETE/debian13-backports/`; §9 |

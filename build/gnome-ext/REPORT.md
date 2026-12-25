# erhai GNOME Shell extensions — Debian forky / GNOME Shell 51 audit

Scope: overlay extensions under `build/overlay/usr/share/gnome-shell/extensions/`
plus overlay schemas/overrides, existing rootfs verification checks, and
flashlight/camera log-receiver integration. Deliverables are confined to
`build/gnome-ext/`; the overlay, scripts and git trees were not modified by
this audit.

**Forky target (queried from `deb.debian.org` forky, 2026-12-25):**

| Package | forky version |
|---|---|
| gnome-shell | **51.0-4+b1** (source 51.0-4) |
| gnome-shell-common | 51.0-4 |
| mutter / libmutter-51-0 / gir1.2-mutter-51 | 51.0-3 |
| gjs | 1.90.1-1 |
| libgtk-4-1 / gir1.2-gtk-4.0 | 4.24.1+ds-1 |
| libadwaita / gir1.2-adw-1 | 1.10.0-2 |
| glib / libglib2.0-0t64 | 2.90.2-1 |
| gnome-control-center / gnome-settings-daemon | 51.1-2 / 51.0-2 |
| xdg-desktop-portal-gnome / gnome-snapshot | 51.0-2 / 51.0-2 |
| systemd | 262.2-1 |
| gnome-shell-extension-kimpanel (optional distro package) | 0.0~git20261101.b91a977-1 |

**Evidence sources (statics, downloaded to `/tmp/gnome51`, not committed):**
GNOME Shell 51.0 and 48.7 / 50.1 sources, mutter 51.0 and 48.7 / 50.1 sources,
gjs 1.90.1 source, Debian forky `gnome-shell_51.0-4+b1_amd64.deb`,
`gnome-shell-common_51.0-4_all.deb`, `gir1.2-mutter-51_51.0-3_amd64.deb`,
forky `gnome-shell-extension-kimpanel` `.deb`/source, Debian forky `Packages`,
and the official guides:
[GNOME Shell 51](https://gjs.guide/extensions/upgrading/gnome-shell-51.html),
[50](https://gjs.guide/extensions/upgrading/gnome-shell-50.html),
[49](https://gjs.guide/extensions/upgrading/gnome-shell-49.html).
No GNOME 51 runtime/session or tablet hardware was available: runtime behaviour
is **not** executed, only source/API/syntax-verified.

---

## 1. Executive summary

| Extension | Works on GNOME 51? | Overlay metadata (now) | Needed change | Recommended metadata |
|---|---|---|---|---|
| `erhai-torch@erhai.local` | **Works as-is** (source-verified; runtime unverified) | `["48","49","50","51"]` | JS unchanged. Optional metadata `"52"`. | `["48","49","50","51","52"]` |
| `charge-indicator@tablet-linux` | **Works as-is** once metadata lists 51 (source-verified; runtime unverified) | `["48","49","50","51","52"]` (updated concurrently at 15:50; was `48–50`) | JS unchanged. Metadata must include `"51"`; `52` optional. | `["48","49","50","51","52"]` |
| `kimpanel@kde.org` (shipped, not enabled) | **Needs patch** for GNOME 51 (`StBoxLayout:vertical` / `set_vertical` removed); metadata must include 51. Also has a pre-existing GNOME-50/51 `lock_layout_group` break. | `["48","49","50","51","52"]` (updated concurrently; was `48–50`) | `panel.js` orientation fix (blocking); `menu.js` open() params; guard `LockXkbGroup`; optional instance state + `fillPreferencesWindow`; fix `self._deactive()`. | `["48","49","50","51","52"]` |

> **Concurrency note:** while this audit ran, another agent/process changed the
> overlay `metadata.json` files for `charge-indicator` and `kimpanel` to
> `["48","49","50","51","52"]` at 15:50, and added schema XML copies? (schema
> XMLs unchanged). `erhai-torch` metadata is still `["48","49","50","51"]` and
> **none of the kimpanel JS fixes are in the overlay yet** (checked 15:51).
> Patched copies and the patch in `build/gnome-ext/` are ready to copy/apply;
> the patch was regenerated against the 15:51 overlay state.

**Most important forky finding:** without `"51"` in `metadata.json`,
GNOME Shell marks an extension `OUT_OF_DATE` (state 4) and never runs
`enable()`, even when it is listed in `org.gnome.shell.enabled-extensions`.
`charge-indicator` (enabled by `99_erhai-extensions.gschema.override`) would
have been silently dropped on forky before the metadata fix. `kimpanel` is not
enabled by default, but metadata should still be correct if shipped.

**What cannot be verified without GNOME 51 runtime:** actual extension load in
a GNOME 51 session, Quick Settings row layout/focus/accessibility, Fcitx 5
DBus/UI behaviour, logind `SetBrightness` permissions, LED hardware response
and D-Bus `org.gnome.Shell.Extensions` replies. All API checks are static
against the actual GNOME Shell 51.0 / mutter 51.0 / gjs 1.90.1 sources and the
Debian forky binaries.

---

## 2. Compatibility findings per extension

### 2.1 `erhai-torch@erhai.local` — works on 51, no JS change required

Contract used by the extension and verified in GNOME Shell 51.0:

| API | GNOME 51 evidence |
|---|---|
| `QuickSlider` (`iconName`, `.slider`, `menuEnabled`, `menu`, `setHeader`, `icon-clicked`) | `js/ui/quickSettings.js`: `QuickSlider` still exposes `icon-name`, `menu-enabled`, `menu-button-accessible-name` (default `_('Open menu')`), `icon-clicked`; `super._init({iconName})` and `this.menu.setHeader()` unchanged. `slider` is `new Slider(0)`; 51 only makes the slider take keyboard focus itself (PR noted no API effect). |
| `SystemIndicator.quickSettingsItems` + `Main.panel.statusArea.quickSettings.addExternalIndicator(indicator, colSpan=1)` | `js/ui/panel.js:423` (method moved onto the panel's `QuickSettings` class, still `Main.panel.statusArea.quickSettings`); `js/ui/panel.js:436` maps status area role `quickSettings`; `SystemIndicator` (`js/ui/quickSettings.js:878`) still initializes `quickSettingsItems = []`. |
| `PopupMenu.PopupMenuSection`, `PopupMenuItem`, `PopupBaseMenuItem`, `PopupSeparatorMenuItem`; `Slider`; `St.Bin`; `Main.notifyError` | All present in 51.0 (`popupMenu.js:68/272/288/1366`, `slider.js:8`, `st-bin.h`, `main.js:654`). `St.Bin` is used by 51's own `QuickSlider`. |
| `Gio`, `GLib`, `Clutter.ActorAlign`, sysfs `/sys/class/leds` | Unchanged; `Clutter.ActorAlign.CENTER/START` present in mutter 51 (`clutter-enums.h:785`). |
| `disable()` synchronous | Required by 51 (`gjs.guide` 51: async `disable()` now throws). Torch's `disable()`/`destroy()` are synchronous. |

- The GNOME-48 workaround in the overlay (omitting `menuButtonAccessibleName`
  when calling `super._init`) remains valid on 51: the property defaults to
  `_('Open menu')` on 50/51 and 48 has its own accessible name. No need to
  restore it unless a custom label is wanted.
- `Main.panel.statusArea.quickSettings.addExternalIndicator` inserts the
  indicator into the panel's `_indicators` box; `quickSettingsItems` are
  inserted before background apps. Behaviour matches 48/50.
- Torch writes `Session.SetBrightness('leds', 'white:flash-N', level)` via
  logind. `org.freedesktop.login1` SetBrightness(subsystem, name, brightness)
  is still documented for `"backlight"`/`"leds"` in current systemd docs;
  forky ships systemd 262.2-1. Kernel `leds-qcom-flash` module and DT nodes are
  unchanged from the overlay (`white:flash-0`/`white:flash-1`).
- **Verdict:** works on 51 as-is; only optional metadata `"52"` for the
  version-agnostic policy. Runtime test on device still required (Quick
  Settings toggle/slider, LED readback, journal errors).

### 2.2 `charge-indicator@tablet-linux` — works on 51, metadata-only fix

Contract used and verified in GNOME Shell 51.0:

| API | GNOME 51 evidence |
|---|---|
| `new PanelMenu.Button(0.5, title)`; `_button.add_child(label)`; `_button.menu`; `_button.accessible_name`; `Main.panel.addToStatusArea` | `js/ui/panelMenu.js:96` still `_init(menuAlignment, nameText, dontCreateMenu)`; `ButtonBox` extends `St.Widget`, `vfunc_allocate` allocates its first child (the charge label); `js/ui/panel.js:730` `addToStatusArea(role, indicator, position, box)` unchanged (`instanceof PanelMenu.Button` check passes). |
| `PopupBaseMenuItem`, `PopupSwitchMenuItem(title, state)`, `setToggleState()`, `toggled` signal, `PopupSeparatorMenuItem` | `js/ui/popupMenu.js:472` etc.; `_onToggled()` emits `'toggled'` with boolean; `setToggleState` present. |
| `Main.screenShield?.connect('active-changed')`, `Main.screenShield.active` | `js/ui/main.js:67` still exports `screenShield`; `screenShield.js:167` emits `active-changed`, `get active()` at 523. |
| `Gio.DBus` subscriptions (`org.gnome.Mutter.DisplayConfig` `PowerSaveMode`, UPower `OnBattery`), `Gio.Subprocess`, `Gio.File`, `St.Label.clutter_text`, `St.Widget.style` | Mutter 51 still exports `org.gnome.Mutter.DisplayConfig` at `/org/gnome/Mutter/DisplayConfig` and its `PowerSaveMode` property (`MetaPowerSave` / `mutter_dbusrunner.py`); `StLabel:clutter-text` and `StWidget:style` exist; GLib 2.90 `Gio.Subprocess` unchanged. |
| `getSettings()` schema `org.gnome.shell.extensions.tablet-charge` | Schema and override unchanged; compiled by overlay apply. |

- No JS change required for 51. The **only required fix is metadata**:
  overlay originally had `["48","49","50"]`, which makes forky 51 report
  `OUT_OF_DATE` and skip the enabled charging panel. Current overlay already
  has `["48","49","50","51","52"]` (external update at 15:50); our patched copy
  matches it.
- **Verdict:** works on 51 with metadata fix; runtime test still needed
  (`charge-indicator` top-bar label/menu, `tablet-charge-display` data,
  pause-charge toggle).

### 2.3 `kimpanel@kde.org` — requires GNOME 51 patch

`kimpanel` is shipped but not enabled by default (IBus is the Debian base
input method; Fcitx 5 is not installed). Static audit against 51.0 found:

1. **Blocking: `St.BoxLayout:vertical` property and `set_vertical()` removed in
   GNOME 51.** GNOME 48/50 `src/st/st-box-layout.c` still define the deprecated
   `vertical` property and `st_box_layout_set_vertical()`; **GNOME 51
   `src/st/st-box-layout.c`/`.h` only define `orientation` and
   `st_box_layout_set_orientation()`** (matches the 51 porting guide,
   "St Widgets Orientation: The `vertical` property of St widgets has been
   removed"). In `panel.js`:
   - `new St.BoxLayout({style_class:'popup-menu-content', vertical: true})`
     becomes an unknown construct property (warning; horizontal layout).
   - `new St.BoxLayout({vertical: isLookupTableVertical()})` same.
   - `setVertical(vertical) { this.lookupTableLayout.set_vertical(vertical); }`
     throws `TypeError: ...set_vertical is not a function` when Fcitx sends
     `SetLookupTable` (`extension.js:341`) or when the `vertical` GSetting
     changes (`extension.js:101-103`); the candidate window cannot switch
     orientation and the DBus handler errors.
   - **Fix:** construct and assign `orientation: Clutter.Orientation.VERTICAL /
     HORIZONTAL` (works on 48–51; `orientation` predates 48). This is exactly
     what forky's Debian `gnome-shell-extension-kimpanel` 20261101 package does.
2. **`PopupMenu.open()`/`close()` signature changed in 51** (`gjs.guide` 51;
   `popupMenu.js:964/1121/1153`, `_getPopupAnimationFromParams({animate=true,
   fadeOnly=false})`). `kimpanel/menu.js:49` calls `this.open(true)`.
   - On 51 this does not crash: a boolean is destructured as params, so
     `animate` defaults to `true`. On 48/50 `true` was passed as the BoxPointer
     bitmask (`true & FULL` => slide only). It is an API mismatch that could
     break later; `close()` calls with no arguments remain valid.
   - **Fix:** call `this.open()` (51 defaults to animate=true; 48–50 open with
     no animation but reliably). `panel.js`'s
     `BoxPointer.open/close(BoxPointer.PopupAnimation.NONE)` is still correct:
     `BoxPointer` kept its bitmask API in 51 (`boxpointer.js:74/130`).
3. **`Meta.Backend.lock_layout_group` removed before GNOME 50.**
   `kimpanel/extension.js` `LockXkbGroup(idx)` calls
   `global.backend.lock_layout_group(idx)`. That API exists in mutter 48.7
   (`src/meta/meta-backend.h:52`), but is absent from mutter 50.1 and 51.0, and
   `lock_layout_group` is not in `Meta-51.typelib`. When Fcitx 5's GNOME helper
   calls `org.fcitx.GnomeHelper.LockXkbGroup`, 50/51 would throw
   `TypeError`. Not a 51-only change, only relevant with Fcitx 5; there is no
   public Wayland equivalent (mutter 51 has `set_keymap_async` for layout
   changes, not group locking).
   - **Fix:** feature-detect and warn instead of throwing; Fcitx 5 is not
     installed in the Debian base image and kimpanel is not enabled, so impact
     is limited to users who enable Fcitx 5 + kimpanel.
4. **Lifecycle / prefs modernisation (not required for 51, adopted from forky
   upstream):** forky's kimpanel package moves module-global `var kimpanel` to
   `this.kimpanel`, moves `getSettings()` into `enable()`, and switches
   `prefs.js` from `getPreferencesWidget()` to `fillPreferencesWindow(window)`.
   Both old patterns still work in 51 (`js/extensions/prefs.js:23-38` still has
   `getPreferencesWidget()`; loader still calls `new Extension(metadata)`), so
   this is not a 51 break. The patched copy adopts them for parity/future.
5. **`indicator.js:171` latent bug:** `_active()` calls `self._deactive()` when
   `/Fcitx/im` is missing; in ESM `self` is undefined (ReferenceError).
   Pre-existing, fixed to `this._deactive()` in patched copy.
6. **Still supported on 51 (deprecated, not removed):**
   - Clutter actor event signals (`button-release-event`, `touch-event`,
     `enter-event`, `leave-event`, `key-press-event`, `captured-event`) and
     `event.get_source()` / `get_key_symbol()`; mutter 51 still declares
     `clutter_event_get_source`, `clutter_event_get_key_symbol` and those
     signals. The 51 guide says the old signal style still works but will be
     removed in a future release. Our copy keeps the local touch-candidate
     handler; forky's kimpanel package drops it.
   - `global.stage.key_focus`, `get_children()`, `set_child_above_sibling()`,
     `set_position()`, `set_size()`, `St.Widget.navigate_focus()`,
     `St.DirectionType`, `St.Side`, `St.ThemeContext.get_for_stage()`,
     `St.Label.clutter_text`, `St.Icon.gicon`, `Pango` APIs — all still used by
     GNOME Shell 51 itself (`panelMenu.js`, `popupMenu.js`, etc.).
   - `Gio.DBusExportedObject.wrapJSObject`, `.export()`, `.unexport()`,
     `.emit_signal(name, null)` still work in gjs 1.90.1
     (`modules/core/overrides/Gio.js:631-632`; C impl allows NULL params).
   - `Meta`/`Mtk` imports: `gir1.2-mutter-51` (a hard `gnome-shell` dependency)
     ships `Meta-51`, `Clutter-51`, `Mtk-51` typelibs; `src/main.c:225` prepends
     the mutter typelib dir. `Window.protocol_to_stage_rect` (GIR `(out)` =>
     returns rect), `get_compositor_private`, `Display.focus_window`,
     `get_monitor_index_for_rect`, `Mtk.Rectangle` all still exist in mutter
     51 (same signatures/annotations as 48.7).
   - `prefs.js`: `Adw.PreferencesPage/Group/ActionRow/PreferencesWindow`,
     `Gtk.FontButton`, `Gtk.Switch` (`action-name`, `active`) exist in
     libadwaita 1.10.0-2 / GTK 4.24.1+ds-1. `resource:///org/gnome/Shell/Extensions/
     js/extensions/prefs.js` exists in `org.gnome.Shell.Extensions.src.gresource`.
   - `Main.pushModal` (returns `Clutter.Grab`), `Main.popModal`,
     `Main.layoutManager.addChrome`, `Main.layoutManager.primaryMonitor`,
     `Main.panel.height`, `Main.uiGroup` unchanged 48→51.
   - `disable()` is synchronous; clean-up matches 51 expectations.

**Forky distro package note:** forky provides
`gnome-shell-extension-kimpanel 0.0~git20261101.b91a977-1` at the same
`/usr/share/gnome-shell/extensions/kimpanel@kde.org/` path, with
`shell-version: ["51"]` and the same vertical/prefs/lifecycle fixes (but not
the `lock_layout_group` guard, `open()` cleanup, or our touch handler). It is
optional in `build/forky/packages-forky.list` (pulls Fcitx 5). Do **not**
install it alongside the overlay copy: package/overlay ownership of the same
path would conflict and metadata would regress to `["51"]` only. Prefer our
patched overlay copy if kimpanel is shipped.

---

## 3. Metadata recommendation (version-agnostic)

**Recommended for all three extensions:**

```json
"shell-version": ["48", "49", "50", "51", "52"]
```

**Why this, not broader, and not a wildcard:**

- GNOME Shell's compatibility check is (identical in 48.7, 50.1, 51.0,
  `js/ui/extensionSystem.js`):
  ```js
  const [major] = Config.PACKAGE_VERSION.split('.');
  return !extension.metadata['shell-version'].some(v => v.startsWith(major));
  ```
  The list is compared by **major-prefix** against the running shell. There is
  **no wildcard/range syntax**: `"*"`, `">=48"`, `"48+"` never match; each future
  major must be listed explicitly.
- `"48"` covers Debian 13 trixie (48.7); `"49"`/`"50"` cover the intermediate
  releases already claimed by the overlay; `"51"` covers forky (51.0-4+b1);
  `"52"` pre-lists the next GNOME cycle so the same static overlay keeps
  loading across a future Debian stable without a metadata edit. `"52"` is a
  forward-compatible claim, not yet runtime-tested (the 51→52 guide does not
  exist until GNOME 52 is released); the code uses APIs that were unchanged
  from 48→51, so the risk is low.
- Do **not** list older majors (40–47): GNOME 45 switched extensions to ESM,
  Quick Settings/`QuickSlider` arrived in 43 and changed later; such claims
  would be false compatibility. Do not list 53+ until audited; adding one
  string later is cheap, and our verifier makes a missing future major visible
  at image-build time.
- `metadata.json` validation in 51 (`js/misc/extensionUtils.js:152-170`) only
  requires `uuid`, `name`, `description`, and a non-empty string array
  `shell-version`; extra fields such as `"extension-id"`, `url`, `locale`,
  `gettext-domain`, `version` are accepted.
- Escape hatch: `org.gnome.shell disable-extension-version-validation` (note:
  the GSettings key name is **`disable-extension-version-validation`**, not
  `...-check`) can bypass the check, but must stay `false`; masks real
  incompatibilities and is not set by the overlay.
- The verification script computes the **installed major dynamically** from
  the rootfs dpkg status and asserts membership; it has no hard-coded `"48"`.

Per-extension metadata in patched copies:

| Extension | Before audit | Current overlay (15:50) | Patched copy |
|---|---|---|---|
| `erhai-torch` | `48,49,50,51` | `48,49,50,51` | `48,49,50,51,52` |
| `charge-indicator` | `48,49,50` | `48,49,50,51,52` | `48,49,50,51,52` |
| `kimpanel` | `48,49,50` | `48,49,50,51,52` | `48,49,50,51,52` |

Also updated (comments only, same enabled list) in the patched overlay:
`usr/share/glib-2.0/schemas/99_erhai-extensions.gschema.override` (removes the
stale "compatible with GNOME 48" / "metadata 48–50" claims). `95_erhai-desktop`
comments are also GNOME-48-era; its favorites still work because `gnome-terminal`
is kept explicitly in the forky package list, though GNOME 51 `gnome-core`
defaults to ptyxis/gnome-snapshot/showtime (not an extension issue).

---

## 4. Patched files and patch

Ready-to-copy overlay subset (complete patched copies of the three overlay
extensions + override + schemas; copy over `/usr/share/...` in the overlay):

```
build/gnome-ext/patched/usr/share/gnome-shell/extensions/
  erhai-torch@erhai.local/         (metadata only changed: +52; extension.js unchanged)
  charge-indicator@tablet-linux/   (metadata only: 48–52; JS unchanged)
  kimpanel@kde.org/                (metadata, panel.js, menu.js, indicator.js, extension.js, prefs.js; lib.js/stylesheet.css unchanged)
build/gnome-ext/patched/usr/share/glib-2.0/schemas/
  99_erhai-extensions.gschema.override   (comments refreshed; enabled list unchanged)
  org.gnome.shell.extensions.kimpanel.gschema.xml       (unchanged copy)
  org.gnome.shell.extensions.tablet-charge.gschema.xml  (unchanged copy)
```

Patch (unified diff relative to overlay root, `patch -p1`; dry-run verified
against the 15:51 overlay snapshot):

```
build/gnome-ext/patches/gnome51-extensions.patch
```

Changed hunks:
- `charge-indicator@tablet-linux/metadata.json` — shell-version 48–52
  (already partly/fully applied by the concurrent overlay update; formatting
  may differ, patched copy is canonical).
- `erhai-torch@erhai.local/metadata.json` — `+ "52"` (no JS change).
- `kimpanel@kde.org/metadata.json` — shell-version 48–52.
- `kimpanel@kde.org/panel.js` — `St.BoxLayout` orientation / `setVertical`.
- `kimpanel@kde.org/menu.js` — `open()` no-arg for 48–51 compatibility.
- `kimpanel@kde.org/indicator.js` — `this._deactive()`.
- `kimpanel@kde.org/extension.js` — instance state, `getSettings()` in
  `enable()`, guarded `LockXkbGroup`.
- `kimpanel@kde.org/prefs.js` — `fillPreferencesWindow(window)`.
- `99_erhai-extensions.gschema.override` — comments only.

Validation performed:
- All patched `metadata.json` parse as JSON and list `48–52`.
- All patched JS files pass `node --check` (ESM parse; `build/gnome-ext/evidence/syntax-check.log`).
- `patch -p1 --dry-run` applies cleanly to a copy of the current overlay.
- Patched overlay passes the version-agnostic verifier with a forky 51 fixture.

---

## 5. Version-agnostic verification check design

Existing checks reviewed:
- Original `build/verify/verify_rootfs.py:99` had the hard-coded
  `check('GNOME 48 extension metadata', '"48"' in ...)` (and GNOME-48 pins
  elsewhere). The current working copy (modified 15:45) already reads
  `gnome-shell` from dpkg status and checks the enabled extensions against that
  major. `build/audit/proposed/verify_rootfs.py:365-398` and
  `build/audit/proposed/verify-rootfs.sh:210-238` also derive the major from
  the installed package.
- Gap 1: those checks cover only extensions listed in `enabled-extensions`
  (torch + charge); `kimpanel@kde.org`, which is shipped in the overlay, is
  never metadata-checked.
- Gap 2: `proposed/verify-rootfs.sh:233` uses `grep -q "\"$gs_major\"" "$meta"`,
  a substring test that can false-pass if the number appears in another field
  or fail on formatting; JSON parsing is safer.
- Gap 3: `rootfs-work/verify-rootfs.sh` is the trixie (GNOME 48) verifier and
  only checks metadata file presence, not major compatibility; it is not
  suitable for forky as-is.

Delivered verifier: `build/gnome-ext/verify/verify_gnome_extensions.py`
(stdlib only; read-only; works on trixie 48 and forky 51+):

1. Reads installed `gnome-shell` version from
   `<rootfs>/var/lib/dpkg/status` (accepts `install ok installed/unpacked/...`,
   strips dpkg epoch) or `--packages` TSV. No hard-coded major anywhere.
2. Checks every overlay extension (`usr/share/gnome-shell/extensions/*`):
   JSON validity, required fields, uuid matches dir, `shell-version` non-empty
   string array, **installed major present**, non-major/wildcard entries flagged.
3. Parses `[org.gnome.shell] enabled-extensions` from
   `99_erhai-extensions.gschema.override` (comments stripped), verifies every
   enabled UUID has metadata, supports the installed major, has `extension.js`,
   no duplicates, and expected torch+charge are enabled.
4. Verifies `settings-schema` XML exists and (when rootfs has
   `gschemas.compiled`) is present in the compiled schema DB.
5. When installed major >= 51, scans extension JS for the GNOME 51 removal
   traps (`set_vertical()`, `new St.BoxLayout({... vertical: ...})`).
6. Informational: whether metadata pre-lists next major (default 52).
7. If rootfs contains installed extensions, checks their metadata too.

Usage and results (evidence under `build/gnome-ext/evidence/`):

```bash
# trixie rootfs (GNOME 48) + current overlay
python3 build/gnome-ext/verify/verify_gnome_extensions.py \
  --rootfs build/debian-rootfs --overlay build/overlay
# forky rootfs / image (once built)
python3 build/gnome-ext/verify/verify_gnome_extensions.py \
  --rootfs build/forky-build/forky-rootfs --overlay build/overlay
# patched overlay against a 51 fixture
python3 build/gnome-ext/verify/verify_gnome_extensions.py \
  --rootfs /tmp/forky-fixture --overlay build/gnome-ext/patched
```

| Run | Result |
|---|---|
| trixie rootfs (48) + overlay | **19/19 pass**, 1 warning (torch didn't pre-list 52 at that moment); trap check skipped correctly for 48 |
| forky 51 fixture + current overlay | **16/17 pass**; metadata now passes (concurrent update), **fails only GNOME 51 `StBoxLayout:vertical` trap in kimpanel `panel.js`** |
| forky 51 fixture + patched overlay | **16/16 pass**, 0 warnings |

Recommended integration into the rootfs verify scripts: call this script (or
port its JSON membership + trap checks) from `build/verify/verify_rootfs.py`
and the forky `verify-rootfs.sh`, so both enabled and shipped-not-enabled
extensions are checked dynamically. Do not restore a literal `"48"` check.

---

## 6. Flashlight relevance — extension state for the camera/flashlight log receiver

### 6.1 What controls the rear torch

- Only `erhai-torch@erhai.local` drives the rear flash on Debian; the current
  `erhai-focus-camera` app (`/usr/libexec/erhai-focus-camera`) does autofocus +
  photo capture and does **not** touch `/sys/class/leds`. Any torch state seen
  while that app runs comes from the extension (or an external tool), not from
  the camera app. If camera flashlight control is added later, it must write
  the same LED nodes and restore both; the extension polls hardware every 2 s.
- DT (`sm8750-erhai.dts` `&pm8550_flash`): two LEDs, `white:flash-0` (channels
  1+4) and `white:flash-1` (channels 2+3), `led-max-microamp=500000`,
  `flash-max-microamp=1500000`, `flash-max-timeout-us=1280000`,
  `function-enumerator=0/1` → sysfs `/sys/class/leds/white:flash-0` and
  `white:flash-1`. Kernel module `leds-qcom-flash`; both are behind one rear
  window and the extension always drives **both**.
- Torch mode = LED class `brightness` attribute (driver maps brightness to
  `max_torch_current_ma`; 0 disables; clears flash timeout). `flash_strobe`,
  `flash_brightness`, `flash_timeout` are flash-mode attributes and are not
  used by the extension. `led-class-flash` exposes `flash_strobe`,
  `flash_brightness`, `flash_timeout`, `max_flash_brightness`,
  `max_flash_timeout`, `flash_fault`; `leds-qcom-flash` additionally handles
  `flash_fault`/`strobe` internally.
- Extension write path: `Gio.DBus.system.call(org.freedesktop.login1,
  /org/freedesktop/login1/session/auto, Session.SetBrightness, ('leds', LED,
  level))`; requires the erhai session to be foreground; failures are reported
  via `Main.notifyError('Torch', ...)` and the shell journal.
- Torch values in `extension.js`: `max_brightness` read at runtime (fallback
  255); `MAX_LEVEL=0.8` → slider max 204/255; `DEFAULT_ON_FRACTION=0.33` →
  icon click from off ≈ 84; presets: Maximum 204, High 153, Medium 82, Low 31,
  Off 0. Drag settles 220 ms (`SETTLE_MS`), then at most one LED is written per
  90 ms tick (`PACE_MS`) until both read back the requested value; the state is
  polled every 2 s (`POLL_SECONDS`), so an external write is reflected in UI
  within ~2 s. `destroy()`/disable writes 0 to both LEDs.
- If `white:flash-0/1` are absent at `enable()`, `TorchIndicator` returns
  without creating a Quick Settings item; if the driver probes late, no UI
  appears until the extension is reloaded. **Check LED nodes before blaming
  extension state.**

### 6.2 How the log receiver should inspect extension state (read-only)

All session calls must run as the desktop user (`erhai`, uid 1000) with
`XDG_RUNTIME_DIR=/run/user/1000`; from a root collector use
`runuser -u erhai -- env XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus ...`.

1. **Shell version + metadata**
   - `gnome-shell --version` / `dpkg-query -W -f='${Version}' gnome-shell`.
   - Read `/usr/share/gnome-shell/extensions/erhai-torch@erhai.local/metadata.json`
     and check `shell-version` includes the installed major (same predicate as
     GNOME Shell: `major.startsWith`). A missing major means `OUT_OF_DATE`
     (state 4) — the extension will not run even though enabled.
2. **Runtime state machine (GNOME Shell 51)**
   - `gnome-extensions info erhai-torch@erhai.local` (prints `Enabled:`,
     `State:`, `Version:`, `Path:`, …; states `ACTIVE`, `INACTIVE`, `ERROR`,
     `OUT OF DATE`, `INITIALIZED`, …).
   - Machine-readable D-Bus: destination `org.gnome.Shell.Extensions`,
     object `/org/gnome/Shell/Extensions`, method
     `org.gnome.Shell.Extensions.GetExtensionInfo(uuid)` (this D-Bus service
     proxies to the shell at `org.gnome.Shell` `/org/gnome/Shell`; D-Bus
     activation starts `/usr/share/gnome-shell/org.gnome.Shell.Extensions`).
     Returned vardict contains metadata plus `enabled` (b), `state` (double:
     1 ACTIVE, 2 INACTIVE, 3 ERROR, 4 OUT_OF_DATE, 5 DOWNLOADING,
     6 INITIALIZED, 7 DEACTIVATING, 8 ACTIVATING, 99 UNINSTALLED), `error`,
     `path`, `hasPrefs`, `canChange`, `shell-version`; use
     `GetExtensionErrors(uuid)` for the full error list. `ShellVersion` property
     gives the running shell version. If the shell isn't running, `info` prints
     "Failed to connect to GNOME Shell" — record that rather than inferring
     state from metadata.
   - `gsettings get org.gnome.shell enabled-extensions`,
     `disabled-extensions`, `disable-user-extensions`,
     `disable-extension-version-validation` (all read as erhai; user dconf
     overrides the overlay's system default). `disabled-extensions` wins over
     enabled; `disable-user-extensions=true` drops the list; the overlay
     default enables torch + charge.
3. **LED evidence** (read-only; `/sys/class/leds/white:flash-{0,1}/`):
   `brightness`, `max_brightness`, `flash_fault`, `flash_strobe`,
   `flash_timeout`, `flash_brightness`, `max_flash_brightness`,
   `max_flash_timeout`, `device` symlink (e.g. `...c400000.spmi:pmic@1:
   led-controller@ee00`), plus `lsmod`/`/sys/module/leds_qcom_flash` and
   filtered `dmesg`. Healthy torch: both `brightness` equal, `flash_fault`
   empty, `flash_strobe` 0. Record the full `/sys/class/leds` listing (backlight
   LEDs and input LEDs are unrelated).
4. **Logs**
   - User shell: `journalctl --user -b -u org.gnome.Shell@wayland.service`
     as erhai (or as root `journalctl -b _UID=1000 -u
     org.gnome.Shell@wayland.service`), filter `erhai-torch|JS ERROR|Extension`.
   - logind: `journalctl -b -u systemd-logind`, filter
     `SetBrightness|leds|denied|permission`.
   - kernel: `dmesg` filtered `leds-qcom-flash|pm8550.*flash|flash`.
5. **Sampling protocol for the receiver**
   - Take a `before` snapshot, prompt/observe UI toggle, sample at ~0.6 s
     (2 LEDs × 90 ms + settle) and ~2.5 s (poll cycle), and again after
     switching off (expect both LEDs 0, `flash_fault` empty). Compare both LEDs;
     a single-LED difference indicates a write race/pacing issue, not success.
   - Expected levels: icon-on ≈ 84/255; Maximum 204; Medium 82; Off 0 (or the
     nearest readback if some other actor wrote a level; `valueForLevel` clamps).
   - Check extension state before/after: `ACTIVE` + enabled; `ERROR` → capture
     `error`/journal; `OUT_OF_DATE` → metadata/version mismatch; `INACTIVE` →
     enabled/disabled/`disable-user-extensions`/session mode.
   - Do not use `flash_strobe` to test the extension (it is a momentary flash
     path, not the torch path); do not write sysfs in the read-only collector.
     If a stimulus is needed, prefer manual Quick Settings (or implement paced
     logind writes matching both LEDs and restore after).

### 6.3 Gaps in current diagnostics

- `build/scripts/erhai-hw-diag` `probe_flashlight()` currently reads only
  `/sys/class/leds/*/{max_brightness,brightness}` and returns `ok` when any
  name matches `torch|flash|...`; it does **not** capture extension state,
  `flash_fault`/flash attrs, GSettings, or journal evidence.
  `probe_camera()` only checks nodes/packages/dmesg.
- `build/compat/matrix.json` `flashlight.suggest` already mentions
  `erhai-camera-diag --target flashlight`, but `erhai-camera-diag`,
  `erhai-flashlight-diag`, `erhai-media-diag` do not exist in
  `build/scripts/` at audit time (`build/build-rootfs-image.sh:39` installs
  them conditionally if present).
- Delivered helper: `build/gnome-ext/tools/erhai-torch-state.py` (stdlib,
  read-only) collects exactly the snapshot above: shell/package version,
  metadata, `gnome-extensions`/D-Bus state, GSettings, LED attrs, module/dmesg,
  shell/logind journal excerpts, plus `--sample-before` delta for
  brightness/state. It runs as root (switches to `erhai` for session calls) or
  as erhai in the session. The future `erhai-camera-diag` /
  `erhai-flashlight-diag` should call it (or inline the same fields) and add
  the extension-state + `flash_fault` evidence to `probe_flashlight()`.

---

## 7. Residual risks / not verified

- No GNOME 51 session or erhai hardware was available: no runtime confirmation
  of Quick Settings rendering/focus/accessibility, Fcitx 5 candidate window
  behaviour, DBus exported object behaviour, logind `SetBrightness` permission,
  or real LED output. Static API/source parity is strong (same binaries/source
  versions as forky), but manual on-device test is still required.
- `"52"` in metadata is a forward claim; GNOME 52 release/porting guide did not
  exist at audit time. If GNOME 52 changes `St`/`PopupMenu`/`QuickSlider` again,
  remove `"52"` or patch then.
- The 15:50 concurrent overlay metadata edit means the lead should re-check
  `diff -ru` before applying `gnome51-extensions.patch`; patched copies are
  canonical and the patch dry-ran cleanly against the 15:51 snapshot.
- Kimpanel remains unenabled (IBus is the base input method) and has no Fcitx 5
  in the image. Its event-signal usage is deprecated in 51 and is a future-
  release risk, not a 51 blocker. The `LockXkbGroup` helper has no Wayland
  replacement in mutter 50/51; the patched guard only prevents a DBus method
  error.
- `erhai-hw-diag`/camera-diag integration is documented and prototyped as a
  helper, not wired into `build/scripts/` (outside this deliverable's write
  scope).
- `95_erhai-desktop` favorites and other GNOME-48-era comments were not
  changed (outside extension scope); GNOME 51 app transitions (ptyxis etc.) are
  noted in `build/forky/packages-forky.list`.

---

## 8. Artifact map

| Path | Contents |
|---|---|
| `build/gnome-ext/REPORT.md` | this report |
| `build/gnome-ext/patched/usr/share/...` | ready-to-copy patched overlay subset (3 extensions + override + schemas) |
| `build/gnome-ext/patches/gnome51-extensions.patch` | unified diff vs overlay (`patch -p1`) |
| `build/gnome-ext/verify/verify_gnome_extensions.py` | version-agnostic verifier (dynamic shell major; no hard-coded 48) |
| `build/gnome-ext/tools/erhai-torch-state.py` | read-only extension + LED snapshot helper for the flashlight log receiver |
| `build/gnome-ext/evidence/` | verifier JSON/log runs (trixie 48, forky 51 current vs patched), syntax check, fake-LED helper output |

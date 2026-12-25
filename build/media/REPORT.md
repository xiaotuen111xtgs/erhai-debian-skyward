# Hardware media acceleration on erhai (Adreno 830 / SM8750P) for Debian forky (1.1.1)

Date: 2026-12-25. Scope: media hardware acceleration target for 1.1.1 —
AV1 decode, HEVC decode+encode, H.264 decode+encode, VP8 decode+encode,
VP9 decode+encode. No device was available; findings are from the pinned
kernel source, existing erhai logs, Debian forky package indexes, forky
binaries/sources, and upstream/downstream code. Verification commands are
listed so the result can be confirmed on the tablet.

## 1. Bottom line for 1.1.1

* **Iris V4L2 (kernel) exposes:** H.264, HEVC, VP9 and **AV1 decode**; H.264
  and HEVC **encode** only. There is **no VP8** format/codec in the Iris
  driver, **no VP9 encode**, and **no AV1 encode**.
* **Forky changes the userspace story:** Debian forky now ships
  **`qcom-va-driver` 1.1.0-1** (the renamed/newer `radxa-pkg/qcom-va-driver`,
  formerly `libva-v4l2`), which supports H.264/HEVC/VP9/AV1 decode and
  H.264/HEVC encode; it installs `qcom_drv_video.so` plus the
  `msm_drv_video.so` alias. `mesa-va-drivers` is transitional, `gstreamer1.0-vaapi`
  is gone in GStreamer 1.28, and `libva-v4l2` is gone (superseded).
* **Smallest sound 1.1.1 implementation:** use forky `qcom-va-driver` instead
  of the custom `erhai-iris-vaapi` 0.4.0; keep `GST_VA_ALL_DRIVERS=1` and rank
  VA decoders for GStreamer 1.28; add software fallbacks for VP8 de/en and
  VP9 encode (libvpx in GStreamer/FFmpeg) and use dav1d for AV1 fallback.
* **AV1 hardware decode is the only uncertain item.** The kernel and forky
  driver both *advertise* AV1 on erhai, but the current 7.4-rc2-erhai kernel
  lacks the **NOSHOW buffer recycling** fix required for AV1 hidden-reference
  (alt-ref/lookahead) streams; qcom's own AV1 test says this patch is required.
  Draft kernel patches that apply cleanly to the pinned kernel are in
  `build/media/patches/`. Until they are built and `qcom-va-driver-tests` AV1
  cases pass on device, AV1 must be treated as **experimental / software
  fallback (dav1d)**, not as a delivered hardware feature.
* **VP8 (decode+encode) and VP9 encode are software-only on this hardware.**
  No driver change can make them hardware-accelerated. Libvpx (`vp8dec/vp8enc/
  vp9dec/vp9enc`, FFmpeg `libvpx`/`libvpx-vp9`) is installed by forky packages.
* **Mesa/Turnip:** forky Mesa 26.3.2 already knows Adreno 830v1
  (`0xffff44050001`), so `erhai-mesa-a830-fix` is obsolete; **Turnip has no
  Vulkan Video** (no `tu_video*` code, no video extensions implemented), so
  keep Firefox Vulkan Video disabled and use VA-API. The video extension
  strings/undefined `tu_*Video*` symbols in `libvulkan_freedreno.so` are the
  shared Vulkan runtime's dispatch stubs, not Turnip support.

## 2. Codec matrix

Target vs layers. "HW" = available in hardware through the kernel/AI path;
"SW" = software codec; "advertised" is not the same as "qualified/decoded".

| Target | Kernel Iris V4L2 (erhai, 7.4-rc2) | Forky VA (`qcom-va-driver` 1.1.0) | GStreamer 1.28.10 (forky) | FFmpeg 9.1 (forky) | 1.1.1 verdict |
|---|---|---|---|---|---|
| AV1 decode | **Yes**, `AV01` OUTPUT on decoder; HFI profile AV1/level/tier; no AV1 encoder (`iris_platform_vpu3x.c:53-58`, `iris_hfi_gen2.c:902-965`, `iris_hfi_gen2_command.c:762-786`) | **Advertised automatically** when V4L2 enumerates AV01 (`decoder.cpp:63-101`, `backend.cpp:90,271-274`); Main 8/10-bit, no film grain/large-scale tiles; needs AV1 `NOSHOW` kernel patch | `vaav1dec` (when VA profile exists) or `v4l2av1dec` (V4L2 stateful); software `dav1ddec` (`gstreamer1.0-dav1d`), `av1dec` | `-hwaccel vaapi`/`av1_vaapi`; SW `libdav1d`, `libaom-av1`, `libsvtav1`, `librav1e` | **HW exposed; qualify on device after NOSHOW patch, else SW (dav1d)** |
| HEVC decode | **Yes**, Main/Main10; NV12/P010 | H.264 CB/Main/High; HEVC Main/Main10; VP9 P0/P2; AV1 Main (README/ITP) | `vah265dec`/`v4l2h265dec`; SW `avdec_h265` | VA-API `hevc_vaapi`; SW `libx265`/`libdav1d` (other) | **HW supported** |
| HEVC encode | **Yes**, Main 8-bit only; `H264,HEVC` are the only encoder CAPTURE formats (`iris_venc.c:78-80`) | **Yes**, HEVC Main 8-bit, CQP/CBR/VBR, I/P only (no B frames), up to 3840×2160 | `vah265enc` (rank NONE — explicit), `v4l2h265enc` | `hevc_vaapi`; SW `libx265` | **HW supported** |
| H.264 decode | **Yes**, CB/Main/High 8-bit | **Yes** (CB/Main/High) | `vah264dec`/`v4l2h264dec`; SW `avdec_h264` | `h264_vaapi`; SW `libx264`/native | **HW supported** |
| H.264 encode | **Yes**, CB/Main/High 8-bit | **Yes**, CQP/CBR/VBR, I/P only, up to 3840×2160 | `vah264enc` (rank NONE), `v4l2h264enc` | `h264_vaapi`; SW `libx264` | **HW supported** |
| VP8 decode | **No** — no `V4L2_PIX_FMT_VP8`, no HFI VP8 codec (`iris_hfi_gen2_defines.h:201-208`); Venus not bound on SM8750 | **No** (not in table; not advertised) | **SW** `vp8dec` (libvpx); no `v4l2vp8dec`/`vavp8dec` registered on Iris | SW `libvpx`/native | **SW only (libvpx)** |
| VP8 encode | **No** (encoder is H.264/HEVC only) | **No** | **SW** `vp8enc` (libvpx) | SW `libvpx` | **SW only (libvpx)** |
| VP9 decode | **Yes**, Profile 0/2 (8/10-bit), NV12/P010 | **Yes**, P0/P2 | `vavp9dec`/`v4l2vp9dec`; SW `vp9dec` | `vp9_vaapi`; SW `libvpx-vp9`/native | **HW supported** |
| VP9 encode | **No** (encoder formats never include VP9) | **No** | **SW** `vp9enc` (libvpx) | SW `libvpx-vp9` | **SW only (libvpx-vp9)** |
| AV1 encode (not requested) | **No** (silicon has no AV1 encoder) | No | SW `svtav1enc`/`av1enc` | SW `libsvtav1`/`libaom-av1`/`librav1e` | Not supported; SW only |

Profiles actually advertised by the old trixie driver (`erhjaidiag_1/gpu-diag.txt:2489-2508`):
H264 CB/Main/High VLD+EncSlice, HEVC Main VLD+EncSlice, HEVC Main10 VLD,
VP9 Profile0/2 VLD — no AV1/VP8. After the Mesa A830 fix the GStreamer VA
elements registered (`erhjaidiag_1/facts.json`: `vah264dec/vah265dec/vavp9dec`
= yes). No actual decode/encode was measured by that run.

## 3. Kernel / Iris evidence (pinned commit e870203)

`build/linux-sm8750` in this workspace is a sparse extraction and does not
contain `drivers/media/platform/qcom/`; the same pinned source
(`https://github.com/yzddmr6/linux-sm8750` commit
`e87020348141086978e542fcd9661fbf4359e82a`, release
`7.4.0-rc2-erhai-dev-ge87020348141-af979cf31` from
`build/mainline-src/kernel/source.json`) was sparse-cloned to
`/tmp/kernel-src/linux-sm8750` for this analysis. Paths below are relative to
that tree; URL prefix:
`https://github.com/yzddmr6/linux-sm8750/blob/e87020348141086978e542fcd9661fbf4359e82a/`.

* Kernel config: `CONFIG_VIDEO_QCOM_IRIS=m`, `CONFIG_VIDEO_QCOM_VENUS=m`
  (`build/driver-work/kernel-ubuntu.config:5038-5039`). Note:
  `build/driver-work/kernel.config` is an Android 6.6.164 OPLUS config and is
  **not** the erhai kernel config. Running log: `qcom_iris` loaded
  (`erhjaidiag_1/raw.log:349`); Venus modules are not loaded and SM8750 has no
  Venus DT node.
* Device tree: `iris: video-codec@aa00000`, compatible `qcom,sm8750-iris`
  (`arch/arm64/boot/dts/qcom/sm8750.dtsi:3364-3421`); erhai enables it with
  `firmware-name = "qcom/sm8750/erhai/vpu35_4v.mbn"` and `status = "okay"`
  (`arch/arm64/boot/dts/qcom/sm8750-erhai.dts:1757-1761`). The vendor firmware
  is shipped in the overlay (`.../firmware/qcom/sm8750/erhai/vpu35_4v.mbn`,
  sha256 `4fbe0a97…9c65`); it contains AV1 decoder symbols (`av1Dec_*`) and no
  AV1 encoder, consistent with hardware specs. It also contains legacy
  `vp8d/vp8e/vp9e` symbols, but the mainline Iris HFI/driver exposes no VP8 or
  VP9-encode codec.
* Two V4L2 nodes per device: `qcom-iris-decoder` and `qcom-iris-encoder`, both
  `V4L2_CAP_VIDEO_M2M_MPLANE | V4L2_CAP_STREAMING`; driver name `iris_driver`
  (`iris_probe.c:223-224,337-343`, `iris_vidc.c:21`). `qcom-va-driver` discovers
  `/dev/video*` by `cap.driver == "iris_driver"` + M2M caps + H264 format.
* Decoder formats: `sm8750_data.inst_iris_fmts = iris_fmts_vpu3x_dec =
  {H264, HEVC, VP9, AV1}` (`iris_platform_vpu3x.c:53-58,198-228`); CAPTURE
  NV12/P010 (plus QC08C/QC10C when UBWC) (`iris_vdec.c:75-95`).
* Encoder formats: `iris_venc_formats_cap = {H264, HEVC}` and raw
  NV12/QC08C (`iris_venc.c:78-84`); HFI codec enum has only
  `DECODE_AVC/HEVC/VP9/AV1` and `ENCODE_AVC/HEVC` — no VP8
  (`iris_hfi_gen2_defines.h:201-208`; mapping in
  `iris_hfi_gen2_command.c:762-786`).
* AV1 decoder capability is on the SM8550 cap table used by SM8750:
  `inst_fw_cap_sm8550_dec` includes `PROFILE_AV1`, `LEVEL_AV1`, `TIER_AV1`,
  `DRAP`, film grain (`iris_hfi_gen2.c:902-965, 1069-1085`), and SM8750 uses
  `iris_hfi_gen2_data` (`iris_platform_vpu3x.c:47-51,198-200`,
  `iris_hfi_gen2.c:2069-2094`).
* Kernel patches already present in e870203 (equivalent to qcom/radxa kernel
  patch set 0001–0004): decode-order/display-delay controls
  (`iris_ctrls.c:170-181,338-349`; `iris_hfi_gen2.c:902-918`;
  `iris_hfi_gen2_command.c:668-683`), 64 CAPTURE buffers
  (`iris_vidc.c:140-146`), encoder deblocking controls
  (`iris_ctrls.c:58-68,226-236`), error-buffer timestamps
  (`iris_buffer.c:932`). Also present: force-key-frame
  (`V4L2_CID_MPEG_VIDEO_FORCE_KEY_FRAME`) and timecode clearing.
* **Missing:** NOSHOW recycling (`iris_hfi_gen2_response.c:101-118` currently
  turns `HFI_GEN2_PICTURE_NOSHOW` into `V4L2_BUF_FLAG_ERROR` and completes an
  empty CAPTURE buffer; no requeue helper exists). qcom-va-driver README and
  its `patches/0005-media-iris-Recycle-decoder-buffers-for-non-display-p.patch`
  say this is **required for AV1**; commit message: with GStreamer's
  `v4l2av1dec`, hidden reference + displayed picture share a temporal unit,
  and the error return drops the pending displayed frame (60-frame lookahead
  sample yielded 48 frames before the fix).
* Two optional robustness fixes also absent: POC type hard-coded to 0
  (`iris_hfi_gen2_command.c:339-343`) and `TIER_AV1` having a setter that can
  overwrite HEVC tier (`iris_hfi_gen2.c:1072-1084`). These are the ArmadaOS
  patches (see `build/media/patches/0002-*`, `0003-*`).

## 4. Userspace: current trixie vs forky

* **Current 1.0.0/trixie:** custom `erhai-iris-vaapi`
  0.4.0+git.4125b11-2 (qualcomm-iris-vaapi/`libva-v4l2`), vendor
  `"Qualcomm Iris V4L2 stateful (libva-v4l2)"`, installs
  `v4l2_drv_video.so` and `msm_drv_video.so`; patch 0005 of that integration
  deliberately masks AV1. GStreamer 1.26.2 + `gstreamer1.0-vaapi` (legacy).
* **Forky (queried 2026-12-25, Debian testing Packages):**
  * `qcom-va-driver` **1.1.0-1** + `qcom-va-driver-tests`; `libva` **2.24.1-2**;
    `vainfo` 2.23.0-1; Mesa **26.3.2-2**; GStreamer **1.28.10**;
    FFmpeg **7:9.1-3+b1**; libvpx 1.17.0; dav1d 1.5.5; SVT-AV1 4.3.0; AOM
    3.14.1; `gstreamer1.0-dav1d` 0.15.4-2.
  * **Absent:** `gstreamer1.0-vaapi` (removed upstream in 1.28),
    `libva-v4l2` / `libva-v4l2-iris`, `erhai-iris-vaapi`.
  * Full version/file snapshot: `build/media/evidence/forky-media-packages.txt`.
* **`qcom-va-driver` 1.1.0-1** (Debian ITP #1152234, source
  `radxa-pkg/qcom-va-driver`, packaged by Xilin Wu; prior name `libva-v4l2`):
  * Installs `qcom_drv_video.so` and `msm_drv_video.so -> qcom_drv_video.so`;
    **no** `v4l2_drv_video.so` (`LIBVA_DRIVER_NAME=v4l2` no longer works;
    use `qcom` or automatic `msm` fallback). Vendor string is
    `"Iris V4L2 stateful VA-API backend"`.
  * Decode: H.264 CB/Main/High; HEVC Main/Main10; VP9 P0/P2; AV1 Main
    8/10-bit *when V4L2 exposes AV1*. Encode: H.264 CB/Main/High and HEVC
    Main 8-bit; CQP/CBR/VBR, I/P only, no B frames, 128×128..3840×2160.
    No VP8, no VP9/AV1 encode.
  * GPU copy via EGL/GLES3.2/GBM and Vulkan VPP enabled in Debian package;
    CDSP VPP disabled. Depends on `libegl1`, `libgles2`, `libgbm1`,
    `libvulkan1`; recommend `mesa-vulkan-drivers` (Turnip).
  * Decoder init programs `V4L2_CID_MPEG_VIDEO_DEC_DISPLAY_DELAY = 0` and
    `..._ENABLE = 1`; AV1 is advertised only if the decoder enumerates
    `V4L2_PIX_FMT_AV1` (erhai does). It was tested by upstream on SC8280XP
    and X1E80100, not on erhai's 7.4-rc2 vendor kernel.
  * README.Debian claims GStreamer VA needs `GST_VA_ALL_DRIVERS=1` and ranks
    VA decoders at 258; it also says there is no V4L2 AV1 decoder — that is
    stale for GStreamer 1.28.10, which has `v4l2av1dec`.
* **GStreamer 1.28.10 details (verified in source):**
  * `libgstva.so` registers `vah264dec/vah265dec/vavp9dec/vaav1dec/vavp8dec`
    and encoders `vah264enc/vah265enc/vavp8enc/vavp9enc/vaav1enc` only for
    profiles/entrypoints the VA driver advertises; encoders rank `NONE`.
    On Iris only `vah264dec/vah265dec/vavp9dec/vaav1dec` and
    `vah264enc/vah265enc` can appear — `vavp8dec` and the other encoders will
    not register.
  * VA decoders register at rank **257** (`GST_RANK_PRIMARY + 1`,
    `sys/va/plugin.c`), but `GST_VA_ALL_DRIVERS=1` is required because
    `gst-libs/gst/va/gstvadisplay.c:184-187` rejects drivers not in the
    built-in allowlist (qcom vendor → `GST_VA_IMPLEMENTATION_OTHER`).
  * V4L2 stateful decoders (`gst-plugins-good` 1.28.10) are registered per
    device format at rank **257** (`sys/v4l2/gstv4l2videodec.c:1478-1574`):
    on erhai `v4l2h264dec`, `v4l2h265dec`, `v4l2vp9dec`, `v4l2av1dec`
    (no `v4l2vp8dec`, since Iris exposes no VP8). Equal rank → `v4l2*` sorts
    before `va*`, hence the 258 rank recommendation for VA.
  * Software elements present: `dav1ddec` (`gstreamer1.0-dav1d`), `av1dec`,
    `svtav1enc` (`gst-plugins-bad`), `vp8dec/vp8enc/vp9dec/vp9enc`
    (`gst-plugins-good` libvpx), libav `avdec_*`.
* **FFmpeg 9.1:** `libavcodec63` contains VA-API names `h264_vaapi`,
  `hevc_vaapi`, `vp8_vaapi`, `vp9_vaapi`, `av1_vaapi` plus v4l2m2m
  `h264/hevc/vp8/vp9_v4l2m2m`; software `libvpx`, `libvpx-vp9`, `libdav1d`,
  `libaom-av1`, `libsvtav1`, `librav1e`, x264/x265. On Iris only the
  H.264/HEVC VA-API and VP9/AV1 decode paths work; `libvpx` is the VP8/VP9
  encode route.
* **Mesa/Turnip:** Mesa 26.3.2 `freedreno_devices.py` has
  `GPUId(0xffff44050001, "Adreno (TM) 830v1")`, so the A830 speedbin patch is
  no longer needed. Turnip 26.3.2 has no video files/sources in
  `src/freedreno/vulkan` and no Vulkan Video feature in 26.3.0 release notes;
  it cannot decode/encode via Vulkan Video. (Do not confuse shared
  `VK_KHR_video_*` strings / undefined weak `tu_*Video*` dispatch stubs in
  `libvulkan_freedreno.so` with support.) Keep
  `media.hardware-video-decoding-vulkan.enabled = false`.

## 5. AV1 hardware decode: what is known vs. what must be qualified

Evidence for and against on SM8750/erhai:

* **Silicon/firmware/kernel expose AV1 decode.** Kernel enumerates `AV01`
  and advertises AV1 Main; the vendor `vpu35_4v.mbn` contains the AV1 decoder
  (`av1Dec_*`); forky `qcom-va-driver` will therefore list `VAProfileAV1Profile0`.
* **SM8750 (Xiaomi Pad 8 Pro, 7.2.6, old libva-v4l2 backend) failed at the
  final AV1 submit** (`code002-2/sm8750-video-accel` docs/av1-decode.md):
  kernel exposed AV01 and VA advertised it, decode failed with
  `V4L2_BUF_FLAG_ERROR`/`VA_STATUS_ERROR_DECODING_ERROR`. That was an older
  user-space backend/bitstream-assembly path, not proof for the new forky
  driver.
* **Erhai with a newer kernel + modern userland reportedly decodes AV1
  bit-exact**: `denialwm/linux-perpetua` PR #54 (kernel
  `7.3.0-devices97-erhai`, merged 2026-11-24) states decode bit-exact against
  software for H.264, HEVC, VP9, **AV1** and HEVC Main10, and encoder works at
  1080p via FFmpeg. Caveat: that tree still maps `HFI_GEN2_PICTURE_NOSHOW` to
  `ERROR` and does not contain the NOSHOW recycling patch, so its AV1 test
  likely used streams without hidden references/lookahead.
* **`qcom-va-driver` 1.1.0 explicitly requires the NOSHOW recycling patch for
  AV1**, and its `tests/decoder/av1.py` includes `1080p8-lookahead` and
  `1080p10-lookahead` cases to catch exactly this. The current erhai kernel
  lacks that patch.
* **Conclusion:** treat AV1 hardware as **conditional**: apply the draft
  kernel patch series, rebuild `qcom-iris.ko`, and run
  `qcom-va-driver-tests`/`decoder/av1.py --extended` on the tablet. Only if
  lookahead/hidden-reference cases pass may 1.1.1 advertise AV1 as hardware
  supported. Otherwise keep dav1d as the default AV1 decoder and state AV1
  hardware as unqualified/experimental.
* If AV1 must stay hidden without a kernel rebuild: `qcom-va-driver` has no
  env switch to disable AV1 (it gates on V4L2 AV01 only). Options: retain the
  old `erhai-iris-vaapi` 0.4.0 (which masks AV1) rebuilt against forky libva;
  or carry a local qcom-va-driver patch that erases `VAProfileAV1Profile0`
  until qualified (equivalent to old patch 0005). For GStreamer only,
  `GST_PLUGIN_FEATURE_RANK=v4l2av1dec:0,vaav1dec:0` forces `dav1ddec`.

## 6. Minimal concrete implementation for 1.1.1

### 6.1 Packages (`build/rootfs-work/packages.list`, forky)

Add:
* `qcom-va-driver` — replaces `erhai-iris-vaapi` / custom VA build.
* `ffmpeg` — VA-API decode/encode CLI and all software codecs; also needed by
  `qcom-va-driver-tests` encoder tests.
* `gstreamer1.0-dav1d` — AV1 software fallback (`dav1ddec`).
* Optional diagnostic-only: `qcom-va-driver-tests` (Recommends `aom-tools`,
  `ffmpeg`, GStreamer plugins). Add `aom-tools` if running `--extended`.

Keep/verify already present: `vainfo`, `libva2`, `libva-drm2`, `libva-x11-2`,
`v4l-utils`, `mesa-vulkan-drivers`, `mesa-libgallium`, `gstreamer1.0-plugins-
bad/good/base/libav/tools`, `gstreamer1.0-gl`. Do **not** add
`gstreamer1.0-vaapi` (not in forky) or `erhai-iris-vaapi` (conflicts on
`msm_drv_video.so`; `libva-v4l2` is gone).

### 6.2 Overlay / video defaults

* Remove the old custom driver from the forky overlay:
  `build/overlay/usr/lib/aarch64-linux-gnu/dri/v4l2_drv_video.so`,
  `.../msm_drv_video.so`, `build/overlay/usr/share/doc/erhai-iris-vaapi/`.
  They are owned by `qcom-va-driver` once installed (alias now
  `msm_drv_video.so -> qcom_drv_video.so`).
* Update `build/overlay/usr/lib/environment.d/60-erhai-video.conf` (and its
  packaging source in `packaging/erhai-video-defaults/tree/...`):
  * keep `GST_VA_ALL_DRIVERS=1` (vendor string is outside GStreamer's VA
    allowlist: `"Iris V4L2 stateful VA-API backend"`);
  * change rank from `vah264dec:512,...` to the documented forky values
    `GST_PLUGIN_FEATURE_RANK=${GST_PLUGIN_FEATURE_RANK:-vah264dec:258,vah265dec:258,vavp9dec:258}`
    (258 beats the V4L2 stateful decoders at 257; VA encoders stay rank NONE
    and must be selected explicitly);
  * add `vaav1dec:258` only after AV1 qualification; while unqualified,
    optionally include `vaav1dec:0,v4l2av1dec:0` to force dav1d for
    playbin.
* `erhai-video-defaults` Firefox prefs (`.../erhai-video.js`): keep VA-API
  enabled/force-enabled and **Vulkan Video disabled**; no driver-name
  override is needed (msm alias works). New native Firefox sees AV1 VA profile
  if `qcom-va-driver` advertises it; remember the browser can silently fall
  back to libdav1d.
* Update `erhai-hw-diag` `probe_video_playback`/`probe_video_codec`
  (`build/scripts/erhai-hw-diag:657-697`): accept both driver vendor strings
  (`Qualcomm Iris V4L2 stateful (libva-v4l2)` old / `Iris V4L2 stateful VA-API
  backend` new); check `qcom-va-driver`/`qcom_drv_video.so`; add
  `vaav1dec`, `v4l2av1dec`, `dav1ddec`; check VP8/VP9-encode software fallback
  (`vp8dec/vp8enc/vp9enc`); do not fail video-codec if AV1 is absent; report
  AV1 as "exposed but unqualified" unless a decode test passed. Update the
  compat matrix text/expectations accordingly.
* Update forky verification (`build/verify/verify_rootfs.py` /
  `build/rootfs-work/verify-rootfs.sh` if used): old checks look for
  `v4l2_drv_video.so` and `msm -> v4l2` (`verify-rootfs.sh:350,377`); replace
  with `qcom_drv_video.so` + `msm -> qcom` and `qcom-va-driver` package.
  Remove `erhai-iris-vaapi` expectations; `erhai-mesa-a830-fix` is already
  obsolete on forky (Mesa 26.3.2).
* Docs/release notes (`README.md`, `CHANGELOG.md`, `docs/STATUS.md`,
  `docs/COMPATIBILITY.md`, `release-notes/v1.1.0.md`, evidence reports):
  publish the honest matrix: H.264/HEVC de+en HW, VP9 decode HW, AV1 decode
  HW-conditional, VP8 de/en SW, VP9 encode SW, no AV1 encode, no Vulkan Video.
* **Draft artifacts:** `build/media/erhai-media-diag` (read-only matrix probe)
  and `build/media/patches/` (kernel patches).

### 6.3 Kernel patches (only if AV1 hardware is to be delivered)

Apply to the pinned kernel source (`yzddmr6/linux-sm8750` @ `e870203`),
rebuild `qcom-iris.ko`/kernel, ship it, and re-run qualification:

1. `build/media/patches/0001-media-iris-recycle-noshow-buffers-for-av1.patch`
   — backport of qcom-va-driver's NOSHOW recycling (radxa commit `841f40b`)
   to the 7.4-rc2-erhai Iris: adds `output_stopping`, requeues successful
   NOSHOW CAPTURE buffers, stops mapping NOSHOW to `V4L2_BUF_FLAG_ERROR`,
   preserves genuine errors/last buffers. **Required for AV1 hidden refs.**
2. `build/media/patches/0002-media-iris-send-stream-poc-type.patch` — pass
   firmware-reported POC type instead of 0 (ArmadaOS 1030); avoids repeated
   source-change events on some H.264 streams.
3. `build/media/patches/0003-media-iris-stop-av1-tier-overwriting-hevc-tier.patch`
   — drop the `TIER_AV1` setter that can overwrite HEVC tier (ArmadaOS 1031).

All three pass `git apply --check` against e870203 (tested in sparse clone);
they have not been compile-tested here (no full kernel build tree/toolchain in
this session). Because the module is loaded for the existing release string
`7.4.0-rc2-erhai-dev-ge87020348141-af979cf31`, a module-only rebuild must
match vermagic/config; otherwise rebuild the kernel image and update the
overlay modules/firmware/provenance. No DTS change is needed on this kernel
tree: erhai already enables `&iris` with the vendor-signed `vpu35_4v.mbn`
(the 7.4-rc2 driver uses the single-device `iommus`/IOVA design, unlike newer
mainline trees that use context-bank subnodes).

If a kernel rebuild is out of scope for 1.1.1, do **not** claim AV1 hardware
support; leave AV1 on dav1d and document the NOSHOW dependency/next step.

## 7. Device qualification / exact commands

Run on the tablet as a user in `video`/`render` (or root for the first two):

```sh
# 0. Quick matrix
build/media/erhai-media-diag            # add --json for machine output
# 1. Kernel / nodes / formats / controls
dmesg | grep -iE 'qcom.?iris|video-codec|firmware'
v4l2-ctl --list-devices
DEC=$(for v in /dev/video*; do v4l2-ctl -d "$v" --info 2>/dev/null | grep -q 'Iris Decoder' && echo "$v"; done)
ENC=$(for v in /dev/video*; do v4l2-ctl -d "$v" --info 2>/dev/null | grep -q 'Iris Encoder' && echo "$v"; done)
v4l2-ctl -d "$DEC" --list-formats-out      # expect H264 HEVC VP90 AV01
v4l2-ctl -d "$DEC" --list-formats          # expect NV12 (and P010)
v4l2-ctl -d "$ENC" --list-formats          # expect H264 HEVC
v4l2-ctl -d "$DEC" --list-ctrls | grep -E 'display_delay|loop_filter|force_key_frame'
# 2. VA-API
LIBVA_MESSAGING_LEVEL=2 vainfo --display drm --device /dev/dri/renderD128
#    expect: Driver version: Iris V4L2 stateful VA-API backend
#    H264 CB/Main/High VLD+EncSlice; HEVC Main VLD+EncSlice, Main10 VLD;
#    VP9 Profile0/2 VLD; AV1Profile0 VLD only if exposed; never VP8
# 3. GStreamer elements and ranks
gst-inspect-1.0 vah264dec vah265dec vavp9dec vaav1dec v4l2av1dec dav1ddec \
                vah264enc vah265enc vp8dec vp8enc vp9dec vp9enc 2>&1 | \
  grep -E 'Factory Details|No such element|Rank'
# 4. Hardware decode/encode smoke tests
GST_VA_ALL_DRIVERS=1 gst-launch-1.0 filesrc location=clip.h264 ! h264parse ! vah264dec ! videoconvert ! fakesink
GST_VA_ALL_DRIVERS=1 gst-launch-1.0 filesrc location=clip.h265 ! h265parse ! vah265dec ! videoconvert ! fakesink
GST_VA_ALL_DRIVERS=1 gst-launch-1.0 filesrc location=clip.vp9  ! vp9parse  ! vavp9dec  ! videoconvert ! fakesink
ffmpeg -hide_banner -hwaccel vaapi -hwaccel_device /dev/dri/renderD128 -i clip.h265 -f null -
ffmpeg -hide_banner -vaapi_device /dev/dri/renderD128 -i in.y4m -an \
  -vf format=nv12,hwupload -c:v hevc_vaapi -profile:v main -bf 0 -g 60 \
  -rc_mode CBR -b:v 6M -async_depth 4 out.mp4   # H.264: -c:v h264_vaapi -profile:v high
# 5. Software routes that are expected on this SoC (must not be called HW)
gst-launch-1.0 filesrc location=clip.ivf ! ivfparse ! vp8dec ! videoconvert ! fakesink
gst-launch-1.0 videotestsrc num-buffers=60 ! video/x-raw,format=I420,width=1280,height=720 ! vp8enc ! filesink location=/tmp/vp8.ivf
gst-launch-1.0 videotestsrc num-buffers=60 ! video/x-raw,format=I420,width=1280,height=720 ! vp9enc ! filesink location=/tmp/vp9.ivf
ffmpeg -hide_banner -i clip.y4m -c:v libvpx -b:v 2M /tmp/vp8.ivf
ffmpeg -hide_banner -i clip.y4m -c:v libvpx-vp9 -b:v 2M /tmp/vp9.webm
ffmpeg -hide_banner -i clip.av1 -f null -                 # software AV1 (libdav1d)
ffmpeg -hide_banner -i clip.y4m -c:v libsvtav1 /tmp/av1.mkv
# 6. AV1 hardware qualification (needs the NOSHOW patches + qcom-va-driver-tests/aom-tools)
LIBVA_DRIVER_NAME=qcom GST_VA_ALL_DRIVERS=1 \
  /usr/libexec/qcom-va-driver/tests/decoder/av1.py /tmp/av1 \
  --driver-dir /usr/lib/aarch64-linux-gnu/dri --gstreamer --extended
qcom-va-driver-tests   # full installed suite; AV1 test warns if the kernel lacks NOSHOW
```

Expected high-level result: H.264/HEVC de+en and VP9 decode pass; VP8 and VP9
encode only through libvpx; AV1 resolve only after kernel patch + AV1 test
(including `1080p8-lookahead` / `1080p10-lookahead`) passes. Check actual
hardware usage with `IRIS_VAAPI_DEBUG=1` / `GST_DEBUG=va:6,v4l2:6` and
compare decoded frames (`framemd5`) to software.

## 8. Not verified here / risks

* No erhai device in this session; existing logs only prove driver load and
  profile enumeration, not actual decode/encode. Earlier first-run report also
  says manual playback remains.
* `qcom-va-driver` 1.1.0-1 has not been run on erhai's 7.4-rc2 vendor kernel;
  its V4L2 discovery (`iris_driver`), display-delay controls, GPU copy
  (EGL/GLES/GBM) and Vulkan VPP (Turnip) need a device smoke test. It was
  qualified on SC8280XP/X1E80100 upstream.
* AV1 decode on erhai is the main open question; the NOSHOW patch is drafted
  and apply-checked but not built/qualified. Do not advertise AV1 hardware
  until device tests pass. If it fails, the release must fall back to dav1d
  and say AV1 hardware is not supported on this firmware/kernel combination.
* VP8 and VP9/AV1 encode cannot be hardware on SM8750 Iris; any table or
  release note claiming them would be wrong.
* The existing trixie `erhai-iris-vaapi` package/driver and old `v4l2_drv_video.so`
  names are incompatible with forky's `qcom-va-driver` layout; clean the forky
  overlay and verification scripts before building.

## 9. References / artifacts

* Kernel (pinned): `https://github.com/yzddmr6/linux-sm8750` @
  `e87020348141086978e542fcd9661fbf4359e82a` — `iris_platform_vpu3x.c`,
  `iris_platform_sm8550.h`, `iris_vdec.c`, `iris_venc.c`,
  `iris_hfi_gen2*.c/h`, `iris_ctrls.c`, `iris_vidc.c`, `iris_buffer.c`,
  `arch/arm64/boot/dts/qcom/sm8750{,-erhai}.dts{,i}`.
* Workspace evidence: `erhjaidiag_1/gpu-diag.txt:2489-2508` (old `vainfo`),
  `erhjaidiag_1/facts.json` (`video-playback`), `erhjaidiag_1/raw.log:349`
  (`qcom_iris` loaded), `release/evidence/FIRST-RUN-ANALYSIS.md`,
  `release/evidence/GPU-ANALYSIS-A830.md`,
  `build/driver-work/kernel-ubuntu.config:5038-5039`,
  `build/mainline-src/kernel/source.json`,
  `build/mainline-src/packaging/iris-vaapi/README.md`,
  `build/driver-work/iris-src/.../packaging/kernel/*`.
* Forky: `https://deb.debian.org/debian/dists/forky/main/binary-arm64/Packages.xz`
  (2026-12-25); `https://sources.debian.org/src/qcom-va-driver/1.1.0-1/`
  (`README.md`, `debian/README.Debian`, `patches/0001..0005`, `tests/`);
  `https://bugs.debian.org/1152234` (ITP); `https://github.com/radxa-pkg/qcom-va-driver`.
* GStreamer 1.28.10: `gst-plugins-bad` `sys/va/plugin.c`,
  `gst-libs/gst/va/gstvadisplay.c:184-187`; `gst-plugins-good`
  `sys/v4l2/gstv4l2videodec.c:1478-1574`, `gstv4l2plugin.c`/`gstv4l2.c`.
* Mesa 26.3.2: `src/freedreno/common/freedreno_devices.py`,
  `src/freedreno/vulkan/{meson.build,tu_device.cc}`, 26.3.0 release notes.
* External SM8750/erhai AV1 evidence:
  `https://github.com/code002-2/sm8750-video-accel` (docs/av1-decode.md,
  SM8750 piano), `https://github.com/denialwm/linux-perpetua/pull/54`
  (erhai AV1 bit-exact claim, newer kernel), ArmadaOS PR #187 (vpu35_4v
  firmware/POC/tier patches).
* Drafts in this directory:
  * `erhai-media-diag` — read-only codec/VA/GStreamer/FFmpeg matrix probe.
  * `patches/0001-media-iris-recycle-noshow-buffers-for-av1.patch`
  * `patches/0002-media-iris-send-stream-poc-type.patch`
  * `patches/0003-media-iris-stop-av1-tier-overwriting-hevc-tier.patch`
  * `evidence/forky-media-packages.txt`

## 10. 1.1.2 field results (2026-12-25, after 1.1.1 install)

Device log `skyward and hw accle log.txt` (user `lai92`, erhai 7.4-rc2-erhai):

* `erhai-media-diag --av1-qualify`: **26/26 AV1 cases passed** (FFmpeg and
  GStreamer; 720p/1080p/4K 8/10-bit; lookahead/hidden-reference; tiles;
  lossless; still; superres; motion). The probe's own matrix lines were wrong
  in 1.1.1: `V4L2: decoder=none` because the card is `qcom-iris-decoder`
  (lowercase; the probe matched `*Decoder*`), `VA profiles: none` because
  `vainfo` was run without `LIBVA_DRIVER_NAME=qcom`, and `vaav1dec` was absent
  because `GST_VA_ALL_DRIVERS=1` was not in that shell (environment.d not
  applied to it). The qualification path set both env vars and passed.
* `qcom-va-driver-tests` (LIBVA_DRIVER_NAME=qcom): **24 passed, 1 failed**.
  Passed: decoder/main10, decoder/av1, all encoder (api/async/FFmpeg/GPU
  export/coherent), VPP (overlay/tonemap/scaling). Failed:
  `decoder/error-recovery` — a deliberately truncated HEVC stream hits
  `sync timeout token=46 pending=1 capture=32 queued=21 retained=11` and
  `surface sync timeout (VA status 0x26)`; test warns "kernel patch may be
  missing". Normal playback is unaffected (AV1/HEVC/VP9/H264 tests pass).
  The pinned kernel e870203 already carries qcom's decode-order, 64-buffer
  capture pool, encoder-deblock and error-timestamp changes; 1.1.1 adds
  NOSHOW recycling + POC + AV1-tier. No further patch is required for normal
  decode/encode; error-recovery on truncated streams remains a known limit.
* Browser playback: user reports hardware acceleration works. mpv: user
  reports no hardware acceleration. qcom-va-driver's README lists mpv among
  tested players; mpv disables hwdec by default. 1.1.2 fixes the probe, sets
  LIBVA_DRIVER_NAME=qcom in /etc/environment + profile.d + environment.d, and
  ships /etc/mpv/mpv.conf (`hwdec=auto-safe`).
* `sudo skyward-to-android --dry-run`: state is patchable
  (`system 'debian'; occupied=_b, written=yes, switching=no`), misc BCB empty,
  images from saved store entry 0. See `build/skyward-detect/REPORT.md` and
  `docs/SKYWARD-IMAGES.md` for the 1.1.2 state-clear fix.

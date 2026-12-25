# Media hardware acceleration (Adreno 830 / Iris) — 1.1.1

Target: AV1 decode; HEVC decode+encode; H.264 decode+encode; VP8 decode+encode;
VP9 decode+encode. Hardware/firmware facts are from the pinned erhai kernel
(`e87020348141086978e542fcd9661fbf4359e82a`, release
`7.4.0-rc2-erhai-dev-ge87020348141-af979cf31`), its Iris source and forky
packages. No device was attached for the 1.1.1 build; hardware qualification
commands are below.

## Codec matrix

| Target | Iris HW / kernel | 1.1.1 path | Verdict |
|---|---|---|---|
| **AV1 decode** | ✅ `V4L2_PIX_FMT_AV1`/AV01 (HFI AV1 profile/level/tier); firmware `vpu35_4v.mbn` has AV1 decoder; no AV1 encoder | `qcom-va-driver` 1.1.0 + **patched `qcom-iris.ko`** (NOSHOW buffer recycle + POC type + AV1 tier patches); GStreamer `vaav1dec`; FFmpeg `av1_vaapi`; **dav1d** software fallback | 🟡 **HW enabled, experimental** — qualify on device with `qcom-va-driver-tests` / `erhai-media-diag --av1-qualify`; hidden-reference/lookahead streams were broken without patch 0001 |
| **HEVC decode** | ✅ Main/Main10, NV12/P010 | `qcom-va-driver`; GStreamer `vah265dec`; FFmpeg `hevc_vaapi`; software `avdec_h265` | ✅ HW supported |
| **HEVC encode** | ✅ Main 8-bit only, I/P (no B), CQP/CBR/VBR, up to 4K | `qcom-va-driver`; GStreamer `vah265enc` (rank 258); FFmpeg `hevc_vaapi`; software `x265` | ✅ HW supported |
| **H.264 decode** | ✅ ConstrainedBaseline/Main/High 8-bit | `qcom-va-driver`; GStreamer `vah264dec`; FFmpeg `h264_vaapi`; software | ✅ HW supported |
| **H.264 encode** | ✅ CB/Main/High, I/P, CQP/CBR/VBR, up to 4K | `qcom-va-driver`; GStreamer `vah264enc` (rank 258); FFmpeg `h264_vaapi`; software `x264` | ✅ HW supported |
| **VP9 decode** | ✅ Profile 0/2 (8/10-bit), NV12/P010 | `qcom-va-driver`; GStreamer `vavp9dec`; FFmpeg `vp9_vaapi`; software `vp9dec` | ✅ HW supported |
| **VP9 encode** | ❌ no VP9 encode format in Iris (encoder is H.264/HEVC only) | software libvpx (`vp9enc`/`libvpx-vp9`) | ❌ **SW only** |
| **VP8 decode** | ❌ no VP8 format/HFI codec in mainline Iris (Venus is not bound on SM8750) | software libvpx (`vp8dec`/`libvpx`); GStreamer `gstreamer1.0-plugins-good` `libgstvpx` | ❌ **SW only** |
| **VP8 encode** | ❌ no VP8 encoder | software libvpx (`vp8enc`/`libvpx`) | ❌ **SW only** |
| AV1 encode (not requested) | ❌ silicon has no AV1 encoder | software SVT-AV1/rav1e/libaom | ❌ not supported |

VP8 and VP9-encode cannot be made hardware-accelerated by a driver change: the
Iris kernel driver exposes no VP8/VP9-encode format and the encoder HFI supports
H.264/HEVC only. The firmware's legacy `vp8d/vp8e/vp9e` symbols are not exposed
by mainline Iris. Software fallbacks are installed and ranked below VA-API.

## What 1.1.1 changes

- **Use forky `qcom-va-driver` 1.1.0** (`qcom_drv_video.so` + `msm_drv_video.so`
  alias; H.264/HEVC/VP9/AV1 decode, H.264/HEVC encode, GPU copy + Vulkan VPP).
  The custom `erhai-iris-vaapi` 0.4.0 driver is **OBSOLETE**; it conflicts on the
  `msm_drv_video.so` alias. `qcom-va-driver-tests`, `ffmpeg`, `gstreamer1.0-dav1d`,
  `lz4` are installed.
- **AV1 kernel module**: patches in `build/media/patches/`:
  1. `0001-media-iris-recycle-noshow-buffers-for-av1.patch` — recycle NOSHOW
     buffers (AV1 hidden-reference/lookahead).
  2. `0002-media-iris-send-stream-poc-type.patch` — POC type from FW caps.
  3. `0003-media-iris-stop-av1-tier-overwriting-hevc-tier.patch` — stop AV1
     tier overwriting HEVC tier.
  Built `qcom-iris.ko`: 262 KB stripped, vermagic
  `7.4.0-rc2-erhai-dev-ge87020348141-af979cf31 SMP preempt mod_unload aarch64`,
  same 149 undefined symbols as stock, `CONFIG_MODVERSIONS=n`,
  `CONFIG_MODULE_SIG=n`, sha256 `88f1ec55…cc73c3`. Stock backup:
  `1fe8bec8…e42d8e` (sha256).
- **`erhai-media-av1 enable|disable|status`** switches between patched and stock
  module (`/usr/share/erhai-media/qcom-iris-av1.ko` / `qcom-iris-stock.ko`);
  reboot required. If the patched module fails to load, the stock one can be
  restored from a root shell with `erhai-media-av1 disable && reboot`.
- **GStreamer/environment defaults** (`/usr/lib/environment.d/60-erhai-video.conf`):
  `GST_VA_ALL_DRIVERS=1` (qcom driver vendor string), ranks
  `vah264dec:512,vah265dec:512,vavp9dec:512,vaav1dec:512,vah264enc:258,vah265enc:258`.
  Firefox VA prefs keep Vulkan Video disabled (Turnip has no Vulkan Video).
- **`erhai-media-diag`** (read-only): prints the codec matrix, VA profiles,
  GStreamer elements, V4L2/Iris state, kernel module/backup, dmesg; `--json`;
  `--hardware-tests` runs `qcom-va-driver-tests`; `--av1-qualify` runs AV1 cases.

## Verify on the tablet

```sh
# matrix + actual VA/V4L2/plugin state (video/render group; root optional)
erhai-media-diag
erhai-media-diag --json > /tmp/erhai-media.json

# kernel module and fallbacks
sudo erhai-media-av1 status
dmesg | grep -iE 'qcom.iris|iris|vpu|firmware' | tail -40

# VA-API (qcom driver) and GStreamer elements
vainfo --display drm --device /dev/dri/renderD128
gst-inspect-1.0 vaav1dec vah264dec vah265dec vavp9dec vah264enc vah265enc vp8dec vp8enc vp9dec vp9enc dav1ddec
gst-inspect-1.0 | grep -E 'va(av1|h264|h265|vp9)|v4l2(av1|h264|h265|vp9)|vp8|vp9|dav1d'

# hardware qualification (may take minutes; no writes outside temp/log)
sudo erhai-media-diag --hardware-tests
sudo erhai-media-diag --av1-qualify

# sample pipelines
gst-launch-1.0 filesrc location=sample.av1 ! av1parse ! vaav1dec ! videoconvert ! fakesink
gst-launch-1.0 filesrc location=sample.hevc ! h265parse ! vah265dec ! videoconvert ! fakesink
gst-launch-1.0 filesrc location=sample.h264 ! h264parse ! vah264dec ! videoconvert ! fakesink
gst-launch-1.0 filesrc location=sample.vp9 ! vp9parse ! vavp9dec ! videoconvert ! fakesink
gst-launch-1.0 videotestsrc num-buffers=120 ! video/x-raw,width=1920,height=1080,format=NV12 ! vah265enc ! h265parse ! fakesink
gst-launch-1.0 videotestsrc num-buffers=120 ! video/x-raw,width=1920,height=1080,format=NV12 ! vah264enc ! h264parse ! fakesink
# software fallbacks (expected for VP8 / VP9 encode)
gst-launch-1.0 filesrc location=sample.vp8 ! vp8dec ! videoconvert ! fakesink
gst-launch-1.0 videotestsrc num-buffers=60 ! vp9enc ! fakesink
```

Auto-selection in players should pick VA-API when the element is present; use
`GST_PLUGIN_FEATURE_RANK` to override. Software fallback remains available if
VA-API fails. If AV1 hardware fails on the tablet, run `erhai-media-diag
--av1-qualify`, save `dmesg`, and use `erhai-media-av1 disable` to return to the
stock module (H.264/HEVC/VP9 hardware unaffected).

## Evidence

`build/media/REPORT.md` (full analysis), `build/media/patches/`,
`build/media/kernel/` (build logs/module), `build/media/erhai-media-diag`,
`release/evidence/forky-*`. Hardware acceptance is pending on the tablet; the
patched module is not device-tested. The forky qcom-va-driver itself was not
tested on erhai hardware in this build either.

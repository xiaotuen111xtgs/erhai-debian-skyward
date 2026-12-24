# GPU analysis: kernel works; Mesa 26.1.6 lacks the A830 speedbin wildcard

Log analysed: `gpudebugging.txt` (301 KiB, 2026-04-13, Debian 13.8, kernel
`7.4.0-rc2-erhai-dev-ge87020348141-af979cf31`).

## Conclusion

**The kernel GPU driver is loaded and working.** The problem is Mesa 26.1.6's
freedreno device-ID table, not the kernel, DTB, firmware or `gpucc` modules.

Evidence from the log:

| Item | Result |
|---|---|
| `/dev/dri` | `card0` + `renderD128` present |
| DRM driver | `msm_dpu`, `AE01000.display-controller`, `msm 1.13.0` |
| GPU / GMU | `3d00000.gpu` bound to `adreno`; `3d6c000.gmu` bound to `adreno_gmu` |
| Firmware | `qcom/gen80000_sqe.fw`, `gen80000_gmu.bin`, `gen80000_aqe.fw` loaded; GMU v5.1.25 |
| clock modules | `gpucc_eliza` + `dispcc_eliza` loaded; no blacklist |
| kernel errors | no GPU/msm/adreno probe or firmware failures |
| deferred devices | only `109ab000.tn` (not GPU) |
| GL / EGL | `glxinfo -B`: renderer `llvmpipe (LLVM 19.1.7)`; `eglinfo`: `kms_swrast` |
| Vulkan | Turnip: `device (chip_id = E844050001, gpu_id = 0) is unsupported (VK_ERROR_INCOMPATIBLE_DRIVER)` |
| GNOME | `libEGL warning: egl: failed to create dri2 screen`, `DRI3 error` |

The kernel reports the A830 chip ID as **`0xE844050001`**: low 32 bits
`0x44050001` and speedbin `0xE8` in the high 32 bits (`MSM_PARAM_CHIP_ID` ORs
`speedbin << 32`). Mesa 26.1.6's `freedreno_devices.py` only has:

```
GPUId(chip_id=0xffff44050000, name="Adreno (TM) 830")   # no-speedbin wildcard
GPUId(chip_id=0x44050001,      name="Adreno (TM) 830")   # KGSL
```

`0xffff44050000` matches only low 32 bits `...0000`, and `0x44050001` is an
exact match that requires high bits zero; neither matches `0xE844050001`.
Mesa `main` added the missing wildcard entry `0xffff44050001` (release notes
26.3.0: "freedreno: Add chip-id support for A830v1"). Hence Mesa 26.1.6 falls
back to llvmpipe/kms_swrast for GL/EGL and rejects the GPU for Vulkan.

## Immediate fix: 8-byte chip-ID table patch

`erhai-mesa-a830-fix` (in `erhai-dualboot-scripts/`, and `/usr/sbin` in the
new rootfs) replaces the single `0xffff44050000` entry with
`0xffff44050001` in both Debian Mesa 26.1.6 binaries. The rebuilt rootfs
**pre-applies** the patch (originals kept under `/var/lib/erhai/mesa-a830-backup/`);
the user confirmed on-device that GL acceleration works after applying it:

| file | original SHA-256 | patched SHA-256 | offset |
|---|---|---|---|
| `libvulkan_freedreno.so` | `ee284e442a9301dffedc406a51c7224c36fd45287039b170dfb620fc890b7f01` | `d63e41f0789d251b46738b18efee55425cb5e0487ee526e676c842d7cc5bfc60` | 14,653,568 |
| `libgallium-26.1.6-1~bpo13+1.so` | `51eadf81d876653e991a04369024192668cd73bc3ec018f8251d80d80e9f0c0b` | `0014c762a0ef984971ac9b645f4877ffa782ea5d5c18efb0d871ed739655a225` | 49,071,816 |

On an older rootfs, copy the script in and run as root; on the new rootfs
`--check` reports already patched:

```sh
sudo erhai-mesa-a830-fix --check     # shows NEEDS PATCH
sudo erhai-mesa-a830-fix             # patches, backs up originals
sudo reboot
# after reboot:
glxinfo -B                           # expect "Adreno (TM) 830", not llvmpipe
eglinfo | grep -i 'driver name'      # expect msm/freedreno
vulkaninfo --summary                 # expect Adreno 830 GPU0
journalctl -b | grep -i 'libEGL warning'
```

The script only proceeds when each file has exactly one `0xffff44050000`
entry; it copies originals to `/var/lib/erhai/mesa-a830-backup/` and
verifies the patched files. Revert any time:

```sh
sudo erhai-mesa-a830-fix --revert
sudo reboot
```

If `glxinfo -B` still says llvmpipe, send the new output; the next step is a
full Mesa 26.3.x stack (Debian sid/forky Mesa 26.3.3 requires newer libc/drm/
LLVM; would need a compatibility bundle or a Mesa build for trixie). The
8-byte patch is the smallest change that addresses the actual reported error.

## What is *not* the problem

* `msm` is built-in (`CONFIG_DRM_MSM=y`); `lsmod | grep msm` empty is normal.
  The split drivers `adreno`, `adreno_gmu`, `msm_dpu` are bound.
* `gpucc-eliza`/`dispcc-eliza` are loaded (the preload works).
* Firmware is present and loads (`gen80000_sqe/gmu/aqe`, zap from DTB).
* VA-API `vainfo` works with the Iris V4L2 driver (H.264/HEVC/VP9 VLD); the
  missing `vah264dec` GStreamer plugin is separate from GL acceleration.
* Do not change the kernel, DTB or vendor_boot for this issue.

# v1.1.4 release assets — Debian forky

[Release v1.1.4](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.1.4)

Verify with `SHA256SUMS.assets`. The 8 GB rootfs image is inside the zip; the 1.1.3→1.1.4 update pack is for existing 1.1.3 installs.

| Asset | Bytes | SHA-256 |
|---|---:|---|
| `debian14-forky-skyward-erhai-1.1.4.zip.part-00` | 1,887,436,800 | `3594b215c106e1e854226711849bf8980b66c1a355e874d0f68507f744622768` |
| `debian14-forky-skyward-erhai-1.1.4.zip.part-01` | 501,181,128 | `b00e90f345bbd99977899e1c817e9501ae0b9a06c00d24367486fd9e5c3021bf` |
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` |
| `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| `android-backup.tar.zst` | 27,817,494 | `e83bd53122c580039abffc81748a94e46815c72c5bdc420f06e47a351282bb39` |
| `erhai-dualboot-scripts-1.1.4.tar.gz` | 181,628 | `7eac72c00e57ac106c4c33457f3620510705d8593219d7bd83f2ef0d09c171f5` |
| `erhai-update-pack-1.1.3-to-1.1.4.tar.gz` | 3,373,462 | `20632fe81c15bf0ed7ca4edb9b43bbdd1d3c4e4d24647ee607fca3b154e77faa` |
| `erhai-media-av1-1.1.4.tar.gz` | 209,014 | `134f793d7f3314e9832d224cf0b6b635363354d692764bf5132fdf55a83e7918` |
| `erhai-tools.tar.gz` | 897,668 | `4b2560eeec857194f922c3c10883a5d8d39d94afe3fc568de086868eb4242f62` |
| `debian14-forky-skyward-erhai-1.1.4.manifest.json` | 927 | `e4db931c064631b39775c07e1c440d56a785135bc39ee1d5da1b54842d85edd4` |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` |
| `SHA256SUMS.assets` | 1,087 | — |

Reassemble:
```sh
sha256sum -c SHA256SUMS.assets
cat debian14-forky-skyward-erhai-1.1.4.zip.part-00 debian14-forky-skyward-erhai-1.1.4.zip.part-01 > debian14-forky-skyward-erhai-1.1.4.zip
sha256sum debian14-forky-skyward-erhai-1.1.4.zip
# e0fbb7fd0fc636cddafe3d78da42f519fe09100f8a29a8b837b37545c7f0ce48
```

Rootfs (inside zip): 8,000,000,000 B `0fbdd03520c519547a32c01336f1b88db0732b6ba5a380828b274e127927c341`.
See `release-notes/v1.1.4.md`, `docs/POWER.md`, `docs/CAMERA.md`, `docs/UPDATE-PACKS.md`.

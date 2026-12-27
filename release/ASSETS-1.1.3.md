# v1.1.3 release assets — Debian forky

[Release v1.1.3](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.1.3)

Verify with `SHA256SUMS.assets`. The 8 GB rootfs image is inside the zip; the 1.1.2→1.1.3 update pack is for existing 1.1.2 installs.

| Asset | Bytes | SHA-256 |
|---|---:|---|
| `debian14-forky-skyward-erhai-1.1.3.zip.part-00` | 1,887,436,800 | `98a171c8f9f6bc21d7733c973d6d686eaaf457c8d008572c627e629f7fe05b0b` |
| `debian14-forky-skyward-erhai-1.1.3.zip.part-01` | 501,149,542 | `d60e5994164349b6d818582d0482cc7951a9ed48af5333e568dc28734d918f4c` |
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` |
| `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| `android-backup.tar.zst` | 27,817,494 | `e83bd53122c580039abffc81748a94e46815c72c5bdc420f06e47a351282bb39` |
| `erhai-dualboot-scripts-1.1.3.tar.gz` | 176,718 | `ffba6d66e88a2bc279ca12a2fb987eb7fe84465862c412cbcfcb4cf5af54a228` |
| `erhai-update-pack-1.1.2-to-1.1.3.tar.gz` | 3,367,714 | `220ea84b68eefc35fd6a065ac3c1de5430abf7472ddf5b0b60a23eb5bed12019` |
| `erhai-media-av1-1.1.3.tar.gz` | 209,007 | `38c4d98d0b76eee19e9e7e0e9e4b786357600f8faf3bfc471534886b75903ac2` |
| `erhai-tools.tar.gz` | 897,668 | `4b2560eeec857194f922c3c10883a5d8d39d94afe3fc568de086868eb4242f62` |
| `debian14-forky-skyward-erhai-1.1.3.manifest.json` | 927 | `3d0e69805546b37b97a87786249883b273cbfb19513df24735016d5de26d94a3` |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` |
| `SHA256SUMS.assets` | 1,087 | — |

Reassemble:
```sh
sha256sum -c SHA256SUMS.assets
cat debian14-forky-skyward-erhai-1.1.3.zip.part-00 debian14-forky-skyward-erhai-1.1.3.zip.part-01 > debian14-forky-skyward-erhai-1.1.3.zip
sha256sum debian14-forky-skyward-erhai-1.1.3.zip
# c10b226a4dffe373c5af4ecf2c7862e3467042363b762e04002be690a730f006
```

Rootfs (inside zip): 8,000,000,000 B `5913d6a0d3da13e448a00fd715e3e19287d5ebfd9f8dbc1cdb1aec1ff7f9e4f0`.
See `release-notes/v1.1.3.md`, `docs/CAMERA.md`, `docs/PERMISSIONS.md`, `docs/POWER.md`, `docs/UPDATE-PACKS.md`.

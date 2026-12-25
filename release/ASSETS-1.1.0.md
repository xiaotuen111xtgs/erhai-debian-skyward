# v1.1.0 release assets — Debian forky

[Release v1.1.0](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.1.0)

Verify with `SHA256SUMS.assets` (`sha256sum -c`). The 8 GB rootfs image is inside
the zip and not uploaded separately; the Ubuntu boot/vendor_boot are inside the zip.

| Asset | Bytes | SHA-256 |
|---|---:|---|
| `debian14-forky-skyward-erhai-1.1.0.zip.part-00` | 1,887,436,800 | `8177b977645ef3c652303c59ec38d79e4a6c51b8473fdb5917105803cbbbf927` |
| `debian14-forky-skyward-erhai-1.1.0.zip.part-01` | 500,931,799 | `c098dbcc83e7bd1d1275615f370071c10d70ca60c82c0376af219a52d66fee4a` |
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` |
| `init_boot.img` (template only) | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| `android-backup.tar.zst` | 27,817,494 | `e83bd53122c580039abffc81748a94e46815c72c5bdc420f06e47a351282bb39` |
| `erhai-dualboot-scripts-1.1.0.tar.gz` | 117,681 | `4c950efdd81d0edbe2fbd6faa44437ff5c2aecf2946fd91bc5694a60b3e024b5` |
| `erhai-tools.tar.gz` | 897,668 | `4b2560eeec857194f922c3c10883a5d8d39d94afe3fc568de086868eb4242f62` |
| `erhai-update-pack-1.0.0-to-1.1.0.tar.gz` | 3,118,820 | `a73ab397d8017af56f7ca5dfa3ab3b417280586361249ae30af3e5f00a137b44` |
| `debian14-forky-skyward-erhai-1.1.0.manifest.json` | 927 | `f654b87b87df26fd918ad052441d82bf7d81440f9c8c8ed1ff8e5e030c81ab5b` |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` |
| `SHA256SUMS.assets` | 992 | — |

Reassemble:

```sh
sha256sum -c SHA256SUMS.assets
cat debian14-forky-skyward-erhai-1.1.0.zip.part-00 debian14-forky-skyward-erhai-1.1.0.zip.part-01 > debian14-forky-skyward-erhai-1.1.0.zip
sha256sum debian14-forky-skyward-erhai-1.1.0.zip
# c40f94b59a261c52e98397f2afcc7999a047e10cf207a51aefb9150665181401
```

Rootfs image (inside zip): 8,000,000,000 B, SHA-256
`d1575cc2105d5ec2eab9c2520300b4662ba64a37644b0b1a0f41e0a88e15725e`.
Update pack details: `release-notes/v1.1.0.md`, `docs/UPDATE-PACKS.md`.

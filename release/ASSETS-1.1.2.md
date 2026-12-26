# v1.1.2 release assets — Debian forky

[Release v1.1.2](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.1.2)

Verify with `SHA256SUMS.assets`. The 8 GB rootfs image is inside the zip; the 1.1.1→1.1.2 update pack is for existing 1.1.1 installs.

| Asset | Bytes | SHA-256 |
|---|---:|---|
| `debian14-forky-skyward-erhai-1.1.2.zip.part-00` | 1,887,436,800 | `1acfc569d9fb2398498c224a0d332a2ee922a99b591e960ed568a88b49944d43` |
| `debian14-forky-skyward-erhai-1.1.2.zip.part-01` | 501,070,970 | `cb086749bfb03ffbbb58cb58999bbfde06379b9ff8e397a294496e4526d2c2b4` |
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` |
| `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| `android-backup.tar.zst` | 27,817,494 | `e83bd53122c580039abffc81748a94e46815c72c5bdc420f06e47a351282bb39` |
| `erhai-dualboot-scripts-1.1.2.tar.gz` | 158,777 | `1e788dd969912a0a2124fcab1c4f685ac4a74115d4a9969d8b59785150d1fd6c` |
| `erhai-update-pack-1.1.1-to-1.1.2.tar.gz` | 3,339,772 | `695f4ad9cdf3882458f37838742d7c7eb26d7ef69de1e1dfea63d055ae4261c6` |
| `erhai-media-av1-1.1.2.tar.gz` | 209,003 | `62902bcf281247e3d46f7dc14474869698cdbd2c193d211c7e979174e44bda36` |
| `erhai-tools.tar.gz` | 897,668 | `4b2560eeec857194f922c3c10883a5d8d39d94afe3fc568de086868eb4242f62` |
| `debian14-forky-skyward-erhai-1.1.2.manifest.json` | 927 | `f2393891bd12702773e7cebc88b107181343baa9f48b4d1659352bf31e02b75c` |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` |
| `SHA256SUMS.assets` | 1,087 | — |

Reassemble:
```sh
sha256sum -c SHA256SUMS.assets
cat debian14-forky-skyward-erhai-1.1.2.zip.part-00 debian14-forky-skyward-erhai-1.1.2.zip.part-01 > debian14-forky-skyward-erhai-1.1.2.zip
sha256sum debian14-forky-skyward-erhai-1.1.2.zip
# b31d41ba2733a7300dbb60fa7af4f5ed305c7ba533f0a78bed1a5acc1e5867a4
```

Rootfs (inside zip): 8,000,000,000 B `aa42b4d4aac31a0a7269bb3c1ed7f843b53d2ce205b11dfe4e499c6bf56c925b`.
See `release-notes/v1.1.2.md`, `docs/MEDIA.md`, `docs/CAMERA.md`, `docs/SKYWARD-IMAGES.md`, `docs/UPDATE-PACKS.md`.

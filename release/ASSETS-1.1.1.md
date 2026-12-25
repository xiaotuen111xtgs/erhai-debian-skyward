# v1.1.1 release assets — Debian forky

[Release v1.1.1](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.1.1)

Verify with `SHA256SUMS.assets`. The 8 GB rootfs image is inside the zip; the 1.1.1 update pack is for existing 1.1.0 installs.

| Asset | Bytes | SHA-256 |
|---|---:|---|
| `debian14-forky-skyward-erhai-1.1.1.zip.part-00` | 1,887,436,800 | `f4ce256229043d4c7a5faf5c41910128fcba285bf6d2f5aafecd366e949c237b` |
| `debian14-forky-skyward-erhai-1.1.1.zip.part-01` | 501,114,626 | `05ffb6e38e5c6cd218f28a714cc0b54ec078f3f2a146f13aa6bfab80dee8437b` |
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` |
| `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` |
| `android-backup.tar.zst` | 27,817,494 | `e83bd53122c580039abffc81748a94e46815c72c5bdc420f06e47a351282bb39` |
| `erhai-dualboot-scripts-1.1.1.tar.gz` | 155,539 | `734742d6bcbbe651fdc46a3d3f2e2cc44f94909044f2aab6adb96e7b51f14fa6` |
| `erhai-update-pack-1.1.0-to-1.1.1.tar.gz` | 3,410,714 | `1b13382be0d60ae3add699159be759c9075a44cf4e9cfe4e0521621b98528be4` |
| `erhai-media-av1-1.1.1.tar.gz` | 208,497 | `f94cd087268db8ef5b1229538441ca075eb8a1277614206d6021930e20162b42` |
| `erhai-tools.tar.gz` | 897,668 | `4b2560eeec857194f922c3c10883a5d8d39d94afe3fc568de086868eb4242f62` |
| `debian14-forky-skyward-erhai-1.1.1.manifest.json` | 927 | `df5d32f1efb5c198547fc1a7e551c509e3a7a3b4462b6c4162d8da722d876668` |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` |
| `SHA256SUMS.assets` | 1,087 | — |

Reassemble:
```sh
sha256sum -c SHA256SUMS.assets
cat debian14-forky-skyward-erhai-1.1.1.zip.part-00 debian14-forky-skyward-erhai-1.1.1.zip.part-01 > debian14-forky-skyward-erhai-1.1.1.zip
sha256sum debian14-forky-skyward-erhai-1.1.1.zip
# 436ba8fbd751830b6cb3fb5a7716f0dc5d9c6ac0b890461b298982bce8002e20
```

Rootfs (inside zip): 8,000,000,000 B `f2552f9a937d31b5506031bb66133461260ec40bdc41dc11620ece26862bf4a9`.
See `release-notes/v1.1.1.md`, `docs/MEDIA.md`, `docs/CAMERA.md`, `docs/SKYWARD-IMAGES.md`, `docs/UPDATE-PACKS.md`.

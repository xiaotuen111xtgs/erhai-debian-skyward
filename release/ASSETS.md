# v1.0.0 release assets

All assets are attached to
[v1.0.0](https://github.com/xiaotuen111xtgs/erhai-debian-skyward/releases/tag/v1.0.0).
Verify downloads with `SHA256SUMS.assets`:

```sh
sha256sum -c SHA256SUMS.assets
```

## Assets

| Asset | Size (bytes) | SHA-256 | Purpose |
|---|---:|---|---|
| `debian13-skyward-erhai.zip.part-00` | 1,887,436,800 | `ca057e3b51b5948c16dd11c9c42a39253a5cfb3dbfc3746bc134ee397b4be507` | split part 1/2 of the Skyward zip |
| `debian13-skyward-erhai.zip.part-01` | 454,831,861 | `43a6b6b297747b02a7776fa4824b385f55e927f7b1120df9eb16e2daf2008603` | split part 2/2 |
| `skyward_erhai_los24_vendor.img` | 104,857,600 | `f9358523f797c1bfd7257a8f85cd3f079eb8fd3827956968e8006a6546bfd6a4` | vendor_boot-aware Skyward recovery (`fastboot flash recovery`) |
| `init_boot.img` | 3,674,112 | `729a266e919721e55ffdf3f26ab7b76b93800528df5194f2874e19a2e65b33b3` | **raw template only — never fastboot-flash it** |
| `android-backup.tar.zst` | 27,817,494 | `e83bd53122c580039abffc81748a94e46815c72c5bdc420f06e47a351282bb39` | stock LOS24 `boot`/`init_boot`/`vendor_boot`/`dtbo` + `SHA256SUMS` |
| `erhai-dualboot-scripts.tar.gz` | 121,070 | `6d88b1976a28ba8f165e8693832ebd5a533f1027630fe06982c0f699d94b6cea` | user-facing scripts, tests, compat matrix (Android backup images excluded) |
| `erhai-tools.tar.gz` | 897,668 | `4b2560eeec857194f922c3c10883a5d8d39d94afe3fc568de086868eb4242f62` | `wrap_init_boot`, `system-init`, Rust source, README |
| `debian13-skyward-erhai.manifest.json` | 885 | `b5115fac588b043f681bb55f9f0ee2cfa1fee4a734988e4c416cf196fc27b82e` | package manifest (sizes/hashes of the zip entries) |
| `skyward-vendor-boot.patch` | 29,300 | `b38521b1039e702a26e0135f7956d69b88b64ea8dd61f8e4d4701002578b52c3` | delta against AHin16/Skyward `0.6.1_Hinser` |
| `release-SHA256SUMS` | 8,029 | `da4189b69bbb478fc92af812154bd8176072084619608869af4ce6198877e19f` | original 77-entry release manifest (4 entries are the Android backup images inside `android-backup.tar.zst`) |
| `SHA256SUMS.assets` | 929 | (not self-listed) | hashes of all assets above |

### Reassemble the Skyward zip

```sh
cat debian13-skyward-erhai.zip.part-00 debian13-skyward-erhai.zip.part-01 > debian13-skyward-erhai.zip
sha256sum debian13-skyward-erhai.zip
# 95465d672706f04568a7963e88a71c0d01cfd655196a4fcc9710e0f85dacbb7b
```

The zip contains `boot.img` (Ubuntu, 100,663,296 B), `vendor_boot.img` (Ubuntu,
100,663,296 B), `init_boot.img` (wrapped at Skyward install), `rootfs.img`
(8,000,000,000 B, SHA-256 `f9a04f7713f974a73aee78eceba4d1ab3ec2c0ab415bfacd00a5e0252be06ef7`),
`system.toml` and the manifest.

### Not uploaded separately

- **`debian13-erhai-rootfs.img`** (8 GB) — same bytes as `rootfs.img` inside the
  zip. GitHub limits a release asset to 2 GiB and duplicating it would make the
  release unnecessarily huge. Extract with
  `unzip debian13-skyward-erhai.zip rootfs.img` if you need it standalone.
- **Ubuntu `boot.img` / `vendor_boot.img`** — already inside the zip.
- **Repository source** — GitHub's automatic source tarballs; see the repository.

### `android-backup.tar.zst`

Stock LineageOS 24 restore set from the provided payload:

```
boot.img         100,663,296 B
init_boot.img      8,388,608 B
vendor_boot.img  100,663,296 B
dtbo.img          25,165,824 B
SHA256SUMS               312 B
```

```sh
zstd -dc android-backup.tar.zst | tar -xf -
cd android-backup && sha256sum -c SHA256SUMS
```

Use the **active slot** when flashing from fastboot (`fastboot getvar
current-slot`); example `fastboot flash boot_b android-backup/boot.img`.

### `erhai-dualboot-scripts.tar.gz`

Contains `skyward-to-android` (default `--force` zero-padding), status/backup/
store tools, `erhai-gpu-diag`, `erhai-bt-diag`, `erhai-hw-diag`,
`erhai-compat-report`, `compat/matrix.json`, Mesa A830 fix, BT address fix,
sensor-import hotfix files, and tests. The 225 MB `android-backup/*.img` files
are in the separate `android-backup.tar.zst`.

### `erhai-tools.tar.gz`

`wrap_init_boot` (+ Rust source), `system-init`, README. Used to rebuild a
Skyward-wrapped `init_boot` for recovery; see `docs/RECOVERY.md`.

## Reproducing these assets

`tools/release-assets.sh prepare` builds this directory from the release files
and the full source tree; `tools/release-assets.sh upload v1.0.0` creates/uploads
the GitHub release (requires `GH_TOKEN`). The source repository does not contain
the large binaries.

## Hashes of the release in this repository

`release/SHA256SUMS` (`release-SHA256SUMS` asset) is the original 77-entry
manifest of the release directory. Four entries are the Android backup images
(`erhai-dualboot-scripts/android-backup/{boot,init_boot,vendor_boot,dtbo}.img`),
which are published inside `android-backup.tar.zst` rather than committed to
git; the repository carries the other 73 files plus docs and
`release/SHA256SUMS.assets`. To verify the original manifest against the
release, extract `android-backup.tar.zst` into
`erhai-dualboot-scripts/android-backup/` (or pass `--ignore-missing` for the
files not present). `release/SHA256SUMS.assets` is the asset-level record for
the release downloads.

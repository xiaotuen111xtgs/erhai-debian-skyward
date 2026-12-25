# Update packs

Release update packs let users of the previous Skyward rootfs update scripts and
the overlay delta without a full reinstall. They are **not** full rootfs images;
the release zip is the clean install path.

| Pack | From | To | Default | In-place dist-upgrade |
|---|---|---|---|---|
| `erhai-update-pack-1.0.0-to-1.1.0.tar.gz` | 1.0.0 (Debian 13 trixie) | 1.1.0 (Debian forky) | scripts only | opt-in `--dist-upgrade-forky` |
| `erhai-update-pack-1.1.0-to-1.1.1.tar.gz` | 1.1.0 (forky) | 1.1.1 (forky) | scripts + overlay | n/a |

## Build

```sh
./build-update-pack.sh 1.0.0 1.1.0    # -> dist/erhai-update-pack-1.0.0-to-1.1.0.tar.gz
./build-update-pack.sh 1.1.0 1.1.1
```

The builder stages runtime scripts from `build/scripts`, sensor helpers from
`build/assets`, the forky overlay delta from `build/overlay` (without
modules/firmware — the Ubuntu kernel/firmware set is unchanged), docs and
`pack-info`. Each pack contains `SHA256SUMS`; `install.sh --root DIR` supports
offline verification, and `erhai-dist-upgrade-forky` is the opt-in trixie→forky
migration.

## Verify

See `verify-update-packs.sh`; it builds both packs, verifies checksums, installs
each into an offline root fixture, runs syntax/self-tests and stores evidence in
`release/evidence/update-pack-*.log`. The trixie→forky apt plan is simulated in a
copy of the 1.0.0 rootfs; the actual 20–40 min in-place upgrade is a device test.

# Contributing

Thanks for helping with the erhai Debian 13 + Skyward port.

## Workflow

- **Every local change after the initial import is developed on a branch and
  submitted as a pull request** against `main`. Keep one logical change per PR
  (docs, a switch fix, a sensor/GPU/BT change, a release asset update).
- Do not push directly to `main`; merge via PR after review/verification.
- Use `docs/STATUS.md` and `release/evidence/` to record what was tested on real
  hardware. Distinguish **auto-evidence** (`erhai-hw-diag`) from **physical**
  tests; never mark something verified without a test.
- Do not commit large binaries, base rootfs trees, firmware/modules payloads,
  release zips or device-identifying data (serial numbers, real BT MACs,
  `/proc/cmdline` dumps). Attach sanitized diagnostics only.
- Never commit tokens, passwords or private keys.

## Checks before a PR

```sh
sh build/scripts/tests/run-tests.sh       # 826 checks / 9 files, no root/device
build/verify/test-sensor-import.sh        # 15 checks, synthetic fixtures
build/verify/test-bt-address-bind.sh      # Python 3.13/3.14 mgmt bind
# for rootfs source changes:
sudo build/build-rootfs-image.sh
python3 build/verify/verify_rootfs.py     # 68/68
sudo build/verify/test-debian-qemu.sh
build/pack/build-skyward-pack.sh build/rootfs.img
python3 build/verify/verify_package.py    # 19/19
```

Some tests (`test-real-images.sh`, QEMU rootfs boot) need the large Android
images or a built rootfs; pull them from the release assets or the upstream
inputs. State in the PR what you could run.

## Device reports

Use the on-device collector:

```sh
sudo erhai-hw-diag
# send /home/erhai/erhai-hw-diag.tar.gz, or report.md + facts.json
```

The bundle includes non-secret hardware evidence but may contain the serial from
`/proc/cmdline`; **sanitize before posting publicly**. A report should mention:

- what is confirmed working, what is unknown/untested (e.g. Pogo keyboard,
  touch pen, camera preview);
- the `erhai-hw-diag` verdicts and `missing` entries;
- the manual tests performed and their results.

## Code style

- Shell scripts: POSIX `sh` unless a file uses `bash`; SPDX header; quote
  variables; no host-mutating commands in tests (use `--dev-dir` fixtures).
- Python: stdlib only for on-device tools; keep them root-safe and read-only
  except their own output/state.
- Keep generated reports/logs small and reproducible; redact device identifiers.

## Security

Please report security-sensitive issues privately to the repository owner rather
than in a public issue. Never include tokens, personal data, or full unredacted
device logs in an issue.

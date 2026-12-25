#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
#
# Run every self-test for the skyward switch scripts. All tests are plain sh,
# unprivileged, and use --dev-dir fixtures only; no real partition,
# /metadata, /var/log or reboot path is touched.
#
# Usage: tests/run-tests.sh

set -u

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
rc=0

for t in \
	test-skyward-to-android.sh \
	test-skyward-to-android-via-recovery.sh \
	test-skyward-request-debian.sh \
	test-skyward-backup-android.sh \
	test-skyward-status.sh \
	test-skyward-store-extract.sh \
	test-skyward-auto-detect.sh \
	test-backup-set.sh \
	test-real-images.sh \
	test-erhai-compat-report.sh; do
	if [ ! -f "$here/$t" ]; then
		printf 'run-tests: missing test file: %s\n' "$here/$t" >&2
		rc=1
		continue
	fi
	printf '\n===== %s =====\n' "$t"
	if ! sh "$here/$t"; then
		rc=1
	fi
done

printf '\n===== summary =====\n'
if [ "$rc" = 0 ]; then
	printf 'ALL TEST FILES PASSED\n'
else
	printf 'SOME TEST FILES FAILED\n'
fi
exit "$rc"

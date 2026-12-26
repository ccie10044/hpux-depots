#!/usr/bin/sh
# The test suite of tcpdump 4.99.7, in the tree its depot was built from:
# tests/TESTrun, a perl script that has ./tcpdump read each capture file of
# tests/TESTLIST with -r and compares what it prints with the expected
# output beside the capture.
#
# The suite runs as root. tools/suite-scan.sh on the tree, 2026-12-25: no
# dd, no device name and no write to a system directory; the /tmp lines it
# prints are the Makefile's releasecheck and buildcheck targets, which this
# script does not run. TESTrun reads files: it opens no interface and sends
# nothing. It writes into tests/NEW and tests/DIFF of the build tree, removes
# files there by name, and removes a file named core in the tree after a
# test.
#
# DIFF_FLAGS. TESTrun compares with "diff -u" unless this is set, and HP's
# diff has no -u: every test would count as failed. -c is a context diff,
# which HP's diff has.
S=/build/src/tcpdump-4.99.7
DIFF_FLAGS=-c
export DIFF_FLAGS
sh /sd/xfer/tools/make-check.sh tcpdump "$S" check
# TESTrun's own count.
echo "--- TESTrun"
grep -E '^ *[0-9]+ tests (skipped|failed|passed)$' /build/log/tcpdump-check.log
# The names of the tests that did not pass, forty at most.
grep -E ' (failed|FAILED)' /build/log/tcpdump-check.log | grep -v -E '^ *[0-9]+ tests failed$' | cut -c1-160 | head -n 40

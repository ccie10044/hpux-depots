#!/usr/bin/sh
# The test suite of pkgconf 3.0.11, in the tree its depot was built from:
# 16 programs that test the library, and the package's test runner over the
# .test files under t/. "make check" has no automake summary, so the counts
# are taken from the log here.
#
# The suite runs as root. tools/suite-scan.sh found no test that names a
# device or writes under a system directory. For a test with a setup step the
# runner makes a directory pkgconf-test-XXXXXX in the build tree and removes
# it with what is in it; the mkdtemp() it does that with is the one of the
# recipe, which answers only for a directory it has just made.
unset PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR PKG_CONFIG_TOP_BUILD_DIR || true
S=/build/src/pkgconf-3.0.11
M=/build/pkg/pkgconf-3.0.11/opt/pkgconf/bin/pkgconf
cmp "$S/pkgconf" "$M" || { echo "CHECK_FAIL:the staged pkgconf is not the one in $S" > /var/tmp/pkgconf-check-build.status; exit 1; }
sh /sd/xfer/tools/make-check.sh pkgconf "$S"
log=/build/log/pkgconf-check.log
echo "--- test runner: PASS `grep -c '^PASS: ' $log`, FAIL `grep -c '^FAIL' $log`, SKIP `grep -c '^SKIP: ' $log`"
grep '^SKIP: ' $log | cut -c1-100
echo "--- library tests: PASS `grep -c ' -> .*: PASS$' $log` in `grep ' -> ' $log | sed 's/ -> .*//' | sort -u | wc -l | tr -d ' '` programs; other results:"
grep ' -> ' $log | grep -v ': PASS$' | cut -c1-150 | head -n 20
echo "--- directories the runner left in the tree: `ls -d $S/pkgconf-test-* 2> /dev/null | wc -l | tr -d ' '`"

#!/usr/bin/sh
# The test suite of GNU cpio 2.15, in the tree its depot was built from:
# 18 groups of an autotest script, each of which runs the cpio in src/.
#
# The suite runs as root. tools/suite-scan.sh found no test that names a
# device other than /dev/null, none that writes under a system directory,
# and none that starts dd.
S=/build/src/cpio-2.15
M=/build/pkg/gcpio-2.15/opt/gcpio/bin/cpio
cmp "$S/src/cpio" "$M" || { echo "CHECK_FAIL:the staged cpio is not the one in $S" > /var/tmp/gcpio-check-build.status; exit 1; }
sh /sd/xfer/tools/make-check.sh gcpio "$S" check
# One line for each group, and the output of the ones that did not pass.
l="$S/tests/testsuite.log"
if [ -f "$l" ]; then
  echo "--- groups"
  grep -E '^[0-9]+\. [a-zA-Z0-9_.-]+:[0-9]+: ' "$l" | cut -c1-120
fi
for d in "$S"/tests/testsuite.dir/[0-9]*; do
  [ -d "$d" ] || continue
  echo "--- left by a group that did not pass: $d"
  grep -E '^[-+]|^[0-9]+\. |exit code|stderr:|stdout:' "$d/testsuite.log" | cut -c1-200 | head -n 40
done

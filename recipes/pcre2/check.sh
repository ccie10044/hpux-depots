#!/usr/bin/sh
# The test suite of PCRE2 10.50, in the tree its depot was built from:
# pcre2posix_test, RunTest (pcre2test over the files of testdata, with each
# of the three libraries) and RunGrepTest (pcre2grep).
#
# The suite runs as root. RunTest and RunGrepTest were read before the first
# run: neither starts dd, names a device other than /dev/null or removes a
# directory. They write their files into the build tree and remove them by
# name. Run tools/suite-scan.sh on the tree all the same before the first
# run on a new release.
#
# RunTest compares with "gdiff -u" when gdiff is on the path, which it is
# once the diffutils depot is installed (tools/make-check.sh ends its path
# with /usr/local/bin); otherwise with HP's diff.
S=/build/src/pcre2-10.50
sh /sd/xfer/tools/make-check.sh pcre2 "$S" check
# What each of the three wrote into its own log.
for t in pcre2posix_test RunTest RunGrepTest; do
  l="$S/$t.log"
  [ -f "$l" ] || continue
  ok=$(grep -c ' OK$' "$l")
  echo "--- $t: $ok lines that end in OK"
  grep -n -i -E 'fail|differ|not ok|\*\*\*' "$l" | cut -c1-200 | head -n 20
done

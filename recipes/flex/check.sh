#!/usr/bin/sh
# The test suite of flex 2.6.4, in the tree its depot was built from: each
# test is a scanner that the flex in src/ writes, the compiler compiles and
# the harness runs over an input file.
#
# The suite runs as root. tools/suite-scan.sh found no test that names a
# device other than /dev/null, none that writes under a system directory,
# and none that starts dd.
S=/build/src/flex-2.6.4
P=/build/pkg/flex-2.6.4/opt/flex
BW=/build/stage/flex-check-bin
cmp "$S/src/flex" "$P/bin/flex" || { echo "CHECK_FAIL:the staged flex is not the one in $S" > /var/tmp/flex-check-build.status; exit 1; }
# The flex in src/ has /opt/flex/libexec/gm4 compiled in, and the depot is
# not installed: M4 names the m4 of the stage.
M4="$P/libexec/gm4"
export M4
# The three bison tests are in the suite only when configure found a bison
# (recipes/flex/build.sh). make-check.sh sets its own PATH, so the Makefiles'
# "bison -y" gets its full name here.
#
# CPPFLAGS is emptied for the tests. flex itself is compiled with
# tools/hpuxc99.h forced into every file and linked with its library. The
# first run of this suite compiled the test scanners that way too, and ran
# no test: the header's "#define vsnprintf" stopped the six C++ scanners at
# "'vsnprintf' is not a member of 'std'", and 66 scanners whose link rule
# leaves LIBS out ended at "Unsatisfied symbols: hpux_fprintf". The scanners
# print nothing the libc printf cannot. A tree that ran that way has to be
# built again first: its test objects are never recompiled.
if [ -x "$BW/bison" ]; then
  sh /sd/xfer/tools/make-check.sh flex "$S" check CPPFLAGS= "YACC=$BW/bison -y"
else
  sh /sd/xfer/tools/make-check.sh flex "$S" check CPPFLAGS=
fi
l="$S/tests/test-suite.log"
if [ -f "$l" ]; then
  echo "--- skipped, and not passing, by name"
  grep -E '^(SKIP|FAIL|ERROR|XPASS|XFAIL): ' "$l" | cut -c1-120
fi
echo "--- the bison tests"
grep -E '^(PASS|SKIP|FAIL|ERROR): bison_' /build/log/flex-check.log | cut -c1-80

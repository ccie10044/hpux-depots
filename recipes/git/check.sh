#!/usr/bin/sh
# The test suite of git 2.98.0, in the tree its depot was built from.
#   check-git.sh                   the unit tests and all 1,063 test scripts
#   check-git.sh 't0*.sh'          the first run to make: 81 scripts
#   check-git.sh t0000-basic.sh t0070-fundamental.sh
# The arguments are file name patterns in <tree>/t. A failing test does not
# fail this script: the result is the summary here, the full log in
# /build/log/git-check.log and each script's own output in
# <tree>/t/test-results. The status file ends CHECK_DONE:<n>, where n is the
# number of test programs that did not exit 0.
#
# This is not "make-target.sh git /build/src/git-2.98.0 test", because on this
# host that target does not reach a test:
#   - "test" first runs lint targets (check-chainlint, check-greplint,
#     check-meson) that end in "diff -u". HP's diff has no -u, and make -k
#     does not run the tests after a prerequisite has failed.
#   - the test scripts are the prerequisites of the one target that prints
#     the totals. Under make -k one failed script leaves the totals out, and
#     without -k the run ends at the first failed script.
#   - that target ends in "make clean", which removes t/test-results.
# So this does what the Makefile's rule for one script does
# ("$TEST_SHELL_PATH" <script> $GIT_TEST_OPTS), for each script in turn, and
# then runs t/aggregate-results.sh for the totals.
#
# What the suite needs comes from GIT-BUILD-OPTIONS, which the build wrote
# from config.mak and which every test script reads:
#   TEST_SHELL_PATH=/opt/bash/bin/bash  the test library uses "local", and HP
#                                       sh has none: the bash depot
#   SHELL_PATH=/usr/bin/sh              the shell of git's own scripts
#   PERL_PATH=/opt/perl/bin/perl        helpers in about 35 test scripts: the
#                                       perl 5.44.0 depot
#   GIT_TEST_CMP=cmp                    from the HP-UX section of
#                                       config.mak.uname; the default is
#                                       "diff -u"
#   TAR=/build/tools/gtar, DIFF=diff
#   NO_PERL, NO_PYTHON, NO_GETTEXT, NO_ICONV, NO_PTHREADS, NO_EXPAT: the tests
#   that need one of these are skipped by their prerequisite.
# Set here:
#   GIT_TEST_CHAIN_LINT=0  that lint checks the test scripts, not git, and
#                          costs one perl start for each script
#   GIT_TEST_HTTPD=false   no Apache here, and each HTTP test would start
#                          git-remote-http, which takes a seed from prngd
# Taken from the caller when set:
#   GIT_TEST_OPTS          options for each script; --verbose-log when unset
#   GIT_SKIP_TESTS         for example GIT_SKIP_TESTS='t5[0-9][0-9][0-9]'
#
# GNU diff, sed, grep, awk, find and xargs go first in PATH when their depots
# are installed, as GNU diff does in check-zsh-gdiff.sh. Four test scripts
# call "diff -u" themselves, and upstream runs the suite with GNU and BSD
# tools: a failure here should point at git and not at HP's sed.
#
# Expect about a day, 15 to 40 hours, for everything on the 750 MHz CPU, and
# 1 to 3 hours for 't0*.sh'. Both are estimates; nothing was measured. There
# is no time limit on a script: one that hangs holds the run until its
# process is ended. The build runs as root, so the tests that need a refused
# permission (prerequisite SANITY) are skipped.
name=git
src=/build/src/git-2.98.0
B=/build/tmp/git-check-gnu-first
st=/var/tmp/$name-check-build.status
log=/build/log/$name-check.log
[ -f "$src/GIT-BUILD-OPTIONS" ] || { echo "CHECK_FAIL:no built tree $src" > $st; exit 1; }
tsh=$(sed -n "s/^TEST_SHELL_PATH='\(.*\)'\$/\1/p" "$src/GIT-BUILD-OPTIONS")
[ -n "$tsh" ] && [ -x "$tsh" ] || { echo "CHECK_FAIL:no test shell [$tsh]" > $st; exit 1; }
first() {
  [ -x "$1" ] || return 0
  [ -h "$B/$2" ] || ln -s "$1" "$B/$2"
}
mkdir -p $B
first /opt/diffutils/bin/diff diff
first /opt/gsed/bin/sed sed
first /opt/ggrep/bin/grep grep
first /opt/gawk/bin/gawk awk
first /opt/findutils/bin/find find
first /opt/findutils/bin/xargs xargs
PATH="$B:/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/usr/local/bin"
export PATH
unset SHLIB_PATH || true
GIT_TEST_CHAIN_LINT=0
GIT_TEST_HTTPD=false
export GIT_TEST_CHAIN_LINT GIT_TEST_HTTPD
opts=$GIT_TEST_OPTS
[ -n "$opts" ] || opts=--verbose-log
cd "$src/t" || { echo "CHECK_FAIL:no tree $src/t" > $st; exit 1; }
[ $# -gt 0 ] || set -- 't[0-9][0-9][0-9][0-9]-*.sh'
list=
for pat in "$@"; do
  for s in $pat; do
    case "$s" in
    t[0-9][0-9][0-9][0-9]-*.sh) [ ! -f "$s" ] || list="$list $s" ;;
    esac
  done
done
[ -n "$list" ] || { echo "CHECK_FAIL:no test script matches $*" > $st; exit 1; }
n=$(echo $list | wc -w | tr -d ' ')
# Keep the log and the results of the run before this one.
[ ! -f "$log" ] || mv "$log" "$log.prev"
[ ! -d test-results ] || mv test-results test-results.old.$$
echo "=== $name: unit tests and $n test scripts in $src/t under $tsh, start `date` ==="
ls -l $B
{
  # The unit tests are one program and take a minute or two. They are not part
  # of upstream's "make test" (that is "make unit-tests"). On 11.11 the
  # program ends with "Failed to compute description" at the first failed
  # assertion that has a description, because clar asks the libc vsnprintf
  # for a length (t/unit-tests/clar/clar.c:745): read that as one failed test.
  echo "*** unit-tests/bin/unit-tests *** `date '+%m-%d %H:%M:%S'`"
  unit-tests/bin/unit-tests
  rc=$?
  [ $rc -eq 0 ] || echo "*** unit-tests/bin/unit-tests: exit $rc ***"
  for s in $list; do
    echo "*** $s *** `date '+%m-%d %H:%M:%S'`"
    "$tsh" "$s" $opts
    rc=$?
    [ $rc -eq 0 ] || echo "*** $s: exit $rc ***"
  done
  echo "*** totals *** `date '+%m-%d %H:%M:%S'`"
  /usr/bin/sh ./aggregate-results.sh test-results
} < /dev/null > "$log" 2>&1
fail=$(grep -c '^\*\*\* .*: exit [0-9]* \*\*\*$' "$log")
echo "=== $name: $fail of the unit test program and $n scripts did not exit 0, end `date` ==="
echo "--- totals of the test scripts"
sed -n '/^\*\*\* totals \*\*\*/,$p' "$log" | grep -v '^$' | cut -c1-160
echo "--- programs that did not exit 0"
grep '^\*\*\* .*: exit [0-9]* \*\*\*$' "$log" | head -60
echo "--- failed tests"
grep '^not ok ' "$log" | grep -v '# TODO known breakage' | cut -c1-150 | head -60
echo "CHECK_DONE:$fail" > $st

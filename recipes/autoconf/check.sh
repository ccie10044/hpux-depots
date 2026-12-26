#!/usr/bin/sh
# The test suite of Autoconf 2.73, in the tree its depot was built from.
# First run 2026-12-25 (queue job 270), groups 1 to 60: 51 ok, 4 expected
# failures, 5 skipped, none failed, in 8 minutes 42 seconds. Groups 61 to
# 238 (job 271): 169 ok, 9 skipped, none failed. The suite has
# 629 groups; tools.at is 1 to 47, m4sugar.at from 48, m4sh.at from 84,
# autotest.at from 123, and from 239 (base.at) on the groups run a
# generated configure with the compiler.
#
#   sh check-autoconf.sh                 the whole suite
#   sh check-autoconf.sh 1-60            the groups 1 to 60
#   sh check-autoconf.sh -k m4sugar      the groups with that keyword
#   sh check-autoconf.sh --list          the groups, without running one
# The words after the script's name are handed to the suite as they are
# (TESTSUITEFLAGS of "make check").
#
# What "make check" does there:
# - tests/mktests.pl writes sixteen files tests/ac*.at, one test group for
#   each macro of lib/autoconf/*.m4 that is not on its exclude lists;
# - the autom4te of the build tree turns tests/suite.at and the sixteen
#   hand-written files beside it into the script tests/testsuite
#   (--language=autotest; not in the release, made here);
# - /bin/sh runs that script in tests/. The hand-written files open 312
#   groups with a line AT_SETUP (autotest.at 60, torture.at 48, tools.at
#   47, m4sh.at 39, m4sugar.at 36, base.at 19, fortran.at 19, semantics.at
#   19, compile.at 10, c.at 9, foreign.at 5, autoscan.at 1) and more
#   through macros that write a whole group (AT_CHECK_MACRO,
#   AT_CHECK_AT_TEST); the generated files add one for each macro. The
#   number of groups is not known before the script exists: "--list"
#   prints it. Most groups write a configure.ac, run the autoconf,
#   autoheader and autom4te of the build tree on it (through the wrappers
#   in tests/, which set the same variables as the recipe's smoke test)
#   and run the generated configure script once or twice.
#
# How long: 2 hours 27 minutes for the 629 groups on the one 750 MHz CPU
# (2026-12-25, queue jobs 270 to 275), in six parts: 1-60 in 9 minutes,
# 61-238 in 9, 239-334 in 12, 335-414 in 17, 415-536 in 44 and 537-629 in
# 56. The draft of this script had guessed 15 to 40 hours. The suite can
# be cut at any group number, and "--list" prints the numbers; the log of
# a part is overwritten by the next part, so this script copies it to
# /build/log with the words of the part in its name.
#
# The result of that run: 537 ok, 4 expected failures, 82 skipped, 6
# failed. 438 and 439 (AC_SYS_LARGEFILE, AC_SYS_YEAR2038): the test greps
# "configure --help" with "\>", which HP's grep -E does not know. 469,
# 470 and 533 (AC_PROG_LEX twice, AC_DECL_YYTEXT): HP's lex is the only
# lex on the path below, and g++ refuses its scanner in the C++ pass. 601
# (AC_FUNC_FSEEKO): the macro leaves -D_LARGEFILE_SOURCE=1 in CPPFLAGS on
# a host that needs it, so a cached run differs from the first.
#
# The suite runs as root. What was read before the first run, in the
# release, on the workstation (2026-12-25; run tools/suite-scan.sh on the
# tree all the same):
# - no dd: not in tests/, not in lib/ (the macros that a generated
#   configure script or test suite is made of), not in bin/ or build-aux/;
# - no network: no test starts a program that opens a connection, and no
#   name is looked up. The addresses in the tests are text for AC_INIT
#   (https://example.com/, bug-...@example.org). "ping" in autotest.at is
#   the name of an option of a test suite the test writes;
# - compilers: the configure scripts of the tests look for gcc and g++ on
#   the path (here: GCC 9.5, put first). The tests for Fortran (fortran.at
#   and acfortran.at), Go, Erlang and Algol 68 end with status 77 when the
#   host has no such compiler, and the suite counts them as skipped; the
#   Objective C and Objective C++ macros have no group of their own that
#   compiles. Which of them the path has is printed below. Groups that
#   need aclocal, automake or libtoolize (foreign.at, and those of
#   torture.at and tools.at that say AT_REQUIRE_ACLOCAL) are skipped: the
#   host has none;
# - writes: every group works in tests/testsuite.dir/<number>, which the
#   suite makes and removes itself (with what is in it: that is the
#   suite's own driver, lib/autotest/general.m4, not this script).
#   Outside the tree only TMPDIR is written: autom4te makes its am4tXXXX
#   there, and config.guess (one group of foreign.at) a directory cg*.
#   HOME is read for .autom4te.cfg. Both point at a directory of this run
#   under /build/tmp. The suite sets CONFIG_SITE itself, to a file that
#   does not exist (tests/local.at), so no site file of the host is read;
# - devices: /dev/null, and /dev/full in one group of m4sh.at, which
#   writes to it only when it is a character device (11.11 has none: the
#   line is not reached);
# - as root: the groups that take the write permission from a directory
#   and expect a failure ask first whether the failure happens, and pass
#   over that part when it does not;
# - background jobs: the groups of autotest.at that start a test suite in
#   the background and stop or signal it by its process id ("parallel
#   test execution", "parallel autotest and signal handling" and the
#   others that say AT_SKIP_PARALLEL_TESTS) run only when the shell of the
#   suite is bash or zsh, or when TEST_PARALLEL_AUTOTEST is set. /bin/sh
#   runs the suite here and the variable is unset below: they skip. One
#   group of torture.at ("Signal handling") has a configure script send
#   itself an interrupt (kill -2 with its own process id).
# The two greps below ask the tree the first two questions again and this
# script refuses to start the suite when one of them finds something: a
# tree that is not the release that was read.
S=/build/src/autoconf-2.73
M=/build/pkg/autoconf-2.73/opt/autoconf/bin/autom4te
D=/build/tmp/autoconf-suite-run
log=/build/log/autoconf-check.log
st=/var/tmp/autoconf-check-build.status
FLAGS="$*"
if [ ! -x "$S/bin/autom4te" ] || [ ! -f "$S/Makefile" ] || [ ! -f "$S/lib/autotest/autotest.m4f" ]; then
  echo "CHECK_FAIL:no built tree $S" > $st
  echo "no built tree $S: run build-autoconf.sh first"
  exit 1
fi
# The tree is the one the depot was staged from.
if ! cmp "$S/bin/autom4te" "$M"; then
  echo "CHECK_FAIL:the staged autom4te is not the one in $S" > $st
  echo "the staged autom4te ($M) is not the one in $S"
  exit 1
fi
# The two questions. A file that matches is printed.
bad=0
if grep -l -E '(^|[^A-Za-z0-9_./-])dd +(if|of|bs|count|conv|seek|skip|iflag|oflag|status)=' \
    "$S"/tests/*.at "$S"/tests/local.mk "$S"/tests/atlocal.in "$S"/tests/mktests.pl \
    "$S"/tests/wrapper.as "$S"/lib/autotest/*.m4 "$S"/lib/autoconf/*.m4 \
    "$S"/lib/m4sugar/*.m4; then
  echo "REFUSE: the files above start dd"
  bad=1
fi
if grep -l -E '(^|[^A-Za-z0-9_-])(curl|wget|ftp|telnet|ssh|scp|rcp|remsh|rlogin|rsync|nslookup|dig|getent|sendmail) +[-a-zA-Z/$"]|/dev/(tcp|udp)/' \
    "$S"/tests/*.at "$S"/tests/local.mk "$S"/tests/atlocal.in "$S"/tests/mktests.pl \
    "$S"/tests/wrapper.as "$S"/lib/autotest/*.m4; then
  echo "REFUSE: the files above start a program that opens a network connection"
  bad=1
fi
if [ "$bad" != 0 ]; then
  echo "CHECK_FAIL:the tree is not the release that was read" > $st
  exit 1
fi
# The path of the run: GCC 9.5 first, so that "gcc" and "g++" in the
# configure scripts of the tests are that compiler, then the path of
# tools/make-check.sh without its /usr/local/bin. Without that directory a
# generated script that looks for a better shell than /bin/sh cannot end up
# in a bash, and no aclocal, automake or libtoolize of a later depot is
# found half-way through.
CP=/opt/gcc95/bin:/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin
# AUTOCONF_SUITE_PATH_ADD, when set, goes in front of it: one more
# directory for a run that asks what a group does with another tool. The
# three lex groups (469, 470, 533) fail on this path, because the only lex
# on it is HP's and g++ refuses the scanner HP's lex writes; with
# /opt/flex/bin in front they are run against flex, and pass (queue job
# 279).
if [ -n "${AUTOCONF_SUITE_PATH_ADD:-}" ]; then
  CP=$AUTOCONF_SUITE_PATH_ADD:$CP
  echo "--- AUTOCONF_SUITE_PATH_ADD: $AUTOCONF_SUITE_PATH_ADD is in front of the path of the run"
fi
echo "--- on the path of the run:"
for p in gcc g++ cc cpp m4 gfortran g77 f77 f90 fort77 gccgo erl erlc ga68 a68g aclocal automake libtoolize; do
  w=$(PATH=$CP; export PATH; type "$p" 2> /dev/null) || w="$p: not there"
  echo "    $w"
done
# A directory of the run: HOME and TMPDIR for autom4te, config.guess and
# the compiler.
if [ -d "$D" ]; then
  mv "$D" "$D.old.$$"
fi
mkdir -p "$D"
HOME=$D
TMPDIR=$D
export HOME TMPDIR
# What the programs of the tree, the generated scripts and the suite's
# driver would take from the environment of whoever started this job. The
# wrappers in tests/ set the variables that point at the build tree.
unset M4 AUTOM4TE AUTOCONF AUTOHEADER AUTORECONF AUTOSCAN AUTOUPDATE IFNAMES || true
unset AUTOM4TE_CFG AC_MACRODIR autom4te_perllibdir autom4te_buildauxdir trailer_m4 || true
unset ACLOCAL AUTOMAKE LIBTOOLIZE AUTOPOINT GTKDOCIZE INTLTOOLIZE || true
unset WARNINGS AUTOM4TE_DEBUG AUTOM4TE_NO_FATAL SIMPLE_BACKUP_SUFFIX || true
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL TESTSUITEFLAGS AUTOTEST_PATH || true
unset TEST_PARALLEL_AUTOTEST BASH_VERSION ZSH_VERSION || true
unset CC CFLAGS CPPFLAGS LDFLAGS LIBS CPP CXX CXXFLAGS CXXCPP F77 FFLAGS FC FCFLAGS || true
unset GOC GOFLAGS ERL ERLC ERLCFLAGS A68 A68FLAGS OBJC OBJCFLAGS OBJCXX OBJCXXFLAGS || true
unset PERL5LIB PERL5OPT PERLLIB ENV CDPATH COLUMNS LINES || true
# A variable on the command line of make is in the environment of what
# make starts.
if [ -n "$FLAGS" ]; then
  sh /sd/xfer/tools/make-check.sh autoconf "$S" check "PATH=$CP" "TESTSUITEFLAGS=$FLAGS"
else
  sh /sd/xfer/tools/make-check.sh autoconf "$S" check "PATH=$CP"
fi
# The suite's own lines: "<number>: <title> ok", and in the place of ok
# "skipped (<file>:<line>)", "FAILED (<file>:<line>)", "expected failure
# (<file>:<line>)" or "UNEXPECTED PASS".
# Each count on a line of its own: HP's sh does not parse a quoted
# parenthesis inside backquotes inside double quotes.
ok=$(grep -c -E '^ *[0-9]+: .* ok$' $log || true)
sk=$(grep -c -E '^ *[0-9]+: .* skipped \(' $log || true)
xf=$(grep -c -E '^ *[0-9]+: .* expected failure' $log || true)
fa=$(grep -c -E '^ *[0-9]+: .* FAILED \(' $log || true)
up=$(grep -c -E '^ *[0-9]+: .* UNEXPECTED PASS' $log || true)
echo "--- groups: ok $ok, skipped $sk, expected failures $xf, FAILED $fa, unexpected passes $up"
echo "--- failed and unexpected"
grep -E '^ *[0-9]+: .* (FAILED \(|UNEXPECTED PASS)' $log | cut -c1-150 | head -n 60
echo "--- skipped"
grep -E '^ *[0-9]+: .* skipped \(' $log | cut -c1-150 | head -n 80
# The suite's own log, with the output of every group that did not pass
# and the time each group took; kept under a name of this part.
part=`echo "$FLAGS" | sed 's/[^A-Za-z0-9]/_/g'`
if [ -f "$S/tests/testsuite.log" ]; then
  cp "$S/tests/testsuite.log" "/build/log/autoconf-testsuite${part:+-$part}.log"
  echo "--- the suite's log: /build/log/autoconf-testsuite${part:+-$part}.log"
fi
# The directory of the run is empty again when every program removed its
# own temporary files. Anything else in it is listed and stays.
rmdir "$D" || { echo "--- the run left files in $D:"; ls -la "$D"; }

#!/usr/bin/sh
# The parts of Universal Ctags 6.2.1's own tests that fit HP-UX 11.11, in
# the tree its depot was built from (build-uctags.sh leaves the tree and
# the two test programs utiltest and mini-geany in it). Run once, on
# 2026-12-26 as queue job 289, in 4 seconds: the eleven unit tests pass,
# mini-geany gives the expected text and counts 152 parsers, and the
# sixteen optscript files give the expected output and statuses.
#
# "make check" of the release is six targets (makefiles/testing.mak:8):
# tmain units tlib man-test check-genfile tutil. Three things of it run
# here, and none of them through upstream's harness:
#
# 1. tutil, as the makefile has it: ./utiltest -v, eleven unit tests of
#    libutil (file names, hash tables, strings; extra-cmds/utiltest.c:345).
#    The test frame, extra-cmds/acutest.h, forks once for each test and
#    waits for the child (acutest.h:1125); it starts no other program and
#    opens no file (its two open calls are for --xml-output and for
#    /proc/self/status on Linux). make gets UTILTEST_DEP= (the makefile's
#    own switch for "do not build first") and VG= (no valgrind).
# 2. tlib, by hand. The target runs misc/tlib, which is four lines around
#    ./mini-geany with "sed -i" and "diff -uN --strip-trailing-cr", and
#    HP's sed and diff have none of the three. The same is done here with
#    grep -v and cmp: mini-geany parses a C text it holds itself with
#    libctags.a, its output without the line that counts the parsers has
#    to be misc/mini-geany.expected, and the count has to be above 0.
# 3. Tmain/optscript.d, by hand. Its run.sh is written for the harness
#    (misc/units) and compares with "diff -ruN --strip-trailing-cr". Here:
#    optscript on each of the sixteen *.ps files, started in that
#    directory as run.sh does, standard output (and standard error too
#    for the two error-*.ps) against <name>.expected with cmp, and the
#    exit statuses against the list upstream expects of run.sh itself,
#    stdout-expected.txt ("arithmetic.ps...0" and so on; 1 for the two
#    error files). Nothing may come on standard error of the other
#    fourteen. The interpreter has no operator that opens a file.
#
# Left out, and why:
# - tmain and units, and with them fuzz, noise, chop, slap and roundtrip
#   (which reads what units leaves): all run misc/units, 3105 lines of
#   shell with "local" on 326 of them, which HP's sh does not have, and
#   with dd in its helpers (misc/units:1259, 1743-1757 and 2438-2440). The
#   makefile takes the other driver, misc/units.py, when configure found a
#   python, and this build gives it none. The host has a python3 3.8 and
#   nobody has tried the driver with it; it starts /bin/sh, sed and diff
#   on the test scripts, and those are written with the options of GNU
#   diff (Tmain/optscript.d/run.sh: diff -ruN --strip-trailing-cr). tmain
#   is where the tests of readtags and of the command line are; the smoke
#   test of the recipe covers a little of that ground, and no more.
# - tinst: misc/tinst ("local" again) looks at what "make install" puts
#   into a directory of the tree. The recipe installs by hand.
# - man-test: misc/man-test.py, python, runs the examples of the manual
#   pages.
# - check-genfile: "git diff" on generated files; the release is no git
#   tree.
#
# What was read before this was written, on the workstation (2026-12-25):
# no dd, no socket(), connect() or getaddrinfo(), no system(), popen() or
# exec, no /tmp and no TMPDIR in extra-cmds/utiltest.c, extra-cmds/acutest.h,
# main/mini-geany.c and the sixteen *.ps files. The greps below ask the
# tree the same again, and this script does not start a test program when
# one of them finds something: a tree that is not the release that was read.
#
# The two programs run by hand are started by recipes/uctags/run.pl, as in
# the smoke test: an environment made from nothing, HOME and TMPDIR in a
# directory of this run under /build/tmp, a time limit. utiltest is started
# by make, with HOME and TMPDIR exported to the same directory.
S=/build/src/universal-ctags-6.2.1
D=/build/tmp/uctags-suite-check
O=$S/Tmain/optscript.d
log=/build/log/uctags-check.log
st=/var/tmp/uctags-check-build.status
PERL=/opt/perl/bin/perl
RUN=/sd/xfer/recipes/uctags-run.pl
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
LANG=C
LC_ALL=C
export LANG LC_ALL
for x in utiltest mini-geany optscript; do
  if [ ! -x "$S/$x" ]; then
    echo "CHECK_FAIL:no built tree $S" > $st
    echo "no $S/$x: run build-uctags.sh first"
    exit 1
  fi
done
for f in "$S/Makefile" "$S/misc/mini-geany.expected" "$O/stdout-expected.txt" \
    "$RUN" /sd/xfer/tools/make-check.sh; do
  if [ ! -f "$f" ]; then
    echo "CHECK_FAIL:no $f" > $st
    echo "no $f"
    exit 1
  fi
done
if [ ! -x "$PERL" ]; then
  echo "CHECK_FAIL:no $PERL" > $st
  echo "no $PERL"
  exit 1
fi
# The questions. A file that matches is printed.
bad=0
if grep -l -E '(^|[^A-Za-z0-9_./-])dd +(if|of|bs|count|conv|seek|skip)=' \
    "$S"/extra-cmds/utiltest.c "$S"/extra-cmds/acutest.h \
    "$S"/main/mini-geany.c "$O"/*.ps; then
  echo "REFUSE: the files above start dd"
  bad=1
fi
if grep -l -E '(^|[^A-Za-z0-9_])(socket|connect|gethostbyname|getaddrinfo|sendto) *\(' \
    "$S"/extra-cmds/utiltest.c "$S"/extra-cmds/acutest.h \
    "$S"/main/mini-geany.c; then
  echo "REFUSE: the files above open a network connection"
  bad=1
fi
if grep -l -E '(^|[^A-Za-z0-9_])(system|popen|execl|execle|execlp|execv|execve|execvp) *\(|"/tmp|/tmp/[a-zA-Z]|TMPDIR' \
    "$S"/extra-cmds/utiltest.c "$S"/extra-cmds/acutest.h \
    "$S"/main/mini-geany.c "$O"/*.ps; then
  echo "REFUSE: the files above start a program or name /tmp"
  bad=1
fi
if [ "$bad" != 0 ]; then
  echo "CHECK_FAIL:the tree is not the release that was read" > $st
  exit 1
fi
nps=$(ls "$O"/*.ps | wc -l | tr -d ' ')
if [ "$nps" != 16 ]; then
  echo "CHECK_FAIL:$nps files Tmain/optscript.d/*.ps, not 16" > $st
  echo "$nps files $O/*.ps, not the 16 that were read"
  exit 1
fi
# A directory of the run: HOME and TMPDIR of the three programs, and the
# files this script compares.
if [ -d "$D" ]; then
  mv "$D" "$D.old.$$"
fi
mkdir -p "$D" || { echo "CHECK_FAIL:no directory $D" > $st; exit 1; }
HOME=$D
TMPDIR=$D
export HOME TMPDIR
unset XDG_CONFIG_HOME CTAGS ETAGS VG MAKEFLAGS MFLAGS || true
ulimit -c 0
fail=0

# 1. tutil. make-check.sh writes the log and the status of make.
sh /sd/xfer/tools/make-check.sh uctags "$S" tutil UTILTEST_DEP= VG=
mrc=$(sed -n 's/^CHECK_DONE://p' $st)
echo "--- tutil"
grep -n -E '^Test |Count of|All unit tests have passed|unit tests (has|have) failed' "$log" | cut -c1-160 | head -n 40
if [ "$mrc" = 0 ] && grep 'All unit tests have passed' "$log" > /dev/null; then
  echo "tutil: OK"
else
  echo "tutil: FAILED (make ended with status $mrc)"
  fail=1
fi

# 2. tlib by hand.
echo "=== tlib by hand: mini-geany, start $(date) ===" >> "$log"
rc=0
"$PERL" "$RUN" 120 "$D" "$D" "$S/mini-geany" > "$D/mini-geany.actual" 2> "$D/mini-geany.err" || rc=$?
cat "$D/mini-geany.actual" "$D/mini-geany.err" >> "$log"
echo "=== mini-geany: exit $rc ===" >> "$log"
n=$(sed -n 's/^The total number of parsers is: \([0-9]*\)$/\1/p' "$D/mini-geany.actual")
grep -v '^The total number of parsers is: [0-9]*$' "$D/mini-geany.actual" > "$D/mini-geany.body"
echo "--- tlib"
if [ "$rc" = 0 ] && [ -n "$n" ] && [ "$n" -gt 0 ] && [ ! -s "$D/mini-geany.err" ] &&
    cmp -s "$D/mini-geany.body" "$S/misc/mini-geany.expected"; then
  echo "mini-geany: OK ($n parsers)"
else
  echo "mini-geany: FAILED (exit $rc, parsers [$n]); expected on the left, got on the right"
  diff "$S/misc/mini-geany.expected" "$D/mini-geany.body" | head -n 40
  head -n 10 "$D/mini-geany.err"
  fail=1
fi

# 3. Tmain/optscript.d by hand.
echo "=== Tmain/optscript.d by hand, start $(date) ===" >> "$log"
cp /dev/null "$D/optscript.status"
nbad=0
nrun=0
for i in "$O"/*.ps; do
  b=$(basename "$i" .ps)
  rc=0
  cp /dev/null "$D/optscript.err"
  case "$b" in
    error-*)
      "$PERL" "$RUN" 60 "$O" "$D" "$S/optscript" "$b.ps" > "$D/optscript.out" 2>&1 || rc=$? ;;
    *)
      "$PERL" "$RUN" 60 "$O" "$D" "$S/optscript" "$b.ps" > "$D/optscript.out" 2> "$D/optscript.err" || rc=$? ;;
  esac
  nrun=$((nrun + 1))
  echo "$b.ps...$rc" >> "$D/optscript.status"
  if cmp -s "$D/optscript.out" "$O/$b.expected" && [ ! -s "$D/optscript.err" ]; then
    echo "$b.ps: exit $rc, output as expected" >> "$log"
  else
    nbad=$((nbad + 1))
    echo "$b.ps: exit $rc, output NOT as expected; expected on the left, got on the right" >> "$log"
    diff "$O/$b.expected" "$D/optscript.out" >> "$log" 2>&1
    cat "$D/optscript.err" >> "$log"
    echo "optscript $b.ps: output not as expected (exit $rc)"
  fi
done
echo "--- optscript"
if [ "$nbad" = 0 ] && [ "$nrun" = 16 ] && cmp -s "$D/optscript.status" "$O/stdout-expected.txt"; then
  echo "optscript: OK ($nrun files)"
else
  echo "optscript: FAILED ($nbad of $nrun files differ); statuses expected on the left, got on the right"
  diff "$O/stdout-expected.txt" "$D/optscript.status" | head -n 40
  fail=1
fi

# The directory of the run: its files by name, then rmdir. Anything else
# in it is a file nobody expected, and is listed.
for f in mini-geany.actual mini-geany.err mini-geany.body optscript.out \
    optscript.err optscript.status; do
  rm -f "${D:?}/$f"
done
rmdir "$D" || { echo "--- the run left files in $D:"; ls -la "$D"; fail=1; }
if [ "$fail" = 0 ]; then
  echo "CHECK_DONE:0" > $st
else
  echo "CHECK_DONE:1" > $st
fi

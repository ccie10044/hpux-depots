#!/usr/bin/sh
# The regression suite of mandoc 1.14.6: regress/regress.pl, run in the tree
# the depot was built from. The mandoc tested is the one of the staged depot.
# A failing test does not fail this script: the result is the summary here
# and the log in /build/log/mandoc-check.log.
#
# The suite runs as root. tools/suite-scan.sh found no test file that names a
# device, a system directory or /tmp: regress.pl runs ../mandoc and ../man on
# the pages under regress/, writes each output beside its page, compares it
# with the expected file there, and removes the outputs that matched.
#
# regress.pl compares with "diff -au" or "diff -u". HP's diff has neither, so
# the GNU diff of the diffutils depot is first on PATH for this run, from its
# stage when it is not installed. Without one the script stops and says so.
# The script needs Perl 5.10 or newer; HP's /usr/bin/perl is 5.6.1.
name=mandoc-check
log=/build/log/$name.log
st=/var/tmp/$name-build.status
S=/build/src/mandoc-1.14.6
M=/build/pkg/mandoc-1.14.6/opt/mandoc/bin/mandoc
W=/build/tmp/mandoc-suite
GDIFF=/build/pkg/diffutils-3.12/opt/diffutils/bin/diff
[ -x "$GDIFF" ] || GDIFF=/opt/diffutils/bin/diff
[ -x "$GDIFF" ] || { echo "CHECK_FAIL:no GNU diff in the diffutils stage or in /opt/diffutils" > $st; exit 1; }
[ -x "$M" ] || { echo "CHECK_FAIL:no $M" > $st; exit 1; }
cmp "$S/mandoc" "$M" || { echo "CHECK_FAIL:the staged mandoc is not the one in $S" > $st; exit 1; }
# Keep the log and the scratch directory of the run before this one.
[ ! -f "$log" ] || mv "$log" "$log.prev"
[ ! -d "$W" ] || mv "$W" "$W.old.$$"
mkdir -p "$W/bin" || { echo "CHECK_FAIL:cannot make $W" > $st; exit 1; }
ln -s "$GDIFF" "$W/bin/diff"
PATH="$W/bin:/opt/perl/bin:/usr/local/pa20_32/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset ENV SHLIB_PATH MANPATH MANPAGER PAGER || true
# A mandoc that stops at an assertion leaves no core file in the tree.
ulimit -c 0
cd "$S/regress" || { echo "CHECK_FAIL:no tree $S/regress" > $st; exit 1; }
echo "=== $name: regress.pl in $S/regress, start `date` ==="
echo "--- diff is `diff --version | head -n 1`; perl is `perl -e 'print $]'`"
perl ./regress.pl < /dev/null > "$log" 2>&1
rc=$?
echo "=== $name: exit $rc at `date` ==="
echo "--- the summary regress.pl printed"
grep -E "^(Number of|Total |Failed |No |[0-9]+ )" "$log" | cut -c1-160 | head -n 30
echo "--- FAILED lines by kind"
grep "^FAILED: " "$log" | sed 's/^FAILED: [^ ]* //' | sort | uniq -c | cut -c1-100 | head -n 30
echo "--- the end of the log"
tail -n 8 "$log" | cut -c1-200
echo "CHECK_DONE:$rc" > $st

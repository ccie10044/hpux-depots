#!/usr/bin/sh
# Run a package's own test suite in its build tree on the build host and print
# a short summary. A failing test does not fail this script: the result is the
# summary here and the full log in /build/log/<name>-check.log. Nothing is
# installed, and the script itself writes only that log and a status file.
#   make-check.sh <name> <srcdir> [<target> [extra make arguments]]
# <target> is "check" when left out. perl and OpenSSL call theirs "test",
# bash calls it "tests".
# A --version line proves little: on 2026-12-23 three depots that printed
# theirs were broken, and it was this run that showed it.
name=$1
src=$2
target=${3:-check}
[ $# -lt 3 ] || shift
shift 2
# bash is on the path because gnulib's test driver looks for a shell with
# "local", which HP sh does not have.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/usr/local/bin"
export PATH
unset SHLIB_PATH || true
log=/build/log/$name-check.log
st=/var/tmp/$name-check-build.status
# Keep the log of the run before this one.
[ ! -f "$log" ] || mv "$log" "$log.prev"
cd "$src" || { echo "CHECK_FAIL:no tree $src" > $st; exit 1; }
echo "=== $name: make $target in $src, start `date` ==="
/opt/gmake/bin/make -k "$target" "$@" < /dev/null > "$log" 2>&1
rc=$?
echo "=== $name: make $target exit $rc at `date` ==="
echo "--- automake summaries"
grep -E "^# (TOTAL|PASS|SKIP|XFAIL|FAIL|XPASS|ERROR): " "$log" | tr -s ' ' | tr '\n' ' '
echo
echo "--- other summaries"
grep -E "tests (were|behaved)|test (was|behaved)|failed unexpectedly|were successful|successful test script|All tests successful|All [0-9]* tests|Failed [0-9]+ tests? out of|Result: (PASS|FAIL|NOTESTS)|tests run, [0-9]+ errors|^Files=[0-9]+, Tests=[0-9]+|[0-9]+ (passed|failed|skipped|missing)|^ERROR: [0-9]|overall result" "$log" | tail -8 | cut -c1-160
echo "--- not passing"
grep -E "^(FAIL|ERROR|XPASS):|^ *[0-9]+: .* FAILED|^not ok " "$log" | cut -c1-150 | head -60
echo "--- last lines"
grep -v "^$" "$log" | tail -4 | cut -c1-160
echo "CHECK_DONE:$rc" > $st

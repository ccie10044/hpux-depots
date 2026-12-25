#!/usr/bin/sh
# Run gnulib's own tests in a build tree where "make check" stopped before the
# first of them. automake builds every test program and only then runs the
# tests, and on 11.11 two of the programs do not compile: test-math-h (HP's
# NAN, INFINITY and HUGE_VAL are not constant expressions) and
# test-sys_select-h (no suseconds_t). This builds what builds, runs the tests
# whose program is there, and names the ones it left out.
#   gnulib-check.sh <name> <srcdir> [<subdir>]
# gnulib's tests are in <srcdir>/gnulib-tests in most packages; GNU m4 keeps
# them in "tests", which is then the third argument.
# The full output is /build/log/<name>-gnulib-check.log, and the result is in
# /var/tmp/<name>-gnulib-check-build.status.
name=$1
src=$2
sub=${3:-gnulib-tests}
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/usr/local/bin"
export PATH
MAKE=/opt/gmake/bin/make
log=/build/log/$name-gnulib-check.log
st=/var/tmp/$name-gnulib-check-build.status
cd "$src/$sub" || { echo "CHECK_FAIL:no tree $src/$sub" > $st; exit 1; }
[ ! -f "$log" ] || mv "$log" "$log.prev"
# The value of a make variable.
pv() {
	echo 'print-var: ; @echo $($(V))' | $MAKE -s -f Makefile -f - print-var V=$1
}
echo "=== $name: gnulib tests in $src/$sub, start `date` ==="
$MAKE -k `pv check_LIBRARIES` `pv check_PROGRAMS` < /dev/null > "$log" 2>&1
run=
out=
for t in `pv TESTS`; do
	if [ -f "$t" ]; then run="$run $t"; else out="$out $t"; fi
done
# check-TESTS depends on every test program, so it gets the list of the ones
# that were built.
built=
for t in `pv check_PROGRAMS`; do
	[ ! -f "$t" ] || built="$built $t"
done
if [ -z "$run" ]; then
	echo "--- left out, program not built:$out"
	echo "CHECK_FAIL:no test program was built" > $st
	exit 1
fi
rm -f test-suite.log
$MAKE -k check-TESTS TESTS="$run" check_PROGRAMS="$built" < /dev/null >> "$log" 2>&1
rc=$?
echo "=== $name: gnulib tests exit $rc at `date` ==="
echo "--- summary"
grep -E "^# (TOTAL|PASS|SKIP|XFAIL|FAIL|XPASS|ERROR):" test-suite.log 2>/dev/null | tr '\n' ' '
echo
echo "--- left out, program not built:$out"
echo "--- not passing"
grep -E "^(FAIL|ERROR|XPASS):" "$log" | sort -u | cut -c1-120
echo "CHECK_DONE:$rc" > $st
exit $rc

#!/usr/bin/sh
# The test suite of GNU datamash 1.9, against the staged programs of
# recipes/datamash/build.sh: its perl scripts, without its shell scripts.
# Run as root on ama-hpux00 after build.sh, as the other suites are:
#   sh /sd/xfer/recipes/datamash-check.sh
# Nothing is installed. The log is /build/log/datamash-check.log, the result
# /var/tmp/datamash-check-build.status, and a failing test does not fail this
# script (as with tools/make-check.sh).
#
# "make check" is not used. TESTS in Makefile.am has 30 scripts. These seven
# are shell scripts and must not run here:
#   datamash-rand.sh datamash-strbin.sh datamash-sort-errors.sh
#   datamash-io-errors.sh datamash-io-errors-cheap.sh datamash-valgrind.sh
#       load tests/init.sh, which removes its directory with everything
#       below it and starts dd when "mktemp -d" does not work, as HP's does
#       not. datamash-io-errors.sh besides makes and mounts a file system,
#       datamash-io-errors-cheap.sh writes to /dev/full, which does not
#       exist here, and datamash-valgrind.sh wants valgrind.
#   datamash-show-env.sh
#       prints the environment and tests nothing.
# The other 23 are perl scripts on tests/Coreutils.pm. They write small files
# in a directory of their own, start datamash or decorate through sh, compare
# with "diff -c", and remove the files by name. No device but /dev/null, no
# /tmp, no dd, no network. The directory comes from tests/CuTmpdir.pm, whose
# File::Temp removes it with everything below it: datamash-CuTmpdir.pm takes
# its place and removes files by name and the empty directory.
#
# Each script runs through datamash-run.pl with a time limit. The status
# 77 is a skip (datamash-i18n-de.pl without a de_DE.utf8 locale).
#
# "sort" on the path of the scripts is gsort of the coreutils depot (a link
# in the scratch directory): four of them ask whether "sort -s" works and
# leave tests out when it does not, as with HP's. datamash itself starts
# gsort by its full path.
#
# hpux.patch changes no answer the perl scripts ask for: the test of the
# format %a is commented out upstream, and strbin is tested by the shell
# script only.
VER=1.9
SRC=/build/src/datamash-$VER
P=/build/pkg/datamash-$VER/opt/datamash
R=/sd/xfer/recipes
RUN=$R/datamash-run.pl
PERL=/opt/perl/bin/perl
LOG=/build/log/datamash-check.log
ST=/var/tmp/datamash-check-build.status
T=/build/tmp/datamash-suite-check.$$
PATH="/opt/perl/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022
for f in "$P/bin/datamash" "$P/bin/decorate" "$PERL" /usr/bin/diff \
    /opt/coreutils/bin/gsort; do
  if [ ! -x "$f" ]; then
    echo "CHECK_FAIL:no $f" > "$ST"
    echo "datamash-check: no $f (run build-datamash.sh first)"
    exit 1
  fi
done
for f in "$SRC/tests/Coreutils.pm" "$SRC/tests/CuSkip.pm" "$RUN" $R/datamash-CuTmpdir.pm; do
  if [ ! -f "$f" ]; then
    echo "CHECK_FAIL:no $f" > "$ST"
    echo "datamash-check: no $f"
    exit 1
  fi
done
mkdir -p "$T/home" "$T/bin" "$T/perl-modules" "$T/work" ||
  { echo "CHECK_FAIL:mkdir $T" > "$ST"; exit 1; }
cp $R/datamash-CuTmpdir.pm "$T/perl-modules/CuTmpdir.pm" ||
  { echo "CHECK_FAIL:cp datamash-CuTmpdir.pm" > "$ST"; exit 1; }
ln -s /opt/coreutils/bin/gsort "$T/bin/sort" ||
  { echo "CHECK_FAIL:ln $T/bin/sort" > "$ST"; exit 1; }
cd "$T/work" || { echo "CHECK_FAIL:cd $T/work" > "$ST"; exit 1; }
ulimit -c 0
[ ! -f "$LOG" ] || mv "$LOG" "$LOG.prev"
# The module that is loaded has to be ours: with upstream's a directory
# would be removed with everything below it.
got=$("$PERL" "$RUN" 60 "$T/work" "$T/home" "PERL5LIB=$T/perl-modules:$SRC/tests" \
  "$PERL" -e 'require CuTmpdir; print $INC{"CuTmpdir.pm"}, "\n"' < /dev/null 2>&1)
if [ "$got" != "$T/perl-modules/CuTmpdir.pm" ]; then
  echo "CHECK_FAIL:CuTmpdir.pm is $got" > "$ST"
  echo "datamash-check: perl loads CuTmpdir.pm from [$got]; the suite is not run"
  exit 1
fi

pass=0
skip=0
fail=0
bad=
echo "=== datamash: 23 scripts of $SRC/tests, start $(date) ==="
# The order of TESTS in Makefile.am.
for t in datamash-tests datamash-tests-deprecated datamash-tests-2 \
    datamash-tests-2-deprecated datamash-parser datamash-error-msgs \
    datamash-md5 datamash-sha datamash-rand datamash-stats \
    datamash-transpose datamash-crosstab datamash-check \
    datamash-pair-tests datamash-check-tabular datamash-output-format \
    datamash-i18n-de datamash-sort-header datamash-sort-header-deprecated \
    datamash-vnlog decorate-tests decorate-errors decorate-sort-tests; do
  echo "=== $t: $(date)" >> "$LOG"
  # Descriptor 9 is where tests/CuSkip.pm says why it skips.
  "$PERL" "$RUN" 1800 "$T/work" "$T/home" \
    "PATH=$P/bin:$T/bin:/opt/perl/bin:/usr/bin" \
    "PERL5LIB=$T/perl-modules:$SRC/tests" "top_srcdir=$SRC" "srcdir=$SRC" \
    "test_dir=$SRC/tests" DATAMASH=datamash DECORATE=decorate \
    "$PERL" "$SRC/tests/$t.pl" < /dev/null >> "$LOG" 2>&1 9>&1
  rc=$?
  case $rc in
  0) pass=$((pass + 1)); echo "PASS: $t" >> "$LOG" ;;
  77) skip=$((skip + 1)); echo "SKIP: $t"; echo "SKIP: $t" >> "$LOG" ;;
  *) fail=$((fail + 1)); bad="$bad $t"; echo "FAIL: $t (exit $rc)"; echo "FAIL: $t (exit $rc)" >> "$LOG" ;;
  esac
done
echo "=== datamash: $pass passed, $skip skipped, $fail failed of 23, $(date) ==="
[ -z "$bad" ] || echo "failed:$bad"
# The single tests inside the scripts that failed, sixty at most.
echo "--- not passing"
grep -E ': test [^ ]+ failed|: test [^ ]+: |^run.pl: ' "$LOG" | cut -c1-160 | head -n 60
echo "CHECK_DONE:$fail" > "$ST"

# The scratch directory goes by name. What a script left stays, listed.
rm -f "${T:?}/perl-modules/CuTmpdir.pm" "${T:?}/bin/sort"
cd /build/tmp
rmdir "$T/perl-modules" "$T/bin" "$T/work" "$T/home" "$T" ||
  { echo "left in $T:"; ls -lR "$T"; }

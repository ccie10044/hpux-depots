#!/usr/bin/sh
# Four unit tests of Monitoring Plugins 3.0.3, in the tree its depot was built
# from: test_utils (thresholds and ranges), test_tcp (the comparison of an
# answer), test_base64 and test_generic_output (the text and the numbers of
# lib/output.c). They read and write no file, start no program and open no
# socket. tap/tap.c of the archive counts the results.
#
# Left out: test_cmd (starts /bin/echo and /bin/sh), test_ini1, test_ini3 and
# test_opts1 to 3 (.ini files by relative names and NAGIOS_CONFIG_PATH), the
# tests under plugins/tests (files in var/, and perl servers for the .t
# files), and plugins/t, plugins-root/t and plugins-scripts/t, which ask
# servers on the network.
#
# Run it after build.sh, whose tree and libraries it uses. The status goes to
# /var/tmp/monplugins-check-build.status.
S=/build/src/monitoring-plugins-3.0.3
K=/build/src/monplugins-compat
C99=/build/src/monplugins-hpuxc99
R=/sd/xfer/recipes
CC=/opt/gcc95/bin/gcc
PERL=/opt/perl/bin/perl
T=/build/tmp/monplugins-unit-tests.$$
st=/var/tmp/monplugins-check-build.status
TESTS="test_utils test_tcp test_base64 test_generic_output"
fail() {
  echo "$1"
  echo "CHECK_FAIL:$1" > $st
  exit 1
}
PATH=/usr/local/pa20_32/bin:/usr/bin:/usr/sbin:/sbin
export PATH
for f in $S/config.h $S/tap/tap.c $S/lib/libmonitoringplug.a $S/gl/libgnu.a \
    $K/hpux-compat.h $K/libmpcompat.a $C99/hpuxc99.h $C99/libhpuxc99.a $R/monplugins-run.pl; do
  [ -f $f ] || fail "no $f: run the recipe first"
done
mkdir -p $T/home || fail "no directory $T"
cd $T || fail "no directory $T"
ulimit -c 0
INC="-include $C99/hpuxc99.h -include $K/hpux-compat.h -D_PSTAT64 -DHAVE_CONFIG_H -I$S -I$S/lib -I$S/gl -I$S/plugins -I$S/tap"
$CC -O2 $INC -include $S/config.h -c -o tap.o $S/tap/tap.c || fail "tap/tap.c does not compile"
bad=0
for t in $TESTS; do
  $CC -O2 $INC '-DNP_STATE_DIR_PREFIX="/var/opt/monplugins"' -o $t $S/lib/tests/$t.c tap.o \
    $S/lib/libmonitoringplug.a $S/gl/libgnu.a -L$C99 -L$K -lmpcompat -lhpuxc99 -lm || fail "$t does not compile or link"
  rc=0
  $PERL $R/monplugins-run.pl 120 $T $T/home $T/$t > $t.txt 2> $t.err || rc=$?
  plan=$(sed -n 's/^1\.\.\([0-9][0-9]*\)$/\1/p' $t.txt)
  good=$(grep -c '^ok ' $t.txt)
  echo "$t: exit $rc, planned [$plan], ok $good"
  if [ "$rc" != 0 ] || [ -z "$plan" ] || [ "$plan" != "$good" ]; then
    grep -v '^ok ' $t.txt | head -n 40
    head -n 40 $t.err
    bad=$((bad + 1))
  fi
done
if [ $bad = 0 ]; then
  rm -f "${T:?}/tap.o"
  for t in $TESTS; do
    rm -f "${T:?}/$t" "${T:?}/$t.txt" "${T:?}/$t.err"
  done
  cd /build/tmp
  rmdir $T/home $T || fail "the tests left files in $T"
fi
echo "CHECK_DONE:$bad" > $st

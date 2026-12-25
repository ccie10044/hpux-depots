#!/usr/bin/sh
# The test suite of GNU libiconv, in the tree its depot was built from: every
# table of every encoding, converted both ways and compared.
#
# tests/check-ebcdic begins with "set -e" and "unset ICONV_EBCDIC_ZOS_UNIX".
# HP sh gives status 1 to unset of a variable that is not set, so the script
# ends at that line and make stops the suite with five tests not run. Here
# make runs with -i, which goes on past a failed line and marks it
# "(ignored)". The test that HP sh cut short is then run once more with the
# variable set before it starts, so that its unset succeeds and the script
# does what it was written to do.
# CHECK_DONE:0 means: that one line failed and no other, and the second run
# of the test passed.
T=/build/src/libiconv-1.19.1
log=/build/log/libiconv-check.log
st=/var/tmp/libiconv-check-build.status
sh /sd/xfer/tools/make-check.sh libiconv $T check -i
echo "--- test lines run"
echo "check-stateless `grep -c 'check-stateless ' $log`, check-stateful `grep -c 'check-stateful ' $log`, check-translit `grep -c 'check-translit ' $log`"
n=`grep -c "Error [0-9]* (ignored)" $log`
echo "--- lines that failed: $n"
ok=1
[ "$n" = 1 ] || ok=0
for l in `grep -n "Error [0-9]* (ignored)" $log | cut -d: -f1`; do
  b=`expr $l - 1`
  cmd=`sed -n "${b}p" $log | cut -c1-120`
  echo "$cmd"
  case "$cmd" in
    *check-ebcdic*) ;;
    *) ok=0 ;;
  esac
done
cd $T/tests || { echo "CHECK_DONE:1" > $st; exit 1; }
ICONV_EBCDIC_ZOS_UNIX=1 sh ./check-ebcdic 'hpux11.11'
e=$?
echo "--- check-ebcdic with the variable set before it starts: exit $e"
[ "$e" = 0 ] || ok=0
if [ "$ok" = 1 ]; then
  echo "CHECK_DONE:0" > $st
else
  echo "CHECK_DONE:1" > $st
fi

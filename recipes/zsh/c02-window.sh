#!/usr/bin/sh
# How long zsh's C02cond takes from the touch of $zlnfs in its setup to the
# touch of $newnewnew. File times on 11.11 are whole seconds, and the script
# has no sleep between the two, so its -nt and -ot tests fail when both fall
# in one clock second. That is the test, not zsh: touch two files together
# and neither is newer. Run as root on ama-hpux00 after test.sh, which leaves
# GNU diff and a sleep that takes a fraction in /build/tmp/zsh-test-bin.
#   sh c02-window.sh [<runs>]
# Each run prints the two times and how many of the two tests failed.
B=/build/tmp/zsh-test-bin
PATH="$B:/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/usr/local/bin"
export PATH
unset SHLIB_PATH || true
ZTST_continue=1
export ZTST_continue
cd /build/src/zsh-5.9.3/Test || exit 2
sed -n '31p;146p' C02cond.ztst
awk 'NR==31 {print; print "  zmodload zsh/datetime; print -ru $ZTST_fd \"T prep $EPOCHREALTIME\""; next}
     NR==146 {print "  print -ru $ZTST_fd \"T touch $EPOCHREALTIME\""}
     {print}' C02cond.ztst > C02window.ztst
i=0
while [ $i -lt ${1:-3} ]; do
  i=`expr $i + 1`
  /opt/gmake/bin/make TESTNUM=C02window check < /dev/null 2>&1 | awk '
    $1 == "T" && $2 == "prep" {p = $3}
    $1 == "T" && $2 == "touch" {t = $3}
    /Was testing: -[no]t cond/ {f++}
    /all tests successful|test failed/ {r = $0}
    END {printf "setup %.2f, touch %.2f: %.2f s apart, same second: %s, -nt/-ot failures: %d\n", p, t, t - p, (int(p) == int(t)) ? "yes" : "no", f}'
done
rm -f C02window.ztst

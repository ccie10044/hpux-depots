#!/usr/bin/sh
# The test suite of dos2unix 7.5.8, run in the build tree. Its tests start
# ../dos2unix and the other three; this script first makes sure that those
# are the files of the staged depot. A failing test does not fail this
# script: the result is the summary here and the log in
# /build/log/dos2unix-check.log.
#
# The suite's Makefile picks C.UTF-8 or en_US.UTF-8 for the UTF-16 tests when
# "locale -a" has a name that matches without the dash and the case. HP-UX
# has C.utf8, and setlocale() does not take the other spelling, so the name
# is given here as the system spells it.
name=dos2unix-check
log=/build/log/dos2unix-check.log
S=/build/src/dos2unix-7.5.8
B=/build/pkg/dos2unix-7.5.8/opt/dos2unix/bin
PATH="/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset LANG LC_ALL LC_CTYPE LC_COLLATE LC_MESSAGES LC_MONETARY LC_NUMERIC LC_TIME || true
for p in dos2unix unix2dos; do
  cmp "$S/$p" "$B/$p" ||
    { echo "CHECK_FAIL:$S/$p is not the program of the depot" > /var/tmp/$name-build.status; exit 1; }
done
# Keep the log of the run before this one.
[ ! -f "$log" ] || mv "$log" "$log.prev"
cd "$S/test" || { echo "CHECK_FAIL:no tree $S/test" > /var/tmp/$name-build.status; exit 1; }
echo "=== $name: make test in $S/test, start `date` ==="
/opt/gmake/bin/make test UCS=1 D2U_UTF8_LOCALE=en_US.utf8 > "$log" 2>&1
rc=$?
echo "=== $name: exit $rc at `date` ==="
echo "--- test lines: ok `grep -c '^ok ' "$log"`, not ok `grep -c '^not ok ' "$log"`"
grep '^not ok ' "$log" | cut -c1-160 | head -n 60
echo "--- the end of the log"
tail -n 24 "$log" | cut -c1-200
# Three groups of tests cannot pass on 11.11, and each is looked at here.
# misc.t 20 pipes "dos2unix -ic0" into "xargs -0", and HP's xargs has no -0.
# What the program wrote is counted instead: -ic prints the name of each file
# that would be converted (dos_bin.txt is binary and is not one), and -ic0
# has to write one NUL after each of those names.
nul=`../dos2unix -ic0 dos*.txt | tr -cd '\000' | wc -c | tr -d ' '`
names=`../dos2unix -ic dos*.txt | wc -l | tr -d ' '`
xa=`echo x | xargs -0 echo 2>&1 | head -n 1`
echo "--- -ic0: $nul NUL bytes for the $names names that -ic prints; xargs -0 says: $xa"
# gb18030.t and utf16_gb.t set LC_ALL to zh_CN.GB18030. 11.11 spells the
# locale zh_CN.gb18030 and setlocale() takes no other spelling, so the two
# files are run once more with the name as the system has it.
# utf16.t and utf16_gb.t convert utf16le.txt and utf16be.txt, which hold
# characters above U+FFFF from line 3 on. The locales of 11.11 end at U+FFFF,
# and dos2unix skips a file that it cannot convert whole.
if locale -a | grep -x 'zh_CN.gb18030' > /dev/null; then
  for t in gb18030 utf16_gb; do
    sed 's/zh_CN\.GB18030/zh_CN.gb18030/' $t.t > $t-hpux.t
  done
  D2U_UTF8_LOCALE=en_US.utf8 prove -v gb18030-hpux.t utf16_gb-hpux.t > "$log.gb" 2>&1
  echo "--- gb18030.t and utf16_gb.t with the locale spelled zh_CN.gb18030: exit $?"
  grep -E '^(not ok|ok) |conversion error' "$log.gb" | cut -c1-150
else
  echo "--- no zh_CN.gb18030 locale on this system"
fi
echo "CHECK_DONE:$rc" > /var/tmp/$name-build.status

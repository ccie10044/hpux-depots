#!/usr/bin/sh
# The test suite of less 710, in the tree its depot was built from. "make
# check" builds less once more as less_t (LESSTEST=1), builds lesstest and
# lt_screen in lesstest/, and has lesstest/runtest, a perl script, replay the
# 19 recorded sessions of lesstest/lt and compare every screen.
#
# lesstest needs two things that 11.11 does not have, and both are made here:
# - <termcap.h>. The termcap functions are in the curses library; the header
#   written here holds the six declarations of HP's <term.h>. It reaches the
#   compiler through C_INCLUDE_PATH.
# - strndup(), which lesstest/parse.c calls.
# lesstest is built here, before "make check", because its Makefile takes the
# extra object only from a LIBS that the Makefile of less does not pass down:
# that one hands its own CC, CFLAGS and LIBS to the Makefile below it. "make
# check" then finds lesstest up to date and runs the sessions.
#
# Two sessions cannot pass on 11.11, and each is looked at after the run:
# - chinese1 and utf8-2.txt set LANG=C and LC_CTYPE=en_US.UTF-8 and search
#   with "." in the pattern. HP's regexec() takes a multibyte character for
#   one character only when LC_COLLATE names a multibyte locale; LC_CTYPE
#   alone leaves "." matching one byte, and the highlighted match is shorter
#   than the recorded one. Both are run once more with LANG and LC_CTYPE set
#   to en_US.utf8, the name the system has for that locale.
# - utf8-2.txt then goes on to step 156 of 303, a search for "E....", where
#   the text has U+1F433. The utf8 locales of 11.11 end at U+FFFF, so
#   regexec() counts the four bytes of that character as four characters.
# A session that fails leaves its less_t and lt_screen running under init.
# The ones this run left are stopped at the end, by process id.
S=/build/src/less-710
I=/build/stage/less-check-include
st=/var/tmp/less-check-build.status
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
leftover() {
  UNIX95= ps -e -o pid,ppid,args | awk -v a="$S/less_t --tty" '$2 == 1 && index($0, a) { print $1 }'
}
mkdir -p $I || { echo "CHECK_FAIL:cannot make $I" > $st; exit 1; }
cat > $I/termcap.h << 'EOH'
/* HP-UX 11.11: the termcap functions, as <term.h> declares them. */
extern int tgetent(char *, char *);
extern int tgetflag(char *);
extern int tgetnum(char *);
extern char *tgetstr(char *, char **);
extern char *tgoto(char *, int, int);
extern int tputs(const char *, int, int (*)(int));
EOH
cat > $I/strndup.c << 'EOH'
#include <stdlib.h>
#include <string.h>
/* The 11.11 libc has no strndup(). */
char *strndup(const char *s, size_t n)
{
	size_t l = 0;
	char *p;
	while (l < n && s[l] != '\0')
		l++;
	p = malloc(l + 1);
	if (p != NULL) {
		memcpy(p, s, l);
		p[l] = '\0';
	}
	return p;
}
EOH
C_INCLUDE_PATH=$I
export C_INCLUDE_PATH
cd $S || { echo "CHECK_FAIL:no tree $S" > $st; exit 1; }
# The compiler and the flags less itself was built with.
TCC=`sed -n 's/^CC = //p' Makefile`
TCFLAGS=`sed -n 's/^CFLAGS = //p' Makefile`
[ -n "$TCC" ] || { echo "CHECK_FAIL:no CC in $S/Makefile" > $st; exit 1; }
$TCC $TCFLAGS -c -o $I/strndup.o $I/strndup.c ||
  { echo "CHECK_FAIL:strndup.c did not compile" > $st; exit 1; }
cd $S/lesstest || { echo "CHECK_FAIL:no $S/lesstest" > $st; exit 1; }
/opt/gmake/bin/make CC="$TCC" CFLAGS="$TCFLAGS" LIBS=$I/strndup.o > /build/log/less-check-lesstest.log 2>&1 ||
  { tail -n 12 /build/log/less-check-lesstest.log | cut -c1-200; echo "CHECK_FAIL:lesstest did not build" > $st; exit 1; }
before=`leftover | tr '\n' ' '`
sh /sd/xfer/tools/make-check.sh less $S
log=/build/log/less-check.log
echo "--- sessions"
grep -E "^(RAN|FAIL:) " $log | cut -c1-120
# The two sessions once more, in a locale that LC_COLLATE has too.
cd $S/lesstest || exit 1
for t in chinese1 utf8-2.txt; do
  grep "^FAIL: $t " $log > /dev/null || continue
  perl -pe 's/^E "LC_CTYPE" "en_US\.UTF-8"$/E "LC_CTYPE" "en_US.utf8"/; s/^E "LANG" "C"$/E "LANG" "en_US.utf8"/' lt/$t.lt > $I/$t-hpux.lt
  k=`grep -c -E '^E "(LANG|LC_CTYPE)" "en_US.utf8"' $I/$t-hpux.lt`
  if [ "$k" != 2 ]; then
    echo "--- $t: the LANG and LC_CTYPE lines are not the ones expected"
    continue
  fi
  ./lesstest -s ./lt_screen -t $I/$t-hpux.lt $S/less_t > $log.$t 2>&1
  rc=$?
  # HP sh does not parse a quoted pattern inside `...` inside "...".
  # cut before tr: HP cut drops a last line that has no newline.
  sum=`grep -E '^(PASS|FAIL|DIFF)' $log.$t | cut -c1-70 | tr '\n' ' '`
  echo "--- $t with LANG and LC_CTYPE en_US.utf8: exit $rc; $sum"
done
n=0
for p in `leftover`; do
  case " $before " in
    *" $p "*) ;;
    *) kill $p; n=`expr $n + 1` ;;
  esac
done
echo "--- less_t processes that failed sessions left, stopped: $n"

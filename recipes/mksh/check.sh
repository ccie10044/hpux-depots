#!/usr/bin/sh
# The regression suite of mksh R59c: check.t, 604 tests, run by check.pl
# through test.sh, which Build.sh writes. The shell tested is the one of the
# staged depot. A failing test does not fail this script: the result is the
# summary here and the log in /build/log/mksh-check.log.
#
# The suite runs as root, so two things are settled before it starts:
# - check.t names /etc/motd and /dev/console, 56 times, in the tests
#   "comsub-torture" and "comsub-torture-io". Those tests hand the text to
#   the shell inside a function body and print it back with "typeset -f";
#   nothing in it is run. The copy that is tested names two files under the
#   scratch directory all the same. The change is made alike in the text a
#   test feeds the shell and in the text it expects back.
# - check.pl makes its directories under /tmp unless TMPDIR says otherwise.
#   Here they go under the scratch directory.
# The other system paths in check.t are read, not written: /bin/sh and its
# like are run, "ln -s /bin t1" makes a link inside the test's own directory,
# and "/tmp/q" is in the description of a test.
#
# 42 of the tests need a controlling terminal. They do not get the one this
# script was started from, which is the pane of the build queue: the suite
# runs in a tmux server of its own (socket "mksh-suite"), whose one pane is
# its terminal. That takes the tmux of recipes/tmux with forkpty-hpux.patch:
# a pane of the tmux 3.8a release of 2026-12-22 has a terminal that is not
# its controlling one, /dev/tty cannot be opened there, and 30 tests failed
# with "can't find tty fd". The rebuilt tmux is taken from its stage when it
# is there. The script that runs in the pane tries /dev/tty itself, and
# without one, or without tmux, the run leaves those tests out with
# -C regress:no-ctty and says so.
name=mksh-check
log=/build/log/$name.log
st=/var/tmp/$name-build.status
S=/build/src/mksh-R59c/mksh
M=/build/pkg/mksh-R59c/opt/mksh/bin/mksh
W=/build/tmp/mksh-suite
TMUX_BIN=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TMUX_BIN" ] || TMUX_BIN=/usr/local/bin/tmux
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset ENV SHLIB_PATH || true
[ -x "$M" ] || { echo "CHECK_FAIL:no $M" > $st; exit 1; }
cmp "$S/mksh" "$M" || { echo "CHECK_FAIL:the staged mksh is not the one in $S" > $st; exit 1; }
# Keep the log and the scratch directory of the run before this one.
[ ! -f "$log" ] || mv "$log" "$log.prev"
[ ! -d "$W" ] || mv "$W" "$W.old.$$"
mkdir -p "$W/tmp" || { echo "CHECK_FAIL:cannot make $W" > $st; exit 1; }
cd "$S" || { echo "CHECK_FAIL:no tree $S" > $st; exit 1; }
sed -e "s|/etc/motd|$W/etc.motd|g" -e "s|/dev/console|$W/dev.console|g" check.t > "$W/check-hpux.t"
left=`grep -c -E '/etc/motd|/dev/console' "$W/check-hpux.t"`
changed=`grep -c -E "$W/(etc.motd|dev.console)" "$W/check-hpux.t"`
if [ "$left" != 0 ] || [ "$changed" = 0 ]; then
  echo "CHECK_FAIL:check.t still names /etc/motd or /dev/console ($left lines; $changed changed)" > $st
  exit 1
fi
echo "--- lines of check.t that named /etc/motd or /dev/console, now changed: $changed"
motd0=`ls -l /etc/motd 2>&1`
echo "=== $name: test.sh in $S, start `date` ==="
if [ -x "$TMUX_BIN" ]; then
  echo "--- the suite gets a terminal of its own: $TMUX_BIN -L mksh-suite"
  cat > "$W/run.sh" << EOF
#!/usr/bin/sh
PATH="$PATH"
TMPDIR=$W/tmp
export PATH TMPDIR
unset ENV SHLIB_PATH || true
cd $S || exit 1
cat=
if ( : < /dev/tty ) 2> /dev/null; then
  echo yes > "$W/ctty.txt"
else
  echo no > "$W/ctty.txt"
  cat="-C regress:no-ctty"
fi
"$S/mksh" ./test.sh -p "$M" -s "$W/check-hpux.t" \$cat < /dev/null > "$log" 2>&1
echo \$? > "$W/rc.txt"
EOF
  # This script itself runs in a pane of the build queue's tmux.
  unset TMUX TMUX_PANE || true
  "$TMUX_BIN" -L mksh-suite kill-server 2> /dev/null
  "$TMUX_BIN" -L mksh-suite new-session -d -s suite -x 80 -y 24 "sh $W/run.sh"
  # Half an hour at most; the run without a terminal took 37 seconds.
  n=0
  while [ ! -f "$W/rc.txt" ] && [ $n -lt 360 ]; do
    sleep 5
    n=`expr $n + 1`
  done
  if [ -f "$W/rc.txt" ]; then
    rc=`cat "$W/rc.txt"`
  else
    rc=timeout
    echo "--- no end after 30 minutes: the suite's tmux server is stopped"
  fi
  "$TMUX_BIN" -L mksh-suite kill-server 2> /dev/null
  echo "--- a controlling terminal in the suite's pane: `cat "$W/ctty.txt" 2> /dev/null`"
else
  echo "--- no $TMUX_BIN: the tests that need a controlling terminal are left out"
  TMPDIR=$W/tmp
  export TMPDIR
  "$S/mksh" ./test.sh -p "$M" -s "$W/check-hpux.t" -C regress:no-ctty < /dev/null > "$log" 2>&1
  rc=$?
fi
echo "=== $name: exit $rc at `date` ==="
echo "--- totals"
grep -E "^Total " "$log" | cut -c1-120
echo "--- not passing"
grep -E "^(FAIL|fail|Fail) " "$log" | cut -c1-150 | head -n 40
echo "--- the end of the log"
tail -n 6 "$log" | cut -c1-160
# Had the text of the two tests been run, one of these would show it.
motd1=`ls -l /etc/motd 2>&1`
[ "$motd0" = "$motd1" ] || echo "--- /etc/motd CHANGED: was [$motd0], is [$motd1]"
made=`ls -d $W/etc.motd $W/dev.console 2> /dev/null | tr '\n' ' '`
echo "--- /etc/motd as before: `[ "$motd0" = "$motd1" ] && echo yes`; files the two tests name, made by the run: [$made]"
echo "CHECK_DONE:$rc" > $st

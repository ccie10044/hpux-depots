#!/usr/bin/sh
# tty.sh <minicom> <tmux> <peer> <empty directory>: talk to peer.c over a
# pseudo-terminal, from a pane of a tmux server of its own. No serial port of
# the machine is opened. Leaves the directory empty.
X=$1 TM=$2 PEER=$3 T=$4
SOCK=minicom-check.$$
LOCKS=/var/spool/locks
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES MINICOM
HOME=$T
export HOME
fail() {
  echo "SMOKE FAIL: $1; the screen:"
  "$TM" -L "$SOCK" capture-pane -p -t n
  exit 1
}
"$PEER" "$T/name" "$T/got" &
peer=$!
i=0
until [ -s "$T/name" ]; do
  i=$((i + 1))
  [ "$i" -lt 20 ] || { echo "SMOKE FAIL: the peer gives no name"; exit 1; }
  sleep 1
done
dev=$(cat "$T/name")
echo "the line: $dev"
lock=$LOCKS/LCK..$(echo "$dev" | sed 's,^/dev/,,; s,/,_,g')
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 80 -y 30 -c "$T" || fail "tmux does not start"
sleep 2
show() {
  i=0
  until "$TM" -L "$SOCK" capture-pane -p -t n | grep -F -e "$1" > /dev/null; do
    i=$((i + 1))
    [ "$i" -lt 20 ] || fail "$2: [$1] is not on the screen"
    sleep 1
  done
  echo "ok: $2"
}
key() { "$TM" -L "$SOCK" send-keys -t n "$@"; sleep 1; }
key "clear; $X -o -D $dev -b 115200 -C $T/log; echo \"status \$?\"" Enter
show "Welcome to minicom" "the line is open"
if [ "$(uname)" = HP-UX ]; then
  [ -s "$lock" ] || fail "no lock file $lock"
  UNIX95=1 ps -p "$(tr -d ' ' < "$lock" | sed 1q)" -o comm= | grep minicom > /dev/null || fail "$lock does not name minicom"
  echo "ok: the lock file names minicom"
fi
key "show version" Enter
show "sw1#ok show version" "a command and its answer"
key C-a z
show "Minicom Command Summary" "the help (C-a z)"
key Escape
sleep 1
key C-a q
show "Leave without reset?" "the end (C-a q)"
key Enter
show "status 0" "and its status"
grep "sw1#ok show version" "$T/log" > /dev/null || fail "the log (-C) lacks the answer"
echo "ok: the log (-C)"
[ ! -f "$lock" ] || fail "the lock file is still there"
echo "ok: no lock file is left"
"$TM" -L "$SOCK" kill-server
kill "$peer" 2> /dev/null || true
wait "$peer" 2> /dev/null || true
for f in name got log .minirc.dfl .dialdir; do rm -f "${T:?}/$f"; done
ST=0

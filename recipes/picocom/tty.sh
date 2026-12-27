#!/usr/bin/sh
# tty.sh <picocom> <tmux> <peer> <empty directory>: talk to peer.c over a
# pseudo-terminal, from a pane of a tmux server of its own and from a pipe.
# Leaves the directory empty. HP-UX and Linux.
X=$1 TM=$2 PEER=$3 T=$4
SOCK=picocom-check.$$
LOCKS=/var/spool/locks
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES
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
cat > "$T/one.sh" << EOF
"$X" -b 115200 "\$@" $dev
echo "status \$?"
EOF
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 80 -y 40 -c "$T" || fail "tmux does not start"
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
key "clear; sh ./one.sh" Enter
show "Terminal ready" "the line is open"
if [ "$(uname)" = HP-UX ]; then
  [ -s "$lock" ] || fail "no lock file $lock"
  UNIX95=1 ps -p "$(tr -d ' ' < "$lock")" -o comm= | grep picocom > /dev/null || fail "$lock does not name picocom"
  echo "ok: the lock file names picocom"
fi
key "show version" Enter
show "sw1#ok show version" "a command and its answer"
key C-a C-v
show "*** baud: 115200" "the state of the line (C-a C-v)"
"$TM" -L "$SOCK" capture-pane -p -t n | grep '^\*\*\*'
key C-a C-u
show "*** baud: 230400" "one speed up (C-a C-u)"
key C-a C-x
show "Thanks for using picocom" "the end (C-a C-x)"
show "status 0" "exit status"
if [ "$(uname)" = HP-UX ]; then
  [ ! -f "$lock" ] || fail "$lock is still there"
  echo "ok: the lock file is gone"
  # A lock of a live process, as cu(1) would leave it: refused.
  printf '%10d\n' $$ > "$lock"
  key "clear; sh ./one.sh -q" Enter
  show "cannot lock $dev" "a line that is in use"
  rm -f "${lock:?}"
fi
# Without a terminal, for scripts.
rc=0
printf 'ping\r' | "$X" -q -b 9600 -x 2000 "$dev" > "$T/out" 2>&1 || rc=$?
if [ "$rc" != 0 ] || ! grep 'sw1#ok ping' "$T/out" > /dev/null; then
  cat "$T/out"
  fail "from a pipe: status $rc"
fi
echo "ok: from a pipe, with -x"
printf 'bye\r' | "$X" -q -b 9600 -x 1000 "$dev" > "$T/out" 2>&1
rc=0
wait $peer || rc=$?
[ "$rc" = 0 ] || fail "the peer ended with status $rc"
got=$(tr '\015' '|' < "$T/got")
[ "$got" = "show version|ping|bye|" ] || fail "the peer got [$got]"
echo "ok: the bytes that went over the line"
"$TM" -L "$SOCK" kill-server
for f in one.sh name got out; do
  rm -f "${T:?}/$f"
done
ST=0

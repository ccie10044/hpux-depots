#!/usr/bin/sh
# tty.sh <vttest> <tmux> <empty directory>: look at the menu of vttest and at its
# first screen, in a pane of a tmux server of its own.
# Leaves the directory empty.
X=$1 TM=$2 T=$3
SOCK=vttest-check.$$
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES
HOME=$T
export HOME
fail() {
  echo "SMOKE FAIL: $1; the screen:"
  "$TM" -L "$SOCK" capture-pane -p -t n
  exit 1
}
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T" || fail "tmux does not start"
sleep 2
key() { "$TM" -L "$SOCK" send-keys -t n "$@"; sleep 1; }
# show <text> <what>: until the pane has it, 20 seconds at most.
show() {
  i=0
  until "$TM" -L "$SOCK" capture-pane -p -t n | grep -F -e "$1" > /dev/null; do
    i=$((i + 1))
    [ "$i" -lt 20 ] || fail "$2: [$1] is not on the screen"
    sleep 1
  done
  echo "ok: $2"
}
key "$X" Enter
show "VT100 test program" "the menu"
key 1 Enter
sleep 2
show "The screen should be cleared" "the first screen"
i=0
until "$TM" -L "$SOCK" capture-pane -p -t n | grep "Enter choice number" > /dev/null; do
  i=$((i + 1))
  [ "$i" -lt 20 ] || fail "the menu does not come back"
  key Enter
done
key 0 Enter
show "That's all" "it ends"
"$TM" -L "$SOCK" kill-server
ST=0

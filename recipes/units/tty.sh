#!/usr/bin/sh
# tty.sh <units> <tmux> <empty directory>: ask units at a terminal, in a pane
# of a tmux server of its own: completion, an answer, the line before.
# Leaves the directory empty. HP-UX and Linux.
X=$1 TM=$2 T=$3
SOCK=units-check.$$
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
key "clear; $X -H ''" Enter
show "You have:" "it asks"
key "26 furl" Tab
show "26 furlong" "completion of a name (Tab)"
key Enter
show "You want:" "the second question"
key "km" Enter
show "* 5.23" "the answer"
key Up Up Enter
key "mile" Enter
show "* 3.25" "the line before (Up)"
key C-d
"$TM" -L "$SOCK" kill-server
ST=0

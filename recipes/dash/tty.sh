#!/usr/bin/sh
# tty.sh <dash> <tmux> <empty directory>: use dash at a terminal, in a pane of
# a tmux server of its own: a prompt, job control, a command broken off.
# Leaves the directory empty. HP-UX and Linux.
X=$1 TM=$2 T=$3
SOCK=dash-check.$$
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES ENV
fail() {
  echo "SMOKE FAIL: $1; the screen:"
  "$TM" -L "$SOCK" capture-pane -p -t n
  exit 1
}
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T" || fail "tmux does not start"
sleep 2
key() { "$TM" -L "$SOCK" send-keys -t n "$@"; sleep 1; }
# show <pattern> <what>: until the pane has it, 20 seconds at most.
show() {
  i=0
  until "$TM" -L "$SOCK" capture-pane -p -t n | grep -E -e "$1" > /dev/null; do
    i=$((i + 1))
    [ "$i" -lt 20 ] || fail "$2: [$1] is not on the screen"
    sleep 1
  done
  echo "ok: $2"
}
key "exec env PS1='da> ' $X -i" Enter
show "^da> *$" "a prompt"
key "clear; sleep 300" Enter
key C-z
show "Stopped" "a job stopped (C-z)"
key "bg" Enter
key "jobs" Enter
show "Running" "bg and jobs"
key "clear; fg" Enter
key C-c
key 'echo "status $?"' Enter
show "^status 130" "fg, and C-c ends it"
key "clear; if true" Enter
key "then echo done-it; fi" Enter
show "^done-it" "a command of two lines"
key 'clear; cat < /dev/tty | tr a-z A-Z' Enter
key "typed" Enter
key C-d
show "^TYPED" "/dev/tty in a pipeline"
"$TM" -L "$SOCK" kill-server
ST=0

#!/usr/bin/sh
# tty.sh <calcurse> <tmux> <empty directory>: add a thing to do in a pane of a
# tmux server of its own and leave. Leaves the directory empty.
X=$1 TM=$2 T=$3
SOCK=calcurse-check.$$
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
mkdir "$T/d" "$T/c"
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
key "$X -D $T/d -C $T/c; echo status=\$?" Enter
show "Calendar" "the calendar"
show "TODO" "the list of things to do"
# Tab goes to the next of the three panels.
key Tab
key Tab
key "a"
key "feed the cat" Enter
# The priority is one key, without Enter.
key "5"
show "5. feed the cat" "a new thing to do"
key "s"
key "q"
key "y"
show "status=0" "q ends it"
"$TM" -L "$SOCK" kill-server
[ "$(cat "$T/d/todo")" = "[5] feed the cat" ] || { cat "$T/d/todo"; echo "SMOKE FAIL: the file written"; exit 1; }
echo "ok: the file written"
ls -A "$T/d" "$T/c" > "$T.list"
for f in apts todo; do rm -f "${T:?}/d/$f"; done
for f in conf keys; do rm -f "${T:?}/c/$f"; done
rmdir "$T/d/notes" "$T/c/hooks" "$T/d" "$T/c" || { cat "$T.list"; exit 1; }
rm -f "$T.list"
ST=0

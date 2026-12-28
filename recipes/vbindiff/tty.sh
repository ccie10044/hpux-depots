#!/usr/bin/sh
# tty.sh <vbindiff> <tmux> <empty directory>: look at two files that differ in one
# byte, in a pane of a tmux server of its own. Leaves the directory empty.
X=$1 TM=$2 T=$3
SOCK=vbindiff-check.$$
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
printf 'Hello, world\n' > "$T/one"
printf 'Hello, World\n' > "$T/two"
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
key "$X one two" Enter
show "48 65 6C 6C 6F 2C 20 77" "the first file"
show "48 65 6C 6C 6F 2C 20 57" "the second file"
key q
sleep 1
key "clear; echo status \$?" Enter
show "status 0" "q ends it"
"$TM" -L "$SOCK" kill-server
rm -f "${T:?}/one" "${T:?}/two"
ST=0

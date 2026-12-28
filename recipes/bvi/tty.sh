#!/usr/bin/sh
# tty.sh <bvi> <tmux> <empty directory>: change a byte of a file with bvi, in a
# pane of a tmux server of its own. Leaves the directory empty.
X=$1 TM=$2 T=$3
SOCK=bvi-check.$$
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
printf 'Hello, world\n\000\001\002\377' > "$T/f"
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
key "$X f" Enter
show "48 65 6C 6C 6F" "the bytes of a file"
show "Hello, world" "and its characters"
key "/world" Enter
sleep 1
# After a search for text r takes the character itself.
key "r" "W"
key ":wq" Enter
sleep 2
[ "$(od -An -tx1 "$T/f" | tr '\n\t' '  ' | tr -s ' ')" = " 48 65 6c 6c 6f 2c 20 57 6f 72 6c 64 a 0 1 2 ff " ] || { od -tx1 "$T/f"; fail "the byte changed (r) and the file written (:wq)"; }
echo "ok: a search, a changed byte and :wq"
"$TM" -L "$SOCK" kill-server
rm -f "${T:?}/f" "${T:?}/.bvihistory" "${T:?}/.bvirc"
ST=0

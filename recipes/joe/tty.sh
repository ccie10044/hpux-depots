#!/usr/bin/sh
# tty.sh <joe> <tmux> <empty directory> <sh>: edit files with joe in a pane of
# a tmux server of its own. Leaves the directory empty. HP-UX and Linux.
X=$1 TM=$2 T=$3
SOCK=joe-check.$$
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES
LC_ALL=en_US.utf8
[ "$(uname)" = HP-UX ] || LC_ALL=C.UTF-8
export LC_ALL
u=$(printf 'caf\303\251')
fail() {
  echo "SMOKE FAIL: $1; the screen:"
  "$TM" -L "$SOCK" capture-pane -p -t n
  exit 1
}
"$TM" -L "$SOCK" -f /dev/null -u new-session -d -s n -x 80 -y 24 -c "$T" || fail "tmux does not start"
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
HOME=$T
"$TM" -L "$SOCK" set-environment -g HOME "$T"
printf 'int main(void)\n{\n\treturn 0; /* nothing */\n}\n' > "$T/a.c"
key "HOME=$T; export HOME; SHELL=$4; export SHELL; cd $T; clear" Enter
key "$X new.txt; echo status=\$?" Enter
show "New File" "a new file"
key "hostname sw1" Enter "vlan 10 $u" Enter
show "vlan 10 $u" "text with a character of two bytes"
key C-k x
show "status=0" "saved and left (C-k x)"
want=$(printf 'hostname sw1\nvlan 10 %s\n' "$u")
[ "$(cat "$T/new.txt")" = "$want" ] || { cat "$T/new.txt"; fail "new.txt holds something else"; }
echo "ok: the file"
key "clear; $X a.c; echo status=\$?" Enter
show "/* nothing */" "a C file"
"$TM" -L "$SOCK" capture-pane -e -p -t n | grep nothing | grep "$(printf '\033')\[" > /dev/null || fail "the comment has no colour"
echo "ok: the comment is coloured"
# Find and replace, all of them; then undo and redo.
key C-k f
key "nothing" Enter
key r Enter
key "something" Enter
key y
show "/* something */" "find and replace (C-k f)"
key C-_
show "/* nothing */" "undo (C-_)"
key C-k h
show "GO TO" "help (C-k h)"
key C-k h
# A shell in a window of the editor, on a pseudo-terminal of its own.
key F1
sleep 3
key 'echo $((6 * 7))-from-the-shell' Enter
show "42-from-the-shell" "a shell in a window (F1)"
key "sh -c 'echo x > /dev/tty && echo has-a-tty'" Enter
show "has-a-tty" "its controlling terminal"
key "exit" Enter
sleep 2
key C-k q
sleep 1
"$TM" -L "$SOCK" capture-pane -p -t n | grep "status=" > /dev/null || key y
i=0
until "$TM" -L "$SOCK" capture-pane -p -t n | grep -F "status=" > /dev/null; do
  key C-k q
  key y
  i=$((i + 1))
  [ "$i" -lt 5 ] || fail "joe does not end"
done
echo "ok: left without saving"
grep -F "/* nothing */" "$T/a.c" > /dev/null || fail "a.c was changed"
"$TM" -L "$SOCK" kill-server
for f in new.txt new.txt~ a.c a.c~ .sh_history .bash_history .joe_state .local/state/joe/joe_state; do
  rm -f "${T:?}/$f"
done
for d in .local/state/joe .local/state .local; do
  [ ! -d "$T/$d" ] || rmdir "$T/$d"
done
ST=0

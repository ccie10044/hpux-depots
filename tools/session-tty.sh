#!/usr/bin/sh
# session-tty.sh <tmux> <empty directory> <start> <attach>: a program that keeps
# a shell running without its terminal (dtach, abduco), tried in a pane of a
# tmux server of its own. <start> starts a session with /usr/bin/sh in it,
# Ctrl-\ leaves it, <attach> goes back. Leaves the directory empty of its own.
TM=$1 T=$2 START=$3 ATTACH=$4
SOCK=session-check.$$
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
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 78 -y 24 -c "$T" /usr/bin/sh || fail "tmux does not start"
sleep 1
key() { "$TM" -L "$SOCK" send-keys -t n "$@"; sleep 1; }
# show <expression> <what>: until the pane has it, 15 seconds at most.
show() {
  i=0
  until "$TM" -L "$SOCK" capture-pane -p -t n | grep -E -e "$1" > /dev/null; do
    i=$((i + 1))
    [ "$i" -lt 15 ] || fail "$2: [$1] is not on the screen"
    sleep 1
  done
  echo "ok: $2"
}
key "PS1='out> '; n=1; clear" Enter
show '^out>' "a shell in a pane"
key "$START" Enter
key "PS1='in> '; n=41; clear" Enter
show '^in>' "a session"
key 'echo v=$((n + 1)); tty; stty -a | head -n 2' Enter
show '^v=42' "a command in it"
show 'columns *=* *78' "the size of the terminal"
key 'sleep 100' Enter
key C-c
key 'echo status=$?' Enter
show '^status=1[34][03]' "Ctrl-C reaches the command"
key 'C-\'
key 'clear; echo v=$n' Enter
show '^v=1$' "Ctrl-\\ leaves it"
key "$ATTACH" Enter
key Enter
key 'clear; echo v=$((n + 2))' Enter
show '^v=43' "the same shell after going back"
key 'exit' Enter
key 'clear; echo v=$((n + 4))' Enter
show '^v=5$' "it ends with its shell"
"$TM" -L "$SOCK" kill-server
rm -f "$T/.sh_history"
ST=0

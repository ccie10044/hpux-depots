#!/usr/bin/sh
# tty.sh <tcsh> <tmux> <empty directory>: use tcsh at a terminal, in a pane of
# a tmux server of its own: editing, completion, history, job control.
# Leaves the directory empty. HP-UX and Linux.
X=$1 TM=$2 T=$3
SOCK=tcsh-check.$$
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

echo "interface Gi1/0/1" > "$T/running-config.txt"
key "exec $X -f" Enter
key "set prompt = 'tc%# '" Enter
show "tc" "a prompt"
key "clear" Enter
key "cat runn" Tab
show "running-config.txt" "completion of a file name (Tab)"
key Enter
show "interface Gi1/0/1" "the completed command"
key "echo ${u}X" BSpace BSpace "e ok" Enter
show "cafe ok" "erasing a character of two bytes"
key "clear" Enter
key "echo first-one" Enter
key "echo second-one" Enter
key Up Up Enter
key "clear" Enter
key "history 4" Enter
show "echo second-one" "history"
key "clear" Enter
key 'echo again $status !echo:$' Enter
show "again 0 first-one" "!echo:$, the last line that began so"
key "clear" Enter
key "sleep 300" Enter
key C-z
show "Suspended" "a job stopped (C-z)"
key "jobs" Enter
show "[1]" "jobs"
key "kill %1" Enter
key "" Enter
show "Terminated" "kill %1"
key "clear" Enter
key "sleep 300" Enter
key C-c
key 'echo "status is $status"' Enter
show "status is 1" "a command broken off (C-c)"
"$TM" -L "$SOCK" kill-server
rm -f "${T:?}/running-config.txt"
ST=0

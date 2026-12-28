#!/usr/bin/sh
# tty.sh <ispell> <dictionary directory> <tmux> <empty directory>: correct a
# word of a file with ispell, in a pane of a tmux server of its own. Leaves the
# directory empty. HP-UX and Linux.
X=$1 DICT=$2 TM=$3 T=$4
SOCK=ispell-check.$$
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES
HOME=$T
ISPELL_DICTDIR=$DICT
export HOME ISPELL_DICTDIR
fail() {
  echo "SMOKE FAIL: $1; the screen:"
  "$TM" -L "$SOCK" capture-pane -p -t n
  exit 1
}
echo 'the swimer is fast' > "$T/f"
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T" || fail "tmux does not start"
sleep 2
key() { "$TM" -L "$SOCK" send-keys -t n "$@"; sleep 1; }
key "$X -d english f" Enter
i=0
until "$TM" -L "$SOCK" capture-pane -p -t n | grep -E '^ *[0-9]+: swimmer' > /dev/null; do
  i=$((i + 1))
  [ "$i" -lt 20 ] || fail "swimmer is not offered for swimer"
  sleep 1
done
n=$("$TM" -L "$SOCK" capture-pane -p -t n | sed -n 's/^ *\([0-9]*\): swimmer.*/\1/p')
key "$n"
sleep 2
[ "$(cat "$T/f")" = "the swimmer is fast" ] || fail "the file is not corrected"
echo "ok: a word corrected in a file, on the screen"
"$TM" -L "$SOCK" kill-server
rm -f "${T:?}/f" "${T:?}/f.bak" "${T:?}/.ispell_english"
ST=0

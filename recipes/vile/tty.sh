#!/usr/bin/sh
# tty.sh <vile> <tmux> <empty directory> <vile-to-html>: edit a C file in a pane of a tmux
# server of its own, and turn it into HTML. Leaves the directory empty.
X=$1 TM=$2 T=$3
SOCK=vile-check.$$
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
printf 'int main(void)\n{\n\treturn 0;\n}\n' > "$T/a.c"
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
key "$X a.c; echo status=\$?" Enter
show "a.c" "the name of the file"
show "return 0;" "its text"
key "/return" Enter "wr1" Escape
show "return 1;" "a change"
key ":2" Enter "o" "/* new */" Escape
show "/* new */" "a new line"
key ":w b.c" Enter
sleep 1
key ":q!" Enter
show "status=0" ":q! ends it"
key "/usr/bin/sh $4 a.c; echo html=\$?" Enter
show "html=0" "vile-to-html ends"
"$TM" -L "$SOCK" kill-server
# In C the editor indents the new line itself.
[ "$(cat "$T/b.c" | tr '\n\t' '  ')" = "int main(void) {  /* new */  return 1; } " ] || { cat "$T/b.c"; echo "SMOKE FAIL: the file written"; exit 1; }
echo "ok: the file written"
grep 'return' "$T/code2html/a.c.html" | grep -i -e '<font' -e '<b>' -e '<span' > /dev/null || { cat "$T/code2html/a.c.html"; echo "SMOKE FAIL: no marks in the HTML"; exit 1; }
echo "ok: HTML with marks"
rm -f "${T:?}/code2html/a.c.html"
rmdir "$T/code2html"
rm -f "${T:?}/a.c" "${T:?}/b.c" "${T:?}/.vileinit"
ST=0

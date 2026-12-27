#!/usr/bin/sh
# tty.sh <dialog> <tmux> <empty directory>: use dialog the way a script does,
# answer = $(dialog --stdout ...), in a pane of a tmux server of its own.
# Leaves the directory empty. HP-UX and Linux.
X=$1 TM=$2 T=$3
SOCK=dialog-check.$$
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES
u=$(printf 'caf\303\251')
fail() {
  echo "SMOKE FAIL: $1; the screen:"
  "$TM" -L "$SOCK" capture-pane -p -t n
  [ ! -s "$T/err" ] || cat "$T/err"
  exit 1
}
cat > "$T/one.sh" << EOF
LC_ALL=en_US.utf8
export LC_ALL
rc=0
ask() {
  "$X" --stdout "\$@" > "$T/out" 2> "$T/err" || rc=\$?
}
case \$1 in
menu) ask --menu "Pick a port" 12 40 3 Gi1/0/1 uplink Gi1/0/2 server Gi1/0/3 spare ;;
check) ask --separate-output --checklist "Which ones" 12 40 3 a first off b second on c third off ;;
input) ask --inputbox "Name of the place" 10 40 "$u" ;;
yesno) ask --yesno "Reload the switch" 8 40 ;;
esc) ask --msgbox "Read this" 8 40 ;;
form) ask --form "An address" 12 50 2 "Host" 1 1 "sw1" 1 10 20 0 "VLAN" 2 1 "" 2 10 20 0 ;;
gauge) (echo 10; sleep 2; echo 60; sleep 4; echo 100) | "$X" --gauge "Copying" 8 40 0 2> "$T/err" || rc=\$? ;;
esac
echo "\$rc" > "$T/rc"
EOF
"$TM" -L "$SOCK" -f /dev/null -u new-session -d -s n -x 80 -y 24 -c "$T" || fail "tmux does not start"
sleep 2
# show <text>: until the pane has it, 20 seconds at most.
show() {
  i=0
  until "$TM" -L "$SOCK" capture-pane -p -t n | grep -F -e "$1" > /dev/null; do
    i=$((i + 1))
    [ "$i" -lt 20 ] || fail "[$1] is not on the screen"
    sleep 1
  done
}
start() {
  rm -f "${T:?}/rc"
  "$TM" -L "$SOCK" send-keys -t n "clear; sh ./one.sh $1" Enter
  show "$2"
  sleep 1
}
key() { "$TM" -L "$SOCK" send-keys -t n "$@"; sleep 1; }
# ended <status> <output, | for the end of a line> <what>
ended() {
  i=0
  until [ -s "$T/rc" ]; do
    i=$((i + 1))
    [ "$i" -lt 20 ] || fail "$3: dialog has not ended"
    sleep 1
  done
  got="$(cat "$T/rc") $(tr '\n' '|' < "$T/out")"
  [ "$got" = "$1 $2" ] || fail "$3: got [$got], want [$1 $2]"
  echo "ok: $3"
}
start menu "Pick a port"
show "Gi1/0/3"
key Down
key Enter
ended 0 "Gi1/0/2" "--menu, the second line"
start check "Which ones"
key Space
key Enter
ended 0 "a|b|" "--checklist, one more marked"
start input "$u"
key -l -- "-2"
key Enter
ended 0 "$u-2" "--inputbox with UTF-8"
start yesno "Reload the switch"
key n
ended 1 "" "--yesno, No"
start esc "Read this"
key Escape
ended 255 "" "--msgbox, Escape"
start form "An address"
key Down
key -l "120"
key Enter
ended 0 "sw1|120|" "--form, the second field"
: > "$T/out"
start gauge "60%"
ended 0 "" "--gauge"
"$TM" -L "$SOCK" kill-server
for f in one.sh out err rc; do
  rm -f "${T:?}/$f"
done
ST=0

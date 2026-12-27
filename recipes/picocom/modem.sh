#!/usr/bin/sh
# modem.sh <picocom> <tmux> <device> <empty directory> [<speed>]
# Try picocom on a real serial port with a Hayes compatible modem on it: what
# the pseudo-terminal of tty.sh does not have, the modem lines and RTS/CTS.
# Run by hand, not by the recipe. It opens the port, so name one that nothing
# else uses, and not the port of the console. It never dials: no ATD is sent.
# The modem keeps no setting (no AT&W); ATZ at the end puts back its own.
#   sh modem.sh /opt/picocom/bin/picocom /opt/tmux/bin/tmux /dev/tty1p0 \
#      /build/tmp/modem-check 115200
[ $# -ge 4 ] || { echo "usage: modem.sh <picocom> <tmux> <device> <empty directory> [<speed>]" >&2; exit 2; }
X=$1 TM=$2 DEV=$3 T=$4 SPEED=${5:-115200}
[ -c "$DEV" ] || { echo "$DEV is no character device" >&2; exit 2; }
SOCK=picocom-modem.$$
# 0 only at the very end: in a trap HP's sh has the status of the last command
# in $?, not the number given to exit.
ST=1
trap '"$TM" -L "$SOCK" kill-server > /dev/null 2>&1; exit $ST' EXIT
trap 'exit 143' HUP INT TERM
unset COLUMNS LINES
bad=0
screen() { "$TM" -L "$SOCK" capture-pane -p -t n; }
key() { "$TM" -L "$SOCK" send-keys -t n "$@"; sleep 1; }
# see <pattern> <what>: 10 seconds for it to come.
see() {
  i=0
  until screen | grep -E -e "$1" > /dev/null; do
    i=$((i + 1))
    if [ "$i" -ge 10 ]; then
      echo "FAIL: $2: no [$1] on the screen:"
      screen | grep -v '^ *$'
      bad=$((bad + 1))
      return 1
    fi
    sleep 1
  done
  echo "ok: $2"
}
# begin <flow>: picocom on an empty screen.
begin() {
  key "clear; $X -b $SPEED -f $1 $DEV; echo status=\$?" Enter
  see "Terminal ready" "the port opens, flow control $1" || exit 1
}
end() {
  key C-a C-x
  see "status=0" "the end"
}
"$TM" -L "$SOCK" -f /dev/null new-session -d -s n -x 100 -y 50 -c "$T" || exit 1
sleep 2
key "stty 38400" Enter

echo "== without flow control: the modem answers"
begin n
key "ATZ" Enter
sleep 2
key "ATE1V1" Enter
see "^OK" "AT commands" || { end; exit 1; }
key C-a C-v
see "DTR:1 DSR:1" "DTR is up and the modem's DSR is seen"
screen | grep 'DTR:' | tail -n 1

echo "== RTS: the modem waits while it is down"
key "AT&K3" Enter
key C-a C-g
see "RTS: down" "RTS lowered (C-a C-g)"
"$TM" -L "$SOCK" clear-history -t n
key "ATI3" Enter
sleep 2
before=$(screen | grep -c -v '^ *$')
key C-a C-g
see "RTS: up" "RTS raised"
sleep 2
after=$(screen | grep -c -v '^ *$')
echo "lines on the screen: $before with RTS down, $after with RTS up"
[ "$after" -gt $((before + 2)) ] || { echo "FAIL: the answer did not wait for RTS"; bad=$((bad + 1)); }

echo "== DTR"
key C-a C-t
see "DTR: down" "DTR lowered (C-a C-t)"
key C-a C-t
see "DTR: up" "DTR raised"
end

echo "== with RTS/CTS"
begin h
key "AT&K3" Enter
see "^OK" "AT commands under RTS/CTS"
key C-a C-v
see "flow: RTS/CTS" "the driver took RTS/CTS"
see "CTS:1" "the modem's CTS is seen"
screen | grep 'DTR:' | tail -n 1
key "ATZ" Enter
sleep 2
end
echo "$bad failed"
[ "$bad" = 0 ] || exit 1
ST=0

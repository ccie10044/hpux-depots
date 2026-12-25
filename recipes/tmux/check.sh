#!/bin/sh
# Functional check of a tmux binary on HP-UX 11.11. Each check is a
# behaviour that broke during the port. usage: check.sh /path/to/tmux
# Before the depot is installed, set TERMINFO to the staged
# share/hpux-terminfo so the pane shell keeps TERM=tmux-256color.
T=$1
# A socket name of its own: a server started on a name within a moment
# of kill-server on that name can lose its socket to the old server.
S="-L check.$$"
fails=0
check() {
  if [ "$2" = "$3" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1 (got '$2', want '$3')"
    fails=`expr $fails + 1`
  fi
}

# HP's sh exports COLUMNS and LINES and keeps the values it is started with,
# so the server starts here with those of some other terminal in its
# environment. A pane's shell has to see the size of the pane.
COLUMNS=211
LINES=77
export COLUMNS LINES
$T $S new-session -d -s main -x 100 -y 30
check "new-session exit status" "$?" "0"
SOCK=`$T $S display-message -p '#{socket_path}'`
check "session name format" "`$T $S list-sessions -F '#{session_name}'`" "main"
check "window size (strtonum)" "`$T $S display-message -p -t main '#{window_width}x#{window_height}'`" "100x30"

$T $S split-window -t main:0 -h
check "pane count after split" "`$T $S list-panes -t main:0 | wc -l | tr -d ' '`" "2"
$T $S resize-pane -t main:0.0 -x 30
check "resize-pane numeric argument" "`$T $S display-message -p -t main:0.0 '#{pane_width}'`" "30"

$T $S new-window -t main -n second
check "window count" "`$T $S list-windows -t main | wc -l | tr -d ' '`" "2"
check "window name" "`$T $S display-message -p -t main:1 '#{window_name}'`" "second"

$T $S send-keys -t main:1 'echo marker-$TERM-$((6*7))' Enter
sleep 2
check "pane runs a shell, TERM set" "`$T $S capture-pane -p -t main:1 | grep -c '^marker-tmux-256color-42$'`" "1"
check "pane has a tty" "`$T $S display-message -p -t main:1 '#{pane_tty}' | cut -c1-9`" "/dev/pts/"
$T $S send-keys -t main:1 'echo size-$COLUMNS-$LINES' Enter
sleep 1
check "a pane's shell has the pane's size, not the server's" "`$T $S capture-pane -p -t main:1 | grep '^size-'`" "size-100-30"
$T $S send-keys -t main:1 'clear' Enter
sleep 1

# The command in a pane has a controlling terminal: /dev/tty opens,
# control-C ends the command and control-Z stops it. HP-UX 11.11 has no
# TIOCSCTTY, and a pane had none of this before compat/forkpty-hpux.c
# opened the slave without O_NOCTTY.
$T $S send-keys -t main:1 'if (: < /dev/tty) 2> /dev/null; then echo ctty-yes; else echo ctty-no; fi' Enter
sleep 1
check "pane has a controlling terminal" "`$T $S capture-pane -p -t main:1 | grep -E '^ctty-(yes|no)$'`" "ctty-yes"
$T $S send-keys -t main:1 'sleep 30' Enter
sleep 1
$T $S send-keys -t main:1 C-c
sleep 1
$T $S send-keys -t main:1 'echo back-after-control-c' Enter
sleep 1
check "control-C ends a command in a pane" "`$T $S capture-pane -p -t main:1 | grep -c '^back-after-control-c$'`" "1"
$T $S send-keys -t main:1 'sleep 31' Enter
sleep 1
$T $S send-keys -t main:1 C-z
sleep 2
check "control-Z stops a command in a pane" "`$T $S capture-pane -p -t main:1 | grep -c 'Stopped'`" "1"
$T $S send-keys -t main:1 'kill %1' Enter
sleep 1
# A new pty on 11.11 clears the eighth bit of input and has '@' and DEL
# where other systems have control-U and control-C.
$T $S send-keys -t main:1 'clear; stty -a | tr ";" "\n" | grep -c -E "(intr = \^C|kill = \^U|susp = \^Z)"; stty -a | grep -c -e "-istrip"' Enter
sleep 2
check "pane keys are set and input keeps its eighth bit" "`$T $S capture-pane -p -t main:1 | grep -E '^[0-9]$' | tr '\n' ' '`" "3 1 "
$T $S send-keys -t main:1 'clear' Enter
sleep 1

# HP-UX vi drops to "[Using open mode]" when TERM is not in the system
# terminfo database. Full screen mode fills the rest of the pane with ~.
VIFILE=/tmp/tmux-vi-check.$$
echo "tmux vi check" > $VIFILE
$T $S send-keys -t main:1 "vi $VIFILE" Enter
sleep 3
PANE=`$T $S capture-pane -p -t main:1`
OPEN=`echo "$PANE" | grep -c 'open mode'`
TILDES=`echo "$PANE" | grep -c '^~'`
[ "$TILDES" -gt 5 ] && TILDES=many
check "vi runs full screen in a pane (HP terminfo entry)" "$OPEN $TILDES" "0 many"
$T $S send-keys -t main:1 ':q!' Enter
rm -f $VIFILE

$T $S set-buffer -b b1 "hello world"
check "buffer size format (%zu)" "`$T $S list-buffers -F '#{buffer_name} #{buffer_size}'`" "b1 11"
check "string length format (%zu)" "`$T $S display-message -p -t main '#{n:session_name}'`" "4"

LONG=`awk 'BEGIN { for (i = 0; i < 5000; i++) printf "x"; }'`
$T $S set-buffer -b b2 "$LONG"
check "5000 byte buffer round trip" "`$T $S show-buffer -b b2 | wc -c | tr -d ' '`" "5000"

$T $S set-option -g status-style 'fg=#ff8000,bg=#102030'
check "hex colour accepted" "$?" "0"
check "hex colour stored" "`$T $S show-options -gv status-style`" "fg=#ff8000,bg=#102030"

check "strftime in format" "`$T $S display-message -p '%Y' | cut -c1-2`" "20"
check "session_created time" "`$T $S display-message -p -t main '#{t:session_created}' | wc -w | tr -d ' '`" "5"

check "run-shell output" "`$T $S run-shell 'echo from-run-shell'`" "from-run-shell"
N=`$T $S list-keys | wc -l | tr -d ' '`
[ "$N" -gt 100 ] && N=many
check "list-keys (large evbuffer output)" "$N" "many"
N=`$T $S show-options -g | wc -l | tr -d ' '`
[ "$N" -gt 50 ] && N=many
check "show-options -g" "$N" "many"

# Ending a session hangs up what runs in its panes. A pane with no
# controlling terminal got no hangup: a loop left in a pane of the first
# 3.8a depot ran for 22 hours after kill-session.
PANEPID=`$T $S display-message -p -t main:1 '#{pane_pid}'`
$T $S send-keys -t main:1 'while :; do sleep 1; done' Enter
sleep 2
# HP's sh returns 2 from kill -0 for a process that is gone.
if kill -0 "$PANEPID" 2>/dev/null; then BEFORE=running; else BEFORE=gone; fi

$T $S has-session -t main
check "has-session" "$?" "0"
$T $S kill-session -t main
$T $S has-session -t main 2>/dev/null
check "session gone after kill-session" "$?" "1"
sleep 3
if kill -0 "$PANEPID" 2>/dev/null; then AFTER=running; else AFTER=gone; fi
check "kill-session hangs up the command in a pane" "$BEFORE $AFTER" "running gone"
[ "$AFTER" = gone ] || kill -HUP "$PANEPID" 2>/dev/null
$T $S kill-server 2>/dev/null
# tmux leaves the socket file behind when the server exits.
[ -n "$SOCK" ] && rm -f "$SOCK"
echo "fails=$fails"
[ "$fails" = 0 ]

#!/usr/bin/sh
# Run a build on ama-hpux00 inside the tmux session "build", so it outlives
# the ssh connection.  Watch it live with:  tmux attach -t build
#
#   tmux-build.sh start <name> <script>   run <script> in a window called <name>;
#                                         output goes to the window and to
#                                         /build/log/<name>-build.log
#   tmux-build.sh status                  each build window, its state, its log tail
#
# One build at a time: the host has one CPU, and two compiles can run it out
# of memory.  A finished window stays open until the next start of that name.

T=/usr/local/bin/tmux
S=build
LOGDIR=/build/log

# "<window> <pane_dead>" for every build pane in the session.  @build marks
# the windows this script started, so a shell opened by hand is not a build.
# The start command marks the pane: one that somebody split off inside a
# build window carries the window's @build and is not a build either.
panes() {
	"$T" list-panes -s -t "=$S" -F '#{window_name} #{pane_dead} #{@build} #{pane_start_command}' 2>/dev/null |
	    awk '$3 == 1 && /tmux-build: / { print $1, $2 }'
}

case "$1" in
start)
	name=$2
	script=$3
	if [ -z "$name" ] || [ ! -f "$script" ]; then
		echo "usage: $0 start <name> <script>" >&2
		exit 2
	fi
	busy=`panes | awk '$2 == 0 { print $1 }'`
	if [ -n "$busy" ]; then
		echo "tmux-build: already running: $busy" >&2
		exit 1
	fi
	log=$LOGDIR/$name-build.log
	cmd="(sh $script 2>&1; echo \"tmux-build: $name exit \$?\") | tee $log"

	# Drop the finished window of the same name, if there is one.
	"$T" kill-window -t "=$S:=$name" 2>/dev/null
	if "$T" has-session -t "=$S" 2>/dev/null; then
		"$T" new-window -d -t "=$S:" -n "$name" "$cmd" \; \
		    set-option -w -t "=$S:=$name" remain-on-exit on \; \
		    set-option -w -t "=$S:=$name" @build 1
	else
		"$T" new-session -d -s "$S" -n "$name" -x 132 -y 40 "$cmd" \; \
		    set-option -w -t "=$S:=$name" remain-on-exit on \; \
		    set-option -w -t "=$S:=$name" @build 1
	fi || exit 1
	echo "tmux-build: started $name, log $log"
	;;
status)
	date
	if ! "$T" has-session -t "=$S" 2>/dev/null; then
		echo "tmux-build: no session \"$S\""
		exit 0
	fi
	panes | while read name dead; do
		log=$LOGDIR/$name-build.log
		if [ "$dead" = 0 ]; then state=running; else state=ended; fi
		wrote=`ls -l "$log" | awk '{ print $6, $7, $8 }'`
		echo "$name: $state, log last written $wrote"
		tail -3 "$log" | cut -c1-200 | sed 's/^/    /'
	done
	;;
*)
	echo "usage: $0 start <name> <script> | status" >&2
	exit 2
	;;
esac

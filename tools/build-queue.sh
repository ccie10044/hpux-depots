#!/usr/bin/sh
# Run the jobs named in a list one after another on the build host. A line is
#   <script in /sd/xfer/recipes> <name>
# The job's output goes to /build/log/<name>-build.log, and the script leaves
# its result in /var/tmp/<name>-build.status, as every recipe does.
# The list is read again before each job, so a line added while the queue runs
# is picked up. A failed job does not stop the queue: the packages are
# independent.
#   build-queue.sh <list> [first-line]
# Start it through tmux-build.sh from a one-line script that names the list.
L=$1
n=${2:-1}
if [ ! -f "$L" ]; then
	echo "usage: build-queue.sh <list> [first-line]" >&2
	exit 2
fi
while :; do
	job=`sed -n "${n}p" "$L"`
	[ -n "$job" ] || break
	set -- $job
	s=$1
	p=$2
	echo "=== $n $p start: `date` ==="
	# Without this a script that cannot be opened would be reported with
	# the status the last build of that name left.
	rm -f /var/tmp/$p-build.status
	sh /sd/xfer/recipes/$s > /build/log/$p-build.log 2>&1
	rc=$?
	echo "=== $n $p: exit $rc `cat /var/tmp/$p-build.status 2>/dev/null` at `date` ==="
	n=`expr $n + 1`
done
echo "=== queue end before line $n: `date` ==="

#!/usr/bin/sh
# Run zsh's own test suite in the tree its depot was built from. Run as root
# on ama-hpux00 after build.sh. Nothing is installed.
#   sh test.sh [<srcdir> [<seconds>]]
# The suite takes two tools for granted that 11.11 does not have. Both go
# first on the path, in a directory of their own.
# It compares with "diff -a". HP's diff has no -a, and with it all 50 test
# scripts fail at their first comparison. GNU diff from the diffutils depot
# stands in, under the name diff.
# It pauses with "sleep 0.1" and "sleep 0.333". HP's sleep takes whole
# seconds: it prints "bad character in argument" and does not pause. The job
# control test that signals four background jobs then sends its hangup while
# a job is still a copy of the shell, and zsh on any system loses a hangup
# that arrives then. A sleep that takes a fraction is compiled here.
#
# C02cond compares the time of a file it touches with the time of one its
# setup touched, with no pause between the two. File times on 11.11 are whole
# seconds, so its -nt and -ot tests fail in a run where both fall in one clock
# second. c02-window.sh runs that script alone and prints the two times.
#
# One test script that waits for ever would hold the whole suite. The watcher
# below stops a test script, and everything it started, when it has run for
# <seconds> (1800 if not given), and the summary names it.
#
# The harness stops a test script at its first failed test, so a failed
# script says nothing about the tests behind that one. ZTST_continue=1 makes
# it go on, and the summary lists every failed test.
src=${1:-/build/src/zsh-5.9.3}
limit=${2:-1800}
G=/opt/diffutils/bin/diff
[ -x $G ] || G=/build/pkg/diffutils-3.12/opt/diffutils/bin/diff
B=/build/tmp/zsh-test-bin
CC=/usr/local/pa20_32/bin/gcc
PERL=/opt/perl/bin/perl
st=/var/tmp/zsh-check-build.status
log=/build/log/zsh-check.log
stopped=/build/log/zsh-check.stopped
[ -x $G ] || { echo "CHECK_FAIL:no GNU diff" > $st; exit 1; }
mkdir -p $B
[ ! -h $B/diff ] || rm -f $B/diff
ln -s $G $B/diff
cat > $B/sleep.c << 'EOF'
/* Sleep for a number of seconds that can have a fraction. */
#include <stdlib.h>
#include <sys/time.h>
int main(int argc, char **argv)
{
    double s = argc > 1 ? atof(argv[1]) : 0;
    struct timeval tv;
    tv.tv_sec = (long) s;
    tv.tv_usec = (long) ((s - tv.tv_sec) * 1000000);
    select(0, 0, 0, 0, &tv);
    return 0;
}
EOF
# A sleep from an earlier run can still be running, and HP-UX does not write
# to a program that is ("Text file busy"). The old one is moved out of the way.
[ ! -f $B/sleep ] || mv $B/sleep $B/sleep.old.$$
$CC -O1 -o $B/sleep $B/sleep.c && $B/sleep 0.2 ||
  { echo "CHECK_FAIL:no sleep that takes a fraction" > $st; exit 1; }
rm -f $B/sleep.old.$$ 2> /dev/null
PATH="$B:/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/usr/local/bin"
export PATH
unset SHLIB_PATH || true
ZTST_continue=1
export ZTST_continue
# Keep the log of the run before this one.
[ ! -f "$log" ] || mv "$log" "$log.prev"
rm -f "$stopped"
cd "$src" || { echo "CHECK_FAIL:no tree $src" > $st; exit 1; }

$PERL - "$limit" "$stopped" << 'EOF' &
use strict; use warnings;
$ENV{UNIX95} = 1;	# HP's ps takes -o only with this set
my ($limit, $out) = @ARGV;
my %first;	# a test script's own shell, "pid name" => when it was first seen
# The script below ends the watcher with TERM when the suite is over. A stop
# that is under way is finished first.
my $end = 0;
$SIG{TERM} = sub { $end = 1 };
while (!$end) {
    sleep 10;
    last if getppid() == 1;	# the script that started this watcher is gone
    my (%parent, %test);
    for (`ps -e -o pid,ppid,args`) {
        my ($pid, $ppid, @args) = split;
        next unless $pid =~ /^\d+$/;
        $parent{$pid} = $ppid;
        $test{$pid} = $1 if "@args" =~ m{/Src/zsh \+Z -f \./ztst\.zsh \./(\S+\.ztst)$};
    }
    my $now = time;
    my %live;
    # A shell the test script forked has the same arguments and a parent
    # that has them too.
    for my $pid (grep { !exists $test{ $parent{$_} } } keys %test) {
        my $key = "$pid $test{$pid}";
        $live{$key} = 1;
        $first{$key} ||= $now;
        next if $now - $first{$key} < $limit;
        my %stop = ($pid => 1);
        for (1 .. 8) { for my $p (keys %parent) { $stop{$p} = 1 if $stop{ $parent{$p} }; } }
        my @pids = sort { $a <=> $b } keys %stop;
        open my $h, '>>', $out or die "$out: $!\n";
        printf $h "%s: stopped after %d s, processes %s\n", $test{$pid}, $now - $first{$key}, "@pids";
        close $h;
        kill 'TERM', @pids;
        sleep 3;
        # An interactive zsh under a pty does not end on TERM.
        kill 'KILL', grep { kill 0, $_ } @pids;
        delete $live{$key};
    }
    delete $first{$_} for grep { !$live{$_} } keys %first;
}
EOF
watcher=$!

echo "=== zsh: make check in $src with `diff --version | sed -n 1p`, start `date` ==="
/opt/gmake/bin/make -k check < /dev/null > "$log" 2>&1
rc=$?
kill $watcher 2> /dev/null
echo "=== zsh: make check exit $rc at `date` ==="
echo "--- summary"
grep "successful test script" "$log" | cut -c1-160
echo "--- failed test scripts"
grep -E "^\./[A-Z][0-9]+[A-Za-z_0-9-]*\.ztst: test (failed|XPassed)\." "$log" | sort -u | cut -c1-150
echo "--- failed tests, and tests that passed against expectation"
grep -E "^(Test \./[^ ]* (failed: |was expected to fail)|Was testing: )" "$log" | cut -c1-150
# A test shell that dies prints no result line, and the count of failures at
# the end is the only other sign of it.
echo "--- test scripts that started and gave no result: the test shell died"
grep -E "^\./[A-Z][0-9]+[A-Za-z_0-9-]*\.ztst: starting\." "$log" | cut -d: -f1 | sort > /build/tmp/zsh-started.$$
grep -E "^\./[A-Z][0-9]+[A-Za-z_0-9-]*\.ztst: (all tests successful|test failed|test XPassed|skipped)" "$log" |
  cut -d: -f1 | sort > /build/tmp/zsh-ended.$$
comm -23 /build/tmp/zsh-started.$$ /build/tmp/zsh-ended.$$
rm -f /build/tmp/zsh-started.$$ /build/tmp/zsh-ended.$$
echo "--- test scripts the watcher stopped after $limit s"
[ ! -f "$stopped" ] || cat "$stopped"
echo "--- skipped test scripts"
grep -E "^\./[A-Z][0-9]+[A-Za-z_0-9-]*\.ztst: skipped" "$log" | cut -c1-150
echo "CHECK_DONE:$rc" > $st

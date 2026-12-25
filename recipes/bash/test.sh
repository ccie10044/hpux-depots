#!/usr/bin/sh
# Run bash's own test suite in the tree its depot was built from and sum it
# up. Run as root on ama-hpux00 after build.sh. Nothing is installed.
#   sh test.sh [<srcdir>]
# A test script prints the differences between its output and the expected
# output, so a script that prints nothing has passed. The summary names the
# scripts that print lines; docs/journey-2026-12-22.md says why they do on
# 11.11.
#
# procsub.tests reads one process substitution five times inside a function.
# On 11.11 "<(...)" is a named pipe. The test expects the pipe to be gone
# after the first read, which is so once bash has collected the writer's exit
# status. Here the second read usually comes first, and opening a named pipe
# that no one will write to again waits for ever. The watcher below stops
# that test, and only that test, when it has run for a minute.
src=${1:-/build/src/bash-5.3}
PERL=/opt/perl/bin/perl

$PERL - << 'EOF' &
use strict; use warnings;
$| = 1;
$ENV{UNIX95} = 1;	# HP's ps takes -o only with this set
my $seen = 0;
while (1) {
    sleep 10;
    exit 0 if getppid() == 1;	# the script that started this watcher is gone
    my (%parent, %test);
    for (`ps -e -o pid,ppid,args`) {
        my ($pid, $ppid, @args) = split;
        next unless $pid =~ /^\d+$/;
        $parent{$pid} = $ppid;
        $test{$pid} = 1 if "@args" =~ m{/bash \./procsub\.tests$};
    }
    if (!%test) { $seen = 0; next; }
    next if ++$seen < 6;
    # The test's own shell, and everything that shell started.
    my %stop = map { $_ => 1 } grep { !$test{ $parent{$_} } } keys %test;
    for (1 .. 8) { for my $pid (keys %parent) { $stop{$pid} = 1 if $stop{ $parent{$pid} }; } }
    my @pids = sort { $a <=> $b } keys %stop;
    print "procsub.tests has run for a minute: stopping @pids\n";
    kill 'TERM', @pids;
    sleep 2;
    # bash names the pipe after the process that made it.
    for my $pid (@pids) {
        for my $pipe (glob(sprintf "/tmp/sh-np.?%05d", $pid)) {
            unlink $pipe if -p $pipe;
        }
    }
    $seen = 0;
}
EOF
watcher=$!

sh /sd/xfer/tools/make-check.sh bash "$src" tests
kill $watcher 2> /dev/null

echo "--- by test script"
$PERL - /build/log/bash-check.log << 'EOF'
use strict; use warnings;
my $log = shift;
open my $h, '<', $log or die "$log: $!\n";
my (@order, %lines, $cur);
while (my $l = <$h>) {
    if ($l =~ /^(run-[A-Za-z0-9_+-]+)$/) { $cur = $1; push @order, $cur; $lines{$cur} = 0; next; }
    next if !defined $cur || $l =~ /^warning: /;
    $lines{$cur}++;
}
my @differ = grep { $lines{$_} } @order;
printf "%d test scripts ran; %d printed nothing; %d printed lines:\n", scalar @order, @order - @differ, scalar @differ;
printf "  %-20s %5d lines\n", $_, $lines{$_} for @differ;
EOF

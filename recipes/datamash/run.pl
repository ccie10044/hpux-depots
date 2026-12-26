#!/opt/perl/bin/perl
# recipes/datamash/run.pl: start one program of the smoke test, of the probe
# or of the suite with a time limit and an environment of the test's own.
# The model is recipes/autoconf/run.pl.
#
#   perl run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment of the program is made here, from nothing: PATH as this
# script has it, HOME and TMPDIR at <home>, LC_ALL=C, and the NAME=value words
# in front of the program. Nothing else gets through: datamash reads the
# locale variables and hands PATH to the "sh -c" that starts sort, GNU sort
# reads TMPDIR and _POSIX2_VERSION, and HP's sh reads ENV.
# (%ENV is assigned as a whole. "delete $ENV{NAME}" would leave NAME set and
# empty in the child: this libc has no unsetenv().)
#
# The program runs in <directory>. Standard input is the caller's, so a test
# writes "< file"; it is not changed here.
#
# The program is the leader of a process group of its own, and so are the sh
# and the sort it starts. When the time is up the group gets TERM, and KILL
# five seconds later, by its group id, which is the process id of the program
# this script started: nothing is looked up by name. The same happens when
# this script is told to stop (HUP, INT, TERM). A program that ends before
# its sort does (datamash stops at a value that is no number while sort is
# still writing) gives that sort two seconds; a group that still has a member
# then is stopped the same way and counted as a failure.
#
# Exit status: the program's; 128 + the signal number when a signal ended it;
# 124 when the time was up; 125 for a group that outlived the program; 126
# when the program could not be started.
use strict;
use warnings;
use POSIX ();

my ($secs, $dir, $home, @cmd) = @ARGV;
my %set;
while (@cmd && $cmd[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)=(.*)$/s) {
    $set{$1} = $2;
    shift @cmd;
}
if (!defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir ||
    !defined $home || !@cmd) {
    die "usage: run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]\n";
}
-d $home or die "run.pl: no directory $home\n";
chdir $dir or die "run.pl: chdir $dir: $!\n";

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C', %set);

my $pid = fork();
defined $pid or die "run.pl: fork: $!\n";
if ($pid == 0) {
    $SIG{$_} = 'DEFAULT' for qw(TERM HUP INT ALRM PIPE);
    if (!POSIX::setpgid(0, 0)) {
        print STDERR "run.pl: setpgid: $!\n";
        POSIX::_exit(126);
    }
    {
        no warnings 'exec';
        exec { $cmd[0] } @cmd or print STDERR "run.pl: exec $cmd[0]: $!\n";
    }
    POSIX::_exit(126);
}
# The same call from this side, so that the group exists before the first
# signal can be sent to it. One of the two calls is the one that counts.
POSIX::setpgid($pid, $pid);

# Does the group still have a member after <n> tenths of a second?
sub group_left {
    my ($n) = @_;
    for (1 .. $n) {
        return 0 if !kill(0, -$pid);
        select(undef, undef, undef, 0.1);
    }
    return kill(0, -$pid) ? 1 : 0;
}

# Stop the group: TERM, five seconds, KILL. Returns 1 when it is gone.
sub stop_group {
    kill 'TERM', -$pid;
    return 1 if !group_left(50);
    kill 'KILL', -$pid;
    return group_left(50) ? 0 : 1;
}

my $why = '';
$SIG{ALRM} = sub {
    kill(($why eq '' ? 'TERM' : 'KILL'), -$pid);
    $why = 'time' if $why eq '';
    alarm 5;
};
for my $s (qw(TERM HUP INT)) {
    $SIG{$s} = sub { $why = "signal $s"; kill 'TERM', -$pid; alarm 5; };
}
alarm $secs;
my $got;
do {
    $got = waitpid($pid, 0);
} while ($got == -1 && $!{EINTR});
my $status = $?;
alarm 0;

if ($why ne '') {
    my $gone = stop_group();
    print STDERR "run.pl: stopped after $why (limit $secs s): @cmd\n";
    print STDERR "run.pl: the process group $pid still has a member\n" if !$gone;
    exit 124;
}
if (group_left(20)) {
    my $gone = stop_group();
    print STDERR "run.pl: the program ended and left processes in its group $pid: @cmd\n";
    print STDERR "run.pl: the process group $pid still has a member\n" if !$gone;
    exit 125;
}
if ($status & 127) {
    print STDERR "run.pl: signal ", ($status & 127), " ended: @cmd\n";
    exit 128 + ($status & 127);
}
exit($status >> 8);

#!/opt/perl/bin/perl
# recipes/groff/run.pl: start one program of the groff recipe with a time
# limit and an environment of the recipe's own.
#
#   perl run.pl file      <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#   perl run.pl in=<file> <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# Every program the recipe starts for a check goes through here: the probe,
# /usr/bin/env, groff and all it starts, the scripts of the depot.
#
# The environment is made here, from nothing:
#   PATH                 as the caller has it
#   HOME, TMPDIR         <home>
#   LC_ALL=C  TZ=UTC0
# and then the NAME=value words in front of the program. Nothing else gets
# through. That is the point of it for groff, which reads GROFF_BIN_PATH,
# GROFF_COMMAND_PREFIX, GROFF_ENCODING, GROFF_FONT_PATH, GROFF_NO_SGR,
# GROFF_TMAC_PATH, GROFF_TMPDIR, GROFF_TYPESETTER, GROPS_PROLOGUE,
# SOURCE_DATE_EPOCH, LESSCHARSET, HOME, TMPDIR and the locale.
#
# (A list of names to take out would have to be right for every release.
# The installed perl also deletes a variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty.
# Assigning a whole new list to %ENV empties the environment first.)
#
# A program below /opt/groff is not started, and no variable may point
# there: the test is of the staged programs, and a groff that somebody
# installed while the build ran would answer in their place. -U (unsafe
# mode: .sy, .open and .pso of a document) is not passed on to a program
# whose name ends in groff, troff, nroff or pdfmom.
#
# "file": the program reads standard input from /dev/null and is the leader
# of a process group of its own. "in=<file>": the same, with standard input
# from that file.
#
# This script waits for the program with an alarm. When the time is up, the
# whole group gets TERM and five seconds later KILL, by its process group
# id, which is the process id of the program this script started: nothing is
# looked up by name. groff starts a pipeline of up to eight programs, all of
# them members of that group. The same happens when this script is told to
# stop (HUP, INT, TERM). After the program has ended, a group that still has
# a member is reported, stopped the same way and counted as a failure.
#
# Exit status: the program's; 128 + the signal number when a signal ended
# it; 124 when the time was up; 125 for a group that outlived the program;
# 126 when the program could not be started; 123 when this script refuses
# what it was asked. 123 and not die(): die() leaves with errno as the
# status when errno happens to be set.
use strict;
use warnings;
use POSIX ();

sub refuse {
    print STDERR "run.pl: @_\n";
    exit 123;
}

my ($mode, $secs, $dir, $home, @cmd) = @ARGV;
my %set;
while (@cmd && $cmd[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)=(.*)$/s) {
    $set{$1} = $2;
    shift @cmd;
}
my $input;
if (defined $mode && $mode =~ /^in=(.+)$/s) {
    $input = $1;
    $mode = 'file';
}
if (!defined $mode || $mode ne 'file' ||
    !defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir ||
    !defined $home || !@cmd) {
    refuse("usage: run.pl file|in=<file> <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]");
}
-d $home or refuse("no directory $home");
for my $w ($cmd[0], values %set) {
    refuse("$w is below /opt/groff") if $w =~ m!(?:^|:)/opt/groff(?:/|:|$)!;
}
if ($cmd[0] =~ m!(?:groff|troff|nroff|pdfmom)$! && grep { /^-[A-Za-z]*U/ && !/^-[PLdrmMFfTwWK]/ } @cmd[1 .. $#cmd]) {
    refuse("groff is not started in unsafe mode (-U)");
}
chdir $dir or refuse("chdir $dir: $!");

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (
    PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C',
    TZ => 'UTC0',
);
$ENV{$_} = $set{$_} for keys %set;

if (defined $input) {
    open STDIN, '<', $input or refuse("$input: $!");
} else {
    open STDIN, '<', '/dev/null' or refuse("/dev/null: $!");
}

my $pid = fork();
defined $pid or refuse("fork: $!");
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
# signal can be sent to it. One of the two calls is the one that counts;
# the other finds it done (or finds the child already another program).
POSIX::setpgid($pid, $pid);

# Stop the group of the program: TERM, two seconds, KILL. Returns 1 when
# no member is left afterwards.
sub stop_group {
    kill 'TERM', -$pid;
    for (1 .. 4) {
        return 1 if !kill(0, -$pid);
        select(undef, undef, undef, 0.5);
    }
    kill 'KILL', -$pid;
    for (1 .. 10) {
        return 1 if !kill(0, -$pid);
        select(undef, undef, undef, 0.5);
    }
    return 0;
}

my $why = '';
# The time limit: TERM to the group, and KILL five seconds later to a
# group that holds or ignores TERM.
$SIG{ALRM} = sub {
    kill(($why eq 'time' ? 'KILL' : 'TERM'), -$pid);
    $why = 'time';
    alarm 5;
};
for my $s (qw(TERM HUP INT)) {
    $SIG{$s} = sub { $why = "signal $s"; kill 'TERM', -$pid; };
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
if (kill(0, -$pid)) {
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

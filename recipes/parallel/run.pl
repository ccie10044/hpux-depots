#!/opt/perl/bin/perl
# recipes/parallel/run.pl: start one program of the parallel recipe with a
# time limit and an environment of the recipe's own.
#
#   perl run.pl file      <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#   perl run.pl in=<file> <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#   perl run.pl tty       <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment is made here, from nothing:
#   PATH                 as the caller has it
#   HOME, TMPDIR         <home>
#   SHELL                /usr/bin/sh
#   LC_ALL=C  TZ=UTC0
#   TERM=vt100           "tty" only
# and then the NAME=value words in front of the program. Nothing else gets
# through: Parallel reads PARALLEL, PARALLEL_HOME, PARALLEL_SHELL,
# PARALLEL_SSH, PARALLEL_REMOTE_TMPDIR, PARALLEL_ENV, XDG_CONFIG_HOME,
# XDG_CONFIG_DIRS, XDG_CACHE_HOME, HOME, SHELL, TMPDIR, COLUMNS and more.
# (A list of names to take out would not do: the installed perl deletes a
# variable with putenv("NAME="), because this libc has no unsetenv(), and
# the child would find the name set and empty. Assigning a whole new list to
# %ENV empties the environment first.)
#
# "file": standard input is /dev/null, and the program is the leader of a
# process group of its own. "in=<file>": the same, with standard input from
# that file. "tty": for a run in a tmux pane. The three standard files are
# left alone and the group of the program is made the foreground group of the
# terminal (a program in a background group is stopped at its first read
# from the terminal).
#
# When the time is up the whole group gets TERM and five seconds later KILL,
# by its process group id, which is the process id this script started:
# nothing is looked up by name. The same happens when this script is told to
# stop (HUP, INT, TERM). A program that has ended may leave a member of its
# group behind for a moment: Parallel measures the load in the background.
# Five seconds after its end a group that still has a member is reported,
# stopped the same way, and counted as a failure. A job of Parallel is the
# leader of a group of its own and is not in this one; build.sh looks for
# those in the process table.
#
# Exit status: the program's; 128 + the signal number when a signal ended
# it; 124 when the time was up; 125 for a group that outlived the program;
# 126 when the program could not be started; 123 when this script refuses
# what it was asked. Parallel itself ends with 0 to 101 or 255 (and with the
# status of a job for --halt now), so the numbers do not collide in the test.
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
if (!defined $mode || ($mode ne 'file' && $mode ne 'tty') ||
    !defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir ||
    !defined $home || !@cmd) {
    refuse("usage: run.pl file|in=<file>|tty <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]");
}
-d $home or refuse("no directory $home");
chdir $dir or refuse("chdir $dir: $!");

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (
    PATH => $path, HOME => $home, TMPDIR => $home, SHELL => '/usr/bin/sh',
    LC_ALL => 'C', TZ => 'UTC0',
);
$ENV{TERM} = 'vt100' if $mode eq 'tty';
$ENV{$_} = $set{$_} for keys %set;

my $tty;
if ($mode eq 'tty') {
    open $tty, '+<', '/dev/tty' or refuse("/dev/tty: $!");
} elsif (defined $input) {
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
    if ($mode eq 'tty') {
        # This process is in a background group until the call below has
        # been made, and a background group that changes the terminal gets
        # SIGTTOU unless it ignores it.
        $SIG{TTOU} = 'IGNORE';
        if (!defined POSIX::tcsetpgrp(fileno($tty), $$)) {
            print STDERR "run.pl: tcsetpgrp: $!\n";
            POSIX::_exit(126);
        }
        $SIG{TTOU} = 'DEFAULT';
        close $tty;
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

# The terminal goes back to the group of this script, which is in the
# background now and ignores SIGTTOU for good.
sub take_terminal {
    return if $mode ne 'tty';
    $SIG{TTOU} = 'IGNORE';
    defined POSIX::tcsetpgrp(fileno($tty), getpgrp())
        or print STDERR "run.pl: tcsetpgrp back: $!\n";
}

my $why = '';
# The time limit: TERM to the group, and KILL five seconds later to a
# group that holds or ignores TERM. Parallel takes the first TERM as "start
# no new job and wait for the running ones".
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
    take_terminal();
    print STDERR "run.pl: stopped after $why (limit $secs s): @cmd\n";
    print STDERR "run.pl: the process group $pid still has a member\n" if !$gone;
    exit 124;
}
for (1 .. 25) {
    last if !kill(0, -$pid);
    select(undef, undef, undef, 0.2);
}
if (kill(0, -$pid)) {
    my $gone = stop_group();
    take_terminal();
    print STDERR "run.pl: the program ended and left processes in its group $pid: @cmd\n";
    print STDERR "run.pl: the process group $pid still has a member\n" if !$gone;
    exit 125;
}
take_terminal();
if ($status & 127) {
    print STDERR "run.pl: signal ", ($status & 127), " ended: @cmd\n";
    exit 128 + ($status & 127);
}
exit($status >> 8);

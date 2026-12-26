#!/opt/perl/bin/perl
# recipes/screen/run.pl: start one program of the screen recipe with a time
# limit and an environment of the recipe's own.
#
#   perl run.pl file <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#   perl run.pl tty  <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# Every program the recipe starts for a check goes through here: the probe,
# the two unit tests, /usr/bin/env, and screen itself. It is recipes/tig/run.pl
# with another environment and with one more thing to know (the third
# paragraph from below).
#
# The environment is made here, from nothing:
#   PATH                 as the caller has it
#   HOME, TMPDIR         <home>
#   LC_ALL=C  TZ=UTC0
#   TERM=vt100           "tty" only. The pane's own TERM is tmux's name for
#                        itself; vt100 is the description the screen checks
#                        of the other recipes ran with.
# and then the NAME=value words in front of the program. Nothing else gets
# through: no STY, SCREENDIR, SCREENRC, SCREENCAP or WINDOW of a Screen the
# recipe may run in, and no COLUMNS and LINES, which HP's sh exports into a
# pane and which an attaching screen believes. (Assigning a whole new list
# to %ENV empties the environment first; the installed perl deletes a
# single variable with putenv("NAME="), which leaves it set and empty.)
#
# <home> has to be under /build/tmp: screen makes its socket directory in
# HOME when SCREENDIR is not set, and reads HOME/.screenrc when SCREENRC is
# not. SCREENDIR and SCREENRC may not name anything under /opt/screen.
#
# "file": the program reads standard input from /dev/null and is the leader
# of a process group of its own.
#
# "tty": for a program that draws on the terminal of a tmux pane. Standard
# input, output and error are left alone. The program is the leader of a
# process group of its own here too, and that group is made the foreground
# group of the terminal before the program starts (tcsetpgrp(), with
# SIGTTOU ignored for that one call, as a shell with job control does it):
# a program in a background group is stopped at its first read from the
# terminal. When the program has ended this script takes the terminal back
# for its own group.
#
# In both forms this script waits for the program with an alarm. When the
# time is up, the whole group gets TERM and five seconds later KILL, by its
# process group id, which is the process id of the program this script
# started: nothing is looked up by name. The same happens when this script
# is told to stop (HUP, INT, TERM). After the program has ended, a group
# that still has a member is reported, stopped the same way and counted as
# a failure.
#
# A screen that starts a session forks a server, and "screen -dmS name" ends
# at once while that server is still in its process group: it leaves the
# group with setsid() a moment later, when it has read its screenrc. So a
# group that outlives the program gets fifteen seconds to become empty
# before it is a failure. The server itself is out of reach of this script
# then; the recipe stops it by the process id in the name of its socket.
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
if (!defined $mode || ($mode ne 'file' && $mode ne 'tty') ||
    !defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir ||
    !defined $home || !@cmd) {
    refuse("usage: run.pl file|tty <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]");
}
index($home, '/build/tmp/') == 0 && -d $home
    or refuse("$home is not a directory under /build/tmp");
for my $n (qw(SCREENDIR SCREENRC)) {
    defined $set{$n} && index($set{$n}, '/opt/screen') == 0
        and refuse("$n names $set{$n}, a file of the installed depot");
}
chdir $dir or refuse("chdir $dir: $!");

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (
    PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C',
    TZ => 'UTC0',
);
$ENV{TERM} = 'vt100' if $mode eq 'tty';
$ENV{$_} = $set{$_} for keys %set;

my $tty;
if ($mode eq 'tty') {
    open $tty, '+<', '/dev/tty' or refuse("/dev/tty: $!");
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
# signal can be sent to it. One of the two calls is the one that counts;
# the other finds it done (or finds the child already another program).
POSIX::setpgid($pid, $pid);

# Wait up to that many half seconds for the group to be empty.
sub group_empty {
    my ($n) = @_;
    for (1 .. $n) {
        return 1 if !kill(0, -$pid);
        select(undef, undef, undef, 0.5);
    }
    return !kill(0, -$pid);
}

# Stop the group of the program: TERM, two seconds, KILL. Returns true when
# no member is left afterwards.
sub stop_group {
    kill 'TERM', -$pid;
    return 1 if group_empty(4);
    kill 'KILL', -$pid;
    return group_empty(10);
}

# The terminal goes back to the group of this script. The group of the
# program was the foreground one, so this script is in a background group
# now and ignores SIGTTOU for good: it only waits and reports from here on.
sub take_terminal {
    return if $mode ne 'tty';
    $SIG{TTOU} = 'IGNORE';
    defined POSIX::tcsetpgrp(fileno($tty), getpgrp())
        or print STDERR "run.pl: tcsetpgrp back: $!\n";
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
    take_terminal();
    print STDERR "run.pl: stopped after $why (limit $secs s): @cmd\n";
    print STDERR "run.pl: the process group $pid still has a member\n" if !$gone;
    exit 124;
}
if (!group_empty(30)) {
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

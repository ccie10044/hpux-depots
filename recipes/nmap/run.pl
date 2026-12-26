#!/opt/perl/bin/perl
# recipes/nmap/run.pl: start one program of the smoke test with a time
# limit, an environment of the test's own and no terminal.
#
#   perl run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment of the program is made here, from nothing: PATH as the
# recipe set it, HOME and TMPDIR at <home>, LC_ALL=C, TZ=UTC0, and the
# NAME=value words in front of the program. Nothing else gets through. That
# is the point of it for this package. The programs read
#   NMAP_PRIVILEGED, NMAP_UNPRIVILEGED, NPING_PRIVILEGED,
#   NPING_UNPRIVILEGED      whether raw sockets are used
#   NMAP_ARGS, NMAPDIR      more options, the directory of the data files
#   HOME, TMPDIR            nselib and Lua's os.tmpname
# and the OpenSSL inside them reads RANDFILE, OPENSSL_CONF, SSL_CERT_FILE
# and SSL_CERT_DIR. A test sets the ones it means to set and has none of
# the others, whatever the shell that started the build had.
#
# (Assigning a whole new list to %ENV empties the environment first. The
# installed perl deletes a single variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty.)
#
# One word is for this script and does not reach the program:
#   RUN_STDIN=<file>   standard input of the program; /dev/null without it
#
# The program runs in <directory> as the leader of a session of its own, so
# it has no controlling terminal: nmap opens /dev/tty to read keys while a
# scan runs. This script waits for it with an alarm. When the time is up,
# the whole process group gets TERM and five seconds later KILL, by its
# process group id, which is the process id of the program this script
# started: nothing is looked up by name. The same happens when this script
# is told to stop (HUP, INT, TERM); that is how the recipe ends a program
# it started in the background, and the alarm ends it when the recipe is
# not there any more. After the program has ended, a group that still has a
# member is reported, stopped the same way and counted as a failure.
#
# Exit status: the program's; 128 + the signal number when a signal ended
# it; 124 when the time was up or this script was told to stop; 125 for a
# group that outlived the program; 126 when the program could not be
# started; 123 when this script refuses what it was asked. 123 and not
# die(): die() leaves with errno as the status when errno happens to be set.
use strict;
use warnings;
use POSIX ();

sub refuse {
    print STDERR "run.pl: @_\n";
    exit 123;
}

my ($secs, $dir, $home, @cmd) = @ARGV;
my %set;
while (@cmd && $cmd[0] =~ /^([A-Za-z_][A-Za-z0-9_]*)=(.*)$/s) {
    $set{$1} = $2;
    shift @cmd;
}
if (!defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir ||
    !defined $home || !@cmd) {
    refuse("usage: run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]");
}
my $stdin = exists $set{RUN_STDIN} ? $set{RUN_STDIN} : '/dev/null';
my %env = %set;
delete @env{qw(RUN_STDIN)};

-d $home or refuse("no directory $home");
chdir $dir or refuse("chdir $dir: $!");

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (
    PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C',
    TZ => 'UTC0',
);
$ENV{$_} = $env{$_} for keys %env;

open STDIN, '<', $stdin or refuse("$stdin: $!");

my $pid = fork();
defined $pid or refuse("fork: $!");
if ($pid == 0) {
    $SIG{$_} = 'DEFAULT' for qw(TERM HUP INT ALRM PIPE);
    if (!defined POSIX::setsid()) {
        print STDERR "run.pl: setsid: $!\n";
        POSIX::_exit(126);
    }
    {
        no warnings 'exec';
        exec { $cmd[0] } @cmd or print STDERR "run.pl: exec $cmd[0]: $!\n";
    }
    POSIX::_exit(126);
}

# A signal to the group; to the process alone in the moment before it has
# made its session.
sub signal_program {
    my ($sig) = @_;
    kill($sig, -$pid) or kill($sig, $pid);
}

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
    signal_program($why eq '' ? 'TERM' : 'KILL');
    $why = 'time' if $why eq '';
    alarm 5;
};
for my $s (qw(TERM HUP INT)) {
    $SIG{$s} = sub {
        $why = "signal $s" if $why eq '';
        signal_program('TERM');
        alarm 5;
    };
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

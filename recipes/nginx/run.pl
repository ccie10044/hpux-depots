#!/opt/perl/bin/perl
# recipes/nginx/run.pl: start one program of the smoke test with a time
# limit and an environment of the test's own. The code of
# recipes/nrpe/run.pl without its RUN_USER and RUN_EXEC.
#
#   perl run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment of the program is made here, from nothing: PATH as the
# recipe set it, HOME and TMPDIR at <home>, LC_ALL=C, and the NAME=value
# words in front of the program. Nothing else gets through. What the
# programs of this test would read otherwise: nginx reads NGINX (the
# descriptors a new binary inherits), TZ, and through the OpenSSL inside it
# OPENSSL_CONF, RANDFILE, SSL_CERT_FILE and SSL_CERT_DIR; curl reads a dozen
# names, http_proxy among them.
#
# (The installed perl deletes a variable with putenv("NAME="), because this
# libc has no unsetenv(): the child would find the name set and empty.
# Assigning a whole new list to %ENV empties the environment first.)
#
# One word is for this script and does not reach the program:
#   RUN_STDIN=<file>   standard input of the program; /dev/null without it
#
# There is no form without a second process. nginx sets a handler for
# SIGALRM and calls setitimer() in the master and in the workers, so an
# alarm set in front of an exec would not end it. This script waits for the
# program with an alarm of its own.
#
# The program runs in <directory> as the leader of a process group of its
# own. The master process of nginx with "daemon off" stays in that group,
# and so do its workers. When the time is up, the whole group gets TERM and
# five seconds later KILL, by its process group id, which is the process id
# of the program this script started: nothing is looked up by name. The
# same happens when this script is told to stop (HUP, INT, TERM). After the
# program has ended, a group that still has a member (a worker that outlived
# its master) is reported, stopped the same way and counted as a failure of
# the test.
#
# Exit status: the program's; 128 + the signal number when a signal ended
# it; 124 when the time was up or this script was told to stop; 125 for a
# group that outlived the program; 126 when the program could not be
# started.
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
my $stdin = exists $set{RUN_STDIN} ? $set{RUN_STDIN} : '/dev/null';
my %env = %set;
delete $env{RUN_STDIN};

-d $home or die "run.pl: no directory $home\n";
chdir $dir or die "run.pl: chdir $dir: $!\n";

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C');
$ENV{$_} = $env{$_} for keys %env;

open STDIN, '<', $stdin or die "run.pl: $stdin: $!\n";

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

#!/opt/perl/bin/perl
# recipes/lftp/run.pl: start one program of the smoke test with a time
# limit, an environment of the test's own and no terminal. It is
# recipes/nmap/run.pl with the names lftp reads, RUN_PIDFILE, and the grace
# for a lookup child below.
#
#   perl run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment of the program is made here, from nothing: PATH as the
# recipe set it, HOME and TMPDIR at <home>, LC_ALL=C, TZ=UTC0, and the
# NAME=value words in front of the program. Nothing else gets through. That
# is the point of it for this package. lftp reads
#   http_proxy, https_proxy, ftp_proxy, no_proxy   where it connects to
#   LFTP_HOME, XDG_CONFIG_HOME, XDG_DATA_HOME, XDG_CACHE_HOME, HOME
#                          its rc file, history, transfer log
#   LFTP_PASSWORD, LFTP_MODULE_PATH, LS_COLORS, TIME_STYLE, SHELL, PAGER,
#   EDITOR, TERM, COLUMNS
# and the OpenSSL inside it RANDFILE, OPENSSL_CONF, SSL_CERT_FILE and
# SSL_CERT_DIR. A test sets the ones it means to set and has none of the
# others, whatever the shell that started the build had.
#
# (Assigning a whole new list to %ENV empties the environment first. The
# installed perl deletes a single variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty.)
#
# Three words are for this script and do not reach the program:
#   RUN_STDIN=<file>    standard input of the program; /dev/null without it
#   RUN_PIDFILE=<file>  the program's process id is written there
#   RUN_TTY=1           for the run in a tmux pane: the program keeps the
#                       terminal, its session and the process group of this
#                       script, and only the program itself gets a signal
#
# The program runs in <directory> as the leader of a session of its own, so
# it has no controlling terminal: lftp opens /dev/tty for a question. This
# script waits for it with an alarm. When the time is up, the whole process
# group gets TERM and five seconds later KILL, by its process group id,
# which is the process id of the program this script started: nothing is
# looked up by name. The same happens when this script is told to stop (HUP,
# INT, TERM); that is how the recipe ends a program it started in the
# background, and the alarm ends it when the recipe is not there any more.
# After the program has ended, a group that still has a member after three
# seconds is reported, stopped the same way and counted as a failure. (The
# lookup child of lftp ends by itself right after it has written its
# answer.) An lftp that moved itself to the background has made a session of
# its own and is not found here: the recipe looks for it with ps.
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
my $pidfile = $set{RUN_PIDFILE};
my $tty = $set{RUN_TTY};
my %env = %set;
delete @env{qw(RUN_STDIN RUN_PIDFILE RUN_TTY)};

$tty && exists $set{RUN_STDIN} and refuse("RUN_TTY and RUN_STDIN exclude each other");
-d $home or refuse("no directory $home");
chdir $dir or refuse("chdir $dir: $!");

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (
    PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C',
    TZ => 'UTC0',
);
$ENV{$_} = $env{$_} for keys %env;

$tty or open STDIN, '<', $stdin or refuse("$stdin: $!");

my $pid = fork();
defined $pid or refuse("fork: $!");
if ($pid == 0) {
    $SIG{$_} = 'DEFAULT' for qw(TERM HUP INT ALRM PIPE);
    if (!$tty && !defined POSIX::setsid()) {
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

# Up to <n> half seconds for the group to be empty. Returns 1 when it is.
sub wait_empty {
    my ($n) = @_;
    for (1 .. $n) {
        return 1 if !kill(0, -$pid);
        select(undef, undef, undef, 0.5);
    }
    return !kill(0, -$pid);
}

# Stop the group of the program: TERM, two seconds, KILL. Returns 1 when
# no member is left afterwards.
sub stop_group {
    kill 'TERM', -$pid;
    return 1 if wait_empty(4);
    kill 'KILL', -$pid;
    return wait_empty(10);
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
if (defined $pidfile) {
    if (open my $p, '>', "$pidfile.new") {
        print $p "$pid\n";
        close $p;
        rename "$pidfile.new", $pidfile or print STDERR "run.pl: $pidfile: $!\n";
    }
    else {
        print STDERR "run.pl: $pidfile.new: $!\n";
    }
}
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
if (!wait_empty(6)) {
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

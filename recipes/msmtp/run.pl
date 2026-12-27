#!/opt/perl/bin/perl
# recipes/msmtp/run.pl: start one program of the smoke test with a time
# limit and an environment of the test's own.
#
#   perl run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment of the program is made here, from nothing: PATH as the
# recipe set it, HOME and TMPDIR at <home>, XDG_CONFIG_HOME at <home>/xdg,
# LC_ALL=C, and the NAME=value words in front of the program. Nothing else
# gets through. That is the point of it for this package. msmtp reads
#   HOME, XDG_CONFIG_HOME   the user's configuration file, ~/.netrc
#   EMAIL, SMTPSERVER       an account made of the two when the
#                           configuration file has none
#   HOSTNAME                %H in "from" and "domain"
#   USER, LOGNAME           %U in "from"
#   TMPDIR                  hpux.patch: where the mail's header is kept
# and the OpenSSL inside it reads RANDFILE, OPENSSL_CONF, SSL_CERT_FILE and
# SSL_CERT_DIR. A test sets the ones it means to set and has none of the
# others, whatever the shell that started the build had.
#
# (A list of names to take out would have to be right for every release.
# The installed perl also deletes a variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty,
# and msmtp asks getenv("SMTPSERVER") only whether it is there. Assigning a
# whole new list to %ENV empties the environment first.)
#
# Three words are for this script and do not reach the program:
#   RUN_STDIN=<file>   standard input of the program; /dev/null without it
#   RUN_USER=<name>    the program runs as that user, with that user's
#                      group. The caller has to be root. msmtp skips its
#                      check of the configuration file's owner and mode
#                      when it runs as root (src/msmtp.c: securitycheck =
#                      (geteuid() != 0)), so the test of that check cannot
#                      be made as root. No su: nothing is written to
#                      /var/adm/sulog.
#   RUN_EXEC=1         no second process: this script sets the alarm and
#                      becomes the program. For the two servers of the
#                      test, which the recipe stops by the process id the
#                      shell has for them. The alarm stays across the exec.
#                      relay.pl sets one of its own; stunnel installs no
#                      handler for SIGALRM and no timer (recipes/stunnel/
#                      run.pl says where that was read), so the signal ends
#                      a stunnel that nobody stopped.
#
# Without RUN_EXEC the program runs in <directory> as the leader of a
# process group of its own, and this script waits for it with an alarm.
# When the time is up, the whole group gets TERM and five seconds later
# KILL, by its process group id, which is the process id of the program
# this script started: nothing is looked up by name. The same happens when
# this script is told to stop (HUP, INT, TERM). After the program has
# ended, a group that still has a member is reported, stopped the same way
# and counted as a failure of the test.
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
my $user = $set{RUN_USER};
my $become = $set{RUN_EXEC};
my %env = %set;
delete @env{qw(RUN_STDIN RUN_USER RUN_EXEC)};

-d $home or die "run.pl: no directory $home\n";
chdir $dir or die "run.pl: chdir $dir: $!\n";

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (PATH => $path, HOME => $home, TMPDIR => $home,
    XDG_CONFIG_HOME => "$home/xdg", LC_ALL => 'C');
$ENV{$_} = $env{$_} for keys %env;

open STDIN, '<', $stdin or die "run.pl: $stdin: $!\n";

my ($uid, $gid);
if (defined $user) {
    $> == 0 or die "run.pl: RUN_USER=$user needs root\n";
    my @pw = getpwnam($user);
    @pw or die "run.pl: no user $user\n";
    ($uid, $gid) = @pw[2, 3];
    $uid != 0 or die "run.pl: RUN_USER=$user is root\n";
}

# The group first, then the user: after setuid() the process may not change
# its group any more. Called in the process that becomes the program.
sub drop_user {
    return 1 if !defined $user;
    # The supplementary groups of root go as well where perl has
    # setgroups(); the test does not depend on them.
    eval { $) = "$gid $gid"; };
    POSIX::setgid($gid) or return 0;
    POSIX::setuid($uid) or return 0;
    return ($< == $uid && $> == $uid) ? 1 : 0;
}

if ($become) {
    $SIG{$_} = 'DEFAULT' for qw(TERM HUP INT ALRM PIPE);
    drop_user() or die "run.pl: cannot become user $user: $!\n";
    alarm $secs;
    {
        no warnings 'exec';
        exec { $cmd[0] } @cmd;
    }
    print STDERR "run.pl: exec $cmd[0]: $!\n";
    exit 126;
}

my $pid = fork();
defined $pid or die "run.pl: fork: $!\n";
if ($pid == 0) {
    $SIG{$_} = 'DEFAULT' for qw(TERM HUP INT ALRM PIPE);
    if (!POSIX::setpgid(0, 0)) {
        print STDERR "run.pl: setpgid: $!\n";
        POSIX::_exit(126);
    }
    if (!drop_user()) {
        print STDERR "run.pl: cannot become user $user: $!\n";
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

#!/opt/perl/bin/perl
# recipes/monplugins/run.pl: start one program of the smoke test with a time
# limit and an environment of the test's own. The code of
# recipes/nrpe/run.pl, and RUN_GRACE.
#
#   perl run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment of the program is made here, from nothing: PATH as the
# recipe set it, HOME and TMPDIR at <home>, LC_ALL=C, and the NAME=value
# words in front of the program. Nothing else gets through. What the plugins
# read from the environment:
#   - MP_CONFIG_FILE and NAGIOS_CONFIG_PATH, for --extra-opts
#     (lib/parse_ini.c), and MP_STATE_PATH and NAGIOS_PLUGIN_STATE_DIRECTORY
#     (plugins/check_snmp.d), for "check_snmp --rate". No run of the test
#     uses either.
#   - TZ, in the certificate check (plugins/sslutils.c).
#   - RANDFILE, OPENSSL_CONF, SSL_CERT_FILE and SSL_CERT_DIR, in the OpenSSL
#     inside check_curl, check_http, check_smtp, check_snmp and check_tcp. A
#     run that starts OpenSSL is given OPENSSL_CONF.
#   - http_proxy, no_proxy, all_proxy and their kind, in the libcurl inside
#     check_curl.
#   - SNMPCONFPATH, SNMP_PERSISTENT_DIR, MIBDIRS and MIBS, in the Net-SNMP
#     library inside check_snmp. The one run of it is given all four.
#   - TMPDIR, in check_log (hpux.patch).
#   - whatever ps, swapinfo, fping and ping read: cmd_run() hands its
#     environment on (lib/utils_cmd.c), spopen() gives LC_ALL=C and nothing
#     else (plugins/popen.c).
# A test sets the names it means to set and has none of the others,
# whatever the shell that started the build had.
#
# (A list of names to take out would have to be right for every release.
# The installed perl also deletes a variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty.
# Assigning a whole new list to %ENV empties the environment first.)
#
# Four words are for this script and do not reach the program:
#   RUN_STDIN=<file>   standard input of the program; /dev/null without it
#   RUN_USER=<name>    the program runs as that user, with that user's
#                      group. The caller has to be root. One run of the test
#                      uses it: check_icmp as the user bin, who may not open
#                      a raw socket. No su: nothing is written to
#                      /var/adm/sulog.
#   RUN_EXEC=1         no second process: this script sets the alarm and
#                      becomes the program. For what the test keeps running
#                      in the background (the stand-in server and agent,
#                      stunnel, the process check_procs counts), which the
#                      recipe stops by the process id the shell has for it.
#                      The alarm stays across the exec and ends a program that
#                      nobody stopped; srv.pl and agent.pl set their own at
#                      their start.
#                      The program is made the leader of a process group of
#                      its own first.
#   RUN_GRACE=<n>      members of the group may outlive the program by up to
#                      <n> seconds when they end by themselves. For
#                      check_fping: it ends at the line with the result, and
#                      the fping it started ends a moment after it.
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
my $grace = $set{RUN_GRACE} || 0;
my %env = %set;
delete @env{qw(RUN_STDIN RUN_USER RUN_EXEC RUN_GRACE)};

-d $home or die "run.pl: no directory $home\n";
chdir $dir or die "run.pl: chdir $dir: $!\n";

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C');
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
    if (!POSIX::setpgid(0, 0)) {
        print STDERR "run.pl: setpgid: $!\n";
        exit 126;
    }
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
for (1 .. 5 * $grace) {
    last if !kill(0, -$pid);
    select(undef, undef, undef, 0.2);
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

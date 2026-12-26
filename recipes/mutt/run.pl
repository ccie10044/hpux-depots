#!/opt/perl/bin/perl
# recipes/mutt/run.pl: start one program of the mutt recipe with a time limit
# and an environment of the recipe's own.
#
#   perl run.pl file <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#   perl run.pl tty  <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# Every program the recipe starts for a check goes through here: the probe,
# /usr/bin/env, the stand-in relay, stunnel, openssl, the perl of a check,
# and mutt and its helper programs.
#
# The environment is made here, from nothing:
#   PATH            as the caller has it
#   HOME, TMPDIR    <home>
#   LC_ALL=C  TZ=UTC0
#   TERM=vt100      "tty" only. The pane's own TERM is tmux's name for
#                   itself; vt100 is the description the screen checks of
#                   recipes/lynx, recipes/ckermit and recipes/tig ran with.
# and then the NAME=value words in front of the program. Nothing else gets
# through. mutt 2.5.0 reads (init.c, main.c, mutt_ssl.c, pgppubring.c and
# the curses library) HOME, MAIL, MAILDIR, MAILCAPS, TMPDIR, VISUAL, EDITOR,
# REPLYTO, EMAIL, USER, SHELL, XDG_CONFIG_HOME, TEXTDOMAINDIR, EGDSOCKET,
# RANDFILE, PGPPATH, LC_ALL, LANG, LC_CTYPE, TERM, TERMINFO, COLUMNS, LINES
# and ESCDELAY. COLUMNS and LINES, which HP's sh exports into a pane and
# curses would believe, do not get through either.
#
# (A list of names to take out would have to be right for every release.
# The installed perl also deletes a variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty.
# Assigning a whole new list to %ENV empties the environment first.)
#
# Three words among the NAME=value words are for this script and do not
# reach the program:
#   RUN_STDIN=<file>    "file" only: standard input of the program;
#                       /dev/null without it
#   RUN_PIDFILE=<file>  the process id of the program is written there (as
#                       <file>.tmp first, then renamed) before this script
#                       waits for it, for a check that sends the program a
#                       signal by that number
#   RUN_EXEC=1          "file" only, for a program the recipe keeps running
#                       behind its checks and stops by its process id: no
#                       second process. This script sets the alarm and
#                       becomes the program, so the id the shell has is the
#                       program's, and the alarm ends a program that has no
#                       time limit of its own (the default action of
#                       SIGALRM; relay.pl has its own handler).
#
# A program named mutt is started only with -n and with -F and a file that
# is not under /opt/mutt: the staged program must not read the Muttrc of an
# installed depot, and without -F it would look for one under HOME. In a
# pane it is started only with TERMINFO among the NAME=value words: the
# terminal description comes from the ncurses the recipe names, and a
# missing one is found here and not as an empty screen.
#
# "file": the program reads standard input from /dev/null or RUN_STDIN and
# is the leader of a process group of its own.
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
# a failure. (The program mutt starts for $sendmail is not in that group:
# sendlib.c send_msg() calls setsid() for it. recipes/mutt/sendmail.pl has
# an alarm of its own for that reason.)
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
my $stdin = exists $set{RUN_STDIN} ? $set{RUN_STDIN} : '/dev/null';
my $pidfile = $set{RUN_PIDFILE};
my $become = $set{RUN_EXEC};
my %env = map { $_ => $set{$_} }
    grep { $_ ne 'RUN_STDIN' && $_ ne 'RUN_PIDFILE' && $_ ne 'RUN_EXEC' } keys %set;
if ($mode eq 'tty' && (exists $set{RUN_STDIN} || $become)) {
    refuse("RUN_STDIN and RUN_EXEC are for the form \"file\"");
}
-d $home or refuse("no directory $home");
if ($cmd[0] =~ m!(?:^|/)mutt$!) {
    my ($n, $rc) = (0, undef);
    for my $i (1 .. $#cmd) {
        last if $cmd[$i] eq '--';
        $n = 1 if $cmd[$i] eq '-n';
        $rc = $cmd[$i + 1] if $cmd[$i] eq '-F' && $i < $#cmd;
    }
    $n or refuse("mutt is not started without -n");
    defined $rc or refuse("mutt is not started without -F and a file");
    index($rc, '/opt/mutt') == 0
        and refuse("-F names $rc, a file of the installed depot");
    if ($mode eq 'tty') {
        defined $env{TERMINFO} or refuse("mutt is not started in a pane without TERMINFO");
    }
}
chdir $dir or refuse("chdir $dir: $!");

my $path = defined $ENV{PATH} ? $ENV{PATH} : '/usr/bin';
%ENV = (PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C', TZ => 'UTC0');
$ENV{TERM} = 'vt100' if $mode eq 'tty';
$ENV{$_} = $env{$_} for keys %env;

my $tty;
if ($mode eq 'tty') {
    open $tty, '+<', '/dev/tty' or refuse("/dev/tty: $!");
} else {
    open STDIN, '<', $stdin or refuse("$stdin: $!");
}

# The process id of the program, for the check that signals it.
sub note_pid {
    my ($p) = @_;
    return 1 if !defined $pidfile;
    open my $fh, '>', "$pidfile.tmp" or return 0;
    print $fh "$p\n";
    close $fh or return 0;
    return rename("$pidfile.tmp", $pidfile) ? 1 : 0;
}

if ($become) {
    $SIG{$_} = 'DEFAULT' for qw(TERM HUP INT ALRM PIPE);
    note_pid($$) or refuse("$pidfile: $!");
    alarm $secs;
    {
        no warnings 'exec';
        exec { $cmd[0] } @cmd;
    }
    print STDERR "run.pl: exec $cmd[0]: $!\n";
    exit 126;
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
note_pid($pid) or print STDERR "run.pl: $pidfile: $!\n";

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

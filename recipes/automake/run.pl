#!/opt/perl/bin/perl
# recipes/automake/run.pl: start one program of the smoke test with a time
# limit and an environment of the test's own.
#
#   perl run.pl <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# The environment of the program is made here, from nothing: PATH as the
# recipe set it, HOME and TMPDIR at <home>, LC_ALL=C, and the NAME=value
# words in front of the program. Nothing else gets through. That is the
# point of it for this package. automake and aclocal take their own files
# from variables first and from the compiled-in prefix second:
#   PERL5LIB               where perl finds Automake/*.pm (the programs put
#                          the compiled-in directory in front of it, and
#                          that directory does not exist while this runs)
#   AUTOMAKE_LIBDIR        the am fragments and the auxiliary scripts
#   ACLOCAL_AUTOMAKE_DIR   the macros of the release
#   ACLOCAL_PATH           more directories of third-party macros
#   AUTOMAKE_UNINSTALLED   the switch of the package's own test suite
#   AUTOCONF, AUTOM4TE     the autoconf that automake traces configure.ac
#                          with, the autom4te that aclocal does it with
#   WARNINGS, AUTOMAKE_JOBS, AUTOMAKE_HELP2MAN
# and the Autoconf they start reads AUTOM4TE_CFG, autom4te_perllibdir,
# AC_MACRODIR, trailer_m4, autom4te_buildauxdir and M4. A generated
# configure script reads CONFIG_SITE, CONFIG_SHELL, CC, CFLAGS, CPPFLAGS,
# LDFLAGS and LIBS, a generated Makefile reads MAKEFLAGS, TESTS, VERBOSE,
# AM_COLOR_TESTS and DESTDIR, perl reads PERL5OPT, and HP's sh reads ENV.
# A test sets the ones it means to set and has none of the others,
# whatever the shell that started the build had.
#
# (A list of names to take out would have to be right for every release.
# The installed perl also deletes a variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty,
# and aclocal asks only whether AUTOMAKE_UNINSTALLED and
# ACLOCAL_AUTOMAKE_DIR exist. Assigning a whole new list to %ENV empties
# the environment first.)
#
# The program runs in <directory>, reads standard input from /dev/null and
# is the leader of a process group of its own. This script waits for it
# with an alarm. aclocal starts autom4te, which starts m4; automake starts
# autoconf, which starts autom4te; a generated configure script starts the
# compiler, the programs it has just compiled and one sleep in the
# background, which it waits for; make starts the compiler and the test
# driver. When the time is up, the whole group gets TERM and five seconds
# later KILL, by its process group id, which is the process id of the
# program this script started: nothing is looked up by name. The same
# happens when this script is told to stop (HUP, INT, TERM). After the
# program has ended, a group that still has a member is reported, stopped
# the same way and counted as a failure of the test: a run that leaves
# something behind is not a clean run.
#
# Exit status: the program's; 128 + the signal number when a signal ended
# it; 124 when the time was up; 125 for a group that outlived the program;
# 126 when the program could not be started.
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
%ENV = (PATH => $path, HOME => $home, TMPDIR => $home, LC_ALL => 'C');
$ENV{$_} = $set{$_} for keys %set;

open STDIN, '<', '/dev/null' or die "run.pl: /dev/null: $!\n";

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

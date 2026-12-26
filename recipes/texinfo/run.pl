#!/opt/perl/bin/perl
# recipes/texinfo/run.pl: start one program of the texinfo recipe with a
# time limit and an environment of the recipe's own.
#
#   perl run.pl file <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#   perl run.pl tty  <seconds> <directory> <home> [NAME=value ...] <program> [argument ...]
#
# Every program the recipe starts for a check goes through here: the probe,
# /usr/bin/env, HP's awk on texindex.awk, the texi2any of the build tree
# (which writes the four manuals of the release), and the staged texi2any,
# makeinfo, pod2texi, texindex, texi2dvi, install-info and info.
#
# The environment is made here, from nothing:
#   PATH                 as the caller has it
#   HOME, TMPDIR         <home>
#   LC_ALL=C  TZ=UTC0
#   TERM=vt100           "tty" only. The pane's own TERM is tmux's name for
#                        itself; vt100 is the description the screen checks
#                        of recipes/tig, recipes/lynx and recipes/ckermit
#                        ran with.
# and then the NAME=value words in front of the program. Nothing else gets
# through. That is the point of it for this package, whose programs read
# (texi2any.pl, pod2texi.pl, texindex.in, info/*.c and install-info.c of
# 7.3): TEXINFO_DEV_SOURCE, t2a_srcdir, t2a_builddir, TEXINFO_OUTPUT_FORMAT,
# TEXINFO_XS, TEXINFO_XS_PARSER, TEXINFO_XS_STRUCTURE, TEXINFO_XS_CONVERT,
# XDG_CONFIG_HOME, XDG_CONFIG_DIRS, HOME, LANGUAGE, LANG, LC_ALL,
# TEXINDEX_AWK, TEXINDEX_SCRIPT, INFOPATH, INFO_PRINT_COMMAND,
# INFO_MAN_COMMAND, INSTALL_INFO_NO_INDENT, TERM, LINES, COLUMNS and PATH
# (info makes a part of its search list from PATH, and finds man, gunzip and
# the other programs it starts there). COLUMNS and LINES, which HP's sh
# exports into a pane and info would believe when the terminal gives no
# size, do not get through either.
#
# (A list of names to take out would have to be right for every release.
# The installed perl also deletes a variable with putenv("NAME="), because
# this libc has no unsetenv(): the child would find the name set and empty.
# Assigning a whole new list to %ENV empties the environment first.)
#
# What this script refuses, for this package:
#   - a program, or the value of a NAME=value word, that begins with
#     /opt/texinfo: the checks are for the staged tree and the build tree,
#     never for an installed depot;
#   - a program named info or ginfo without INFOPATH among the NAME=value
#     words (without it info adds its long built-in list of directories,
#     /usr/local/info, /usr/share/info and the others, and what it makes of
#     PATH), and with an INFOPATH that ends in a colon, which asks for that
#     list too.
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
# terminal, and a change of the pane's size (SIGWINCH) goes to the
# foreground group. When the program has ended this script takes the
# terminal back for its own group.
#
# In both forms this script waits for the program with an alarm. When the
# time is up, the whole group gets TERM and five seconds later KILL, by its
# process group id, which is the process id of the program this script
# started: nothing is looked up by name. info starts man, a hook script and
# the programs that read compressed manuals; texindex is a shell script
# that starts awk. The same happens when this script is told to stop (HUP,
# INT, TERM). After the program has ended, a group that still has a member
# is reported, stopped the same way and counted as a failure.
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
-d $home or refuse("no directory $home");
index($cmd[0], '/opt/texinfo') == 0
    and refuse("$cmd[0] is a program of the installed depot");
for my $n (sort keys %set) {
    index($set{$n}, '/opt/texinfo') == 0
        and refuse("$n names $set{$n}, a file of the installed depot");
}
if ($cmd[0] =~ m!(?:^|/)g?info$!) {
    defined $set{INFOPATH} or refuse("info is not started without INFOPATH");
    $set{INFOPATH} =~ /:$/
        and refuse("INFOPATH ends in a colon: info would add its built-in list");
    $set{INFOPATH} eq '' and refuse("INFOPATH is empty");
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

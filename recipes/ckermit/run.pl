#!/opt/perl/bin/perl
# Start one kermit of the smoke test of recipes/ckermit/build.sh with a time
# limit, in a directory and with an environment of the test's own.
#   perl run.pl seconds directory home output term program [argument...]
# seconds    the time limit
# directory  the working directory of the program
# home       its HOME, and its TMPDIR, TMP and TEMP
# output     the file its standard output and standard error go to; its
#            standard input is then /dev/null. "-" leaves all three alone,
#            for the run in a terminal.
# term       its TERM
#
# "alarm N; exec program" is not enough here: C-Kermit sets alarms of its
# own for its timeouts, and the first of them replaces the one it was
# started with. So the program is a child of this script, the alarm is this
# script's, and the child is stopped by its process id only: with TERM when
# the time is up or when this script gets HUP, INT or TERM, and with KILL
# when it is still there five seconds later (kermit ignores TERM in some
# states). The script waits for the child and then looks whether the process
# is gone. It prints the child's process id first and how the child ended
# last.
# Exit status: the program's own; 124 when the time ran out; 125 when the
# child was ended by a signal or would not go; 126 when it could not be
# started.
use strict;
use warnings;
use Errno qw(EINTR);
use POSIX ();

$| = 1;
my ($secs, $dir, $home, $out, $term, @cmd) = @ARGV;
die "usage: run.pl seconds directory home output term program [argument...]\n"
    unless @cmd && defined $secs && $secs =~ /^[0-9]+$/ && $secs > 0;

my $pid = fork();
die "run.pl: fork: $!\n" unless defined $pid;
if ($pid == 0) {
    chdir($dir) or do { print STDERR "run.pl: chdir $dir: $!\n"; POSIX::_exit(126); };
    # Nothing of the caller's that kermit reads at its start: no init file
    # by another name, no directories of the caller for its files.
    # The installed perl deletes an environment variable with putenv("NAME="),
    # because this libc has no unsetenv(): the child would find the name set,
    # with an empty value. So the names are taken out of a copy, and the copy
    # is assigned to %ENV, which empties the environment first.
    my %env = %ENV;
    for my $k (keys %env) {
        delete $env{$k} if $k =~ /^(?:CKERMIT_INI|NAMECHARS|SERVERSHELL|LOCATION|PRINTER|BROWSER|EDITOR|CDPATH|SOCKS_.*|K_.*|CK_.*|K95.*|K2.*)$/;
    }
    %ENV = %env;
    $ENV{HOME} = $home;
    $ENV{TMPDIR} = $ENV{TMP} = $ENV{TEMP} = $home;
    $ENV{TERM} = $term;
    $ENV{SHELL} = "/usr/bin/sh";
    if ($out ne "-") {
        open(STDIN, "<", "/dev/null") or POSIX::_exit(126);
        open(STDOUT, ">", $out) or POSIX::_exit(126);
        open(STDERR, ">&", \*STDOUT) or POSIX::_exit(126);
    }
    { exec { $cmd[0] } @cmd; }
    print STDERR "run.pl: $cmd[0]: $!\n";
    POSIX::_exit(126);
}
print "run.pl: started process $pid\n" if $out ne "-";

my $why = "";
my $sent = 0;
sub stop_child {
    kill($sent++ ? "KILL" : "TERM", $pid);
    alarm 5;
}
$SIG{ALRM} = sub { $why ||= "the time ran out"; stop_child(); };
for my $s (qw(HUP INT TERM)) {
    $SIG{$s} = sub { $why ||= "signal $s"; stop_child(); };
}
alarm $secs;
my $w;
do {
    $w = waitpid($pid, 0);
} until ($w == $pid || ($w == -1 && $! != EINTR));
alarm 0;
my $status = $?;

if ($w != $pid) {
    print "run.pl: waitpid: $!\n";
    exit 125;
}
if (kill(0, $pid)) {
    print "run.pl: process $pid is still there\n";
    exit 125;
}
if ($why ne "") {
    print "run.pl: process $pid was stopped ($why) and is gone\n";
    exit($why eq "the time ran out" ? 124 : 125);
}
if ($status & 127) {
    print "run.pl: process $pid was ended by signal ", $status & 127, "\n";
    exit 125;
}
print "run.pl: process $pid ended with status ", $status >> 8, " and is gone\n";
exit($status >> 8);

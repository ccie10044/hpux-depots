#!/opt/perl/bin/perl
# Run one command for a limited time. recipes/tcpdump/build.sh uses it for
# the optional live capture (TCPDUMP_LIVE=yes), so that a capture on a quiet
# interface ends by itself.
#   perl live.pl seconds stdout-file stderr-file command [argument...]
# The command is a child of this script and is stopped by its process id
# only: with TERM when the time is up or when this script gets HUP, INT or
# TERM, and with KILL when it is still there five seconds later. The script
# waits for the child and then looks whether the process is gone.
# It prints the child's process id first and how the child ended last.
# Exit status: the command's own; 124 when the time ran out; 125 when the
# child could not be started, was ended by a signal, or would not go.
use strict;
use warnings;
use Errno qw(EINTR);
use POSIX ();

$| = 1;
my ($secs, $out, $err, @cmd) = @ARGV;
die "usage: live.pl seconds stdout-file stderr-file command [argument...]\n"
    unless @cmd && defined $secs && $secs =~ /^[0-9]+$/ && $secs > 0;

my $pid = fork();
die "live.pl: fork: $!\n" unless defined $pid;
if ($pid == 0) {
    open(STDOUT, ">", $out) or POSIX::_exit(126);
    open(STDERR, ">", $err) or POSIX::_exit(126);
    { exec { $cmd[0] } @cmd; }
    print STDERR "live.pl: $cmd[0]: $!\n";
    POSIX::_exit(126);
}
print "live.pl: started process $pid\n";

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
    print "live.pl: waitpid: $!\n";
    exit 125;
}
if (kill(0, $pid)) {
    print "live.pl: process $pid is still there\n";
    exit 125;
}
if ($why ne "") {
    print "live.pl: process $pid was stopped ($why) and is gone\n";
    exit($why eq "the time ran out" ? 124 : 125);
}
if ($status & 127) {
    print "live.pl: process $pid was ended by signal ", $status & 127, "\n";
    exit 125;
}
print "live.pl: process $pid ended with status ", $status >> 8, " and is gone\n";
exit($status >> 8);

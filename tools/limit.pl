# tools/limit.pl <seconds> <command> [argument]... : runs the command in a session of
# its own and kills all of it when the time is over.
use strict;
use POSIX ();
my $t = shift;
my $p = fork;
if (!$p) {
	POSIX::setsid();
	exec @ARGV;
	die "$ARGV[0]: $!\n";
}
$SIG{ALRM} = sub { kill KILL => -$p; print "stopped after $t seconds\n"; exit 1 };
alarm $t;
waitpid $p, 0;
exit($? ? $? >> 8 || 1 : 0);

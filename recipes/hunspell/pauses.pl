# pauses.pl <hunspell> <dictionary> <directory> <word>... : hunspell -l reads
# the right words again and again and is stopped for 0.3 s at random moments, 40
# times. Hunspell gives each word a quarter of a second of real time and calls
# it wrong when that is over: on this machine a page read from the disk is enough.
use strict;
my ($h, $dic, $dir, @w) = @ARGV;
my ($in, $out) = ("$dir/pauses.in", "$dir/pauses.out");
open my $f, ">", $in or die "$in: $!";
print $f join("", map { "$_\n" } @w) x 40000;
close $f;
my $p = fork;
if (!$p) {
	open STDIN, "<", $in or die;
	open STDOUT, ">", $out or die;
	exec $h, "-l", "-d", $dic;
	die "$h: $!";
}
$SIG{ALRM} = sub { kill CONT => $p; kill KILL => $p };
alarm 90;
select undef, undef, undef, 0.4;
my $n = 0;
while ($n < 40 and kill 0 => $p and !waitpid $p, 1) {
	kill STOP => $p;
	select undef, undef, undef, 0.3;
	kill CONT => $p;
	$n++;
	select undef, undef, undef, 0.03 + rand 0.05;
}
waitpid $p, 0;
my $rc = $?;
open $f, "<", $out or die;
my @l = <$f>;
close $f;
unlink $in, $out;
print "status $rc, ", $n >= 20 ? "enough" : "only $n", " pauses, ", scalar(@l), " wrong\n";

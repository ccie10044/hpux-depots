# slow.pl <netcat> <file> <out>: a reader that waits two seconds before it
# takes what netcat -c sends, so that the end comes with the line still full.
use strict;
use IO::Socket::INET;
my ($x, $in, $out) = @ARGV;
my $l = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1) or die "listen: $!";
my $port = $l->sockport;
my $p = fork;
if (!$p) {
	open STDIN, "<", $in or die;
	open STDOUT, ">", "/dev/null" or die;
	exec $x, "-c", "127.0.0.1", $port;
	die "$x: $!";
}
$SIG{ALRM} = sub { kill KILL => $p; print "timeout\n"; exit 1 };
alarm 40;
my $c = $l->accept;
select undef, undef, undef, 2;
open my $o, ">", $out or die;
binmode $o;
my ($got, $n) = 0;
while ($n = sysread $c, my $b, 4096) { print $o $b; $got += $n }
my $err = defined $n ? "" : " $!";
close $o;
waitpid $p, 0;
print "$got bytes, status $?$err\n";

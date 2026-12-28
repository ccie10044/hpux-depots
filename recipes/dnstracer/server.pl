# server.pl <file made when it listens> <seconds>: answers questions on
# 127.0.0.1, port 53, well or badly, by the first label of the name.
use strict;
use IO::Socket::INET;
my ($ready, $seconds) = @ARGV;
alarm $seconds;
my $s = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 53, Proto => 'udp') or die "port 53: $!\n";
open(my $f, '>', $ready) or die "$ready: $!\n";
close $f;
sub name { join('', map { pack('C/a*', $_) } split(/\./, $_[0])) . "\0" }
sub rr { my ($name, $type, $data) = @_; $name . pack('nnNn', $type, 1, 60, length $data) . $data }
while (defined(my $peer = $s->recv(my $q, 512))) {
	my ($what) = unpack('x12 C/a', $q);
	my $question = substr($q, 12);
	my $me = "\xc0\x0c";
	my ($flags, $an, $ns, $ar) = (0x8400, '', '', '');
	$an = rr($me, 1, "\xc0\0\2\7") if $what eq 'ok';
	$an = rr($me, 16, "\5first\7a\e[31mb") if $what eq 'txt';
	$an = rr($me, 65000, 'data') if $what eq 'type';
	$an = rr(pack('n', 0xc000 + 12 + length $question), 1, "\xc0\0\2\7") if $what eq 'loop';
	$an = rr(("\x3f" . 'a' x 63) x 7 . "\0", 1, "\xc0\0\2\7") if $what eq 'long';
	$an = $me . pack('nnNn', 1, 1, 60, 60000) . 'abc' if $what eq 'short';
	$an = rr("\5ab\0cd\0", 1, "\xc0\0\2\7") if $what eq 'zero';
	($flags, $ns, $ar) = (0x8000, rr(name('example.invalid'), 2, name('ns.example.invalid')),
		rr(name('ns.example.invalid'), 16, "\3txt") . rr(name('ns.example.invalid'), 1, "\x7f\0\0\1")) if $what eq 'refer';
	my $n = $what eq 'refer' ? 2 : 0;
	my $reply = substr($q, 0, 2) . pack('nnnnn', $flags, 1, $an ne '' ? 1 : 0, $ns ne '' ? 1 : 0, $n) . $question . $an . $ns . $ar;
	$reply = substr($q, 0, 2) . "\x84" if $what eq 'tiny';
	$s->send($reply, 0, $peer);
}

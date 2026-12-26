#!/opt/perl/bin/perl
# recipes/stunnel/client.pl: the plain-text client of the smoke test of
# recipes/stunnel/build.sh. It talks to the client-mode stunnel.
#
#   perl client.pl <port> <file to send> <file for the answer> <seconds>
#
# Connects to 127.0.0.1:<port>, sends the bytes of the first file and writes
# every byte that comes back to the second. Sending and reading go on side
# by side (select), so no part of the chain waits on a full buffer. The
# sending direction is not closed alone: the connection is closed as a
# whole when the answer is as long as what was sent, when the peer closed
# or reset it, or when <seconds> are over. HP-UX's poll() was not seen
# reporting a connection whose peer has closed one direction only, and
# stunnel's transfer loop has a branch for a hangup (src/client.c, "Read
# socket closed (HUP)"), so the test does not depend on that case.
#
# One line on standard output:
#   sent=<bytes> received=<bytes> end=<word>
# end=complete  as many bytes came back as were sent
# end=eof       the peer closed before that
# end=reset     a read or a write failed (the system's message follows)
# end=refused   nobody accepted the connection (the message follows)
# end=timeout   <seconds> were over
# Exit status 0 whenever that line was printed: the recipe judges the line.
# 2 for a usage or file error, 3 when the backstop alarm ended the script.
use strict;
use warnings;
use Errno qw(EINTR EAGAIN EWOULDBLOCK);
use IO::Handle;
use IO::Select;
use IO::Socket::INET;

my ($port, $infile, $outfile, $secs) = @ARGV;
if (!defined $secs || $port !~ /^[1-9][0-9]*$/ || $secs !~ /^[1-9][0-9]*$/) {
    print STDERR "usage: client.pl <port> <file to send> <file for the answer> <seconds>\n";
    exit 2;
}

$SIG{ALRM} = sub { exit 3 };
$SIG{PIPE} = 'IGNORE';
alarm $secs + 30;
$| = 1;

my $data;
{
    open my $in, '<', $infile or do { print STDERR "client.pl: $infile: $!\n"; exit 2; };
    binmode $in;
    local $/;
    $data = <$in>;
    close $in;
}
$data = '' unless defined $data;
open my $out, '>', $outfile or do { print STDERR "client.pl: $outfile: $!\n"; exit 2; };
binmode $out;

my $s = IO::Socket::INET->new(
    PeerAddr => '127.0.0.1',
    PeerPort => $port,
    Proto    => 'tcp',
);
if (!$s) {
    print "sent=0 received=0 end=refused ($!)\n";
    exit 0;
}
binmode $s;
$s->blocking(0);

my $total = length $data;
my ($sent, $got, $end) = (0, 0, '');
my $deadline = time + $secs;
my $sel = IO::Select->new($s);

while ($end eq '') {
    my $left = $deadline - time;
    if ($left <= 0) {
        $end = 'timeout';
        last;
    }
    $left = 5 if $left > 5;
    # Readable, writable (while there is something left to send), or both.
    my ($r, $w) = IO::Select::select($sel, ($sent < $total ? $sel : undef), undef, $left);
    if ($r && @$r) {
        my $n = sysread($s, my $buf, 16384);
        if (!defined $n) {
            next if $! == EINTR || $! == EAGAIN || $! == EWOULDBLOCK;
            $end = "reset ($!)";
            last;
        }
        if ($n == 0) {
            $end = 'eof';
            last;
        }
        print $out $buf;
        $got += $n;
        if ($sent == $total && $got >= $total) {
            $end = 'complete';
            last;
        }
    }
    if ($w && @$w && $sent < $total) {
        my $chunk = $total - $sent;
        $chunk = 4096 if $chunk > 4096;
        my $n = syswrite($s, $data, $chunk, $sent);
        if (!defined $n) {
            next if $! == EINTR || $! == EAGAIN || $! == EWOULDBLOCK;
            $end = "reset ($!)";
            last;
        }
        $sent += $n;
    }
}
close $s;
close $out or do { print STDERR "client.pl: $outfile: $!\n"; exit 2; };
print "sent=$sent received=$got end=$end\n";
exit 0;

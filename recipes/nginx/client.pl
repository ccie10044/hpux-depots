#!/opt/perl/bin/perl
# recipes/nginx/client.pl: one HTTP/1.1 request to 127.0.0.1, for the smoke
# test in recipes/nginx/build.sh.
#
#   client.pl [-d FILE] [-H "Name: value"]... [-w SECONDS] PORT METHOD PATH HEAD BODY
#
#   -d FILE     the bytes of FILE are the body of the request
#   -H LINE     one more header line
#   -w SECONDS  wait that long between the request and the first read, so
#               that the server meets a client that does not take its answer
#
# The request says "Host: example.com" and "Connection: close". The head of
# the answer goes to the file HEAD (without the CRs), its body, with the
# chunks taken off, to the file BODY, and one line to standard output:
#   status=<n> bytes=<bytes of the body> framing=<length|chunked|none>
#
# One process makes one connection and one request: the recipe counts them
# and compares with what stub_status says.
#
# Exit status: 0 for a complete answer, whatever its status is; 1 when the
# body is shorter or longer than its framing says, or the connection
# failed; 2 for wrong use; an alarm ends it after 120 seconds.
use strict;
use warnings;
use IO::Socket::INET;

my ($data, $wait, @extra) = ('', 0);
my $hasbody = 0;
while (@ARGV && $ARGV[0] =~ /^-([dHw])$/) {
    my $o = $1;
    shift @ARGV;
    my $v = shift @ARGV;
    defined $v or die "client.pl: -$o needs a value\n";
    if ($o eq 'd') {
        open my $h, '<', $v or die "client.pl: $v: $!\n";
        binmode $h;
        local $/;
        $data = <$h>;
        $data = '' unless defined $data;
        close $h;
        $hasbody = 1;
    }
    elsif ($o eq 'H') { push @extra, $v }
    else              { $wait = $v }
}
my ($port, $method, $path, $headfile, $bodyfile) = @ARGV;
if (!defined $bodyfile || $port !~ /^[0-9]+$/) {
    print STDERR "usage: client.pl [-d FILE] [-H LINE]... [-w SECONDS] PORT METHOD PATH HEAD BODY\n";
    exit 2;
}
alarm 120;
$SIG{PIPE} = 'IGNORE';

my $s = IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $port, Proto => 'tcp')
    or die "client.pl: cannot connect to 127.0.0.1 port $port: $!\n";
binmode $s;
my $req = "$method $path HTTP/1.1\r\nHost: example.com\r\nConnection: close\r\n";
$req .= "$_\r\n" for @extra;
$req .= 'Content-Length: ' . length($data) . "\r\n" if $hasbody;
$req .= "\r\n$data";
my $at = 0;
while ($at < length $req) {
    my $n = syswrite $s, $req, length($req) - $at, $at;
    if (!defined $n) {
        next if $!{EINTR};
        die "client.pl: write after $at bytes: $!\n";
    }
    $at += $n;
}
sleep $wait if $wait;

my $all = '';
while (1) {
    my $n = sysread $s, $all, 65536, length $all;
    if (!defined $n) {
        next if $!{EINTR};
        die 'client.pl: read after ' . length($all) . " bytes: $!\n";
    }
    last if $n == 0;
}
close $s;

my $end = index $all, "\r\n\r\n";
$end >= 0 or die 'client.pl: no end of the header lines in ' . length($all) . " bytes\n";
my $head = substr $all, 0, $end + 2;
my $rest = substr $all, $end + 4;
$head =~ /^HTTP\/1\.[01] ([0-9]{3})(?: |\r)/ or die "client.pl: not an HTTP/1 status line\n";
my $status = $1;

my ($body, $framing) = ($rest, 'none');
my $fault = '';
if ($head =~ /^Transfer-Encoding: *chunked *\r$/mi) {
    $framing = 'chunked';
    $body    = '';
    my $p = 0;
    while (1) {
        my $e = index $rest, "\r\n", $p;
        if ($e < 0) { $fault = "a chunk header is missing at byte $p"; last }
        my $line = substr $rest, $p, $e - $p;
        if ($line !~ /^([0-9A-Fa-f]+)$/) { $fault = "a bad chunk header at byte $p"; last }
        my $len = hex $1;
        $p = $e + 2;
        if ($len == 0) {
            $fault = 'something other than an empty line behind the last chunk'
                if substr($rest, $p) ne "\r\n";
            last;
        }
        if ($p + $len + 2 > length $rest) { $fault = "the chunk at byte $p is cut off"; last }
        $body .= substr $rest, $p, $len;
        if (substr($rest, $p + $len, 2) ne "\r\n") { $fault = "no line end behind the chunk at byte $p"; last }
        $p += $len + 2;
    }
}
elsif ($head =~ /^Content-Length: *([0-9]+) *\r$/mi) {
    $framing = 'length';
    my $want = $1;
    if ($method eq 'HEAD' || $status == 304) {
        $fault = 'a body where none belongs' if length $rest;
    }
    elsif ($want != length $rest) {
        $fault = "Content-Length says $want, the body has " . length($rest) . ' bytes';
    }
}

$head =~ s/\r//g;
for my $o ([$headfile, $head], [$bodyfile, $body]) {
    open my $h, '>', $o->[0] or die "client.pl: $o->[0]: $!\n";
    binmode $h;
    print $h $o->[1];
    close $h or die "client.pl: $o->[0]: $!\n";
}
print "status=$status bytes=", length($body), " framing=$framing\n";
if ($fault ne '') {
    print STDERR "client.pl: $method $path: $fault\n";
    exit 1;
}
exit 0;

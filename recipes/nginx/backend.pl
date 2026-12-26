#!/opt/perl/bin/perl
# recipes/nginx/backend.pl: the server behind the proxy in the smoke test of
# recipes/nginx/build.sh.
#
#   backend.pl PORTFILE LOG BIGFILE
#
# It listens on a port of 127.0.0.1 that the system picks and writes the
# port to PORTFILE. One process, one request per connection:
#
#   POST /echo   200, "X-Body-Bytes: <n>", and the bytes of the request's
#                body
#   GET  /big    200, the bytes of BIGFILE
#   anything else 404
#
# For each request it appends one line to LOG:
#   METHOD PATH proto=<HTTP/1.x> bytes=<n> host=<Host> real=<X-Real-IP>
#
# It runs until the recipe stops it by its process id, and ends by itself
# after 15 minutes.
use strict;
use warnings;
use IO::Socket::INET;

my ($portfile, $logfile, $bigfile) = @ARGV;
die "usage: backend.pl PORTFILE LOG BIGFILE\n" unless defined $bigfile;

open my $bh, '<', $bigfile or die "backend.pl: $bigfile: $!\n";
binmode $bh;
my $big = do { local $/; <$bh> };
close $bh;

my $srv = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Listen => 5, ReuseAddr => 1)
    or die "backend.pl: cannot listen: $!\n";
my $port = $srv->sockport;
open my $pf, '>', "$portfile.tmp" or die "backend.pl: $portfile.tmp: $!\n";
print $pf "$port\n";
close $pf or die "backend.pl: $portfile.tmp: $!\n";
rename "$portfile.tmp", $portfile or die "backend.pl: $portfile: $!\n";

$SIG{ALRM} = sub { exit 3 };
$SIG{PIPE} = 'IGNORE';
alarm 900;

sub answer {
    my ($c, $status, $extra, $body) = @_;
    my $out = "HTTP/1.1 $status\r\nContent-Type: application/octet-stream\r\n"
        . 'Content-Length: ' . length($body) . "\r\n${extra}Connection: close\r\n\r\n$body";
    my $at = 0;
    while ($at < length $out) {
        my $n = syswrite $c, $out, length($out) - $at, $at;
        if (!defined $n) {
            next if $!{EINTR};
            return;
        }
        $at += $n;
    }
}

while (1) {
    my $c = $srv->accept or next;
    binmode $c;
    my $line = <$c>;
    if (!defined $line) { close $c; next }
    $line =~ s/\r?\n$//;
    my ($method, $path, $proto) = split / /, $line;
    my %h;
    while (defined(my $l = <$c>)) {
        $l =~ s/\r?\n$//;
        last if $l eq '';
        $h{ lc $1 } = $2 if $l =~ /^([^:]+): *(.*)$/;
    }
    my $want = $h{'content-length'} || 0;
    my $body = '';
    while (length $body < $want) {
        my $n = read $c, $body, $want - length($body), length $body;
        last if !$n;
    }
    open my $lh, '>>', $logfile or die "backend.pl: $logfile: $!\n";
    print $lh "$method $path proto=", (defined $proto ? $proto : '-'), ' bytes=', length($body),
        ' host=', (defined $h{host} ? $h{host} : '-'),
        ' real=', (defined $h{'x-real-ip'} ? $h{'x-real-ip'} : '-'), "\n";
    close $lh;
    if ($method eq 'POST' && $path eq '/echo') {
        answer($c, '200 OK', 'X-Body-Bytes: ' . length($body) . "\r\n", $body);
    }
    elsif ($method eq 'GET' && $path eq '/big') {
        answer($c, '200 OK', '', $big);
    }
    else {
        answer($c, '404 Not Found', '', "no such path\n");
    }
    close $c;
}

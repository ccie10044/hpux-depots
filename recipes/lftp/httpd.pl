#!/opt/perl/bin/perl
# recipes/lftp/httpd.pl: the HTTP server of the smoke test in build.sh,
# after recipes/wget/srv.pl.
#
#   perl httpd.pl <port file> <body file> <log file> <seconds>
#
# It listens on a port of 127.0.0.1 that the system picks and writes the
# port to <port file>. One process, one request per connection, a fixed set
# of paths. It runs until the recipe stops it by its process id, and ends
# by itself after <seconds>.
#
#   GET, HEAD /served-over-http.bin   the bytes of <body file>, and
#                                     "Range: bytes=N-" is honoured: 206
#                                     with the bytes from N on, 416 when N
#                                     is at or past the end
#   GET, HEAD /moved.bin              302 to /served-over-http.bin
#   anything else                     404
#
# It appends one line for each request to <log file>:
#   METHOD PATH STATUS ua=<User-Agent> range=<Range>
# with "-" for a header the request did not have.
use strict;
use warnings;
use IO::Select;
use IO::Socket::INET;

my ($portfile, $bodyfile, $logfile, $secs) = @ARGV;
die "usage: httpd.pl <port file> <body file> <log file> <seconds>\n"
    unless defined $secs && $secs =~ /^[1-9][0-9]*$/;

open my $h, '<', $bodyfile or die "httpd.pl: $bodyfile: $!\n";
binmode $h;
my $body = do { local $/; <$h> };
close $h;
my $size = length $body;

$SIG{ALRM} = sub { exit 3 };
$SIG{TERM} = sub { exit 0 };
$SIG{PIPE} = 'IGNORE';
alarm $secs;

my $srv = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0,
    Proto => 'tcp', Listen => 5) or die "httpd.pl: cannot listen: $!\n";
my $port = $srv->sockport;
open my $pf, '>', "$portfile.tmp" or die "httpd.pl: $portfile.tmp: $!\n";
print $pf "$port\n";
close $pf or die "httpd.pl: $portfile.tmp: $!\n";
rename "$portfile.tmp", $portfile or die "httpd.pl: $portfile: $!\n";

while (1) {
    my $c = $srv->accept or next;
    binmode $c;
    # The request up to its empty line. A client that is silent for 20
    # seconds is dropped.
    my $in = '';
    my $sel = IO::Select->new($c);
    while ($in !~ /\r?\n\r?\n/ && length $in < 65536) {
        last if !$sel->can_read(20);
        last if !sysread $c, $in, 4096, length $in;
    }
    if ($in !~ /\r?\n\r?\n/) { close $c; next }
    my ($first, @lines) = split /\r?\n/, $in;
    my %h;
    for (@lines) {
        last if $_ eq '';
        $h{lc $1} = $2 if /^([^:\s]+):\s*(.*)$/;
    }
    my ($method, $path) = $first =~ m{^([A-Z]+) (\S+) HTTP/1\.[01]$};
    ($method, $path) = ('?', '?') unless defined $path;

    my ($code, $text, $type, $content, @extra) = (404, 'Not Found', 'text/plain', "no such page\n");
    my $read = $method eq 'GET' || $method eq 'HEAD';
    if ($read && $path eq '/served-over-http.bin') {
        ($code, $text, $type, $content) = (200, 'OK', 'application/octet-stream', $body);
        @extra = ('Accept-Ranges: bytes', 'Last-Modified: Thu, 02 Jan 2020 03:04:05 GMT');
        if (defined $h{range} && $h{range} =~ /^bytes=(\d+)-$/) {
            my $from = $1;
            if ($from >= $size) {
                ($code, $text, $content) = (416, 'Requested Range Not Satisfiable', '');
                push @extra, "Content-Range: bytes */$size";
            } else {
                ($code, $text, $content) = (206, 'Partial Content', substr($body, $from));
                push @extra, "Content-Range: bytes $from-" . ($size - 1) . "/$size";
            }
        }
    } elsif ($read && $path eq '/moved.bin') {
        ($code, $text, $content) = (302, 'Found', "moved\n");
        @extra = ("Location: http://127.0.0.1:$port/served-over-http.bin");
    }

    if (open my $log, '>>', $logfile) {
        printf $log "%s %s %s ua=%s range=%s\n", $method, $path, $code,
            map { defined $h{$_} ? $h{$_} : '-' } 'user-agent', 'range';
        close $log;
    }

    my $out = "HTTP/1.1 $code $text\r\nContent-Type: $type\r\nContent-Length: " . length($content)
        . "\r\nConnection: close\r\n";
    $out .= "$_\r\n" for @extra;
    $out .= "\r\n";
    $out .= $content unless $method eq 'HEAD';
    print $c $out;
    close $c;
}

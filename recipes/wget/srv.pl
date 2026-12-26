#!/opt/perl/bin/perl
# The HTTP server of the smoke test in recipes/wget/build.sh:
#   srv.pl PORTFILE BODY GZBODY LOG
# listens on a port of 127.0.0.1 that the system picks and writes the port
# to PORTFILE. One process, one request per connection, a fixed set of
# paths. It runs until the recipe stops it by its process id, and ends by
# itself after ten minutes.
#
#   GET, HEAD /file.bin   the bytes of BODY
#   GET, HEAD /range.bin  the same, and "Range: bytes=N-" is honoured: 206
#                         with the bytes from N on, 416 when N is at or past
#                         the end
#   GET, HEAD /moved      302 to /file.bin
#   GET, HEAD /packed     the bytes of GZBODY with "Content-Encoding: gzip"
#   POST /echo            one line of text: the length and type the request
#                         named, and its body
#   anything else         404
#
# Before it answers, it appends one line for the request to LOG:
#   METHOD PATH STATUS ua=<User-Agent> range=<Range> ae=<Accept-Encoding>
# with "-" for a header the request did not have.
use strict;
use warnings;
use IO::Socket::INET;

my ($portfile, $bodyfile, $gzfile, $logfile) = @ARGV;
die "usage: srv.pl PORTFILE BODY GZBODY LOG\n" unless defined $logfile;

sub slurp {
    my ($name) = @_;
    open my $h, '<', $name or die "srv.pl: $name: $!\n";
    binmode $h;
    local $/;
    my $data = <$h>;
    close $h;
    return $data;
}
my $body = slurp($bodyfile);
my $gz   = slurp($gzfile);
my $size = length $body;

my $srv = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Listen => 5, ReuseAddr => 1)
    or die "srv.pl: cannot listen: $!\n";
my $port = $srv->sockport;
open my $pf, '>', "$portfile.tmp" or die "srv.pl: $portfile.tmp: $!\n";
print $pf "$port\n";
close $pf or die "srv.pl: $portfile.tmp: $!\n";
rename "$portfile.tmp", $portfile or die "srv.pl: $portfile: $!\n";

$SIG{ALRM} = sub { exit 3 };
$SIG{PIPE} = 'IGNORE';
alarm 600;

while (1) {
    my $c = $srv->accept or next;
    binmode $c;
    my $line = <$c>;
    if (!defined $line) { close $c; next }
    $line =~ s/\r?\n$//;
    my %h;
    while (defined(my $l = <$c>)) {
        $l =~ s/\r?\n$//;
        last if $l eq '';
        $h{lc $1} = $2 if $l =~ /^([^:\s]+):\s*(.*)$/;
    }
    my ($method, $path) = $line =~ m{^([A-Z]+) (\S+) HTTP/1\.[01]$};
    ($method, $path) = ('?', '?') unless defined $path;
    my $len = $h{'content-length'};
    $len = 0 unless defined $len && $len =~ /^\d+$/ && $len <= 65536;
    my $data = '';
    while (length($data) < $len) {
        my $got = read($c, $data, $len - length($data), length($data));
        last unless $got;
    }

    my ($code, $text, $type, $content, @extra) = (404, 'Not Found', 'text/plain', "no such page\n");
    my $read = $method eq 'GET' || $method eq 'HEAD';
    if ($read && $path eq '/file.bin') {
        ($code, $text, $type, $content) = (200, 'OK', 'application/octet-stream', $body);
    } elsif ($read && $path eq '/range.bin') {
        ($code, $text, $type, $content) = (200, 'OK', 'application/octet-stream', $body);
        if (defined $h{range} && $h{range} =~ /^bytes=(\d+)-$/) {
            my $from = $1;
            if ($from >= $size) {
                ($code, $text, $content) = (416, 'Requested Range Not Satisfiable', '');
                @extra = ("Content-Range: bytes */$size");
            } else {
                ($code, $text, $content) = (206, 'Partial Content', substr($body, $from));
                @extra = ("Content-Range: bytes $from-" . ($size - 1) . "/$size");
            }
        }
    } elsif ($read && $path eq '/moved') {
        ($code, $text, $content) = (302, 'Found', "moved\n");
        @extra = ("Location: http://127.0.0.1:$port/file.bin");
    } elsif ($read && $path eq '/packed') {
        ($code, $text, $type, $content) = (200, 'OK', 'application/octet-stream', $gz);
        @extra = ('Content-Encoding: gzip');
    } elsif ($method eq 'POST' && $path eq '/echo') {
        my $ct = defined $h{'content-type'} ? $h{'content-type'} : '-';
        ($code, $text, $content) = (200, 'OK', "method=POST length=$len type=$ct body=$data\n");
    }

    if (open my $log, '>>', $logfile) {
        printf $log "%s %s %s ua=%s range=%s ae=%s\n", $method, $path, $code,
            map { defined $h{$_} ? $h{$_} : '-' } 'user-agent', 'range', 'accept-encoding';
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

#!/opt/perl/bin/perl
# A scripted HTTP server for llmc's tests, on a port of 127.0.0.1 that it
# writes to DIR/port.
#   mock.pl DIR
# A request is one of four kinds by its path: models (.../models), pool
# (.../pool.json), chat (.../chat/completions) or other. The Nth request of a
# kind gets the file DIR/<kind>.N, or DIR/<kind>.default, or a 404. In that
# file the first line is the status, header lines follow up to an empty line,
# and the rest is the body.
# Each request is saved as DIR/req.N, N counting all kinds: the arrival time,
# the request line, the header lines, an empty line, the body.
use strict;
use warnings;
use IO::Socket::INET;
use Time::HiRes ();

my $dir = shift or die "usage: mock.pl DIR\n";
my $srv = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Listen => 5, ReuseAddr => 1)
    or die "mock.pl: cannot listen: $!\n";
open my $pf, '>', "$dir/port.tmp" or die "mock.pl: $dir/port.tmp: $!\n";
print $pf $srv->sockport, "\n";
close $pf;
rename "$dir/port.tmp", "$dir/port" or die "mock.pl: $dir/port: $!\n";

my ($n, %count) = (0);
while (my $c = $srv->accept) {
    my $t    = Time::HiRes::time();
    my $line = <$c>;
    if (!defined $line) { close $c; next }
    $line =~ s/\r?\n$//;
    my ($len, @head) = (0);
    while (defined(my $l = <$c>)) {
        $l =~ s/\r?\n$//;
        last if $l eq '';
        push @head, $l;
        $len = $1 if $l =~ /^Content-Length:\s*(\d+)/i;
    }
    my $body = '';
    while (length($body) < $len) {
        my $got = read($c, $body, $len - length($body), length($body));
        last unless $got;
    }
    $n++;
    if (open my $rq, '>', "$dir/req.$n") {
        binmode $rq;
        printf $rq "%.3f\n%s\n%s\n\n%s", $t, $line, join("\n", @head), $body;
        close $rq;
    }
    my ($path) = $line =~ m{^\S+ (\S+)};
    $path = '' unless defined $path;
    my $kind = $path =~ m{/models$} ? 'models' : $path =~ m{/pool\.json$} ? 'pool'
             : $path =~ m{/chat/completions$} ? 'chat' : 'other';
    my $k  = ++$count{$kind};
    my $rf = -e "$dir/$kind.$k" ? "$dir/$kind.$k" : "$dir/$kind.default";
    my ($status, @hdr, $rb) = ('404 Not Found');
    $rb = '{"error":{"message":"no such page"}}';
    if (open my $rh, '<', $rf) {
        binmode $rh;
        $status = <$rh>;
        chomp $status;
        @hdr = ();
        while (defined(my $l = <$rh>)) {
            chomp $l;
            last if $l eq '';
            push @hdr, $l;
        }
        $rb = do { local $/; <$rh> };
        $rb = '' unless defined $rb;
        close $rh;
    }
    print $c "HTTP/1.1 $status\r\n", (map { "$_\r\n" } @hdr),
        'Content-Length: ', length($rb), "\r\nConnection: close\r\n\r\n", $rb;
    close $c;
}

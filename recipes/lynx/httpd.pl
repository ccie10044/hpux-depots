#!/opt/perl/bin/perl
# Stand-in HTTP server for the smoke test of recipes/lynx/build.sh.
#
#   lynx-httpd.pl PORTFILE LOGFILE DOCROOT COUNT
#
# Listens on 127.0.0.1 only, on a port the system picks, and writes the port
# number to PORTFILE once it listens. Answers COUNT connections, one request
# each, and exits 0. It ends by itself with status 3 after five minutes, so
# a test that died cannot leave it behind; the recipe stops it by its
# process id before that.
#
#   GET /         200, the bytes of DOCROOT/index.html
#   GET /old      302 to http://127.0.0.1:<port>/new
#   GET /new      200, the bytes of DOCROOT/new.html
#   anything else 404 with a page that says so
#
# LOGFILE gets two lines for each request: "REQ <method> <path>" and
# "UA <the User-Agent header>".
use strict;
use warnings;
use IO::Socket::INET;

my ($portfile, $logfile, $root, $count) = @ARGV;
die "usage: $0 PORTFILE LOGFILE DOCROOT COUNT\n"
    unless defined $count && $count =~ /^[0-9]+$/ && -d $root;

$SIG{ALRM} = sub { exit 3 };
alarm 300;
$SIG{PIPE} = 'IGNORE';

my $srv = IO::Socket::INET->new(
    LocalAddr => '127.0.0.1',
    LocalPort => 0,
    Proto     => 'tcp',
    Listen    => 5,
    ReuseAddr => 1,
) or die "listen on 127.0.0.1: $!\n";
my $port = $srv->sockport;

open(my $log, '>', $logfile) or die "$logfile: $!\n";
select((select($log), $| = 1)[0]);

# The port file appears whole: written under another name, then renamed.
open(my $pf, '>', "$portfile.tmp") or die "$portfile.tmp: $!\n";
print $pf "$port\n";
close($pf) or die "$portfile.tmp: $!\n";
rename("$portfile.tmp", $portfile) or die "$portfile: $!\n";

sub page {
    my ($name) = @_;
    open(my $fh, '<', "$root/$name") or return undef;
    binmode $fh;
    local $/;
    my $data = <$fh>;
    close $fh;
    return $data;
}

sub answer {
    my ($c, $status, $body, @extra) = @_;
    print $c "HTTP/1.0 $status\r\n",
        "Server: lynx-recipe-stand-in\r\n",
        "Content-Type: text/html\r\n",
        "Content-Length: ", length($body), "\r\n",
        (map { "$_\r\n" } @extra),
        "Connection: close\r\n\r\n",
        $body;
}

my $missing = "<html><head><title>Not found</title></head><body>\n"
    . "<h1>Not here</h1>\n"
    . "<p>No such page on the stand-in server.</p>\n"
    . "</body></html>\n";

for (my $n = 0; $n < $count; $n++) {
    my $c = $srv->accept or die "accept: $!\n";
    binmode $c;
    my $first = <$c>;
    $first = '' unless defined $first;
    $first =~ s/\r?\n\z//;
    my $ua = '';
    while (defined(my $line = <$c>)) {
        $line =~ s/\r?\n\z//;
        last if $line eq '';
        $ua = $1 if $line =~ /^User-Agent:\s*(.*)$/i;
    }
    my ($method, $path) = $first =~ /^([A-Z]+) (\S+)/;
    $method = '?' unless defined $method;
    $path = '?' unless defined $path;
    print $log "REQ $method $path\n", "UA $ua\n";

    my $body;
    if ($method ne 'GET') {
        answer($c, '501 Not Implemented', "<html><body><p>GET only.</p></body></html>\n");
    } elsif ($path eq '/' && defined($body = page('index.html'))) {
        answer($c, '200 OK', $body);
    } elsif ($path eq '/old') {
        answer($c, '302 Found', "<html><body><p>Moved to /new.</p></body></html>\n",
            "Location: http://127.0.0.1:$port/new");
    } elsif ($path eq '/new' && defined($body = page('new.html'))) {
        answer($c, '200 OK', $body);
    } else {
        answer($c, '404 Not Found', $missing);
    }
    close $c;
}
close $log;
exit 0;

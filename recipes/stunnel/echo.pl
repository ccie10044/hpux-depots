#!/opt/perl/bin/perl
# recipes/stunnel/echo.pl: the stand-in server behind the server-mode
# stunnel of the smoke test of recipes/stunnel/build.sh.
#
#   perl echo.pl <port file> <log file>
#
# Listens on a port of 127.0.0.1 that the system picks and writes the number
# to <port file> (to a .tmp name first, then renamed, so the file is whole
# when it is there). Serves one connection at a time: every byte it reads
# is sent back, until the peer closes; then it closes too and writes one
# line to <log file>:
#   CONN <number> in=<bytes read> out=<bytes sent back> end=<how it ended>
# It never closes one direction alone, and it opens no connection itself.
#
# Ends by itself after 600 seconds (status 3), and with status 0 when it
# gets TERM, which is how the recipe stops it, by its process id.
use strict;
use warnings;
use Errno qw(EINTR);
use IO::Handle;
use IO::Socket::INET;

my ($portfile, $logfile) = @ARGV;
die "usage: echo.pl <port file> <log file>\n"
    unless defined $portfile && defined $logfile;

$SIG{ALRM} = sub { exit 3 };
$SIG{TERM} = sub { exit 0 };
$SIG{PIPE} = 'IGNORE';
alarm 600;

my $srv = IO::Socket::INET->new(
    LocalAddr => '127.0.0.1',
    LocalPort => 0,
    Proto     => 'tcp',
    Listen    => 5,
    ReuseAddr => 1,
) or die "echo.pl: cannot listen on 127.0.0.1: $!\n";

open my $log, '>>', $logfile or die "echo.pl: $logfile: $!\n";
$log->autoflush(1);

open my $pf, '>', "$portfile.tmp" or die "echo.pl: $portfile.tmp: $!\n";
print $pf $srv->sockport, "\n";
close $pf or die "echo.pl: $portfile.tmp: $!\n";
rename "$portfile.tmp", $portfile or die "echo.pl: rename to $portfile: $!\n";

my $n = 0;
while (1) {
    my $c = $srv->accept;
    if (!$c) {
        next if $! == EINTR;
        print $log "ACCEPT failed: $!\n";
        exit 4;
    }
    $n++;
    binmode $c;
    my ($in, $out, $how) = (0, 0, 'eof');
    READ: while (1) {
        my $r = sysread($c, my $buf, 16384);
        if (!defined $r) {
            next if $! == EINTR;
            $how = "read: $!";
            last;
        }
        last if $r == 0;
        $in += $r;
        my $off = 0;
        while ($off < $r) {
            my $w = syswrite($c, $buf, $r - $off, $off);
            if (!defined $w) {
                next if $! == EINTR;
                $how = "write: $!";
                last READ;
            }
            $off += $w;
            $out += $w;
        }
    }
    close $c;
    print $log "CONN $n in=$in out=$out end=$how\n";
}

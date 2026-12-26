#!/opt/perl/bin/perl
# recipes/nmap/srv.pl: the server the smoke test scans.
#
#   perl srv.pl <port> <log file> <seconds>
#
# Listens on 127.0.0.1 and on no other address, on the port the test picked.
# Every connection gets one line, the first thing an SSH server says:
#
#   SSH-2.0-OpenSSH_9.3\r\n
#
# and stays open until the other side closes it. The line meets this match
# of nmap-service-probes (service ssh, product OpenSSH, version 9.3):
#
#   match ssh m|^SSH-([\d.]+)-OpenSSH[_-]([\w.]+)\s*\r?\n|i p/OpenSSH/ v/$2/
#     i/protocol $1/ cpe:/a:openbsd:openssh:$2/
#
# The log has one line for each event:
#   LISTEN <port>       the socket is open
#   CONN <n>            connection n was accepted
#   END <n> <bytes>     connection n ended; <bytes> is what it had sent
#
# It ends on TERM (the recipe stops it by its process id) and by itself
# after <seconds>, so that it is not left behind when nobody stops it.
use strict;
use warnings;
use IO::Socket::INET;
use IO::Select;

my ($port, $log, $secs) = @ARGV;
if (!defined $secs || $port !~ /^[1-9][0-9]*$/ || $secs !~ /^[1-9][0-9]*$/) {
    print STDERR "usage: srv.pl <port> <log file> <seconds>\n";
    exit 123;
}
$SIG{ALRM} = sub { print STDERR "srv.pl: $secs seconds are up\n"; exit 122; };
$SIG{TERM} = sub { exit 0; };
$SIG{PIPE} = 'IGNORE';
alarm $secs;

open my $lf, '>', $log or do { print STDERR "srv.pl: $log: $!\n"; exit 121; };
select((select($lf), $| = 1)[0]);

my $l = IO::Socket::INET->new(
    LocalAddr => '127.0.0.1', LocalPort => $port, Proto => 'tcp', Listen => 5,
) or do { print STDERR "srv.pl: cannot listen on 127.0.0.1 port $port: $@\n"; exit 120; };
print $lf "LISTEN $port\n";

my $sel = IO::Select->new($l);
my (%no, %bytes);
my $n = 0;
while (1) {
    for my $h ($sel->can_read()) {
        if ($h == $l) {
            my $c = $l->accept() or next;
            $n++;
            $no{fileno $c} = $n;
            $bytes{fileno $c} = 0;
            print $lf "CONN $n\n";
            syswrite $c, "SSH-2.0-OpenSSH_9.3\r\n";
            $sel->add($c);
            next;
        }
        my $got = sysread $h, my $buf, 4096;
        if ($got) {
            $bytes{fileno $h} += $got;
            next;
        }
        print $lf "END $no{fileno $h} $bytes{fileno $h}\n";
        $sel->remove($h);
        close $h;
    }
}

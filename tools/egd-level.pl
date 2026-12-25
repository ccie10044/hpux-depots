#!/opt/perl/bin/perl
# 11.11 has no /dev/random. OpenSSL, and through it sshd and curl, take their
# seed from prngd on an EGD socket. prngd takes every byte it hands out off a
# count of the entropy it has gathered, and at zero it hands out nothing: the
# program that asked then has no seed, and sshd refuses the login. OpenSSL's
# test suite took the count to zero on 2026-12-23 and two logins were refused.
# Below 8,192 bits prngd gathers again at once, so only a burst empties it.
# This prints the count, which costs nothing. One ssh login takes 2,048 bits
# and one start of an OpenSSL program about 350.
#   egd-level.pl [socket...]
use strict;
use warnings;
use Socket;

my @socks = @ARGV ? @ARGV : ('/var/run/egd-pool');
my $rc = 0;
for my $p (@socks) {
    my ($s, $buf);
    if (!-S $p) { print "$p: not a socket\n"; $rc = 1; next }
    if (!socket($s, PF_UNIX, SOCK_STREAM, 0) || !connect($s, sockaddr_un($p))) {
        print "$p: $!\n"; $rc = 1; next;
    }
    # EGD command 0: how many bits are counted.
    if (syswrite($s, pack('C', 0)) && (sysread($s, $buf, 4) // 0) == 4) {
        printf "%s: %d bits counted\n", $p, unpack('N', $buf);
    } else {
        print "$p: no answer\n"; $rc = 1;
    }
    close $s;
}
exit $rc;

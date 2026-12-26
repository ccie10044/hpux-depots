#!/opt/perl/bin/perl
# Write two classic pcap files for the smoke test of recipes/tcpdump/build.sh:
#   be.pcap  every header field most significant byte first (a1 b2 c3 d4)
#   le.pcap  the same packets, header fields least significant byte first
# Version 2.4, snapshot length 262144, link type 1 (Ethernet), five packets
# between documentation addresses with fixed times. Nothing is sent: the
# files are what "tcpdump -r" reads.
#   perl mkpcap.pl directory
#
#   time               bytes  packet
#   1000000000.000001  50     ICMP echo request 192.0.2.1 > 198.51.100.2, id 4660, seq 1
#   1000000001.250000  46     UDP 192.0.2.1.40000 > 198.51.100.2.40001, 4 bytes
#   1000000002.500000  54     TCP SYN 192.0.2.1.40002 > 203.0.113.3.40003, seq 1000, win 8192
#   1000000003.999999  42     ARP request, who has 192.0.2.2, tell 192.0.2.1
#   1000000004.000000  66     UDP 2001:db8::1.40000 > 2001:db8::2.40001, 4 bytes
# Each file is 24 + 5 * 16 + 258 = 362 bytes.
use strict;
use warnings;

my $dir = shift;
die "usage: mkpcap.pl directory\n" unless defined $dir && -d $dir;

# The Internet checksum of a string of bytes.
sub cksum {
    my $data = shift;
    $data .= "\0" if length($data) % 2;
    my $sum = 0;
    $sum += $_ for unpack("n*", $data);
    $sum = ($sum & 0xffff) + ($sum >> 16) while $sum >> 16;
    return 0xffff - $sum;
}

sub ip4 { return pack("C4", split(/\./, $_[0])); }
sub ip6 { return pack("n8", map { hex } @_); }

# Addresses of the block the IANA keeps for documentation (RFC 7042).
my $mac1 = pack("C6", 0x00, 0x00, 0x5e, 0x00, 0x53, 0x01);
my $mac2 = pack("C6", 0x00, 0x00, 0x5e, 0x00, 0x53, 0x02);
my $bcast = pack("C6", (0xff) x 6);

my $ha = ip4("192.0.2.1");
my $hb = ip4("198.51.100.2");
my $hc = ip4("203.0.113.3");
my $h6a = ip6(qw(2001 db8 0 0 0 0 0 1));
my $h6b = ip6(qw(2001 db8 0 0 0 0 0 2));

sub ether {
    my ($dst, $src, $type, $payload) = @_;
    return $dst . $src . pack("n", $type) . $payload;
}

# An IPv4 header of 20 bytes, no options, time to live 64.
sub ipv4 {
    my ($src, $dst, $proto, $id, $payload) = @_;
    my $h = pack("C C n n n C C n", 0x45, 0, 20 + length($payload), $id, 0, 64, $proto, 0) . $src . $dst;
    substr($h, 10, 2) = pack("n", cksum($h));
    return $h . $payload;
}

# An IPv6 header: no traffic class, no flow label, hop limit 64.
sub ipv6 {
    my ($src, $dst, $next, $payload) = @_;
    return pack("N n C C", 0x60000000, length($payload), $next, 64) . $src . $dst . $payload;
}

# The pseudo header the UDP and TCP checksums cover.
sub pseudo4 {
    my ($src, $dst, $proto, $len) = @_;
    return $src . $dst . pack("C C n", 0, $proto, $len);
}

sub pseudo6 {
    my ($src, $dst, $next, $len) = @_;
    return $src . $dst . pack("N C C C C", $len, 0, 0, 0, $next);
}

sub udp {
    my ($pseudo, $sport, $dport, $data) = @_;
    my $len = 8 + length($data);
    my $sum = cksum($pseudo . pack("n n n n", $sport, $dport, $len, 0) . $data);
    $sum = 0xffff if $sum == 0;
    return pack("n n n n", $sport, $dport, $len, $sum) . $data;
}

# A TCP header of 20 bytes with the SYN flag and nothing after it.
sub tcp_syn {
    my ($pseudo, $sport, $dport, $seq, $win) = @_;
    my $h = pack("n n N N C C n n n", $sport, $dport, $seq, 0, 0x50, 0x02, $win, 0, 0);
    substr($h, 16, 2) = pack("n", cksum($pseudo . $h));
    return $h;
}

sub icmp_echo {
    my ($id, $seq, $data) = @_;
    my $m = pack("C C n n n", 8, 0, 0, $id, $seq) . $data;
    substr($m, 2, 2) = pack("n", cksum($m));
    return $m;
}

my $udp4 = udp(pseudo4($ha, $hb, 17, 12), 40000, 40001, "test");
my $udp6 = udp(pseudo6($h6a, $h6b, 17, 12), 40000, 40001, "test");
my $syn = tcp_syn(pseudo4($ha, $hc, 6, 20), 40002, 40003, 1000, 8192);
my $arp = pack("n n C C n", 1, 0x0800, 6, 4, 1) . $mac1 . $ha . ("\0" x 6) . ip4("192.0.2.2");

my @packets = (
    [ 1000000000, 1,      ether($mac2, $mac1, 0x0800, ipv4($ha, $hb, 1, 1, icmp_echo(0x1234, 1, "abcdefgh"))) ],
    [ 1000000001, 250000, ether($mac2, $mac1, 0x0800, ipv4($ha, $hb, 17, 2, $udp4)) ],
    [ 1000000002, 500000, ether($mac2, $mac1, 0x0800, ipv4($ha, $hc, 6, 3, $syn)) ],
    [ 1000000003, 999999, ether($bcast, $mac1, 0x0806, $arp) ],
    [ 1000000004, 0,      ether($mac2, $mac1, 0x86dd, ipv6($h6a, $h6b, 17, $udp6)) ],
);

# "N" and "n" write the most significant byte first, "V" and "v" the least.
for my $f ([ "be.pcap", "N", "n" ], [ "le.pcap", "V", "v" ]) {
    my ($name, $l, $s) = @$f;
    open(my $fh, ">", "$dir/$name") or die "mkpcap.pl: $dir/$name: $!\n";
    binmode($fh);
    # magic, version 2.4, two reserved words, snapshot length, link type
    print $fh pack("$l $s $s $l $l $l $l", 0xa1b2c3d4, 2, 4, 0, 0, 262144, 1);
    for my $p (@packets) {
        my ($sec, $usec, $bytes) = @$p;
        # seconds, microseconds, bytes in the file, bytes on the wire
        print $fh pack("$l $l $l $l", $sec, $usec, length($bytes), length($bytes));
        print $fh $bytes;
    }
    close($fh) or die "mkpcap.pl: $dir/$name: $!\n";
}
exit 0;

#!/opt/perl/bin/perl
# recipes/monplugins/agent.pl: the stand-in SNMP agent for the one run of
# check_snmp. A short form of recipes/net-snmp/agent.pl.
#
#   perl agent.pl <port file> [seconds]
#
# SNMPv2c over UDP on 127.0.0.1, on a port the system picks, which goes into
# the port file (written as <port file>.tmp first, then renamed). Community
# "public"; a request with another version or community gets no answer, as a
# real agent gives none. Only GET is answered. Three objects:
#
#   1.3.6.1.2.1.1.1.0         sysDescr.0     string "test agent"
#   1.3.6.1.2.1.1.3.0         sysUpTime.0    TimeTicks 12345
#   1.3.6.1.2.1.31.1.1.1.6.1  ifHCInOctets.1 Counter64 5000000000
#
# Standard output gets one line for each request: "GET <object> ..." or
# "IGNORED ...". The perl of the build host has 32-bit integers, so the
# Counter64 is kept as its five bytes, 01 2a 05 f2 00.
#
# The script ends by itself after <seconds> (600 without the argument) with
# the status 3. TERM ends it with the status 0. The recipe stops it with
# TERM, by its process id.
use strict;
use warnings;
use IO::Socket::INET;

my ($portfile, $limit) = @ARGV;
defined $portfile or die "usage: agent.pl <port file> [seconds]\n";
$limit = 600 if !defined $limit;
$limit =~ /^[1-9][0-9]*$/ or die "agent.pl: the time limit is not a number: $limit\n";
$| = 1;
$SIG{ALRM} = sub { print "END alarm after $limit seconds\n"; exit 3; };
$SIG{TERM} = sub { print "END term\n"; exit 0; };
alarm $limit;

# object identifier => [BER type, content bytes]
my %mib = (
    '1.3.6.1.2.1.1.1.0'        => [ 0x04, 'test agent' ],
    '1.3.6.1.2.1.1.3.0'        => [ 0x43, "\x30\x39" ],
    '1.3.6.1.2.1.31.1.1.1.6.1' => [ 0x46, "\x01\x2a\x05\xf2\x00" ],
);

sub enc_len {
    my ($n) = @_;
    return chr($n) if $n < 128;
    return "\x81" . chr($n) if $n < 256;
    return "\x82" . pack('n', $n);
}

sub tlv {
    my ($type, $value) = @_;
    return chr($type) . enc_len(length $value) . $value;
}

# Returns the type, the content and the position after it.
sub get_tlv {
    my ($buf, $pos) = @_;
    die "short packet\n" if length($buf) < $pos + 2;
    my $type = ord(substr($buf, $pos, 1));
    my $len = ord(substr($buf, $pos + 1, 1));
    $pos += 2;
    if ($len & 0x80) {
        my $n = $len & 0x7f;
        die "bad length\n" if $n > 2 || length($buf) < $pos + $n;
        $len = 0;
        $len = ($len << 8) | ord(substr($buf, $pos++, 1)) for 1 .. $n;
    }
    die "short value\n" if length($buf) < $pos + $len;
    return ($type, substr($buf, $pos, $len), $pos + $len);
}

sub dec_oid {
    my @b = unpack('C*', $_[0]);
    my $first = shift @b;
    my @o = (int($first / 40), $first % 40);
    my $v = 0;
    for my $byte (@b) {
        $v = ($v << 7) | ($byte & 0x7f);
        next if $byte & 0x80;
        push @o, $v;
        $v = 0;
    }
    return join('.', @o);
}

sub uint {
    my $n = 0;
    $n = ($n << 8) | $_ for unpack('C*', $_[0]);
    return $n;
}

# answer <packet>: the reply, or undef for a packet that gets none.
sub answer {
    my ($req) = @_;
    my ($t, $msg) = get_tlv($req, 0);
    die "not a sequence\n" if $t != 0x30;
    my ($p, $vt, $ver, $ct, $comm, $pt, $pdu) = (0);
    ($vt, $ver, $p) = get_tlv($msg, $p);
    ($ct, $comm, $p) = get_tlv($msg, $p);
    ($pt, $pdu, $p) = get_tlv($msg, $p);
    if ($pt != 0xa0 || uint($ver) != 1 || $comm ne 'public') {
        printf "IGNORED pdu=%02x version=%d community=%s\n", $pt, uint($ver),
            ($comm eq 'public' ? 'public' : 'another');
        return undef;
    }
    my ($rid, $status, $index, $list);
    $p = 0;
    ($t, $rid, $p) = get_tlv($pdu, $p);
    ($t, $status, $p) = get_tlv($pdu, $p);
    ($t, $index, $p) = get_tlv($pdu, $p);
    ($t, $list, $p) = get_tlv($pdu, $p);
    my ($out, @asked) = ('');
    $p = 0;
    while ($p < length $list) {
        my $one;
        ($t, $one, $p) = get_tlv($list, $p);
        my ($ot, $oid) = get_tlv($one, 0);
        my $name = dec_oid($oid);
        push @asked, $name;
        # noSuchObject for an identifier that is not in the table
        my ($type, $value) = $mib{$name} ? @{ $mib{$name} } : (0x80, '');
        $out .= tlv(0x30, tlv(0x06, $oid) . tlv($type, $value));
    }
    print "GET @asked\n";
    return tlv(0x30, tlv(0x02, $ver) . tlv(0x04, $comm) .
        tlv(0xa2, tlv(0x02, $rid) . "\x02\x01\x00\x02\x01\x00" . tlv(0x30, $out)));
}

my $sock = IO::Socket::INET->new(Proto => 'udp', LocalAddr => '127.0.0.1', LocalPort => 0)
    or die "agent.pl: socket on 127.0.0.1: $!\n";
open my $pf, '>', "$portfile.tmp" or die "agent.pl: $portfile.tmp: $!\n";
print $pf $sock->sockport, "\n";
close $pf or die "agent.pl: $portfile.tmp: $!\n";
rename "$portfile.tmp", $portfile or die "agent.pl: rename $portfile.tmp: $!\n";

while (1) {
    my $req;
    defined $sock->recv($req, 65535) or next;
    my $reply = eval { answer($req) };
    if ($@) {
        print "IGNORED a packet: $@";
        next;
    }
    $sock->send($reply) if defined $reply;
}

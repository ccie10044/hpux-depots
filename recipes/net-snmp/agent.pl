#!/opt/perl/bin/perl
# A stand-in SNMP agent for the smoke test of the net-snmp tools. The depot is
# built without the net-snmp agent, so the tools need something to ask.
#   agent.pl FILE
# SNMPv2c over UDP on a port of 127.0.0.1 that the system picks; the port is
# written to FILE. Community "public"; a request with another community gets
# no answer, as a real agent gives none. Ten objects: three of the system
# group, a two-row ifTable of three columns, and one Counter64 above 2^32.
# GET, GETNEXT, GETBULK and SET (of an object that exists) are answered. Each
# request is printed as a line: the kind, then the object identifiers.
# This perl has 32-bit integers, so the Counter64 is kept as bytes.
use strict;
use warnings;
use IO::Socket::INET;

my ($portfile) = @ARGV;
die "usage: agent.pl FILE\n" unless defined $portfile;
$| = 1;
alarm 600;

# object identifier => [BER type, content bytes]
my %mib = (
  '1.3.6.1.2.1.1.1.0'        => [0x04, 'test agent'],            # sysDescr.0
  '1.3.6.1.2.1.1.3.0'        => [0x43, "\x30\x39"],              # sysUpTime.0, 12345
  '1.3.6.1.2.1.1.5.0'        => [0x04, 'hpux.example'],          # sysName.0
  '1.3.6.1.2.1.2.2.1.1.1'    => [0x02, "\x01"],                  # ifIndex.1
  '1.3.6.1.2.1.2.2.1.1.2'    => [0x02, "\x02"],                  # ifIndex.2
  '1.3.6.1.2.1.2.2.1.2.1'    => [0x04, 'lo0'],                   # ifDescr.1
  '1.3.6.1.2.1.2.2.1.2.2'    => [0x04, 'lan0'],                  # ifDescr.2
  '1.3.6.1.2.1.2.2.1.8.1'    => [0x02, "\x01"],                  # ifOperStatus.1, up
  '1.3.6.1.2.1.2.2.1.8.2'    => [0x02, "\x02"],                  # ifOperStatus.2, down
  '1.3.6.1.2.1.31.1.1.1.6.1' => [0x46, "\x01\x2a\x05\xf2\x00"],  # ifHCInOctets.1, 5000000000
);

sub cmp_oid {
  my @a = split /\./, $_[0];
  my @b = split /\./, $_[1];
  while (@a && @b) {
    my $c = shift(@a) <=> shift(@b);
    return $c if $c;
  }
  return @a <=> @b;
}
my @order = sort { cmp_oid($a, $b) } keys %mib;

sub enc_len {
  my $n = shift;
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
  my $type = ord(substr($buf, $pos, 1));
  my $len = ord(substr($buf, $pos + 1, 1));
  $pos += 2;
  if ($len & 0x80) {
    my $n = $len & 0x7f;
    $len = 0;
    $len = ($len << 8) | ord(substr($buf, $pos++, 1)) for 1 .. $n;
  }
  return ($type, substr($buf, $pos, $len), $pos + $len);
}

sub dec_oid {
  my @b = unpack('C*', shift);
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

sub enc_oid {
  my @o = split /\./, shift;
  my $s = chr($o[0] * 40 + $o[1]);
  for my $n (@o[2 .. $#o]) {
    my $t = chr($n & 0x7f);
    $n >>= 7;
    while ($n > 0) {
      $t = chr(0x80 | ($n & 0x7f)) . $t;
      $n >>= 7;
    }
    $s .= $t;
  }
  return $s;
}

sub uint {
  my $n = 0;
  $n = ($n << 8) | $_ for unpack('C*', shift);
  return $n;
}

sub varbind {
  my ($oid, $type, $value) = @_;
  return tlv(0x30, tlv(0x06, enc_oid($oid)) . tlv($type, $value));
}

# The object after $oid: its identifier and its varbind. Past the last one
# the answer is endOfMibView on the identifier that was asked.
sub next_vb {
  my $oid = shift;
  for my $k (@order) {
    return ($k, varbind($k, @{ $mib{$k} })) if cmp_oid($k, $oid) > 0;
  }
  return ($oid, varbind($oid, 0x82, ''));
}

my $sock = IO::Socket::INET->new(Proto => 'udp', LocalAddr => '127.0.0.1', LocalPort => 0)
  or die "agent.pl: socket: $!\n";
open(my $pf, '>', "$portfile.tmp") or die "agent.pl: $portfile.tmp: $!\n";
print $pf $sock->sockport, "\n";
close $pf;
rename("$portfile.tmp", $portfile) or die "agent.pl: rename: $!\n";

my %kind = (0xa0 => 'GET', 0xa1 => 'GETNEXT', 0xa3 => 'SET', 0xa5 => 'GETBULK');
while (1) {
  my $req;
  defined $sock->recv($req, 65535) or next;
  my ($t, $msg) = get_tlv($req, 0);
  next unless $t == 0x30;
  my ($vt, $ver, $ct, $comm, $pt, $pdu);
  my $p = 0;
  ($vt, $ver, $p) = get_tlv($msg, $p);
  ($ct, $comm, $p) = get_tlv($msg, $p);
  ($pt, $pdu, $p) = get_tlv($msg, $p);
  my $what = $kind{$pt} or next;
  if (uint($ver) != 1 || $comm ne 'public') {
    print "IGNORED $what version=", uint($ver), " community=$comm\n";
    next;
  }
  my ($t1, $rid, $t2, $f1, $t3, $f2, $t4, $vbl);
  $p = 0;
  ($t1, $rid, $p) = get_tlv($pdu, $p);
  ($t2, $f1, $p) = get_tlv($pdu, $p);    # error-status, or non-repeaters
  ($t3, $f2, $p) = get_tlv($pdu, $p);    # error-index, or max-repetitions
  ($t4, $vbl, $p) = get_tlv($pdu, $p);
  my @vb;
  $p = 0;
  while ($p < length $vbl) {
    my ($t5, $one);
    ($t5, $one, $p) = get_tlv($vbl, $p);
    my ($ot, $oid, $q) = get_tlv($one, 0);
    my ($valt, $val) = get_tlv($one, $q);
    push @vb, [dec_oid($oid), $valt, $val];
  }
  print "$what ", join(' ', map { $_->[0] } @vb), "\n";

  my $out = '';
  if ($what eq 'GET' || $what eq 'SET') {
    for my $v (@vb) {
      my ($oid, $valt, $val) = @$v;
      $mib{$oid} = [$valt, $val] if $what eq 'SET' && $mib{$oid};
      # noSuchObject for an identifier that is not in the table
      $out .= varbind($oid, $mib{$oid} ? @{ $mib{$oid} } : (0x80, ''));
    }
  } elsif ($what eq 'GETNEXT') {
    $out .= (next_vb($_->[0]))[1] for @vb;
  } else {
    my $nonrep = uint($f1);
    my $maxrep = uint($f2);
    $maxrep = 20 if $maxrep > 20;
    $nonrep = @vb if $nonrep > @vb;
    $out .= (next_vb($vb[$_][0]))[1] for 0 .. $nonrep - 1;
    my @cur = map { $_->[0] } @vb[$nonrep .. $#vb];
    for my $round (1 .. $maxrep) {
      for my $j (0 .. $#cur) {
        my ($oid, $text) = next_vb($cur[$j]);
        $out .= $text;
        $cur[$j] = $oid;
      }
    }
  }
  my $answer = tlv(0x30, tlv(0x02, $ver) . tlv(0x04, $comm) .
    tlv(0xa2, tlv(0x02, $rid) . "\x02\x01\x00\x02\x01\x00" . tlv(0x30, $out)));
  $sock->send($answer);
}

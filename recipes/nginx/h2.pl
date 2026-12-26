#!/opt/perl/bin/perl
# recipes/nginx/h2.pl: the two halves of one HTTP/2 request, for the smoke
# test in recipes/nginx/build.sh. "openssl s_client -alpn h2" carries the
# bytes; the curl of this host has no HTTP/2.
#
#   h2.pl request AUTHORITY PATH > REQUEST
#       the client's connection preface, an empty SETTINGS frame, and a
#       HEADERS frame for stream 1 with ":method GET", ":scheme https",
#       ":path PATH" and ":authority AUTHORITY" (RFC 9113; the header block
#       of RFC 7541 without the dynamic table and without Huffman codes)
#   h2.pl answer ANSWER BODY
#       reads the frames of ANSWER, writes the DATA of stream 1 to BODY and
#       one line to standard output:
#         settings=<n> status=<200|?> bytes=<n> end=<yes|no>
#       settings counts the SETTINGS frames that are not acknowledgements,
#       status is 200 when the header block begins with the indexed field
#       ":status 200" (0x88, behind a change of the table size at most) and
#       ? otherwise, end says whether END_STREAM came.
#
# Exit status 1 when the bytes are not whole frames, 2 for wrong use.
use strict;
use warnings;

my $what = shift @ARGV;
$what = '' if !defined $what;

sub frame {
    my ($type, $flags, $stream, $payload) = @_;
    return substr(pack('N', length $payload), 1) . pack('CCN', $type, $flags, $stream) . $payload;
}

if ($what eq 'request' && @ARGV == 2) {
    my ($authority, $path) = @ARGV;
    die "h2.pl: a name of more than 126 bytes\n" if length($authority) > 126 || length($path) > 126;
    my $block = "\x82\x87"
        . "\x04" . chr(length $path) . $path
        . "\x01" . chr(length $authority) . $authority;
    binmode STDOUT;
    print "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n", frame(4, 0, 0, ''), frame(1, 0x05, 1, $block);
    exit 0;
}
if ($what ne 'answer' || @ARGV != 2) {
    print STDERR "usage: h2.pl request AUTHORITY PATH > REQUEST\n       h2.pl answer ANSWER BODY\n";
    exit 2;
}

my ($in, $out) = @ARGV;
open my $h, '<', $in or die "h2.pl: $in: $!\n";
binmode $h;
my $all = do { local $/; <$h> };
close $h;
$all = '' if !defined $all;

my ($settings, $status, $end, $body, $p) = (0, '?', 'no', '', 0);
while ($p < length $all) {
    if ($p + 9 > length $all) {
        print STDERR "h2.pl: ", length($all) - $p, " bytes at $p are not a frame header\n";
        exit 1;
    }
    my ($hi, $lo, $type, $flags, $stream) = unpack 'CnCCN', substr $all, $p, 9;
    my $len = $hi * 65536 + $lo;
    $stream &= 0x7fffffff;
    if ($p + 9 + $len > length $all) {
        print STDERR "h2.pl: the frame of type $type and $len bytes at $p is cut off\n";
        exit 1;
    }
    my $payload = substr $all, $p + 9, $len;
    print STDERR "h2.pl: frame type $type flags $flags stream $stream bytes $len\n";
    $settings++ if $type == 4 && !($flags & 1);
    if ($type == 1 && $stream == 1) {
        my $block = $payload;
        $block =~ s/^[\x20-\x3e]//;
        $status = '200' if substr($block, 0, 1) eq "\x88";
    }
    $body .= $payload if $type == 0 && $stream == 1;
    $end = 'yes' if ($type == 0 || $type == 1) && $stream == 1 && ($flags & 1);
    $p += 9 + $len;
}
open my $o, '>', $out or die "h2.pl: $out: $!\n";
binmode $o;
print $o $body;
close $o or die "h2.pl: $out: $!\n";
print "settings=$settings status=$status bytes=", length($body), " end=$end\n";
exit 0;

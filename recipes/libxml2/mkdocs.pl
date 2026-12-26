#!/opt/perl/bin/perl
# recipes/libxml2/mkdocs.pl: write the test documents of the smoke test that
# are not plain ASCII, and the bytes xmllint is to make of each.
#
#   perl mkdocs.pl <directory>
#
# A shell here-document cannot hold a byte order mark or a zero byte, and
# HP's echo and printf differ on escapes. Every file is written in binary
# mode from the code points and byte values below; nothing is read. The
# names are printed, one a line, for the recipe's list of files to remove.
#
#   l1.xml     ISO-8859-1, declared; e with acute as the one byte E9
#   l1.want    the same in UTF-8 (C3 A9), declaration "UTF-8"
#   u16be.xml  UTF-16, byte order mark FE FF: EURO SIGN, "5", a blank and
#   u16le.xml  U+1F600, which is a surrogate pair; the same with FF FE
#   u16.want   both in UTF-8: E2 82 AC, 35, 20, F0 9F 98 80
#   a.xml      ASCII, no encoding declared
#   a16.want   a.xml as "UTF-16": FF FE and little-endian units, which is
#              what UTF8ToUTF16() of encoding.c writes on every host
#   a16be.want a.xml as "UTF-16BE": big-endian units, no mark
#   l9.xml     ISO-8859-15, declared; EURO SIGN as the one byte A4. Only
#   l9.want    iconv knows that table in a build with iconv. In UTF-8.
#   l9l1.want  l9.xml as ISO-8859-1, which has no euro: &#8364;
#   ja.xml     UTF-8, two kanji (U+65E5 U+672C)
#   ja.want    the same as Shift_JIS (93 FA 96 7B), through iconv
#   u4be.xml   UCS-4, big-endian and little-endian, no mark: found by the
#   u4le.xml   first four bytes, converted by iconv
#   u4.want    both in UTF-8
use strict;
use warnings;

my $dir = shift @ARGV;
defined $dir && -d $dir && !@ARGV or die "usage: mkdocs.pl <directory>\n";

sub put {
    my ($name, $bytes) = @_;
    open my $fh, '>', "$dir/$name" or die "mkdocs.pl: $dir/$name: $!\n";
    binmode $fh;
    print $fh $bytes or die "mkdocs.pl: $dir/$name: $!\n";
    close $fh or die "mkdocs.pl: $dir/$name: $!\n";
    print "$name\n";
}

# Code points of a text of ASCII characters.
sub cp {
    return map { ord } split //, $_[0];
}

sub utf8 {
    my $out = '';
    for my $c (@_) {
        if ($c < 0x80) {
            $out .= pack 'C', $c;
        } elsif ($c < 0x800) {
            $out .= pack 'CC', 0xc0 | ($c >> 6), 0x80 | ($c & 0x3f);
        } elsif ($c < 0x10000) {
            $out .= pack 'CCC', 0xe0 | ($c >> 12), 0x80 | (($c >> 6) & 0x3f),
                0x80 | ($c & 0x3f);
        } else {
            $out .= pack 'CCCC', 0xf0 | ($c >> 18), 0x80 | (($c >> 12) & 0x3f),
                0x80 | (($c >> 6) & 0x3f), 0x80 | ($c & 0x3f);
        }
    }
    return $out;
}

# UTF-16 units, "n" big-endian or "v" little-endian.
sub utf16 {
    my ($order, @c) = @_;
    my $out = '';
    for my $c (@c) {
        if ($c > 0xffff) {
            my $v = $c - 0x10000;
            $out .= pack "$order$order", 0xd800 + ($v >> 10), 0xdc00 + ($v & 0x3ff);
        } else {
            $out .= pack $order, $c;
        }
    }
    return $out;
}

sub decl {
    my ($enc) = @_;
    return defined $enc ? qq{<?xml version="1.0" encoding="$enc"?>\n}
        : qq{<?xml version="1.0"?>\n};
}

# ISO-8859-1 in, UTF-8 out.
put('l1.xml', decl('ISO-8859-1') . "<p>caf\xe9</p>\n");
put('l1.want', decl('UTF-8') . "<p>caf\xc3\xa9</p>\n");

# UTF-16 with a byte order mark, both orders.
my @body16 = (cp('<p>'), 0x20ac, 0x35, 0x20, 0x1f600, cp("</p>\n"));
put('u16be.xml', "\xfe\xff" . utf16('n', cp(decl('UTF-16')), @body16));
put('u16le.xml', "\xff\xfe" . utf16('v', cp(decl('UTF-16')), @body16));
put('u16.want', decl('UTF-8') . utf8(@body16));

# UTF-8 in, UTF-16 out.
put('a.xml', decl() . "<p>A</p>\n");
put('a16.want', "\xff\xfe" . utf16('v', cp(decl('UTF-16') . "<p>A</p>\n")));
put('a16be.want', utf16('n', cp(decl('UTF-16BE') . "<p>A</p>\n")));

# Through iconv: ISO-8859-15 in, Shift_JIS out, UCS-4 in.
put('l9.xml', decl('ISO-8859-15') . "<p>\xa4</p>\n");
put('l9.want', decl('UTF-8') . '<p>' . utf8(0x20ac) . "</p>\n");
put('l9l1.want', decl('ISO-8859-1') . "<p>&#8364;</p>\n");
put('ja.xml', decl('UTF-8') . '<p>' . utf8(0x65e5, 0x672c) . "</p>\n");
put('ja.want', decl('Shift_JIS') . "<p>\x93\xfa\x96\x7b</p>\n");
my @body4 = (cp(decl('UCS-4')), cp('<p>'), 0x20ac, cp("</p>\n"));
put('u4be.xml', pack('N*', @body4));
put('u4le.xml', pack('V*', @body4));
put('u4.want', decl('UTF-8') . '<p>' . utf8(0x20ac) . "</p>\n");
exit 0;

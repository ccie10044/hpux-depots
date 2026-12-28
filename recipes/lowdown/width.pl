# width.pl <term.c> <gemini.c>: columns of a text, counted character by character
#
# HP-UX's locales end at U+FFFF: mbrtowc() refuses a character of four bytes,
# and the text would count as many columns as it has bytes. In C.utf8 it calls
# every character of more than one byte incomplete, the width came out as 0,
# and a horizontal rule was left out.
use strict;
use warnings;

my $new = <<'C';
	const unsigned char *u = (const unsigned char *)buf;
	size_t	 	 i, n, csz = 0;
	mbstate_t	 mbs;
	wchar_t		 c;
	int		 w;

	memset(&mbs, 0, sizeof(mbstate_t));
	for (i = 0; i < sz; i += n) {
		if (MB_CUR_MAX > 1 && u[i] >= 0xf0 && u[i] <= 0xf4 &&
		    i + 3 < sz && (u[i + 1] & 0xc0) == 0x80 &&
		    (u[i + 2] & 0xc0) == 0x80 && (u[i + 3] & 0xc0) == 0x80) {
			csz += 2;
			n = 4;
			continue;
		}
		n = mbrtowc(&c, buf + i, sz - i, &mbs);
		if (n == 0)
			break;
		if (n == (size_t)-1 || n == (size_t)-2 || (w = wcwidth(c)) < 0)
			return sz;
		csz += w;
	}
	return csz;
}
C

for my $file (@ARGV) {
    open my $f, '<', $file or die "$file: $!\n";
    my $s = do { local $/; <$f> };
    close $f;
    my $head = $file =~ /gemini/ ? 'const struct lowdown_buf \*in\)' : 'const char \*buf, size_t sz\)';
    my $body = $file =~ /gemini/ ? "\tconst char\t*buf = in->data;\n\tsize_t\t\t sz = in->size;\n$new" : $new;
    my $n = $s =~ s/(\nrndr_mbswidth\([^)]*$head\n\{\n).*?\n\}\n/$1$body/s;
    die "$file: rndr_mbswidth() not found\n" if !$n;
    open $f, '>', $file or die "$file: $!\n";
    print $f $s;
    close $f or die "$file: $!\n";
}
print "width.pl: ", scalar @ARGV, " files\n";

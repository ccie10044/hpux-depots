# lc.pl <file.c>... : printf("%lc", (wint_t) c) becomes printf("%ls", WC1(c)).
# The libc of 11.11 writes MB_CUR_MAX bytes for %lc in a multibyte locale, the
# character and what is behind it in a buffer; %ls of one character is right.
use strict;
my ($files, $all) = (0, 0);
for my $f (@ARGV) {
	open my $h, '<', $f or die "$f: $!\n";
	my $s = do { local $/; <$h> };
	close $h;
	next unless $s =~ /%lc/;
	my $n = 0;
	# a statement: from the format to the semicolon behind the call
	my $str = qr/"(?:[^"\\\n]|\\.)*"/;
	$s =~ s{("(?:[^"\\\n]|\\.)*%lc(?:[^"\\\n]|\\.)*"(?:[^";']|$str|'(?:[^'\\]|\\.)+')*;)}{
		my $c = $1;
		my $k = ($c =~ s/%lc/%ls/g);
		my $m = ($c =~ s/\(wint_t\)\s*((?:L'(?:[^'\\]|\\.)+'|[^(),]|(\((?:[^()]|(?2))*\)))+)/WC1($1)/g) || 0;
		$m ||= ($c =~ s/(ps->src\.contents\[[^\]]*\]|\bo(?:pt)?->shortopt\w*|L'\w')/WC1($1)/g) || 0;
		die "$f: $k formats, $m characters: $c\n" if $k != $m;
		$n += $k;
		$c;
	}gex;
	die "$f: a %lc is left\n" if $s =~ /%lc/;
	$s =~ s{^(#include "(?:\.\.\/)?common.h"\n)}{$1#define WC1(c) ((const wchar_t[2]) { (wchar_t) (c), L'\\0' })\n}m or die "$f: no common.h\n";
	open $h, '>', $f or die "$f: $!\n";
	print $h $s;
	close $h or die "$f: $!\n";
	$files++;
	$all += $n;
}
print "$all $files\n";

#!/usr/bin/perl
# List the manual pages under a directory that HP-UX 11.11 prints wrongly,
# for three reasons that give no message when the page is read:
#
#   \:   groff's break point. HP's nroff writes a vertical tab for it and
#        col takes that as "one line up": the rest of the line is printed
#        over the line above.
#   \~   groff's unbreakable space. HP's nroff prints a tilde.
#   a table with more than 62 text blocks (T{ ... T}). HP's tbl quits at
#        the 63rd, "Too many text block diversions".
#
# tools/man-hpux.pl mends all three; this only looks, and it looks at the
# source of a page, not at what nroff makes of it. Comment lines are left
# out. A page in a directory of compressed pages (man1.Z) is not read.
# A directory given by a link is followed (/opt/git is one on the build
# host); a link below it is not.
#
#   perl man-scan.pl /build/pkg/msmtp-1.8.34/opt/msmtp
#   perl man-scan.pl /opt/git /opt/less
#
# Exit status: 0 nothing found, 1 at least one page listed, 2 no page was
# read at all.
use strict;
use File::Find;

my $TBLMAX = 62;
@ARGV or die "usage: man-scan.pl <directory>...\n";
my ($read, $listed) = (0, 0);
for my $top (@ARGV) {
	-d $top or do { print STDERR "man-scan.pl: no directory $top\n"; next };
	my @pages;
	find({ no_chdir => 1, wanted => sub {
		push @pages, $File::Find::name
		    if -f $_ && !-l $_ && m{/man[1-9][^/.]*/[^/]+\.[1-9][^/]*$};
	} }, -l $top ? "$top/." : $top);
	s{/\./}{/} for @pages;
	for my $f (sort @pages) {
		open(my $h, '<', $f) or next;
		$read++;
		my ($bp, $ti, $big, $n, $in) = (0, 0, 0, 0, 0);
		while (my $l = <$h>) {
			next if $l =~ /^[.']\s*\\"/;
			# an escape is a backslash after an even number of them
			while ($l =~ /(?<!\\)(?:\\\\)*\\([:~])/g) {
				$1 eq ':' ? $bp++ : $ti++;
			}
			if ($l =~ /^\.TS\b/) {
				($in, $n) = (1, 0);
			} elsif ($l =~ /^\.TE\b/) {
				$big = $n if $n > $TBLMAX && $n > $big;
				$in = 0;
			} elsif ($in && $l =~ /T\{\s*$/) {
				$n++;
			}
		}
		close($h);
		next unless $bp || $ti || $big;
		$listed++;
		my @w;
		push @w, "$bp break point" . ($bp == 1 ? '' : 's') if $bp;
		push @w, "$ti tilde space" . ($ti == 1 ? '' : 's') if $ti;
		push @w, "a table of $big text blocks" if $big;
		print "$f: ", join(', ', @w), "\n";
	}
}
print "man-scan.pl: $read pages read, $listed listed\n";
exit($read == 0 ? 2 : $listed ? 1 : 0);

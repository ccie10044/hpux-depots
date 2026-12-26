#!/usr/bin/perl
# Print every manual page under a directory the way HP-UX 11.11's man does,
#
#   tbl -TX page | neqn | nroff -h -man | col -x
#
# and list the pages that lose text or make one of the four complain. When
# tbl quits, the rest of the page is gone; it says so on stderr, which scrolls
# by above the pager. nroff can stop without a word. So two things are asked
# of each page: no message from any of the four, and the page's last section
# heading in what came out.
#
#   perl man-check.pl /build/pkg/git-2.98.0/opt/git
#   perl man-check.pl /opt/git /opt/findutils
#
# tools/man-scan.pl reads the source for signs that print wrongly without
# either of these; the two do not replace each other. tools/man-hpux.pl mends
# what both find. This one needs HP's tbl, neqn and nroff, so it runs on the
# build host only, at about six pages a second.
#
# Exit status: 0 nothing found, 1 at least one page listed, 2 no page was
# read at all or a program is missing.
use strict;
use File::Find;

@ARGV or die "usage: man-check.pl <directory>...\n";
$ENV{LC_ALL} = 'C';
$ENV{PATH} = '/usr/bin:/usr/ccs/bin';
delete @ENV{qw(COLUMNS LINES TERM)};
for my $p (qw(tbl neqn nroff col)) {
	-x "/usr/bin/$p" or do { print STDERR "man-check.pl: no /usr/bin/$p\n"; exit 2 };
}
my $tmp = "/var/tmp/man-check.$$";
my @tmp = map { "$tmp.$_" } qw(tbl neqn nroff col out);
END { unlink @tmp if @tmp }

sub slurp {
	my ($f) = @_;
	open(my $h, '<', $f) or return '';
	local $/;
	my $t = <$h>;
	return defined $t ? $t : '';
}

# what a heading looks like once it is printed: letters and digits only
sub bare {
	my ($t) = @_;
	$t =~ s/.\x08//g;
	$t =~ s/\\f(?:\(..|\[[^\]]*\]|.)//g;
	$t =~ s/\\s[-+]?\d//g;
	$t =~ s/\\\(..//g;
	$t =~ s/\\\[[^\]]*\]//g;
	$t =~ s/\\.//g;
	$t =~ s/[^A-Za-z0-9]//g;
	return uc $t;
}

my ($read, $listed) = (0, 0);
for my $top (@ARGV) {
	-d $top or do { print STDERR "man-check.pl: no directory $top\n"; next };
	my @pages;
	find({ no_chdir => 1, wanted => sub {
		push @pages, $File::Find::name
		    if -f $_ && !-l $_ && m{/man[1-9][^/.]*/[^/]+\.[1-9][^/]*$};
	} }, -l $top ? "$top/." : $top);
	s{/\./}{/} for @pages;
	for my $f (sort @pages) {
		my $src = slurp($f);
		next if $src =~ /\A\s*\.so\s/;
		$read++;
		my @why;
		if ($f =~ /'/) {
			print "$f: a quote in the name, not read\n";
			$listed++;
			next;
		}
		system("tbl -TX '$f' 2> $tmp[0] | neqn 2> $tmp[1] | nroff -h -man 2> $tmp[2] | col -x 2> $tmp[3] > $tmp[4]");
		for my $k (0 .. 3) {
			my $m = slurp($tmp[$k]);
			next if $m !~ /\S/;
			my $n = grep { /\S/ } split /\n/, $m;
			$m =~ s/\s+/ /g;
			$m =~ s/^ //;
			$m =~ s/\Q$f\E: //g;
			push @why, qw(tbl neqn nroff col)[$k] . ": " . substr($m, 0, 90) . ($n > 2 ? " ($n lines)" : '');
		}
		my @h;
		for my $l (split /\n/, $src) {
			next unless $l =~ /^\.\s*S[Hh]\s+(.*\S)/;
			my $t = $1;
			$t =~ s/\s*\\".*//;
			$t = bare($t);
			push @h, $t if length $t;
		}
		# on a line of its own: "GIT" is in every page header too
		push @why, "the last section heading ($h[-1]) is not printed"
		    if @h && !grep { $_ eq $h[-1] } map { bare($_) } split /\n/, slurp($tmp[4]);
		next unless @why;
		$listed++;
		print "$f: ", join('; ', @why), "\n";
	}
}
print "man-check.pl: $read pages read, $listed listed\n";
exit($read ? ($listed ? 1 : 0) : 2);

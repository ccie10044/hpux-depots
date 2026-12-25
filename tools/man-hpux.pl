#!/usr/bin/perl
# Make man(7) source fit for the nroff of HP-UX 11.11.
#
#   mandoc -Tman page.1 | perl man-hpux.pl > page.man
#   perl man-hpux.pl -s < in.man > out.man
#
# HP's nroff prints nothing at all for the special characters that it does not
# know, and "mandoc -Tman" writes them for the plain ASCII signs: \(ha for ^,
# \(ti for ~, \(la and \(ra for < and >, \(aq for ', \(lq and \(rq for the
# double quotes. In the manual of a shell that is every caret, every angle
# bracket and every quote of the page, without a message from nroff. This
# filter writes the ASCII sign in their place:
#
#   \(ha ^   \(ti ~   \(la <   \(ra >   \(lB [   \(rB ]   \(ba |   \(rs \e
#   \(en \-
#   \(aq \(cq '      \(oq `      \(lq \(rq \(dq "
#
# A quote gets \& in front of it, so that one at the start of a line is not
# read as a control character.
#
# Inside a quoted argument of a macro a double quote becomes two single
# quotes. roff spells a double quote there as two of them, but HP's man
# macros hand the arguments of .B, .BR and their like on in new quotes, and
# on that way the pair ends the argument early: "maybe consider using" came
# out as "maybe considerusing". Two single quotes pass, and read the same.
#
# A text line that begins with a font change and then a dot or a quote, as
# in \fI.so\fR, is a request to HP's nroff: it looked for a file to read for
# that one, and a name it does not know as a request is dropped with the
# rest of the line and without a message. Such a line gets \& after the
# font change.
#
# Comment lines pass as they are. Other special characters pass as they are
# too: nroff knows \(em, \(bu, \(co, \(hy, \(mi and \(ga.
#
# HP's nroff has no \[name] form and prints the name in its brackets. A
# two-letter name is the same character as with \( and is read as that:
# tmux.1 writes \[ti]/.tmux.conf and \[aq]. mandoc passes on a \[uXXXX] that
# a manual has; the six for typographic quotes and dashes (pkgconf's pc.5
# writes "It\[u2019]s") are read as the two-letter names above. With -s, any
# other one that is left outside a comment is an error: the line number goes
# to stderr and the exit status is 1.
#
# Tables. "mandoc -Tman" writes an mdoc column list as a tbl table, and HP's
# man sends every page through tbl. Two things in that table do not survive
# tbl: the format line has one column for each width the list was given, and
# tbl drops the cells of a row beyond that, which in tmux.1 is the whole
# third column of the format variables; and there is a .PP between the rows,
# which under tbl is a blank line and the end of the table's indent. For a
# table whose format line is only "l" columns the .PP lines are taken out
# and the format line gets as many columns as the longest row has.
use strict;

my $strict = (@ARGV && $ARGV[0] eq '-s') ? shift @ARGV : 0;
my %plain = (ha => '^', ti => '~', la => '<', ra => '>', lB => '[', rB => ']',
    ba => '|', rs => '\\e', en => '\\-');
my %quote = (aq => "'", cq => "'", oq => '`', lq => '"', rq => '"', dq => '"');
my %uni = ('2018' => 'oq', '2019' => 'cq', '201C' => 'lq', '201D' => 'rq',
    '2013' => 'en', '2014' => 'em');
my $left = 0;

my @in = <STDIN>;
my @page;
for (my $i = 0; $i < @in; $i++) {
	if ($in[$i] =~ /^\.TS\s*$/ && $i + 1 < @in && $in[$i + 1] =~ /^l(?: l)*\.\s*$/) {
		my $j = $i + 2;
		$j++ while $j < @in && $in[$j] !~ /^\.TE\b/;
		if ($j < @in) {
			my @rows = grep { !/^\.PP\s*$/ } @in[$i + 2 .. $j - 1];
			my $cols = 1;
			for my $r (@rows) {
				next if $r =~ /^[.']/;
				my $c = 1 + ($r =~ tr/\t//);
				$cols = $c if $c > $cols;
			}
			push @page, ".TS\n", join(' ', ('l') x $cols) . ".\n", @rows, $in[$j];
			$i = $j;
			next;
		}
	}
	push @page, $in[$i];
}

my $lineno = 0;
for my $line (@page) {
	$lineno++;
	if ($line =~ /^[.']\s*\\"/) {
		print $line;
		next;
	}
	my $macro = ($line =~ /^[.']/);
	$line =~ s/^((?:\\f(?:\(..|.))+)([.'])/$1\\&$2/ unless $macro;
	my $inq = 0;
	my $out = '';
	# One token at a time: an escape, or a single character.
	while ($line =~ /\G(\\\((..)|\\\[[^\]\n]*\]|\\.|.|\n)/gs) {
		my ($tok, $name) = ($1, $2);
		if ($tok =~ /^\\\[u([0-9A-Fa-f]{4})\]$/ && exists $uni{uc $1}) {
			$name = $uni{uc $1};
			$tok = "\\($name";
		} elsif ($tok =~ /^\\\[([^\]]{2})\]$/) {
			$name = $1;
			$tok = "\\($name";
		}
		if (defined $name && exists $plain{$name}) {
			$out .= $plain{$name};
		} elsif (defined $name && exists $quote{$name}) {
			my $c = $quote{$name};
			if ($c eq '"' && $macro && $inq) {
				$out .= "''";
			} else {
				$out .= '\\&' . $c;
			}
		} else {
			$inq = !$inq if $tok eq '"' && $macro;
			if ($tok =~ /^\\\[/) {
				$left++;
				print STDERR "man-hpux.pl: line $lineno: $tok is left as it is\n" if $strict;
			}
			$out .= $tok;
		}
	}
	print $out;
}
exit(($strict && $left) ? 1 : 0);

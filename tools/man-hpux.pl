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
# writes "It\[u2019]s") are read as the two-letter names above. The four that
# draw a tree of files (quilt.1) become - | and +. With -s, any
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
#
# Macro names. HP's nroff takes two characters for the name of a macro and
# reads what follows as the name of the macro that ends the definition:
# ".de URL" defines UR up to a line ".L". A page has no such line, so
# everything after the definition is gone, the whole body of the page,
# without a message. Asciidoctor writes that definition at the top of every
# page it makes (the manual of PCRE2 10.50 came out as a title line and a
# page number). The definition is taken out here, and so is the block after
# it that only groff reads, ".if \n[.g] \{\" to ".\}", which adds to the
# macro. A line that calls it, .URL or .MTO with an address, a text and what
# follows, is written as the macro would have: the text in italics, then the
# address in angle brackets. With -s, any other .de or .am with a name of
# more than two characters is an error.
#
# Fonts. nroff does not know the constant-width fonts CR, CW, CB and CI and
# stays in the font it was in. The \fP after such a word then goes back to
# the font before that one, and the text that follows is bold or underlined
# up to the next change: after "\fBtwo\fP three \f(CRfour\fP" the rest of
# the line came out bold. They are written as \fR, \fR, \fB and \fI.
#
# Break points. \: is groff's "the line may be broken here"; it prints
# nothing. HP's nroff writes a vertical tab for it, and col reads a
# vertical tab as "one line up": what follows on the line is printed over
# the line above. git's pages have one after every "..." of a synopsis
# ("[--chm]d=(+|-)x]" in git-add.1), and msmtp.1 has 19 in one example
# line, the rest of which landed 19 lines higher. It is taken out.
#
# \~ is groff's space that a line is not broken at. HP's nroff prints a
# tilde for it ("cc\~dd" comes out as "cc~dd"); "\ " is the same space in
# every nroff, and is written in its place.
#
# Colours and font families. \m[blue] and \M[red] set a colour in groff,
# \F[T] a font family. HP's nroff knows neither and prints what follows the
# backslash: "see m[blue]the bundle URI design documentm[]" in the pages of
# git, which DocBook writes with a colour around every link. They are taken
# out. (\FB and \FR in a heading of git are \fB and \fR that a stylesheet
# put in capitals; groff takes them for a family and prints nothing either.)
#
# Text blocks. HP's tbl takes 62 text blocks (T{ ... T}) in one table and
# stops at the 63rd with "Too many text block diversions" and "tbl quits"
# (measured: 62 pass, 63 do not). The count starts again with every .TS. A
# table with more is written as several tables, cut between two rows, each
# with the option line of the first and its share of the format lines.
# tigrc.5 of tig 2.6.1 has one of 66, git-status.1 of git 2.98.0 one of 69
# in two parts with a .T& between them. With -s, a table that cannot be cut
# (one row with more than 62) is an error.
#
# Column formats. HP's tbl takes 10 characters between the brackets of a
# column width and quits at more, "column width too long", and what it had
# not read yet, the rest of the page, is gone. DocBook writes the width of
# the text of a numbered list as w(\n(.lu*75u/100u): git-reset.1 of git
# 2.98.0 ended at the first of its lists. Such a width is put in a number
# register in front of the table. The \h'-2n' at the end of the number's
# cell, which moves nothing that nroff prints, is taken out, because nroff
# answers each one with "Zero field width.". The column flag x of groff
# (the widest column that fits) is "bad table specification character" and
# ends the page the same way (xargs.1 of findutils 4.11.0); it is dropped.
#
# Long lines. neqn, which man runs on every page, takes 1199 bytes and
# prints "eqn: input line too long" on the reader's terminal from 1200 on
# (measured; the text itself passes). A line of filled text of more than
# 1000 bytes is written as several, cut the way the next paragraph says.
#
# Long arguments. HP's nroff takes a macro argument of about 480 bytes (a
# little more when part of it is font changes) and ends the page at a longer
# one, "Macro argument too long": openssl-verify.1 of OpenSSL 3.5.10 has an
# .IP with 25 options in one tag of 653 bytes. An .IP whose tag is longer
# than 400 bytes is written as several, one under the other with no line
# between them, each cut after a comma that follows a font change back to
# roman. A long .IX line, the index entry pod2man writes for the same tag,
# prints nothing and is left out. With -s, any other macro line with an argument of more than 470
# bytes is an error.
#
# Long lines in a text block. tbl keeps the lines of a text block in a
# macro, and HP's nroff takes a line of 300 bytes there and not one of 301:
# from such a line on it prints nothing, not the rest of the table and not
# the rest of the page, with no message and status 0. tigmanual.7 of tig
# 2.6.1 has one of 389 bytes in its fourth table, and the page ended in the
# middle of the third. Outside a table a line of 647 bytes is printed. A
# text line of a text block that is longer than 240 bytes is written as
# several, cut at a space that does not follow the end of a sentence, so
# that the filled text stays the same. With -s, a line that is still
# longer than 300 bytes (no such space in it) is an error.
use strict;

my $strict = (@ARGV && $ARGV[0] eq '-s') ? shift @ARGV : 0;
my %plain = (ha => '^', ti => '~', la => '<', ra => '>', lB => '[', rB => ']',
    ba => '|', rs => '\\e', en => '\\-',
    'box-' => '\\-', 'box|' => '|', 'box+' => '+');
my %quote = (aq => "'", cq => "'", oq => '`', lq => '"', rq => '"', dq => '"');
my %uni = ('2018' => 'oq', '2019' => 'cq', '201C' => 'lq', '201D' => 'rq',
    '2013' => 'en', '2014' => 'em',
    '2500' => 'box-', '2502' => 'box|', '2514' => 'box+', '251C' => 'box+');
my $left = 0;
my $TBLMAX = 62;
my $LINEMAX = 240;
my $LINEHARD = 300;
my $EQNMAX = 1000;
my $WIDTHOVER = 11;
my $TAGMAX = 400;
my $ARGHARD = 470;

# cut_line(<line without its newline>, <bytes>): the line as pieces of at most
# that many bytes; the last one is longer if there is no place to cut.
sub cut_line {
	my ($rest, $max) = @_;
	my @out;
	while (length($rest) > $max) {
		my $head = substr($rest, 0, $max + 1);
		my $cut = -1;
		# a space after a word, not after the end of a sentence or an
		# escaped space, and not in front of what nroff would read as
		# a request
		$cut = pos($head) - 1 while $head =~ /(?<=[^\\.?!"')\]* ]) (?=[^ .'])/g;
		last if $cut < 1;
		push @out, substr($rest, 0, $cut);
		$rest = substr($rest, $cut + 1);
	}
	return (@out, $rest);
}

# cut_tag(<line>): the line, or several for an .IP with a tag of more than
# $TAGMAX bytes, or none for an .IX (pod2man's index entry) that is longer.
sub cut_tag {
	my ($l) = @_;
	return () if length($l) > $TAGMAX && $l =~ /^\.IX /;
	return $l unless $l =~ /^\.IP "([^"]{$TAGMAX,})"(.*)$/ && length($1) > $TAGMAX;
	my ($rest, $tail) = ($1, $2);
	my @tag;
	while (length($rest) > $TAGMAX) {
		my $cut = rindex(substr($rest, 0, $TAGMAX), '\\fR, ');
		return $l if $cut < 1;
		push @tag, substr($rest, 0, $cut + 4);
		$rest = substr($rest, $cut + 5);
	}
	push @tag, $rest;
	return (".IP \"$tag[0]\"$tail\n", ".PD 0\n",
	    (map { ".IP \"$_\"$tail\n" } @tag[1 .. $#tag]), ".PD\n");
}

# fix_format(<lines .TS to .TE>): the lines to put in front of the table, and
# the table with format lines that HP's tbl reads.
sub fix_format {
	my @t = @_;
	my (@front, $tab, $infmt, $inb) = ();
	($tab, $infmt, $inb) = ("\t", 1, 0);
	for my $k (1 .. $#t - 1) {
		if ($k == 1 && $t[$k] =~ /;\s*$/) {
			$tab = $1 if $t[$k] =~ /\btab\s*\((.)\)/;
		} elsif ($infmt) {
			$t[$k] =~ s/(\([^)]*\))|[xX]/defined $1 ? $1 : ''/ge;
			$t[$k] =~ s{([wW])\(([^)]{$WIDTHOVER,})\)}{
				my $reg = 'z' . chr(ord('A') + @front);
				push @front, ".nr $reg $2\n";
				"$1(\\n(${reg}u)";
			}ge;
			$infmt = 0 if $t[$k] =~ /\.\s*$/;
		} elsif ($inb) {
			$inb = 0 if $t[$k] =~ /^T\}/;
			$inb = 1 if $t[$k] =~ /^T\}.*T\{\s*$/;
		} elsif ($t[$k] =~ /^\.T&/) {
			$infmt = 1;
		} else {
			$t[$k] =~ s/\\h'-[\d.]+n'(?=\Q$tab\E|$)//g;
			$inb = 1 if $t[$k] =~ /T\{\s*$/;
		}
	}
	return (\@front, \@t);
}

# fold_blocks(<lines .TS to .TE>): the same lines, with a text line of a
# text block that is longer than $LINEMAX bytes written as several.
sub fold_blocks {
	my @out;
	my $inb = 0;
	for my $l (@_) {
		if ($inb && $l =~ /^T\}/) {
			$inb = 0;
		} elsif ($inb && $l !~ /^[.']/ && length($l) > $LINEMAX + 1) {
			chomp $l;
			my @cut = cut_line($l, $LINEMAX);
			if (length($cut[-1]) > $LINEHARD) {
				$left++;
				print STDERR "man-hpux.pl: a text block has a line of " . length($cut[-1]) .
				    " bytes that cannot be cut; HP's nroff takes $LINEHARD\n" if $strict;
			}
			push @out, map { "$_\n" } @cut;
			next;
		}
		$inb = 1 if $l =~ /T\{\s*$/;
		push @out, $l;
	}
	return @out;
}

# split_table(<lines .TS to .TE>): the same lines, or the table as several
# tables of at most $TBLMAX text blocks each.
sub split_table {
	my @t = @_;
	my $blocks = grep { /T\{\s*$/ } @t;
	return @t if $blocks <= $TBLMAX;
	my $k = 1;
	my $opt;
	$opt = $t[$k++] if $t[$k] =~ /;\s*$/;
	# rows: [number of text blocks, lines, format line]
	my (@fmt, @rows);
	my ($cur, $inb, $infmt, $r) = (undef, 0, 1, 0);
	my $bad = 0;
	for my $l (@t[$k .. $#t - 1]) {
		if ($infmt) {
			my $f = $l;
			$infmt = 0 if $f =~ s/\.\s*$//;
			$f =~ s/\s*$//;
			push @fmt, $f;
			next;
		}
		if (!$inb && $l =~ /^\.T&/) {
			# from here on the rows have other format lines
			$bad = 1 if $cur;
			($infmt, $r, @fmt) = (1, 0);
			next;
		}
		$cur = [0, [], $fmt[$r < $#fmt ? $r : $#fmt]] unless $cur;
		push @{$cur->[1]}, $l;
		if ($inb) {
			next unless $l =~ /^T\}/;
			$inb = 0;
		} elsif ($l =~ /^[.']/ || $l =~ /^[_=]\s*$/) {
			# a request or a rule between two rows: it stays with
			# the row that follows it
			next;
		}
		if ($l =~ /T\{\s*$/) {
			$inb = 1;
			$cur->[0]++;
			next;
		}
		push @rows, $cur;
		$cur = undef;
		$r++;
	}
	$bad = 1 if $cur || $infmt || grep { $_->[0] > $TBLMAX } @rows;
	if ($bad) {
		$left++;
		print STDERR "man-hpux.pl: a table has $blocks text blocks and cannot be cut; HP's tbl takes $TBLMAX\n" if $strict;
		return @t;
	}
	my $parts = int(($blocks + $TBLMAX - 1) / $TBLMAX);
	my $aim = int(($blocks + $parts - 1) / $parts);
	my @out;
	my ($n, @f, @l) = (0);
	my $flush = sub {
		return unless @l;
		push @out, ".TS\n";
		push @out, $opt if defined $opt;
		push @out, map { "$_\n" } @f[0 .. $#f - 1];
		push @out, "$f[-1].\n", @l, $t[-1];
		($n, @f, @l) = (0);
	};
	for my $row (@rows) {
		$flush->() if $n && ($n >= $aim || $n + $row->[0] > $TBLMAX);
		$n += $row->[0];
		push @f, $row->[2];
		push @l, @{$row->[1]};
	}
	$flush->();
	return @out;
}

my @in = <STDIN>;
# Sphinx and rst2man define INDENT and UNINDENT, of whose names HP reads two
# letters. They are .RS and .RE with bookkeeping for GNU's nroff.
if (grep { /^\.de1? UNINDENT\s*$/ } @in) {
	my ($skip, @out) = (0);
	for (@in) {
		if ($skip) {
			$skip = 0 if /^\.\.\s*$/;
		} elsif (/^\.de1? (?:rstReportMargin|INDENT|UNINDENT)\s*$/) {
			$skip = 1;
		} elsif (/^\.INDENT ([0-9.]+)\s*$/) {
			push @out, '.RS ' . int($1 + 0.5) . "\n";
		} elsif (/^\.UNINDENT\s*$/) {
			push @out, ".RE\n";
		} elsif (!/^\.nr rst2man-indent/) {
			push @out, $_;
		}
	}
	@in = @out;
}
my @page;
my $nofill = 0;
for (my $i = 0; $i < @in; $i++) {
	if ($in[$i] =~ /^\.de URL\s*$/) {
		my $j = $i + 1;
		$j++ while $j < @in && $in[$j] !~ /^\.\.\s*$/;
		if ($j < @in) {
			$i = $j;
			next;
		}
	}
	if ($in[$i] =~ /^\.if \\n\[\.g\] \\\{\\$/) {
		my $j = $i + 1;
		$j++ while $j < @in && $in[$j] !~ /^\.\\\}\s*$/;
		if ($j < @in) {
			$i = $j;
			next;
		}
	}
	# GNU's definition of a character. HP reads two letters: ".sc", ".fc", ".ch".
	next if $in[$i] =~ /^\.\s*[fs]?char /;
	if ($in[$i] =~ /^\.(?:URL|MTO) "([^"]*)" "([^"]*)" "([^"]*)"\s*$/) {
		push @page, "\\fI$2\\fP <$1>$3\n";
		next;
	}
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
	if ($in[$i] =~ /^\.TS\b/) {
		my $j = $i + 1;
		$j++ while $j < @in && $in[$j] !~ /^\.TE\b/;
		if ($j < @in) {
			my ($front, $t) = fix_format(@in[$i .. $j]);
			push @page, @$front, split_table(fold_blocks(@$t));
			$i = $j;
			next;
		}
	}
	$nofill = 1 if $in[$i] =~ /^\.\s*(?:nf|EX)\b/;
	$nofill = 0 if $in[$i] =~ /^\.\s*(?:fi|EE)\b/;
	if (!$nofill && length($in[$i]) > $EQNMAX && $in[$i] !~ /^[.']/) {
		chomp $in[$i];
		push @page, map { "$_\n" } cut_line($in[$i], $EQNMAX);
		next;
	}
	push @page, cut_tag($in[$i]);
}

my $lineno = 0;
for my $line (@page) {
	$lineno++;
	if ($line =~ /^[.']\s*\\"/) {
		print $line;
		next;
	}
	my $macro = ($line =~ /^[.']/);
	if ($line =~ /^\.\s*(?:IP|TP|SH|SS|B|I|R|SM|SB|BI|BR|IB|IR|RB|RI)\b.*"[^"]{$ARGHARD,}"/) {
		$left++;
		print STDERR "man-hpux.pl: line $lineno: a macro argument of more than $ARGHARD bytes; HP's nroff ends the page there\n" if $strict;
	}
	if ($line =~ /^[.']\s*(de|am)\s+([^\s\\]{3,})/) {
		$left++;
		print STDERR "man-hpux.pl: line $lineno: .$1 $2: nroff would read the name as " .
		    substr($2, 0, 2) . " and end the definition at ." . substr($2, 2) . "\n" if $strict;
	}
	$line =~ s/^((?:\\f(?:\(..|.))+)([.'])/$1\\&$2/ unless $macro;
	my $inq = 0;
	my $out = '';
	# One token at a time: an escape, or a single character.
	while ($line =~ /\G(\\\((..)|\\\[[^\]\n]*\]|\\.|.|\n)/gs) {
		my ($tok, $name) = ($1, $2);
		next if $tok eq '\\:';
		if ($tok =~ /^\\[mMF]$/) {
			$line =~ /\G(?:\[[^\]\n]*\]|\(..|[^\s\\])/gc;
			next;
		}
		if ($tok eq '\\~') {
			$out .= '\\ ';
			next;
		}
		if ($tok eq '\\f' && $line =~ /\G\(C([RWBI])/gc) {
			$out .= '\\f' . ($1 eq 'W' ? 'R' : $1);
			next;
		}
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

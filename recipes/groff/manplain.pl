#!/opt/perl/bin/perl
# recipes/groff/manplain.pl: groff's own manual pages, for the man of HP-UX.
#
#   perl manplain.pl -o <page source>             the preprocessor options of groff for it
#   perl manplain.pl -w <formatted> <name> <sec>  a man(7) page of it, on standard output
#   perl manplain.pl -l <formatted>               its section headings, one a line
#   perl manplain.pl -c <formatted> <text>        is every line of it in <text>?
#
# Why. The pages of groff 1.25.0 are written for groff's own macros. .MR
# (882 times), .TQ, .SY/.YS, .EX/.EE, .UR/.UE and .MT/.ME are not in the
# macros of HP-UX 11.11, whose nroff drops a request it does not know with
# the whole line and without a message: every "see groff(7)" would be gone.
# groff_char(7), groff_diff(7) and roff(7) define more macros of their own,
# with names of more than two letters, and tools/man-hpux.pl can not write
# those another way. So each page is formatted by the groff that was just
# built, for the ascii device, and the lines that come out are written here
# as a page again, one that needs of HP's macros only .TH and .SH: unfilled
# text, with \fB and \fI for what was bold and underlined. HP's man then
# shows what groff makes of the page, on its own sheets.
#
# <formatted> is what "groff -man -Tascii -P-c -rLL=78n" writes: bold is
# "c BS c", underlined "_ BS c" (grotty.cpp, OLD_STYLE), the first line that
# is not blank is the header and the last one the footer (an.tmac, one long
# page: cR=1). A section heading is the only thing that begins in the first
# column and is bold from end to end.
#
# A group of different signs on one place, such as "+ BS o" for a bullet on
# the ascii device, is written as its last sign, which is what "col -b"
# leaves of it.
#
# -c compares with all runs of white space made one: each line of
# <formatted>, without its header and footer, has to be in <text> as often
# as it is in <formatted>. The lines HP's macros add (header and footer of
# each sheet) do not matter. The first ten that are missing are printed.
#
# Exit status: 0; 1 for a line that is missing, a page without a heading, a
# header or a footer that does not look like one, or a byte that is not
# ASCII; 2 for the wrong arguments.
use strict;
use warnings;

sub usage { print STDERR "usage: manplain.pl -o page | -w formatted name section | -l formatted | -c formatted text\n"; exit 2 }
sub bad   { print STDERR "manplain.pl: @_\n"; exit 1 }

my $mode = shift @ARGV;
defined $mode && @ARGV or usage();

if ($mode eq '-o') {
    # man(1): the letters after '\" in the first line name the
    # preprocessors. t tbl, e eqn, p pic, r refer, G grap.
    open(my $h, '<', $ARGV[0]) or bad("$ARGV[0]: $!");
    my $first = <$h>;
    close $h;
    my %known = (t => '-t', e => '-e', p => '-p');
    my @o;
    if (defined $first && $first =~ /^'\\" ([a-zA-Z]+)\s*$/) {
        for my $c (split //, $1) {
            $known{$c} or bad("$ARGV[0] asks for a preprocessor '$c'");
            push @o, $known{$c};
        }
    }
    print "@o\n";
    exit 0;
}

# read_page(<file>): a list of lines; each is a list of [sign, style], style
# '' or 'B' or 'I'. Without trailing blanks.
sub read_page {
    my ($file) = @_;
    open(my $h, '<', $file) or bad("$file: $!");
    binmode $h;
    my @lines;
    while (my $l = <$h>) {
        $l =~ s/\r?\n\z//;
        $l =~ /[^\x08\x20-\x7e]/ and bad("$file line $.: a byte that is not ASCII, or a tab");
        my @cells;
        while ($l =~ /\G(.(?:\x08.)*)/gc) {
            my @s = split /\x08/, $1;
            my @real = grep { $_ ne '_' } @s;
            my $style = '';
            if (@s > 1) {
                if (!@real) { $style = 'B' }                          # _ BS _
                elsif (@real < @s) { $style = 'I' }                   # _ BS c
                elsif ($real[0] eq $real[-1]) { $style = 'B' }        # c BS c
            }
            push @cells, [ @real ? $real[-1] : '_', $style ];
        }
        (pos($l) || 0) == length($l) or bad("$file line $.: a backspace that follows nothing");
        pop @cells while @cells && $cells[-1][0] eq ' ';
        push @lines, \@cells;
    }
    close $h;
    return @lines;
}
sub text { return join '', map { $_->[0] } @{ $_[0] } }
sub squeeze { my $s = shift; $s =~ s/\s+/ /g; $s =~ s/^ | $//g; return $s }
sub heading {
    my ($c) = @_;
    return 0 if !@$c || $c->[0][0] eq ' ';
    return !grep { $_->[0] ne ' ' && $_->[1] ne 'B' } @$c;
}

my @page = read_page($ARGV[0]);
shift @page while @page && !@{ $page[0] };
pop @page while @page && !@{ $page[-1] };
@page > 2 or bad("$ARGV[0] has fewer than three lines");
my $top = text(shift @page);
my $end = text(pop @page);
$top =~ /^\S+\([1-9][a-z]*\)\s{2,}.*\s{2,}\S+\([1-9][a-z]*\)$/
    or bad("$ARGV[0]: this is not a header: $top");
$end =~ /^(?:(.*?)\s{2,})?(\S.*?)\s{2,}\S+\([1-9][a-z]*\)$/
    or bad("$ARGV[0]: this is not a footer: $end");
my ($source, $date) = (defined $1 ? $1 : '', $2);
my @heads = map { text($_) } grep { heading($_) } @page;
@heads or bad("$ARGV[0] has no section heading");

if ($mode eq '-l') {
    print "$_\n" for @heads;
} elsif ($mode eq '-w') {
    @ARGV == 3 or usage();
    my ($name, $sec) = @ARGV[1, 2];
    s/"/'/g for $source, $date;
    print qq(.\\" Formatted by the groff of this depot for the ascii device and written\n),
          qq(.\\" as a page of unfilled text, because HP's man macros do not know the\n),
          qq(.\\" macros of the original (recipes/groff/manplain.pl).\n),
          qq(.TH $name $sec "$date" "$source"\n.nh\n.nf\n.in 0\n);
    my ($blank, $sect) = (0, '');
    for my $c (@page) {
        if (!@$c) { $blank++; next }
        if (heading($c)) {
            ($blank, $sect) = (0, text($c));
            (my $h = $sect) =~ s/\\/\\e/g;
            $h =~ s/"/''/g;
            # .SH switches filling on again and sets its own indent.
            print qq(.SH "$h"\n.nf\n.in 0\n);
            next;
        }
        print "\n" x $blank;
        $blank = 0;
        # A single blank between two words of one style takes the style, so
        # that a bold phrase is one font change and not one a word.
        for my $i (1 .. $#$c - 1) {
            next if $c->[$i][0] ne ' ' || $c->[$i - 1][1] eq '';
            $c->[$i][1] = $c->[$i - 1][1] if $c->[$i + 1][1] eq $c->[$i - 1][1];
        }
        my ($out, $font) = ('', '');
        for my $x (@$c) {
            my ($s, $f) = @$x;
            if ($f ne $font) {
                $out .= '\\f' . ($f eq '' ? 'R' : $f);
                $font = $f;
            }
            $out .= $s eq '\\' ? '\\e' : $s;
        }
        $out .= '\\fR' if $font ne '';
        # catman -w looks for "name \- what it does" in this section.
        $out =~ s/ -+ / \\- / if $sect eq 'NAME';
        # "\&" also in front of a font change that a dot or a quote follows:
        # HP's nroff reads those two as the start of a request.
        $out =~ s/^((?:\\f[RBI])*)(?=[.'])/$1\\&/;
        print "$out\n";
    }
} elsif ($mode eq '-c') {
    @ARGV == 2 or usage();
    open(my $h, '<', $ARGV[1]) or bad("$ARGV[1]: $!");
    my %have;
    while (my $l = <$h>) { $have{ squeeze($l) }++ }
    close $h;
    my @miss;
    my $sect = '';
    for my $c (@page) {
        $sect = text($c) if heading($c);
        next if !@$c;
        my $t = squeeze(text($c));
        # -w writes the dash of the NAME line as one sign
        $t =~ s/ -+ / - / if $sect eq 'NAME';
        push @miss, $t if --$have{$t} < 0;
    }
    if (@miss) {
        print STDERR "manplain.pl: ", scalar(@miss), " lines of $ARGV[0] are not in $ARGV[1]; the first:\n";
        print STDERR "  [$_]\n" for grep { defined } @miss[0 .. 9];
        exit 1;
    }
} else {
    usage();
}
exit 0;

#!/usr/bin/perl
# man-body.pl: the text of a manual page as HP's "nroff -man | col -bx"
# formatted it, without the page headers and footers.
#
#   tbl page.1 | neqn | nroff -man | col -bx > man.txt
#   perl man-body.pl < man.txt > man.body
#
# HP's man macros cut a page into sheets of 66 lines. Each sheet begins with
# the header lines of the .TH request and ends with
#
#                                    - 2 -      Formatted:  December 25, 2026
#
# so a sentence that runs over the end of a sheet has eight to fifteen lines
# of blanks, footer and header in its middle. A check that looks for a
# phrase in the formatted text then fails for a phrase that is there: the
# first run of recipes/libxslt did (2026-12-25), for a phrase of three
# words whose third word was the first word of the next sheet.
#
# What is taken out: on every sheet, the footer line and everything after
# it, the blank lines in front of it, and the leading lines that are the
# same on every sheet (the header; a page of one sheet keeps its header).
# The sheets are then joined with nothing between them. Whether a paragraph
# ended at the foot of a sheet cannot be seen, so the output is for looking
# for words, not for comparing layout.
#
# Exit status 2, and no output, when the input is not what the macros make:
# a sheet without its footer line, or a footer with the wrong number.
#   -p LINES   lines of a sheet (default 66)
use strict;
use warnings;

my $len = 66;
if (@ARGV && $ARGV[0] eq '-p') {
    shift @ARGV;
    $len = shift @ARGV;
    defined $len && $len =~ /^[0-9]+$/ && $len > 10
        or die "man-body.pl: -p wants a number of lines\n";
}
@ARGV and die "usage: man-body.pl [-p LINES] < formatted-page\n";

sub fail { print STDERR "man-body.pl: $_[0]\n"; exit 2 }

my @lines = <STDIN>;
chomp @lines;
@lines or fail("no input");

my @sheets;
while (@lines) {
    my @sheet = splice(@lines, 0, $len);
    push @sheets, \@sheet;
}
# col may drop the blank lines at the very end: only the last sheet may be
# short, and it still has its footer.
my $n = 0;
for my $sheet (@sheets) {
    $n++;
    my $foot;
    for my $i (0 .. $#$sheet) {
        if ($sheet->[$i] =~ /^\s+- ([0-9]+) -\s+Formatted:\s/) {
            $1 == $n or fail("sheet $n has the footer of sheet $1");
            $foot = $i;
            last;
        }
    }
    defined $foot or fail("sheet $n of " . scalar(@sheets) . " has no footer line (- $n -   Formatted: ...)");
    splice(@$sheet, $foot);
    pop @$sheet while @$sheet && $sheet->[-1] =~ /^\s*$/;
}
# The header: the leading lines every sheet shares with the first.
my $head = 0;
if (@sheets > 1) {
    LINE: for my $i (0 .. 14) {
        for my $sheet (@sheets) {
            last LINE if $i > $#$sheet || $i > $#{ $sheets[0] };
            last LINE if $sheet->[$i] ne $sheets[0][$i];
        }
        $head = $i + 1;
    }
    $head > 0 or fail("the sheets do not begin with the same header lines");
}
for my $sheet (@sheets) {
    splice(@$sheet, 0, $head);
    print "$_\n" for @$sheet;
}
exit 0;

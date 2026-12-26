#!/opt/perl/bin/perl
# recipes/nmap/manfix.pl: the first of two filters for nmap.1, ncat.1 and
# nping.1. tools/man-hpux.pl -s is the second.
#
#   perl manfix.pl <lines> <colours> <notes> < page > page.new
#
# The three pages are made by the DocBook stylesheets for groff. Three things
# in them mean something else to HP's nroff, which reads the first two
# characters of a request or macro name and knows no escape for colours:
#
#   .it 1 an-trap, .nr an-no-space-flag 1, .nr an-break-flag 1
#                          the inside of groff's man macros; on HP-UX the
#                          first would call a macro "an" that is not there
#   \m[blue]  \m[]         groff's colours; HP's nroff prints "blue]"
#   \&\s-2\u[3]\d\s+2      the number of a footnote, half a line up and
#                          small; it becomes " [3]" on the line itself
#
# The three numbers say how many of each the page has to have. A page of
# another release that has other numbers is not taken: exit 1, and the
# numbers found are printed.
use strict;
use warnings;

if (@ARGV != 3 || grep { !/^[0-9]+$/ } @ARGV) {
    print STDERR "usage: manfix.pl <lines> <colours> <notes> < page\n";
    exit 2;
}
my $want = join ' ', @ARGV;
my ($lines, $colours, $notes) = (0, 0, 0);
while (my $l = <STDIN>) {
    if ($l =~ /^\.it 1 an-trap$/ || $l =~ /^\.nr an-no-space-flag 1$/ ||
        $l =~ /^\.nr an-break-flag 1$/) {
        $lines++;
        next;
    }
    $colours += $l =~ s/\\m\[[^\]]*\]//g;
    $notes += $l =~ s/\\&\\s-2\\u\[([0-9]+)\]\\d\\s\+2/\\ [$1]/g;
    print $l;
}
if ("$lines $colours $notes" ne $want) {
    print STDERR "manfix.pl: the page has [$lines $colours $notes] (request lines, colours, footnote numbers), wanted [$want]\n";
    exit 1;
}
exit 0;

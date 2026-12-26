#!/opt/perl/bin/perl
# recipes/libtool/manfix.pl: take out of a manual page of Libtool 2.6.2
# what only groff reads, before tools/man-hpux.pl sees it. The pattern is
# recipes/autoconf/manfix.pl.
#
#   perl manfix.pl doc/libtool.1 | perl man-hpux.pl -s > libtool.1
#
# The pages are written by help2man 1.49.3 and are in the release. They
# use one thing HP's nroff does not have:
#
#   \, and \/    groff's italic corrections, around every italic word:
#                [\,OPTION\/]. A troff that does not know an escape prints
#                its second character, so the page would read [,OPTION/].
#                They are taken out.
#
# Everything else has to be on the list below: the man(7) macros TH SH SS
# B TP PP IP, the request br, comment lines, and the escapes \- \& \(co
# \fB \fI \fR \fP. A line or an escape that is not on it ends this script
# with status 1 and the line number, so that a page of a later release
# that brings something new stops the build before it is packaged, and
# does not come out with a hole in it. (These pages have no .MT and no
# .UR: the addresses are plain text.)
use strict;
use warnings;

@ARGV == 1 or die "usage: manfix.pl <page>\n";
my $file = $ARGV[0];
open my $in, '<', $file or die "manfix.pl: $file: $!\n";
my @lines = <$in>;
close $in;
@lines or die "manfix.pl: $file is empty\n";

my %macro = map { $_ => 1 } qw(TH SH SS B TP PP IP br);
my $bad = 0;
my $taken = 0;
my @out;
for (my $i = 0; $i < @lines; $i++) {
    my $l = $lines[$i];
    my $n = $i + 1;
    if ($l !~ /\n\z/) {
        print STDERR "manfix.pl: $file:$n: last line without a newline\n";
        $bad = 1;
        $l .= "\n";
    }
    if ($l =~ /^\.\\"/) {
        push @out, $l;
        next;
    }
    if ($l =~ /^[.']/) {
        if ($l =~ /^\.([A-Za-z]+)(?:[ \t]|\n)/ && $macro{$1}) {
            # a macro of the list: its arguments are checked below
        } else {
            print STDERR "manfix.pl: $file:$n: a request that is not on the list: $l";
            $bad = 1;
            next;
        }
    }
    $taken += ($l =~ s/\\[,\/]//g);
    my $rest = $l;
    $rest =~ s/\\(?:-|&|\(co|f[BIRP])//g;
    if ($rest =~ /\\/) {
        print STDERR "manfix.pl: $file:$n: an escape that is not on the list: $l";
        $bad = 1;
    }
    push @out, $l;
}
# Both pages of 2.6.2 have italic corrections (18 in libtool.1, 6 in
# libtoolize.1). A page without one is not the page this was written for.
if ($taken == 0) {
    print STDERR "manfix.pl: $file: no italic correction found\n";
    $bad = 1;
}
exit 1 if $bad;
print @out or die "manfix.pl: write: $!\n";
close STDOUT or die "manfix.pl: write: $!\n";
exit 0;

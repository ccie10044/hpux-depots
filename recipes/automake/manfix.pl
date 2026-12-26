#!/opt/perl/bin/perl
# recipes/automake/manfix.pl: take out of a manual page of Automake 1.20
# what only groff reads, before tools/man-hpux.pl sees it.
#
#   perl manfix.pl doc/automake-1.20.1 | perl man-hpux.pl -s > automake.1
#
# The release has no manual page. "make" writes doc/automake-1.20.1 and
# doc/aclocal-1.20.1 with the help2man 1.49.3 that is in the archive
# (doc/help2man, a perl script), from what "automake --help" and
# "aclocal --help" print. What that script can write was read in its
# source:
#
#   requests   a comment line, and the man(7) macros TH SH SS TP HP IP PP
#              B, and br
#   escapes    \fB \fI \fR \fP, \f(CW (an example line), \- \& \e \(co,
#              "\ " (a space that is not broken), and \, and \/
#
# \, and \/ are groff's italic corrections, written around every italic
# word: \fI\,DIR\/\fR. A troff that does not know an escape prints its
# second character, so the page would read ",DIR/". They are taken out
# here. \f(CW is left for tools/man-hpux.pl, which writes \fR for it.
#
# Everything else has to be on the two lists above. A line or an escape
# that is not ends this script with status 1 and the line number, so that
# a page that brings something new stops the build before it is packaged
# and does not come out with a hole in it.
use strict;
use warnings;

@ARGV == 1 or die "usage: manfix.pl <page>\n";
my $file = $ARGV[0];
open my $in, '<', $file or die "manfix.pl: $file: $!\n";
my @lines = <$in>;
close $in;
@lines or die "manfix.pl: $file is empty\n";

my %macro = map { $_ => 1 } qw(TH SH SS TP HP IP PP B br);
my $bad = 0;
my %seen;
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
            my $m = $1;
            $seen{$1} = 1 if $m eq 'SH' && $l =~ /^\.SH[ \t]+"?([^"\n]+?)"?[ \t]*\n\z/;
        } else {
            print STDERR "manfix.pl: $file:$n: a request that is not on the list: $l";
            $bad = 1;
            next;
        }
    }
    $l =~ s/\\[,\/]//g;
    my $rest = $l;
    $rest =~ s/\\(?:-|&|e| |\(co|f\(CW|f[BIRP])//g;
    if ($rest =~ /\\/) {
        print STDERR "manfix.pl: $file:$n: an escape that is not on the list: $l";
        $bad = 1;
    }
    push @out, $l;
}
# The sections help2man writes for these two programs, the last of them
# SEE ALSO. A page without one of them was not made from the whole of
# the --help and --version texts.
for my $s ('NAME', 'SYNOPSIS', 'DESCRIPTION', 'AUTHOR', 'REPORTING BUGS',
    'COPYRIGHT', 'SEE ALSO') {
    next if $seen{$s};
    print STDERR "manfix.pl: $file: no section $s\n";
    $bad = 1;
}
exit 1 if $bad;
print @out or die "manfix.pl: write: $!\n";
close STDOUT or die "manfix.pl: write: $!\n";
exit 0;

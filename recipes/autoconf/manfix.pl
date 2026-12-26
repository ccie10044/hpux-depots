#!/opt/perl/bin/perl
# recipes/autoconf/manfix.pl: take out of a manual page of Autoconf 2.73
# what only groff reads, before tools/man-hpux.pl sees it.
#
#   perl manfix.pl man/autoconf.1 | perl man-hpux.pl -s > autoconf.1
#
# The seven pages are written by help2man 1.49.3 and are in the release.
# They use three things HP's nroff does not have:
#
#   \, and \/    groff's italic corrections, around every italic word of
#                the option lists: [\,OPTION\/]. A troff that does not
#                know an escape prints its second character, so the page
#                would read [,OPTION/]. They are taken out.
#   .MT and .ME  a mail address:  ".MT bug-autoconf@gnu.org" / ".ME ,"
#   .UR and .UE  a web address:   ".UR https://..." / ".UE ."
#                HP's man macros define none of the four, and nroff drops
#                a line whose request it does not know: the page would
#                say "Report bugs to" and "or via Savannah:" and name
#                neither. Each pair becomes one text line, the address in
#                angle brackets with what followed it: <address>, or
#                <https://...>. The line begins with \%, which tells
#                nroff not to hyphenate the word: an address that is
#                broken over two lines with a hyphen cannot be copied.
#
# Everything else has to be on the list below: the man(7) macros TH SH SS
# B BR TP PP IP, the request br, comment lines, and the escapes \- \& \(co
# \fB \fI \fR \fP. A line or an escape that is not on it ends this script
# with status 1 and the line number, so that a page of a later release
# that brings something new stops the build before it is packaged, and
# does not come out with a hole in it.
use strict;
use warnings;

@ARGV == 1 or die "usage: manfix.pl <page>\n";
my $file = $ARGV[0];
open my $in, '<', $file or die "manfix.pl: $file: $!\n";
my @lines = <$in>;
close $in;
@lines or die "manfix.pl: $file is empty\n";

my %macro = map { $_ => 1 } qw(TH SH SS B BR TP PP IP br);
my $bad = 0;
my $pairs = 0;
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
    if ($l =~ /^\.(MT|UR)[ \t]+(\S+)[ \t]*\n\z/) {
        my ($open, $addr) = ($1, $2);
        my $close = $open eq 'MT' ? 'ME' : 'UE';
        my $next = $i + 1 < @lines ? $lines[$i + 1] : '';
        if ($next =~ /^\.\Q$close\E(?:[ \t]+(\S+))?[ \t]*\n\z/) {
            my $after = defined $1 ? $1 : '';
            push @out, "\\%<$addr>$after\n";
            $pairs++;
            $i++;
        } else {
            print STDERR "manfix.pl: $file:$n: .$open without .$close on the next line\n";
            $bad = 1;
        }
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
    $l =~ s/\\[,\/]//g;
    my $rest = $l;
    $rest =~ s/\\(?:-|&|\(co|f[BIRP])//g;
    if ($rest =~ /\\/) {
        print STDERR "manfix.pl: $file:$n: an escape that is not on the list: $l";
        $bad = 1;
    }
    push @out, $l;
}
# Every page of 2.73 has one mail address and two web addresses.
if ($pairs != 3) {
    print STDERR "manfix.pl: $file: $pairs address lines, 3 expected\n";
    $bad = 1;
}
exit 1 if $bad;
print @out or die "manfix.pl: write: $!\n";
close STDOUT or die "manfix.pl: write: $!\n";
exit 0;

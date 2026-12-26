#!/opt/perl/bin/perl
# recipes/stunnel/manfix.pl: stunnel's manual page, as Pandoc wrote it, in
# the requests and escapes HP-UX 11.11's nroff and man macros know.
#
#   perl manfix.pl <bindir> <sysconfdir> < doc/stunnel.8.in > stunnel.8
#
# doc/stunnel.8.in of stunnel 5.83 is the output of Pandoc 3.7 (its first
# line says so), written for groff:
#   \f[B] \f[I] \f[R] \f[CR]  font names in brackets. HP's nroff reads one
#                         character after \f, or two after \f( ; the
#                         bracket form prints as "[B]". They become \fB,
#                         \fI and \fR; the constant-width font \f[CR] has
#                         no counterpart on a terminal and becomes \fR.
#   .EX / .EE             an example, unfilled. Not in HP's macros (an
#                         unknown request is ignored without a word, and
#                         the example would be filled into one paragraph).
#                         They become .nf and .fi.
#   .UR url / .UE         a link, and .MT address / .ME: not in HP's macros
#                         either, so the address would be lost. The address
#                         becomes text in angle brackets. Pandoc joins it to
#                         its neighbours with \c lines, which go away.
#   \(at                  the at sign: no such name in HP's nroff, which
#                         prints nothing for a name it does not know.
#   \(ga                  the same for the grave accent.
#   \(atbindir\(at, \(atsysconfdir\(at
#                         the two directories. doc/Makefile.am has a sed
#                         command for them, but it looks for "\[at]", which
#                         this file does not use, and leaves them as they
#                         are; and the recipe does not run that makefile.
#   the one name with a letter outside ASCII, in UTF-8.
# The quotes and the backslash (\(dq \(cq \(lq \(rq \(rs) are left to
# tools/man-hpux.pl, which the recipe runs on the output of this script.
#
# Anything this script does not know stops it with the line number: a
# request outside the list below, a font or character name in brackets, a
# \c or a byte outside ASCII that is left. A later manual with a new
# construct then fails here, in the first minute of the build, and not as a
# hole in the page.
use strict;
use warnings;

my ($bindir, $sysconfdir) = @ARGV;
die "usage: manfix.pl <bindir> <sysconfdir> < stunnel.8.in > stunnel.8\n"
    unless defined $sysconfdir && $bindir =~ m{^/} && $sysconfdir =~ m{^/};

my %known = map { $_ => 1 } qw(TH SH SS PP IP RS RE nf fi);
my @in = <STDIN>;
chomp @in;
die "manfix.pl: no input\n" unless @in;

my @out;
my $after_link = 0;
for (my $i = 0; $i < @in; $i++) {
    my $l = $in[$i];
    my $no = $i + 1;

    # The text before a link ends in \c, or is \c alone.
    if ($l =~ /\\c$/ && $i + 1 < @in && $in[$i + 1] =~ /^\.(?:UR|MT)\s/) {
        $l =~ s/\s*\\c$//;
        next if $l eq '';
    }

    if ($l =~ /^\.(UR|MT)\s+(\S+)\s*$/) {
        my ($req, $addr) = ($1, $2);
        my $close = $req eq 'UR' ? 'UE' : 'ME';
        my $next = $i + 1 < @in ? $in[$i + 1] : '';
        $next =~ /^\.$close(\s+\\c)?\s*$/
            or die "manfix.pl: line $no: .$req is not followed by .$close\n";
        $i++;
        # \% keeps nroff from breaking the address at a hyphen.
        push @out, "\\%<$addr>";
        $after_link = 1;
        next;
    }
    if ($after_link) {
        # "\ text" after a link: the unpaddable space joined the text to the
        # link, which is a line of its own now.
        $l =~ s/^\\ //;
        $after_link = 0;
    }

    if ($l =~ /^\.EX\s*$/) { push @out, '.nf'; next; }
    if ($l =~ /^\.EE\s*$/) { push @out, '.fi'; next; }

    if ($l =~ /^[.']\s*\\"/) { push @out, $l; next; }
    if ($l =~ /^[.']\s*([A-Za-z][A-Za-z0-9]*)/) {
        $known{$1} or die "manfix.pl: line $no: request .$1 is not one this script knows\n";
    } elsif ($l =~ /^[.']/) {
        die "manfix.pl: line $no: a line that starts with a control character: $l\n";
    }

    $l =~ s/\\\(atbindir\\\(at/$bindir/g;
    $l =~ s/\\\(atsysconfdir\\\(at/$sysconfdir/g;
    $l =~ s/\\\(at/\@/g;
    $l =~ s/\\\(ga/`/g;
    $l =~ s/\\f\[(?:CR|CW|C)\]/\\fR/g;
    $l =~ s/\\f\[CB\]/\\fB/g;
    $l =~ s/\\f\[CI\]/\\fI/g;
    $l =~ s/\\f\[([BIRP])\]/\\f$1/g;
    $l =~ s/Micha\xC5\x82/Michal/g;

    $l =~ /\\f\[/ and die "manfix.pl: line $no: a font name in brackets is left: $l\n";
    $l =~ /\\\[/ and die "manfix.pl: line $no: a character name in brackets is left: $l\n";
    $l =~ /\\c/ and die "manfix.pl: line $no: a \\c is left: $l\n";
    $l =~ /[^\x00-\x7F]/ and die "manfix.pl: line $no: a byte outside ASCII is left: $l\n";
    $l =~ /\@(?:bindir|sysconfdir)\@/ and die "manfix.pl: line $no: a placeholder is left: $l\n";
    push @out, $l;
}
print "$_\n" for @out;

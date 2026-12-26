#!/opt/perl/bin/perl
# recipes/uctags/manfix.pl: make one manual page of Universal Ctags 6.2.1
# fit for the nroff of HP-UX 11.11.
#
#   perl manfix.pl <version> <page>.in > <page>
#
# The release has its pages as man/*.in, written by rst2man (docutils); the
# release's own makefile would only fill in three names (man/GNUmakefile.am,
# the rule "%: %.in"). This script does that and takes out what HP's nroff
# cannot read. tools/man-hpux.pl -s runs after it, for the quotes.
#
# 1. The three macros that rst2man writes at the top of every page:
#
#      .de1 rstReportMargin  .de1 INDENT  .de UNINDENT
#
#    HP's nroff reads two characters of a macro name and takes the rest as
#    the name of the macro that ends the definition: ".de UNINDENT" defines
#    UN up to a line ".INDENT", and ".de1" is not a request it knows at
#    all. The bodies use \n[name], which it does not have either. What the
#    two macros do is ".RS <indent>" and ".RE" with some bookkeeping for
#    groff, so the definitions go and each call is written as that request:
#    ".INDENT 3.5" is ".RS 3.5" and ".UNINDENT" is ".RE". HP's .RS takes
#    the indent the same way (an argument is added to the margin in ens).
#    The page nests them five deep at most; this script stops at nine,
#    where the macro package runs out of one-digit register names.
# 2. .EX and .EE, which HP's man macros do not have, are .nf and .fi. In
#    nroff that is all they are in groff too.
# 3. The three names: @CTAGS_NAME_EXECUTABLE@ is ctags (the program in
#    /opt/uctags/bin), @ETAGS_NAME_EXECUTABLE@ is etags, @VERSION@ is the
#    release.
# 4. Five lines of the pages have a character outside ASCII (a typographic
#    apostrophe three times, a dash, a full-width colon in a comment).
#    nroff in the C locale prints the bytes as they are. They are written
#    as ' -- and :.
#
# Anything else that this script has not seen in the 6.2.1 pages stops it
# with the line number: a request that is not on the list below, an escape
# that is not on the list, a byte outside ASCII, a name between two @, a
# macro definition, an .INDENT without its .UNINDENT. A new release gets
# read before it gets converted.
use strict;
use warnings;

my ($version, $file) = @ARGV;
defined $file && $version =~ /^[0-9][0-9.]*$/ or die "usage: manfix.pl <version> <page>.in\n";
open my $in, '<', $file or die "manfix.pl: $file: $!\n";
my @lines = <$in>;
close $in;

sub stop {
    my ($n, $why) = @_;
    die "manfix.pl: $file:$n: $why\n";
}

# The requests of the 6.2.1 pages, after the definitions are gone.
# ".in +2" and ".in -2" are plain requests, in the synopsis of two pages.
my %request = map { $_ => 1 } qw(TH SH SS TP IP B sp nf fi ce in TS TE RS RE);
# The escapes: \- \& \e, the fonts, and four special characters. \(dq and
# \(aq are man-hpux.pl's to write; \(bu and \(ga are known to HP's nroff.
my $escape = qr/\\(?:[-&e]|f[BIPR]|\((?:dq|aq|bu|ga))/;

my %gone = ('.de1 rstReportMargin' => 0, '.de1 INDENT' => 0, '.de UNINDENT' => 0,
    '.nr rst2man-indent-level 0' => 0);
my ($depth, $example) = (0, 0);
my @out;
for (my $i = 0; $i < @lines; $i++) {
    my $n = $i + 1;
    local $_ = $lines[$i];
    /\n\z/ or stop($n, 'the last line has no newline');
    chomp;

    if (/^\.de1? /) {
        exists $gone{$_} or stop($n, "a macro definition this script does not know: $_");
        $gone{$_}++;
        my $j = $i + 1;
        $j++ while $j < @lines && $lines[$j] !~ /^\.\.$/;
        $j < @lines or stop($n, 'a macro definition without its end');
        $i = $j;
        next;
    }
    if ($_ eq '.nr rst2man-indent-level 0') {
        $gone{$_}++;
        next;
    }

    s/\@CTAGS_NAME_EXECUTABLE\@/ctags/g;
    s/\@ETAGS_NAME_EXECUTABLE\@/etags/g;
    s/\@VERSION\@/$version/g;
    /\@[A-Z][A-Z0-9_]*\@/ and stop($n, "a name between two \@ is left: $_");

    s/\xe2\x80\x99/'/g;       # U+2019, a typographic apostrophe
    s/\xe2\x80\x94/--/g;      # U+2014, a dash
    s/\xef\xbc\x9a/:/g;       # U+FF1A, a full-width colon
    /[^\x00-\x7f]/ and stop($n, 'a byte outside ASCII');
    /[\x00-\x08\x0b-\x1f\x7f]/ and stop($n, 'a control character');

    # Comments pass as they are: .\" and the first line '\" t for tbl.
    if (/^[.']\\"/) {
        push @out, "$_\n";
        next;
    }
    if (/^'/) {
        stop($n, "a line that begins with a quote: $_");
    }
    if (/^\.\s*$/) {
        push @out, ".\n";
        next;
    }
    if (/^\.INDENT ([0-9]+\.[0-9]+)$/) {
        $depth++;
        $depth <= 9 or stop($n, '.INDENT nested more than nine deep');
        $_ = ".RS $1";
    } elsif ($_ eq '.UNINDENT') {
        $depth--;
        $depth >= 0 or stop($n, '.UNINDENT without an .INDENT');
        $_ = '.RE';
    } elsif ($_ eq '.EX') {
        $example and stop($n, '.EX inside .EX');
        $example = 1;
        $_ = '.nf';
    } elsif ($_ eq '.EE') {
        $example or stop($n, '.EE without .EX');
        $example = 0;
        $_ = '.fi';
    } elsif (/^\.\s*([A-Za-z0-9]+)/) {
        exists $request{$1} or stop($n, "a request this script does not know: $_");
    } elsif (/^\./) {
        stop($n, "a line that begins with a dot and is no request: $_");
    }

    # Every backslash that is left starts an escape of the list.
    (my $rest = $_) =~ s/$escape//g;
    $rest =~ /\\/ and stop($n, "an escape this script does not know: $_");

    push @out, "$_\n";
}
for my $d (sort keys %gone) {
    $gone{$d} == 1 or die "manfix.pl: $file: \"$d\" was found $gone{$d} times, not once\n";
}
$depth == 0 or die "manfix.pl: $file: $depth .INDENT without an .UNINDENT at the end\n";
$example == 0 or die "manfix.pl: $file: .EX without .EE at the end\n";
print @out;

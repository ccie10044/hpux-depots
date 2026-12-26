#!/opt/perl/bin/perl
# recipes/groff/pages.pl: the input files of the smoke test, all of them
# written here and none taken from the archive.
#
#   perl pages.pl <directory>
#
# smoke-roff-page.1      a man(7) page: .TH .SH .TP .B .I, a table with 70
#                        text blocks, \: and \~, one input line of 415 bytes
# smoke-mdoc-page.1      an mdoc(7) page
# smoke-equation.eqn     one equation
# smoke-outer-file.tr    names smoke-inner-file.tr with .so
# smoke-inner-file.tr
# smoke-accented-e.tr    a word that ends in e with an acute accent
# smoke-plain-text.tr    text without a macro, for the ps and pdf devices
# smoke-references.tr    one citation, and smoke-database.ref for it
# smoke-picture.pic      one box with a word in it
# smoke-formatted.txt    what groff writes for a page (header, headings, 120
#                        lines of text with overstrikes, footer), for the
#                        test of manplain.pl before there is a groff
#
# The names are longer than 14 characters on purpose: file systems of this
# system can have that limit, and HP's headers say so for all of them.
use strict;
use warnings;

my ($dir) = @ARGV;
defined $dir && -d $dir or die "usage: pages.pl <directory>\n";
sub put {
    my ($name, @text) = @_;
    open(my $h, '>', "$dir/$name") or die "$dir/$name: $!\n";
    print $h @text;
    close($h) or die "$dir/$name: $!\n";
}

# 52 words of 7 letters and digits with 51 blanks are 415 bytes. groff does
# not hyphenate a word with digits at its end (word001 has no break in it).
my $long = join ' ', map { sprintf 'word%03d', $_ } 1 .. 52;
length($long) == 415 or die "the long line has " . length($long) . " bytes\n";
my $rows = join '', map { sprintf "row%02d\tT{\ntext of block %02d\nT}\n", $_, $_ } 1 .. 70;

put('smoke-roff-page.1', <<"PAGE");
'\\" t
.TH SMOKE-ROFF-PAGE 1 2026-01-02 "hpux-depots test"
.SH NAME
smoke-roff-page \\- a page of the smoke test
.SH DESCRIPTION
The word
.B boldface
is bold and the word
.I slanted
is underlined.
.TP
.B \\-x
The tag of this paragraph is an option.
.PP
A path with break points: alpha/\\:beta/\\:gamma. A hard blank: one\\~two.
.SH "LONG LINE"
$long
.SH "BIG TABLE"
.TS
l l.
$rows.TE
.SH "LAST SECTION"
The end.
PAGE

put('smoke-mdoc-page.1', <<'PAGE');
.Dd January 2, 2026
.Dt SMOKE-MDOC-PAGE 1
.Os
.Sh NAME
.Nm smoke-mdoc-page
.Nd a page in the other macro package
.Sh DESCRIPTION
The
.Nm
page has one option,
.Fl v .
PAGE

put('smoke-equation.eqn', <<'EQ');
.EQ
x + y = z
.EN
EQ

put('smoke-inner-file.tr', "text of the inner file\n");
put('smoke-outer-file.tr', "first line of the outer file\n.so $dir/smoke-inner-file.tr\nlast line of the outer file\n");
put('smoke-accented-e.tr', "caf\\['e] closed\n");
put('smoke-plain-text.tr', "Plain text for a printer.\n");
put('smoke-database.ref', "%A Ann Author\n%T A Title of Depots\n%D 2026\n");
put('smoke-references.tr', "Before.\n.[\ndepots\n.]\nAfter.\n");
put('smoke-picture.pic', ".PS\nbox \"inside\"\n.PE\n");

sub bold  { return join '', map { $_ eq ' ' ? ' ' : "$_\x08$_" } split //, $_[0] }
sub under { return join '', map { $_ eq ' ' ? ' ' : "_\x08$_" } split //, $_[0] }
my $id = 'smoke-formatted(1)';
put('smoke-formatted.txt',
    "$id           General Commands Manual          $id\n\n",
    bold('NAME'), "\n       smoke-formatted - a page that is formatted already\n\n",
    bold('A \\ HEADING'), "\n",
    "       ", bold('two words'), " are bold and ", under('one'), " is underlined.\n",
    "       .so in the text, ", bold('.B'), " and 'quoted' and \"quoted\"\n",
    ".begins in the first column with a dot\n",
    "'begins in the first column with a quote\n",
    bold('.SH'), " is bold and begins in the first column\n",
    "       \\fB \\(ha \\[u2019] \\e \\\\ ^ ~ ` ' < > | % \$\$ # _ -- -\n",
    "       +\x08o   a bullet\n\n",
    map({ sprintf "       line %03d%s\n", $_, ' and more of it' x 4 } 1 .. 110),
    "\n", bold('LAST SECTION'), "\n       The end.\n\n",
    "groff 1.25.0                    2 January 2026              $id\n");
exit 0;

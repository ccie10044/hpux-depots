#!/opt/perl/bin/perl
# recipes/texinfo/infocheck.pl: read the Info file that texi2any made from
# the manual of the smoke test (smoke.texi, written by build.sh) and compare
# it with what Texinfo/Convert/Info.pm of 7.3 writes, line by line and byte
# by byte where the converter gives no choice.
#
#   perl infocheck.pl <info file> <program name>
#
# <program name> is the name texi2any was started under (texi2any or
# makeinfo): it is in the first line of the file.
#
# What is compared, and where the converter writes it:
#   _info_header()     "This is <file>, produced by <program> version 7.3
#                      from <input>." as one paragraph (72 columns; with
#                      smoke.info and smoke.texi it is 69 characters, one
#                      line), an empty line, then INFO-DIR-SECTION,
#                      START-INFO-DIR-ENTRY, the entry, END-INFO-DIR-ENTRY
#   format_node()      "\x1f\nFile: <file>,  Node: <name>" and then, each
#                      only when the node has one, ",  Next: ", ",  Prev: ",
#                      ",  Up: " in that order; Top gets "Up: (dir)"
#   output()           "\x1f\nTag Table:\n", one "Node: <name>\x7f<offset>"
#                      line for each node, "\x1f\nEnd Tag Table\n", then
#                      "\n\x1f\nLocal Variables:\ncoding: utf-8\nEnd:\n"
#   format_printindex  "\x00\x08[index\x00\x08]\n* Menu:\n\n" and a line
#   (Plaintext.pm)     "* <entry>: " filled to column 41, the node name and
#                      a full stop, then blanks so that "(line N)" ends in
#                      column 72
#   format_ref()       "*Note Second Chapter::" for @xref{Second Chapter}
#
# The offset of a tag is not written here as a number: this script goes to
# that byte of the file and wants the separator and the node line of that
# very node there, which is what an Info reader does with it.
#
# Output: one line "infocheck: ..." for each thing found, "index-line=N"
# (the line number the index entry points at, which the caller hands to
# the check of info --index-search) and "infocheck: done". The first thing
# that is not as expected is said on standard error and the status is 1.
use strict;
use warnings;

my ($file, $program) = @ARGV;
defined $program or die "usage: infocheck.pl <info file> <program name>\n";

sub bad {
    print STDERR "infocheck: @_\n";
    exit 1;
}

open my $h, '<', $file or bad("$file: $!");
binmode $h;
my $t = do { local $/; <$h> };
close $h;
defined $t && length $t or bad("$file is empty");

my $name = 'smoke.info';
my $e_acute = "\xc3\xa9";

# The first lines.
my $head = "This is $name, produced by $program version 7.3 from smoke.texi.\n"
    . "\n"
    . "INFO-DIR-SECTION Depot tests\n"
    . "START-INFO-DIR-ENTRY\n"
    . "* Smoke: (smoke).               The manual of the texinfo recipe.\n"
    . "END-INFO-DIR-ENTRY\n";
if (substr($t, 0, length $head) ne $head) {
    my $got = substr($t, 0, length $head);
    $got =~ s/([^\x20-\x7e\n])/sprintf('\\x%02x', ord $1)/ge;
    bad("the file does not begin with the six lines of _info_header(); it begins with:\n$got");
}
print "infocheck: header and directory entry\n";

# The node lines, each with every field, in the order of the manual.
my @nodes = (
    [ 'Top',            "File: $name,  Node: Top,  Next: First Chapter,  Up: (dir)" ],
    [ 'First Chapter',  "File: $name,  Node: First Chapter,  Next: Second Chapter,  Prev: Top,  Up: Top" ],
    [ 'Second Chapter', "File: $name,  Node: Second Chapter,  Next: Concept Index,  Prev: First Chapter,  Up: Top" ],
    [ 'Concept Index',  "File: $name,  Node: Concept Index,  Prev: Second Chapter,  Up: Top" ],
);
my @lines = split /\n/, $t, -1;
my @have = grep { /^File: / } @lines;
if (@have != @nodes) {
    bad("the file has " . scalar(@have) . " lines that begin with 'File: ', want " . scalar(@nodes) . ":\n" . join("\n", @have));
}
for my $i (0 .. $#nodes) {
    $have[$i] eq $nodes[$i][1]
        or bad("node line " . ($i + 1) . " is [$have[$i]], want [$nodes[$i][1]]");
}
print "infocheck: node line: $_->[1]\n" for @nodes;

# The tag table: one line for each node, in order, and nothing else
# between its first and its last line.
my $from = index($t, "\x1f\nTag Table:\n");
$from >= 0 or bad("no tag table");
my $to = index($t, "\x1f\nEnd Tag Table\n", $from);
$to > $from or bad("the tag table has no end");
my $table = substr($t, $from + length("\x1f\nTag Table:\n"), $to - $from - length("\x1f\nTag Table:\n"));
my @tags = split /\n/, $table;
@tags == @nodes
    or bad("the tag table has " . scalar(@tags) . " lines, want " . scalar(@nodes));
for my $i (0 .. $#nodes) {
    my $node = $nodes[$i][0];
    $tags[$i] =~ /^Node: \Q$node\E\x7f([0-9]+)$/
        or bad("line " . ($i + 1) . " of the tag table is not 'Node: $node<DEL><offset>'");
    my $off = $1;
    my $want = "\x1f\n" . $nodes[$i][1] . "\n";
    substr($t, $off, length $want) eq $want
        or bad("the tag of '$node' says byte $off, and the separator and node line of that node are not there");
    print "infocheck: tag: Node: $node<DEL>$off, and the node begins at that byte\n";
}
my $tail = "\x1f\nEnd Tag Table\n\n\x1f\nLocal Variables:\ncoding: utf-8\nEnd:\n";
substr($t, $to) eq $tail
    or bad("the file does not end with 'End Tag Table', an empty line and the three lines of Local Variables with coding: utf-8");
print "infocheck: end of the tag table and Local Variables, coding: utf-8\n";

# The text: the cross reference and the character given as \@'e.
my $ref = "*Note Second Chapter::, for caf$e_acute.";
my $nref = grep { $_ eq $ref } @lines;
$nref == 1 or bad("$nref lines are the cross reference line '*Note Second Chapter::, for caf<c3 a9>.', want 1");
print "infocheck: cross reference line, with the bytes c3 a9\n";
for my $pair ([ 'Depot Test Manual', '*' x 17 ], [ '1 First Chapter', '*' x 15 ],
        [ '2 Second Chapter', '*' x 16 ], [ 'Concept Index', '*' x 13 ]) {
    my ($title, $under) = @$pair;
    my $found = 0;
    for my $i (0 .. $#lines - 1) {
        $found++ if $lines[$i] eq $title && $lines[$i + 1] eq $under;
    }
    $found == 1 or bad("the heading '$title' with a line of asterisks under it is there $found times, want 1");
}
print "infocheck: the four headings\n";
my @menu = grep { /^\* (First Chapter|Second Chapter|Concept Index)::/ } @lines;
@menu == 3 or bad("the menu of Top has " . scalar(@menu) . " of its three entries");
print "infocheck: the menu of Top\n";

# The index: the mark an Info reader looks for, and the entry.
index($t, "\x00\x08[index\x00\x08]\n* Menu:\n\n") >= 0
    or bad("no index mark (00 08 [index 00 08]) with '* Menu:' after it");
my @entry = grep { /^\* sample entry:/ } @lines;
@entry == 1 or bad(scalar(@entry) . " lines begin with '* sample entry:', want 1");
$entry[0] =~ /^\* sample entry: {26}First Chapter\. +\(line +([0-9]+)\)$/
    or bad("the index line is [$entry[0]], want '* sample entry:', blanks to column 41, 'First Chapter.', blanks and '(line N)'");
my $n = $1;
length($entry[0]) == 72
    or bad("the index line is " . length($entry[0]) . " characters long, want 72: [$entry[0]]");
print "infocheck: index line: $entry[0]\n";
# The line the entry points at is counted from the node line, which is
# line 1: it has to be the line of the paragraph the \@cindex stands in
# front of, or the heading above it.
my $start = index($t, "\x1f\n" . $nodes[1][1] . "\n");
my @nl = split /\n/, substr($t, $start + 2), -1;
$n >= 1 && $n <= @nl or bad("the index entry points at line $n of a node that has fewer lines");
my $at = $nl[$n - 1];
($at eq $ref || $at eq '1 First Chapter')
    or bad("line $n of the node First Chapter is [$at], neither the paragraph of the index entry nor the heading above it");
print "infocheck: line $n of the node First Chapter: [", ($at eq $ref ? 'the paragraph' : $at), "]\n";
print "index-line=$n\n";
print "infocheck: done\n";
exit 0;

#!/opt/perl/bin/perl
# recipes/libxml2/docbook2man.pl: write a man(7) page from one DocBook 4
# <refentry>.
#
#   perl docbook2man.pl <source text> < page.xml > page.1
#
# libxml2 ships the manuals of xmllint and xmlcatalog as DocBook only
# (doc/xmllint.xml, doc/xmlcatalog.xml). Its makefile makes the pages with
# xsltproc and the DocBook stylesheets, which it names by an http address;
# the build host has neither, and nothing is fetched there. This script
# knows the elements those two files use and no others: an element it does
# not know, an entity nobody declared, a byte outside ASCII or text it
# cannot place ends it with a message and status 1, so that a later release
# with a new construct is noticed and not printed half.
#
# What it writes is plain man(7) for the nroff of HP-UX 11.11 (README, the
# traps around manual pages): the requests .TH .SH .PP .TP .IP .RS .RE .nh
# and .ad, the fonts \fB \fI \fR and never \fP, no special character but
# \(bu, \- and \e, no macro definition, no table, and no line that starts
# with a dot or a quote. tools/man-hpux.pl -s reads the result after this.
#
# <source text> goes into the page footer, "libxml2 2.15.4".
use strict;
use warnings;

my $source = shift @ARGV;
defined $source && $source =~ /^[A-Za-z0-9 ._-]+$/ && !@ARGV
    or die "usage: docbook2man.pl <source text> < page.xml > page.1\n";

binmode STDIN;
binmode STDOUT;
local $/;
my $src = <STDIN>;
defined $src && length $src or die "docbook2man: no input\n";
$src =~ /[^\x09\x0a\x0d\x20-\x7e]/
    and die "docbook2man: a byte outside ASCII in the input\n";
$src =~ s/\r//g;

# The document type declaration, with the entities of its internal subset.
my %entity;
if ($src =~ s/<!DOCTYPE\s+refentry\b[^\[>]*(?:\[(.*?)\]\s*)?>//s) {
    my $subset = defined $1 ? $1 : '';
    while ($subset =~ /<!ENTITY\s+([\w.-]+)\s+"([^"]*)"\s*>/g) {
        $entity{$1} = $2;
    }
} else {
    die "docbook2man: no <!DOCTYPE refentry ...>\n";
}
$src =~ s/<!--.*?-->//gs;
$src =~ s/<\?.*?\?>//gs;
# Entities of the subset hold markup and are put in as text, once: none of
# the two files nests them.
$src =~ s/&([\w.-]+);/exists $entity{$1} ? $entity{$1} : "&$1;"/ge;

# A small tree: an element is { name, attr, kids }, text is a string.
my $root = { name => '#root', attr => {}, kids => [] };
my @open = ($root);
pos($src) = 0;
while (pos($src) < length $src) {
    if ($src =~ /\G<\/([A-Za-z][\w.-]*)\s*>/gc) {
        @open > 1 && $open[-1]{name} eq $1
            or die "docbook2man: </$1> does not close <$open[-1]{name}>\n";
        pop @open;
    } elsif ($src =~ /\G<([A-Za-z][\w.-]*)((?:\s+[\w:.-]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*(\/?)>/gc) {
        my ($name, $attrs, $empty) = ($1, $2, $3);
        my %attr;
        while ($attrs =~ /([\w:.-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g) {
            $attr{$1} = defined $2 ? $2 : $3;
        }
        my $node = { name => $name, attr => \%attr, kids => [] };
        push @{ $open[-1]{kids} }, $node;
        push @open, $node unless $empty;
    } elsif ($src =~ /\G([^<]+)/gc) {
        push @{ $open[-1]{kids} }, text_of($1);
    } else {
        die "docbook2man: cannot read the input at byte " . pos($src) . "\n";
    }
}
@open == 1 or die "docbook2man: <$open[-1]{name}> is not closed\n";

sub text_of {
    my ($t) = @_;
    my %std = (amp => '&', lt => '<', gt => '>', quot => '"', apos => "'");
    $t =~ s/&(?:#(\d+)|#x([0-9A-Fa-f]+)|([\w.-]+));/
        defined $1 ? chr_ascii($1) : defined $2 ? chr_ascii(hex $2)
            : exists $std{$3} ? $std{$3}
            : die "docbook2man: entity &$3; is not declared\n"/ge;
    return $t;
}

sub chr_ascii {
    my ($n) = @_;
    $n >= 32 && $n < 127
        or die "docbook2man: character reference $n is outside ASCII\n";
    return chr $n;
}

sub elements {
    my ($node, @names) = @_;
    my %want = map { $_ => 1 } @names;
    return grep { ref $_ && (!@names || $want{ $_->{name} }) } @{ $node->{kids} };
}

sub first {
    my ($node, $name) = @_;
    my ($e) = elements($node, $name);
    return $e;
}

# The text of an element without markup, blanks squeezed.
sub plain {
    my ($node) = @_;
    my $t = join '', map { ref $_ ? plain($_) : $_ } @{ $node->{kids} };
    $t =~ s/\s+/ /g;
    $t =~ s/^ //;
    $t =~ s/ $//;
    return $t;
}

my ($refentry) = elements($root);
defined $refentry && $refentry->{name} eq 'refentry' && elements($root) == 1
    or die "docbook2man: the document is not one <refentry>\n";
grep { !ref $_ && /\S/ } @{ $root->{kids} }
    and die "docbook2man: text outside <refentry>\n";

# Section titles by id, for <xref linkend="...">.
my %title_of;
for my $s (elements($refentry, 'refsect1')) {
    my $t = first($s, 'title') or die "docbook2man: a <refsect1> without <title>\n";
    $title_of{ $s->{attr}{id} } = uc plain($t) if defined $s->{attr}{id};
}

# Inline elements and the font each is printed in. '' is the font around it.
my %font = (
    option => 'B', command => 'B', envar => 'B',
    replaceable => 'I', filename => 'I', parameter => 'I',
    acronym => '', errorcode => '', email => '', refentrytitle => '',
    manvolnum => '',
);
# In these a hyphen is the ASCII minus of an option and is written \-.
my %literal = (option => 1, command => 1, arg => 1, term => 1);

sub esc {
    my ($t, $lit) = @_;
    $t =~ s/\\/\\e/g;
    $t =~ s/-/\\-/g if $lit;
    return $t;
}

# The inline content of a node as roff text. $cur is the font in force,
# $lit says that hyphens are option hyphens. Block elements are not allowed
# here; the callers take them out first.
sub inline {
    my ($node, $cur, $lit) = @_;
    my $out = '';
    for my $k (@{ $node->{kids} }) {
        if (!ref $k) {
            $out .= esc($k, $lit);
            next;
        }
        my $n = $k->{name};
        if ($n eq 'emphasis') {
            my $f = (defined $k->{attr}{role} && $k->{attr}{role} eq 'bold') ? 'B' : 'I';
            $out .= "\\f$f" . inline($k, $f, $lit) . "\\f$cur";
        } elsif ($n eq 'citerefentry') {
            my $t = first($k, 'refentrytitle');
            my $v = first($k, 'manvolnum');
            $t && $v or die "docbook2man: <citerefentry> without title or volume\n";
            $out .= "\\fB" . esc(plain($t), 0) . "\\f$cur(" . esc(plain($v), 0) . ")";
        } elsif ($n eq 'ulink') {
            my $url = $k->{attr}{url};
            defined $url or die "docbook2man: <ulink> without url\n";
            my $t = inline($k, $cur, $lit);
            $t =~ s/^\s+//;
            $t =~ s/\s+$//;
            $out .= ($t eq '' ? '' : "$t ") . '<' . esc($url, 0) . '>';
        } elsif ($n eq 'xref') {
            my $id = $k->{attr}{linkend};
            defined $id && exists $title_of{$id}
                or die "docbook2man: <xref> to an unknown section\n";
            $out .= "\\fB" . esc($title_of{$id}, 0) . "\\f$cur";
        } elsif ($n eq 'simplelist') {
            ($k->{attr}{type} || '') eq 'inline'
                or die "docbook2man: a <simplelist> that is not type=\"inline\"\n";
            $out .= join ', ', map { trim(inline($_, $cur, $lit)) } elements($k, 'member');
        } elsif (exists $font{$n}) {
            my $f = $font{$n};
            my $l = $lit || $literal{$n} ? 1 : 0;
            $out .= $f eq '' ? inline($k, $cur, $l)
                : "\\f$f" . inline($k, $f, $l) . "\\f$cur";
        } else {
            die "docbook2man: <$n> inside running text is not known\n";
        }
    }
    return $out;
}

sub trim {
    my ($t) = @_;
    $t =~ s/\s+/ /g;
    $t =~ s/^ //;
    $t =~ s/ $//;
    return $t;
}

my @out;

sub request {
    push @out, @_;
}

# One paragraph of running text: blanks squeezed, lines of at most 72
# columns broken at blanks, and no line that nroff would read as a request.
sub text {
    my ($t) = @_;
    $t = trim($t);
    return if $t eq '';
    my $line = '';
    for my $w (split / /, $t) {
        if ($line ne '' && length($line) + 1 + length($w) > 72) {
            push @out, guard($line);
            $line = $w;
        } else {
            $line = $line eq '' ? $w : "$line $w";
        }
    }
    push @out, guard($line);
}

sub guard {
    my ($l) = @_;
    $l =~ s/^((?:\\f[BIR])*)([.'])/$1\\&$2/;
    return $l;
}

my %block = map { $_ => 1 } qw(variablelist itemizedlist para);

# The children of a <para>, a <listitem> or a <refsect1>: running text and
# blocks in turn. $first is the request in front of the first paragraph
# ('' when the text continues a .TP or .IP line), $next the one in front
# of each later paragraph, $depth the nesting of lists.
sub blocks {
    my ($node, $first, $next, $depth) = @_;
    my $lead = $first;
    my $pending = { name => '#run', attr => {}, kids => [] };
    my $flush = sub {
        my $t = trim(inline($pending, 'R', 0));
        $pending = { name => '#run', attr => {}, kids => [] };
        return if $t eq '';
        request($lead) if $lead ne '';
        $lead = $next;
        text($t);
    };
    for my $k (@{ $node->{kids} }) {
        if (ref $k && $k->{name} eq 'title') {
            next;
        } elsif (ref $k && $k->{name} eq 'para') {
            $flush->();
            my $before = @out;
            blocks($k, $lead, $next, $depth);
            $lead = $next if @out > $before;
        } elsif (ref $k && $k->{name} eq 'variablelist') {
            $flush->();
            request('.RS') if $depth;
            for my $e (elements($k)) {
                $e->{name} eq 'varlistentry'
                    or die "docbook2man: <$e->{name}> in a <variablelist>\n";
                my @terms = elements($e, 'term');
                my $item = first($e, 'listitem');
                @terms && $item or die "docbook2man: a <varlistentry> without term or item\n";
                request('.TP');
                text(join ', ', map { trim(inline($_, 'R', 1)) } @terms);
                blocks($item, '', '.IP', $depth + 1);
            }
            request('.RE') if $depth;
            $lead = $next;
        } elsif (ref $k && $k->{name} eq 'itemizedlist') {
            $flush->();
            request('.RS') if $depth;
            for my $e (elements($k)) {
                $e->{name} eq 'listitem'
                    or die "docbook2man: <$e->{name}> in an <itemizedlist>\n";
                request('.IP \\(bu 2');
                blocks($e, '', '.IP', $depth + 1);
            }
            request('.RE') if $depth;
            $lead = $next;
        } else {
            push @{ $pending->{kids} }, $k;
        }
    }
    $flush->();
}

# One <group> or <arg> of the synopsis, the way the DocBook stylesheets
# print it: [ ] around an optional one, { } around a required one, " | "
# between the members of a group, "..." after one that repeats.
sub synopsis {
    my ($node) = @_;
    my $n = $node->{name};
    my $body;
    if ($n eq 'group') {
        grep { !ref $_ && /\S/ } @{ $node->{kids} }
            and die "docbook2man: text directly in a <group>\n";
        $body = join ' | ', map { synopsis($_) } elements($node);
    } elsif ($n eq 'arg') {
        my $t = '';
        for my $k (@{ $node->{kids} }) {
            if (ref $k && ($k->{name} eq 'group' || $k->{name} eq 'arg')) {
                $t .= ' ' . synopsis($k) . ' ';
            } else {
                $t .= inline({ name => '#run', attr => {}, kids => [$k] }, 'R', 1);
            }
        }
        $body = trim($t);
    } else {
        die "docbook2man: <$n> in a <cmdsynopsis>\n";
    }
    my $choice = defined $node->{attr}{choice} ? $node->{attr}{choice} : 'opt';
    my $rep = (defined $node->{attr}{rep} && $node->{attr}{rep} eq 'repeat') ? '...' : '';
    return $choice eq 'plain' ? "$body$rep"
        : $choice eq 'req' ? "{$body}$rep"
        : $choice eq 'opt' ? "[$body]$rep"
        : die "docbook2man: choice=\"$choice\" is not known\n";
}

my $meta = first($refentry, 'refmeta') or die "docbook2man: no <refmeta>\n";
my $name = first($meta, 'refentrytitle') or die "docbook2man: no <refentrytitle>\n";
my $vol = first($meta, 'manvolnum') or die "docbook2man: no <manvolnum>\n";
my $namediv = first($refentry, 'refnamediv') or die "docbook2man: no <refnamediv>\n";
my $refname = first($namediv, 'refname') or die "docbook2man: no <refname>\n";
my $purpose = first($namediv, 'refpurpose') or die "docbook2man: no <refpurpose>\n";
plain($name) =~ /^[A-Za-z0-9_-]+$/ && plain($vol) =~ /^[1-9][a-z]?$/
    or die "docbook2man: a title or a volume that is not a plain word\n";

request('.\\" Made by recipes/libxml2/docbook2man.pl of hpux-depots from the');
request('.\\" DocBook source of the manual. Change that file, not this one.');
request('.TH ' . uc(plain($name)) . ' ' . plain($vol) . ' "' . $source . '"');
request('.nh', '.ad l');
request('.SH NAME');
text(esc(plain($refname), 0) . ' \\- ' . trim(inline($purpose, 'R', 0)));

for my $k (elements($refentry)) {
    my $n = $k->{name};
    if ($n eq 'refentryinfo' || $n eq 'refmeta' || $n eq 'refnamediv') {
        next;
    } elsif ($n eq 'refsynopsisdiv') {
        request('.SH SYNOPSIS');
        my $some = 0;
        for my $c (elements($k)) {
            $c->{name} eq 'cmdsynopsis'
                or die "docbook2man: <$c->{name}> in the synopsis\n";
            my @parts;
            for my $p (elements($c)) {
                if ($p->{name} eq 'command') {
                    push @parts, "\\fB" . trim(inline($p, 'B', 1)) . "\\fR";
                } else {
                    push @parts, synopsis($p);
                }
            }
            request('.PP') if $some++;
            text(join ' ', @parts);
        }
        $some or die "docbook2man: an empty synopsis\n";
    } elsif ($n eq 'refsect1') {
        request('.SH ' . esc(uc plain(first($k, 'title')), 0));
        blocks($k, '.PP', '.PP', 0);
    } else {
        die "docbook2man: <$n> directly in <refentry> is not known\n";
    }
}

# The stylesheets add the authors and the copyright years of <refentryinfo>
# at the end; so does this.
if (my $info = first($refentry, 'refentryinfo')) {
    my @authors;
    for my $a (elements($info, 'author'), map { elements($_, 'author') } elements($info, 'authorgroup')) {
        my $who = join ' ', map { plain($_) } elements($a, 'firstname', 'surname');
        my ($mail) = map { elements($_, 'email') } map { elements($_, 'address') } elements($a, 'affiliation');
        $who .= ' <' . plain($mail) . '>' if $mail;
        push @authors, esc($who, 0) if $who =~ /\S/;
    }
    if (@authors) {
        request(@authors > 1 ? '.SH AUTHORS' : '.SH AUTHOR');
        for my $i (0 .. $#authors) {
            request('.br') if $i;
            text($authors[$i]);
        }
    }
    if (my $c = first($info, 'copyright')) {
        my @years = map { plain($_) } elements($c, 'year');
        my @holders = map { plain($_) } elements($c, 'holder');
        request('.SH COPYRIGHT');
        text(esc(join(' ', 'Copyright (C)', join(', ', @years), @holders), 0));
    }
}

print map { "$_\n" } @out or die "docbook2man: write: $!\n";
close STDOUT or die "docbook2man: write: $!\n";
exit 0;

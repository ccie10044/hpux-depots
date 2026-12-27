#!/opt/perl/bin/perl
# spec.pl <directory> <spec.txt> <cmark> [options]: run the examples of a
# CommonMark specification: between fences of 32 backticks, the text, a line
# with ".", the HTML; an arrow stands for a tab. test/spec_tests.py of the
# package does the same and needs Python.
use strict;
use warnings;
my ($dir, $spec, @cmd) = @ARGV;
open my $f, '<', $spec or die "$spec: $!\n";
my ($in, $n, $bad, @md, @html) = (0, 0, 0);
while (<$f>) {
    if (/^`{32} example/) { $in = 1; @md = @html = (); next }
    if ($in && /^`{32}$/) {
        $in = 0;
        $n++;
        my ($m, $h) = (join('', @md), join('', @html));
        s/\342\206\222/\t/g for $m, $h;
        open my $o, '>', "$dir/spec.md" or die; print $o $m; close $o;
        open my $p, '-|', @cmd, "$dir/spec.md" or die "@cmd: $!\n";
        my $got = do { local $/; <$p> };
        $got = '' if !defined $got;
        my $ok = close $p;
        next if $ok && $got eq $h;
        $bad++;
        print "differs: example $n: [$got], not [$h]\n" if $bad < 6;
        next;
    }
    if ($in == 1 && $_ eq ".\n") { $in = 2; next }
    push @md, $_ if $in == 1;
    push @html, $_ if $in == 2;
}
unlink "$dir/spec.md";
print "spec.pl: $spec: $n examples, $bad differ\n";
exit($n && !$bad ? 0 : 1);

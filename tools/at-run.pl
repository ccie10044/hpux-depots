#!/opt/perl/bin/perl
# Run the plain checks of an Autotest file (tests/*.at) without its testsuite,
# which wants functions in the shell and deletes directories recursively.
#   at-run.pl <file.at> <empty directory>
# Each group, from AT_SETUP to AT_CLEANUP, becomes one script for /usr/bin/sh, so
# that the lines between the macros (chmod, mv, a variable) work as they do in
# the testsuite. Knows AT_DATA(name, [text]), AT_CHECK([command], [status],
# [stdout], [stderr]), AT_SKIP_IF and AT_FAIL_IF([command]) and
# AT_CAPTURE_FILE. The commands run in that directory with the PATH of the
# caller. What a group leaves there stays; the runner removes only the files of
# its own, at-*. A macro it does not know is reported and makes it fail, and a
# group that was skipped is named, so that nothing is left out unseen.
use strict;
use warnings;

my ($at, $dir) = @ARGV;
defined $dir or die "usage: at-run.pl <file.at> <empty directory>\n";
open my $f, '<', $at or die "$at: $!\n";
my $s = do { local $/; <$f> };
close $f;
chdir $dir or die "$dir: $!\n";
$s =~ s/^#.*\n//mg;
$s =~ s/\bdnl\b.*\n//g;

# The arguments of a macro from where pos($s) is, up to its ")".
sub args {
    my @a;
    my $cur = '';
    my $depth = 0;
    my $quoted = 0;
    while ($s =~ /\G(.)/gcs) {
        my $c = $1;
        if ($c eq '[') { $cur .= $c if $depth++; $quoted = 1; next }
        if ($c eq ']') { $cur .= $c if --$depth; next }
        if (!$depth && ($c eq ',' || $c eq ')')) {
            push @a, $cur;
            $cur = '';
            $quoted = 0;
            return @a if $c eq ')';
            next;
        }
        next if !$depth && $c =~ /\s/;
        $cur .= $c;
    }
    die "$at: a macro without its end\n";
}
sub plain {
    my $t = shift;
    $t =~ s/\@<:\@/[/g; $t =~ s/\@:>\@/]/g; $t =~ s/\@S\|\@/\$/g; $t =~ s/\@%:\@/#/g;
    return $t;
}
sub slurp { open my $h, '<', $_[0] or return ''; local $/; my $t = <$h>; close $h; defined $t ? $t : '' }

my ($n, $bad, $other, $skipped) = (0, 0, 0, 0);
my ($title, $sh, @want, @own) = ('', '');
my $files = 0;

sub finish {
    return if $sh !~ /\S/;
    open my $o, '>', 'at-group' or die "at-group: $!\n";
    print $o $sh;
    close $o;
    push @own, 'at-group';
    my $rc = system('/usr/bin/sh ./at-group < /dev/null') >> 8;
    if ($rc == 77) { $skipped++; print "skipped: $title\n" }
    elsif ($rc == 99) { $bad++; print "failed by AT_FAIL_IF: $title\n" }
    for my $w (@want) {
        my ($k, $cmd, $st, $out, $err) = @$w;
        if (!-f "at-rc-$k") {
            next if $rc == 77;
            $bad++;
            print "did not run: $cmd\n";
            next;
        }
        $n++;
        my ($r, $o, $e) = (slurp("at-rc-$k"), slurp("at-out-$k"), slurp("at-err-$k"));
        chomp $r;
        my $why = $st ne 'ignore' && $r != $st ? "status $r, not $st"
            : $out !~ /^(ignore|ignore-nolog|stdout)$/ && $o ne $out ? "output [$o], not [$out]"
            : $err !~ /^(ignore|ignore-nolog|stderr)$/ && $e ne $err ? "errors [$e], not [$err]" : '';
        next if !$why;
        $bad++;
        print "differs: $title: $cmd: $why\n";
    }
    unlink @own;
    ($sh, @want, @own) = ('');
}

pos($s) = 0;
while ($s =~ /\G(.*?)\b(AT_[A-Z_]+)(\(?)/gcs) {
    my ($between, $m, $open) = ($1, $2, $3);
    $sh .= plain($between);
    my @a = $open ? args() : ();
    if ($m eq 'AT_SETUP') { $title = $a[0]; $sh = '' }
    elsif ($m eq 'AT_CLEANUP') { finish() }
    elsif ($m eq 'AT_DATA') {
        my ($name, $text) = map { plain($_) } @a;
        my $k = ++$files;
        open my $o, '>', "at-data-$k" or die "at-data-$k: $!\n";
        print $o $text;
        close $o;
        push @own, "at-data-$k";
        $sh .= "cat ./at-data-$k > '$name'\n";
    } elsif ($m eq 'AT_CHECK') {
        my ($cmd, $st, $out, $err) = map { plain($_) } @a;
        $st = 0 if !defined $st || $st eq '';
        $_ = defined $_ ? $_ : '' for $out, $err;
        $err = 'ignore' if @a < 4;
        my $k = ++$files;
        $sh .= "(\n$cmd\n) > at-out-$k 2> at-err-$k\necho \$? > at-rc-$k\n";
        $sh .= "cat at-out-$k > stdout\n" if $out eq 'stdout';
        $sh .= "cat at-err-$k > stderr\n" if $err eq 'stderr';
        push @own, map { "at-$_-$k" } qw(out err rc);
        push @want, [$k, $cmd, $st, $out, $err];
    } elsif ($m eq 'AT_SKIP_IF') { $sh .= "if (\n" . plain($a[0]) . "\n) > /dev/null 2>&1; then exit 77; fi\n" }
    elsif ($m eq 'AT_FAIL_IF') { $sh .= "if (\n" . plain($a[0]) . "\n) > /dev/null 2>&1; then exit 99; fi\n" }
    elsif ($m !~ /^AT_(KEYWORDS|BANNER|INIT|COPYRIGHT|TESTED|CAPTURE_FILE)$/) {
        $other++;
        print "not known: $m\n";
    }
}
print "at-run.pl: $n checks, $bad failed, $skipped groups skipped, $other macros not known\n";
exit($n && !$bad && !$other ? 0 : 1);

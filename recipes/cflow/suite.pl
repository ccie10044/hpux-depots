#!/opt/perl/bin/perl
# suite.pl <directory of *.at> <empty directory>: the tests of cflow that are
# written as CFLOW_CHECK, CFLOW_CHECK_PROG and CFLOW_TEST, with AT_DATA and
# CFLOW_OPT around them. The testsuite of the package wants functions in the
# shell and deletes directories recursively. cflow comes from PATH.
use strict;
use warnings;
my ($src, $dir) = @ARGV;
defined $dir or die "usage: suite.pl <directory of *.at> <empty directory>\n";
my @files = grep { !m{/(testsuite|package)} } glob "$src/*.at";
my %text;
for (@files) { open my $f, '<', $_ or die "$_: $!\n"; local $/; $text{$_} = <$f>; }
chdir $dir or die "$dir: $!\n";
my ($n, $bad, %made) = (0, 0);

# The arguments of a macro, from after its "(" up to its ")"; one pair of
# brackets goes from around each.
sub args {
    my ($s) = @_;
    my @a = ('');
    my ($q, $p) = (0, 0);
    while ($$s =~ /\G(.)/gcs) {
        my $c = $1;
        if ($c eq '[') { $a[-1] .= $c if $q++; next }
        if ($c eq ']') { $a[-1] .= $c if --$q; next }
        if (!$q) {
            next if $c =~ /\s/ && $a[-1] eq '';
            if ($c eq '(') { $p++ }
            elsif ($c eq ')') { return @a if !$p--; }
            elsif ($c eq ',' && !$p) { push @a, ''; next }
        }
        $a[-1] .= $c;
    }
    die "no end of a macro\n";
}
# A text in two pairs of brackets loses the second when m4 reads it again; an
# argument that is not there is an empty one.
sub plain { my $t = shift; $t = '' if !defined $t; $t =~ s/\A\[(.*)\](\s*)\z/$1$2/s; $t =~ s/@<:@/[/g; $t =~ s/@:>@/]/g; $t =~ s/@%:@/#/g; $t =~ s/@&t@//g; return $t }
sub data { open my $f, '>', $_[0] or die "$_[0]: $!\n"; print $f plain($_[1]); close $f; $made{$_[0]} = 1 }
sub check {
    my ($file, $opt, $prog, $want, $err) = @_;
    my $got = `cflow $opt $prog 2>stderr`;
    my $rc = $? >> 8;
    $made{stderr} = 1;
    my $e = do { local $/; open my $f, '<', 'stderr' or die; <$f> };
    $e = '' if !defined $e;
    $n++;
    $want = plain($want);
    $err = defined $err ? plain($err) : '';
    return if !$rc && $got eq $want && ($err eq 'ignore' || $e eq $err);
    $bad++;
    print "differs: $file: cflow $opt $prog: status $rc\n[$got$e]\nnot\n[$want$err]\n";
}
sub run {
    my ($file, $s, $opt) = @_;
    $s =~ s/^#.*\n//mg;
    $s =~ s/\bdnl\b.*\n//g;
    while ($s =~ /\G.*?\b(AT_DATA|AT_CHECK|CFLOW_OPT|CFLOW_CHECK_PROG|CFLOW_CHECK|CFLOW_TEST)\(/gcs) {
        my $m = $1;
        my @a = args(\$s);
        if ($m eq 'AT_DATA') { data($a[0], $a[1]) }
        elsif ($m eq 'CFLOW_OPT') { run($file, $a[1], $a[0]) }
        elsif ($m eq 'CFLOW_CHECK_PROG') { check($file, $opt, @a[0 .. 2]) }
        elsif ($m eq 'AT_CHECK') { print "left out: $file: $a[0]\n" }
        else {
            splice @a, 0, 2 if $m eq 'CFLOW_TEST';
            data('prog', "$a[0]\n");
            check($file, $opt, 'prog', @a[1, 2]);
        }
    }
}
for (@files) { (my $b = $_) =~ s{.*/}{}; run($b, $text{$_}, '') }
unlink keys %made;
print "suite.pl: $n tests, $bad differ\n";
exit($n && !$bad ? 0 : 1);

#!/opt/perl/bin/perl
# suite.pl <re2c> <source directory> [directories]: the tests of re2c. The first
# line of each .re file is the command, and the file made must be the one that
# is there. run_tests.py of the package does the same and needs Python. Run it
# in a copy: it writes over the files made.
use strict;
use warnings;
use File::Find;

my ($re2c, $src, @dirs) = @ARGV;
defined $src or die "usage: suite.pl <re2c> <source directory> [directories]\n";
chdir "$src/test" or die "$src/test: $!\n";
@dirs = ('.') if !@dirs;
my %lang = (
    re2d => [ 'd', 'd' ], re2go => [ 'go', 'go' ], re2hs => [ 'haskell', 'hs' ], re2java => [ 'java', 'java' ],
    re2js => [ 'js', 'js' ], re2ocaml => [ 'ocaml', 'ml' ], re2py => [ 'python', 'py' ], re2rust => [ 'rust', 'rs' ],
    re2swift => [ 'swift', 'swift' ], re2v => [ 'v', 'v' ], re2zig => [ 'zig', 'zig' ]);
my @tests;
# The debug tests need a re2c built for it.
find({ no_chdir => 1, wanted => sub { push @tests, $_ if /\.re$/ && !m{/debug/} } }, @dirs);
s{^\./}{} for @tests;
# As run_tests.py: every directory of tests is searched for included files.
my @inc;
find({ no_chdir => 1, wanted => sub { push @inc, $_ if -d $_ && $_ ne '.' } }, '.');
s{^\./}{} for @inc;
@inc = map { ('-I', $_) } sort(@inc), '../include', '../include/syntax';
my ($n, $bad) = (0, 0);

sub slurp {
    open my $f, '<', $_[0] or return undef;
    binmode $f;
    local $/;
    my $s = <$f>;
    return defined $s ? $s : '';
}

for my $t (sort @tests) {
    open my $f, '<', $t or die "$t: $!\n";
    my $head = <$f>;
    close $f;
    $head =~ s/\s+$//;
    my $ext = 'c';
    my @opt = ('-W');
    if ($head =~ s{^.*?\b(re2(?:d|go|hs|java|js|ocaml|py|rust|swift|v|zig))\b}{re2c}) {
        push @opt, '--lang', $lang{$1}[0];
        $ext = $lang{$1}[1];
    }
    # The characters an option can have; what follows ends a comment.
    if ($head !~ m{re2c *([ a-zA-Z0-9_./\$-]+)}) { print "no command: $t\n"; $bad++; next }
    my $args = $1;
    (my $stem = $t) =~ s/\.re$//;
    my $out = "$stem.$ext";
    (my $parent = $t) =~ s{/?[^/]*$}{};
    $parent = '.' if $parent eq '';
    $args =~ s/\$INPUT/$t/g;
    $args =~ s/\$OUTPUT/$out/g;
    $args =~ s/\$DEPFILE/$out.d/g;
    $args =~ s{--header[ \t]*}{--header $parent/}g;
    push @opt, split(' ', $args), '--no-version', '--no-generation-date';
    my $header = $args =~ /--header[ \t]*([^ \t]*)/ ? $1 : undef;
    if (defined $header) {
        (my $d = $header) =~ s{/[^/]*$}{};
        my $p = '';
        for (split m{/}, $d) { $p .= "$_/"; mkdir $p if !-d $p }
    }
    my $right = slurp($out);
    unlink $out;
    my $pid = fork;
    defined $pid or die "fork: $!\n";
    if (!$pid) {
        open STDOUT, '>', "$out.stderr" or die;
        open STDERR, '>&', \*STDOUT or die;
        exec $re2c, @inc, @opt or exit 127;
    }
    waitpid $pid, 0;
    my $have = slurp($out);
    $have = '' if !defined $have;
    # The other files it made follow, its messages last.
    my @more = sort((defined $header ? $header : ()), grep { !/\.stderr$/ } glob "$out.*");
    for (@more, "$out.stderr") { my $s = slurp($_); $have .= $s if defined $s }
    unlink "$out.stderr", grep { /^\Q$out.\E/ } @more;
    $n++;
    next if defined $right && $right eq $have;
    $bad++;
    print "differs: $t: re2c @opt\n" if $bad < 20;
}
print "suite.pl: $n tests, $bad differ\n";
exit($n && !$bad ? 0 : 1);

#!/opt/perl/bin/perl
# suite.pl <nasm> <directory>: the tests of NASM in <directory> (travis/test):
# *.json says how to assemble a file and which file, output or messages are
# right. travis/nasm-t.py of the package does the same and needs Python.
# Writes its results next to the tests.
use strict;
use warnings;
use JSON::PP;

my ($nasm, $dir) = @ARGV;
defined $dir or die "usage: suite.pl <nasm> <directory>\n";
$ENV{NASMENV} = '--reproducible';
my ($n, $bad, $skipped) = (0, 0, 0);

sub slurp {
    open my $f, '<', $_[0] or return undef;
    binmode $f;
    local $/;
    my $s = <$f>;
    return defined $s ? $s : '';
}

for my $json (sort glob "$dir/*.json") {
    my $d = JSON::PP->new->decode(slurp($json));
    my @all = ref $d eq 'ARRAY' ? @$d : ($d);
    my %id = map { defined $_->{id} ? ($_->{id} => $_) : () } @all;
    (my $name = $json) =~ s/\.json$//;
    my $seq = 0;
    for my $t (@all) {
        $seq++;
        $t = { %{ $id{ $t->{ref} } }, %$t } if defined $t->{ref} && $id{ $t->{ref} };
        next if !$t->{description};
        if (exists $t->{disable}) { $skipped++; next }
        my @target = @{ $t->{target} || [] };
        # _version.stdout, what "nasm -v" is compared with, is not in the archive.
        if ($name =~ m{/_version$} && !-e "$dir/_version.stdout") {
            print "left out: _version, whose right answer is not in the archive\n";
            $skipped++;
            next;
        }
        my $want = ($t->{error} || '') eq 'expected' ? 1 : 0;
        my @opt;
        push @opt, '-f', $t->{format} if defined $t->{format};
        push @opt, split / /, $t->{option} if defined $t->{option};
        my $out = "$name.$seq.out";
        for (@target) {
            $out = "$dir/$_->{output}" if defined $_->{output};
            push @opt, split / /, $_->{option} if defined $_->{option};
        }
        push @opt, '-o', $out, '-L+', '-l', "$out.lst";
        push @opt, "$dir/$t->{source}" if defined $t->{source};
        my %env = map { /^([^=]*)=(.*)$/ ? ($1, $2) : () } @{ $t->{environ} || [] };
        my $pid = fork;
        defined $pid or die "fork: $!\n";
        if (!$pid) {
            $ENV{$_} = $env{$_} for keys %env;
            open STDOUT, '>', "$name.stdout.got" or die;
            open STDERR, '>', "$name.stderr.got" or die;
            exec $nasm, @opt or exit 127;
        }
        waitpid $pid, 0;
        my $rc = $? & 127 ? 'signal ' . ($? & 127) : $? >> 8;
        my %got = (stdout => slurp("$name.stdout.got"), stderr => slurp("$name.stderr.got"));
        $n++;
        my @wrong;
        push @wrong, "status $rc, not $want" if $rc ne $want;
        for my $g (@target) {
            if (defined $g->{output}) {
                next if $want;
                my $right = slurp("$dir/" . (defined $g->{match} ? $g->{match} : "$g->{output}.t"));
                my $have = slurp("$dir/$g->{output}");
                push @wrong, $g->{output} if !defined $right || !defined $have || $right ne $have;
                next;
            }
            for my $k (qw(stdout stderr)) {
                next if !defined $g->{$k};
                my $have = $got{$k};
                if (my $f = $g->{filter}) {
                    (my $by = $f->{subst}) =~ s/\\1/\x{1}/;
                    $have =~ s/$f->{match}/my $o = $1; my $r = $by; $r =~ s{\x{1}}{$o}; $r/gme;
                }
                push @wrong, $k if $have ne slurp("$dir/$g->{$k}");
                $got{$k} = '';
            }
        }
        push @wrong, grep { $got{$_} ne '' && !($want && !@target) } qw(stdout stderr) if !@wrong;
        next if !@wrong;
        $bad++;
        print "differs: $name.$seq (@wrong): $nasm @opt\n";
        print "  $_\n" for grep { defined } (split /\n/, $got{stderr})[0 .. 2];
    }
}
print "suite.pl: $n tests, $bad differ, $skipped switched off or left out\n";
exit($n && !$bad ? 0 : 1);

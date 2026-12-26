#!/usr/bin/perl
# List the files of a staged tree that name a directory of the build host's
# /build tree (/build/src, /build/pkg, /build/tmp, /build/opt, /build/log,
# /build/depots, /build/tools). A depot is installed on a host that has no
# such directory, so a script, a .la or .pc file, a header or a compiled-in
# path that names one is a fault of the build: /opt/gcc95 is a link to
# /build/opt/gcc95 on the build host, gcc reports its own directories with
# the link followed, and Libtool's configure wrote three of them into the
# libtool script (recipes/libtool/build.sh at GCCLINK).
#
#   perl tools/depot-buildpaths.pl [-v] [-a <path>]... <file or directory>...
#
# A text file is reported for every such name. A binary file (a NUL byte in
# its first 8192 bytes, or an ar archive) is read as strings, and three
# kinds of name are not reported, because every program that gcc 9.5 links
# on the build host carries them and nothing reads them at run time:
#
#   /build/tmp/cc<letters>.s (.S, .o)   the compiler's temporary file, kept
#                                       as the name of a compilation unit
#   /build/src/tree/gcc-<n>/...         the sources of libgcc, from its own
#   /build/src/gcc-<n>-obj/...          messages and compilation units
#   a name that ends in .c .h .s .S .cc .cpp .cxx .C .hh .hpp .y .l .inc
#   or .def                             a source file of the package, kept
#                                       by assert() or as a unit name
#
# A plain search for "/build/" in a program stopped three drafts on
# 2026-12-26 for those names (cscope's probe, queue job 300).
#
# -a <path> allows names that begin with <path> (a test program linked with
# an absolute output name carries that name). -v prints how many names of
# each allowed kind were seen. Symbolic links are not followed.
#
# Exit 0: nothing to report. Exit 1: names were reported, one line each,
# "<file>: <name>". Exit 2: wrong use, a file that cannot be read, or no
# file was read at all.
use strict;
use warnings;
use File::Find;

my @allow;
my $verbose = 0;
my @args;
while (@ARGV) {
    my $a = shift @ARGV;
    if ($a eq '-v') { $verbose = 1; }
    elsif ($a eq '-a') {
        my $p = shift @ARGV;
        if (!defined $p || $p eq '') { print STDERR "depot-buildpaths.pl: -a needs a path\n"; exit 2; }
        push @allow, $p;
    }
    elsif ($a =~ /^-/) { print STDERR "depot-buildpaths.pl: unknown option $a\n"; exit 2; }
    else { push @args, $a; }
}
if (!@args) {
    print STDERR "usage: perl depot-buildpaths.pl [-v] [-a <path>]... <file or directory>...\n";
    exit 2;
}

my $TOP = qr{/build/(?:src|pkg|tmp|opt|log|depots|tools)/};
my ($files, $bad, $unreadable) = (0, 0, 0);
my %kind = (temp => 0, libgcc => 0, source => 0, allowed => 0);

sub look {
    my ($f) = @_;
    return if -l $f || !-f $f;
    my $h;
    if (!open($h, '<', $f)) { print STDERR "depot-buildpaths.pl: $f: $!\n"; $unreadable = 1; return; }
    binmode $h;
    my $d = do { local $/; <$h> };
    close $h;
    $files++;
    return if !defined $d || index($d, '/build/') < 0;
    my $binary = (substr($d, 0, 8192) =~ /\0/ || substr($d, 0, 8) eq "!<arch>\n") ? 1 : 0;
    my %seen;
    while ($d =~ m{($TOP[\x21-\x7e]*)}g) {
        my $t = $1;
        # A name ends where a quotation mark, a colon or a bracket begins.
        $t =~ s/["'`:;,()<>|=].*//s;
        next if $seen{$t}++;
        if (grep { index($t, $_) == 0 } @allow) { $kind{allowed}++; next; }
        if ($binary) {
            if ($t =~ m{^/build/tmp/cc[A-Za-z0-9]+\.[sSo]$}) { $kind{temp}++; next; }
            if ($t =~ m{^/build/src/tree/gcc-[0-9.]+/} || $t =~ m{^/build/src/gcc-[0-9.]+-obj/}) { $kind{libgcc}++; next; }
            if ($t =~ m{\.(?:c|h|s|S|cc|cpp|cxx|C|hh|hpp|y|l|inc|def)$}) { $kind{source}++; next; }
        }
        print "$f: ", substr($t, 0, 200), "\n";
        $bad = 1;
    }
}

for my $a (@args) {
    if (-d $a && !-l $a) {
        find({ no_chdir => 1, wanted => sub { look($_) } }, $a);
    }
    elsif (-f $a) { look($a); }
    else { print STDERR "depot-buildpaths.pl: $a is neither a file nor a directory\n"; exit 2; }
}
if ($verbose) {
    print "depot-buildpaths.pl: $files files read; allowed names in programs: ",
        "$kind{temp} compiler temporary, $kind{libgcc} of libgcc, $kind{source} source files, ",
        "$kind{allowed} under -a\n";
}
exit 2 if $unreadable || $files == 0;
exit $bad;

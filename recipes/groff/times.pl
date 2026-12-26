#!/opt/perl/bin/perl
# recipes/groff/times.pl: would "make" make a shipped file of groff 1.25.0
# again? One line for each file, before configure runs.
#
#   perl times.pl <source directory>
#
# The archive has files that its Makefile can write again, each with a
# program this host does not have or this build must not start:
#
#   configure, aclocal.m4,       autoconf, automake, aclocal, autoheader
#   Makefile.in, config.hin      through "missing" (depots of this repository)
#   eqn.cpp, pic.cpp, label.cpp  yacc or bison, from the .ypp file (configure
#   and their .hpp               is told YACC=false: a parser that is made
#                                again stops the build)
#   doc/groff.texi               sed, from groff.texi.in (harmless in itself,
#                                but the five below depend on it)
#   doc/groff.info .txt .html    makeinfo; texi2dvi and tex
#   doc/groff.dvi .pdf
#
# make writes a file again when one of the files it depends on is newer.
# GNU make counts an equal time as up to date, and so does this script.
#
# Output: "remake <file>=no" or "remake <file>=yes", after a line
# "info: ..." for each pair that decides a "yes" or is equal. Then
# "clock-behind-archive=no|yes" (a clock behind the newest file of the
# archive makes every file "from the future" for make) and "times=done".
# The exit status is 0 when the script ran to its end; the caller reads
# the lines.
use strict;
use warnings;
use File::Find;

my ($src) = @ARGV;
defined $src && -d $src or die "usage: times.pl <source directory>\n";

my (@am, @m4);
find({ no_chdir => 1, wanted => sub {
    my $n = substr($_, length($src) + 1 > length($_) ? length($_) : length($src) + 1);
    push @am, $n if $n =~ /\.am$/;
    push @m4, $n if $n =~ /\.m4$/ && $n =~ m{^(?:m4|gnulib_m4)/};
} }, $src);
@am or die "times.pl: no .am file below $src\n";
@m4 or die "times.pl: no .m4 file below $src\n";

my @rules = (
    [ 'aclocal.m4', 'configure.ac', sort @m4 ],
    [ 'configure', 'configure.ac', 'aclocal.m4' ],
    [ 'src/include/config.hin', 'configure.ac', 'aclocal.m4' ],
    [ 'Makefile.in', 'configure.ac', 'aclocal.m4', sort @am ],
    map({ ([ "$_.cpp", "$_.ypp" ], [ "$_.hpp", "$_.ypp" ]) }
        qw(src/preproc/eqn/eqn src/preproc/pic/pic src/preproc/refer/label)),
    [ 'doc/groff.texi', 'doc/groff.texi.in' ],
    map({ [ "doc/groff.$_", 'doc/groff.texi' ] } qw(info txt html dvi pdf)),
);

my $newest = 0;
for my $r (@rules) {
    my ($target, @deps) = @$r;
    my @t = stat "$src/$target";
    if (!@t) {
        print "info: no $target in the archive\n";
        print "remake $target=yes\n";
        next;
    }
    my $again = 'no';
    for my $d (@deps) {
        my @s = stat "$src/$d";
        if (!@s) {
            print "info: $target depends on $d, which is not in the archive\n";
            $again = 'yes';
            next;
        }
        $newest = $s[9] if $s[9] > $newest;
        if ($s[9] > $t[9]) {
            print "info: $d (", scalar(gmtime $s[9]), ") is newer than $target (", scalar(gmtime $t[9]), ")\n";
            $again = 'yes';
        } elsif ($s[9] == $t[9]) {
            print "info: $d and $target have the same time, ", scalar(gmtime $t[9]), ": equal, and up to date for make\n";
        }
    }
    $newest = $t[9] if $t[9] > $newest;
    print "remake $target=$again\n";
}
my $now = time;
if ($now < $newest) {
    print "info: the clock says ", scalar(gmtime $now), " and the newest file read is of ", scalar(gmtime $newest), "\n";
    print "clock-behind-archive=yes\n";
} else {
    print "clock-behind-archive=no\n";
}
print "times=done\n";
exit 0;

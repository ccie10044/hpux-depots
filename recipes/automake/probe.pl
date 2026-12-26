#!/opt/perl/bin/perl
# recipes/automake/probe.pl: what the build of Automake 1.20 assumes about
# the perl of this host and about the unpacked archive, one line for each
# assumption, before configure runs.
#
#   perl probe.pl <source directory>
#
# The recipe reads the lines and stops at the first one that is not what it
# expects. Lines that begin with "info:" are for the reader of the log.
#
# The file times are the part that matters most. The release ships files
# that its Makefile knows how to make again, and three of those rules must
# never run here:
#
#   doc/amhello-1.0.tar.gz   autoreconf, configure, "make distcheck" and
#                            "make distclean" in doc/amhello, then a
#                            recursive delete of what they left
#   doc/*.info               makeinfo (the host has none), after a
#                            recursive delete of a backup directory
#   aclocal.m4, configure,   aclocal-1.20, autoconf and automake-1.20,
#   Makefile.in              which is the package that is being built
#
# make runs a rule when a file the target depends on is newer than the
# target. The archive has the right order of times and GNU tar puts the
# times back, so none of the rules runs; this script looks at every pair
# and says so before make is started. The lists are the dependency lines
# of the release's Makefile.in.
use strict;
use warnings;

@ARGV == 1 or die "usage: probe.pl <source directory>\n";
my $src = $ARGV[0];
-d $src or die "probe.pl: no directory $src\n";
$| = 1;

print "perl-5.006-or-later=", (eval { require 5.006; 1 } ? 'yes' : 'no'), "\n";
print "info: perl $]\n";

# What bin/automake, bin/aclocal, lib/Automake/*.pm and doc/help2man load.
my @missing;
for my $m (qw(strict warnings constant Carp Class::Struct Errno Exporter
    Fcntl File::Basename File::Path File::Spec Getopt::Long IO::File POSIX
    Text::ParseWords Text::Tabs)) {
    (my $file = "$m.pm") =~ s{::}{/}g;
    next if eval { require $file; 1 };
    push @missing, $m;
}
print "modules=", (@missing ? "missing @missing" : 'ok'), "\n";

# Automake uses threads only when the perl has them and AUTOMAKE_JOBS asks
# for more than one; the first line of "automake --version" is followed by
# "Features: subsecond-mtime" when Time::HiRes loads.
use Config;
print "info: useithreads=", ($Config{useithreads} ? 'yes' : 'no'), "\n";
print "info: Time::HiRes=", (eval { require Time::HiRes; 1 } ? 'yes' : 'no'), "\n";

# aclocal reads share/aclocal/dirlist with glob().
my @g = eval { glob($src) };
print "glob=", ((@g == 1 && $g[0] eq $src) ? 'ok' : 'no'), "\n";

# help2man writes the date of the page with strftime "%B %Y".
my $date = eval { POSIX::strftime('%B %Y', localtime) };
$date = '' if !defined $date;
print "strftime=", ($date =~ /^[A-Z][a-z]+ [0-9]{4}$/ ? 'ok' : "no [$date]"), "\n";

my @m4 = map { "m4/$_.m4" } qw(amversion auxdir cond init install-sh
    jobserver lead-dot missing options prog-cc-c-o rmf runlog sanity silent
    strip substnot tar xargsn);
my @rules = (
    [ 'aclocal.m4', @m4, 'configure.ac' ],
    [ 'configure', @m4, 'configure.ac', 'aclocal.m4' ],
    [ 't/testsuite-part.am', 'gen-testsuite-part', 'Makefile.am',
      't/list-of-tests.mk' ],
    [ 'Makefile.in', 'Makefile.am', 'bin/local.mk', 'doc/local.mk',
      'lib/local.mk', 'lib/Automake/local.mk', 'lib/am/local.mk',
      'm4/local.mk', 't/local.mk', 't/list-of-tests.mk',
      't/testsuite-part.am', 'contrib/t/local.mk', 't/CheckListOfTests.am',
      @m4, 'configure.ac', 'aclocal.m4' ],
    [ 'doc/amhello-1.0.tar.gz', 'doc/amhello/configure.ac',
      'doc/amhello/Makefile.am', 'doc/amhello/README',
      'doc/amhello/src/main.c', 'doc/amhello/src/Makefile.am',
      'configure.ac' ],
    [ 'doc/stamp-vti', 'doc/automake.texi', 'configure' ],
    [ 'doc/automake.info', 'doc/automake.texi', 'doc/version.texi',
      'doc/fdl.texi' ],
    [ 'doc/automake-history.info', 'doc/automake-history.texi',
      'doc/fdl.texi' ],
);
for my $r (@rules) {
    my ($target, @deps) = @$r;
    my @st = stat "$src/$target";
    if (!@st) {
        print "remake $target=yes (no file)\n";
        next;
    }
    my @newer;
    for my $d (@deps) {
        my @sd = stat "$src/$d";
        if (!@sd) {
            push @newer, "$d (no file)";
        } elsif ($sd[9] > $st[9]) {
            push @newer, $d;
        }
    }
    print "info: newer than $target: $_\n" for @newer;
    print "remake $target=", (@newer ? 'yes' : 'no'), "\n";
}
# The clock: a file of the archive that is newer than now makes configure
# stop ("newly created file is older than distributed files").
my @sc = stat "$src/configure";
print "clock-behind-archive=", ((@sc && $sc[9] > time) ? 'yes' : 'no'), "\n";
print "probe=done\n";
exit 0;

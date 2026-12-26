#!/opt/perl/bin/perl
# recipes/libxml2/run.pl: start one program with a time limit.
#
#   perl run.pl <seconds> <directory> <program> [argument ...]
#
# Goes to <directory>, points HOME and TMPDIR there, reads standard input
# from the file named by RUN_STDIN when that is set and from /dev/null
# otherwise (xmllint - and xmllint --shell read standard input), sets an
# alarm and becomes the program. The alarm stays across the exec, and
# neither libxml2 nor its two tools install a handler for SIGALRM (no
# signal(), sigaction() or alarm() in the sources of 2.15.4), so a run that
# does not end by itself is ended by the signal and the shell that started
# this script sees a status above 128 (142 on HP-UX: 128 + SIGALRM). No
# second process, nothing to stop later.
#
# What the library reads from the environment is settled here, so that no
# run depends on the shell it was started from:
# - XML_CATALOG_FILES must be set by the caller, to a catalog in the
#   scratch directory or to the empty text. Unset, the library would open
#   the catalog compiled in (xmlInitializeCatalog() in catalog.c), a file
#   outside the scratch directory.
# - SGML_CATALOG_FILES, XML_DEBUG_CATALOG, XMLLINT_INDENT and
#   RNG_INCLUDE_LIMIT are taken out. Those five are every getenv() of the
#   library and of xmllint.c.
use strict;
use warnings;

my ($secs, $dir, @cmd) = @ARGV;
if (!defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir || !@cmd) {
    die "usage: run.pl <seconds> <directory> <program> [argument ...]\n";
}
defined $ENV{XML_CATALOG_FILES}
    or die "run.pl: XML_CATALOG_FILES is not set; give a catalog of the scratch directory or the empty text\n";
for my $path (split ' ', $ENV{XML_CATALOG_FILES}) {
    index($path, "$dir/") == 0
        or die "run.pl: XML_CATALOG_FILES names $path, which is not in $dir\n";
}
# The installed perl deletes an environment variable with putenv("NAME="),
# because this libc has no unsetenv(): the child would find the name set,
# with an empty value. So the names are taken out of a copy, and the copy
# is assigned to %ENV, which empties the environment first.
# The first run that got as far as xmllint printed "Catalogs cleanup" after
# every output: XML_DEBUG_CATALOG was in its environment, empty.
my %env = %ENV;
delete @env{qw(SGML_CATALOG_FILES XML_DEBUG_CATALOG XMLLINT_INDENT RNG_INCLUDE_LIMIT)};
my $in = delete $env{RUN_STDIN};
%ENV = %env;
$in = '/dev/null' unless defined $in && length $in;
chdir $dir or die "run.pl: chdir $dir: $!\n";
$ENV{HOME} = $dir;
$ENV{TMPDIR} = $dir;
open STDIN, '<', $in or die "run.pl: $in: $!\n";
alarm $secs;
exec { $cmd[0] } @cmd;
die "run.pl: exec $cmd[0]: $!\n";

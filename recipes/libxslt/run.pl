#!/opt/perl/bin/perl
# recipes/libxslt/run.pl: start one program with a time limit.
#
#   perl run.pl <seconds> <directory> <program> [argument ...]
#
# Goes to <directory>, points HOME and TMPDIR there, reads standard input
# from the file named by RUN_STDIN when that is set and from /dev/null
# otherwise (xsltproc reads standard input for the file name "-"), sets an
# alarm and becomes the program. The alarm stays across the exec, and
# neither libxslt, libexslt, xsltproc nor libxml2 installs a handler for
# SIGALRM (no signal(), sigaction() or alarm() in the sources of libxslt
# 1.1.45 and libxml2 2.15.4), so a run that does not end by itself is ended
# by the signal and the shell that started this script sees a status above
# 128 (142 on HP-UX: 128 + SIGALRM). No second process, nothing to stop
# later.
#
# What the program and its libraries read from the environment is settled
# here, so that no run depends on the shell it was started from:
# - XML_CATALOG_FILES must be set by the caller, to a catalog in the
#   scratch directory or to the empty text. Unset, libxml2 would open the
#   catalog compiled in, file:///etc/xml/catalog (xmlInitializeCatalog() in
#   catalog.c), the first time a stylesheet or a document names a DTD, an
#   entity or another file.
# - SGML_CATALOG_FILES (xsltproc --catalogs), XML_DEBUG_CATALOG and
#   RNG_INCLUDE_LIMIT (libxml2), LIBXSLT_PLUGINS_PATH (extensions.c, only in
#   a build with plugins) and SOURCE_DATE_EPOCH (libexslt/date.c) are taken
#   out. Those six are every getenv() of the three source directories and
#   of the library under them.
# - RUN_EPOCH=<seconds>, when the caller sets it, is handed on as
#   SOURCE_DATE_EPOCH: the time date:date-time() and its relatives take for
#   "now".
# - LC_ALL=C and TZ=UTC0, and no other LC_ name or LANG. Nothing in the
#   sources calls setlocale(); this is so that the answer stays the same if
#   that changes.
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
# with an empty value (recipes/libxml2/run.pl met that with
# XML_DEBUG_CATALOG). So the names are taken out of a copy, and the copy is
# assigned to %ENV, which empties the environment first.
my %env = %ENV;
delete @env{qw(SGML_CATALOG_FILES XML_DEBUG_CATALOG RNG_INCLUDE_LIMIT
    LIBXSLT_PLUGINS_PATH SOURCE_DATE_EPOCH LANG LC_COLLATE LC_CTYPE
    LC_MESSAGES LC_MONETARY LC_NUMERIC LC_TIME)};
my $in = delete $env{RUN_STDIN};
my $epoch = delete $env{RUN_EPOCH};
if (defined $epoch && length $epoch) {
    $epoch =~ /^[0-9]+$/ or die "run.pl: RUN_EPOCH is not a number of seconds\n";
    $env{SOURCE_DATE_EPOCH} = $epoch;
}
$env{LC_ALL} = 'C';
$env{TZ} = 'UTC0';
$env{HOME} = $dir;
$env{TMPDIR} = $dir;
%ENV = %env;
$in = '/dev/null' unless defined $in && length $in;
chdir $dir or die "run.pl: chdir $dir: $!\n";
open STDIN, '<', $in or die "run.pl: $in: $!\n";
alarm $secs;
exec { $cmd[0] } @cmd;
die "run.pl: exec $cmd[0]: $!\n";

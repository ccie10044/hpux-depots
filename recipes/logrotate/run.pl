#!/opt/perl/bin/perl
# recipes/logrotate/run.pl: start one program with a time limit.
#
#   perl run.pl <seconds>[,<locale>] <directory> <program> [argument ...]
#
# Goes to <directory>, points HOME and TMPDIR there (root's home is /, and
# popt reads $HOME/.popt for logrotate), sets LC_ALL and LANG to <locale>
# (C when none is given, so that every message is the one in the source),
# reads standard input from /dev/null, sets an alarm and becomes the
# program. The alarm stays across the exec, and logrotate installs no
# signal handler, so a run that does not end by itself is ended by SIGALRM
# and the shell that started this script sees a status above 128 (142 on
# HP-UX: 128 + SIGALRM). No second process, nothing to stop later.
#
# logrotate starts children of its own (the compress program, /bin/sh for a
# script) and waits for them. The alarm is not theirs; the smoke test gives
# them work that ends: gzip reads a file, the script writes one line.
use strict;
use warnings;

my ($limit, $dir, @cmd) = @ARGV;
if (!defined $limit || $limit !~ /^([1-9][0-9]*)(?:,([A-Za-z0-9_.\@-]+))?$/ || !defined $dir || !@cmd) {
    die "usage: run.pl <seconds>[,<locale>] <directory> <program> [argument ...]\n";
}
my ($secs, $locale) = ($1, defined $2 ? $2 : 'C');
chdir $dir or die "run.pl: chdir $dir: $!\n";
$ENV{HOME} = $dir;
$ENV{TMPDIR} = $dir;
# The installed perl deletes an environment variable with putenv("NAME="),
# because this libc has no unsetenv(): the child would find the name set,
# with an empty value. So the names are taken out of a copy, and the copy
# is assigned to %ENV, which empties the environment first.
my %env = %ENV;
delete $env{$_} for grep { /^LC_/ } keys %env;
%ENV = %env;
$ENV{LC_ALL} = $locale;
$ENV{LANG} = $locale;
open STDIN, '<', '/dev/null' or die "run.pl: /dev/null: $!\n";
alarm $secs;
exec { $cmd[0] } @cmd;
die "run.pl: exec $cmd[0]: $!\n";

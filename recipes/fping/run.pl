#!/opt/perl/bin/perl
# recipes/fping/run.pl: start one program with a time limit.
#
#   perl run.pl <seconds> <directory> <program> [argument ...]
#
# Goes to <directory>, points HOME and TMPDIR there, reads standard input
# from /dev/null (fping without a target reads its targets from standard
# input), sets an alarm and becomes the program. The alarm stays across the
# exec and fping installs no handler for SIGALRM (it handles SIGINT and
# SIGQUIT only), so a run that does not end by itself is ended by the
# signal, and the shell that started this script sees a status above 128
# (142 on HP-UX: 128 + SIGALRM). No second process, nothing to stop later.
use strict;
use warnings;

my ($secs, $dir, @cmd) = @ARGV;
if (!defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir || !@cmd) {
    die "usage: run.pl <seconds> <directory> <program> [argument ...]\n";
}
chdir $dir or die "run.pl: chdir $dir: $!\n";
$ENV{HOME} = $dir;
$ENV{TMPDIR} = $dir;
open STDIN, '<', '/dev/null' or die "run.pl: /dev/null: $!\n";
alarm $secs;
exec { $cmd[0] } @cmd;
die "run.pl: exec $cmd[0]: $!\n";

#!/opt/perl/bin/perl
# recipes/stunnel/run.pl: start one program of the smoke test with a time
# limit and an environment of the test's own.
#
#   perl run.pl <seconds> <directory> <home> <program> [argument ...]
#
# Goes to <directory>, points HOME and TMPDIR at <home>, takes away the
# variables OpenSSL reads its configuration, its seed file and its module
# directories from, reads standard input from /dev/null, sets an alarm and
# becomes the program. The alarm stays across the exec, and stunnel installs
# no handler for SIGALRM (src/ui_unix.c sets handlers for CHLD, HUP, USR1,
# USR2, TERM, QUIT and INT and ignores PIPE; no file of src/ calls alarm()
# or setitimer()), so a stunnel that nobody stops is ended by the signal.
# There is no second process: the process id the shell has is the program's.
#
# TERM is set back to its default first. stunnel takes TERM only when it is
# not ignored (src/ui_unix.c, signal_set_if_not_ignored(SIGTERM)), and a
# build started by something that ignores TERM would hand that on: the
# recipe's "kill" would then do nothing, and the test would wait for the
# alarm.
use strict;
use warnings;

my ($secs, $dir, $home, @cmd) = @ARGV;
if (!defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir ||
    !defined $home || !@cmd) {
    die "usage: run.pl <seconds> <directory> <home> <program> [argument ...]\n";
}
chdir $dir or die "run.pl: chdir $dir: $!\n";
# The installed perl deletes an environment variable with putenv("NAME="),
# because this libc has no unsetenv(): the child would find the name set,
# with an empty value. So the names are taken out of a copy, and the copy
# is assigned to %ENV, which empties the environment first.
my %env = %ENV;
delete @env{qw(RANDFILE OPENSSL_CONF OPENSSL_MODULES OPENSSL_ENGINES
    SSL_CERT_FILE SSL_CERT_DIR LD_PRELOAD)};
%ENV = %env;
$ENV{HOME} = $home;
$ENV{TMPDIR} = $home;
open STDIN, '<', '/dev/null' or die "run.pl: /dev/null: $!\n";
$SIG{TERM} = 'DEFAULT';
alarm $secs;
exec { $cmd[0] } @cmd;
die "run.pl: exec $cmd[0]: $!\n";

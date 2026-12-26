#!/opt/perl/bin/perl
# recipes/gnupg/run.pl: start one program of the build or of the smoke test
# with a time limit and an environment of the test's own.
#
#   perl run.pl <seconds> <directory> <home> <program> [argument ...]
#
# Goes to <directory>, points HOME and GNUPGHOME at <home> and TMPDIR at
# <directory>, reads standard input from the file named by RUN_STDIN when
# that is set and from /dev/null otherwise (gpg --passphrase-fd 0 reads the
# passphrase there; RUN_STDIN=- leaves standard input as it is, for the
# run in a tmux pane), sets an alarm and becomes the program. The alarm
# stays across the exec. The recipe starts yat2m, the probe, the tmux
# commands of the screen check and the shell of its pane through it as
# well.
#
# gpg and gpgv install handlers for INT, HUP, TERM, QUIT and SEGV and
# ignore PIPE (g10/signal.c, init_signals); no file of g10/, util/ or
# cipher/ that this build compiles calls alarm() or setitimer() or names
# SIGALRM. So a run that does not end by itself (rndegd.c waits for prngd
# without a limit of its own) is ended by the signal, and the shell that
# started this script sees 142 on HP-UX (128 + SIGALRM). There is no
# second process, and nothing to stop later.
#
# ALRM and TERM are set back to their defaults first: an ignored signal
# stays ignored across exec, and a build started by something that ignores
# ALRM would have no time limit at all.
#
# What gpg 1.4.23 reads from the environment in this build (every getenv()
# of g10/, util/ and cipher/, less the files and blocks that the configure
# options leave out: exec.c under NO_EXEC, the agent code of passphrase.c,
# rndunix.c, simple-gettext.c):
# - GNUPGHOME (g10/misc.c, default_homedir) and HOME (util/fileutil.c, for
#   a name that begins with "~/"): both are set to <home> here.
# - COLUMNS and LINES (g10/gpg.c, set_screen_dimensions): taken out.
# - LC_ALL, LC_CTYPE, LANG (util/strgutil.c, only when configure found no
#   nl_langinfo(CODESET)): taken out, with LC_MESSAGES and LANGUAGE.
# - TZ (util/timegm.c, the replacement for timegm(), used by key
#   generation only): left as it is.
# - PATH (g10/misc.c, for helper programs; none can be started under
#   NO_EXEC): left as it is.
# GPG_AGENT_INFO, GPG_TTY, DISPLAY and the proxy variables are read by code
# this build does not have; they are taken out all the same, so that a
# later build with other options meets the same environment. TMUX and
# TMUX_PANE go too: the build runs in a tmux session of the owner, and the
# tmux of the screen check is to know its own socket only.
use strict;
use warnings;

my ($secs, $dir, $home, @cmd) = @ARGV;
if (!defined $secs || $secs !~ /^[1-9][0-9]*$/ || !defined $dir ||
    !defined $home || !@cmd) {
    die "usage: run.pl <seconds> <directory> <home> <program> [argument ...]\n";
}
-d $home or die "run.pl: no directory $home\n";
# The installed perl deletes an environment variable with putenv("NAME="),
# because this libc has no unsetenv(): the child would find the name set,
# with an empty value. So the names are taken out of a copy, and the copy
# is assigned to %ENV, which empties the environment first.
my %env = %ENV;
delete @env{qw(COLUMNS LINES LC_ALL LC_CTYPE LC_MESSAGES LANG LANGUAGE
    GPG_AGENT_INFO GPG_TTY DISPLAY DBUS_SESSION_BUS_ADDRESS
    http_proxy HTTP_PROXY https_proxy HTTPS_PROXY TMUX TMUX_PANE)};
my $in = delete $env{RUN_STDIN};
%ENV = %env;
$in = '/dev/null' unless defined $in && length $in;
chdir $dir or die "run.pl: chdir $dir: $!\n";
$ENV{HOME} = $home;
$ENV{GNUPGHOME} = $home;
$ENV{TMPDIR} = $dir;
if ($in ne '-') {
    open STDIN, '<', $in or die "run.pl: $in: $!\n";
}
$SIG{ALRM} = 'DEFAULT';
$SIG{TERM} = 'DEFAULT';
alarm $secs;
exec { $cmd[0] } @cmd;
die "run.pl: exec $cmd[0]: $!\n";

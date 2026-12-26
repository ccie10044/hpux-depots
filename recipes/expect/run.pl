# Start one program of the expect depot check (recipes/expect/build.sh).
#
#   perl run.pl tty    <scratch dir> <tcl library or -> command...
#   perl run.pl nosess <scratch dir> <tcl library or -> command...
#
# The program gets an environment that names nothing outside the scratch
# directory: HOME and TMPDIR are that directory (expect reads
# $DOTDIR/.expect.rc or $HOME/.expect.rc, tclsh reads $HOME/.tclshrc when
# it is interactive), no variable of the caller that Tcl or Expect read is
# passed on, and TCL_LIBRARY is the script library of the stage, or is not
# set at all when the third argument is "-".
#
# An alarm ends a program that hangs: neither Tcl nor Expect sets a handler
# for SIGALRM, so the program dies of it and the caller sees status 142.
#
# "nosess" starts the program with no controlling terminal: a child calls
# setsid(), takes its standard input from /dev/null and becomes the
# program. This process waits for it, hands on its exit status, and stops
# it by its process id when it is still there after the time limit.
use strict;
use warnings;
use POSIX ();

my ($mode, $t, $lib, @cmd) = @ARGV;
die "usage: run.pl tty|nosess <scratch dir> <tcl library or -> command...\n"
    unless defined $lib && @cmd && ($mode eq 'tty' || $mode eq 'nosess');
-d $t or die "run.pl: no directory $t\n";

# The installed perl deletes an environment variable with putenv("NAME="),
# because this libc has no unsetenv(): the child would find the name set,
# with an empty value. So the names are taken out of a copy, and the copy
# is assigned to %ENV, which empties the environment first.
my %env = %ENV;
delete @env{qw(TCL_LIBRARY TCLLIBPATH TCL8_0_TM_PATH TCL8_1_TM_PATH
    TCL8_2_TM_PATH TCL8_3_TM_PATH TCL8_4_TM_PATH TCL8_5_TM_PATH
    TCL8_6_TM_PATH TCL_INTERP_DEBUG_FRAME DOTDIR EXPECT_DEBUG_INIT
    EXPECT_PROMPT TMP TEMP COLUMNS LINES DISPLAY ENV LC_CTYPE LC_COLLATE
    LC_NUMERIC LC_TIME LC_MESSAGES LC_MONETARY)};
%ENV = %env;
$ENV{HOME} = $t;
$ENV{TMPDIR} = $t;
$ENV{TERM} = 'vt100';
$ENV{LC_ALL} = 'C';
$ENV{LANG} = 'C';
$ENV{TCL_LIBRARY} = $lib if $lib ne '-';

if ($mode eq 'tty') {
    alarm 120;
    exec { $cmd[0] } @cmd;
    die "run.pl: exec $cmd[0]: $!\n";
}

my $pid = fork();
die "run.pl: fork: $!\n" unless defined $pid;
if ($pid == 0) {
    POSIX::setsid() != -1 or die "run.pl: setsid: $!\n";
    open STDIN, '<', '/dev/null' or die "run.pl: /dev/null: $!\n";
    alarm 120;
    exec { $cmd[0] } @cmd;
    die "run.pl: exec $cmd[0]: $!\n";
}
my $late = 0;
local $SIG{ALRM} = sub {
    $late = 1;
    kill 'TERM', $pid;
};
alarm 150;
my $got;
do {
    $got = waitpid($pid, 0);
} while ($got == -1 && $!{EINTR});
my $st = $?;
alarm 0;
if ($late) {
    print STDERR "run.pl: process $pid was still running after 150 seconds and was stopped\n";
    exit 142;
}
exit(($st & 127) ? 128 + ($st & 127) : $st >> 8);

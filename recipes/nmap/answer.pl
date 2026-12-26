#!/opt/perl/bin/perl
# recipes/nmap/answer.pl: what "ncat -l --exec" starts in the smoke test.
#
# Reads one line from the connection and answers with one line that has the
# words ncat puts into the environment of such a program (ncat_core.c,
# setup_environment(): NCAT_REMOTE_ADDR and NCAT_PROTO; on HP-UX 11.11 they
# are set through the setenv_portable() of hpux.patch).
#
# The second of sleep before the end is for ncat_posix.c, netexec(): it
# leaves its loop as soon as the child has ended, whether or not the pipe
# has been read. With the pause the line has gone out before the child ends.
use strict;
use warnings;

alarm 60;
$| = 1;
my $q = <STDIN>;
$q = '(nothing)' if !defined $q;
$q =~ s/[\r\n]+$//;
for my $w (qw(NCAT_REMOTE_ADDR NCAT_PROTO)) {
    $ENV{$w} = '(unset)' if !defined $ENV{$w};
}
print "answer to [$q] from [$ENV{NCAT_REMOTE_ADDR}] over [$ENV{NCAT_PROTO}]\n";
sleep 1;
exit 0;

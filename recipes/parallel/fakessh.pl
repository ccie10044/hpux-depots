#!/opt/perl/bin/perl
# Stands in for ssh in the smoke test of recipes/parallel/build.sh. It makes
# no connection of any kind and looks up no name: what the real ssh would run
# on the other host runs here, through /usr/bin/sh.
#   FAKESSH_LOG   a line "pid arguments" is added to this file at each start
# Parallel starts it as "ssh <options> host -- command" (src/parallel, the
# comment above $Global::command_via_pipe). Everything behind the first "--"
# is the command; ssh joins the words with blanks, and so does this. A call
# without "--" is logged and refused with status 97, which no other program
# of the test uses. The alarm ends it, and what it became, after 5 minutes.
use strict;
use warnings;
my $log = $ENV{FAKESSH_LOG} or die "FAKESSH_LOG is not set\n";
open(my $fh, '>>', $log) or die "$log: $!\n";
print $fh "$$ @ARGV\n";
close($fh) or die "$log: $!\n";
my @cmd = @ARGV;
while (@cmd && $cmd[0] ne '--') { shift @cmd; }
if (@cmd < 2) {
    print STDERR "fakessh.pl: no -- and command in [@ARGV]\n";
    exit 97;
}
shift @cmd;
alarm 300;
exec '/usr/bin/sh', '-c', "@cmd";
die "exec /usr/bin/sh: $!\n";

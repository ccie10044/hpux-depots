#!/opt/perl/bin/perl
# Stands in for ssh in the smoke test of recipes/autossh/build.sh. It makes no
# connection but to 127.0.0.1.
#   FAKESSH_LOG   a line "pid arguments" is added to this file at each start
#   FAKESSH_MODE  exit0, exit1, sleep, deaf, or forward: what "ssh -L p:127.0.0.1:p
#                 -R p:127.0.0.1:q" does for autossh's monitor, with no ssh
#                 in between: listen on p and copy what arrives to q.
use strict;
use warnings;
use IO::Socket::INET;
my $log = $ENV{FAKESSH_LOG} or die "FAKESSH_LOG is not set\n";
open(my $fh, '>>', $log) or die "$log: $!\n";
print $fh "$$ @ARGV\n";
close($fh);
my $mode = $ENV{FAKESSH_MODE} || 'exit0';
exit 0 if $mode eq 'exit0';
exit 1 if $mode eq 'exit1';
if ($mode eq 'sleep') { sleep 600; exit 0; }
my ($lp, $rp);
for (my $i = 0; $i < @ARGV - 1; $i++) {
    $lp = $1 if $ARGV[$i] eq '-L' && $ARGV[$i + 1] =~ /^(\d+):127\.0\.0\.1:\d+$/;
    $rp = $1 if $ARGV[$i] eq '-R' && $ARGV[$i + 1] =~ /^\d+:127\.0\.0\.1:(\d+)$/;
}
die "no -L and -R in [@ARGV]\n" unless $lp && $rp;
my $l = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => $lp,
    Listen => 5, ReuseAddr => 1) or die "listen on $lp: $!\n";
while (my $c = $l->accept) {
    # deaf: a tunnel that is up and carries nothing.
    my $o = $mode eq 'deaf' ? undef
        : IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => $rp);
    if ($o) {
        my $buf;
        while (sysread($c, $buf, 4096)) { syswrite($o, $buf); }
        close($o);
    }
    close($c);
}

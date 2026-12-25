#!/opt/perl/bin/perl
# The whois server of the smoke test in recipes/whois/build.sh:
#   srv.pl FILE COUNT
# answers COUNT connections on a port of
# 127.0.0.1 that the system picks, and writes the port to FILE.
use strict;
use IO::Socket::INET;
my ($file, $count) = @ARGV;
my $l = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0, Listen => 5, ReuseAddr => 1) or die "listen: $!";
open(my $f, '>', "$file.tmp") or die; print $f $l->sockport, "\n"; close $f;
rename("$file.tmp", $file) or die;
$SIG{ALRM} = sub { exit 3 };
alarm 60;
for (1 .. $count) {
    my $c = $l->accept or next;
    my $q = <$c>;
    $q = '' unless defined $q;
    my $hex = join('', map { sprintf '%02x', ord } split //, $q);
    print $c "% test whois server\r\n";
    print $c "query-hex: $hex\r\n";
    (my $t = $q) =~ s/[\r\n]+$//;
    print $c "domain: $t\n";
    print $c "status: ok\n";
    close $c;
}

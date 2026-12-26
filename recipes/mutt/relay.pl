#!/opt/perl/bin/perl
# recipes/mutt/relay.pl: the stand-in relay of the smoke test (the relay of
# recipes/msmtp without its CRAM-MD5: a mutt without SASL has no password
# method for SMTP to try).
#
#   perl relay.pl <port file> <spool directory> <log file> [seconds]
#
# Listens on 127.0.0.1 and on no other address, on a port the system picks,
# and writes the port number to <port file> (as <port file>.tmp first, then
# renamed, so that a reader never finds half a number). It speaks as much
# SMTP as one message for each connection needs:
#
#   220 greeting
#   EHLO   250-relay.example.invalid / 250-SIZE 10485760 / 250-8BITMIME /
#          250 PIPELINING
#          (a fixed list: no STARTTLS, no AUTH, no DSN, no SMTPUTF8)
#   HELO   250
#   MAIL FROM:<address>   250 (words after the address are passed over:
#                         mutt adds BODY=8BITMIME for an 8-bit message)
#   RCPT TO:<address>     250, and for the one address
#                         refused@example.invalid
#                         550 5.1.1 <refused@example.invalid>: Recipient
#                         address rejected: not known to the stand-in relay
#   DATA   354, then the lines up to the line that is one dot
#   RSET, NOOP  250
#   QUIT   221
#   anything else, STARTTLS among it:
#          500 5.5.2 Error: command not recognized
#
# One connection at a time. For every message it stores three files in
# <spool directory>, <n> counting from 1:
#   msg.<n>.env    "helo <name>", "from <address>" and one "rcpt <address>"
#                  line for every accepted recipient
#   msg.<n>.data   the message as it arrived, without the dots that were
#                  stuffed in front of lines that begin with one, and with
#                  LF for every line end
#   msg.<n>.count  "lines=<l> crlf=<c> stuffed=<s>": the lines of the
#                  message, how many of them ended in CR LF, and how many
#                  had a dot stuffed in front
# and it appends one line for every connection to <log file>:
#   CONN <n> helo=<name> from=<address> rcpt=<count> refused=<count>
#        stored=<message number or 0> end=<quit|eof|eof-in-data|timeout|error>
# "LISTEN 127.0.0.1 <port>" is the first line of the log, and the last is
# "END term ..." (stopped with TERM, the way the recipe stops it, exit
# status 0) or "END alarm ..." (its own time limit, 900 seconds unless the
# fourth argument says another number; exit status 3).
#
# It makes no connection of its own, looks up no name and reads no file but
# the ones named above.
use strict;
use warnings;
use IO::Socket::INET;
use IO::Select;

my ($portfile, $spool, $logfile, $limit) = @ARGV;
if (!defined $logfile) {
    die "usage: relay.pl <port file> <spool directory> <log file> [seconds]\n";
}
$limit = 900 if !defined $limit;
$limit =~ /^[1-9][0-9]*$/ or die "relay.pl: the time limit is not a number: $limit\n";
-d $spool or die "relay.pl: no directory $spool\n";

my $REFUSED = 'refused@example.invalid';
my $conns = 0;
my $msgs = 0;

sub logline {
    my ($text) = @_;
    open my $fh, '>>', $logfile or die "relay.pl: $logfile: $!\n";
    print $fh "$text\n";
    close $fh or die "relay.pl: $logfile: $!\n";
}

# put <file> <text>: under a .tmp name first, then renamed.
sub put {
    my ($file, $text) = @_;
    open my $fh, '>', "$file.tmp" or die "relay.pl: $file.tmp: $!\n";
    binmode $fh;
    print $fh $text;
    close $fh or die "relay.pl: $file.tmp: $!\n";
    rename "$file.tmp", $file or die "relay.pl: rename $file.tmp: $!\n";
}

$SIG{PIPE} = 'IGNORE';
$SIG{ALRM} = sub { logline("END alarm after $limit seconds conns=$conns msgs=$msgs"); exit 3; };
$SIG{TERM} = sub { logline("END term conns=$conns msgs=$msgs"); exit 0; };
alarm $limit;

my $listener = IO::Socket::INET->new(
    LocalAddr => '127.0.0.1',
    LocalPort => 0,
    Proto     => 'tcp',
    Listen    => 5,
    ReuseAddr => 1,
) or die "relay.pl: cannot listen on 127.0.0.1: $!\n";
my $port = $listener->sockport;
logline("LISTEN 127.0.0.1 $port");
put($portfile, "$port\n");

sub serve {
    my ($c) = @_;
    my $n = $conns;
    my $buf = '';
    my $end = 'eof';
    my ($helo, $from) = ('-', undef);
    my (@rcpt, @refused);
    my $stored = 0;

    # One line without its line end, and whether the line end was CR LF.
    # An empty list at the end of the connection.
    my $getline = sub {
        for (;;) {
            if ($buf =~ s/^([^\n]*)\n//) {
                my $ln = $1;
                my $crlf = ($ln =~ s/\r$//) ? 1 : 0;
                return ($ln, $crlf);
            }
            my @ready = IO::Select->new($c)->can_read(30);
            if (!@ready) {
                $end = 'timeout';
                return;
            }
            my $got = sysread($c, $buf, 65536, length $buf);
            if (!defined $got) {
                next if $!{EINTR};
                $end = 'error';
                return;
            }
            if ($got == 0) {
                return;
            }
        }
    };
    my $say = sub {
        my $text = join('', map { "$_\r\n" } @_);
        my $off = 0;
        while ($off < length $text) {
            my $w = syswrite($c, $text, length($text) - $off, $off);
            if (!defined $w) {
                next if $!{EINTR};
                $end = 'error';
                return 0;
            }
            $off += $w;
        }
        return 1;
    };
    my $done = sub {
        logline(sprintf('CONN %d helo=%s from=%s rcpt=%d refused=%d stored=%d end=%s',
            $n, $helo, defined $from ? $from : '-', scalar @rcpt,
            scalar @refused, $stored, $end));
    };

    $say->('220 relay.example.invalid ESMTP stand-in relay of recipes/mutt') or return $done->();
    for (;;) {
        my ($ln, $crlf) = $getline->() or last;
        if ($ln =~ /^EHLO\s+(\S+)/i) {
            $helo = $1;
            $say->('250-relay.example.invalid', '250-SIZE 10485760',
                '250-8BITMIME', '250 PIPELINING') or last;
        } elsif ($ln =~ /^HELO\s+(\S+)/i) {
            $helo = $1;
            $say->('250 relay.example.invalid') or last;
        } elsif ($ln =~ /^MAIL FROM:\s*<([^>]*)>/i) {
            my $addr = $1;
            if ($stored) {
                $say->('503 5.5.1 Error: one message for each connection') or last;
            } else {
                $from = $addr;
                @rcpt = ();
                @refused = ();
                $say->('250 2.1.0 Ok') or last;
            }
        } elsif ($ln =~ /^RCPT TO:\s*<([^>]*)>/i) {
            my $addr = $1;
            if (!defined $from) {
                $say->('503 5.5.1 Error: need MAIL command') or last;
            } elsif (lc $addr eq $REFUSED) {
                push @refused, $addr;
                $say->("550 5.1.1 <$addr>: Recipient address rejected: not known to the stand-in relay") or last;
            } else {
                push @rcpt, $addr;
                $say->('250 2.1.5 Ok') or last;
            }
        } elsif ($ln =~ /^DATA\s*$/i) {
            if (!defined $from || !@rcpt || $stored) {
                $say->('554 5.5.1 Error: no valid recipients') or last;
                next;
            }
            $say->('354 End data with <CR><LF>.<CR><LF>') or last;
            my ($data, $lines, $crlfs, $stuffed, $whole) = ('', 0, 0, 0, 0);
            for (;;) {
                my ($d, $dcrlf) = $getline->() or last;
                if ($d eq '.') {
                    $whole = 1;
                    last;
                }
                $lines++;
                $crlfs += $dcrlf;
                if ($d =~ /^\./) {
                    $stuffed++;
                    $d = substr($d, 1);
                }
                $data .= "$d\n";
            }
            if (!$whole) {
                $end = 'eof-in-data' if $end eq 'eof';
                last;
            }
            $msgs++;
            $stored = $msgs;
            put("$spool/msg.$msgs.env", join('', "helo $helo\n", "from $from\n",
                map { "rcpt $_\n" } @rcpt));
            put("$spool/msg.$msgs.data", $data);
            put("$spool/msg.$msgs.count", "lines=$lines crlf=$crlfs stuffed=$stuffed\n");
            $say->("250 2.0.0 Ok: queued as $msgs") or last;
        } elsif ($ln =~ /^RSET\s*$/i) {
            if (!$stored) {
                $from = undef;
                @rcpt = ();
                @refused = ();
            }
            $say->('250 2.0.0 Ok') or last;
        } elsif ($ln =~ /^NOOP\b/i) {
            $say->('250 2.0.0 Ok') or last;
        } elsif ($ln =~ /^QUIT\s*$/i) {
            $end = 'quit';
            $done->();
            $say->('221 2.0.0 Bye');
            return;
        } else {
            $say->('500 5.5.2 Error: command not recognized') or last;
        }
    }
    $done->();
}

for (;;) {
    my $c = $listener->accept;
    if (!$c) {
        next if $!{EINTR};
        die "relay.pl: accept: $!\n";
    }
    $conns++;
    binmode $c;
    serve($c);
    close $c;
}

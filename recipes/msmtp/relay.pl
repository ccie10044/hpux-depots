#!/opt/perl/bin/perl
# recipes/msmtp/relay.pl: the stand-in relay of the smoke test.
#
#   perl relay.pl <port file> <spool directory> <log file> [seconds]
#
# Listens on 127.0.0.1 and on no other address, on a port the system picks,
# and writes the port number to <port file> (as <port file>.tmp first, then
# renamed, so that a reader never finds half a number). It speaks as much
# SMTP as one message for each connection needs:
#
#   220 greeting
#   EHLO   250-relay.example.invalid / 250-SIZE 10485760 /
#          250-AUTH CRAM-MD5 / 250 PIPELINING
#          (a fixed list: no STARTTLS, no DSN, no ETRN, no SMTPUTF8)
#   HELO   250
#   AUTH CRAM-MD5   334 with one fixed challenge, then 235 for the one
#          right answer and 535 for any other. Nothing needs it: a client
#          that does not authenticate is served all the same.
#   MAIL FROM:<address>   250
#   RCPT TO:<address>     250, and for the one address
#                         refused@example.invalid
#                         550 5.1.1 <refused@example.invalid>: Recipient
#                         address rejected: not known to the stand-in relay
#   DATA   354, then the lines up to the line that is one dot
#   RSET, NOOP  250
#   QUIT   221
#
# It takes commands that arrive together (msmtp sends MAIL, the RCPTs and
# DATA in one piece to a relay that offers PIPELINING) and answers them in
# their order.
#
# CRAM-MD5 (RFC 2195). The challenge is <1896.697170952@relay.example.invalid>,
# the user is "tim" and the shared secret "tanstaaftanstaaf": the example
# of the RFC with the host name of its challenge replaced by a name of
# example.invalid. The right answer is "tim " and the HMAC-MD5 of the
# challenge under the secret in hexadecimal digits, all of it in base64. The
# digits are written down below as they were computed where this script
# was written, with a function that gives the digest of the RFC's own
# example; at its start the script computes them again with the Digest::MD5
# of the perl that runs it and ends when the two differ. msmtp computes its
# answer with the MD5 of its own source (src/md5.c).
#
# A message that came in whole is written to the spool directory before
# the 250 that accepts it, as three files, each under a .tmp name first:
#
#   msg.<n>.env    "helo <argument of EHLO>", "from <envelope sender>" and
#                  one "rcpt <address>" for each accepted recipient, in the
#                  order they came
#   msg.<n>.data   the data with the transfer encoding of SMTP taken off:
#                  the first dot of a line that starts with a dot removed,
#                  and each line ending in one newline character
#   msg.<n>.count  one line "lines=L crlf=C stuffed=S": the lines of the
#                  data, how many of them ended in CR LF on the wire, and
#                  how many started with a dot there
#
# The log file gets one line for each connection when the connection is
# over, and for a QUIT before the 221 goes out, so that the line is there
# when the client has its answer:
#
#   CONN <n> helo=<h> auth=<-|ok|bad> from=<f> rcpt=<accepted>
#       refused=<refused> stored=<number of the message, or 0>
#       end=<quit|eof|eof-in-data|timeout|error>
#
# Connections are served one after the other. A connection that sends
# nothing for 30 seconds is closed (end=timeout).
#
# The script ends by itself after <seconds> (900 without the argument) with
# the status 3. TERM ends it with the status 0. The recipe stops it with
# TERM, by its process id.
use strict;
use warnings;
use IO::Socket::INET;
use IO::Select;
use Digest::MD5 qw(md5 md5_hex);
use MIME::Base64 qw(encode_base64 decode_base64);

my ($portfile, $spool, $logfile, $limit) = @ARGV;
if (!defined $logfile) {
    die "usage: relay.pl <port file> <spool directory> <log file> [seconds]\n";
}
$limit = 900 if !defined $limit;
$limit =~ /^[1-9][0-9]*$/ or die "relay.pl: the time limit is not a number: $limit\n";
-d $spool or die "relay.pl: no directory $spool\n";

my $REFUSED = 'refused@example.invalid';
my $CHALLENGE = '<1896.697170952@relay.example.invalid>';
my $AUTHUSER = 'tim';
my $SECRET = 'tanstaaftanstaaf';
my $DIGEST = '19249bf469d5329eebe240cfcff2d934';
my $conns = 0;
my $msgs = 0;

# RFC 2104 with MD5.
sub hmac_md5_hex {
    my ($data, $key) = @_;
    $key = md5($key) if length($key) > 64;
    $key .= "\0" x (64 - length $key);
    my $ipad = $key ^ ("\x36" x 64);
    my $opad = $key ^ ("\x5c" x 64);
    return md5_hex($opad . md5($ipad . $data));
}
# The example of RFC 2195, and the digest written down above.
hmac_md5_hex('<1896.697170952@postoffice.reston.mci.net>', $SECRET) eq 'b913a602c7eda7a495b4e6e7334d3890'
    or die "relay.pl: the HMAC-MD5 of this perl does not give the digest of the example in RFC 2195\n";
hmac_md5_hex($CHALLENGE, $SECRET) eq $DIGEST
    or die "relay.pl: the HMAC-MD5 of this perl does not give the digest this script was written with\n";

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
    my ($helo, $auth, $from) = ('-', '-', undef);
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
        logline(sprintf('CONN %d helo=%s auth=%s from=%s rcpt=%d refused=%d stored=%d end=%s',
            $n, $helo, $auth, defined $from ? $from : '-', scalar @rcpt,
            scalar @refused, $stored, $end));
    };

    $say->('220 relay.example.invalid ESMTP stand-in relay of recipes/msmtp') or return $done->();
    for (;;) {
        my ($ln, $crlf) = $getline->() or last;
        if ($ln =~ /^EHLO\s+(\S+)/i) {
            $helo = $1;
            $say->('250-relay.example.invalid', '250-SIZE 10485760',
                '250-AUTH CRAM-MD5', '250 PIPELINING') or last;
        } elsif ($ln =~ /^HELO\s+(\S+)/i) {
            $helo = $1;
            $say->('250 relay.example.invalid') or last;
        } elsif ($ln =~ /^AUTH\s+CRAM-MD5\s*$/i) {
            $say->('334 ' . encode_base64($CHALLENGE, '')) or last;
            my ($answer) = $getline->() or last;
            my $plain = decode_base64($answer);
            if (defined $plain && $plain eq "$AUTHUSER $DIGEST") {
                $auth = 'ok';
                $say->('235 2.7.0 Authentication successful') or last;
            } else {
                $auth = 'bad';
                $say->('535 5.7.8 Error: authentication failed') or last;
            }
        } elsif ($ln =~ /^AUTH\b/i) {
            $say->('504 5.5.4 Error: unrecognized authentication type') or last;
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

#!/opt/perl/bin/perl
# recipes/monplugins/srv.pl: the stand-in server of the smoke test.
#
#   perl srv.pl <port file> <log file> [seconds]
#
# One process with four listeners, all of them on 127.0.0.1 and on no other
# address, each on a port the system picks. The port file gets one line for
# each ("http 49201"), written as <port file>.tmp first and then renamed, so
# that a reader never finds half of it.
#
#   http    one request for each connection. The path /page-of-the-test.html
#           is answered with "HTTP/1.0 200 OK" and one fixed page. The path
#           /moved-in-the-test.html is answered with "HTTP/1.0 302 Found" and
#           "Location: http://127.0.0.1:<the port of this listener>" with the
#           first path behind it: a client that came through stunnel is sent
#           on to the port without TLS. Every other path is answered with
#           "HTTP/1.0 404 Not Found" and another page. Content-Length is
#           right, and the connection is closed after the answer.
#   banner  a line as soon as the connection is there, "220 stand-in banner
#           ready", then it reads until the client closes.
#   smtp    220, then HELO or EHLO 250 (one line, no extension), NOOP and
#           RSET 250, QUIT 221, everything else 502.
#   ssh     "SSH-2.0-StandIn_1.0", then it reads the client's line and until
#           the client closes. No key exchange: check_ssh asks for none.
#
# Connections are served one after the other; a connection that sends
# nothing for 20 seconds is closed (end=timeout). The log file gets a line
# "LISTEN ..." for each port and one line for each connection when it is
# over (for http before the answer goes out, so that the line is there when
# the client has it):
#
#   CONN <n> http request=[<first line>] host=[<Host>] agent=[<User-Agent>]
#       status=<status> sent=<bytes of the answer> end=<end>
#   CONN <n> banner got=[<what the client sent>] end=<end>
#   CONN <n> smtp helo=[<argument>] quit=<yes|no> end=<end>
#   CONN <n> ssh client=[<the client's line>] end=<end>
#
# with end=done when it went as planned, eof, timeout or error. Bytes that
# are not printable are written as a dot.
#
# The script ends by itself after <seconds> (900 without the argument) with
# the status 3. TERM ends it with the status 0. The recipe stops it with
# TERM, by its process id.
use strict;
use warnings;
use IO::Socket::INET;
use IO::Select;

my ($portfile, $logfile, $limit) = @ARGV;
if (!defined $logfile) {
    die "usage: srv.pl <port file> <log file> [seconds]\n";
}
$limit = 900 if !defined $limit;
$limit =~ /^[1-9][0-9]*$/ or die "srv.pl: the time limit is not a number: $limit\n";

my $WAIT = 20;
my $conns = 0;
my $PATHOK = '/page-of-the-test.html';
my $PATHMOVED = '/moved-in-the-test.html';
my $HTTPPORT = 0;    # set when the listener is there
my $PAGE = "<html><head><title>stand-in</title></head>\n" .
    "<body>The quick brown fox of the smoke test.</body></html>\n";
my $NOPAGE = "<html><body>There is no such page here.</body></html>\n";
my $MOVED = "<html><body>The page has another address.</body></html>\n";

sub logline {
    my ($text) = @_;
    open my $fh, '>>', $logfile or die "srv.pl: $logfile: $!\n";
    print $fh "$text\n";
    close $fh or die "srv.pl: $logfile: $!\n";
}

sub plain {
    my ($text) = @_;
    $text = '' if !defined $text;
    $text =~ s/[\r\n]+$//;
    $text =~ s/[^\x20-\x7e]/./g;
    return substr($text, 0, 200);
}

# more <socket> <reference to the buffer>: reads once, 20 seconds at most.
# Returns "" when bytes came, else how it ended.
sub more {
    my ($s, $buf) = @_;
    my @r = IO::Select->new($s)->can_read($WAIT);
    return 'timeout' if !@r;
    my $n = sysread($s, my $piece, 4096);
    return 'error' if !defined $n;
    return 'eof' if $n == 0;
    $$buf .= $piece;
    return '';
}

# line <socket> <reference to the buffer>: the next line, or undef and how
# it ended.
sub line {
    my ($s, $buf) = @_;
    while ($$buf !~ /\n/) {
        my $end = more($s, $buf);
        return (undef, $end) if $end ne '';
        return (undef, 'error') if length($$buf) > 65536;
    }
    $$buf =~ s/^([^\n]*\n)//;
    return ($1, '');
}

sub put {
    my ($s, $text) = @_;
    while (length $text) {
        my $n = syswrite($s, $text);
        return 0 if !defined $n;
        substr($text, 0, $n) = '';
    }
    return 1;
}

# Reads until the client closes; what it sent goes into the buffer.
sub drain {
    my ($s, $buf) = @_;
    while (1) {
        my $end = more($s, $buf);
        return $end if $end ne '';
        return 'error' if length($$buf) > 65536;
    }
}

sub do_http {
    my ($n, $s) = @_;
    my ($buf, $first, %head, $end) = ('');
    while (1) {
        my $l;
        ($l, $end) = line($s, \$buf);
        last if !defined $l;
        $l =~ s/\r?\n$//;
        if (!defined $first) { $first = $l; next; }
        last if $l eq '';
        $head{lc $1} = $2 if $l =~ /^([^:]+):\s*(.*)$/;
    }
    my ($status, $answer) = ('-', '');
    if ($end eq '') {
        my $path = $first =~ m{^GET (/\S*) HTTP/1\.[01]$} ? $1 : '';
        my ($body, $more) = ($NOPAGE, '');
        $status = '404 Not Found';
        if ($path eq $PATHOK) { ($status, $body) = ('200 OK', $PAGE); }
        elsif ($path eq $PATHMOVED) {
            ($status, $body) = ('302 Found', $MOVED);
            $more = "Location: http://127.0.0.1:$HTTPPORT$PATHOK\r\n";
        }
        $answer = "HTTP/1.0 $status\r\nServer: stand-in\r\n$more" .
            "Content-Type: text/html\r\nContent-Length: " . length($body) .
            "\r\nConnection: close\r\n\r\n$body";
        $end = 'done';
    }
    logline("CONN $n http request=[" . plain($first) . "] host=[" . plain($head{host}) .
        "] agent=[" . plain($head{'user-agent'}) . "] status=" . substr($status, 0, 3) .
        " sent=" . length($answer) . " end=$end");
    put($s, $answer) if $answer ne '';
}

sub do_banner {
    my ($n, $s) = @_;
    my $buf = '';
    my $end = put($s, "220 stand-in banner ready\r\n") ? drain($s, \$buf) : 'error';
    $end = 'done' if $end eq 'eof';
    logline("CONN $n banner got=[" . plain($buf) . "] end=$end");
}

sub do_smtp {
    my ($n, $s) = @_;
    my ($buf, $helo, $quit) = ('', '', 'no');
    my $end = put($s, "220 mail.example.com ESMTP stand-in\r\n") ? '' : 'error';
    while ($end eq '') {
        my ($l, $e) = line($s, \$buf);
        if (!defined $l) { $end = $e; last; }
        $l =~ s/\r?\n$//;
        if ($l =~ /^(?:HELO|EHLO)\s+(.*)$/i) {
            $helo = $1;
            put($s, "250 mail.example.com\r\n");
        }
        elsif ($l =~ /^(?:NOOP|RSET)\b/i) { put($s, "250 2.0.0 Ok\r\n"); }
        elsif ($l =~ /^QUIT\b/i) {
            $quit = 'yes';
            put($s, "221 2.0.0 Bye\r\n");
            $end = 'done';
        }
        else { put($s, "502 5.5.2 Error: command not recognized\r\n"); }
    }
    logline("CONN $n smtp helo=[" . plain($helo) . "] quit=$quit end=$end");
}

sub do_ssh {
    my ($n, $s) = @_;
    my $buf = '';
    my $end = put($s, "SSH-2.0-StandIn_1.0\r\n") ? drain($s, \$buf) : 'error';
    $end = 'done' if $end eq 'eof';
    logline("CONN $n ssh client=[" . plain($buf) . "] end=$end");
}

$SIG{PIPE} = 'IGNORE';
$SIG{ALRM} = sub { logline("END alarm after $limit seconds conns=$conns"); exit 3; };
$SIG{TERM} = sub { logline("END term conns=$conns"); exit 0; };
alarm $limit;

my @kinds = (
    [ 'http',   \&do_http ],
    [ 'banner', \&do_banner ],
    [ 'smtp',   \&do_smtp ],
    [ 'ssh',    \&do_ssh ],
);
my $sel = IO::Select->new;
my (%kind, $ports);
$ports = '';
for my $k (@kinds) {
    my $l = IO::Socket::INET->new(
        LocalAddr => '127.0.0.1',
        LocalPort => 0,
        Proto     => 'tcp',
        Listen    => 5,
        ReuseAddr => 1,
    ) or die "srv.pl: cannot listen on 127.0.0.1: $!\n";
    $kind{fileno $l} = [ $l, @$k ];
    $sel->add($l);
    $HTTPPORT = $l->sockport if $k->[0] eq 'http';
    $ports .= $k->[0] . ' ' . $l->sockport . "\n";
    logline("LISTEN $k->[0] 127.0.0.1 " . $l->sockport);
}
open my $pf, '>', "$portfile.tmp" or die "srv.pl: $portfile.tmp: $!\n";
print $pf $ports;
close $pf or die "srv.pl: $portfile.tmp: $!\n";
rename "$portfile.tmp", $portfile or die "srv.pl: rename $portfile.tmp: $!\n";

while (1) {
    for my $ready ($sel->can_read) {
        my ($l, $name, $serve) = @{ $kind{fileno $ready} };
        my $s = $l->accept or next;
        $s->autoflush(1);
        $conns++;
        $serve->($conns, $s);
        close $s;
    }
}

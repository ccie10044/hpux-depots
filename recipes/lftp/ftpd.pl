#!/opt/perl/bin/perl
# recipes/lftp/ftpd.pl: the FTP server of the smoke test in build.sh.
#
#   perl ftpd.pl <port file> <root directory> <log file> <flag file> <seconds>
#
# It listens on a port of 127.0.0.1 that the system picks and writes the
# port to <port file>. It serves the files under <root directory> and takes
# uploads there. One process: a select loop over the control connections,
# and a data transfer is finished before the next command is read. It runs
# until the recipe stops it by its process id, and ends by itself after
# <seconds>. Passive mode only. No name is looked up, and no connection is
# made from here: the client connects to both ports.
#
# Two logins: "guest" with the word "letmein", and "anonymous" with any.
#
# A file whose name begins with one of these words is served in its own way:
#   again   the first RETR without a REST gets the first half, then the data
#           connection ends and the answer is 426. Later ones get it all.
#   cut     the first half, and then the data and the control connection
#           end. From then on, and until <flag file> exists, a new control
#           connection gets "421" and is closed.
#   slow    1024 bytes a second, for the test that stops a client.
#
# The log has a line for each command, "C<connection> <command>", with the
# word behind PASS replaced by stars, and for each transfer "C<connection>
# SENT|CUT|GOT <bytes> <path>".
use strict;
use warnings;
use Errno qw(EINTR);
use IO::Select;
use IO::Socket::INET;
use POSIX ();
use Time::Local qw(timegm);

my ($portfile, $root, $logfile, $flag, $secs) = @ARGV;
die "usage: ftpd.pl <port file> <root directory> <log file> <flag file> <seconds>\n"
    unless defined $secs && $secs =~ /^[1-9][0-9]*$/;
-d $root or die "ftpd.pl: no directory $root\n";

my %LOGIN = (guest => 'letmein', anonymous => undef, ftp => undef);

$SIG{ALRM} = sub { exit 3 };
$SIG{TERM} = sub { exit 0 };
$SIG{PIPE} = 'IGNORE';
alarm $secs;

my $srv = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0,
    Proto => 'tcp', Listen => 5) or die "ftpd.pl: cannot listen: $!\n";
my $port = $srv->sockport;

open my $log, '>>', $logfile or die "ftpd.pl: $logfile: $!\n";
{ my $o = select $log; $| = 1; select $o; }

open my $pf, '>', "$portfile.tmp" or die "ftpd.pl: $portfile.tmp: $!\n";
print $pf "$port\n";
close $pf or die "ftpd.pl: $portfile.tmp: $!\n";
rename "$portfile.tmp", $portfile or die "ftpd.pl: $portfile: $!\n";

my $sel = IO::Select->new($srv);
my %conn;       # fileno => state of a control connection
my $count = 0;
my $refuse = 0; # set by a "cut" file
my %cut;        # "again" files that were cut once

sub put {
    my ($c, $text) = @_;
    my $data = "$text\r\n";
    while (length $data) {
        my $n = syswrite $c->{sock}, $data;
        if (!defined $n) {
            next if $! == EINTR;
            return;
        }
        substr($data, 0, $n) = '';
    }
}

sub drop {
    my ($c) = @_;
    $sel->remove($c->{sock});
    delete $conn{fileno $c->{sock}};
    close $c->{pasv} if $c->{pasv};
    close $c->{sock};
}

# The path a command names, from the root of the server, without "." and
# "..": it cannot leave the root.
sub path_of {
    my ($c, $arg) = @_;
    $arg = '' if !defined $arg;
    my $p = $arg =~ m{^/} ? $arg : "$c->{cwd}/$arg";
    my @out;
    for my $w (split m{/+}, $p) {
        next if $w eq '' || $w eq '.';
        if ($w eq '..') { pop @out; next }
        push @out, $w;
    }
    return '/' . join('/', @out);
}

sub stamp {
    my @t = gmtime $_[0];
    return sprintf '%04d%02d%02d%02d%02d%02d', $t[5] + 1900, $t[4] + 1, @t[3, 2, 1, 0];
}

sub names_in {
    my ($dir) = @_;
    opendir my $d, $dir or return;
    my @n = sort grep { $_ ne '.' && $_ ne '..' } readdir $d;
    closedir $d;
    return @n;
}

my @MON = qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec);

# One line of LIST, in the form of ls -l. The year stands for a date more
# than 180 days off, the time of the day (UTC) for a later one.
sub list_line {
    my ($full, $name) = @_;
    my @st = stat $full or return '';
    my $dir = -d _;
    my @t = gmtime $st[9];
    my $when = abs(time - $st[9]) > 180 * 86400
        ? sprintf('%5d', $t[5] + 1900) : sprintf('%02d:%02d', @t[2, 1]);
    my $bits = '';
    for my $s (6, 3, 0) {
        my $m = ($st[2] >> $s) & 7;
        $bits .= ($m & 4 ? 'r' : '-') . ($m & 2 ? 'w' : '-') . ($m & 1 ? 'x' : '-');
    }
    return sprintf "%s%s %3d ftp      ftp      %10d %s %2d %s %s\r\n",
        ($dir ? 'd' : '-'), $bits, $st[3], $st[7], $MON[$t[4]], $t[3], $when, $name;
}

sub fact_line {
    my ($full, $name, $type) = @_;
    my @st = stat $full or return '';
    $type = -d _ ? 'dir' : 'file' if !defined $type;
    return sprintf "type=%s;%smodify=%s;UNIX.mode=%04o; %s\r\n", $type,
        ($type eq 'file' ? "size=$st[7];" : ''), stamp($st[9]), $st[2] & 07777, $name;
}

# The data connection: the client has connected, or does so within 30
# seconds, to the port PASV named.
sub data_socket {
    my ($c) = @_;
    my $l = delete $c->{pasv};
    if (!$l) {
        put($c, '425 Use PASV first.');
        return;
    }
    put($c, '150 Here comes the data connection.');
    my $s;
    $s = $l->accept if IO::Select->new($l)->can_read(30);
    close $l;
    if (!$s) {
        put($c, '425 Nobody connected to the data port.');
        return;
    }
    binmode $s;
    return $s;
}

sub send_all {
    my ($s, $data) = @_;
    my $off = 0;
    while ($off < length $data) {
        my $n = syswrite $s, $data, length($data) - $off, $off;
        if (!defined $n) {
            next if $! == EINTR;
            return $off;
        }
        $off += $n;
    }
    return $off;
}

sub send_text {
    my ($c, $text) = @_;
    my $s = data_socket($c) or return;
    my $n = send_all($s, $text);
    close $s;
    put($c, $n == length($text) ? '226 Listing sent.' : '426 The data connection broke.');
}

sub retr {
    my ($c, $path) = @_;
    my $from = $c->{rest};
    $c->{rest} = 0;
    my $full = $root . $path;
    my $h;
    if (-d $full || !open $h, '<', $full) {
        put($c, "550 $path: no such file.");
        return;
    }
    binmode $h;
    local $/;
    my $data = <$h>;
    close $h;
    $data = '' if !defined $data;
    my $size = length $data;
    $data = $from < $size ? substr($data, $from) : '';
    my ($name) = $path =~ m{([^/]*)$};
    my $s = data_socket($c) or return;
    if ($name =~ /^again/ && $from == 0 && !$cut{$path}++) {
        my $n = send_all($s, substr($data, 0, int($size / 2)));
        close $s;
        print $log "C$c->{n} CUT $n $path\n";
        put($c, '426 The data connection was cut.');
        return;
    }
    if ($name =~ /^cut/ && !-e $flag) {
        my $n = send_all($s, substr($data, 0, int($size / 2)));
        close $s;
        print $log "C$c->{n} CUT $n $path\n";
        $refuse = 1;
        drop($c);
        return;
    }
    my $n = 0;
    if ($name =~ /^slow/) {
        while ($n < length $data) {
            my $part = substr $data, $n, 1024;
            my $k = send_all($s, $part);
            $n += $k;
            last if $k < length $part;
            select undef, undef, undef, 1;
        }
    } else {
        $n = send_all($s, $data);
    }
    close $s;
    print $log "C$c->{n} SENT $n $path\n";
    put($c, $n == length($data) ? '226 File sent.' : '426 The data connection broke.');
}

sub stor {
    my ($c, $path) = @_;
    my $at = $c->{rest};
    $c->{rest} = 0;
    my $full = $root . $path;
    my $h;
    if (-d $full || !open $h, ($at && -f $full ? '+<' : '>'), $full) {
        put($c, "553 $path: cannot write.");
        return;
    }
    binmode $h;
    seek $h, $at, 0;
    my $s = data_socket($c);
    if (!$s) {
        close $h;
        return;
    }
    my $n = 0;
    while (1) {
        my $k = sysread $s, my $buf, 32768;
        next if !defined $k && $! == EINTR;
        last if !$k;
        print $h $buf;
        $n += $k;
    }
    close $s;
    close $h;
    print $log "C$c->{n} GOT $n $path\n";
    put($c, '226 File stored.');
}

sub command {
    my ($c, $line) = @_;
    # A client that gives a transfer up sends Telnet's IP and DM first.
    $line =~ s/\xff[\xf0-\xf9]?//g;
    my ($cmd, $arg) = $line =~ /^\s*([A-Za-z]+)(?: (.*))?$/s;
    if (!defined $cmd) {
        put($c, '500 No command.');
        return;
    }
    $cmd = uc $cmd;
    my $shown = $cmd eq 'PASS' ? '****' : $arg;
    print $log "C$c->{n} $cmd", (defined $shown ? " $shown" : ''), "\n";

    if ($cmd eq 'USER') {
        $c->{user} = defined $arg ? $arg : '';
        $c->{in} = 0;
        put($c, '331 And the word, please.');
        return;
    }
    if ($cmd eq 'PASS') {
        my $u = $c->{user};
        if (defined $u && exists $LOGIN{$u} && (!defined $LOGIN{$u} || (defined $arg && $arg eq $LOGIN{$u}))) {
            $c->{in} = 1;
            put($c, "230 Logged in as $u.");
        } else {
            put($c, '530 Wrong password for this user.');
        }
        return;
    }
    if ($cmd eq 'FEAT') {
        put($c, "211-Features:\r\n MDTM\r\n MFMT\r\n SIZE\r\n REST STREAM\r\n TVFS\r\n"
            . " MLST type*;size*;modify*;UNIX.mode*;\r\n211 End");
        return;
    }
    if ($cmd eq 'QUIT') {
        put($c, '221 Goodbye.');
        drop($c);
        return;
    }
    if ($cmd eq 'NOOP' || $cmd eq 'OPTS' || $cmd eq 'TYPE') {
        put($c, '200 Yes.');
        return;
    }
    if ($cmd eq 'SYST') {
        put($c, '215 UNIX Type: L8');
        return;
    }
    if ($cmd eq 'ABOR') {
        put($c, '225 Nothing to abort.');
        return;
    }
    if (!$c->{in}) {
        put($c, '530 Log in first.');
        return;
    }
    my $path = path_of($c, $arg);
    my $full = $root . $path;
    if ($cmd eq 'PWD') {
        put($c, "257 \"$c->{cwd}\" is the current directory");
    } elsif ($cmd eq 'CWD' || $cmd eq 'CDUP') {
        $path = path_of($c, '..') if $cmd eq 'CDUP';
        if (-d "$root$path") {
            $c->{cwd} = $path;
            put($c, "250 Now in $path");
        } else {
            put($c, "550 $path: no such directory.");
        }
    } elsif ($cmd eq 'PASV') {
        close delete $c->{pasv} if $c->{pasv};
        my $l = IO::Socket::INET->new(LocalAddr => '127.0.0.1', LocalPort => 0,
            Proto => 'tcp', Listen => 1);
        if (!$l) {
            put($c, '425 No port.');
            return;
        }
        $c->{pasv} = $l;
        my $p = $l->sockport;
        put($c, sprintf '227 Entering Passive Mode (127,0,0,1,%d,%d)', $p >> 8, $p & 255);
    } elsif ($cmd eq 'REST') {
        if (defined $arg && $arg =~ /^\d+$/) {
            $c->{rest} = $arg;
            put($c, "350 Restarting at $arg.");
        } else {
            put($c, '501 REST needs a number.');
        }
    } elsif ($cmd eq 'SIZE') {
        put($c, -f $full ? '213 ' . (-s _) : "550 $path: no such file.");
    } elsif ($cmd eq 'MDTM') {
        put($c, -f $full ? '213 ' . stamp((stat _)[9]) : "550 $path: no such file.");
    } elsif ($cmd eq 'MFMT') {
        my ($y, $mo, $d, $h, $mi, $s, $name) = (defined $arg ? $arg : '')
            =~ /^(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d) (.+)$/;
        if (defined $name) {
            my $t = timegm($s, $mi, $h, $d, $mo - 1, $y);
            $path = path_of($c, $name);
            put($c, utime($t, $t, "$root$path") ? "213 Modify=$y$mo$d$h$mi$s; $name"
                : "550 $path: no such file.");
        } else {
            put($c, '501 MFMT needs a time and a name.');
        }
    } elsif ($cmd eq 'RETR') {
        retr($c, $path);
    } elsif ($cmd eq 'STOR') {
        stor($c, $path);
    } elsif ($cmd eq 'LIST' || $cmd eq 'NLST' || $cmd eq 'MLSD') {
        my $dir = $path;
        if ($cmd ne 'MLSD' && defined $arg && $arg =~ s/^-\S*\s*//) {
            $dir = path_of($c, $arg);
        }
        my $text = '';
        if (-d "$root$dir") {
            $text .= fact_line("$root$dir", '.', 'cdir') if $cmd eq 'MLSD';
            for my $n (names_in("$root$dir")) {
                $text .= $cmd eq 'NLST' ? "$n\r\n"
                    : $cmd eq 'LIST' ? list_line("$root$dir/$n", $n)
                    : fact_line("$root$dir/$n", $n);
            }
        } elsif (-f "$root$dir" && $cmd eq 'LIST') {
            my ($n) = $dir =~ m{([^/]*)$};
            $text = list_line("$root$dir", $n);
        } else {
            put($c, "550 $dir: no such directory.");
            return;
        }
        send_text($c, $text);
    } elsif ($cmd eq 'MKD') {
        put($c, mkdir("$root$path", 0755) ? "257 \"$path\" made" : "550 $path: not made: $!");
    } elsif ($cmd eq 'RMD') {
        put($c, $path ne '/' && rmdir("$root$path") ? "250 $path removed" : "550 $path: not removed");
    } elsif ($cmd eq 'DELE') {
        put($c, -f $full && unlink($full) ? "250 $path removed" : "550 $path: not removed");
    } elsif ($cmd eq 'SITE' && defined $arg && $arg =~ /^CHMOD ([0-7]{3,4}) (.+)$/i) {
        my ($bits, $name) = ($1, $2);
        $path = path_of($c, $name);
        put($c, chmod(oct($bits) & 0777, "$root$path") ? "200 $path has mode $bits" : "550 $path: no such file.");
    } elsif ($cmd eq 'RNFR') {
        $c->{from} = -e $full ? $path : undef;
        put($c, defined $c->{from} ? '350 To what?' : "550 $path: no such file.");
    } elsif ($cmd eq 'RNTO') {
        my $f = delete $c->{from};
        put($c, defined $f && rename("$root$f", $full) ? '250 Renamed.' : '550 Not renamed.');
    } else {
        put($c, "502 $cmd is not known here.");
    }
}

while (1) {
    for my $s ($sel->can_read(5)) {
        if ($s == $srv) {
            my $n = $srv->accept or next;
            binmode $n;
            $count++;
            my $c = { sock => $n, n => $count, cwd => '/', rest => 0, in => 0, buf => '' };
            if ($refuse && !-e $flag) {
                print $log "C$count REFUSED\n";
                put($c, '421 Closed for the moment.');
                close $n;
                next;
            }
            print $log "C$count CONNECT\n";
            $conn{fileno $n} = $c;
            $sel->add($n);
            put($c, '220 The stand-in FTP server of recipes/lftp');
            next;
        }
        my $c = $conn{fileno $s} or next;
        my $k = sysread $s, $c->{buf}, 4096, length $c->{buf};
        next if !defined $k && $! == EINTR;
        if (!$k || length $c->{buf} > 65536) {
            drop($c);
            next;
        }
        # A command may drop the connection; the rest of the lines goes then.
        while (defined fileno($s) && $c->{buf} =~ s/^([^\n]*?)\r?\n//) {
            command($c, $1);
        }
    }
}

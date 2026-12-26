#!/opt/perl/bin/perl
# recipes/parallel/probe.pl <scratch directory> <bash>
# One line "name=answer" for each thing GNU Parallel 20261122 takes for
# granted about the host and the perl, and lines "info ..." with what the
# commands it asks print here. build.sh compares the first kind and only
# prints the second. Line numbers are those of the release's src/parallel.
use strict;
use warnings;
use Config;
use POSIX ();
my ($dir, $bash) = @ARGV;
defined $bash or die "usage: probe.pl <directory> <bash>\n";
$| = 1;

print "perl-version=$]\n";
print "perl-5.10-or-later=", ($] >= 5.010 ? 'yes' : 'no'), "\n";
# parcat, --shard and --bin need threads (parcat: "use threads", "use
# Thread::Queue"; parcat_script(), line 668).
print "threads=", (eval { require threads; 1 } ? 'yes' : 'no'), "\n";

# The modules it loads for every run, and those it asks for in an eval and
# cannot do without for what the smoke test does.
my @missing;
for my $m (qw(IPC::Open3 POSIX Symbol File::Temp File::Path Getopt::Long
              File::Basename Fcntl IO::Select Cwd File::Spec FileHandle
              Text::ParseWords Time::HiRes MIME::Base64 Encode B Storable
              Data::Dumper Carp)) {
    push @missing, $m if !eval "require $m; 1";
}
print "modules=", (@missing ? "missing: @missing" : 'ok'), "\n";
# Modules only some options need (--csv; --sqlmaster and --sqlworker;
# --bar and --latestline with wide characters).
for my $m (qw(Text::CSV DBI Text::CharWidth)) {
    print "info module $m: ", (eval "require $m; 1" ? 'there' : 'not there'), "\n";
}

# qqx() (line 7238) empties %ENV with "local %ENV" for one command and
# counts on perl to give everything back. This perl has no unsetenv().
sub marks {
    my $o = `/usr/bin/env`;
    my $n = 0;
    $n++ while $o =~ /^PROBE_MARK_[AB]=value [ab]$/mg;
    return $n;
}
$ENV{PROBE_MARK_A} = 'value a';
$ENV{PROBE_MARK_B} = 'value b';
my $before = marks();
my $inside;
{
    my %env;
    @env{qw(PATH HOME SSHPASS)} = @ENV{qw(PATH HOME SSHPASS)};
    local %ENV;
    no warnings 'uninitialized';
    %ENV = %env;
    $inside = marks();
}
my $after = marks();
print "env-before-inside-after=$before,$inside,$after\n";

# The process table (line 7756): the header names COMMAND, and the second
# and third column of a line are the process and its parent.
my @ps = `ps -ef`;
print "info ps -ef, first line: $ps[0]" if @ps;
print "ps-header=", (@ps && $ps[0] =~ /^(.*)CO?MM?A?N?D/ ? 'yes' : 'no'), "\n";
my ($me) = grep { my @f = split; @f > 2 && $f[1] eq $$ && $f[2] eq getppid() } @ps;
print "info ps -ef, this process: $me" if defined $me;
print "ps-pid-and-parent=", (defined $me ? 'yes' : 'no'), "\n";

# hostname (line 7583) becomes the name of a directory under ~/.parallel.
my $hn = `hostname`;
chomp $hn;
print "hostname=", ($hn =~ /^[-._A-Za-z0-9]+$/ ? 'ok' : "[$hn]"), "\n";

# A job is made the leader of a process group with setpgrp() without
# arguments, and stopped with a signal to the negative number.
my $pid = fork();
defined $pid or die "fork: $!\n";
if ($pid == 0) {
    eval { setpgrp };
    { no warnings 'exec'; exec '/usr/bin/sleep', '60'; }
    POSIX::_exit(99);
}
my $grp = -1;
for (1 .. 50) {
    $grp = getpgrp($pid);
    last if $grp == $pid;
    select(undef, undef, undef, 0.1);
}
kill 'TERM', ($grp == $pid ? -$pid : $pid);
waitpid($pid, 0);
print "job-group=", ($grp == $pid && ($? & 127) == 15 ? 'ok' : "group $grp of $pid, status $?"), "\n";

# A semaphore is a file whose number of links is counted (line 16839 on),
# under a lock taken with flock().
my $f = "$dir/semaphore-link-probe-file";
my $g = "$dir/semaphore-link-probe-second";
open my $h, '>', $f or die "$f: $!\n";
my $l = link($f, $g) ? (stat $f)[3] : "link: $!";
print "links=$l\n";
use Fcntl qw(:DEFAULT :flock);
print "flock=", (flock($h, LOCK_EX | LOCK_NB) ? 'ok' : "$!"), "\n";
close $h;
unlink $g, $f;

# parsort joins its sorts with bash's <( ).
my $two = `$bash -c 'cat <(echo one) <(echo two)' 2>&1`;
$two =~ s/\s+/ /g;
print "bash-process-substitution=[$two]\n";

# What the commands print that Parallel asks for processors (line 10096),
# memory (8717), swapping (8911 on), load (9092 on) and the screen (5312 on).
sub info {
    my ($what, $cmd, $max) = @_;
    my @o = `( $cmd ) </dev/null 2>&1`;
    my $st = $?;
    @o = @o[0 .. $max - 1] if @o > $max;
    print "info $what, wait status $st\n";
    for (@o) { chomp; print "info   |$_|\n"; }
}
print "info mpsched is ", (-x '/usr/bin/mpsched' ? 'there' : 'not there'), "\n";
info('/usr/bin/mpsched -s', '/usr/bin/mpsched -s', 12);
info('vmstat 1 1', 'vmstat 1 1', 6);
info('vmstat 1 2 | tail -n1', 'vmstat 1 2 | tail -n1', 3);
info('/usr/sbin/swapinfo -tam', '/usr/sbin/swapinfo -tam', 8);
info('ps -el, head', 'ps -el | head -4', 4);
info('uptime', 'uptime', 1);
info('tput lines cols', 'TERM=vt100 tput lines cols', 3);
info('tail -n1', '(echo a; echo b) | tail -n1', 3);
print "info open files: soft limit ", POSIX::sysconf(&POSIX::_SC_OPEN_MAX), "\n";
print "info largest argument list: ", POSIX::sysconf(&POSIX::_SC_ARG_MAX), "\n";
# In pages of 4 KB or in KB? pstat's own number, in KB, is on the line
# "Memory:" of top; the fifth number of vmstat's line is what --memfree
# takes for KB.
my $top = "$dir/top-output-of-the-probe";
system("TERM=vt100 /usr/bin/top -d 1 -n 1 -f $top </dev/null >/dev/null 2>&1");
if (open my $t, '<', $top) {
    while (<$t>) { print "info top: $_" if /^Memory/; }
    close $t;
    unlink $top;
} else {
    print "info top wrote no file\n";
}
print "probe=done\n";

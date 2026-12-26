#!/opt/perl/bin/perl
# recipes/autoconf/probe.pl: what the recipe of Autoconf 2.73 assumes about
# the perl and the two m4 programs of the build host, one line for each
# assumption. The recipe reads the lines and stops at one that is not the
# line it expects, before configure and make.
#
#   perl probe.pl <directory> <GNU m4> <the other m4>
#
# <directory> is a directory of the test, on the file system the test runs
# on (/build/tmp). The lock is taken on a file in it, and the file is
# removed again by its name.
#
# Lines that begin with "info " are not compared: they are answers the
# first run was written without, printed where the log of the run has them.
use strict;
use warnings;
use Config;

@ARGV == 3 or die "usage: probe.pl <directory> <GNU m4> <the other m4>\n";
my ($dir, $gm4, $hpm4) = @ARGV;
-d $dir or die "probe.pl: no directory $dir\n";

# 1. The perl. configure asks for 5.006; the scripts say "use 5.006" and
#    "use warnings FATAL => 'all'".
print "info perl $Config{version} $Config{archname}\n";
print "perl-5.006-or-later=", ($] >= 5.006 ? "yes" : "no"), "\n";

# 2. The modules the seven programs and lib/Autom4te/*.pm load, all of them
#    part of perl. Time::HiRes is asked for inside an eval there (file
#    times with fractions) and threads is never loaded ($perl_threads is 0
#    in Autom4te/Config.pm), so those two are only reported.
my @missing;
for my $m (qw(Carp Class::Struct Cwd Data::Dumper Errno Exporter Fcntl
    File::Basename File::Compare File::Copy File::Find File::Spec
    File::stat File::Temp Getopt::Long IO::File POSIX Text::ParseWords)) {
    (my $f = "$m.pm") =~ s{::}{/}g;
    push @missing, $m if !eval { require $f; 1 };
}
print "modules=", (@missing ? "missing:" . join(",", @missing) : "ok"), "\n";
print "info Time::HiRes ", (eval { require Time::HiRes; 1 } ? "loads" : "does not load"), "\n";
print "info usethreads ", (defined $Config{usethreads} ? $Config{usethreads} : "undef"), "\n";

# 3. The lock. autom4te opens <cache>/requests for reading and writing and
#    calls flock(LOCK_EX) on it when configure found that this perl has a
#    flock. This libc has no flock(); perl then makes one from fcntl() or
#    lockf(), or has none and dies in the call. The line says which, and
#    whether the lock is given on this file system.
print "info d_flock ", (defined $Config{d_flock} ? $Config{d_flock} : "undef"),
    " d_fcntl_can_lock ", (defined $Config{d_fcntl_can_lock} ? $Config{d_fcntl_can_lock} : "undef"),
    " d_lockf ", (defined $Config{d_lockf} ? $Config{d_lockf} : "undef"), "\n";
require Fcntl;
my $lockfile = "$dir/probe-lock-file-autoconf";
my $lock;
if (sysopen(my $fh, $lockfile, Fcntl::O_RDWR() | Fcntl::O_CREAT(), 0644)) {
    my $r = eval { flock($fh, Fcntl::LOCK_EX()) };
    if ($@) {
        $lock = $@ =~ /unimplemented/ ? "unimplemented" : "died";
        print "info flock died: $@";
    } elsif ($r) {
        $lock = "works";
        flock($fh, Fcntl::LOCK_UN());
    } else {
        $lock = "fails";
        print "info flock failed: $!\n";
    }
    close $fh;
    unlink $lockfile or print "info unlink $lockfile: $!\n";
} else {
    $lock = "no-file";
    print "info open $lockfile: $!\n";
}
print "flock=$lock\n";

# 4. The temporary directory. autom4te, autoupdate and autoscan make one
#    with File::Temp under File::Spec->tmpdir, which is TMPDIR when that is
#    a directory that can be written, and /tmp otherwise.
require File::Spec;
require File::Temp;
my $tmp = File::Spec->tmpdir;
print "tmpdir-is-TMPDIR=", (defined $ENV{TMPDIR} && $tmp eq $ENV{TMPDIR} ? "yes" : "no:$tmp"), "\n";
my $made = eval { File::Temp::tempdir("probXXXXXX", DIR => $tmp) };
if (defined $made && -d $made) {
    print "tempdir=", (rmdir($made) ? "ok" : "left:$made"), "\n";
} else {
    print "tempdir=failed\n";
}

# 5. The two m4 programs. autom4te asks its m4 for --help and looks for
#    "reload-state" there; configure of Autoconf wants -F, --trace and
#    --debug from it, which it tests itself. HP's /usr/bin/m4 must not be
#    taken for a GNU m4 by anything: it has no --version, and what it says
#    to that is printed.
my $v = `$gm4 --version 2>&1 < /dev/null`;
$v = '' if !defined $v;
my ($first) = split /\n/, $v;
print "gm4-version=", (defined $first ? $first : ""), "\n";
my $h = `$gm4 --help 2>&1 < /dev/null`;
$h = '' if !defined $h;
print "gm4-reload-state=", ($h =~ /reload-state/ ? "yes" : "no"), "\n";
print "gm4-gnu-option=", ($h =~ /--gnu\b/ ? "yes" : "no"), "\n";
print "info gm4 has --debugfile: ", ($h =~ /--debugfile/ ? "yes" : "no"),
    ", --error-output: ", ($h =~ /--error-output/ ? "yes" : "no"), "\n";
if (-x $hpm4) {
    my $o = `$hpm4 --version 2>&1 < /dev/null`;
    $o = '' if !defined $o;
    my $st = $? >> 8;
    print "other-m4-is-gnu=", ($o =~ /GNU M4/ ? "yes" : "no"), "\n";
    my ($l) = split /\n/, $o;
    print "info $hpm4 --version: status $st, first line: ", (defined $l ? $l : ""), "\n";
} else {
    print "other-m4-is-gnu=absent\n";
}

# 6. The shell. A script made by M4sh (every configure script) tests the
#    shell it was started with and looks for another one when a test
#    fails (lib/m4sugar/m4sh.m4, _AS_DETECT_BETTER_SHELL). Three tests are
#    required: shell functions, a $( ) inside a $( ), and "test -x /". Two
#    are suggested: $LINENO counts the lines of the script, and $(( ))
#    adds. These are the five, asked of /usr/bin/sh from a script file,
#    as the generated script asks them of the shell that runs it. Only
#    reported: test 3 of the recipe reads from config.log which shell the
#    generated script ended up with, and that is the answer that counts.
my $shfile = "$dir/probe-shell-test-file.sh";
if (open my $sh, '>', $shfile) {
    print $sh <<'EOT';
as_fn_return () { (exit $1); }
as_fn_success () { as_fn_return 0; }
as_fn_failure () { as_fn_return 1; }
as_fn_success || { echo "functions: fails"; exit 0; }
as_fn_failure && { echo "functions: fails"; exit 0; }
echo "functions: passes"
blah=$(echo $(echo blah))
if test x"$blah" = xblah; then echo "nested command substitution: passes"; else echo "nested command substitution: fails"; fi
if test -x /; then echo "test -x /: passes"; else echo "test -x /: fails"; fi
as_lineno_1=$LINENO
as_lineno_2=$LINENO
if test "x$as_lineno_1" != "x$as_lineno_2" && test "x`expr $as_lineno_1 + 1`" = "x$as_lineno_2"; then echo "LINENO: passes"; else echo "LINENO: fails ($as_lineno_1, $as_lineno_2)"; fi
if (eval 'test $(( 1 + 1 )) = 2') 2> /dev/null; then echo "arithmetic: passes"; else echo "arithmetic: fails"; fi
EOT
    close $sh;
    my $o = `/usr/bin/sh $shfile 2>&1 < /dev/null`;
    $o = '' if !defined $o;
    print "info /usr/bin/sh, $_\n" for split /\n/, $o;
    unlink $shfile or print "info unlink $shfile: $!\n";
} else {
    print "info open $shfile: $!\n";
}
print "probe=done\n";
exit 0;

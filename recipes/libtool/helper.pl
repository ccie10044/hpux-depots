#!/opt/perl/bin/perl
# recipes/libtool/helper.pl: the small readers of recipes/libtool/build.sh,
# in one file so that none of them is a quoted one-liner in HP's sh.
#
#   perl helper.pl ls <directory>
#       the names in the directory, without . and .., one on a line, in
#       byte order. Status 2 when the directory cannot be read.
#
#   perl helper.pl names <directory>
#   perl helper.pl count <directory>
#       the same names on one line with one blank between them, and how
#       many there are.
#
#   perl helper.pl mode <file>
#       the permission bits of the file (of what a link points at), octal.
#
#   perl helper.pl link <file>
#       what the symbolic link points at. Status 2 when it is no link.
#
#   perl helper.pl loadlist <file>
#       <file> is what "odump -sllibloadlist <program>" printed. Prints
#       the last word of every line that begins with blanks and a number
#       above 0: the libraries the loader maps for the program, as the
#       other recipes read them with grep -E '^ +[1-9][0-9]* '.
#
#   perl helper.pl lavar <file> <name>
#       the value of name='value' or name=value in a .la or .lo file of
#       libtool, or of an assignment in libtoolize (those are indented),
#       first assignment. Status 3 when the file has none.
#
#   perl helper.pl cfgget <file> <NAME>
#       <file> is what "libtool --config" printed, or config.log. The
#       value of the first NAME="value" or NAME=value line. Status 3 when
#       the name is not there.
#
#   perl helper.pl cfgtag <file> <tag> <NAME>
#       the same inside the section "# ### BEGIN LIBTOOL TAG CONFIG: <tag>"
#       of what "libtool --tag=<tag> --config" printed. Status 3 when the
#       section or the name is not there.
#
#   perl helper.pl cfgcheck <file>
#       the tools the installed libtool will start. For each of LTCC, CC,
#       LD, NM, AR, RANLIB, STRIP, SED, GREP, EGREP, FGREP, SHELL, FILECMD,
#       MAGIC_CMD and file_magic_cmd: the first word of the value has to
#       be a full path to a file that exists and can be executed, and it
#       must not be under /build. Every assignment of the names is checked
#       (a tag section repeats CC and LD). A name that is not in the file
#       at all is a failure, the three file names apart: they may be ":"
#       or empty on a host without a file program, and file_magic_cmd may
#       be a reference to one of the others ($MAGIC_CMD). The other tool names
#       (OBJDUMP, DLLTOOL, MANIFEST_TOOL and those of other systems) are
#       printed with their values and not judged: "false" and ":" are what
#       configure writes when the host has no such tool, and libtool does
#       not start them on HP-UX. A line of the file that names /build/ is
#       a failure wherever it is. Status 1 when something failed.
#
#   perl helper.pl lines <file>
#       the number of lines of the file.
use strict;
use warnings;

my $cmd = shift @ARGV;
defined $cmd or die "usage: helper.pl ls|names|count|mode|link|loadlist|lavar|cfgget|cfgtag|cfgcheck|lines ...\n";

sub slurp {
    my ($f) = @_;
    open my $h, '<', $f or die "helper.pl: $f: $!\n";
    my @l = <$h>;
    close $h;
    return @l;
}

# unquote <text>: what the shell would make of one value of a libtool
# script: "..." with \" \\ \$ \` inside, '...' as it is, or a bare word.
sub unquote {
    my ($v) = @_;
    $v =~ s/\s+\z//;
    if ($v =~ /^"(.*)"\z/s) {
        $v = $1;
        $v =~ s/\\(["\\\$`])/$1/g;
    } elsif ($v =~ /^'(.*)'\z/s) {
        $v = $1;
    }
    return $v;
}

if ($cmd eq 'ls') {
    @ARGV == 1 or die "usage: helper.pl ls <directory>\n";
    opendir my $d, $ARGV[0] or do { print STDERR "helper.pl: $ARGV[0]: $!\n"; exit 2 };
    my @n = sort grep { $_ ne '.' && $_ ne '..' } readdir $d;
    closedir $d;
    print "$_\n" for @n;
    exit 0;
}

if ($cmd eq 'names' || $cmd eq 'count') {
    @ARGV == 1 or die "usage: helper.pl $cmd <directory>\n";
    opendir my $d, $ARGV[0] or do { print STDERR "helper.pl: $ARGV[0]: $!\n"; exit 2 };
    my @n = sort grep { $_ ne '.' && $_ ne '..' } readdir $d;
    closedir $d;
    print(($cmd eq 'count' ? scalar(@n) : join(' ', @n)), "\n");
    exit 0;
}

if ($cmd eq 'mode') {
    @ARGV == 1 or die "usage: helper.pl mode <file>\n";
    my @s = stat $ARGV[0] or do { print STDERR "helper.pl: $ARGV[0]: $!\n"; exit 2 };
    printf "%o\n", $s[2] & 07777;
    exit 0;
}

if ($cmd eq 'link') {
    @ARGV == 1 or die "usage: helper.pl link <file>\n";
    my $t = readlink $ARGV[0];
    defined $t or do { print STDERR "helper.pl: $ARGV[0] is not a symbolic link\n"; exit 2 };
    print "$t\n";
    exit 0;
}

if ($cmd eq 'loadlist') {
    @ARGV == 1 or die "usage: helper.pl loadlist <file>\n";
    for (slurp($ARGV[0])) {
        next unless /^\s+[1-9][0-9]*\s/;
        my @w = split ' ', $_;
        print "$w[-1]\n";
    }
    exit 0;
}

if ($cmd eq 'lavar' || $cmd eq 'cfgget') {
    @ARGV == 2 or die "usage: helper.pl $cmd <file> <name>\n";
    my ($f, $name) = @ARGV;
    for (slurp($f)) {
        next unless /^[ \t]*\Q$name\E=(.*)$/;
        print unquote($1), "\n";
        exit 0;
    }
    exit 3;
}

if ($cmd eq 'cfgtag') {
    @ARGV == 3 or die "usage: helper.pl cfgtag <file> <tag> <NAME>\n";
    my ($f, $tag, $name) = @ARGV;
    my $in = 0;
    for (slurp($f)) {
        if (/^# ### BEGIN LIBTOOL TAG CONFIG: \Q$tag\E\s*$/) { $in = 1; next }
        if (/^# ### END LIBTOOL TAG CONFIG: \Q$tag\E\s*$/) { last }
        next unless $in && /^\Q$name\E=(.*)$/;
        print unquote($1), "\n";
        exit 0;
    }
    exit 3;
}

if ($cmd eq 'lines') {
    @ARGV == 1 or die "usage: helper.pl lines <file>\n";
    my @l = slurp($ARGV[0]);
    print scalar(@l), "\n";
    exit 0;
}

if ($cmd eq 'cfgcheck') {
    @ARGV == 1 or die "usage: helper.pl cfgcheck <file>\n";
    my @l = slurp($ARGV[0]);
    my @must = qw(LTCC CC LD NM AR RANLIB STRIP SED GREP EGREP FGREP SHELL);
    my @may = qw(FILECMD MAGIC_CMD file_magic_cmd);
    my @told = qw(OBJDUMP DLLTOOL MANIFEST_TOOL DSYMUTIL NMEDIT LIPO OTOOL OTOOL64 LN_S ECHO);
    my %seen;
    my $bad = 0;
    my $n = 0;
    for my $line (@l) {
        $n++;
        if ($line !~ /^\s*#/ && index($line, '/build/') >= 0) {
            print "cfgcheck: line $n names /build/: $line";
            $bad = 1;
        }
        next unless $line =~ /^([A-Za-z_][A-Za-z0-9_]*)=(.*)$/;
        my ($name, $val) = ($1, unquote($2));
        if (grep { $_ eq $name } @told) {
            print "cfgcheck: $name=[$val] (not judged)\n";
            next;
        }
        my $must = grep { $_ eq $name } @must;
        my $may = grep { $_ eq $name } @may;
        next unless $must || $may;
        $seen{$name}++;
        my ($first) = split ' ', $val;
        $first = '' if !defined $first;
        if ($may && ($first eq '' || $first eq ':')) {
            print "cfgcheck: $name=[$val] (no such tool recorded)\n";
            next;
        }
        if ($may && $first =~ /^\$/) {
            print "cfgcheck: $name=[$val] (another value of this list)\n";
            next;
        }
        my $why = '';
        if ($first !~ m{^/}) {
            $why = 'not a full path';
        } elsif ($first =~ m{^/build/}) {
            $why = 'under /build';
        } elsif (!-f $first) {
            $why = 'no such file';
        } elsif (!-x $first) {
            $why = 'not executable';
        }
        if ($why ne '') {
            print "cfgcheck: $name=[$val]: FAIL, $why\n";
            $bad = 1;
        } else {
            print "cfgcheck: $name=[$val]: ok\n";
        }
    }
    for my $name (@must) {
        next if $seen{$name};
        print "cfgcheck: $name is not in the file: FAIL\n";
        $bad = 1;
    }
    exit($bad ? 1 : 0);
}

die "helper.pl: no command $cmd\n";

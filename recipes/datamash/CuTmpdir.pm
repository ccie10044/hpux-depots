package CuTmpdir;
# recipes/datamash/CuTmpdir.pm: stands in for tests/CuTmpdir.pm of GNU
# datamash 1.9 when recipes/datamash/check.sh runs the suite. Upstream's
# makes a directory with File::Temp and CLEANUP => 1, which removes it with
# everything below it. This one makes a directory in the current one, goes
# into it, and at the end removes the plain files in it by name, then the
# directory. Whatever else is found is left where it is, with a message.
#
# The use is upstream's: "use CuTmpdir qw(datamash);".
use strict;
use warnings;
use Cwd ();

our $ME = $0 || "<???>";
my ($dir, $owner);

sub leave {
    return if !defined $dir || $$ != $owner;
    my $d = $dir;
    undef $dir;
    if (!chdir "$d/..") {
        warn "$ME: chdir $d/..: $!\n";
        return;
    }
    if (opendir my $h, $d) {
        for my $f (grep { $_ ne '.' && $_ ne '..' } readdir $h) {
            next if -d "$d/$f" && !-l "$d/$f";
            unlink "$d/$f" or warn "$ME: unlink $d/$f: $!\n";
        }
        closedir $h;
    }
    rmdir $d or warn "$ME: left $d: $!\n";
    return;
}

sub import {
    my $prefix = $_[1];
    defined $prefix && $prefix =~ /^[A-Za-z0-9_-]+$/
        or die "$ME: CuTmpdir wants a plain name\n";
    my $d = Cwd::getcwd() . "/$prefix.tmp-$$";
    mkdir $d, 0700 or die "$ME: mkdir $d: $!\n";
    ($dir, $owner) = ($d, $$);
    for my $s (qw(INT TERM HUP)) {
        $SIG{$s} = sub { leave(); $SIG{$s} = 'DEFAULT'; kill $s, $$; };
    }
    chdir $d or die "$ME: chdir $d: $!\n";
    return;
}

END {
    my $status = $?;
    leave();
    $? = $status;
}

1;

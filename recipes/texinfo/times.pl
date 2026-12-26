#!/opt/perl/bin/perl
# recipes/texinfo/times.pl: would "make" make a shipped file of Texinfo 7.3
# again? One line for each file, before configure runs.
#
#   perl times.pl <source directory>
#
# The archive has files that its Makefiles can write again, each with a
# program this host does not have or this build must not start:
#
#   man/*.1                    help2man (not on the host), and for
#                              pod2texi.1 pod2man, which IS on the host,
#                              in /opt/perl/bin: the "missing" script would
#                              find it and write another page
#   texindex/texindex.awk      gawk and the jrtangle script, from ti.twjr
#   po_document/<ll>.gmo       msgmerge and msgfmt (not on the host), from
#                              <ll>.po; tta/Makefile.docstr copies each .gmo
#                              into tta/LocaleData at every build, NLS or not
#   doc/version*.texi          mdate-sh, through the stamp files
#   doc/html_default_commands_args.texi   a perl script of the release
#   tta/perl/Texinfo/*.pm      four generated modules, by perl scripts of
#                              the release under tta/maintain
#   configure, Makefile.in,    autoconf, automake, aclocal and autoheader
#   aclocal.m4, config.h.in    through "missing" (depots of this
#                              repository, not on the PATH of the build);
#                              every Makefile.in of the archive is looked at
#   tta/Makefile.docstr        a makefile that tta/Makefile includes, from
#                              a shell script of the maintainers
#
# make writes a file again when one of the files it depends on is newer.
# GNU make counts an equal time as up to date, and so does this script.
# In the archive of 7.3 ten pairs have the same second (read on the
# workstation, in an unpacked copy): man/pod2texi.1 and
# Pod-Simple-Texinfo/pod2texi.pl (2026-03-01 17:03:26 UTC), the three
# version files and their stamp files, and the .gmo and .po of eo, fi, hu,
# it, ka and nl. Those are up to date by no margin at all, and each gets a
# line that says "equal".
#
# Output: "remake <file>=no" or "remake <file>=yes", after a line
# "info: ..." for each pair that decides a "yes" or is equal. Then
# "clock-behind-archive=no|yes" (a clock behind the newest file of the
# archive makes every file "from the future" for make) and "times=done".
# The exit status is 0 when the script ran to its end; the caller reads
# the lines.
use strict;
use warnings;
use File::Find;

my ($src) = @ARGV;
defined $src && -d $src or die "usage: times.pl <source directory>\n";

my @langs = qw(ca cs de eo es fi fr hr hu it ka nb nl pl pt pt_BR ro sk sr sv uk);
my @rules = (
    [ 'man/info.1', 'info/info.c', 'man/ginfo.h2m', 'configure.ac' ],
    [ 'man/install-info.1', 'install-info/install-info.c', 'configure.ac' ],
    [ 'man/makeinfo.1', 'tta/perl/texi2any.pl', 'configure.ac' ],
    [ 'man/texindex.1', 'texindex/ti.twjr', 'configure.ac' ],
    [ 'man/texi2dvi.1', 'util/texi2dvi', 'configure.ac' ],
    [ 'man/pod2texi.1', 'Pod-Simple-Texinfo/pod2texi.pl' ],
    [ 'texindex/texindex.awk', 'texindex/ti.twjr' ],
    [ 'doc/stamp-vti', 'doc/texinfo.texi', 'configure' ],
    [ 'doc/version.texi', 'doc/stamp-vti' ],
    [ 'doc/stamp-1', 'doc/info-stnd.texi', 'configure' ],
    [ 'doc/version-stnd.texi', 'doc/stamp-1' ],
    [ 'doc/stamp-2', 'doc/texi2any_api.texi', 'configure' ],
    [ 'doc/version-texi2any_api.texi', 'doc/stamp-2' ],
    [ 'doc/html_default_commands_args.texi', 'tta/perl/Texinfo/Convert/HTML.pm',
      'tta/perl/Texinfo/Commands.pm', 'doc/generate_html_doc_texi.pl' ],
    [ 'tta/perl/Texinfo/Commands.pm', 'tta/data/command_data.txt',
      'tta/maintain/regenerate_commands_perl_info.pl' ],
    [ 'tta/perl/Texinfo/Options.pm', 'tta/data/converters_defaults.txt',
      'tta/data/options_data.txt', 'tta/maintain/regenerate_perl_options_info.pl' ],
    [ 'tta/perl/Texinfo/HTMLData.pm', 'tta/data/default_direction_strings.csv',
      'tta/data/default_special_unit_info.csv', 'tta/data/html_style_commands_element.csv',
      'tta/maintain/generate_code_convert_data.pl' ],
    [ 'tta/perl/Texinfo/HTMLDataCSS.pm', 'tta/data/default_css_element_class_styles.csv',
      'tta/maintain/generate_css_data.pl' ],
    [ 'aclocal.m4', 'configure.ac' ],
    [ 'configure', 'configure.ac', 'aclocal.m4' ],
    [ 'config.h.in', 'configure.ac', 'aclocal.m4' ],
    [ 'tta/aclocal.m4', 'tta/configure.ac' ],
    [ 'tta/configure', 'tta/configure.ac', 'tta/aclocal.m4' ],
    [ 'tta/config.h.in', 'tta/configure.ac', 'tta/aclocal.m4' ],
    [ 'tta/Makefile.docstr', 'tta/maintain/regenerate_docstr.sh', 'po_document/LINGUAS' ],
    map({ [ "po_document/$_.gmo", "po_document/$_.po" ] } @langs),
);
# Every Makefile.in against its Makefile.am and the configure.ac and
# aclocal.m4 of its tree (tta has its own; so has tta/perl/CheckXS, which
# no make of this build enters).
my @ams;
find({ no_chdir => 1, wanted => sub { push @ams, $_ if m{/Makefile\.am$} } }, $src);
for my $am (sort @ams) {
    (my $dir = substr($am, length($src) + 1)) =~ s{/?Makefile\.am$}{};
    next if $dir =~ m{^tta/perl/CheckXS(?:/|$)};
    my $top = $dir =~ m{^tta(?:/|$)} ? 'tta/' : '';
    my $d = $dir eq '' ? '' : "$dir/";
    push @rules, [ "${d}Makefile.in", "${d}Makefile.am", "${top}configure.ac", "${top}aclocal.m4" ];
}

my $newest = 0;
for my $r (@rules) {
    my ($target, @deps) = @$r;
    my @t = stat "$src/$target";
    if (!@t) {
        print "info: no $target in the archive\n";
        print "remake $target=yes\n";
        next;
    }
    my $again = 'no';
    for my $d (@deps) {
        my @s = stat "$src/$d";
        if (!@s) {
            print "info: $target depends on $d, which is not in the archive\n";
            $again = 'yes';
            next;
        }
        $newest = $s[9] if $s[9] > $newest;
        if ($s[9] > $t[9]) {
            print "info: $d (", scalar(gmtime $s[9]), ") is newer than $target (", scalar(gmtime $t[9]), ")\n";
            $again = 'yes';
        } elsif ($s[9] == $t[9]) {
            print "info: $d and $target have the same time, ", scalar(gmtime $t[9]), ": equal, and up to date for make\n";
        }
    }
    $newest = $t[9] if $t[9] > $newest;
    print "remake $target=$again\n";
}
my $now = time;
if ($now < $newest) {
    print "info: the clock says ", scalar(gmtime $now), " and the newest file read is of ", scalar(gmtime $newest), "\n";
    print "clock-behind-archive=yes\n";
} else {
    print "clock-behind-archive=no\n";
}
print "times=done\n";
exit 0;

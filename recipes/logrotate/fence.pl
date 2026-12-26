#!/opt/perl/bin/perl
# recipes/logrotate/fence.pl: the fence of the smoke test.
#
#   perl fence.pl <scratch directory> <configuration file>
#
# build.sh calls this before every logrotate it starts. The exit status is 0
# only when the configuration file can name nothing outside the scratch
# directory:
#   - the scratch directory is one directory under /build/tmp, and the
#     configuration file is a file in it;
#   - every word with a slash in it, quotes taken off, is a path that
#     begins with "<scratch directory>/", has no "." or ".." component and
#     consists of letters, digits, ".", "_" and "-". The last component
#     alone may hold "?": glob() does not match a "/" with it, so the
#     pattern stays in the directory it names;
#   - no other wildcard, no tilde, no backslash, no backquote, no
#     parenthesis and none of ; & | < > anywhere, so a script line is one
#     command and cannot send its output elsewhere;
#   - the first word of a line is such a path (a log name, or the one
#     script of the scratch directory), a brace, or one of the directives
#     listed below. "include", "olddir", "mail", "su", "compresscmd",
#     "prerotate", "firstaction", "lastaction", "preremove", "tabooext" and
#     "shred" are not among them.
# Each offending line is printed with its number.
use strict;
use warnings;

my ($dir, $conf) = @ARGV;
if (!defined $conf || @ARGV != 2) {
    die "usage: fence.pl <scratch directory> <configuration file>\n";
}
$dir =~ m{^/build/tmp/[A-Za-z0-9._-]+$} && $dir !~ m{/\.\.?$}
    or die "fence.pl: $dir is not one directory under /build/tmp\n";
$conf =~ m{^\Q$dir\E/[A-Za-z0-9._-]+$}
    or die "fence.pl: $conf is not a file in $dir\n";
-f $conf && !-l $conf or die "fence.pl: $conf is not a regular file\n";

my %directive = map { $_ => 1 } qw(
    rotate size create nocreate compress nocompress delaycompress
    nodelaycompress copytruncate missingok nomissingok notifempty ifempty
    dateext dateformat postrotate endscript
);

open my $h, '<', $conf or die "fence.pl: $conf: $!\n";
my $bad = 0;
while (my $line = <$h>) {
    chomp $line;
    my $n = $.;
    my $say = sub {
        print "fence.pl: $conf:$n: $_[0]: [$line]\n";
        $bad = 1;
    };
    $say->('a character that is not a blank or printable ASCII') if $line =~ /[^\x20-\x7e]/;
    $say->('one of * [ ] { } ~ \\ ` ( ) ; & | < > inside a word')
        if grep { $_ ne '{' && $_ ne '}' && /[*\[\]{}~\\`();&|<>]/ } split ' ', $line;
    my @words = split ' ', $line;
    next if !@words;
    for my $word (@words) {
        (my $w = $word) =~ s/^["']//;
        $w =~ s/["']$//;
        if ($w =~ /\?/ && $w !~ m{/}) {
            $say->('a wildcard in a word that is not a path');
            next;
        }
        next if $w !~ m{/};
        if ($w !~ m{^\Q$dir\E/(?:[A-Za-z0-9._-]+/)*[A-Za-z0-9._?-]+$}) {
            $say->("a path that is not under $dir/, or one with other characters than letters, digits, . _ -");
            next;
        }
        $say->('a path with a . or .. component') if $w =~ m{/\.\.?(?:/|$)};
    }
    (my $first = $words[0]) =~ s/^["']//;
    next if $first eq '{' || $first eq '}' || $first =~ m{/};
    $say->('a first word that is neither a path, a brace nor a directive of the smoke test')
        if !$directive{$first};
}
close $h;
exit($bad ? 1 : 0);

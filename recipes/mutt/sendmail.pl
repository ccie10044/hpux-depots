#!/opt/perl/bin/perl
# recipes/mutt/sendmail.pl: the stand-in for sendmail in the smoke test.
#
#   perl sendmail.pl <output directory> [argument ...]
#
# mutt starts the program its "sendmail" variable names with the message on
# standard input (sendlib.c mutt_invoke_sendmail() and send_msg()). The
# test's configuration names this script, with the output directory as the
# first word after it, so no test starts /usr/sbin/sendmail of the system.
#
# For the n-th time it is started with that directory (n counting from 1)
# it writes
#   args.<n>.txt    its arguments after the directory, one on each line
#   stdin.<n>.txt   everything it read from standard input
# both under a .tmp name first and then renamed, and ends with status 0.
#
# When one of the arguments is failme@example.invalid it stores the same
# two files and ends with status 75, which is EX_TEMPFAIL in <sysexits.h>:
# mutt then reports "Error sending message, child exited 75 (Deferred.)."
# (sendlib.c, with the text for 75 from the table in lib.c).
#
# It opens no socket, looks up no name and starts no program. mutt runs it
# in a session of its own (setsid() in send_msg()), outside the process
# group that recipes/mutt/run.pl would stop, so it has a time limit of its
# own: 60 seconds, then the default action of SIGALRM ends it.
use strict;
use warnings;

alarm 60;
my ($dir, @args) = @ARGV;
defined $dir && -d $dir
    or die "usage: sendmail.pl <output directory> [argument ...]\n";

sub put {
    my ($file, $text) = @_;
    open my $fh, '>', "$file.tmp" or die "sendmail.pl: $file.tmp: $!\n";
    binmode $fh;
    print $fh $text;
    close $fh or die "sendmail.pl: $file.tmp: $!\n";
    rename "$file.tmp", $file or die "sendmail.pl: rename $file.tmp: $!\n";
}

my $n = 1;
$n++ while -e "$dir/args.$n.txt";
binmode STDIN;
my $in = do { local $/; <STDIN> };
$in = '' if !defined $in;
put("$dir/stdin.$n.txt", $in);
put("$dir/args.$n.txt", join('', map { "$_\n" } @args));
exit((grep { $_ eq 'failme@example.invalid' } @args) ? 75 : 0);

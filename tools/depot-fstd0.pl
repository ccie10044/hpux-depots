#!/opt/perl/bin/perl
# Usage: depot-fstd0.pl <file or directory>...
#
# GCC 9.5 for PA-RISC stores a constant 0 in an atomic variable of 64 bits
# with "fstds %fr0,...". As an operand %fr0 is zero, but a store of it writes
# the status of the floating-point unit: after the first inexact division the
# variable holds 0x0c00000000000000 and the like, and not 0. Redis lost its
# sets of vectors that way.
# This looks for that instruction in programs, libraries, objects and whole
# depots. Exit 1 when there is one.
# Cure: store a variable that holds 0 and that the compiler cannot see through.
use strict;
use warnings;
use File::Find;

my (@files, $hits, $n);
for my $a (@ARGV) {
	-e $a or die "depot-fstd0.pl: no $a\n";
	if (-d $a) { find({ no_chdir => 1, wanted => sub { push @files, $_ if -f $_ && !-l $_ } }, $a) }
	else { push @files, $a }
}
@files or die "depot-fstd0.pl: no files\n";
$hits = $n = 0;
for my $f (@files) {
	open my $h, '<', $f or die "depot-fstd0.pl: $f: $!\n";
	binmode $h;
	my $d = do { local $/; <$h> };
	close $h;
	defined $d or next;
	$n++;
	my @at;
	# fstds %fr0,0(%rN), the only form GCC writes for it. An instruction stands
	# at a multiple of 4, in a member of an archive at an even place.
	my $step = substr($d, 0, 7) eq '!<arch>' ? 2 : 4;
	while ($d =~ /[\x2c-\x2f][\x00\x20\x40\x60\x80\xa0\xc0\xe0]\x12\x00/sg) {
		push @at, $-[0] if $-[0] % $step == 0;
	}
	next unless @at;
	$hits += @at;
	printf "%s: %d stores of %%fr0, at 0x%x%s\n", $f, scalar @at, $at[0], @at > 1 ? ' ...' : '';
}
if ($hits) { print "depot-fstd0: FAIL, $hits in $n files\n"; exit 1 }
print "depot-fstd0: ok, $n files\n";

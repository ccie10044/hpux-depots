# seed.pl src/util.c: getRandomBytes() takes its seed from getentropy(), which
# asks prngd. Without /dev/urandom upstream takes the time and the process id.
use strict;
my ($file) = @ARGV;
open(my $in, '<', $file) or die "$file: $!\n";
my $text = do { local $/; <$in> };
close $in;
my $new = <<'END';
        if (getentropy(seed,sizeof(seed)) != 0) {
            fprintf(stderr,"No random bytes: prngd does not answer\n");
            exit(1);
        }
        seed_initialized = 1;
END
my $n = $text =~ s{^        FILE \*fp = fopen\("/dev/urandom","r"\);\n.*?^        if \(fp\) fclose\(fp\);\n}{$new}ms;
$n == 1 or die "$file: not the text that this script knows\n";
open(my $out, '>', $file) or die "$file: $!\n";
print $out $text;
close $out or die "$file: $!\n";

#!/usr/bin/sh
# Print the #define lines that differ between the config.h files of two
# configure runs of one package.
#
# A configure test that runs a program does not always ask the libc. GCC 7
# and later work out the return value of a printf call with a literal format
# at compile time, and under "-include hpuxc99.h" the test's printf calls go
# to tools/hpuxc99.c. Both give the C99 answer. Code that calls the libc
# printf family itself, such as gnulib's vasnprintf.c, is then built for a
# libc this is not. A run with gcc 4.6.1 and without the header gives the
# libc's own answers, and this compares a later run with it.
#   config-compare.sh <config.h of the gcc 4.6.1 run> <config.h of the new run>
# "<" lines are in the first file only, ">" lines in the second only.
# Exit 1 when a line about the printf family differs.
if [ ! -f "$1" ] || [ ! -f "$2" ]; then
	echo "usage: config-compare.sh <config.h> <config.h>" >&2
	exit 2
fi
t=/var/tmp/config-compare.$$
diff "$1" "$2" | grep '^[<>] *# *define' > $t
cat $t
rc=0
if grep PRINTF $t > /dev/null; then
	rc=1
fi
rm -f $t
exit $rc

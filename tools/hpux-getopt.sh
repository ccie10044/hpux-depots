#!/usr/bin/sh
# Build tools/hpux-getopt.c into <dir>/libhpuxgetopt.a with <cc>, put its
# header in <dir>/include/getopt.h, and run its test.
#   hpux-getopt.sh <dir> <cc> [flags...]
# The 11.11 libc has getopt() and no getopt_long(). A recipe then builds its
# package with
#   CPPFLAGS="-I<dir>/include" LDFLAGS="-L<dir>" LIBS="-lhpuxgetopt"
#
#   hpux-getopt.sh -w <dir> <cc>
# On a system whose libc has getopt_long(): build the test with the
# system's function as well, and write what that one
# answers to hpux-getopt-test.want beside this script. The test of this file's
# function is then run against it as above.
#
# The test is one line of arguments per case, in hpux-getopt-test.args. Each
# is run four times: as it is, with POSIXLY_CORRECT set, and with a '+' and a
# '-' before the option string.
set -e
write=0
if [ "$1" = "-w" ]; then
	write=1
	shift
fi
dir=$1
cc=$2
shift 2
src=`dirname "$0"`
src=`cd "$src" && pwd`
mkdir -p "$dir/include"
cp "$src/hpux-getopt.c" "$src/hpux-getopt-test.c" "$src/hpux-getopt-test.args" "$dir"
cp "$src/hpux-getopt.h" "$dir/include/getopt.h"
cd "$dir"
"$cc" -O2 "$@" -I"$dir/include" -c hpux-getopt.c
rm -f libhpuxgetopt.a
ar rc libhpuxgetopt.a hpux-getopt.o
"$cc" -O2 "$@" -I"$dir/include" -o hpux-getopt-test hpux-getopt-test.c -L"$dir" -lhpuxgetopt

# Run every case of the list with one program; a case is a line of words.
cases() {
	unset POSIXLY_CORRECT GETOPT_FIRST || true
	list "$1" "=="
	POSIXLY_CORRECT=1
	export POSIXLY_CORRECT
	list "$1" "== POSIXLY_CORRECT:"
	unset POSIXLY_CORRECT
	for GETOPT_FIRST in + -; do
		export GETOPT_FIRST
		list "$1" "== $GETOPT_FIRST:"
	done
	unset GETOPT_FIRST
}
list() {
	while read line; do
		echo "$2${line:+ $line}"
		# The words of the line are the arguments, split at blanks.
		"$1" $line 2> /dev/null || echo "exit $?"
	done < hpux-getopt-test.args
}
if [ "$write" = 1 ]; then
	"$cc" -O2 "$@" -o hpux-getopt-test-system hpux-getopt-test.c
	cases ./hpux-getopt-test-system > hpux-getopt-test.want
	cp hpux-getopt-test.want "$src/hpux-getopt-test.want"
else
	cp "$src/hpux-getopt-test.want" hpux-getopt-test.want
fi
cases ./hpux-getopt-test > hpux-getopt-test.got
if cmp -s hpux-getopt-test.got hpux-getopt-test.want; then
	echo "hpux-getopt-test: `grep -c '^==' hpux-getopt-test.got` cases answered as glibc answers them"
else
	echo "hpux-getopt-test: FAILED; want on the left, got on the right"
	diff hpux-getopt-test.want hpux-getopt-test.got || true
	exit 1
fi

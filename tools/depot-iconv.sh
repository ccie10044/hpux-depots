#!/usr/bin/sh
# The 11.11 libc iconv() ends the program with a memory fault when it is
# called with a null input pointer. POSIX gives that call a meaning: put the
# converter back in its first state. It faults with every converter tried,
# in every locale tried, with and without an output buffer:
#   iconv(cd, NULL, NULL, NULL, NULL);
#   iconv(cd, NULL, NULL, &out, &outleft);
# A conversion without that call works. bash 5.3 makes the call before each
# \u escape it converts, so a=$'\u3b1' ended bash in every locale but the
# UTF-8 ones.
# The same request made with a pointer to a null pointer works, and
# tools/hpuxc99-iconv.c passes the call on in that form: a package compiled
# with tools/hpuxc99.h and linked with libhpuxc99.a is safe.
# This prints each program under the given depot prefixes that imports the
# libc iconv and does not hold that file. The exit status is 1 when there is
# one, and 2 when a prefix holds no program to look at.
# An import alone is not the defect: the program has to make the call. GNU
# tar 1.35 imports iconv and never resets a converter.
#   depot-iconv.sh /build/pkg/bash-5.3/opt/bash
#   depot-iconv.sh -p /opt/gcc95/bin/gcc     build the two calls and run them
if [ "$1" = -p ]; then
	cc=${2:-/opt/gcc95/bin/gcc}
	d=/var/tmp/depot-iconv.$$
	mkdir $d || exit 2
	cat > $d/p.c << 'EOF'
#include <stdio.h>
#include <iconv.h>
int main(int argc, char **argv)
{
	char in[4] = "\316\261", out[16], *ip = in, *op = out;
	size_t il = 2, ol = sizeof out;
	iconv_t cd = iconv_open("iso88591", "utf8");
	if (cd == (iconv_t)-1) { printf("no converter\n"); return 2; }
	if (argc > 1) iconv(cd, NULL, NULL, NULL, NULL);
	printf("%s\n", iconv(cd, (void *)&ip, &il, &op, &ol) == (size_t)-1 ? "conversion failed" : "converted");
	return 0;
}
EOF
	$cc -o $d/p $d/p.c 2> $d/err || { cat $d/err >&2; rm -f $d/p.c $d/err; rmdir $d; exit 2; }
	(cd $d && ./p > out1 2>&1; echo "without the reset call: status $? `cat out1`") || :
	(cd $d && ./p reset > out2 2>&1; echo "with the reset call: status $? `cat out2`") 2>/dev/null || :
	rm -f $d/p $d/p.c $d/err $d/out1 $d/out2 $d/core
	rmdir $d
	exit 0
fi
# What a program imports. nm says "no symbols" of a stripped one and lists
# nothing, which would read as "does not import it"; the list the loader uses
# is still there.
imports() {
	if /usr/ccs/bin/nm -u "$1" 2>&1 | grep 'no symbols' > /dev/null; then
		/usr/ccs/bin/odump -slimportlist "$1" 2>/dev/null | awk '$1 ~ /^[0-9]+$/ { print $NF }'
	else
		/usr/ccs/bin/nm -u "$1" 2>/dev/null | awk '{ print $1 }'
	fi
}
rc=0
for prefix in "$@"; do
	[ -d "$prefix" ] || { echo "depot-iconv.sh: no directory $prefix" >&2; exit 2; }
	seen=0
	for f in "$prefix"/bin/* "$prefix"/sbin/* "$prefix"/libexec/*; do
		[ -f "$f" ] && [ -x "$f" ] && [ ! -h "$f" ] || continue
		seen=1
		n=`imports "$f" | awk '$1 == "iconv"' | wc -l`
		[ "$n" -gt 0 ] || continue
		if what "$f" 2>/dev/null | grep "hpuxc99-iconv.c" > /dev/null; then continue; fi
		echo "LIBCICONV:$f"
		rc=1
	done
	[ $seen = 1 ] || { echo "depot-iconv.sh: no program under $prefix" >&2; exit 2; }
done
exit $rc

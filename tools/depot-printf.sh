#!/usr/bin/sh
# Find printf formats that the 11.11 libc cannot print. Its printf family does
# not know the C99 length modifiers j, t and z: it prints "%zu" as "zu" and
# skips the argument.
#
#   depot-printf.sh /opt/gzip /opt/gpatch
#   depot-printf.sh /build/pkg/gzip-1.15/opt/gzip
# For each program under the given depot prefixes, report the ones that hold
# such formats and call the libc printf family. A program reported here is a
# defect unless it formats those conversions itself, as curl and OpenSSL do,
# so read its formats before deciding. A program linked with tools/hpuxc99.c
# is not looked at here: it was checked where it was built, as below.
#
#   depot-printf.sh -t /build/src/gzip-1.15
# For a package compiled with -include hpuxc99.h: report every object under
# the tree that still calls the libc family by its own name, because a format
# from anywhere in the program can reach such a call. gnulib's strerror.c,
# perror.c, vasnprintf.c and its wide twin vasnwprintf.c undefine the names on purpose and give libc only
# formats that any printf knows; their objects are reported only if they hold
# a C99 format. Test programs are looked at too: tar's genfile printed "jd".
#
#   depot-printf.sh -o /build/src/lzip-1.26
# For a C++ package with libstdc++ linked in, compiled without hpuxc99.h: that
# library has "%zu" in messages it writes with code of its own, so the program
# always holds one. This form looks at the objects of the package instead and
# reports each one that has a C99 format. A message of the headers of that
# library, "vector::_M_range_check: __n (which is %zu) ...", is no such format:
# the library puts in the number itself.
#
# All forms also report "%lc". In a multibyte locale the 11.11 libc writes
# MB_CUR_MAX bytes for it: the character, and then what followed it in a
# buffer (tree printed "d2" as "d0 20 " in en_US.utf8). hpuxc99.c hands the
# format to libc as it is, so being linked with it does not help; the program
# has to write what wctomb() returns. "%ls" is right.
#
# The exit status is 1 when anything is reported, and 2 when there was nothing
# to look at: no such directory, no program under the prefix, no object in
# the tree.
# strings is told -n 3 because "%zu" and "%jd" are three characters, one
# under the length it prints by default.
C99='%[-+ #0-9.*]*[jtz][diouxX]'
WIDE='%[-+ #0-9.*]*lc'
STL='(which is %zu)'
FAMILY='$NF ~ /^v?f?printf$/ || $NF ~ /^v?sn?printf$/ { print $NF }'
# inside <program>: how many of its C99 formats a printf could be given. The
# bytes of a symbol table or an unwind table can spell "%zx" by chance (vim
# 9.2.1605 had three). A match does not count when it starts outside every
# subspace of the file or in $UNWIND_*$ or $RECOVER_*$; code, constants and
# data all count.
inside() {
	{
		/usr/ccs/bin/odump -subspaces "$1" 2>/dev/null | sed 's/^/S /'
		strings -a -n 3 -t x "$1" | grep -E "$C99" | sed 's/^/M /'
	} | awk '
	function hex(h,  i, v) {
		v = 0
		h = tolower(h)
		for (i = 1; i <= length(h); i++)
			v = v * 16 + index("0123456789abcdef", substr(h, i, 1)) - 1
		return v
	}
	$1 == "S" && $NF ~ /^\$.*\$$/ && NF >= 13 {
		k++
		from[k] = hex($7)
		to[k] = from[k] + hex($8)
		skip[k] = $NF ~ /^\$(UNWIND|RECOVER)_/
	}
	$1 == "M" {
		all++
		o = hex($2)
		for (i = 1; i <= k; i++)
			if (o >= from[i] && o < to[i] && !skip[i]) {
				n++
				break
			}
	}
	END { print k ? n + 0 : all + 0 }'
}
rc=0
if [ "$1" = "-o" ]; then
	[ -d "$2" ] || { echo "depot-printf.sh: no directory $2" >&2; exit 2; }
	seen=0
	for o in `find "$2" -name '*.o' -print`; do
		seen=1
		n=`strings -a -n 3 "$o" | grep -v -F "$STL" | grep -c -E "$C99|$WIDE"`
		if [ "$n" -gt 0 ]; then
			echo "$o: $n C99 formats"
			rc=1
		fi
	done
	[ $seen = 1 ] || { echo "depot-printf.sh: no object under $2" >&2; exit 2; }
	exit $rc
fi
if [ "$1" = "-t" ]; then
	[ -d "$2" ] || { echo "depot-printf.sh: no directory $2" >&2; exit 2; }
	seen=0
	for o in `find "$2" -name '*.o' -print`; do
		seen=1
		w=`strings -a -n 3 "$o" | grep -c -E "$WIDE"`
		if [ "$w" -gt 0 ]; then
			echo "$o: $w formats with %lc"
			rc=1
		fi
		calls=`/usr/ccs/bin/nm -u "$o" 2>/dev/null | awk "$FAMILY" |
			sort -u | tr '\n' ' '`
		[ -n "$calls" ] || continue
		case "$o" in
		*/strerror.o|*-strerror.o|*/perror.o|*-perror.o|*/vasnprintf.o|*-vasnprintf.o|*/vasnwprintf.o|*-vasnwprintf.o)
			n=`strings -a -n 3 "$o" | grep -c -E "$C99"`
			[ "$n" -gt 0 ] || continue
			;;
		esac
		echo "$o: calls libc $calls"
		rc=1
	done
	[ $seen = 1 ] || { echo "depot-printf.sh: no object under $2" >&2; exit 2; }
	exit $rc
fi
for prefix in "$@"; do
	[ -d "$prefix" ] || { echo "depot-printf.sh: no directory $prefix" >&2; exit 2; }
	seen=0
	for f in "$prefix"/bin/* "$prefix"/sbin/* "$prefix"/libexec/*; do
		[ -f "$f" ] && [ -x "$f" ] && [ ! -h "$f" ] || continue
		seen=1
		w=`strings -a -n 3 "$f" | grep -c -E "$WIDE"`
		if [ "$w" -gt 0 ]; then
			echo "$f: $w formats with %lc"
			rc=1
		fi
		n=`strings -a -n 3 "$f" | grep -c -E "$C99"`
		[ "$n" -gt 0 ] || continue
		n=`inside "$f"`
		[ "$n" -gt 0 ] || continue
		if strings -a "$f" | grep '@(#)hpuxc99.c' > /dev/null; then
			continue
		fi
		calls=`/usr/ccs/bin/odump -slimportlist "$f" 2>/dev/null | awk "$FAMILY" |
			sort -u | tr '\n' ' '`
		[ -n "$calls" ] || continue
		echo "$f: $n C99 formats, calls libc $calls"
		rc=1
	done
	[ $seen = 1 ] || { echo "depot-printf.sh: no program under $prefix" >&2; exit 2; }
done
exit $rc

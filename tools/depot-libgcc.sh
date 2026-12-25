#!/usr/bin/sh
# gcc on 32-bit PA-RISC compiles a 64-bit division, remainder or comparison
# to a call of a libgcc function: __divdi3, __moddi3, __udivdi3, __ucmpdi2.
# A shared library linked with "ld -b" has no libgcc in it and counts on the
# program, or on another library it loads, to hold the function. Binding is
# deferred, so nothing fails until the call: perl 5.44.0's Zlib.sl and
# mmap.sl ended perl with "Unresolved symbol: __moddi3" that way.
# This prints every shared library under the given depot prefixes that calls
# such a function and does not hold it, with the functions. It is a probe,
# not a gate: read each line against what the library loads. libssl.sl.3 and
# libcurl.sl.12.0 are printed, and libcrypto and libz hold what they call.
# With -p <program>, a function that the program holds is not printed: that
# is the check for a program and its own modules, such as perl. The program
# has to be linked with -Wl,-E for the loader to find the function there.
# The exit status is 1 when a line was printed.
#   depot-libgcc.sh /opt/curl
#   depot-libgcc.sh -p /build/pkg/perl-5.44.0/opt/perl/bin/perl /build/pkg/perl-5.44.0/opt/perl
pat='__(u?div|u?mod|mul|ashl|ashr|lshr|u?cmp|neg|u?divmod)[dt]i[234]|__fix(uns)?[sdxt]f[dt]i|__float(un)?[dt]i[sdxt]f'
held=
if [ "$1" = -p ]; then
	[ -f "$2" ] || { echo "depot-libgcc.sh: no program $2" >&2; exit 2; }
	held=`/usr/ccs/bin/nm "$2" 2>/dev/null | grep 'extern|code' | grep -E -e "$pat" | cut -d'|' -f1 | tr -d ' ' | sort -u | tr '\n' ' '`
	shift 2
fi
out=${TMPDIR:-/var/tmp}/depot-libgcc.$$
for prefix in "$@"; do
	[ -d "$prefix" ] || { echo "depot-libgcc.sh: no directory $prefix" >&2; rm -f "$out"; exit 2; }
	find "$prefix" -type f \( -name '*.sl' -o -name '*.sl.*' -o -name '*.so' -o -name '*.so.*' \) 2>/dev/null |
	while read f; do
		n=
		if /usr/ccs/bin/nm "$f" 2>&1 | grep 'no symbols' > /dev/null; then
			echo "$f: nm lists no symbol"
			continue
		fi
		for x in `/usr/ccs/bin/nm "$f" 2>/dev/null | grep 'undef ' | grep -E -e "$pat" | cut -d'|' -f1 | tr -d ' ' | sort -u`; do
			case " $held " in *" $x "*) ;; *) n="$n$x " ;; esac
		done
		[ -z "$n" ] || echo "$f: $n"
	done >> "$out"
done
rc=0
if [ -s "$out" ]; then cat "$out"; rc=1; fi
rm -f "$out"
exit $rc

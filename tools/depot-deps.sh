#!/usr/bin/sh
# For each program under the given depot prefixes, list the shared libraries
# it loads from outside /usr/lib, as the loader resolves them on this host
# with no SHLIB_PATH set. Two results are defects, and the exit status is 1
# when either is found:
#   MISSING:<name>  the loader cannot find the library, so the program does
#                   not start unless the caller sets SHLIB_PATH
#   a path under /build  the program runs only on the build host
# The exit status is 2 when a prefix is not a directory or holds no program:
# nothing was looked at, and that is not a pass.
#   depot-deps.sh /opt/curl /opt/xz
#   depot-deps.sh /build/pkg/curl-8.24.0/opt/curl
unset SHLIB_PATH
rc=0
for prefix in "$@"; do
	[ -d "$prefix" ] || { echo "depot-deps.sh: no directory $prefix" >&2; exit 2; }
	seen=0
	for f in "$prefix"/bin/* "$prefix"/sbin/* "$prefix"/libexec/*; do
		[ -f "$f" ] && [ -x "$f" ] && [ ! -h "$f" ] || continue
		seen=1
		# odump reports a library it cannot find on stdout ("map_shlib, cannot
		# stat" or "cannot dynamically lookup") and then lists another
		# object, so that line is the result for this program.
		libs=`/usr/ccs/bin/odump -sllibloadlist "$f" 2>/dev/null |
			awk '/^map_shlib, cannot / { print "MISSING:" $NF; next }
				$1 ~ /^[0-9]+$/ && $1 > 0 && $NF !~ /^\/usr\/lib\// { print $NF }' |
			sort -u | tr '\n' ' '`
		[ -n "$libs" ] || continue
		echo "$f: $libs"
		case "$libs" in *MISSING:*|*/build/*) rc=1 ;; esac
	done
	[ $seen = 1 ] || { echo "depot-deps.sh: no program under $prefix" >&2; exit 2; }
done
exit $rc

#!/usr/bin/sh
# For each program under the given depot prefixes, list the shared libraries
# it loads from outside /usr/lib, as the loader resolves them on this host.
# A library under /build means the program runs only on the build host; the
# exit status is 1 when one is found.
#   depot-deps.sh /opt/curl /opt/xz
#   depot-deps.sh /build/pkg/curl-8.24.0/opt/curl
rc=0
for prefix in "$@"; do
	for f in "$prefix"/bin/* "$prefix"/sbin/* "$prefix"/libexec/*; do
		[ -f "$f" ] && [ -x "$f" ] && [ ! -h "$f" ] || continue
		libs=`/usr/ccs/bin/odump -sllibloadlist "$f" 2>/dev/null |
			awk '$1 ~ /^[0-9]+$/ && $1 > 0 && $NF !~ /^\/usr\/lib\// { print $NF }' |
			sort -u | tr '\n' ' '`
		[ -n "$libs" ] || continue
		echo "$f: $libs"
		case "$libs" in */build/*) rc=1 ;; esac
	done
done
exit $rc

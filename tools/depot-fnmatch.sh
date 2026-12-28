#!/usr/bin/sh
# The 11.11 libc fnmatch is wrong when LC_COLLATE is a locale other than C,
# POSIX or univ.utf8; it was wrong in 12 of the 13 others tried. A "?" or a
# "[!x]" at the end of a pattern then also matches no character at all, so
# fnmatch("a?", "a", 0) is a match. HP's own find -name 'a?' lists the file
# "a" under LANG=en_US.iso88591. gnulib's configure tries the function in the
# C locale and keeps it, and GNU grep's --include='a?' then took the file "a".
# With gl_cv_func_fnmatch_posix=no (or gl_cv_func_fnmatch_gnu=no) on the
# configure line the package gets gnulib's fnmatch.
# This prints each program under the given depot prefixes that imports the
# libc fnmatch. The exit status is 1 when there is one, and 2 when a prefix
# holds no program to look at.
# A program that never calls setlocale stays in the C locale and passes, such as
# unbound-checkconf.
# An import alone is not that defect. tmux and scp set only LC_CTYPE, where
# the libc function is right, and bash matches file names with code of its
# own.
#   depot-fnmatch.sh /build/pkg/ggrep-3.12/opt/ggrep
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
	[ -d "$prefix" ] || { echo "depot-fnmatch.sh: no directory $prefix" >&2; exit 2; }
	seen=0
	for f in "$prefix"/bin/* "$prefix"/sbin/* "$prefix"/libexec/*; do
		[ -f "$f" ] && [ -x "$f" ] && [ ! -h "$f" ] || continue
		seen=1
		n=`imports "$f" | awk '$1 == "fnmatch"' | wc -l`
		[ "$n" -gt 0 ] || continue
		n=`imports "$f" | awk '$1 ~ /^_?(setlocale|newlocale)$/' | wc -l`
		if [ "$n" = 0 ]; then
			echo "depot-fnmatch.sh: $f uses it in the C locale only, it never calls setlocale"
			continue
		fi
		echo "LIBCFNMATCH:$f"
		rc=1
	done
	[ $seen = 1 ] || { echo "depot-fnmatch.sh: no program under $prefix" >&2; exit 2; }
done
exit $rc

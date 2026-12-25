#!/usr/bin/sh
# /usr/bin/mktemp on 11.11 is not the GNU command. It ignores the template,
# prints /tmp/<login>a<pid> and creates nothing, and with -d it fails. A script
# that writes to the name it printed writes through a name anyone can predict:
# gzip's gzexe, zdiff, zgrep and znew did, and bzip2's bzdiff.
# This prints every line of a script under the given depot prefixes that calls
# mktemp. It is a probe, not a gate: read each line. xzdiff calls "mktemp -d",
# which fails here, and then makes its directory with mkdir; that one is right.
# The exit status is 1 when a line was printed.
#   depot-mktemp.sh /build/pkg/bzip2-1.0.8/opt/bzip2
rc=0
for prefix in "$@"; do
	[ -d "$prefix" ] || { echo "depot-mktemp.sh: no directory $prefix" >&2; exit 2; }
	for f in "$prefix"/bin/* "$prefix"/sbin/* "$prefix"/libexec/*; do
		[ -f "$f" ] && [ ! -h "$f" ] || continue
		head -n 1 "$f" 2>/dev/null | grep '^#!' > /dev/null || continue
		grep -n 'mktemp' "$f" < /dev/null | grep -v '^[0-9]*:[[:space:]]*#' > /dev/null || continue
		grep -n 'mktemp' "$f" < /dev/null | grep -v '^[0-9]*:[[:space:]]*#' | cut -c1-150 |
		awk -v f="$f" '{ print f ":" $0 }'
		rc=1
	done
done
exit $rc

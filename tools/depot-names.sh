#!/usr/bin/sh
# A script in a depot that starts another program of the same depot by its
# bare name gets whatever that name finds on PATH. On 11.11 that can be HP's
# program: gzip's zcmp ran HP's /usr/bin/zdiff, and GNU grep's egrep ran HP's
# /usr/bin/grep. This lists, for each depot prefix, the scripts in bin/, sbin/
# and libexec/ that start a program of their own bin/ or sbin/ by bare name, and
# what the name finds on root's PATH:
#   own        the depot's program, through its link in /usr/local/bin
#   OTHER:<p>  another program, and the exit status is 1
#   NOTHING    no program; before swinstall that is every name the depot links.
#              With -i, for an installed depot, the exit status is 1 here too
# A script whose first line names an interpreter that is not here is listed as
# NOINTERPRETER, and the exit status is 1: patchutils 0.4.5 brings scripts for
# /usr/bin/python3. One of the depot itself is looked for under the prefix.
# It reads scripts only, and only a name written out as a command. A compiled
# program that starts another by name, as GNU diff3 and sdiff start "diff",
# is not seen here, and neither is a name kept in a variable, as xzgrep keeps
# "xz".
#   depot-names.sh /build/pkg/ggrep-3.12/opt/ggrep
#   depot-names.sh -i /opt/gzip
PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
export PATH
rc=0
installed=0
if [ "$1" = "-i" ]; then
	installed=1
	shift
fi
for P in "$@"; do
	[ -d "$P/bin" ] || [ -d "$P/sbin" ] || { echo "depot-names.sh: no directory $P/bin or $P/sbin" >&2; exit 2; }
	inst=/opt/$(basename "$P")
	# paste ends its line with a newline; HP's sed drops a last line without one.
	all=$(ls -d "$P"/bin/* "$P"/sbin/* 2>/dev/null | sed 's,.*/,,' | paste -s -d '|' - | sed 's/[.+]/\\&/g')
	for s in "$P"/bin/* "$P"/sbin/* "$P"/libexec/*; do
		[ -f "$s" ] && [ ! -h "$s" ] || continue
		sn=$(basename "$s")
		head -n 1 "$s" 2>/dev/null | grep '^#!' > /dev/null || continue
		i=$(head -n 1 "$s" | sed 's/^#! *//' | awk '{ print $1 }')
		case "$i" in
		"$inst"/*) t=$P${i#$inst} ;;
		*) t=$i ;;
		esac
		[ -x "$t" ] || { echo "$(basename "$P"): $sn is for $i -> NOINTERPRETER"; rc=1; }
		# One look for any of the names, then one for each.
		pat='(^[[:space:]]*|exec |[|;&(][[:space:]]*)('"$all"')([[:space:]]|$)'
		grep -E -e "$pat" "$s" < /dev/null > /dev/null || continue
		for b in "$P"/bin/* "$P"/sbin/*; do
			[ -f "$b" ] || continue
			n=$(basename "$b")
			[ "$n" != "$sn" ] || continue
			pat='(^[[:space:]]*|exec |[|;&(][[:space:]]*)'"$n"'([[:space:]]|$)'
			c=$(grep -c -E -e "$pat" "$s" < /dev/null)
			[ "$c" -gt 0 ] || continue
			w=$(whence "$n" 2>/dev/null)
			t=$w
			if [ -h "$w" ]; then t=$(ls -l "$w" | sed 's/.* -> //'); fi
			case "$t" in
			"$inst/bin/$n"|"$inst/sbin/$n") r=own ;;
			"") r=NOTHING; [ $installed = 0 ] || rc=1 ;;
			*) r="OTHER:$t"; rc=1 ;;
			esac
			echo "$(basename "$P"): $sn starts $n ($c lines) -> $r"
		done
	done
done
exit $rc

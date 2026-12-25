#!/usr/bin/sh
# The install program for git's "make install" on HP-UX 11.11. git's Makefile
# calls a BSD install and ships no install-sh; HP's /usr/bin/install takes
# other arguments (install [-c dira] [-f dirb] file [dirx ...]) and puts the
# file somewhere else. These are the forms git's Makefile uses, and nothing
# more:
#   install.sh -d -m 755 dir ...
#   install.sh [-m mode] file ... dir
#   install.sh -m 644 file newname
# Staged as /sd/xfer/recipes/git-install.sh; recipes/git/build.sh names it in
# config.mak.
mode=755
mkdirs=0
while [ $# -gt 0 ]; do
	case "$1" in
	-d) mkdirs=1; shift ;;
	-m) mode=$2; shift 2 ;;
	-c) shift ;;
	-*) echo "git-install.sh: option $1 is not handled" >&2; exit 2 ;;
	*) break ;;
	esac
done
if [ $mkdirs = 1 ]; then
	[ $# -ge 1 ] || { echo "git-install.sh: -d needs a directory" >&2; exit 2; }
	for d in "$@"; do
		[ -d "$d" ] || mkdir -p "$d" || exit 1
		chmod "$mode" "$d" || exit 1
	done
	exit 0
fi
[ $# -ge 2 ] || { echo "git-install.sh: needs a file and a destination" >&2; exit 2; }
eval "dst=\${$#}"
if [ ! -d "$dst" ] && [ $# -gt 2 ]; then
	echo "git-install.sh: $dst is not a directory" >&2
	exit 2
fi
n=$#
i=1
for f in "$@"; do
	[ $i -lt $n ] || break
	i=`expr $i + 1`
	[ -f "$f" ] || { echo "git-install.sh: no file $f" >&2; exit 1; }
	if [ -d "$dst" ]; then
		b=`basename "$f"`
		t=$dst/$b
	else
		t=$dst
	fi
	# A name that is there already can be a link, and cp would write through it.
	rm -f "$t"
	cp "$f" "$t" || exit 1
	chmod "$mode" "$t" || exit 1
done
exit 0

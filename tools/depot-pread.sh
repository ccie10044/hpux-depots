#!/usr/bin/sh
# On 11.11 a 32-bit program built with -D_FILE_OFFSET_BITS=64 gets a 64-bit
# off_t, and <sys/unistd.h> sends lseek, ftruncate, mmap and the rest to their
# 64-bit forms (__lseek64 ...). It does not do that for pread() and pwrite():
# they are declared with off_t and stay the libc's 32-bit calls. The compiler
# passes eight bytes of offset, the call takes four of them, the upper ones,
# and the program reads or writes at offset 0, or at whatever the upper half
# says. Nothing warns. git 2.98 opened every pack it had just written with
# "packfile ... does not match index" that way.
# The 64-bit calls are pread64() and pwrite64(), declared under
# _LARGEFILE64_SOURCE. A package either has a switch for "no pread"
# (git: NO_PREAD), or is compiled with
#   -D_LARGEFILE64_SOURCE -Dpread=pread64 -Dpwrite=pwrite64
#
# This prints each program and library under the given depot prefixes that
# imports pread or pwrite together with one of the 64-bit file calls. The
# exit status is 1 when there is one, and 2 when a prefix has no program to
# look at.
#   depot-pread.sh /build/pkg/git-2.98.0/opt/git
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
	[ -d "$prefix" ] || { echo "depot-pread.sh: no directory $prefix" >&2; exit 2; }
	seen=0
	for f in `find "$prefix" -type f \( -perm -u+x -o -name '*.sl' -o -name '*.sl.*' \) -print`; do
		# Scripts and data are passed over: nm lists nothing for them.
		syms=`imports "$f"`
		[ -n "$syms" ] || continue
		seen=1
		p=`echo "$syms" | grep -c -E '^(pread|pwrite)$'`
		[ "$p" -gt 0 ] || continue
		# __pstat_getproc64 and its kind are not file calls.
		l=`echo "$syms" | grep -E '^__[a-z_]+64$' | grep -v -c '^__pstat_'`
		[ "$l" -gt 0 ] || continue
		echo "PREAD32:$f"
		rc=1
	done
	[ $seen = 1 ] || { echo "depot-pread.sh: no program under $prefix" >&2; exit 2; }
done
exit $rc

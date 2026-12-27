#!/usr/bin/sh
# gnulib's getprogname() takes the program's name from pstat_getproc. A
# 32-bit program on the 64-bit 11.11 kernel gets EOVERFLOW from that call
# whenever its own entry in the kernel's process table lies at an address past
# 2 GB: the field pst_addr holds that address in 32 bits. The next process
# started usually gets the same entry, so the failures come in runs. gnulib
# then asks __pstat_getproc64 with the structure size of a later HP-UX
# release, 11.11 refuses it, and the program's error messages begin "?: "
# where its name belongs. Compiled with -D_PSTAT64 the first call is
# __pstat_getproc64 with the structure of this release, whose fields are 64
# bits wide.
# This prints each program under the given depot prefixes that still imports
# the 32-bit call. The exit status is 1 when there is one, and 2 when a prefix
# holds no program to look at.
# An import alone is not that defect. sudo calls pstat_getproc for its
# terminal and start time and takes EOVERFLOW as success for the fields it
# reads (src/ttyname.c), so its programs are listed and are not affected.
#   depot-pstat.sh /build/pkg/diffutils-3.12/opt/diffutils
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
	[ -d "$prefix" ] || { echo "depot-pstat.sh: no directory $prefix" >&2; exit 2; }
	seen=0
	for f in "$prefix"/bin/* "$prefix"/sbin/* "$prefix"/libexec/*; do
		[ -f "$f" ] && [ -x "$f" ] && [ ! -h "$f" ] || continue
		seen=1
		n=`imports "$f" | awk '$1 == "pstat_getproc"' | wc -l`
		[ "$n" -gt 0 ] || continue
		echo "PSTAT32:$f"
		rc=1
	done
	[ $seen = 1 ] || { echo "depot-pstat.sh: no program under $prefix" >&2; exit 2; }
done
exit $rc

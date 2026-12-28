#!/bin/sh
# make-implicit.sh <make output>...
#
# List the functions a compile called without a declaration, and fail when
# one of them takes or returns something that is not an int or a pointer.
#
# GCC 9.5 compiles such a call with a warning ("implicit declaration of
# function"). The call passes every argument as it is written and takes an
# int back. On the 32-bit PA-RISC of HP-UX 11.11 that goes wrong for a
# 64-bit argument written as a plain constant, and for a 64-bit or
# floating-point result:
#
#   lseek64(1, 0, SEEK_CUR)   the 0 goes out as one word, SEEK_CUR lands in
#                             the offset, and the file position is set to
#                             whatever was in the next register
#   strtoll(s, 0, 10)         the caller gets the first word of the answer
#
# Tcl 8.6.19 is where this was met (2026-12-25): its configure found
# off64_t, lseek64 and open64 and chose them, but <sys/unistd.h> declares
# lseek64 only under _LARGEFILE64_SOURCE, which the compile did not define.
# Tcl's first look at file descriptor 1 moved its position to 2**59 or so,
# and every write to a standard output that was a plain file failed with
# "file too large". A pipe and a file opened for appending hid it.
#
# Exit 0: no such function among the ones listed. Exit 1: at least one, or a
# gnulib configured for a C99 snprintf.
# Exit 2: usage, or a file that cannot be read.

[ $# -ge 1 ] || { echo "usage: make-implicit.sh <make output>..." >&2; exit 2; }
for f in "$@"; do
  [ -r "$f" ] || { echo "make-implicit.sh: cannot read $f" >&2; exit 2; }
done

# A file offset, a long long or a floating-point value as argument or result.
WIDE='lseek|lseek64|ftruncate|ftruncate64|truncate|truncate64|pread|pread64'
WIDE="$WIDE|pwrite|pwrite64|lockf|lockf64|prealloc|prealloc64|mmap|mmap64"
WIDE="$WIDE|fseeko|fseeko64|ftello|ftello64|sendfile|sendfile64"
WIDE="$WIDE|strtoll|strtoull|__strtoll|__strtoull|strtoimax|strtoumax"
WIDE="$WIDE|wcstoll|wcstoull|atoll|llabs|lldiv"
WIDE="$WIDE|strtod|strtof|strtold|wcstod|atof|difftime|drand48|erand48"

names=$(cat "$@" |
  sed -n 's/.*implicit declaration of function [^A-Za-z_]*\([A-Za-z_][A-Za-z0-9_]*\).*/\1/p' |
  sort | uniq -c)

if [ -z "$names" ]; then
  echo "make-implicit.sh: no function called without a declaration"
  exit 0
fi
echo "make-implicit.sh: functions called without a declaration (count, name):"
echo "$names"
# gnulib's vasnprintf.c calls the libc snprintf on purpose. HP's returns -1 for
# a buffer that is too short. Configure cannot see that, and a program then
# aborts with "vasprintf failed" (msgfmt, 2026-12-27).
if cat "$@" | grep 'vasnprintf\.c:.*implicit declaration of function .snprintf' > /dev/null; then
  c99=$(find . -name config.h -exec grep -l '^#define HAVE_SNPRINTF_RETVAL_C99 1' {} \;)
  if [ -n "$c99" ]; then
    echo "make-implicit.sh: FAIL, HP's snprintf is taken for one of C99; configure with gl_cv_func_snprintf_retval_c99=no:"
    echo "$c99"
    exit 1
  fi
fi
wide=$(echo "$names" | awk '{ print $2 }' | grep -E "^($WIDE)\$" || true)
if [ -n "$wide" ]; then
  echo "make-implicit.sh: FAIL, these take or return a 64-bit or floating-point value:"
  echo "$wide"
  exit 1
fi
echo "make-implicit.sh: none of them takes or returns a 64-bit or floating-point value"
exit 0

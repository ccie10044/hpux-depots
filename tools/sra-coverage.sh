#!/usr/bin/sh
# After a build with gcc 4.6.1: did every optimized compile get -fno-tree-sra?
# tools/cc-unaligned.sh proves the flag works and a recipe's config.status
# check proves configure took it; this reads what the compiler was given.
#   sra-coverage.sh <name>...
# reads /build/log/<name>-build.log and counts the lines that run
# /usr/local/pa20_32/bin/gcc with -c above -O0, and those among them without
# the flag. A log that shows no compile line (automake's silent rules) says
# nothing either way, and the script says so.
# Exit 1 when a compile lacks the flag, 2 when a log is missing.
if [ $# -lt 1 ]; then
  echo "usage: sra-coverage.sh <name>..." >&2
  exit 2
fi
t=${TMPDIR:-/var/tmp}/sra-coverage.$$
rc=0
for n in "$@"; do
  f=/build/log/$n-build.log
  if [ ! -f "$f" ]; then
    echo "sra-coverage.sh: no $f" >&2
    rc=2
    continue
  fi
  grep 'pa20_32/bin/gcc ' "$f" | grep -e ' -c ' | grep -E -e ' -O[123s]' > "$t"
  all=`grep -c '' "$t"`
  bad=`grep -c -v -e '-fno-tree-sra' "$t"`
  if [ "$all" = 0 ]; then
    echo "$n: the log shows no optimized compile line"
  else
    echo "$n: $all optimized compiles, $bad without -fno-tree-sra"
  fi
  if [ "$bad" != 0 ]; then
    grep -v -e '-fno-tree-sra' "$t" | head -3 | cut -c1-200
    [ $rc = 2 ] || rc=1
  fi
  rm -f "$t"
done
exit $rc

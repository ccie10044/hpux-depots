#!/usr/bin/sh
# Print the settings that differ between the config.sh of two perl build
# trees. A build takes what is installed on its day: on 2026-12-23 the pager
# had become /usr/local/bin/less, and make had lost its directory, which
# stopped the build in cpan/Encode. The recipe keeps the tree of the build
# before as <tree>.old.<pid>.
#   perl-config-diff.sh <old tree> <new tree>
# Left out: the lines that differ in every run (the time, the arguments) and
# the two the recipe sets on purpose (optimize, ccdlflags). Exit 1 when a
# line is printed, 2 when a tree has no config.sh.
if [ $# -ne 2 ]; then
  echo "usage: perl-config-diff.sh <old tree> <new tree>" >&2
  exit 2
fi
for t in "$1" "$2"; do
  if [ ! -f "$t/config.sh" ]; then
    echo "perl-config-diff.sh: no config.sh in $t" >&2
    exit 2
  fi
done
w=${TMPDIR:-/var/tmp}/perl-config-diff.$$
mkdir "$w" || exit 2
skip='^(cf_time|config_arg[0-9]*|config_argc|config_args|ccdlflags|optimize)='
grep -v -E "$skip" "$1/config.sh" | grep -v '^#' | sort > "$w/old"
grep -v -E "$skip" "$2/config.sh" | grep -v '^#' | sort > "$w/new"
diff "$w/old" "$w/new" | grep '^[<>]' > "$w/out"
rc=0
if [ -s "$w/out" ]; then
  cat "$w/out"
  rc=1
fi
rm -f "$w/old" "$w/new" "$w/out"
rmdir "$w"
exit $rc

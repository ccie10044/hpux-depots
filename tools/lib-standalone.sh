#!/bin/sh
# lib-standalone.sh <helper library> <library.a>...
#
# Make static libraries that others will link stand on their own.
#
# The recipes compile with printf and other functions of a helper library
# (libhpuxc99.a or libhpuxlibc.a, made by tools/hpuxc99.sh and hpuxlibc.sh). A
# program of the package has them linked in. A library only names them, and
# whoever links it without the helper gets "Unsatisfied symbols: hpux_fprintf"
# (libintl.a, 2026-12-27). Where a library names one, the helper's objects are
# put into it; the linker takes from them what a program needs.
#
# Exit 0: every library stands on its own. Exit 1: one does not. Exit 2: usage.
PATH=/usr/ccs/bin:/usr/bin
export PATH
[ $# -ge 2 ] || { echo "usage: lib-standalone.sh <helper library> <library.a>..." >&2; exit 2; }
H=$1
shift
for a in "$H" "$@"; do
  [ -r "$a" ] || { echo "lib-standalone.sh: cannot read $a" >&2; exit 2; }
done
W=$(dirname "$H")/standalone.$$
mkdir "$W" || exit 1

# names <library>: "D name" for each function it has, "U name" for each it lacks
names() {
  nm -p "$1" 2>/dev/null | awk 'NF >= 3 && $(NF-1) ~ /^[A-Z]$/ { print ($(NF-1) == "U" ? "U" : "D"), $NF }' | sort -u
}
# needs <library>: functions of the helper that it names and does not have
needs() {
  names "$1" > "$W/lib"
  awk 'FILENAME == ARGV[1] { if ($1 == "D") helper[$2] = 1; next }
       $1 == "D" { have[$2] = 1; next }
       { want[$2] = 1 }
       END { for (n in want) if ((n in helper) && !(n in have)) print n }' "$W/helper" "$W/lib" | sort | tr '\n' ' '
}

names "$H" > "$W/helper"
grep '^D ' "$W/helper" > /dev/null || { echo "lib-standalone.sh: FAIL, no functions found in $H"; exit 1; }
(cd "$W" && ar x "$H") || exit 1
for a in "$@"; do
  n=$(needs "$a")
  if [ -z "$n" ]; then
    echo "lib-standalone.sh: $(basename "$a") needs nothing"
    continue
  fi
  ar rc "$a" "$W"/*.o && ranlib "$a" || { echo "lib-standalone.sh: FAIL, ar $a"; exit 1; }
  left=$(needs "$a")
  [ -z "$left" ] || { echo "lib-standalone.sh: FAIL, $a still needs $left"; exit 1; }
  echo "lib-standalone.sh: $(basename "$a") got the helper's objects, for $n"
done
exit 0

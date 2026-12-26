#!/usr/bin/sh
# A recipe names its tools at the top (CC=/opt/gcc95/bin/gcc) and, further
# down, unsets what a build would take from the environment of whoever
# started it (unset CC CFLAGS CPPFLAGS ...). The second list took the
# recipe's own CC with it: the first run of recipes/autoconf stopped in its
# first second with "REFUSE: no " and an empty name (2026-12-25).
#
#   unset-own.sh <file>...
#
# lists every "unset NAME" of a shell file where NAME was set on an earlier
# line and is used on a later one ($NAME or ${NAME...}) before it is set
# again. Only an assignment at the start of a line counts as setting, and
# only a line that begins with "unset" as unsetting. A line that means it
# carries the words "unset-own: ok" in a comment. The exit status is 1 when
# a line is listed, and 2 without an argument or for a file that cannot be
# read.
if [ $# -eq 0 ]; then
  echo "usage: unset-own.sh <file>..." >&2
  exit 2
fi
found=0
for f in "$@"; do
  if [ ! -r "$f" ]; then
    echo "unset-own.sh: cannot read $f" >&2
    exit 2
  fi
  hits=$(awk -v file="$f" '
    { line[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        s = line[i]
        if (s !~ /^[ \t]*unset[ \t]/ || s ~ /unset-own: ok/) continue
        sub(/#.*$/, "", s)
        n = split(s, w, /[ \t;]+/)
        seen = 0
        for (k = 1; k <= n; k++) {
          name = w[k]
          if (name == "unset") { seen = 1; continue }
          if (!seen) continue
          if (name == "||" || name == "&&") break
          if (name !~ /^[A-Za-z_][A-Za-z_0-9]*$/) continue
          set = "^[ \t]*(export[ \t]+)?" name "="
          before = 0
          for (j = 1; j < i; j++) if (line[j] ~ set) before = j
          if (!before) continue
          use1 = "[$]" name "([^A-Za-z_0-9]|$)"
          use2 = "[$][{]" name "[^A-Za-z_0-9]"
          for (j = i + 1; j <= NR; j++) {
            if (line[j] ~ set) break
            if (line[j] ~ /^[ \t]*#/) continue
            if (line[j] ~ use1 || line[j] ~ use2) {
              print file ":" i ": unset " name ", which line " before " set and line " j " uses"
              break
            }
          }
        }
      }
    }' "$f")
  if [ -n "$hits" ]; then
    printf '%s\n' "$hits"
    found=1
  fi
done
if [ $found = 1 ]; then
  echo "unset-own.sh: the recipe unsets a variable of its own; set it again behind the unset, or take it out of the list" >&2
  exit 1
fi
exit 0

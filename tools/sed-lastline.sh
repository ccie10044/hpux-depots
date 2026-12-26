#!/usr/bin/sh
# HP-UX sed prints nothing for a last line that does not end in a newline:
#
#   printf 'a b ' | sed 's/ $//'         prints nothing
#   printf 'one\ntwo' | sed 's/o/0/'     prints "0ne" and drops "two"
#
# awk and grep read such a line. recipes/libxml2/build.sh joined lines with
# tr '\n' ' ', trimmed the result with sed and compared an empty string
# (2026-12-25, the second run of that recipe).
#
#   sed-lastline.sh <script>...
#
# lists the lines of the scripts where sed reads straight from a tr that
# takes the newlines away, or from a printf whose format does not end in \n.
# The exit status is 1 when a line is listed, and 2 without an argument or
# for a file that cannot be read.
if [ $# -eq 0 ]; then
  echo "usage: sed-lastline.sh <script>..." >&2
  exit 2
fi
TR="tr +(-d +)?'\\\\n'[^|]*\\| *sed( |\$)"
PF1="printf +('%s'|\"%s\"|%s) [^|]*\\| *sed( |\$)"
PF2="printf +'[^']*[^n]' *\\| *sed( |\$)"
found=0
for f in "$@"; do
  if [ ! -r "$f" ]; then
    echo "sed-lastline.sh: cannot read $f" >&2
    exit 2
  fi
  hits=$(grep -n -E "$TR|$PF1|$PF2" "$f" | grep -v -E '^[0-9]+:[ 	]*#' || true)
  if [ -n "$hits" ]; then
    printf '%s\n' "$hits" | while read -r line; do
      printf '%s\n' "$f:$line"
    done
    found=1
  fi
done
if [ $found = 1 ]; then
  echo "sed-lastline.sh: HP-UX sed drops a last line without a newline; join with echo \$(...) or awk" >&2
  exit 1
fi
exit 0

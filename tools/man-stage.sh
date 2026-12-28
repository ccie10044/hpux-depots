#!/usr/bin/sh
# Make the manual pages of a staged package fit for HP-UX 11.11, in place,
# and check them. One line in a recipe, after "make install":
#
#   sh /sd/xfer/tools/man-stage.sh "$P"
#   sh /sd/xfer/tools/man-stage.sh -x mandoc_char.7 "$P"
#
# A page in the mdoc macros of the BSDs (it has a .Dd line), which HP's nroff
# does not have, is turned into the man macros by "mandoc -Tman" first; that
# is the mandoc of the installed depot (recipes/mandoc).
# Every page under <directory>/share/man goes through tools/man-hpux.pl -s;
# a page it refuses stops the build. -x names a page that may keep signs
# HP's nroff does not have (it is filtered without -s) and can be given more
# than once. Then tools/man-scan.pl reads the source of all pages, and
# tools/man-check.pl prints each the way HP's man does. A page that either
# of them lists stops the build, -x or not.
#
# A page that is a link is left alone; the file it points to is done once.
# Running this twice changes nothing the second time.
set -e
PERL=/opt/perl/bin/perl
MANDOC=/opt/mandoc/bin/mandoc
TOOLS=/sd/xfer/tools
loose=
while [ "$1" = -x ]; do
  loose="$loose $2 "
  shift 2
done
M="$1/share/man"
if [ $# != 1 ] || [ ! -d "$M" ]; then
  echo "man-stage.sh: no directory $M"
  exit 2
fi
n=0
changed=0
mdoc=0
for f in "$M"/man?/* "$M"/man??/*; do
  if [ ! -f "$f" ] || [ -h "$f" ]; then
    continue
  fi
  strict=-s
  case "$loose" in
  *" $(basename "$f") "*) strict= ;;
  esac
  if grep '^\.Dd' "$f" > /dev/null; then
    "$MANDOC" -Tman "$f" > "$f.hpux" ||
      { echo "man-stage.sh: mandoc -Tman refused $f"; exit 1; }
    grep '^\.TH ' "$f.hpux" > /dev/null ||
      { echo "man-stage.sh: mandoc -Tman wrote no .TH line for $f"; exit 1; }
    # mandoc lets a name like .depend begin a line. HP's nroff reads two letters
    # of it: ".de pend" begins a macro, and the rest of the page is gone.
    sed 's/^\.[a-z][a-z][a-z]/\\\&&/' "$f.hpux" > "$f"
    rm -f "$f.hpux"
    mdoc=$((mdoc + 1))
  fi
  "$PERL" "$TOOLS/man-hpux.pl" $strict < "$f" > "$f.hpux" ||
    { echo "man-stage.sh: tools/man-hpux.pl refused $f"; exit 1; }
  [ -s "$f.hpux" ] || { echo "man-stage.sh: nothing left of $f"; exit 1; }
  cmp -s "$f" "$f.hpux" || changed=$((changed + 1))
  mv "$f.hpux" "$f"
  chmod 644 "$f"
  n=$((n + 1))
done
echo "man-stage.sh: $n pages, $changed changed for HP's nroff, $mdoc of them from mdoc"
[ "$n" -gt 0 ]
"$PERL" "$TOOLS/man-scan.pl" "$M"
"$PERL" "$TOOLS/man-check.pl" "$M"

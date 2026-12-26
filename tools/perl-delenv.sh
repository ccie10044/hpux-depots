#!/usr/bin/sh
# HP-UX 11.11 has no unsetenv(), and a perl built there deletes an
# environment variable with putenv("NAME="): the name stays, with an empty
# value, and a name that was never set appears.
#
#   perl -e 'delete $ENV{FOO}; exec "/usr/bin/env"'      prints FOO=
#
# The same happens at the end of a "local $ENV{FOO}". A program that asks
# only whether a name is set then takes the empty value for a setting:
# recipes/libxml2/run.pl deleted XML_DEBUG_CATALOG, and every xmllint of the
# smoke test printed "Catalogs cleanup" (2026-12-25, the third run of that
# recipe). The perl of recipes/perl is patched; the one installed before
# that patch is not, and a helper cannot know which one runs it.
#
# What works with both: take the names out of a copy and assign the copy,
# which empties the environment first.
#
#   my %env = %ENV; delete @env{qw(FOO BAR)}; %ENV = %env;
#
#   perl-delenv.sh <file>...
#
# lists the lines that delete from %ENV, undef an element of it or make one
# local. A line that has to do it (the test of the patch in
# recipes/perl/build.sh) carries the words "perl-delenv: ok" in a comment
# on the same line. The exit status is 1 when a line is listed, and 2
# without an argument or for a file that cannot be read.
if [ $# -eq 0 ]; then
  echo "usage: perl-delenv.sh <file>..." >&2
  exit 2
fi
PAT='delete +(local +)?[$@]ENV *[{]|undef +[$]ENV *[{]|local +[$@]ENV *[{]'
found=0
for f in "$@"; do
  if [ ! -r "$f" ]; then
    echo "perl-delenv.sh: cannot read $f" >&2
    exit 2
  fi
  hits=$(grep -n -E "$PAT" "$f" | grep -v -E '^[0-9]+:[ 	]*#' | grep -v 'perl-delenv: ok' || true)
  if [ -n "$hits" ]; then
    printf '%s\n' "$hits" | while read -r line; do
      printf '%s\n' "$f:$line"
    done
    found=1
  fi
done
if [ $found = 1 ]; then
  echo "perl-delenv.sh: perl without unsetenv() leaves NAME= behind; delete from a copy and assign it to %ENV" >&2
  exit 1
fi
exit 0

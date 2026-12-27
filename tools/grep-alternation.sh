#!/usr/bin/sh
# Find a grep or sed in a script whose pattern has "\|". GNU grep takes that
# for "or"; HP's grep and sed of 11.11 look for the two characters, so the
# command finds nothing, and a recipe under "set -e" ends there without a
# word. Write grep -E 'a|b', or sed with two expressions.
#
#   grep-alternation.sh recipes/tcsh/build.sh ...
#
# Comment lines are left out, and so are lines that name another grep or sed
# by a path (/opt/ggrep/bin/grep). The exit status is 1 when a line is found.
awk '
/^[ \t]*#/ { next }
/(^|[ \t(`;|&])(grep|sed)[ \t][^;]*\\\|/ && !/(^|[ \t(`;|&])grep[ \t]+-[a-zA-Z]*[EF]/ {
	print FILENAME ":" FNR ": " $0
	found = 1
}
END { exit found }' "$@"

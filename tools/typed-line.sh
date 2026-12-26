#!/bin/sh
# typed-line.sh FILE...: list the "tmux send-keys" lines of a recipe whose
# typed text may be longer than a pane takes.
#
# A shell in a tmux pane on 11.11 gets 253 characters of a typed line; the
# rest is dropped, with no message. recipes/lynx typed 255 characters that
# ended in "echo lynx-exit-$rc", and the screen read "lynx-exit-$".
#
# The text after "send-keys" is measured with each $NAME and ${NAME} counted
# as 40 characters, the length of a path under /build, and \$ as one. A line
# that comes to more than 200 is printed with its number and the estimate.
# The cure is a file: write the command into the scratch directory and type
# "sh <file>".
#
# Exit 0: no such line. Exit 1: at least one. Exit 2: a file is missing.
#
# Runs on the workstation, beside sh -n and tools/sh-subshell.sh.

if [ $# -eq 0 ]; then
  echo "usage: typed-line.sh FILE..." >&2
  exit 2
fi
for f in "$@"; do
  if [ ! -f "$f" ]; then
    echo "typed-line.sh: $f: no such file" >&2
    exit 2
  fi
done

awk '
/^[ \t]*#/ { next }
/send-keys/ {
  s = $0
  sub(/^.*send-keys/, "", s)
  gsub(/\\\$/, "D", s)
  n = gsub(/\$\{[^}]*\}|\$[A-Za-z_][A-Za-z_0-9]*/, "", s)
  len = length(s) + 40 * n
  if (len > 200) {
    printf "%s:%d: about %d characters typed (%d variables)\n", FILENAME, FNR, len, n
    bad = 1
  }
}
END { exit bad ? 1 : 0 }
' "$@"

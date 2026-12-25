#!/usr/bin/sh
# Compare a package's test-suite log with the log of the run before it, after
# a rebuild. tools/make-check.sh keeps the log before as <log>.prev.
#   suite-compare.sh <name>...
# reads /build/log/<name>-check.log and /build/log/<name>-check.log.prev.
# For each it prints the totals an automake suite writes, then the result
# lines (PASS:, FAIL:, SKIP:, XFAIL:, XPASS:, ERROR:) that are in one log and
# not in the other, then every result line of the new log that is not PASS or
# SKIP. Exit 1 when a result line differs, 2 when a log is missing.
if [ $# -lt 1 ]; then
  echo "usage: suite-compare.sh <name>..." >&2
  exit 2
fi
t=${TMPDIR:-/var/tmp}/suite-compare.$$
rc=0
for name in "$@"; do
  new=/build/log/$name-check.log
  old=$new.prev
  echo "=== $name"
  if [ ! -f "$old" ] || [ ! -f "$new" ]; then
    echo "suite-compare.sh: need $old and $new" >&2
    rc=2
    continue
  fi
  for f in "$old" "$new"; do
    echo "$f:"
    grep -E "^# (TOTAL|PASS|SKIP|XFAIL|FAIL|XPASS|ERROR):" "$f" | tr '\n' ' '
    echo
  done
  grep -E "^(PASS|FAIL|SKIP|XFAIL|XPASS|ERROR): " "$old" | sort > "$t.old"
  grep -E "^(PASS|FAIL|SKIP|XFAIL|XPASS|ERROR): " "$new" | sort > "$t.new"
  echo "result lines: `grep -c '' "$t.old"` before, `grep -c '' "$t.new"` now"
  diff "$t.old" "$t.new" | grep '^[<>]' > "$t.diff"
  if [ -s "$t.diff" ]; then
    echo "differing (< before, > now):"
    cat "$t.diff"
    [ $rc = 2 ] || rc=1
  else
    echo "no result line differs"
  fi
  echo "not PASS or SKIP now:"
  grep -v -E "^(PASS|SKIP): " "$t.new"
  rm -f "$t.old" "$t.new" "$t.diff"
done
exit $rc

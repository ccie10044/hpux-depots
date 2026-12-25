#!/usr/bin/sh
# List the lines of a test suite's files that name a system path, to be read
# before the suite runs for the first time. The suites here run as root, and
# on 2026-12-24 Lua's files.lua, which opens /dev/full for writing, created a
# regular file of that name: 11.11 has no such device. This script only reads.
#   suite-scan.sh <dir> [<dir> ...]
# Four lists for each directory: devices other than the usual ones, calls and
# redirections that write under a system directory, uses of /tmp, and the
# files that start dd. A suite with a dd in it is not run until the owner of
# the host has said so: on 2026-12-24 jq's tests/shtest was run without that, and it started
# "dd if=/dev/urandom" (which 11.11 does not have, so dd read nothing). That
# file has no suffix and this script did not read it then; files without a
# suffix are read now.
for d in "$@"; do
  [ -d "$d" ] || { echo "no directory $d"; continue; }
  echo "=== $d: `find $d -type f | wc -l | tr -d ' '` files"
  find $d -type f \( -name '*.c' -o -name '*.h' -o -name '*.sh' -o -name '*.t' -o -name '*.pl' -o -name '*.lua' -o -name '*.m4' -o -name '*.test' -o -name '*.in' -o -name '*.at' -o -name 'Makefile' -o ! -name '*.*' \) -print > /build/tmp/suite-scan.$$
  echo "--- /dev names other than null, tty, zero, stdin/out/err, urandom/random"
  xargs grep -n -E '/dev/[a-z]' < /build/tmp/suite-scan.$$ 2>/dev/null | grep -v -E '/dev/(null|tty|zero|stdin|stdout|stderr|urandom|random|fd)' | cut -c1-150 | head -n 20
  echo "--- writes that name /etc, /usr, /var, /opt or the root"
  xargs grep -n -E '(fopen|open|creat|mkdir|rename|unlink|remove|rmdir|chmod|chown|symlink|link) *\( *"/(etc|usr|var|opt|sbin|bin|stand)?[/"]|> */(etc|usr|var|opt|sbin|bin|stand)/' < /build/tmp/suite-scan.$$ 2>/dev/null | cut -c1-150 | head -n 20
  echo "--- /tmp"
  xargs grep -l -E '"/tmp|/tmp/|TMPDIR' < /build/tmp/suite-scan.$$ 2>/dev/null | wc -l | tr -d ' '
  xargs grep -n -E '"/tmp|> */tmp/|/tmp/[a-zA-Z]' < /build/tmp/suite-scan.$$ 2>/dev/null | cut -c1-150 | head -n 12
  echo "--- dd: files that start it"
  xargs grep -l -E '(^|[^A-Za-z0-9_./-])dd +(if|of|bs|count|conv|seek|skip|iflag|oflag|status)=' < /build/tmp/suite-scan.$$ 2>/dev/null | wc -l | tr -d ' '
  xargs grep -n -E '(^|[^A-Za-z0-9_./-])dd +(if|of|bs|count|conv|seek|skip|iflag|oflag|status)=' < /build/tmp/suite-scan.$$ 2>/dev/null | cut -c1-150 | head -n 12
  rm -f /build/tmp/suite-scan.$$
done

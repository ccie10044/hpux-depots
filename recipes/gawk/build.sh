#!/bin/sh
# Build GNU awk 5.4.2. HP awk stops on long input lines and has no gensub, asort or strftime.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gawk-build.status' EXIT
VER=5.4.2
SRC=/build/src/gawk-${VER}
STAGE=/build/pkg/gawk-${VER}
DEPOT=/build/depots/gawk-${VER}
PSF=/build/src/gawk.psf
P="$STAGE/opt/gawk"
T=/build/tmp/gawk-check.$$
# GCC 9.5.0 from recipes/gcc95. gcc 4.6.1 miscompiles the GNU regex code at
# -O2 on this target: a pattern with a group fails with "Unmatched ( or \(".
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The 11.11 printf does not know the C99 length modifiers this package prints
# with: "%jd" comes out as "jd". tools/hpuxc99.c does, and the package is
# compiled so that all its printf calls go there.
C99=/build/stage/gawk-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/gawk-${VER}.tar.gz
cd "$SRC"

# 11.11 has putenv() and no setenv() or unsetenv(), and gawk 5.4 no longer
# carries its own. replace.c is where gawk keeps such replacements.
cat /sd/xfer/recipes/gawk-setenv.c >> replace.c
# No MPFR, readline or loadable extensions: the program then needs nothing
# outside /usr/lib.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/gawk --disable-nls --disable-mpfr --disable-extensions --without-readline
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree.
X="$P/bin/gawk"
"$X" --version | head -1
mkdir -p "$T"
eq "$("$X" 'BEGIN { printf "%.3f %d %s\n", 2/3, 2^31 + 1, toupper("abc") }')" "0.667 2147483649 ABC" "arithmetic and printf"
eq "$("$X" 'BEGIN { print 2^53 }')" "9007199254740992" "integer output past 32 bits"
# The 11.11 printf has no %F. configure finds one, PRINTF_HAS_F_FORMAT, because
# its test is compiled with hpuxc99.h; gawk then hands %F to printf as it is.
eq "$("$X" 'BEGIN { printf "%F %.2F\n", 123.45, 1e10 }')" "123.450000 10000000000.00" "printf %F"
eq "$(echo 'a b c' | "$X" '{ print $NF, NF }')" "c 3" "fields"
eq "$("$X" 'BEGIN { print gensub(/(a+)(b+)/, "\\2\\1", "g", "aabb abb") }')" "bbaa bba" "gensub"
eq "$("$X" 'BEGIN { a["x"] = 3; a["y"] = 1; a["z"] = 2; n = asort(a, b); print n, b[1], b[2], b[3] }')" "3 1 2 3" "asort"
eq "$("$X" 'BEGIN { print strftime("%Y-%m-%d %H:%M", 31536000, 1) }')" "1971-01-01 00:00" "strftime"
eq "$("$X" 'BEGIN { "echo hi" | getline x; print x }')" "hi" "getline from a command"
eq "$(printf '3\n1\n2\n' | "$X" '{ s += $1 } END { print s, NR }')" "6 3" "sum"
eq "$("$X" 'BEGIN { ENVIRON["GAWK_T"] = "v"; "echo $GAWK_T" | getline x; print x }')" "v" "ENVIRON reaches a child"
# A 20,003-byte record.
"$X" 'BEGIN { for (i = 0; i < 2000; i++) printf "0123456789"; print "END" }' > "$T/long"
eq "$("$X" '{ print length($0), substr($0, 19999) }' "$T/long")" "20003 89END" "long record"
rm -f "$T/long"
rmdir "$T"
# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# And no object of the package may call the libc printf family by its own
# name: every format has to go through hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"

cp /sd/xfer/recipes/gawk.psf "$PSF"
for cs in gawk.configure gawk.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gawk-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gawk-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gawk-build.status
trap - EXIT

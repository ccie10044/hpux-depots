#!/bin/sh
# Build GNU sed 4.10. HP sed has no -i and no -E.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gsed-build.status' EXIT
VER=4.10
SRC=/build/src/sed-${VER}
STAGE=/build/pkg/gsed-${VER}
DEPOT=/build/depots/gsed-${VER}
PSF=/build/src/gsed.psf
P="$STAGE/opt/gsed"
T=/build/tmp/gsed-check.$$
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
C99=/build/stage/gsed-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/sed-${VER}.tar.gz
cd "$SRC"

# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t over the 32-bit libc
# functions (recipes/gpatch). time_t is 32 bits on 11.11, so no year 2038.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/gsed --disable-nls --disable-acl --without-selinux --disable-year2038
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
X="$P/bin/sed"
"$X" --version | head -1
mkdir -p "$T"
printf 'one\ntwo\nthree\n' > "$T/f"
chmod 640 "$T/f"
"$X" -i 's/two/TWO/' "$T/f"
eq "$(tr '\n' ' ' < "$T/f")" "one TWO three " "edit in place"
eq "$(ls -l "$T/f" | cut -c1-10)" "-rw-r-----" "edit in place keeps the mode"
"$X" -i.bak 's/one/1/' "$T/f"
eq "$(head -1 "$T/f") $(head -1 "$T/f.bak")" "1 one" "edit in place with a backup"
eq "$(printf 'one\ntwo\nthree\n' | "$X" -n '2,3p' | tr '\n' ' ')" "two three " "line range"
eq "$(echo 'aaa bbb' | "$X" -E 's/(a+) (b+)/\2 \1/')" "bbb aaa" "extended regexp"
eq "$(echo hello | "$X" 'y/el/ip/')" "hippo" "transliterate"
eq "$(printf 'a\nb\n' | "$X" 'N;s/\n/+/')" "a+b" "join lines"
eq "$(echo x | "$X" 's/x/a\nb/' | wc -l | tr -d ' ')" "2" "newline in the replacement"
# A 20,003-byte line.
awk 'BEGIN { for (i = 0; i < 2000; i++) printf "0123456789"; print "END" }' > "$T/long"
eq "$("$X" 's/END$/DONE/' "$T/long" | wc -c | tr -d ' ')" "20005" "long line"
rm -f "$T/f" "$T/f.bak" "$T/long"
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
# Nor may a program take its name from the 32-bit pstat_getproc.
sh /sd/xfer/tools/depot-pstat.sh "$P"

cp /sd/xfer/recipes/gsed.psf "$PSF"
for cs in gsed.configure gsed.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gsed-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gsed-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gsed-build.status
trap - EXIT

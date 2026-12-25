#!/bin/sh
# Build GNU patch 2.8.1. The HP patch (PHCO_36507, 2007) cannot read unified diffs.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gpatch-build.status' EXIT
VER=2.8.1
SRC=/build/src/patch-${VER}
STAGE=/build/pkg/gpatch-${VER}
DEPOT=/build/depots/gpatch-${VER}
PSF=/build/src/gpatch.psf
P="$STAGE/opt/gpatch"
T=/build/tmp/gpatch-check.$$
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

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
C99=/build/stage/gpatch-hpuxc99
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" -fno-tree-sra
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/patch-${VER}.tar.gz
cd "$SRC"

# time_t is 32 bits on 11.11 and there is no wider one to switch to.
# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t and links the 32-bit libc
# functions, and patch then finds no patch in any input.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
CC="$CC" CFLAGS="$OPT" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/gpatch --disable-year2038
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree: apply a unified diff, then reverse it.
X="$P/bin/patch"
"$X" --version | head -1
mkdir -p "$T"
printf 'one\ntwo\nthree\n' > "$T/f"
printf 'one\n2\nthree\nfour\n' > "$T/want"
cat > "$T/u.diff" << 'EOF'
--- f
+++ f
@@ -1,3 +1,4 @@
 one
-two
+2
 three
+four
EOF
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd "$T" && "$X" -p0 < u.diff) || exit 1
cmp "$T/f" "$T/want"
(cd "$T" && "$X" -p0 -R < u.diff) || exit 1
printf 'one\ntwo\nthree\n' | cmp - "$T/f"
# The hunk messages print their numbers with %jd.
printf 'zero\nzero\none\ntwo\nthree\n' > "$T/f"
got=$(cd "$T" && "$X" -p0 < u.diff | tail -1)
if [ "$got" != "Hunk #1 succeeded at 3 (offset 2 lines)." ]; then
  echo "SMOKE FAIL: hunk message: got [$got]"
  exit 1
fi
rm -f "$T/f" "$T/want" "$T/u.diff" "$T/f.orig"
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

cp /sd/xfer/recipes/gpatch.psf "$PSF"
for cs in gpatch.configure gpatch.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gpatch-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gpatch-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gpatch-build.status
trap - EXIT

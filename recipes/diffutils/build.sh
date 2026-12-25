#!/bin/sh
# Build GNU diffutils 3.12. HP diff has no -u, so it cannot write the unified diffs GNU patch and git read.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/diffutils-build.status' EXIT
VER=3.12
SRC=/build/src/diffutils-${VER}
STAGE=/build/pkg/diffutils-${VER}
DEPOT=/build/depots/diffutils-${VER}
PSF=/build/src/diffutils.psf
P="$STAGE/opt/diffutils"
T=/build/tmp/diffutils-check.$$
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
C99=/build/stage/diffutils-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/diffutils-${VER}.tar.gz
cd "$SRC"
# 11.11 has no O_NOFOLLOW, and diff --no-dereference relies on it: a symbolic
# link named on the command line was followed. The patch looks before diff
# opens the file.
/usr/bin/patch -p0 src/diff.c < /sd/xfer/recipes/diffutils-no-dereference.patch
grep "HP-UX 11.11 has no O_NOFOLLOW" src/diff.c > /dev/null

# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t over the 32-bit libc
# functions (recipes/gpatch). time_t is 32 bits on 11.11, so no year 2038.
# gl_cv_func_snprintf_retval_c99=no is the truth about the libc snprintf, which
# returns -1 when the output does not fit. configure's test cannot see it
# through hpuxc99.h and GCC 9. Here only gnulib's own tests compile the file
# that needs to know, vasnprintf.c.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/diffutils --disable-nls --disable-year2038 \
  gl_cv_func_snprintf_retval_c99=no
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
X="$P/bin"
"$X/diff" --version | head -1
mkdir -p "$T/d1" "$T/d2"
printf 'one\ntwo\nthree\n' > "$T/a"
printf 'one\nTWO\nthree\nfour\n' > "$T/b"
# diff and cmp exit 1 when the files differ.
rc=0
"$X/diff" -u "$T/a" "$T/b" > "$T/u.diff" || rc=$?
eq "$rc" "1" "diff exit status"
eq "$(grep -c '^[-+][^-+]' "$T/u.diff")" "3" "unified diff"
rc=0
"$X/cmp" -s "$T/a" "$T/b" || rc=$?
eq "$rc" "1" "cmp exit status"
"$X/cmp" "$T/a" "$T/a"
cp "$T/a" "$T/d1/f"
cp "$T/b" "$T/d2/f"
cp "$T/a" "$T/d1/same"
cp "$T/a" "$T/d2/same"
rc=0
out=$("$X/diff" -rq "$T/d1" "$T/d2") || rc=$?
eq "$rc $out" "1 Files $T/d1/f and $T/d2/f differ" "recursive diff"
# --no-dereference compares the links, not the files they name.
ln -s a "$T/la"
ln -s b "$T/lb"
rc=0
out=$("$X/diff" --no-dereference "$T/la" "$T/lb") || rc=$?
eq "$rc $out" "1 Symbolic links '$T/la' -> 'a' and '$T/lb' -> 'b' differ" "no-dereference"
# diff3 and sdiff start "diff" by that name, and on 11.11 the name finds HP's
# /usr/bin/diff, which stops at the first GNU option. The packaged copies are
# compiled to start /opt/diffutils/bin/diff. The copies in the build tree go
# back to the bare name, because the package's test suite runs them from there
# before anything is installed.
cd "$SRC/src"
mv paths.h paths.h.tree
"$MAKE" gdiff=/opt/diffutils/bin/diff paths.h
rm -f diff3.o sdiff.o
"$MAKE" diff3 sdiff
for b in diff3 sdiff; do
  if strings -a "$b" | grep '^/opt/diffutils/bin/diff$' > /dev/null; then
    cp "$b" "$P/bin/$b"
  else
    echo "SMOKE FAIL: $b does not name /opt/diffutils/bin/diff"
    exit 1
  fi
done
mv paths.h.tree paths.h
rm -f diff3.o sdiff.o
"$MAKE" diff3 sdiff
cd "$SRC"
# That path is not there before swinstall, so the test names the staged diff.
printf 'a\nb\nc\n' > "$T/older"
printf 'A\nb\nc\n' > "$T/mine"
printf 'a\nb\nC\n' > "$T/yours"
eq "$("$X/diff3" --diff-program="$X/diff" -m "$T/mine" "$T/older" "$T/yours" | tr '\n' ' ')" "A b C " "diff3 merge"
eq "$("$X/sdiff" --diff-program="$X/diff" -s "$T/a" "$T/b" | wc -l | tr -d ' ')" "2" "sdiff"
# -I takes a regular expression: with the changed lines matching, no difference.
"$X/diff" -I '^\(t\|T\)[wW][oO]$' -I '^fo\(u\)r$' "$T/a" "$T/b"
# GNU patch applies what GNU diff wrote.
if [ -x /usr/local/bin/gpatch ]; then
  cp "$T/a" "$T/c"
  # HP's sh does not stop a "set -e" script at a failed ( ... ).
  (cd "$T" && /usr/local/bin/gpatch -s c < u.diff) || exit 1
  cmp "$T/c" "$T/b"
fi
rm -f "$T/a" "$T/b" "$T/c" "$T/c.orig" "$T/u.diff" "$T/older" "$T/mine" "$T/yours" "$T/la" "$T/lb"
rm -f "$T/d1/f" "$T/d1/same" "$T/d2/f" "$T/d2/same"
rmdir "$T/d1" "$T/d2" "$T"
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
# Nor may one match file names with the libc fnmatch (tools/depot-fnmatch.sh).
sh /sd/xfer/tools/depot-fnmatch.sh "$P"

cp /sd/xfer/recipes/diffutils.psf "$PSF"
for cs in diffutils.configure diffutils.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/diffutils-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/diffutils-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/diffutils-build.status
trap - EXIT

#!/bin/sh
# Build GNU findutils 4.11.0. HP find has no -maxdepth, -printf, -print0 or -delete, and HP xargs has no -0.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/findutils-build.status' EXIT
VER=4.11.0
SRC=/build/src/findutils-${VER}
STAGE=/build/pkg/findutils-${VER}
DEPOT=/build/depots/findutils-${VER}
PSF=/build/src/findutils.psf
P="$STAGE/opt/findutils"
T=/build/tmp/findutils-check.$$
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
C99=/build/stage/findutils-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# The source comes as .tar.xz only; xz is the one from the xz depot.
/usr/local/bin/xz -dc /sd/xfer/src/findutils-${VER}.tar.xz | "$GTAR" -C /build/src -xf -
cd "$SRC"

# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t over the 32-bit libc
# functions (recipes/gpatch). time_t is 32 bits on 11.11, so no year 2038.
# gnulib's vasnprintf.c calls the libc snprintf itself, and that one returns
# -1 when the output does not fit. configure's test cannot see it: the header
# sends the test to hpuxc99.c, and GCC 7 and later work out the test's answer
# at compile time. Told the answer, vasnprintf.c keeps its code for such a
# libc.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/findutils --disable-nls --without-selinux --disable-year2038 \
  gl_cv_func_snprintf_retval_c99=no
if grep '^#define HAVE_SNPRINTF_RETVAL_C99' config.h; then
  echo "configure still takes the libc snprintf for a C99 one"
  exit 1
fi
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# The manual pages, for HP's man: filtered in place, and each printed once
# the way HP's man does it.
sh /sd/xfer/tools/man-stage.sh "$P"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree.
X="$P/bin"
"$X/find" --version | head -1
mkdir -p "$T/t/a/b/c"
echo 1 > "$T/t/top.txt"
echo 22 > "$T/t/a/mid.log"
echo 333 > "$T/t/a/b/c/deep.txt"
ln -s top.txt "$T/t/link"
cd "$T/t"
eq "$("$X/find" . -maxdepth 1 -type f)" "./top.txt" "maxdepth"
eq "$("$X/find" . -name '*.txt' | sort | tr '\n' ' ')" "./a/b/c/deep.txt ./top.txt " "name"
eq "$("$X/find" . -type l -printf '%p -> %l\n')" "./link -> top.txt" "printf with a link target"
eq "$("$X/find" . -type f -printf '%s %f\n' | sort -n | tr '\n' ' ')" "2 top.txt 3 mid.log 4 deep.txt " "printf with sizes"
eq "$("$X/find" . -regex '.*/[a-z]+\.log')" "./a/mid.log" "regex"
eq "$("$X/find" . -regextype posix-extended -regex '\./(a)/mid\.(log|txt)')" "./a/mid.log" "regex with groups"
eq "$("$X/find" . -type f -print0 | "$X/xargs" -0 cat | sort | tr '\n' ' ')" "1 22 333 " "print0 into xargs -0"
eq "$("$X/find" . -type f -exec echo {} + | wc -l | tr -d ' ')" "1" "exec with +"
eq "$(printf 'a b\nc\n' | "$X/xargs" -n 1 echo x | tr '\n' ' ')" "x a x b x c " "xargs -n"
"$X/find" "$T/t/a/b/c" -type f -name deep.txt -delete
eq "$(ls "$T/t/a/b/c" | wc -l | tr -d ' ')" "0" "delete"
cd "$SRC"
rm -f "$T/t/top.txt" "$T/t/a/mid.log" "$T/t/link"
rmdir "$T/t/a/b/c" "$T/t/a/b" "$T/t/a" "$T/t" "$T"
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

cp /sd/xfer/recipes/findutils.psf "$PSF"
for cs in findutils.configure findutils.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/findutils-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/findutils-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/findutils-build.status
trap - EXIT

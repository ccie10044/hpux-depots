#!/bin/sh
# Build xz 5.8.5 with the 32-bit Porting Centre gcc and package an SD depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/xz-build.status' EXIT
VER=5.8.5
SRC=/build/src/xz-${VER}
STAGE=/build/pkg/xz-${VER}
DEPOT=/build/depots/xz-${VER}
PSF=/build/src/xz.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# A rerun keeps the previous trees instead of deleting them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/xz-${VER}.tar.gz
# 11.11 <sys/resource.h> has RLIM_INFINITY and not RLIM_SAVED_CUR or
# RLIM_SAVED_MAX. Those mean the saved limit does not fit in rlim_t.
# Treating them as RLIM_INFINITY matches the check in hardware.c.
/usr/bin/awk '
/#	include <sys\/resource.h>/ && !done {
  print
  print "#ifndef RLIM_SAVED_CUR"
  print "#define RLIM_SAVED_CUR RLIM_INFINITY"
  print "#endif"
  print "#ifndef RLIM_SAVED_MAX"
  print "#define RLIM_SAVED_MAX RLIM_INFINITY"
  print "#endif"
  done = 1
  next
}
{ print }
' "$SRC/src/xz/hardware.c" > "$SRC/src/xz/hardware.c.new"
mv "$SRC/src/xz/hardware.c.new" "$SRC/src/xz/hardware.c"
# HP-UX mktemp treats -d as a directory name, so `mktemp -d -t` fails and
# xzdiff exits 2. GNU mktemp still wins when that command succeeds.
/usr/bin/awk '
/tmp=`mktemp -d -t/ {
  seen = 1
  print "              tmp=`mktemp -d -t \"$prog.XXXXXXXXXX\" 2>/dev/null` || true"
  next
}
/Fallback code if mktemp is missing/ {
  print "            fi"
  print "            if test -z \"$tmp\"; then"
  print
  next
}
/^            else$/ && seen && !else_done {
  else_done = 1
  next
}
{ print }
' "$SRC/src/scripts/xzdiff.in" > "$SRC/src/scripts/xzdiff.in.new"
mv "$SRC/src/scripts/xzdiff.in.new" "$SRC/src/scripts/xzdiff.in"
cd "$SRC"
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
CC="$CC" CFLAGS="$OPT" \
  ./configure --prefix=/opt/xz --build=hppa2.0w-hp-hpux11.11 --disable-nls
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" -j1
# Link the four programs again with liblzma inside them, so xz runs before
# /opt/xz/lib is on any library path. liblzma.sl is still built and packaged.
for pd in xz/xz xzdec/xzdec xzdec/lzmadec lzmainfo/lzmainfo; do
  rm -f "src/$pd" "src/$(dirname $pd)/.libs/$(basename $pd)"
done
for d in xz xzdec lzmainfo; do
  # HP's sh does not stop a "set -e" script at a failed ( ... ).
  (cd src/$d && "$MAKE" -j1 LDFLAGS=-static-libtool-libs) || exit 1
done
"$MAKE" check
"$MAKE" install DESTDIR="$STAGE"
# The programs may load nothing outside /usr/lib.
for p in xz xzdec lzmadec lzmainfo; do
  file "$STAGE/opt/xz/bin/$p" | grep 'PA-RISC' > /dev/null
  /usr/ccs/bin/odump -sllibloadlist "$STAGE/opt/xz/bin/$p" > /build/tmp/xz-loadlist.txt
  cat /build/tmp/xz-loadlist.txt
  # Entry 0 is the program itself.
  if awk '$1 ~ /^[0-9]+$/ && $1 > 0 && $NF !~ /^\/usr\/lib\// { bad = 1 } END { exit !bad }' /build/tmp/xz-loadlist.txt; then
    echo "$p still loads a library outside /usr/lib" >&2
    exit 1
  fi
done
test -x "$STAGE/opt/xz/bin/xz"
SHLIB_PATH= "$STAGE/opt/xz/bin/xz" --version
# A round trip through the staged program.
SHLIB_PATH= "$STAGE/opt/xz/bin/xz" -c "$SRC/COPYING" | SHLIB_PATH= "$STAGE/opt/xz/bin/xz" -dc | cmp - "$SRC/COPYING"

cp /sd/xfer/recipes/xz.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in xz.configure xz.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/xz-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/xz-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/xz-build.status
trap - EXIT

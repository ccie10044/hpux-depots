#!/bin/sh
# Build pgrep/pkill 1.0 for HP-UX 11.11. Run as root on ama-hpux00.
# Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/pgrep-build.status' EXIT
VER=1.0
SRC=/build/src/pgrep-${VER}
STAGE=/build/pkg/pgrep-${VER}
DEPOT=/build/depots/pgrep-${VER}
PSF=/build/src/pgrep.psf
CC=/usr/local/pa20_32/bin/gcc
GTAR=/build/tools/gtar
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/pgrep-${VER}.tar.gz
cd "$SRC"

# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
"$CC" $OPT -D_PSTAT64 -o pgrep pgrep.c
test -x pgrep
./pgrep -l -x sshd

mkdir -p "$STAGE/opt/pgrep/bin"
cp pgrep "$STAGE/opt/pgrep/bin/pgrep"
ln -s pgrep "$STAGE/opt/pgrep/bin/pkill"
test -x "$STAGE/opt/pgrep/bin/pgrep"
"$STAGE/opt/pgrep/bin/pgrep" -l -x sshd

cp /sd/xfer/recipes/pgrep.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in pgrep.configure pgrep.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/pgrep-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/pgrep-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/pgrep-build.status
trap - EXIT

#!/bin/sh
# Build Perl 5.44.0 with the 32-bit Porting Centre gcc and package an SD depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/perl-build.status' EXIT
VER=5.44.0
SRC=/build/src/perl-${VER}
STAGE=/build/pkg/perl-${VER}
DEPOT=/build/depots/perl-${VER}
PSF=/build/src/perl.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/perl-${VER}.tar.gz
cd "$SRC"
# gcc 4.6.1 -O2 miscompiles the package-GV store in S_maybe_multideref.
# The aux slot is NULL and pp_multideref faults on $hash{key}. This
# function is the peephole pass; -O0 here leaves the rest of perl at -O2.
/usr/bin/awk '
/^static void$/ {
  line = $0
  if (getline nxt <= 0) {
    print line
    next
  }
  if (nxt ~ /S_maybe_multideref/ && !done) {
    print "/* gcc 4.6.1 -O2 on PA-RISC miscompiles the package-GV store"
    print " * in this function, so pp_multideref faults on a hash element. */"
    print "static void __attribute__((optimize(\"O0\")))"
    print nxt
    done = 1
    next
  }
  print line
  print nxt
  next
}
{ print }
' peep.c > peep.c.new && mv peep.c.new peep.c
./Configure -des \
  -Dprefix=/opt/perl \
  -Dcc="$CC" \
  -Doptimize=-O2 \
  -Dusemymalloc=n \
  -Uusenm \
  -Dusedl \
  -Dmake="$MAKE"
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/perl/bin/perl"
"$STAGE/opt/perl/bin/perl" -v

cp /sd/xfer/recipes/perl.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in perl.configure perl.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/perl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/perl-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/perl-build.status
trap - EXIT

#!/bin/sh
# Package llmc 1.0 for HP-UX 11.11. Run as root on ama-hpux00.
# llmc is one perl script, so nothing is compiled. At run time it needs the
# perl and curl depots. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/llmc-build.status' EXIT
VER=1.0
STAGE=/build/pkg/llmc-${VER}
DEPOT=/build/depots/llmc-${VER}
PSF=/build/src/llmc.psf
PERL=/opt/perl/bin/perl
PATH="/opt/perl/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

mkdir -p /build/src /build/pkg /build/depots /build/log
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done

test -x "$PERL"
test -x /opt/curl/bin/curl
mkdir -p "$STAGE/opt/llmc/bin" "$STAGE/opt/llmc/etc"
cp /sd/xfer/recipes/llmc-llmc "$STAGE/opt/llmc/bin/llmc"
chmod 755 "$STAGE/opt/llmc/bin/llmc"
cp /sd/xfer/recipes/llmc-llmc.conf.example "$STAGE/opt/llmc/etc/llmc.conf.example"
chmod 644 "$STAGE/opt/llmc/etc/llmc.conf.example"

"$PERL" -c "$STAGE/opt/llmc/bin/llmc"
v=$("$STAGE/opt/llmc/bin/llmc" --version)
[ "$v" = "llmc ${VER}" ]
# The tests run the staged script against a mock gateway on 127.0.0.1.
sh /sd/xfer/recipes/llmc-test.sh "$STAGE/opt/llmc/bin/llmc" "$PERL" < /dev/null

cp /sd/xfer/recipes/llmc.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in llmc.configure llmc.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/llmc-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/llmc-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/llmc-build.status
trap - EXIT

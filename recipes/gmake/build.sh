#!/bin/sh
# Build GNU make 4.4.1 with HP C and package an SD depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gmake-build.status' EXIT
VER=4.4.1
SRC=/build/src/make-${VER}
STAGE=/build/pkg/gmake-${VER}
DEPOT=/build/depots/gmake-${VER}
PSF=/build/src/gmake.psf
CC=/opt/ansic/bin/cc
GMAKE=/build/tools/gmake
GTAR=/build/tools/gtar

mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/make-${VER}.tar.gz
# HP C B.11.11.14 rejects a parameter whose enum is only forward-declared
# (error 1574, src/makeint.h reset_makeflags). The enum is complete in
# variable.h. An int is the same width and matches every call site.
sed -e '/^enum variable_origin;$/d' \
    -e 's/void reset_makeflags (enum variable_origin origin);/void reset_makeflags (int origin);/' \
    "$SRC/src/makeint.h" > "$SRC/src/makeint.h.new"
mv "$SRC/src/makeint.h.new" "$SRC/src/makeint.h"
sed -e 's/^reset_makeflags (enum variable_origin origin)/reset_makeflags (int origin)/' \
    "$SRC/src/main.c" > "$SRC/src/main.c.new"
mv "$SRC/src/main.c.new" "$SRC/src/main.c"
# 11.11 libc has no strtoll. make 4.4.1 includes a gnulib strtol.c that
# is not in the tarball. This is the integer parser make uses for numbers.
cat > "$SRC/src/strtoll_hpux.c" << 'EOF'
long long
strtoll (const char *nptr, char **endptr, int base)
{
  const char *s = nptr;
  int neg = 0;
  int any = 0;
  int c;
  unsigned long long acc = 0;
  unsigned long long lim;
  int cut;

  while (*s == ' ' || *s == '\t' || *s == '\n' || *s == '\r' || *s == '\f' || *s == '\v')
    s++;
  if (*s == '+')
    s++;
  else if (*s == '-')
    {
      neg = 1;
      s++;
    }
  if ((base == 0 || base == 16) && s[0] == '0' && (s[1] == 'x' || s[1] == 'X'))
    {
      s += 2;
      base = 16;
    }
  else if (base == 0 && s[0] == '0')
    base = 8;
  else if (base == 0)
    base = 10;
  lim = neg ? 9223372036854775808ULL : 9223372036854775807ULL;
  cut = (int)(lim % (unsigned)base);
  lim /= (unsigned)base;
  for (;;)
    {
      c = (unsigned char) *s;
      if (c >= '0' && c <= '9')
        c -= '0';
      else if (c >= 'a' && c <= 'z')
        c -= 'a' - 10;
      else if (c >= 'A' && c <= 'Z')
        c -= 'A' - 10;
      else
        break;
      if (c >= base)
        break;
      if (acc > lim || (acc == lim && c > cut))
        acc = 9223372036854775807ULL;
      else
        acc = acc * (unsigned)base + (unsigned)c;
      any = 1;
      s++;
    }
  if (endptr)
    *endptr = (char *) (any ? s : nptr);
  if (neg)
    return -(long long) acc;
  return (long long) acc;
}
EOF
sed -e 's|# include <strtol.c>|# include "strtoll_hpux.c"|' \
    "$SRC/src/misc.c" > "$SRC/src/misc.c.new"
mv "$SRC/src/misc.c.new" "$SRC/src/misc.c"
cd "$SRC"
CC="$CC" CFLAGS="-O -Ae +DA2.0W" \
  ./configure --prefix=/opt/gmake --build=hppa2.0w-hp-hpux11.11
"$GMAKE" -j1
"$GMAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/gmake/bin/make"
"$STAGE/opt/gmake/bin/make" --version

cp /sd/xfer/recipes/gmake.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in gmake.configure gmake.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/gmake-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gmake-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gmake-build.status
trap - EXIT

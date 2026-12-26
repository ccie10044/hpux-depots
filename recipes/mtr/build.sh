#!/bin/sh
# Build mtr 0.97 against /opt/ncurses. Run as root on ama-hpux00.
# Use the bitwizard release tarball (ships configure). GitHub tags need
# autoconf, which this host does not have yet.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/mtr-build.status' EXIT
VER=0.97
SRC=/build/src/mtr-${VER}
STAGE=/build/pkg/mtr-${VER}
DEPOT=/build/depots/mtr-${VER}
PSF=/build/src/mtr.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
NC=/opt/ncurses
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/mtr-${VER}.tar.gz
cd "$SRC"
test -f ./configure
# HP-UX 11.11 snprintf does not support the C99 %z length modifier.
# mtr builds the host column with %-zus, so the report prints "zus"
# and the loss columns never appear.
sed 's/%zus/%ds/g' ui/report.c > ui/report.c.hpux
mv ui/report.c.hpux ui/report.c
# HP-UX 11.11 has neither GNU error() nor BSD verr(). mtr's
# portability/error.c needs err.h, and configure aborts when verr is
# missing. Provide a fprintf error() and let configure keep going.
cat > portability/error.c << 'EOF'
#include <stdio.h>
#include <stdlib.h>
#include <stdarg.h>
#include <string.h>

void error(int status, int errnum, const char *format, ...)
{
  va_list ap;

  fflush(stdout);
  fprintf(stderr, "mtr: ");
  va_start(ap, format);
  vfprintf(stderr, format, ap);
  va_end(ap);
  if (errnum)
    fprintf(stderr, ": %s", strerror(errnum));
  fputc('\n', stderr);
  if (status)
    exit(status);
}
EOF
sed 's/as_fn_error $? "cannot find working error printing function" "$LINENO" 5/with_error=yes/' configure > configure.hpux
mv configure.hpux configure
chmod 755 configure
# HP-UX 11.11 has select() in sys/time.h, not sys/select.h.
# 0.97 includes it from two more files than 0.95 did, so take every file
# that names it.
for f in `grep -l '<sys/select.h>' ui/*.c ui/*.h packet/*.c packet/*.h`; do
  sed 's|<sys/select.h>|<sys/time.h>|' "$f" > "$f.hpux" && mv "$f.hpux" "$f"
done
if grep -l '<sys/select.h>' ui/*.c ui/*.h packet/*.c packet/*.h; then
  exit 1
fi
# HP-UX 11.11 has no ifaddrs.h. mtr uses getifaddrs only to resolve -I.
mkdir -p hpux
cat > hpux/ifaddrs.h << 'EOF'
#ifndef HPUX_IFADDRS_H
#define HPUX_IFADDRS_H
#include <sys/socket.h>
struct ifaddrs {
  struct ifaddrs *ifa_next;
  char *ifa_name;
  unsigned int ifa_flags;
  struct sockaddr *ifa_addr;
  struct sockaddr *ifa_netmask;
  struct sockaddr *ifa_dstaddr;
  void *ifa_data;
};
int getifaddrs(struct ifaddrs **ifap);
void freeifaddrs(struct ifaddrs *ifa);
#endif
EOF
cat > hpux/ifaddrs.c << 'EOF'
#include "ifaddrs.h"
#include <sys/ioctl.h>
#include <net/if.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <errno.h>
/* HP-UX net/if.h defines ifa_dstaddr as a macro on the kernel ifaddr. */
#ifdef ifa_dstaddr
#undef ifa_dstaddr
#endif
#ifdef ifa_broadaddr
#undef ifa_broadaddr
#endif

int getifaddrs(struct ifaddrs **ifap)
{
  int s, n, i;
  struct ifconf ifc;
  struct ifreq *req;
  struct ifaddrs *head = 0, *tail = 0, *cur;
  char *buf;
  int len = 8192;

  if (!ifap) {
    errno = EINVAL;
    return -1;
  }
  *ifap = 0;
  s = socket(AF_INET, SOCK_DGRAM, 0);
  if (s < 0)
    return -1;
  buf = malloc(len);
  if (!buf) {
    close(s);
    return -1;
  }
  ifc.ifc_len = len;
  ifc.ifc_buf = buf;
  if (ioctl(s, SIOCGIFCONF, &ifc) < 0) {
    free(buf);
    close(s);
    return -1;
  }
  close(s);
  n = ifc.ifc_len / sizeof(struct ifreq);
  req = ifc.ifc_req;
  for (i = 0; i < n; i++) {
    cur = calloc(1, sizeof(*cur));
    if (!cur) {
      freeifaddrs(head);
      free(buf);
      return -1;
    }
    cur->ifa_name = strdup(req[i].ifr_name);
    cur->ifa_addr = malloc(sizeof(struct sockaddr));
    if (!cur->ifa_name || !cur->ifa_addr) {
      free(cur->ifa_name);
      free(cur->ifa_addr);
      free(cur);
      freeifaddrs(head);
      free(buf);
      return -1;
    }
    memcpy(cur->ifa_addr, &req[i].ifr_addr, sizeof(struct sockaddr));
    if (!head)
      head = cur;
    else
      tail->ifa_next = cur;
    tail = cur;
  }
  free(buf);
  *ifap = head;
  return 0;
}

void freeifaddrs(struct ifaddrs *ifa)
{
  struct ifaddrs *next;
  while (ifa) {
    next = ifa->ifa_next;
    free(ifa->ifa_name);
    free(ifa->ifa_addr);
    free(ifa->ifa_netmask);
    free(ifa->ifa_dstaddr);
    free(ifa);
    ifa = next;
  }
}
EOF

SHLIB_PATH="${NC}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
# HP-UX 11.11 headers have no IPV6_TCLASS; IPv6 packet code still compiles.
CC="$CC" CFLAGS="$OPT -DIPV6_TCLASS=67 -DIPV6_UNICAST_HOPS=16" \
  CPPFLAGS="-I${NC}/include -I${SRC}/hpux" \
  LDFLAGS="-L${NC}/lib -Wl,+b,${NC}/lib" \
  ./configure --prefix=/opt/mtr \
    --without-gtk \
    --with-ncurses \
    --disable-ipv6 \
    LIBS="-lncursesw"
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$CC" $OPT -I"${SRC}/hpux" -c hpux/ifaddrs.c -o hpux/ifaddrs.o
# Link the HP-UX getifaddrs shim into mtr.
sed 's/^LIBS = /LIBS = hpux\/ifaddrs.o /' Makefile > Makefile.hpux
mv Makefile.hpux Makefile
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# The manual pages, for HP's man: filtered in place, and each printed once
# the way HP's man does it.
sh /sd/xfer/tools/man-stage.sh "$STAGE/opt/mtr"

test -x "$STAGE/opt/mtr/sbin/mtr" -o -x "$STAGE/opt/mtr/bin/mtr"
MTRBIN="$STAGE/opt/mtr/sbin/mtr"
[ -x "$MTRBIN" ] || MTRBIN="$STAGE/opt/mtr/bin/mtr"
PKT=`dirname "$MTRBIN"`/mtr-packet
# mtr ends with "mtr should not run suid" when it is setuid and the user is
# not root. Only the helper opens the raw sockets, and make install as root
# has made that one setuid root.
test ! -u "$MTRBIN"
test -u "$PKT"
"$MTRBIN" --version
# Report mode must print the hop address. A bad %z format prints "zus" instead.
# The report is taken first, so that mtr's exit status is read.
out=$("$MTRBIN" -n -r -c 1 127.0.0.1)
printf '%s\n' "$out" | grep "127.0.0.1" >/dev/null
# The depot's configure script links both programs into /usr/local/bin. With
# the same two links in a scratch directory, a user who is not root starts
# mtr through its link, by full name and by PATH, and mtr has to find the
# helper through the other link.
T=/build/tmp/mtr-check.$$
mkdir -p "$T"
chmod 755 "$T"
ln -s "$MTRBIN" "$T/mtr"
ln -s "$PKT" "$T/mtr-packet"
out=$(su bin -c "PATH=/usr/bin; export PATH; '$T/mtr' -n -r -c 1 127.0.0.1" < /dev/null)
printf '%s\n' "$out" | grep "127.0.0.1" > /dev/null
out=$(su bin -c "PATH=/usr/bin:$T; export PATH; mtr -n -r -c 1 127.0.0.1" < /dev/null)
printf '%s\n' "$out" | grep "127.0.0.1" > /dev/null
rm -f "$T/mtr" "$T/mtr-packet"
rmdir "$T"

cp /sd/xfer/recipes/mtr.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in mtr.configure mtr.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/mtr-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/mtr-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/mtr-build.status
trap - EXIT

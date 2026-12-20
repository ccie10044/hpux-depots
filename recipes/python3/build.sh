#!/bin/sh
# Build Python 3.8.20. gcc 4.6.1 on 11.11 cannot take current 3.12+/3.13
# that ansible-core 2.22 wants; 3.8 is the practical ceiling for this
# toolchain. OpenSSL optional via /opt/openssl. Run as root on ama-hpux00.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/python3-build.status' EXIT
VER=3.8.20
SRC=/build/src/Python-${VER}
STAGE=/build/pkg/python-${VER}
DEPOT=/build/depots/python-${VER}
PSF=/build/src/python3.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# gzip lives in /usr/contrib/bin; set PATH before gtar -z extract.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
SSL=/opt/openssl
ZLIB=/opt/zlib
XZ=/opt/xz
SSLLIB=${SSL}/lib/pa1.1

MEM_MB=$(/usr/sbin/swapinfo -tam 2>/dev/null | awk '/^memory/ {print $2; exit}')
# Python compile is heavy but historically fits in 1.5 GB with -j1; still warn.
if [ -n "$MEM_MB" ] && [ "$MEM_MB" -le 1125 ]; then
  echo "NOTE: memory ${MEM_MB} MB — building python -j1; expect swap use" >&2
fi

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/Python-${VER}.tgz
cd "$SRC"

if [ ! -e "${SSL}/lib/libcrypto.sl" ]; then
  ln -s pa1.1/libcrypto.sl "${SSL}/lib/libcrypto.sl"
  ln -s pa1.1/libssl.sl "${SSL}/lib/libssl.sl"
fi
SHLIB_PATH="${SSLLIB}:${ZLIB}/lib:${XZ}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
# HP-UX hides id_t unless X/Open extended types are visible.
# HP-UX 11.11 has putenv, not setenv/unsetenv.
cat > hpux_compat.h << 'EOF'
#ifndef HPUX_COMPAT_H
#define HPUX_COMPAT_H
int setenv(const char *name, const char *value, int overwrite);
int unsetenv(const char *name);
int hpux_egd_read(void *buffer, unsigned int size);
#endif
EOF
cat > hpux_compat.c << 'EOF'
#include "hpux_compat.h"
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/un.h>

int setenv(const char *name, const char *value, int overwrite)
{
  char *buf;
  size_t n;

  if (!name || !name[0] || strchr(name, '=')) {
    errno = EINVAL;
    return -1;
  }
  if (!overwrite && getenv(name))
    return 0;
  if (!value)
    value = "";
  n = strlen(name) + strlen(value) + 2;
  buf = malloc(n);
  if (!buf)
    return -1;
  strcpy(buf, name);
  strcat(buf, "=");
  strcat(buf, value);
  return putenv(buf);
}

int unsetenv(const char *name)
{
  if (!name || !name[0] || strchr(name, '=')) {
    errno = EINVAL;
    return -1;
  }
  return setenv(name, "", 1);
}

/* Read bytes from prngd's EGD socket. HP-UX 11.11 has no /dev/urandom. */
int hpux_egd_read(void *buffer, unsigned int size)
{
  int fd;
  struct sockaddr_un addr;
  unsigned char *out = buffer;

  fd = socket(AF_UNIX, SOCK_STREAM, 0);
  if (fd < 0)
    return -1;
  memset(&addr, 0, sizeof(addr));
  addr.sun_family = AF_UNIX;
  strcpy(addr.sun_path, "/var/run/egd-pool");
  if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
    close(fd);
    return -1;
  }
  while (size > 0) {
    unsigned char cmd[2];
    unsigned int n = size > 255 ? 255 : size;
    unsigned int got = 0;
    cmd[0] = 2;
    cmd[1] = (unsigned char)n;
    if (write(fd, cmd, 2) != 2) {
      close(fd);
      return -1;
    }
    while (got < n) {
      int r = read(fd, out + got, n - got);
      if (r <= 0) {
        close(fd);
        return -1;
      }
      got += (unsigned int)r;
    }
    out += n;
    size -= n;
  }
  close(fd);
  return 0;
}
EOF

# gcc 4.6.1 -shared always links libgcc.a. The static unwind objects in that
# archive abort at exit when two of our shared libraries each carry a copy.
# Offer the linker a libgcc.a with those objects removed.
LIBGCC=`"$CC" -print-libgcc-file-name`
NOUNWIND="${SRC}/nosharedunwind"
mkdir -p "$NOUNWIND" "${SRC}/nosharedunwind-objs"
(
  cd "${SRC}/nosharedunwind-objs"
  ar x "$LIBGCC"
  rm -f unwind-dw2.o unwind-dw2-fde.o unwind-sjlj.o unwind-c.o unwind-compat.o
  # gcc -shared still emits calls to the frame registration functions.
  # Empty stubs satisfy those calls without the unwind tables that abort.
  cat > frame_stubs.c << 'EOF'
void __register_frame(void *begin) { (void)begin; }
void __deregister_frame(void *begin) { (void)begin; }
void __register_frame_info(void *begin, void *ob) { (void)begin; (void)ob; }
void *__deregister_frame_info(void *begin) { (void)begin; return 0; }
void __register_frame_info_bases(void *begin, void *ob, void *tbase, void *dbase)
{ (void)begin; (void)ob; (void)tbase; (void)dbase; }
void *__deregister_frame_info_bases(void *begin) { (void)begin; return 0; }
void __register_frame_info_table(void *begin, void *ob) { (void)begin; (void)ob; }
void __register_frame_info_table_bases(void *begin, void *ob, void *tbase, void *dbase)
{ (void)begin; (void)ob; (void)tbase; (void)dbase; }
void __register_frame_table(void *begin) { (void)begin; }
EOF
  "$CC" -O2 -fPIC -c frame_stubs.c -o frame_stubs.o
  ar rc "${NOUNWIND}/libgcc.a" *.o
)
if command -v ranlib >/dev/null 2>&1; then
  ranlib "${NOUNWIND}/libgcc.a"
fi

# HP-UX 11.11 inttypes.h does not define SIZE_MAX.
CC="$CC" CFLAGS="-O2 -D_HPUX_SOURCE -DSIZE_MAX=4294967295UL -DUINTPTR_MAX=4294967295UL" \
  CPPFLAGS="-I${SSL}/include -I${ZLIB}/include -I${XZ}/include -I${SRC} -include ${SRC}/hpux_compat.h" \
  LDFLAGS="-fPIC -L${NOUNWIND} -L${SSLLIB} -L${ZLIB}/lib -L${XZ}/lib -Wl,+b,/opt/python3/lib:${SSLLIB}:${ZLIB}/lib:${XZ}/lib" \
  ./configure --prefix=/opt/python3 \
    --enable-shared \
    --with-openssl="$SSL" \
    --with-system-ffi=no \
    --without-ensurepip
"$CC" -O2 -fPIC -D_HPUX_SOURCE -c hpux_compat.c -o hpux_compat.o
sed 's/^LIBS=/LIBS=hpux_compat.o /' Makefile > Makefile.hpux
mv Makefile.hpux Makefile
# HP-UX unistd.h leaves _POSIX_THREADS undefined. Python 3.8 requires it.
if grep '_POSIX_THREADS' pyconfig.h | grep -v '^#define _POSIX_THREADS' >/dev/null; then
  sed 's|.*_POSIX_THREADS.*|#define _POSIX_THREADS 1|' pyconfig.h > pyconfig.h.hpux
  mv pyconfig.h.hpux pyconfig.h
fi
# HP-UX sendfile() is not the Linux call, and getresuid/getresgid are absent.
for m in HAVE_SENDFILE HAVE_GETRESUID HAVE_GETRESGID HAVE_LCHMOD; do
  sed "s|^#define ${m} 1|/* #undef ${m} */|" pyconfig.h > pyconfig.h.hpux
  mv pyconfig.h.hpux pyconfig.h
done
# HP-UX 11.11 has no /dev/urandom. Use the prngd EGD socket instead.
sed 's|fd = _Py_open("/dev/urandom", O_RDONLY);|if (access("/dev/urandom", R_OK) != 0) { if (hpux_egd_read(buffer, (unsigned int)size) == 0) return 0; errno = ENOENT; } fd = _Py_open("/dev/urandom", O_RDONLY);|' Python/bootstrap_hash.c > Python/bootstrap_hash.c.hpux
# The noraise path opens /dev/urandom separately.
sed 's|fd = _Py_open_noraise("/dev/urandom", O_RDONLY);|if (access("/dev/urandom", R_OK) != 0) { if (hpux_egd_read(buffer, (unsigned int)size) == 0) return 0; return -1; } fd = _Py_open_noraise("/dev/urandom", O_RDONLY);|' Python/bootstrap_hash.c.hpux > Python/bootstrap_hash.c
rm -f Python/bootstrap_hash.c.hpux
# HP-UX inttypes.h defines UINTPTR_MAX and INTPTR_MAX with no value.
cat >> Include/pyport.h << 'EOF'
#undef UINTPTR_MAX
#define UINTPTR_MAX 4294967295UL
#undef INTPTR_MAX
#define INTPTR_MAX 2147483647L
#ifndef PRIXPTR
#define PRIXPTR "lX"
#endif
#ifndef PRId64
#define PRId64 "lld"
#endif
EOF
"$MAKE" -j1
# Fail the build if libpython or an extension still carries static unwind.
for sl in libpython3.8.sl build/lib.hp-ux-B.11.11-9000-785-3.8/*.sl; do
  if nm "$sl" | grep "linear_search_fdes" >/dev/null; then
    echo "ERROR: $sl still contains libgcc unwind" >&2
    exit 1
  fi
done
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/python3/bin/python3"
SHLIB_PATH="${STAGE}/opt/python3/lib:${SSLLIB}:${ZLIB}/lib:${XZ}/lib"
export SHLIB_PATH
"$STAGE/opt/python3/bin/python3" -V
"$STAGE/opt/python3/bin/python3" -c "import math, ssl; print(math.sqrt(9)); print(ssl.OPENSSL_VERSION)"

cp /sd/xfer/recipes/python3.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in python3.configure python3.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/python-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/python-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/python3-build.status
trap - EXIT

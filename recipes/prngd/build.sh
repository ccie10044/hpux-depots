#!/bin/sh
# Build prngd 0.9.29. HP-UX 11.11 has no /dev/random; OpenSSH and OpenSSL
# need an EGD socket. Run as root on ama-hpux00.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/prngd-build.status' EXIT
VER=0.9.29
SRC=/build/src/prngd-${VER}
STAGE=/build/pkg/prngd-${VER}
DEPOT=/build/depots/prngd-${VER}
PSF=/build/src/prngd.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/prngd-${VER}.tar.gz
cd "$SRC"

# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
# Makefile is all comments; write the active lines for HP-UX 11 + gcc.
cat > Makefile.local <<'EOF'
CC=/usr/local/pa20_32/bin/gcc
CFLAGS=-O2 -fno-tree-sra -D_HPUX_SOURCE -Wall -DHPUX11
LDFLAGS=
SYSLIBS=
LIBS=$(SYSLIBS)
SRC = bsd-daemon.c bsd-snprintf.c unix_socket.c tcp_socket.c close_on_exec.c conffile.c error_handlers.c error_log.c non_blocking.c obtain_limit.c prngd.c rand.c seed.c serverloop.c sha1.c sockio.c
OBJS=prngd.o serverloop.o bsd-daemon.o unix_socket.o tcp_socket.o seed.o rand.o conffile.o sha1.o close_on_exec.o non_blocking.o sockio.o obtain_limit.o error_log.o error_handlers.o bsd-snprintf.o
COMPLETE_CPPFLAGS=-I. $(CPPFLAGS)
.c.o:
	$(CC) $(CFLAGS) $(COMPLETE_CPPFLAGS) $(DEFS) -c $<
prngd: $(OBJS)
	$(CC) $(CFLAGS) -o $@ $(OBJS) $(LDFLAGS) $(LIBS)
clean:
	rm -f $(OBJS) prngd
EOF
# The flags above are a second copy of the ones the check ran with.
grep "^CFLAGS=$OPT " Makefile.local > /dev/null
"$MAKE" -f Makefile.local -j1

mkdir -p "$STAGE/opt/prngd/bin" \
  "$STAGE/opt/prngd/etc" \
  "$STAGE/opt/prngd/var" \
  "$STAGE/opt/prngd/sbin"
cp prngd "$STAGE/opt/prngd/sbin/prngd"
cp contrib/HPUX/prngd.conf.hpux-10 "$STAGE/opt/prngd/etc/prngd.conf"
# Seed file is created at first start; keep the directory.
touch "$STAGE/opt/prngd/var/prngd-seed"
chmod 600 "$STAGE/opt/prngd/var/prngd-seed"
test -x "$STAGE/opt/prngd/sbin/prngd"
"$STAGE/opt/prngd/sbin/prngd" -v

cp /sd/xfer/recipes/prngd.psf "$PSF"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/prngd-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/prngd-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/prngd-build.status
trap - EXIT

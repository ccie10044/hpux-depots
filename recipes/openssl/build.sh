#!/bin/sh
# Build OpenSSL 3.5.10 (LTS) with the 32-bit Porting Centre gcc and package
# an SD depot. Run as root on ama-hpux00. Does not install into /opt; the
# depot does that. Needs /opt/perl/bin/perl and /opt/gmake/bin/make.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/openssl-build.status' EXIT
VER=3.5.10
SRC=/build/src/openssl-${VER}
STAGE=/build/pkg/openssl-${VER}
DEPOT=/build/depots/openssl-${VER}
PSF=/build/src/openssl.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
LIBDIR=/opt/openssl/lib/pa1.1
TARSUM=809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
# gzip lives in /usr/contrib/bin; set PATH before gtar -z extract.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset SHLIB_PATH || true

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# A rerun starts from a clean tree. The old ones are kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT" /build/depots/openssl-${VER}-hppa-11.11.depot; do
  [ ! -e "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/openssl-${VER}.tar.gz
cd "$SRC"
# RC4 is built from the C source. The assembler in rc4-parisc.pl reads its
# input as the output pointer plus a distance, and 32-bit HP-UX takes the
# address space of a load from the base register: with the input in the
# program's text, a constant, and the output on the stack, the load is a
# segmentation fault. pbetest and evp_libctx_test ended that way.
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd crypto/rc4 && /usr/bin/patch -p0 build.info < /sd/xfer/recipes/openssl-rc4-c.patch) || exit 1
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. CRYPTO_ccm128_encrypt
# ended that way. -fno-tree-sra stops it. The check compiles that copy with
# this compiler and the flags the library gets.
sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O3 -fPIC -pthread -fno-tree-sra
# hpux-parisc1_1-gcc is the 32-bit PA-RISC target; 2.0 asm paths are
# selected at run time. PATH already includes gcc, perl, and gzip.
# 11.11 has no /dev/random. Seed from EGD/prngd at /var/run/egd-pool.
CC="$CC" "$PERL" ./Configure hpux-parisc1_1-gcc \
  --prefix=/opt/openssl \
  --openssldir=/opt/openssl/ssl \
  --with-rand-seed=egd,os \
  shared -fno-tree-sra
grep '^CFLAGS=.*-fno-tree-sra' Makefile
[ "`grep -c 'DRC4_ASM' Makefile`" = 0 ]
[ "`grep -c 'rc4-parisc\.o' Makefile`" = 0 ]
grep 'rc4_enc\.o' Makefile > /dev/null
# Same stub libgcc as Python: static unwind in libcrypto/libssl aborts at exit
# once another gcc shared library is loaded.
LIBGCC=`"$CC" -print-libgcc-file-name`
NOUNWIND="${SRC}/nosharedunwind"
mkdir -p "$NOUNWIND" "${SRC}/nosharedunwind-objs"
(
  cd "${SRC}/nosharedunwind-objs"
  ar x "$LIBGCC"
  rm -f unwind-dw2.o unwind-dw2-fde.o unwind-sjlj.o unwind-c.o unwind-compat.o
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
  "$CC" -O2 -fno-tree-sra -fPIC -c frame_stubs.c -o frame_stubs.o
  ar rc "${NOUNWIND}/libgcc.a" *.o
)
# No "|| exit 1" here: it would turn "set -e" off inside the parentheses.
[ $? = 0 ]
# The program and the libraries name their directory. A program linked
# without it finds libssl.sl.3 only through SHLIB_PATH or in the current
# directory. SHLIB_PATH is still looked at first, which is how the test suite
# runs the tree's own libraries.
LDF="-L${NOUNWIND} -Wl,+b,${LIBDIR}"
"$MAKE" -j1 LDFLAGS="$LDF"
# The programs that ended on a signal in the first run of the test suite:
# AES-CCM on an odd pointer, and RC4 from a constant.
rc=0
OPENSSL_CONF="$SRC/apps/openssl.cnf" OPENSSL_MODULES="$SRC/providers" \
  "$PERL" util/wrap.pl test/evp_test -config test/default-and-legacy.cnf \
  test/recipes/30-test_evp_data/evpciph_aes_ccm_cavs.txt > /build/log/openssl-ccm.out 2>&1 || rc=$?
tail -n 2 /build/log/openssl-ccm.out
echo "evp_test on the AES-CCM file: status $rc"
[ "$rc" = 0 ]
"$MAKE" run_tests TESTS="test_pbe test_evp_libctx" > /build/log/openssl-rc4.out 2>&1 || rc=$?
grep -E "^[0-9][0-9]-test_|^Result" /build/log/openssl-rc4.out
echo "test_pbe and test_evp_libctx: status $rc"
[ "$rc" = 0 ]
"$MAKE" install DESTDIR="$STAGE" LDFLAGS="$LDF"
X="$STAGE/opt/openssl/bin/openssl"
test -x "$X"
for f in "$X" "$STAGE$LIBDIR/libssl.sl.3"; do
  /usr/bin/chatr "$f" | grep "embedded path  *enabled" | grep "${LIBDIR}" > /dev/null
done
# With the staged libraries, from a directory that holds none. Not from /:
# a program that aborts leaves its core file where it was started.
(cd /build/tmp && SHLIB_PATH="$STAGE$LIBDIR" "$X" version) || exit 1
got=`(cd /build/tmp && SHLIB_PATH="$STAGE$LIBDIR" "$X" dgst -sha256 /sd/xfer/src/openssl-${VER}.tar.gz) | awk '{ print $NF }'`
if [ "$got" != "$TARSUM" ]; then
  echo "sha256 from the built program is wrong: $got"
  exit 1
fi
echo "sha256 of the source tarball matches: $got"
# With no SHLIB_PATH the embedded path is used. On this host it leads to the
# libraries of the installed depot.
(cd /build/tmp && "$X" version) || exit 1
sh /sd/xfer/tools/depot-deps.sh "$STAGE/opt/openssl"
# libssl and the modules call libgcc functions that libcrypto holds.
sh /sd/xfer/tools/depot-libgcc.sh -p "$STAGE$LIBDIR/libcrypto.sl.3" "$STAGE/opt/openssl"

cp /sd/xfer/recipes/openssl.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in openssl.configure openssl.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/openssl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/openssl-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/openssl-build.status
trap - EXIT

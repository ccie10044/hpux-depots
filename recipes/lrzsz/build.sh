#!/usr/bin/sh
# Lrzsz 0.13.1, sends and receives files over a terminal line (ZMODEM, YMODEM, XMODEM),
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1010 of docs/NEXT-100.md.
#
# Source: https://www.ohse.de/uwe/releases/lrzsz-0.13.1.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# lrz opens what it writes one directory at a time and follows no symbolic link,
# with calls that HP-UX 11.11 has not (openat, O_NOFOLLOW); tools/hpux-at.h does
# the same with lstat, fstat and fchdir. The tests of the package use dd and delete
# directories recursively; the transfers below, over a pair of pipes, are this
# recipe's.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lrzsz-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.13.1
TARSUM=112f91059fbd118e016d800c1a5c5a1702e965d8b9bfbda6015e44e20bfb93c9
TARBALL=/sd/xfer/src/lrzsz-0.13.1.tar.gz
SRC=/build/src/lrzsz-0.13.1
STAGE=/build/pkg/lrzsz-${VER}
DEPOT=/build/depots/lrzsz-${VER}
PSF=/build/src/lrzsz.psf
PREFIX=/opt/lrzsz
P="$STAGE$PREFIX"
X="$P/bin/lrzsz"
DOC="$P/share/doc/lrzsz"
T=/build/tmp/lrzsz-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/lrzsz-hpuxlibc

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
  echo "ok: $3"
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted"
  exit 1
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022
ulimit -c 0
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/lrzsz.psf $R/lrzsz.configure $R/lrzsz.unconfigure $TOOLS/hpuxlibc.sh $TOOLS/hpux-at.h; do
  [ -f "$f" ] || { echo "REFUSE: no $f"; exit 1; }
done
# The archive is the one whose checksum was compared (sha256 above).
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL")
eq "$sum" "$TARSUM" "sha256 of the archive"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
cp $TOOLS/hpux-at.h src/hpux-at.h
/opt/gsed/bin/sed '/^#define O_NOFOLLOW 0$/{n;s/^#endif$/#endif\n#include "hpux-at.h"/}' src/lrz.c > new.c
eq "$(grep -c '^#include "hpux-at.h"$' new.c)" "1" "hpux-at.h in lrz.c"
cat new.c > src/lrz.c
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --disable-nls --disable-syslog --disable-Werror CC="$CC" CFLAGS="-O2 -Wall -g0" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/lrz src/lsz "$P/bin/"
chmod 755 "$P/bin/lrz" "$P/bin/lsz"
for n in lrz:rz lrz:rx lrz:rb lrz:lrx lrz:lrb lsz:sz lsz:sx lsz:sb lsz:lsx lsz:lsb; do ln "$P/bin/${n%:*}" "$P/bin/${n#*:}"; done
cp man/lrz.1 "$P/share/man/man1/lrz.1"
chmod 644 "$P/share/man/man1/lrz.1"
cp man/lsz.1 "$P/share/man/man1/lsz.1"
chmod 644 "$P/share/man/man1/lsz.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir "$T/out"
cd "$T"
/sbin/mknod pipe p
cat "$CC" > a.bin
"$PERL" -e 'print pack("C*", 0 .. 255) x 40' > b.bin
# transfer <what> <sender> <receiver> <files>
transfer() {
  what=$1 snd=$2 rcv=$3
  shift 3
  rc=0
  "$P/bin/"$snd "$@" < pipe 2> snd.err | (cd out; "$P/bin/"$rcv > ../pipe 2> ../rcv.err) || rc=$?
  [ "$rc" = 0 ] || { echo "SMOKE FAIL: $what: status $rc"; tail -n 3 snd.err rcv.err; exit 1; }
}
transfer "ZMODEM" "lsz -q -b" "lrz -q -b" a.bin b.bin
cmp a.bin out/a.bin
cmp b.bin out/b.bin
echo "ok: ZMODEM, two files, one of them with every byte"
rm -f out/a.bin out/b.bin
transfer "ZMODEM -e" "lsz -q -b -e" "lrz -q -b" b.bin
cmp b.bin out/b.bin
echo "ok: ZMODEM with control characters escaped (-e)"
rm -f out/b.bin
transfer "YMODEM" "lsb -q -b -k" "lrb -q -b" b.bin
cmp b.bin out/b.bin
echo "ok: YMODEM"
rm -f out/b.bin
transfer "XMODEM" "lsx -q -b" "lrx -q -b -c got" b.bin
cmp b.bin out/got
echo "ok: XMODEM with a CRC"
rm -f out/got
"$PERL" -e 'open F, "<", "a.bin"; binmode F; read F, $b, 1000000; open O, ">", "out/a.bin"; binmode O; print O $b; close O'
transfer "resume" "lsz -q -b -r" "lrz -q -b" a.bin
cmp a.bin out/a.bin
echo "ok: a transfer that was cut off goes on where it was (-r)"
rm -f out/a.bin
# What a sender must not do: write through a link, as a file or as a directory.
echo kept > kept
mkdir other out/sub
ln -s ../kept out/b.bin
ln -s ../other out/dir
mkdir dir sub
cp b.bin dir/c.bin
cp b.bin sub/d.bin
"$P/bin/lsz" -q -b -y b.bin < pipe 2> snd.err | (cd out; "$P/bin/lrz" -q -b -y > ../pipe 2> ../rcv.err) || true
eq "$(cat kept)" "kept" "a link in the place of the file is not followed"
"$P/bin/lsz" -q -b -f dir/c.bin < pipe 2> snd.err | (cd out; "$P/bin/lrz" -q -b > ../pipe 2> ../rcv.err) || true
eq "$(ls other | wc -l | tr -d ' ')" "0" "nor one in the place of a directory"
transfer "a path" "lsz -q -b -f" "lrz -q -b" sub/d.bin
cmp b.bin out/sub/d.bin
echo "ok: a directory that is one"
rm -f out/b.bin
echo longer than nothing > out/b.bin
transfer "overwrite" "lsz -q -b -y" "lrz -q -b -y" b.bin
cmp b.bin out/b.bin
echo "ok: a file is written over (-y)"
rm -f out/b.bin out/dir out/sub/d.bin dir/c.bin sub/d.bin kept a.bin b.bin pipe snd.err rcv.err
rmdir out/sub out other dir sub
cd "$SRC"
cat > "$DOC/README.hpux" << 'EOF'
lrzsz 0.13.1, sends and receives files over a terminal line (ZMODEM, YMODEM, XMODEM), for HP-UX 11.11, built with GCC 9.5.0
by recipes/lrzsz/build.sh of the hpux-depots repository.

  sz file...                    over an ssh or serial line, to a terminal
                                program that knows ZMODEM (SecureCRT, minicom)
  rz                            the other way
  sz -e file                    for a line that eats control characters

The programs are lsz and lrz; sz, rz, sx, rx, sb and rb are the same ones.
EOF
chmod 644 "$DOC/README.hpux"

cd /build/tmp
rmdir "$T" || { ls -la "$T"; echo "SMOKE FAIL: something is left in $T"; exit 1; }
echo "== smoke test passed: $(date)"

# The gates of every depot, and the depot.
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh $TOOLS/depot-printf.sh -t "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/lrzsz.psf" "$PSF"
for cs in lrzsz.configure lrzsz.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/lrzsz-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/lrzsz-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/lrzsz-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/lrzsz-build.status
trap - EXIT

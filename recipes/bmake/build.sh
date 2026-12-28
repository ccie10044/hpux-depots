#!/usr/bin/sh
# Bmake 20261221, the make of NetBSD and FreeBSD,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1049 of docs/NEXT-100.md.
#
# Source: https://www.crufty.net/ftp/pub/sjg/bmake-20261221.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The program is called bmake; HP's make and GNU make stay as they are. Its own
# tests start with an rm -rf and are not run; a few checks of my own are.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/bmake-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=20261221
TARSUM=3301026c2f53ae5546d2fb6eb1edc01237c6513d30aaa61e3ba263a65ca665da
TARBALL=/sd/xfer/src/bmake-20261221.tar.gz
SRC=/build/src/bmake
STAGE=/build/pkg/bmake-${VER}
DEPOT=/build/depots/bmake-${VER}
PSF=/build/src/bmake.psf
PREFIX=/opt/bmake
P="$STAGE$PREFIX"
X="$P/bin/bmake"
DOC="$P/share/doc/bmake"
T=/build/tmp/bmake-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/bmake-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/bmake.psf $R/bmake.configure $R/bmake.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --with-default-sys-path=/opt/bmake/share/mk --with-defshell=/usr/bin/sh --without-meta CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
run /usr/bin/sh ./make-bootstrap.sh
[ -x bmake ] || { tail -n 20 make.out; echo "FAIL: bmake"; exit 1; }
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp bmake "$P/bin/bmake"
chmod 755 "$P/bin/bmake"
cp bmake.1 "$P/share/man/man1/bmake.1"
chmod 644 "$P/share/man/man1/bmake.1"
mkdir -p "$P/share/mk/sys"
cp mk/*.mk "$P/share/mk/"
cp mk/sys/*.mk "$P/share/mk/sys/"
cp mk/sys/HP-UX.mk "$P/share/mk/HP-UX.mk"
chmod 644 "$P"/share/mk/*.mk "$P"/share/mk/sys/*.mk
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
cp README "$DOC/"
chmod 644 "$DOC/README"
cp ChangeLog "$DOC/"
chmod 644 "$DOC/ChangeLog"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir w
cat > w/Makefile << 'EOF'
SRCS= a.c b.c
OBJS= ${SRCS:.c=.o}
.if ${SRCS:M*b.c} != "" && defined(OBJS)
WORD= ${:Uone two three:S/two/2/:tu}
.endif
all: prog
prog: ${OBJS}
	${CC} -o ${.TARGET} ${.ALLSRC}
.for i in 1 2 3
all: t$i
t$i: .PHONY
	@echo 'target $i ${.TARGET:C/t([0-9])/<\1>/}'
.endfor
show: .PHONY
	@echo "${WORD}" "${:!echo out!}" "${MAKE:T}"
EOF
printf 'int b(void);\nint main(void) { return b(); }\n' > w/a.c
printf 'int b(void) { return 0; }\n' > w/b.c
cd w
"$X" -m "$P/share/mk" -r -f Makefile show > ../one.out 2>&1 || { cat ../one.out; exit 1; }
eq "$(cat ../one.out)" "ONE 2 THREE out bmake" "variables and their modifiers"
"$X" -m "$P/share/mk" CC="$CC" -j2 all > ../two.out 2>&1 || { cat ../two.out; exit 1; }
eq "$(grep -c '^target [123] <[123]>$' ../two.out)" "3" "a loop, two jobs at a time"
./prog
echo "ok: a program, with the rules of sys.mk"
eq "$("$X" -m "$P/share/mk" CC="$CC" -n prog 2>&1 | grep -c -v 'up to date')" "0" "nothing to do the second time"
cd ..
cat > "$DOC/README.hpux" << 'EOF'
bmake 20261221, the make of NetBSD and FreeBSD, for HP-UX 11.11, built with GCC 9.5.0
by recipes/bmake/build.sh of the hpux-depots repository.

  bmake -f Makefile             for the make files of the BSD systems

Its own files are in /opt/bmake/share/mk.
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

cp "$R/bmake.psf" "$PSF"
for cs in bmake.configure bmake.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/bmake-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/bmake-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/bmake-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/bmake-build.status
trap - EXIT

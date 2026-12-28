#!/usr/bin/sh
# GNU Enscript 1.6.6, turns text into PostScript, HTML or RTF,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Not one of the hundred in docs/NEXT-100.md.
#
# Source: https://ftp.gnu.org/gnu/enscript/enscript-1.6.6.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Paper is Letter and printing goes through lp, as on this system. Its own tests
# are run.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/enscript-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.6.6
TARSUM=6d56bada6934d055b34b6c90399aa85975e66457ac5bf513427ae7fc77f5c0bb
TARBALL=/sd/xfer/src/enscript-1.6.6.tar.gz
SRC=/build/src/enscript-1.6.6
STAGE=/build/pkg/enscript-${VER}
DEPOT=/build/depots/enscript-${VER}
PSF=/build/src/enscript.psf
PREFIX=/opt/enscript
P="$STAGE$PREFIX"
X="$P/bin/enscript"
DOC="$P/share/doc/enscript"
T=/build/tmp/enscript-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/enscript-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/enscript.psf $R/enscript.configure $R/enscript.unconfigure $TOOLS/hpuxlibc.sh; do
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
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --infodir="$PREFIX/share/info" --sysconfdir="$PREFIX/etc" --disable-nls --with-media=Letter --with-spooler=lp PERL=/opt/perl/bin/perl CC="$CC" CFLAGS="-O2 -std=gnu89" \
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
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
[ ! -f "$P/share/info/dir" ] || rm -f "$P/share/info/dir"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$MAKE" -C src/tests check > suite.out 2>&1 || { grep -E '^FAIL' suite.out; tail -n 5 suite.out; echo "SMOKE FAIL: make check"; exit 1; }
grep -E 'tests? passed|^PASS' suite.out | tail -n 3
ENSCRIPT_LIBRARY=$P/share/enscript
export ENSCRIPT_LIBRARY
printf 'int main(void) { return 0; } /* a */\n' > w.c
"$P/bin/enscript" -q -p w.ps -r -2 w.c
eq "$(sed -n 1p w.ps) $(grep -c '^%%DocumentMedia: Letter 612 792 ' w.ps)" "%!PS-Adobe-3.0 1" "PostScript on Letter"
# enscript.cfg names the installed states; here the one of the staged package is used.
H=$P/share/enscript/hl
printf '%s\n' "StatesBinary: $P/bin/states" "StatesConfigFile: $H/enscript.st" "StatesPath: $H" > .enscriptrc
HOME=$SRC "$P/bin/enscript" -q -Ec --color -whtml -p w.html w.c || { echo "SMOKE FAIL: HTML"; exit 1; }
eq "$(grep -c -i '<b><font color' w.html)" "1" "a keyword of C in HTML"
cat > "$DOC/README.hpux" << 'EOF'
GNU Enscript 1.6.6, turns text into PostScript, HTML or RTF, for HP-UX 11.11, built with GCC 9.5.0
by recipes/enscript/build.sh of the hpux-depots repository.

  enscript -2r file             two columns, on its side, to the printer
  enscript -p out.ps file; enscript -Ec --color -whtml -p out.html prog.c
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

cp "$R/enscript.psf" "$PSF"
for cs in enscript.configure enscript.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/enscript-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/enscript-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/enscript-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/enscript-build.status
trap - EXIT

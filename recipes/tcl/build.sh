#!/usr/bin/sh
# Tcl 9.1.0, the language tclsh reads,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1065 of docs/NEXT-100.md.
#
# Source: https://downloads.sourceforge.net/project/tcl/Tcl/9.1.0/tcl9.1.0-src.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The core without the packages beside it and without loading of shared
# libraries. The program and its library, libtcl9.1.a. Expect keeps the Tcl 8.6
# it has inside. The zlib of the package is used; tclEvent.c includes its header
# without being told where it is. Of Tcl's own tests those run that delete no directories.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/tcl-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=9.1.0
TARSUM=536c45543f64d6eb11832d97ba3494aacff046fbc5040273bd55258d0e448ff1
TARBALL=/sd/xfer/src/tcl9.1.0-src.tar.gz
SRC=/build/src/tcl9.1.0
STAGE=/build/pkg/tcl-${VER}
DEPOT=/build/depots/tcl-${VER}
PSF=/build/src/tcl.psf
PREFIX=/opt/tcl
P="$STAGE$PREFIX"
X="$P/bin/tcl"
DOC="$P/share/doc/tcl"
T=/build/tmp/tcl-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/tcl-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/tcl.psf $R/tcl.configure $R/tcl.unconfigure $TOOLS/hpuxlibc.sh; do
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
cd unix
# The program would look for its scripts in the directory of the build too.
sed '/-DTCL_BUILDTIME_[SB][CI][RN]DIR=/d' Makefile.in > new.c
eq "$(grep -c 'DTCL_BUILDTIME_[SB][CI][RN]DIR' new.c)" "0" "no directory of the build in the program"
cat new.c > Makefile.in
echo "== configure: $(date)"
tcl_cv_type_off64_t=no ac_cv_header_zlib_h=no /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-shared --disable-load --disable-zipfs --disable-rpath CC="$CC" CFLAGS="-O2 -I$SRC/compat/zlib" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
sed 's/^PACKAGE_DIR=.*/&/' Makefile > /dev/null

echo "== make: $(date)"
"$MAKE" -j1 tclsh libtcl9.1.a libtclstub.a > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cd "$SRC/unix"
mkdir -p "$P/lib" "$P/include"
"$MAKE" install-binaries install-libraries install-headers INSTALL_ROOT="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
# Other packages read this file. It names what is installed.
sed -e "s|^TCL_EXTRA_CFLAGS=.*|TCL_EXTRA_CFLAGS='-O2'|" -e "s|^TCL_LD_FLAGS=.*|TCL_LD_FLAGS=''|" -e "s|-L$SRC/unix|-L$PREFIX/lib|" -e "s|$SRC/unix/|$PREFIX/lib/|" -e "s|^TCL_SRC_DIR=.*|TCL_SRC_DIR='$PREFIX'|" "$P/lib/tclConfig.sh" > new.c
cat new.c > "$P/lib/tclConfig.sh"
cd "$SRC"
find "$P/lib" -name '*.sl' -print
sed -e '/^\.so man\.macros/r doc/man.macros' -e '/^\.so man\.macros/d' doc/tclsh.1 > "$P/share/man/man1/tclsh9.1.1"
chmod 644 "$P/share/man/man1/tclsh9.1.1"
cp license.terms "$DOC/"
chmod 644 "$DOC/license.terms"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
cp changes.md "$DOC/"
chmod 644 "$DOC/changes.md"
# A library for others stands on its own.
for a in $(find "$P/lib" -name "*.a"); do
  sh $TOOLS/lib-standalone.sh "$L/libhpuxlibc.a" "$a" || exit 1
done
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/tclsh9.1
TCL_LIBRARY=$SRC/library
export TCL_LIBRARY
cat > one.tcl << 'EOF'
puts [info patchlevel]
puts [expr {2**100}]
puts [string toupper "stra\u00dfe"]
puts [clock format 0 -gmt 1 -format "%Y-%m-%d"]
puts [dict get {a 1 b 2} b][lmap x {1 2 3} {expr {$x * $x}}]
proc f {} { yield 1; yield 2 }; puts [coroutine c f][c]
EOF
"$X" one.tcl > one.out
eq "$(tr '\n' ' ' < one.out)" "9.1.0 1267650600228229401496703205376 $(sed -n 3p one.out) 1970-01-01 21 4 9 12 " "a program"
n=0 bad=0
for t in append apply assocd basic binary case compile concat config coroutine dict encoding error eval event execute expr expr-old for foreach format get hash history if if-old incr incr-old indexObj info int64 interp join lindex link linsert list listObj llength lmap lpop lrange lrepeat lreplace lsearch lseq lset mathop misc namespace namespace-old nre obj oo ooUtil opt package parse parseExpr parseOld pid proc proc-old pwd regexp regexpComp registry rename result scan security set set-old split stack string stringObj subst switch tailcall timer tm trace unknown uplevel upvar utf util var while while-old; do
  [ -f tests/$t.test ] || continue
  if grep -E 'file delete -force|exec +rm' tests/$t.test > /dev/null; then echo "SMOKE FAIL: $t.test deletes"; exit 1; fi
  n=$((n + 1)) rc=0
  (cd tests && "$PERL" -e 'alarm 300; exec @ARGV' "$X" $t.test -verbose e < /dev/null) > t.out 2>&1 || rc=$?
  if [ $rc != 0 ] || ! grep 'Failed	0$' t.out > /dev/null; then bad=$((bad + 1)); echo "differs: $t.test ($rc)"; grep -E '^==== .* FAILED|Failed' t.out | head -n 6; fi
done
unset TCL_LIBRARY
eq "$bad of $n" "0 of $n" "test files of Tcl"
cat > "$DOC/README.hpux" << 'EOF'
Tcl 9.1.0, the language tclsh reads, for HP-UX 11.11, built with GCC 9.5.0
by recipes/tcl/build.sh of the hpux-depots repository.

  tclsh9.1 program.tcl
  gcc -I/opt/tcl/include prog.c /opt/tcl/lib/libtcl9.1.a ...

tclsh8.6 of the depot expect is another program and stays.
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

cp "$R/tcl.psf" "$PSF"
for cs in tcl.configure tcl.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/tcl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/tcl-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/tcl-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/tcl-build.status
trap - EXIT

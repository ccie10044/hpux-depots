#!/usr/bin/sh
# Recode 3.7.17, changes the character set of files,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1036 of docs/NEXT-100.md.
#
# Source: https://github.com/rrthomas/recode/releases/download/v3.7.17/recode-3.7.17.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# libiconv is linked in. Its own tests want a module for Python made of the shared
# library; checks of my own are run instead.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/recode-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.7.17
TARSUM=1b0aebe7283b79ff46bc0a06ee21faf65b4d0b304632cbc855721c25583d8ea3
TARBALL=/sd/xfer/src/recode-3.7.17.tar.gz
SRC=/build/src/recode-3.7.17
STAGE=/build/pkg/recode-${VER}
DEPOT=/build/depots/recode-${VER}
PSF=/build/src/recode.psf
PREFIX=/opt/recode
P="$STAGE$PREFIX"
X="$P/bin/recode"
DOC="$P/share/doc/recode"
T=/build/tmp/recode-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/recode-hpuxlibc
IC=/opt/libiconv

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/recode.psf $R/recode.configure $R/recode.unconfigure $TOOLS/hpuxlibc.sh "$IC/lib/libiconv.a" /opt/python3/bin/python3; do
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
# -D_PSTAT64: gnulib's getprogname() asks the kernel for the name, and a 64-bit
# kernel answers a 32-bit question with an error: the name would be "?".
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$IC/include -D_PSTAT64"
mkdir ic
ln -s "$IC/lib/libiconv.a" ic/libiconv.a
# The names of the character sets come from the first iconv in PATH, HP's.
sed "s,popen('iconv -l'),popen('$IC/bin/iconv -l')," tables.py > new.py
eq "$(grep -c "popen('$IC/bin/iconv -l')" new.py)" "1" "the names of libiconv"
# With its old date, or make wants to write the manual again.
touch -r tables.py old.date
cat new.py > tables.py
touch -r old.date tables.py
echo "== configure: $(date)"
gl_cv_func_snprintf_retval_c99=no /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-shared --disable-nls --with-libiconv-prefix="$IC" am_cv_func_iconv=yes am_cv_lib_iconv=yes am_cv_func_iconv_works=yes LIBICONV="$SRC/ic/libiconv.a" LTLIBICONV="$SRC/ic/libiconv.a" PYTHON=/opt/python3/bin/python3 HELP2MAN=: CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ic" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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
for f in src/recode; do [ -f src/.libs/recode ] && f=src/.libs/recode; cp $f "$P/bin/recode"; done
chmod 755 "$P/bin/recode"
cp src/recode.1 "$P/share/man/man1/recode.1"
chmod 644 "$P/share/man/man1/recode.1"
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
hex() { "$PERL" -0777 -ne 'print unpack("H*", $_)'; }
eq "$(printf 't\303\251\n' | "$X" u8..l1 | hex)" "74e90a" "UTF-8 to Latin-1"
eq "$(printf 't\351\n' | "$X" l1..u8 | hex)" "74c3a90a" "and back"
eq "$(printf 't\351\n' | "$X" l1..html)" "t&eacute;" "HTML"
eq "$(printf 'a\n' | "$X" ..EBCDIC-CP-US | "$X" EBCDIC-CP-US..)" "a" "EBCDIC and back"
eq "$(printf 'a\r\nb\r\n' | "$X" dos..l1 | hex)" "610a620a" "the ends of lines"
eq "$(printf 'hello\n' | "$X" ../b64)" "aGVsbG8K" "Base64"
eq "$(printf '\244\263\n' | "$X" EUC-JP..UTF-8 | hex)" "e381930a" "EUC-JP by libiconv"
"$X" -l > l.out
[ "$(wc -l < l.out)" -gt 100 ]
echo "ok: a list of $(wc -l < l.out | tr -d ' ') sets"
cat > "$DOC/README.hpux" << 'EOF'
Recode 3.7.17, changes the character set of files, for HP-UX 11.11, built with GCC 9.5.0
by recipes/recode/build.sh of the hpux-depots repository.

  recode l1..u8 file            in place
  recode u8..html < in > out; recode -l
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

cp "$R/recode.psf" "$PSF"
for cs in recode.configure recode.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/recode-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/recode-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/recode-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/recode-build.status
trap - EXIT

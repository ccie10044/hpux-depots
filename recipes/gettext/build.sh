#!/usr/bin/sh
# GNU gettext 1.0, the tools for translated messages, and libintl,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1063 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/gettext/gettext-1.0.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The programs that read and write .po and .mo files, gettext and ngettext for
# shell scripts, and libintl as a static library for other recipes. libiconv is
# linked in. Without Java, C#, D, Go and Modula-2, and without
# libasprintf, a small helper for C++ programs. The package's tests delete
# directories and are not run; a message goes the whole way here instead.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/gettext-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.0
TARSUM=85d99b79c981a404874c02e0342176cf75c7698e2b51fe41031cf6526d974f1a
TARBALL=/sd/xfer/src/gettext-1.0.tar.gz
SRC=/build/src/gettext-1.0
STAGE=/build/pkg/gettext-${VER}
DEPOT=/build/depots/gettext-${VER}
PSF=/build/src/gettext.psf
PREFIX=/opt/gettext
P="$STAGE$PREFIX"
X="$P/bin/gettext"
DOC="$P/share/doc/gettext"
T=/build/tmp/gettext-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/gettext-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/gettext.psf $R/gettext.configure $R/gettext.unconfigure $TOOLS/hpuxc99.sh "$IC/lib/libiconv.a" /opt/gcc95/lib/libatomic.a; do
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

# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxc99.sh "$L" "$CC"
cd "$SRC"
# -D_PSTAT64: gnulib's getprogname() asks the kernel for the name, and a 64-bit
# kernel answers a 32-bit question with an error: the name would be "?".
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -D_REENTRANT -I$IC/include -D_PSTAT64"
mkdir ic ic/lib
ln -s "$IC/include" ic/include
ln -s "$IC/lib/libiconv.a" ic/lib/libiconv.a
ln -s "$IC/lib/libcharset.a" ic/lib/libcharset.a
# intptr_t is a long here. Some of the configure scripts leave a name in place of
# the prefix that its print formats have.
for f in gettext-runtime gettext-runtime/intl gettext-runtime/libasprintf gettext-tools libtextstyle; do
  sed 's/^  PRIPTR_PREFIX=__PRIPTR_PREFIX;/  PRIPTR_PREFIX=\\"l\\";/' $f/configure > new.c
  eq "$(grep -c '^  PRIPTR_PREFIX=."l.";$' new.c)" "1" "the prefix of pointers in $f"
  cat new.c > $f/configure
done
# The spin lock of the tools calls GCC's functions for compare and exchange.
sed 's|^LIBS = .*$|& /opt/gcc95/lib/libatomic.a|' gettext-tools/src/Makefile.in > new.c
eq "$(grep -c '^LIBS = .*libatomic.a$' new.c)" "1" "the atomic functions for the tools"
cat new.c > gettext-tools/src/Makefile.in
echo "== configure: $(date)"
gl_cv_func_snprintf_retval_c99=no gl_cv_func_fnmatch_posix=no /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --infodir="$PREFIX/share/info" --disable-shared --enable-static --disable-java --disable-csharp --disable-d --disable-go --disable-modula2 --disable-openmp --disable-curses --disable-libasprintf --with-included-gettext --with-libiconv-prefix="$SRC/ic" --without-emacs --without-git --without-xz --without-bzip2 CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/ic/lib" LIBS="-lhpuxc99" > configure.out 2>&1 ||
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
for f in "$P"/lib/*.la "$P/lib/charset.alias" "$P/share/info/dir"; do
  [ ! -f "$f" ] || rm -f "$f"
done
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
# A library for others stands on its own.
for a in $(find "$P/lib" -name "*.a"); do
  sh $TOOLS/lib-standalone.sh "$L/libhpuxc99.a" "$a" || exit 1
done
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
B=$P/bin
"$B/msgfmt" --version | sed -n 1p
W=$SRC/w
mkdir -p "$W/de/LC_MESSAGES"
printf '#include <libintl.h>\n#include <locale.h>\n#include <stdio.h>\nint main(int c, char **v)\n{\n  setlocale(LC_ALL, "");\n  bindtextdomain("hello", v[1]);\n  textdomain("hello");\n  puts(gettext("Good morning"));\n  printf(ngettext("%%d file\\n", "%%d files\\n", c), c);\n  return 0;\n}\n' > "$W/hello.c"
"$B/xgettext" -k -kgettext -kngettext:1,2 -o "$W/hello.pot" "$W/hello.c"
eq "$(grep -c '^msgid' "$W/hello.pot")" "4" "xgettext finds the messages"
cat > "$W/de.po" << 'EOF'
msgid ""
msgstr ""
"Content-Type: text/plain; charset=UTF-8\n"
"Plural-Forms: nplurals=2; plural=(n != 1);\n"

msgid "Good morning"
msgstr "Schönen Morgen"

msgid "%d file\n"
msgid_plural "%d files\n"
msgstr[0] "%d Datei\n"
msgstr[1] "%d Dateien\n"
EOF
"$B/msgmerge" -q -o "$W/new.po" "$W/de.po" "$W/hello.pot"
"$B/msgfmt" -c --statistics -o "$W/de/LC_MESSAGES/hello.mo" "$W/new.po" 2>&1 | grep '2 translated messages' || { echo "SMOKE FAIL: msgfmt"; exit 1; }
"$B/msgunfmt" "$W/de/LC_MESSAGES/hello.mo" | grep '^msgstr "Schönen Morgen"' > /dev/null || { echo "SMOKE FAIL: msgunfmt"; exit 1; }
echo "ok: a catalogue there and back"
eq "$(LANGUAGE=de LC_ALL=en_US.utf8 TEXTDOMAINDIR=$W "$B/gettext" hello 'Good morning')" "Schönen Morgen" "gettext in UTF-8"
eq "$(LANGUAGE=de LC_ALL=en_US.iso88591 TEXTDOMAINDIR=$W "$B/gettext" hello 'Good morning' | "$PERL" -0777 -ne 'print unpack("H*", $_)')" "$(printf 'Sch\366nen Morgen' | "$PERL" -0777 -ne 'print unpack("H*", $_)')" "gettext in Latin-1"
eq "$(LC_ALL=C TEXTDOMAINDIR=$W "$B/ngettext" hello one many 3)" "many" "ngettext without a translation"
eq "$(NAME=you "$B/envsubst" < /dev/null; echo 'to $NAME' | NAME=you "$B/envsubst")" "to you" "envsubst"
"$CC" -I"$P/include" -o "$W/hello" "$W/hello.c" "$P/lib/libintl.a" "$IC/lib/libiconv.a" -lpthread
eq "$(LANGUAGE=de LC_ALL=en_US.utf8 "$W/hello" "$W" | tr '\n' '|')" "Schönen Morgen|2 Dateien|" "a program with libintl.a"
cat > "$DOC/README.hpux" << 'EOF'
GNU gettext 1.0, the tools for translated messages, and libintl, for HP-UX 11.11, built with GCC 9.5.0
by recipes/gettext/build.sh of the hpux-depots repository.

  xgettext -o app.pot *.c; msginit; msgfmt -o app.mo de.po
  CPPFLAGS=-I/opt/gettext/include LIBS="/opt/gettext/lib/libintl.a /opt/libiconv/lib/libiconv.a"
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

cp "$R/gettext.psf" "$PSF"
for cs in gettext.configure gettext.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/gettext-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/gettext-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/gettext-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/gettext-build.status
trap - EXIT

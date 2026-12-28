#!/usr/bin/sh
# Html2text 2.5.0, shows a web page as plain text,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1028 of docs/NEXT-100.md.
#
# Source: https://gitlab.com/grobian/html2text/-/archive/v2.5.0/html2text-v2.5.0.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# C++; libstdc++ and libiconv are linked in. The tests are those of the package.
# realloc() answers NULL for no bytes here, which the program takes for the end of
# memory; it asks for one byte then.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/html2text-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.5.0
TARSUM=763b55c5a10cba36e2fefb47f6e88acb214ef942b983e56ad6bd9ca50ed46d2b
TARBALL=/sd/xfer/src/html2text-v2.5.0.tar.gz
SRC=/build/src/html2text-v2.5.0
STAGE=/build/pkg/html2text-${VER}
DEPOT=/build/depots/html2text-${VER}
PSF=/build/src/html2text.psf
PREFIX=/opt/html2text
P="$STAGE$PREFIX"
X="$P/bin/html2text"
DOC="$P/share/doc/html2text"
T=/build/tmp/html2text-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
IC=/opt/libiconv
CXX=/opt/gcc95/bin/g++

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/html2text.psf $R/html2text.configure $R/html2text.unconfigure "$IC/lib/libiconv.a" /opt/bash/bin/bash /opt/bison/bin/bison /opt/diffutils/bin/diff; do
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
cd "$SRC"
CPP=""
sed 's/void \*ret = realloc(ptr, size);$/void *ret = realloc(ptr, size > 0 ? size : 1);/' Area.cpp > new.cpp
eq "$(grep -c 'realloc(ptr, size > 0 ? size : 1)' new.cpp)" "1" "realloc() for no bytes"
cat new.cpp > Area.cpp
# configure finds out that the iconv() of libiconv takes a const char **, and
# the program does not ask it.
sed 's/\(iconv(iconv_handle_[io]s, \)&procinp,/\1(const char **)\&procinp,/' iconvstream.cpp > new.cpp
eq "$(grep -c 'iconv(iconv_handle_[io]s, (const char \*\*)&procinp,' new.cpp)" "2" "the two calls of iconv()"
cat new.cpp > iconvstream.cpp
# A list deeper than the page is wide got a width below 0, which is 4294967295,
# and the program ended there or later. The width of an input field has the
# limit of the others now: 200 million characters are more than the 256 MB of a
# program. Four of the package's crash tests stopped at these.
sed -e 's/w - indent, Area::LEFT/w > indent ? w - indent : 1, Area::LEFT/' -e 's/^	int size = get_attribute(attributes.get(), "SIZE", -1);$/&\
	if (size > 0)\
		szcheck(size, "INPUT SIZE exceeds limit.");/' format.cpp > new.cpp
eq "$(grep -c 'w > indent ? w - indent : 1' new.cpp) $(grep -c 'w - indent, Area' new.cpp || true) $(grep -c 'szcheck(size' new.cpp)" "2 0 1" "the width of a list and of an input field"
cat new.cpp > format.cpp
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CXX="$CXX" CXXFLAGS="-O2 -I$IC/include" am_cv_func_iconv=yes am_cv_lib_iconv=no ac_cv_func_malloc_0_nonnull=yes ac_cv_func_realloc_0_nonnull=yes YACC="/opt/bison/bin/bison -y" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-static-libstdc++ -static-libgcc" LIBS="$IC/lib/libiconv.a" > configure.out 2>&1 ||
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

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp html2text "$P/bin/html2text"
chmod 755 "$P/bin/html2text"
cp html2text.1 "$P/share/man/man1/html2text.1"
chmod 644 "$P/share/man/man1/html2text.1"
mkdir -p "$P/share/man/man5"
cp html2textrc.5 "$P/share/man/man5/"
chmod 644 "$P/share/man/man5/html2textrc.5"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
(cd tests && PATH=/opt/bash/bin:/opt/diffutils/bin:/opt/coreutils/bin:$PATH H2T="$X" "$MAKE" check > ../suite.out 2>&1) || { tail -n 30 suite.out; echo "SMOKE FAIL: make check"; exit 1; }
grep -E '^[0-9]+ tests|^ran ' suite.out
printf '<h1>T</h1><p>caf&eacute; <b>x</b></p><ul><li>one<li>two</ul>' > "$T/a.html"
eq "$("$X" -ascii "$T/a.html" | tr -s '\n' '|')" "****** T ******|caf'e x|    * one|    * two|" "a page"
rm -f "${T:?}/a.html"
cat > "$DOC/README.hpux" << 'EOF'
html2text 2.5.0, shows a web page as plain text, for HP-UX 11.11, built with GCC 9.5.0
by recipes/html2text/build.sh of the hpux-depots repository.

  html2text page.html
  curl -s URL | html2text
  html2text -links page.html        with a list of the links below

Tables inside tables are laid out again for every level: a newsletter with 145
tables, up to eight deep, took more than six minutes on a 750 MHz PA-8700.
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
sh $TOOLS/depot-printf.sh -o "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/html2text.psf" "$PSF"
for cs in html2text.configure html2text.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/html2text-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/html2text-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/html2text-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/html2text-build.status
trap - EXIT

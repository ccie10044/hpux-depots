#!/usr/bin/sh
# GNU Aspell 0.60.8.3, a spelling checker that guesses well, with an English dictionary,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1038 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/aspell/aspell-0.60.8.3.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The dictionary is aspell6-en 2020.12.07 of the same project, compiled here for
# this machine. C++; libstdc++ and ncurses are linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/aspell-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.60.8.3
TARSUM=0534eae11132405120d11e46bf595bd5dd189bc124ba77a5dd6aae861b48a162
TARBALL=/sd/xfer/src/aspell-0.60.8.3.tar.gz
SRC=/build/src/aspell-0.60.8.3
STAGE=/build/pkg/aspell-${VER}
DEPOT=/build/depots/aspell-${VER}
PSF=/build/src/aspell.psf
PREFIX=/opt/aspell
P="$STAGE$PREFIX"
X="$P/bin/aspell"
DOC="$P/share/doc/aspell"
T=/build/tmp/aspell-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
CXX=/opt/gcc95/bin/g++
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
DICT=/sd/xfer/src/aspell6-en-2020.12.07-0.tar.bz2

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/aspell.psf $R/aspell.configure $R/aspell.unconfigure "$NC/lib/libncursesw.a" "$DICT"; do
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
CPP="-I$NC/include -I$NC/include/ncursesw -D_FILE_OFFSET_BITS=64"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
eq "$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$DICT")" "4c8f734a28a088b88bb6481fcf972d0b2c3dc8da944f7673283ce487eac49fb3" "sha256 of the dictionary"
/usr/bin/bzip2 -dc "$DICT" > dict.tar 2> /dev/null || /opt/bzip2/bin/bzip2 -dc "$DICT" > dict.tar
"$GTAR" xf dict.tar
mv aspell6-en-2020.12.07-0 dict
echo "== configure: $(date)"
CXX="$CXX -static-libstdc++ -static-libgcc" CXXFLAGS="-O2" /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --infodir="$PREFIX/share/info" --disable-shared --disable-nls --enable-compile-in-filters --disable-pspell-compatibility CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-static-libstdc++ -static-libgcc -L$SRC/nc" LIBS="" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
# libtool names -lstdc++ behind a library in C++, and that is the shared one.
sed 's/^postdeps=".*-lstdc++.*"$/postdeps=""/' libtool > new.lt
eq "$(grep -c '^postdeps=.*stdc' libtool) $(grep -c '^postdeps=.*stdc' new.lt || true)" "1 0" "libtool without -lstdc++"
cat new.lt > libtool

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
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
# The .la files name directories of the build. The libraries work without them.
rm -f "${P:?}/lib/libaspell.la" "${P:?}/lib/libpspell.la"
# The scripts start their siblings by name, and Perl is not in /usr/bin here.
for f in prezip precat preunzip; do
  sed -e "s,$PREFIX/bin/prezip-bin,prezip-bin,g" -e "s,prezip-bin -,$PREFIX/bin/prezip-bin -,g" "$P/bin/$f" > new.sh
  cat new.sh > "$P/bin/$f"
  eq "$(grep -c "$PREFIX/bin/prezip-bin -" "$P/bin/$f")" "6" "prezip-bin in $f"
done
sed -e '1s,^#!/usr/bin/perl,#!/opt/perl/bin/perl,' -e "s,| aspell -a,| $PREFIX/bin/aspell -a," "$P/bin/aspell-import" > new.sh
cat new.sh > "$P/bin/aspell-import"
eq "$(grep -c -E "^#!/opt/perl/bin/perl|$PREFIX/bin/aspell -a" "$P/bin/aspell-import")" "2" "aspell-import"
D=$P/lib/aspell-0.60
ASPELL_CONF="data-dir $D;dict-dir $D"
export ASPELL_CONF
cp dict/en.dat dict/en_affix.dat dict/en_phonet.dat dict/*.multi dict/*.alias "$D/"
for f in dict/*.cwl; do
  b=$(basename $f .cwl)
  "$P/bin/prezip-bin" -d < $f | "$P/bin/aspell" --lang=en create master "$D/$b.rws" > dict.out 2>&1 || { tail dict.out; echo "FAIL: dictionary $b"; exit 1; }
done
echo "$(ls "$D"/*.rws | wc -l) word lists compiled"
chmod 644 "$D"/*.rws "$D"/en* "$D"/*.alias
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp dict/Copyright "$DOC/COPYING.dictionary"
chmod 644 "$DOC/COPYING.dictionary"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libstdc++ are most of what the linker wrote.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$(echo swimmer | "$X" -d en_US -a | sed -n 2p)" "*" "a word it knows"
echo swimer | "$X" -d en_US -a | grep '^& swimer .*swimmer' > /dev/null
echo "ok: a word it does not know, and what it may have been"
"$X" -d en_US dump master > "$T/words"
[ "$(wc -l < "$T/words")" -gt 50000 ]
eq "$("$X" -d en_US list < "$T/words" | wc -l | tr -d ' ')" "0" "it knows all $(wc -l < "$T/words" | tr -d ' ') words of its own dictionary"
eq "$(echo 'colour color' | "$X" -d en_US list) $(echo 'colour color' | "$X" -d en_GB list)" "colour color" "American and British"
eq "$(printf '<b>teh</b> <!-- wrng -->\n' | "$X" -d en_US -H list)" "teh" "HTML (-H)"
rm -f "${T:?}/words"
cat > "$DOC/README.hpux" << 'EOF'
GNU Aspell 0.60.8.3, a spelling checker that guesses well, with an English dictionary, for HP-UX 11.11, built with GCC 9.5.0
by recipes/aspell/build.sh of the hpux-depots repository.

  aspell check file.txt         goes through the file on the screen
  aspell list < file.txt        only lists the words it does not know
  aspell -d en_GB check file.txt

The library is /opt/aspell/lib/libaspell.a, in C++.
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

cp "$R/aspell.psf" "$PSF"
for cs in aspell.configure aspell.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/aspell-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/aspell-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/aspell-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/aspell-build.status
trap - EXIT

#!/usr/bin/sh
# Par 1.53.0, reformats paragraphs, comments and quoted mail,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1001 of docs/NEXT-100.md.
#
# Source: https://bitbucket.org/amc-nicemice/par/get/1.53.0.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# The make file is protoMakefile, with the names of the compiler to be filled in.
# test-par is the test of the package. It makes two locales with the localedef of
# Linux; here it takes the ones HP-UX has.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/par-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.53.0
TARSUM=6109b1811630e1e0e76fc87bf60ad9140440a145c9b4c9412fb36b4f73726a04
TARBALL=/sd/xfer/src/par-1.53.0.tar.bz2
SRC=/build/src/amc-nicemice-par-eb0590f6bafc
STAGE=/build/pkg/par-${VER}
DEPOT=/build/depots/par-${VER}
PSF=/build/src/par.psf
PREFIX=/opt/par
P="$STAGE$PREFIX"
X="$P/bin/par"
DOC="$P/share/doc/par"
T=/build/tmp/par-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/par-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/par.psf $R/par.configure $R/par.unconfigure $TOOLS/hpuxlibc.sh; do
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
# In two steps: a pipeline would hide a failure of the first (README).
/opt/bzip2/bin/bzip2 -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"

echo "== make: $(date)"
"$MAKE" -j1 -f protoMakefile CC="$CC -O2 -Wall $CPP -c" LINK1="$CC" LINK2="-L$L -o" buffer.o charset.o errmsg.o par.o reformat.o > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
"$CC" -o par buffer.o charset.o errmsg.o par.o reformat.o -L"$L" -lhpuxlibc
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp par "$P/bin/par"
chmod 755 "$P/bin/par"
cp par.1 "$P/share/man/man1/par.1"
chmod 644 "$P/share/man/man1/par.1"
cp par.doc "$DOC/"
chmod 644 "$DOC/par.doc"
cp releasenotes "$DOC/"
chmod 644 "$DOC/releasenotes"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
sed -e '/^tmpdir=/,/^localedef -f ISO-8859-8/d' -e '/^rm -rf \$tmpdir$/d' \
  -e 's/^locale=en_US$/locale=en_US.iso88591/' -e 's/^locale=he_IL$/locale=iw_IL.iso88598/' test-par > test-par.here
eq "$(grep -c -E 'tmpdir|localedef' test-par.here || true)" "0" "the test makes no locales and deletes nothing"
/usr/bin/sh ./test-par.here "$X" > suite.out 2>&1 || true
# To the Hebrew locale of HP-UX the letters are capitals; two tests want them
# to have no case.
eq "$(sed -n 's/^FAILED: .* P=/P=/p' suite.out | tr '\n' ' ')" "P=_A_a P=_@ " "the tests that differ"
tail -n 1 suite.out
printf '# one two three four five six\n# seven\n# eight nine ten\n' > "$T/a"
eq "$("$X" 24 < "$T/a")" "# one two three four
# five six seven eight
# nine ten" "a comment"
rm -f "${T:?}/a"
cat > "$DOC/README.hpux" << 'EOF'
par 1.53.0, reformats paragraphs, comments and quoted mail, for HP-UX 11.11, built with GCC 9.5.0
by recipes/par/build.sh of the hpux-depots repository.

  par 72 < letter               paragraphs of at most 72 columns
  par 72q                       for mail with > in front
  :map gq {!}par 72<CR>         in vi, for the paragraph the cursor is in

The licence is in par.doc.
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
sh $TOOLS/depot-printf.sh "$P"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/par.psf" "$PSF"
for cs in par.configure par.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/par-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/par-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/par-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/par-build.status
trap - EXIT

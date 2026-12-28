#!/usr/bin/sh
# Quilt 0.69, keeps a stack of patches,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1062 of docs/NEXT-100.md.
#
# Source: https://download.savannah.gnu.org/releases/quilt/quilt-0.69.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Scripts for bash, with the GNU tools of the other depots written into them:
# bash, perl, coreutils, diffutils, findutils, gawk, ggrep, gpatch, gsed and
# diffstat have to be installed. Its own tests delete directories and are not
# run; a stack of my own is.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/quilt-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.69
TARSUM=555ddffde22da3c86d1caf5a9c1fb8a152ac2b84730437bd39cc08849c9f4852
TARBALL=/sd/xfer/src/quilt-0.69.tar.gz
SRC=/build/src/quilt-0.69
STAGE=/build/pkg/quilt-${VER}
DEPOT=/build/depots/quilt-${VER}
PSF=/build/src/quilt.psf
PREFIX=/opt/quilt
P="$STAGE$PREFIX"
X="$P/bin/quilt"
DOC="$P/share/doc/quilt"
T=/build/tmp/quilt-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/quilt.psf $R/quilt.configure $R/quilt.unconfigure /opt/bash/bin/bash /opt/coreutils/bin/gcp /opt/ggrep/bin/grep /opt/gsed/bin/sed /opt/gawk/bin/gawk /opt/diffutils/bin/diff /opt/gpatch/bin/patch /opt/findutils/bin/find /opt/findutils/bin/xargs /opt/diffstat/bin/diffstat; do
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
# The makefile deletes a directory tree first; here the staging area is new.
sed '/^	rm -rf \$(BUILD_ROOT)\$(datadir)\/\$(PACKAGE)\/compat$/d' Makefile.in > new.in
eq "$(grep -c 'rm -rf .*compat$' new.in || true)" "0" "nothing deleted by the installation"
cat new.in > Makefile.in
echo "== configure: $(date)"
/opt/bash/bin/bash ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --with-bash=/opt/bash/bin/bash --with-cp=/opt/coreutils/bin/gcp --with-date=/opt/coreutils/bin/gdate --with-perl=/opt/perl/bin/perl --with-grep=/opt/ggrep/bin/grep --with-tail=/opt/coreutils/bin/gtail --with-tr=/opt/coreutils/bin/gtr --with-stat=/opt/coreutils/bin/gstat --with-sed=/opt/gsed/bin/sed --with-awk=/opt/gawk/bin/gawk --with-mktemp=/opt/coreutils/bin/gmktemp --with-diff=/opt/diffutils/bin/diff --with-patch=/opt/gpatch/bin/patch --with-find=/opt/findutils/bin/find --with-xargs=/opt/findutils/bin/xargs --with-diffstat=/opt/diffstat/bin/diffstat --with-md5sum=/opt/coreutils/bin/gmd5sum --without-getopt --disable-nls CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="" LIBS="" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 SHELL=/opt/bash/bin/bash > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
PATH=/opt/coreutils/libexec/bin:$PATH "$MAKE" SHELL=/opt/bash/bin/bash INSTALL=/opt/coreutils/bin/ginstall install-main BUILD_ROOT="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
"$MAKE" SHELL=/opt/bash/bin/bash INSTALL=/opt/coreutils/bin/ginstall install-compat install-contrib BUILD_ROOT="$STAGE" > install2.out 2>&1 || { tail -n 20 install2.out; exit 1; }
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir w
cd w
W=$SRC/w
q() { QUILT_DIR=$P/share/quilt QUILT_PC=.pc QUILTRC=/dev/null HOME=$W TERM=dumb /opt/bash/bin/bash "$P/bin/quilt" "$@"; }
printf 'one\ntwo\nthree\n' > a
q new first.diff
q add a
printf 'one\n2\nthree\n' > a
q refresh
q new second.diff
q add a
printf 'one\n2\nthree\nfour\n' > a
q refresh --diffstat
eq "$(q series | tr '\n' ' ')" "first.diff second.diff " "two patches"
q pop -a
eq "$(cat a | tr '\n' ' ')" "one two three " "both taken off"
q push
eq "$(cat a | tr '\n' ' ') $(q top)" "one 2 three  first.diff" "the first put on"
q push -a
eq "$(q diff -P first.diff | grep -c '^[-+][^-+]')" "2" "the difference of a patch"
eq "$(q files | tr '\n' ' ')" "a " "the files of a patch"
cd ..
cat > "$DOC/README.hpux" << 'EOF'
quilt 0.69, keeps a stack of patches, for HP-UX 11.11, built with GCC 9.5.0
by recipes/quilt/build.sh of the hpux-depots repository.

  quilt new fix.diff; quilt add file.c; vi file.c; quilt refresh
  quilt pop; quilt push -a; quilt series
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
# Scripts only: depot-pread.sh has no program to look at.
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/quilt.psf" "$PSF"
for cs in quilt.configure quilt.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/quilt-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/quilt-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/quilt-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/quilt-build.status
trap - EXIT

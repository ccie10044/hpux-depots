#!/usr/bin/sh
# Help2man 1.49.3, makes a manual page from --help,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1043 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/help2man/help2man-1.49.3.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# A Perl program; it runs with /opt/perl. Its translations are left out, as they
# need a Perl module for gettext.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/help2man-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.49.3
TARSUM=4d7e4fdef2eca6afe07a2682151cea78781e0a4e8f9622142d9f70c083a2fd4f
TARBALL=/sd/xfer/src/help2man-1.49.3.tar.xz
SRC=/build/src/help2man-1.49.3
STAGE=/build/pkg/help2man-${VER}
DEPOT=/build/depots/help2man-${VER}
PSF=/build/src/help2man.psf
PREFIX=/opt/help2man
P="$STAGE$PREFIX"
X="$P/bin/help2man"
DOC="$P/share/doc/help2man"
T=/build/tmp/help2man-smoke-check.$$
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/help2man.psf $R/help2man.configure $R/help2man.unconfigure /opt/perl/bin/perl; do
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
/opt/xz/bin/xz -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"
cd "$SRC"
CPP=""
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-nls PERL=/opt/perl/bin/perl CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="" LIBS="" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 help2man > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp help2man "$P/bin/help2man"
chmod 755 "$P/bin/help2man"
cp help2man.1 "$P/share/man/man1/help2man.1"
chmod 644 "$P/share/man/man1/help2man.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
eq "$(sed 1q "$X")" "#!/opt/perl/bin/perl -w" "its Perl"
"$X" --version | grep "help2man $VER"
cat > "$T/prog" << 'EOF'
#!/usr/bin/sh
case $1 in
  --version) echo "prog 1.2"; echo; echo "Copyright (C) 2026 Nobody."; ;;
  --help) echo "Usage: prog [OPTION] FILE"; echo "Does a thing."; echo; echo "  -a, --all     all of it"; ;;
esac
EOF
chmod 755 "$T/prog"
"$X" -N -n "does a thing" "$T/prog" > "$T/prog.1"
eq "$(grep -c -E '^\.(TH PROG|SH NAME|SH SYNOPSIS|SH OPTIONS)|^\\fB\\-a\\fR, \\fB\\-\\-all\\fR' "$T/prog.1")" "4" "a page for a program"
nroff -man "$T/prog.1" | grep 'does a thing' > /dev/null
echo "ok: HP's nroff formats it"
rm -f "${T:?}/prog" "${T:?}/prog.1"
cat > "$DOC/README.hpux" << 'EOF'
help2man 1.49.3, makes a manual page from --help, for HP-UX 11.11, built with GCC 9.5.0
by recipes/help2man/build.sh of the hpux-depots repository.

  help2man -N -n "what it does in a few words" ./prog > prog.1

It needs /opt/perl, from recipes/perl.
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

cp "$R/help2man.psf" "$PSF"
for cs in help2man.configure help2man.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/help2man-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/help2man-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/help2man-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/help2man-build.status
trap - EXIT

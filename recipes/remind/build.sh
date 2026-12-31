#!/usr/bin/sh
# Remind 06.03.10, a calendar and an alarm that is written as a script,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1097 of docs/NEXT-100.md.
#
# Source: https://dianne.skoll.ca/projects/remind/download/remind-06.03.10.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Without the graphical tkremind. tests/test-rem deletes a directory recursively;
# the checks below are this recipe's.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/remind-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=06.03.10
TARSUM=92378bb7cf6bf3fbcadb619ba34393ebb5b8f9bc71f804384db88a026a8ebc0d
TARBALL=/sd/xfer/src/remind-06.03.10.tar.gz
SRC=/build/src/remind-06.03.10
STAGE=/build/pkg/remind-${VER}
DEPOT=/build/depots/remind-${VER}
PSF=/build/src/remind.psf
PREFIX=/opt/remind
P="$STAGE$PREFIX"
X="$P/bin/remind"
DOC="$P/share/doc/remind"
T=/build/tmp/remind-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/remind-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/remind.psf $R/remind.configure $R/remind.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64 -include termios.h -Dllabs=__builtin_llabs"
# rem2ps is linked without the libraries.
sed "s,^\(.*-o rem2ps .*\) -lm\$,\1 -lm -L$L -lhpuxlibc," src/Makefile.in > new.mk
eq "$(grep -c 'rem2ps.o.* -lm -L.* -lhpuxlibc$' new.mk)" "1" "the link of rem2ps"
cat new.mk > src/Makefile.in
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
# "remind --print-config-cmd" shows the command line of configure; the build host's directories go out.
sed 's,^#define CONFIG_CMD .*,#define CONFIG_CMD "./configure --prefix=/opt/remind --mandir=/opt/remind/share/man",' src/config.h > new.h
eq "$(grep -c 'CONFIG_CMD "./configure --prefix=/opt/remind --mandir=/opt/remind/share/man"$' src/config.h new.h | cut -d: -f2 | tr '\n' ' ')" "0 1 " "CONFIG_CMD"
cat new.h > src/config.h

echo "== make: $(date)"
"$MAKE" -j1 -C src all > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/remind "$P/bin/remind"
chmod 755 "$P/bin/remind"
cp src/rem2ps "$P/bin/rem2ps"
chmod 755 "$P/bin/rem2ps"
cp man/remind.1 "$P/share/man/man1/remind.1"
chmod 644 "$P/share/man/man1/remind.1"
cp man/rem2ps.1 "$P/share/man/man1/rem2ps.1"
chmod 644 "$P/share/man/man1/rem2ps.1"
mkdir -p "$P/share/remind"
cp -R include/* "$P/share/remind/"
chmod -R a+rX,u+w "$P/share/remind"
cp COPYRIGHT "$DOC/"
chmod 644 "$DOC/COPYRIGHT"
cp docs/WHATSNEW "$DOC/"
chmod 644 "$DOC/WHATSNEW"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cat > "$T/r" << 'EOF'
REM 5 Mar 2026 +2 MSG Tax %b.%
REM Mon 1 MSG first Monday%
REM 28 Feb 2026 AT 14:30 DURATION 1:00 MSG Meeting%
FSET f(n) iif(n < 2, 1, n * f(n - 1))
IF today() == '2026-03-04'
  MSG [f(10)] [easterdate(2027)] [moonphase('2026-03-03')]%
ENDIF
EOF
eq "$("$X" -q "$T/r" 4 Mar 2026 | grep -v '^$' | tr '\n' '|')" "Reminders for Wednesday, 4th March, 2026:|Tax tomorrow.|3628800 2027-03-28 $("$X" -q "$T/r" 4 Mar 2026 | sed -n 's/^3628800 2027-03-28 //p')|" "a file of reminders"
eq "$("$X" -q -s1 "$T/r" 28 Feb 2026 | grep Meeting)" "2026/02/28 * * 60 870 2:30-3:30pm Meeting" "for other programs (-s)"
"$X" -q -c1 "$T/r" 1 Mar 2026 | grep '|Tax today.|' > /dev/null
echo "ok: a calendar on the terminal (-c)"
"$X" -q -p1 "$T/r" 1 Mar 2026 | "$P/bin/rem2ps" | sed 1q | grep '^%!PS-Adobe' > /dev/null
echo "ok: a calendar in PostScript"
rm -f "${T:?}/r"
cat > "$DOC/README.hpux" << 'EOF'
Remind 06.03.10, a calendar and an alarm that is written as a script, for HP-UX 11.11, built with GCC 9.5.0
by recipes/remind/build.sh of the hpux-depots repository.

  remind ~/.reminders           what is due today
  remind -c ~/.reminders        this month as a calendar
  remind -p ~/.reminders | rem2ps | lp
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/remind.psf" "$PSF"
for cs in remind.configure remind.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/remind-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/remind-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/remind-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/remind-build.status
trap - EXIT

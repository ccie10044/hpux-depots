#!/usr/bin/sh
# Calcurse 4.9.1, a calendar and a list of things to do for the terminal,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1098 of docs/NEXT-100.md.
#
# Source: https://calcurse.org/files/calcurse-4.9.1.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its test scripts run here from a copy that deletes no directory (22 of them do); the ones that
# want libfaketime skip themselves. ncurses is linked in. Its own asprintf() gets
# another name, because the C99 library beside it has one too. The names of the zones in a file to import, like Europe/Berlin,
# come from a table of its own, because the libc takes every one of them for UTC;
# a time in UTC was read in the zone of the machine and is read as UTC now.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/calcurse-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=4.9.1
TARSUM=111f58413e62d47e6eda5807f63b589a2b458e4bf3c80f156ded0107957aa675
TARBALL=/sd/xfer/src/calcurse-4.9.1.tar.gz
SRC=/build/src/calcurse-4.9.1
STAGE=/build/pkg/calcurse-${VER}
DEPOT=/build/depots/calcurse-${VER}
PSF=/build/src/calcurse.psf
PREFIX=/opt/calcurse
P="$STAGE$PREFIX"
X="$P/bin/calcurse"
DOC="$P/share/doc/calcurse"
T=/build/tmp/calcurse-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/calcurse-hpuxlibc
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/calcurse.psf $R/calcurse.configure $R/calcurse.unconfigure $TOOLS/hpuxlibc.sh "$NC/lib/libncursesw.a" "$TM" /opt/coreutils/bin/gmktemp $R/calcurse-tty.sh $R/calcurse-zones.c $R/calcurse-zones-test.c $R/calcurse-zones-times.txt; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$NC/include -I$NC/include/ncursesw -D_REENTRANT -Dasprintf=calcurse_asprintf"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
# TZID=Europe/Berlin in a calendar: the libc takes such names for UTC.
"$CC" -O2 $CPP -c -o zones.o $R/calcurse-zones.c
"$CC" -O2 $CPP -o zones-test $R/calcurse-zones-test.c zones.o -L"$L" -lhpuxlibc
./zones-test < $R/calcurse-zones-times.txt
/usr/ccs/bin/ar rc nc/libzones.a zones.o
cat > new.sed << 'EOF'
/^time_t tzdate2sec(/i\
int hpux_zone_time(const char *, int, int, int, int, int, time_t *);\

/^	tzold = getenv("TZ");$/i\
	if (hpux_zone_time(tznew, day.yyyy, day.mm, day.dd, hour, min, &t))\
		return t;\

EOF
sed -f new.sed src/utils.c > new.c
eq "$(grep -c hpux_zone_time new.c)" "2" "the zones in utils.c"
cat new.c > src/utils.c
# For a time in UTC it empties TZ. Here that is the zone of /etc/default/tz.
sed 's/UTC\[\] = "";/UTC[] = "UTC0";/' src/ical.c > new.c
eq "$(grep -c 'UTC\[\] = "UTC0";' new.c)" "1" "UTC in ical.c"
cat new.c > src/ical.c
echo "== configure: $(date)"
ac_cv_search_pthread_create=-lpthread /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-nls --disable-docs CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lzones -lpthread -lhpuxlibc" > configure.out 2>&1 ||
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
cp src/calcurse "$P/bin/calcurse"
chmod 755 "$P/bin/calcurse"
cp doc/calcurse.1 "$P/share/man/man1/calcurse.1"
chmod 644 "$P/share/man/man1/calcurse.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
mkdir t t/bin
cp -r test/data t/data
printf '#!/usr/bin/sh\nexec /opt/coreutils/bin/gmktemp -d "%s/t/tmp.XXXXXX"\n' "$SRC" > t/bin/mktemp
printf '#!/usr/bin/sh\nexec /opt/coreutils/bin/gls "$@"\n' > t/bin/ls
chmod 755 t/bin/mktemp t/bin/ls
# TZ has the names of HP-UX.
for f in test/*.sh; do
  sed -e 's/rm -rf "$[a-z]*"/:/' -e 's,^\( *\)TZ=["'"'"']*America/New_York["'"'"']*,\1TZ=EST5EDT,' -e 's,^\( *\)TZ=["'"'"']*Europe/Copenhagen["'"'"']*,\1TZ=CET-1CEST\,M3.5.0\,M10.5.0/3,' $f > t/$(basename $f)
done
if grep 'rm -r' t/*.sh; then echo "SMOKE FAIL: a test would delete a directory"; exit 1; fi
"$CC" -O2 $CPP -o t/run-test test/run-test.c -L"$L" -lhpuxlibc
chmod 755 t/*.sh
cd t
n=0 bad=0 skip=0
for f in *.sh; do
  [ $f != test-init.sh ] || continue
  n=$((n + 1))
  rc=0
  CALCURSE=$X DATA_DIR=$SRC/t/data TZ=UTC0 PATH=$SRC/t/bin:/opt/gsed/bin:/opt/ggrep/bin:$PATH "$PERL" $TOOLS/limit.pl 120 ./$f > ../one.out 2>&1 < /dev/null || rc=$?
  if [ "$rc" = 77 ] || grep 'skipping' ../one.out > /dev/null; then skip=$((skip + 1)); continue; fi
  [ "$rc" = 0 ] || { bad=$((bad + 1)); echo "differs: $f ($rc)"; head -n 6 ../one.out; }
done
cd ..
[ "$n" -gt 60 ] || { echo "SMOKE FAIL: only $n test scripts"; exit 1; }
eq "$bad" "0" "$n test scripts of the package, $skip of them skipped"
sh $R/calcurse-tty.sh "$X" "$TM" "$T"
cat > "$DOC/README.hpux" << 'EOF'
calcurse 4.9.1, a calendar and a list of things to do for the terminal, for HP-UX 11.11, built with GCC 9.5.0
by recipes/calcurse/build.sh of the hpux-depots repository.

  calcurse                      ? for the keys
  calcurse -a; calcurse -d 7    today's appointments, the next seven days
  calcurse -i file.ics          reads a calendar; a zone in it follows the
                                rule it has now (tzdata 2026f)

Its files are in ~/.local/share/calcurse and ~/.config/calcurse.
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

cp "$R/calcurse.psf" "$PSF"
for cs in calcurse.configure calcurse.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/calcurse-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/calcurse-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/calcurse-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/calcurse-build.status
trap - EXIT

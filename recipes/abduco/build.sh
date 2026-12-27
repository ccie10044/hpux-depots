#!/usr/bin/sh
# Abduco 0.6, sessions with a name that go on when the terminal is gone,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1009 of docs/NEXT-100.md.
#
# Source: https://github.com/martanne/abduco/releases/download/v0.6/abduco-0.6.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The terminal comes from tools/hpuxlibc.c. %F of strftime() is the name of the
# month here, so the list of sessions gets its date in another way. Without a
# command it starts sh and not dvtm, which this system has not.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/abduco-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.6
TARSUM=c90909e13fa95770b5afc3b59f311b3d3d2fdfae23f9569fa4f96a3e192a35f4
TARBALL=/sd/xfer/src/abduco-0.6.tar.gz
SRC=/build/src/abduco-0.6
STAGE=/build/pkg/abduco-${VER}
DEPOT=/build/depots/abduco-${VER}
PSF=/build/src/abduco.psf
PREFIX=/opt/abduco
P="$STAGE$PREFIX"
X="$P/bin/abduco"
DOC="$P/share/doc/abduco"
T=/build/tmp/abduco-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/abduco-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/abduco.psf $R/abduco.configure $R/abduco.unconfigure $TOOLS/hpuxlibc.sh "$TM" $TOOLS/session-tty.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -include $L/include/pty.h"
cp abduco.c abduco.c.orig
sed 's/%a%t %F %T/%a%t %Y-%m-%d %H:%M:%S/' abduco.c.orig > abduco.c
eq "$(grep -c '%Y-%m-%d %H:%M:%S' abduco.c)" "1" "the date in the list"
sed 's/^#define ABDUCO_CMD "dvtm"/#define ABDUCO_CMD "\/usr\/bin\/sh"/' config.def.h > config.h
eq "$(grep -c '^#define ABDUCO_CMD "/usr/bin/sh"$' config.h)" "1" "sh and not dvtm"

echo "== make: $(date)"
"$MAKE" -j1 CC="$CC" CPPFLAGS= CFLAGS="-std=gnu99 -O2 -Wall $CPP -I. -DVERSION=\\\"$VER\\\" -DNDEBUG" LDFLAGS="-L$L -lhpuxlibc" abduco > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp abduco "$P/bin/abduco"
chmod 755 "$P/bin/abduco"
sed "s/VERSION/$VER/g" abduco.1 > "$P/share/man/man1/abduco.1"
chmod 644 "$P/share/man/man1/abduco.1"
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
ABDUCO_SOCKET_DIR=$T
export ABDUCO_SOCKET_DIR
sh $TOOLS/session-tty.sh "$TM" "$T" "$X -c work" "$X -a work"
"$X" -n job /usr/bin/sh -c 'sleep 4; exit 3'
sleep 1
"$X" > "$T/list"
eq "$(grep -c "$(date +%Y-%m-%d).*job" "$T/list")" "1" "the list of sessions"
sleep 5
rc=0
"$X" -a job > "$T/list" 2>&1 < /dev/null || rc=$?
grep 'exit status 3' "$T/list" > /dev/null || { cat "$T/list"; echo "SMOKE FAIL: the status of the job"; exit 1; }
echo "ok: the status of a job that has ended"
rm -f "${T:?}/list"
ls -lR "$T"
rmdir "$T/abduco/root" "$T/abduco"
cat > "$DOC/README.hpux" << 'EOF'
abduco 0.6, sessions with a name that go on when the terminal is gone, for HP-UX 11.11, built with GCC 9.5.0
by recipes/abduco/build.sh of the hpux-depots repository.

  abduco -c work                a session with this name, with sh in it
  Ctrl-\                        leaves it running
  abduco                        the sessions there are; + means it has ended
  abduco -a work                back to it

The sockets are in ~/.abduco. No windows and no scrolling back: that is tmux.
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

cp "$R/abduco.psf" "$PSF"
for cs in abduco.configure abduco.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/abduco-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/abduco-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/abduco-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/abduco-build.status
trap - EXIT

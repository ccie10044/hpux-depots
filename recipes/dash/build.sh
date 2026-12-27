#!/usr/bin/sh
# dash 0.5.13.6 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: the small POSIX
# shell that is /bin/sh on Debian. Runs as root on ama-hpux00.
#
# Source: http://gondor.apana.org.au/~herbert/dash/files/dash-0.5.13.6.tar.gz
# The sha256 below is the one of Homebrew's dash-shell.
#
# The libc has open64() and stat64() and no readdir64(): readdir() does, as an
# entry holds no size of a file. builtins.def is made by itself, before the
# flags that include something: it is what the preprocessor prints.
# struct dirent has no d_type here; dash asks it only to spare itself a look
# at files where a directory is wanted, so stat() answers that instead.
# There is no line editing (that is libedit); a shell for scripts.
# dash has no tests of its own: check.sh and tty.sh are this recipe's.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/dash-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.5.13.6
TARSUM=26aac476f476cef391c600cb064417d82a5465d8fc7c4fd56158c276e86538c1
TARBALL=/sd/xfer/src/dash-0.5.13.6.tar.gz
SRC=/build/src/dash-0.5.13.6
STAGE=/build/pkg/dash-${VER}
DEPOT=/build/depots/dash-${VER}
PSF=/build/src/dash.psf
PREFIX=/opt/dash
P="$STAGE$PREFIX"
X="$P/bin/dash"
DOC="$P/share/doc/dash"
T=/build/tmp/dash-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/dash-hpuxc99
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/dash.psf $R/dash.configure $R/dash.unconfigure $TOOLS/hpuxlibc.sh "$TM" $R/dash-check.sh $R/dash-tty.sh; do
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
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxlibc.sh "$C99" "$CC"
cd "$SRC"
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-D_LARGEFILE64_SOURCE" LDFLAGS="-L$C99" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'STRTO|64|INTMAX|DUPFD|SMALL|LINENO|PRI' config.h
"$MAKE" -C src builtins.def > builtins.out 2>&1 || { tail -n 20 builtins.out; exit 1; }
cp src/expand.c src/expand.c.orig
# lstat() of this system finds "file/" as well, and "echo */" must not.
sed -e '/^		if (c && dp->d_type != DT_DIR/,/^			goto check_int;/d' \
  -e 's|^		if (lstat64(cp, &statb) >= 0)$|		if (*cp \&\& cp[strlen(cp) - 1] == 47 ? stat64(cp, \&statb) >= 0 \&\& S_ISDIR(statb.st_mode) : lstat64(cp, \&statb) >= 0)|' \
  src/expand.c.orig > src/expand.c
eq "$(grep -c 'S_ISDIR(statb.st_mode) : lstat64(cp, &statb) >= 0)$' src/expand.c)" "1" "a name that ends with a slash"
eq "$(grep -c d_type src/expand.c || true) $(($(wc -l < src/expand.c.orig) - $(wc -l < src/expand.c)))" "0 3" "d_type taken out"
FLAGS="-D_LARGEFILE64_SOURCE -Dreaddir64=readdir -Ddirent64=dirent -include $C99/hpuxc99.h -I$C99/include"

echo "== make: $(date)"
"$MAKE" -j1 CPPFLAGS="$FLAGS" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/dash "$X"
chmod 755 "$X"
cp src/dash.1 "$P/share/man/man1/dash.1"
cp COPYING "$DOC/COPYING"
chmod 644 "$P/share/man/man1/dash.1" "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
sh $R/dash-check.sh "$X" "$T"
# A file above 2 GB: a hole, so it takes no room.
"$PERL" -e 'open F, ">", $ARGV[0] or die; print F "first\n"; seek F, 3e9, 0; print F "x"; close F or die' "$T/big"
eq "$("$X" -c '[ -s "$1" ] && read a < "$1"; echo "$a"; echo more >> "$1"; [ -f "$1" ] && echo there' x "$T/big" | tr '\n' ' ')" "first there " "a file of 3 GB"
rm -f "${T:?}/big"
sh $R/dash-tty.sh "$X" "$TM" "$T"
# A configure script of 6000 lines, the one of this package.
CONFIG_SHELL="$X" "$X" ./configure CC="$CC" > by-dash.out 2>&1 || { tail by-dash.out; echo "SMOKE FAIL: configure run by dash"; exit 1; }
eq "$(grep -c "^config.status: creating config.h" by-dash.out)" "1" "a configure script run by dash"
cat > "$DOC/README.hpux" << EOF
dash $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/dash/build.sh of the
hpux-depots repository.

  #!/opt/dash/bin/dash          as the first line of a script
  dash -n script                reads a script without running it

It knows what POSIX asks of a shell, "local", and little more: a script that
runs here will run on Debian and Ubuntu, whose /bin/sh is dash. Arithmetic is
in 64 bits. There is no line editing and no history. HP's /usr/bin/sh,
/sbin/sh and /etc/shells are not changed.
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

cp "$R/dash.psf" "$PSF"
for cs in dash.configure dash.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/dash-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/dash-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/dash-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/dash-build.status
trap - EXIT

#!/usr/bin/sh
# NcFTP 3.3.0, an FTP client with completion, bookmarks and batch transfers,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1075 of docs/NEXT-100.md.
#
# Source: https://www.ncftp.com/public_ftp/ncftp/ncftp-3.3.0-src.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Its configure is of autoconf 2.13. The test fetches and sends files with the
# FTP server of recipes/lftp on 127.0.0.1.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ncftp-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.3.0
TARSUM=7920f884c2adafc82c8e41c46d6f3d22698785c7b3f56f5677a8d5c866396386
TARBALL=/sd/xfer/src/ncftp-3.3.0-src.tar.gz
SRC=/build/src/ncftp-3.3.0
STAGE=/build/pkg/ncftp-${VER}
DEPOT=/build/depots/ncftp-${VER}
PSF=/build/src/ncftp.psf
PREFIX=/opt/ncftp
P="$STAGE$PREFIX"
X="$P/bin/ncftp"
DOC="$P/share/doc/ncftp"
T=/build/tmp/ncftp-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/ncftp-hpuxlibc
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/ncftp.psf $R/ncftp.configure $R/ncftp.unconfigure $TOOLS/hpuxlibc.sh "$NC/lib/libncursesw.a" $R/lftp-ftpd.pl; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$NC/include -I$NC/include/ncursesw"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
# HP's fnmatch() lets "a?" match "a" too when LC_COLLATE is not C. It is C while
# names are compared with a pattern; sorting keeps the user's language.
"$PERL" -0pi -e 's/(#ifdef HAVE_FNMATCH\n)(static void\nRemoteGlobFilter)/$1#include <locale.h>\nstatic int\nCollateCMatch(const char *pattern, const char *name, int flags)\n{\n\tchar old[256], *cp;\n\tint rc;\n\n\tcp = setlocale(LC_COLLATE, NULL);\n\t(void) snprintf(old, sizeof(old), "%s", cp != NULL ? cp : "C");\n\t(void) setlocale(LC_COLLATE, "C");\n\trc = fnmatch(pattern, name, flags);\n\t(void) setlocale(LC_COLLATE, old);\n\treturn (rc);\n}\n\n$2/; s/if \(fnmatch\(pattern, basename,/if (CollateCMatch(pattern, basename,/' libncftp/rglob.c
eq "$(grep -c 'CollateCMatch(' libncftp/rglob.c) $(grep -c '[^"_a-zA-Z]fnmatch(' libncftp/rglob.c)" "2 1" "file name patterns in the C locale"
cat > conf-env.sh << 'EOF'
o=
for a do
  case $a in -*) o="$o $a" ;; *=*) n=${a%%=*}; eval "$n=\${a#*=}"; export $n ;; *) o="$o $a" ;; esac
done
exec /usr/bin/sh ./configure $o
EOF
echo "== configure: $(date)"
/usr/bin/sh conf-env.sh --prefix="$PREFIX" --mandir="$PREFIX/share/man" --sysconfdir="$PREFIX/etc" --disable-ccdv CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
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
cp bin/ncftp "$P/bin/ncftp"
chmod 755 "$P/bin/ncftp"
cp bin/ncftpget "$P/bin/ncftpget"
chmod 755 "$P/bin/ncftpget"
cp bin/ncftpput "$P/bin/ncftpput"
chmod 755 "$P/bin/ncftpput"
cp bin/ncftpls "$P/bin/ncftpls"
chmod 755 "$P/bin/ncftpls"
cp bin/ncftpbatch "$P/bin/ncftpbatch"
chmod 755 "$P/bin/ncftpbatch"
cp bin/ncftpbookmarks "$P/bin/ncftpbookmarks"
chmod 755 "$P/bin/ncftpbookmarks"
ln "$P/bin/ncftpbatch" "$P/bin/ncftpspooler"
cp doc/man/ncftp.1 "$P/share/man/man1/ncftp.1"
chmod 644 "$P/share/man/man1/ncftp.1"
cp doc/man/ncftpget.1 "$P/share/man/man1/ncftpget.1"
chmod 644 "$P/share/man/man1/ncftpget.1"
cp doc/man/ncftpput.1 "$P/share/man/man1/ncftpput.1"
chmod 644 "$P/share/man/man1/ncftpput.1"
cp doc/man/ncftpls.1 "$P/share/man/man1/ncftpls.1"
chmod 644 "$P/share/man/man1/ncftpls.1"
cp doc/man/ncftpbatch.1 "$P/share/man/man1/ncftpbatch.1"
chmod 644 "$P/share/man/man1/ncftpbatch.1"
cp doc/man/ncftpspooler.1 "$P/share/man/man1/ncftpspooler.1"
chmod 644 "$P/share/man/man1/ncftpspooler.1"
cp doc/LICENSE.txt "$DOC/"
chmod 644 "$DOC/LICENSE.txt"
cp doc/CHANGELOG.txt "$DOC/"
chmod 644 "$DOC/CHANGELOG.txt"
cp doc/FIREWALLS_AND_PROXIES.txt "$DOC/"
chmod 644 "$DOC/FIREWALLS_AND_PROXIES.txt"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
W=$SRC/w
mkdir "$W" "$W/root" "$W/home" "$W/get"
"$PERL" -e 'srand 4; print pack("N", rand 4294967295) for 1 .. 60000' > "$W/root/data.bin"
printf 'hello\n' > "$W/up.txt"
"$PERL" $R/lftp-ftpd.pl "$W/port" "$W/root" "$W/log" "$W/flag" 100 > "$W/srv" 2>&1 &
srv=$!
i=0
until [ -s "$W/port" ]; do i=$((i + 1)); [ $i -lt 20 ] || { cat "$W/srv"; echo "SMOKE FAIL: the server does not start"; exit 1; }; sleep 1; done
port=$(cat "$W/port")
HOME=$W/home NCFTPDIR=$W/home
export HOME NCFTPDIR
rc=0
"$P/bin/ncftpget" -V -t 20 -r 1 -F -u guest -p letmein -P "$port" 127.0.0.1 "$W/get" data.bin > "$W/out" 2>&1 || rc=$?
[ "$rc" = 0 ] || { cat "$W/out"; tail "$W/log"; }
eq "$rc" "0" "ncftpget"
cmp "$W/root/data.bin" "$W/get/data.bin"
"$P/bin/ncftpput" -V -t 20 -r 1 -F -u guest -p letmein -P "$port" 127.0.0.1 . "$W/up.txt" > "$W/out" 2>&1 || { cat "$W/out"; tail "$W/log"; echo "SMOKE FAIL: ncftpput"; exit 1; }
eq "$(cat "$W/root/up.txt")" "hello" "ncftpput"
"$P/bin/ncftpls" -t 20 -r 1 -F -u guest -p letmein -P "$port" ftp://127.0.0.1/ > "$W/ls" 2> "$W/out" || { cat "$W/out"; tail "$W/log"; echo "SMOKE FAIL: ncftpls"; exit 1; }
eq "$(grep -c -E 'data.bin|up.txt' "$W/ls")" "2" "ncftpls"
: > "$W/root/mb"
: > "$W/root/mbx"
for l in C en_US.iso88591 en_US.utf8; do
  mkdir "$W/get/$l"
  printf 'lcd %s\nmget mb?\nquit\n' "$W/get/$l" | LC_ALL=$l "$PERL" -e 'alarm 60; exec @ARGV' "$P/bin/ncftp" -u guest -p letmein -P "$port" 127.0.0.1 > "$W/out" 2>&1 || true
  [ "$(ls "$W/get/$l")" = mbx ] || cat "$W/out"
  eq "$(ls "$W/get/$l" | tr '\n' ' ')" "mbx " "files by a pattern, $l"
done
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
cat > "$DOC/README.hpux" << 'EOF'
NcFTP 3.3.0, an FTP client with completion, bookmarks and batch transfers, for HP-UX 11.11, built with GCC 9.5.0
by recipes/ncftp/build.sh of the hpux-depots repository.

  ncftp host                    bookmarks, tab for names, get -R directory
  ncftpget -u user host localdir /path/file
  ncftpput -u user host /remotedir file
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
# depot-fnmatch.sh would list the program. Its one call is made in the C locale,
# and the test above tries a pattern in three locales.
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/ncftp.psf" "$PSF"
for cs in ncftp.configure ncftp.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/ncftp-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ncftp-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/ncftp-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/ncftp-build.status
trap - EXIT

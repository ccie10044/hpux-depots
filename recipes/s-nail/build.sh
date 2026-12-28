#!/usr/bin/sh
# S-nail 14.9.25, a mail program for the terminal and for scripts,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1090 of docs/NEXT-100.md.
#
# Source: https://www.sdaoden.eu/downloads/s-nail-14.9.25.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5, libiconv and ncurses are linked in. HP's mailx stays as it is; this
# one is called s-nail. Its own test deletes directories and is not run.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/s-nail-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=14.9.25
TARSUM=20ff055be9829b69d46ebc400dfe516a40d287d7ce810c74355d6bdc1a28d8a9
TARBALL=/sd/xfer/src/s-nail-14.9.25.tar.xz
SRC=/build/src/s-nail-14.9.25
STAGE=/build/pkg/s-nail-${VER}
DEPOT=/build/depots/s-nail-${VER}
PSF=/build/src/s-nail.psf
PREFIX=/opt/s-nail
P="$STAGE$PREFIX"
X="$P/bin/s-nail"
DOC="$P/share/doc/s-nail"
T=/build/tmp/s-nail-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/s-nail-hpuxlibc
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
IC=/opt/libiconv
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/s-nail.psf $R/s-nail.configure $R/s-nail.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" "$IC/lib/libiconv.a" "$NC/lib/libncursesw.a"; do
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

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$SSL/include -I$IC/include -I$NC/include -I$NC/include/ncursesw -D_REENTRANT"
mkdir ssl
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
ln -s "$IC/lib/libiconv.a" ssl/libiconv.a
ln -s "$NC/lib/libncursesw.a" ssl/libncursesw.a
ln -s "$NC/lib/libncursesw.a" ssl/libtinfow.a
# The program can tell how it was built. It names the compiler and this recipe
# instead of the directories of the build. The configuration's temporary names
# are files; no directory is to go.
sed -e 's/^i=`printf .%s %s %s.n. "${CC}" .*$/i="${CC}"/' -e 's/^i=${COMMLINE}$/i="recipes\/s-nail\/build.sh"/' -e 's/{rm} -rf /{rm} -f /' mk/make-config.sh > new.sh
eq "$(grep -c '^i="${CC}"$' new.sh) $(grep -c '^i="recipes/s-nail' new.sh) $(grep -c '{rm} -[a-z]*r' new.sh || true) $(grep -c '{rm} -f [$]{[to]' new.sh)" "2 1 0 8" "what the program tells of its build"
cat new.sh > mk/make-config.sh
# HP's fnmatch() lets "a?" match "a" too when LC_COLLATE is not C. It is C while
# a pattern becomes file names; sorting by subject keeps the user's language.
"$PERL" -0pi -e 's/# include <fnmatch\.h>
/# include <fnmatch.h>
# include <locale.h>
# include <string.h>
/; s/   if\(a_shexp__glob\(&sgc, &slp\)\)
      cp = \(char\*\)0x1;
   else
      cp = NULL;
/   {
      char lco[256], *lcp;

      lcp = setlocale(LC_COLLATE, NULL);
      strncpy(lco, lcp != NULL ? lcp : "C", sizeof(lco) - 1);
      lco[sizeof(lco) - 1] = 0;
      setlocale(LC_COLLATE, "C");
      cp = a_shexp__glob(&sgc, &slp) ? (char*)0x1 : NULL;
      setlocale(LC_COLLATE, lco);
   }
/' src/mx/shexp.c
eq "$(grep -c 'setlocale(LC_COLLATE' src/mx/shexp.c) $(grep -c 'fnmatch *(myp' src/mx/shexp.c)" "3 1" "file name patterns in the C locale"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
run "$MAKE" CC="$CC" CFLAGS="-O2 $CPP" LDFLAGS="-L$SRC/ssl -L$L" LIBS="-lhpuxlibc -lpthread" OPT_AUTOCC=no VAL_PREFIX=/opt/s-nail VAL_MANDIR=/opt/s-nail/share/man VAL_MTA=/usr/sbin/sendmail VAL_MAIL=/var/mail VAL_TMPDIR=/var/tmp OPT_DOTLOCK=no OPT_USE_PKGSYS=no OPT_IDNA=no OPT_GSSAPI=no OPT_SPAM_FILTER=no VAL_RANDOM=tls SHELL=/usr/bin/sh awk=/opt/gawk/bin/gawk sed=/opt/gsed/bin/sed grep=/opt/ggrep/bin/grep all
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
"$MAKE" DESTDIR="$STAGE" SHELL=/usr/bin/sh install > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
find "$P" -type f | sort | sed "s|$P/||"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/s-nail
"$X" -:/ -Xversion -Xx < /dev/null | head -n 12
W=$SRC/w
mkdir "$W"
printf 'body \303\251\n' | LC_ALL=en_US.utf8 HOME=$W MAILRC=/dev/null "$X" -:/ -Sttycharset=utf-8 -Smta=test://$W/sent -S from=a@example.invalid -s 'a subject' -a COPYING b@example.invalid
grep '^Subject: a subject' "$W/sent" > /dev/null
grep -i '^Content-Type: multipart/mixed' "$W/sent" > /dev/null
echo "ok: a letter with a file in it"
HOME=$W MAILRC=/dev/null "$X" -:/ -R -Y 'headers;from a@example.invalid;x' -f "$W/sent" < /dev/null > "$W/out" 2>&1 || true
grep 'a subject' "$W/out" > /dev/null || { cat "$W/out"; echo "SMOKE FAIL: reads its own mailbox"; exit 1; }
echo "ok: reads the mailbox again"
for l in C en_US.iso88591 en_US.utf8; do
  : > "$W/mb"
  : > "$W/mbx"
  LC_ALL=$l HOME=$W MAILRC=/dev/null "$X" -:/ -R -Y "copy 1 '$W/mb?';x" -f "$W/sent" < /dev/null > "$W/out" 2>&1 || true
  eq "$(grep -c '^Subject' "$W/mb") $(grep -c '^Subject' "$W/mbx")" "0 1" "a mailbox by a pattern, $l"
done
cat > "$DOC/README.hpux" << 'EOF'
S-nail 14.9.25, a mail program for the terminal and for scripts, for HP-UX 11.11, built with GCC 9.5.0
by recipes/s-nail/build.sh of the hpux-depots repository.

  s-nail -s subject -a file user@example.com < text
  s-nail                        the mail of the user

It sends through /usr/sbin/sendmail, or by itself with
mta=smtps://user:password@host in ~/.mailrc.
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

cp "$R/s-nail.psf" "$PSF"
for cs in s-nail.configure s-nail.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/s-nail-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/s-nail-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/s-nail-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/s-nail-build.status
trap - EXIT

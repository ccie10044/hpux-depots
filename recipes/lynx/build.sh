#!/bin/sh
# Build Lynx 2.9.3, the text web browser, into one depot. HP-UX 11.11 ships
# no browser and no program that fetches a URL.
#
# Written from the source of Lynx 2.9.3 and from the traps in README. Built
# on the host on 2026-12-25, on the third run: the first stopped in
# configure (see --with-zlib below) and the second at the screen check (see
# go.sh below).
#
# Source: https://invisible-mirror.net/archives/lynx/tarballs/lynx2.9.3.tar.bz2
#   sha256 174b7f2866a60f3247ba75f5c7dbb10b124aede4a1359312de15f3bfebd2050f
#   checked on the workstation with gpg against lynx2.9.3.tar.bz2.asc and the
#   key 19882D92DDA4C400C22C0D56CC2AF4472167BE03 from
#   https://invisible-island.net/public/. Upstream publishes no checksum file.
#
# What is in the program:
# - OpenSSL 3.5.10, wide ncurses 6.6 and zlib, all from their static
#   archives. A gate checks that the program loads libraries from /usr/lib
#   only.
# - No DirEd. --disable-dired leaves the file manager out of the program: it
#   can remove, move and chmod files. The smoke test checks in four ways
#   that it is out.
# - No NLS, no IPv6 (socat, iperf3, net-snmp and whois are built without it
#   here too), no bzip2, brotli, zstd or IDN.
# - No iconv: am_cv_func_iconv=no. Lynx uses iconv only for Japanese and
#   Chinese pages shown in UTF-8, and the libc iconv faults on a null input
#   pointer (README, iconv).
# - External programs: configure writes into the program the full paths of
#   the helpers it finds (telnet, rlogin, gzip, mv and the like). A gate
#   below fails the build if one of them lies outside HP-UX's own
#   directories, so nothing the box does not have is named. The image viewer
#   for X (xli) is switched off in lynx.cfg.
#
# Where things are: /opt/lynx/etc/lynx.cfg and lynx.lss (the colour styles;
# lynx stops without that file unless it only dumps), the mailcap and
# mime.types it looks for in /opt/lynx/etc too, the help pages in
# /opt/lynx/share/lynx_help. Nothing under /etc. The screen is drawn with the
# terminfo of the ncurses depot, /opt/ncurses/share/terminfo; -dump, -source
# and -version need no terminal description.
#
# What 11.11 needed:
# - vasprintf (hpux-vasprintf.c, hpux-vasprintf.h). The libc has none, and
#   without it Lynx formats with a parser of its own that reads "%lld" as a
#   long: the size column of a directory listing and of an FTP listing
#   would come from one half of a 64-bit off_t. This is from the source; the
#   listing test below is where it shows.
# - prng-loop.patch. Lynx waits in a loop for OpenSSL's generator to report
#   that it is seeded. As the source reads, with an empty entropy daemon
#   that loop does not end, and each pass asks the daemon again (README,
#   Entropy). The patch gives it eight tries.
# - -DUSE_OPENSSL_INCL in CPPFLAGS. configure's link test for --with-ssl
#   includes <ssl.h> and not <openssl/ssl.h> unless that is defined. When the
#   test fails, configure looks for the header under /usr, /usr/local and
#   /opt before the directory it was given, and takes the first OpenSSL it
#   finds there.
# - NCURSES_CONFIG=none and --without-pkg-config: the headers and the archive
#   are found from --with-curses-dir alone.
# - --disable-link-prefix: the link otherwise runs plink.sh, which calls
#   mktemp with a template (HP's mktemp ignores it) and links the program
#   once for every -l option.
# - tools/man-hpux.pl for the manual: HP's nroff prints nothing for \(en.
# - The install targets of the makefile are not run. install-help starts by
#   removing every file under the help directory with find, and install-doc
#   changes modes through a whole tree; the files are copied here one by one.
#
# The smoke test fetches only from 127.0.0.1: local files, a stand-in HTTP
# server (recipes/lynx/httpd.pl) and "openssl s_server" for https. OpenSSL
# is started four times in it: one req, one s_server and two lynx runs.
# HOME, LYNX_CFG and LYNX_TEMP_SPACE of every lynx run point into the
# scratch directory, and LYNX_LSS at the staged lynx.lss.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# BG is the HTTP server of the smoke test while it runs, SP the TLS server,
# and key.txt the key that was made for it. stopall stops both by their
# process ids, waits for them to go and says so when one stays.
BG=
SP=
# The screen check runs lynx in a pane of a tmux server of its own, whose
# socket is in the scratch directory. Until the tmux depot of 2026-12-23 is
# installed, that tmux is in the stage (recipes/nano does the same).
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
stopall() {
  for p in $BG $SP; do
    kill "$p" 2> /dev/null || true
  done
  for p in $BG $SP; do
    n=0
    while kill -0 "$p" 2> /dev/null && [ $n -lt 10 ]; do
      sleep 1 || true
      n=$((n + 1))
    done
    if kill -0 "$p" 2> /dev/null; then
      echo "process $p of the smoke test is still running" || true
    fi
  done
  "$TM" -S "/build/tmp/lynx-check.$$/tmux.sock" kill-server > /dev/null 2>&1 || true
  rm -f "/build/tmp/lynx-check.$$/key.txt"
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lynx-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=2.9.3
TARSUM=174b7f2866a60f3247ba75f5c7dbb10b124aede4a1359312de15f3bfebd2050f
TARBALL=/sd/xfer/src/lynx${VER}.tar.bz2
SRC=/build/src/lynx${VER}
STAGE=/build/pkg/lynx-${VER}
DEPOT=/build/depots/lynx-${VER}
PSF=/build/src/lynx.psf
P="$STAGE/opt/lynx"
T=/build/tmp/lynx-check.$$
# Links to the static archives, and the vasprintf object. Not under
# /build/stage, where the other recipes keep theirs: this one builds in
# /build/src, /build/pkg, /build/tmp and /build/depots only.
K=/build/src/lynx-compat
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
BZIP2=/opt/bzip2/bin/bzip2
[ -x "$BZIP2" ] || BZIP2=/build/pkg/bzip2-1.0.8/opt/bzip2/bin/bzip2
# The staged trees first, as recipes/ldns and recipes/nano take them.
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib
# The openssl program of the https test. It finds its libraries only through
# SHLIB_PATH.
OSSL=/opt/openssl/bin/openssl
OSSLLIB=/opt/openssl/lib/pa1.1
if [ ! -x "$OSSL" ]; then
  OSSL=/build/pkg/openssl-3.5.10/opt/openssl/bin/openssl
  OSSLLIB=/build/pkg/openssl-3.5.10/opt/openssl/lib/pa1.1
fi

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks in
# /wrk/pa20_32-4.6.1/lib. The other recipes make that link when it is
# missing; this one makes no link and only asks for it.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
# The depot goes to /sd/out at the end. The other recipes mount it when it
# is not mounted; mount writes /etc/mnttab, so this one asks first and stops.
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# HP's sh exports COLUMNS and LINES. "|| true": unset of a variable that is
# not set has status 1 there.
unset COLUMNS LINES || true

# Everything the build and the smoke test need, asked for before an hour of
# compiling.
for f in "$TARBALL" /sd/xfer/recipes/lynx.psf /sd/xfer/recipes/lynx.configure \
    /sd/xfer/recipes/lynx.unconfigure /sd/xfer/recipes/lynx-httpd.pl \
    /sd/xfer/recipes/lynx-hpux-vasprintf.c /sd/xfer/recipes/lynx-hpux-vasprintf.h \
    /sd/xfer/recipes/lynx-prng-loop.patch /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-pread.sh \
    /sd/xfer/tools/depot-iconv.sh /sd/xfer/tools/depot-fnmatch.sh \
    /sd/xfer/tools/depot-printf.sh \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" "$SSL/include/openssl/ssl.h" \
    "$NC/lib/libncursesw.a" "$NC/include/curses.h" \
    "$ZLIB/lib/libz.a" "$ZLIB/include/zlib.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing. lynx needs its archive, the lynx-* recipe files and the tools staged, and the openssl, ncurses and zlib depots built or installed with their static archives."
    exit 1
  fi
done
for f in "$CC" "$MAKE" "$PERL" "$GTAR" "$BZIP2" "$OSSL" "$TM" /usr/bin/patch /usr/ccs/bin/nm /usr/ccs/bin/odump; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
echo "archives: $SSL/lib/pa1.1/libssl.a $SSL/lib/pa1.1/libcrypto.a $NC/lib/libncursesw.a $ZLIB/lib/libz.a"
"$PERL" -c /sd/xfer/recipes/lynx-httpd.pl

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# The archive is the one whose signature was checked (sha256 above). cksum
# and size always; the sha256 itself where this perl has Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "2997148536 2852278" "cksum and size of lynx${VER}.tar.bz2"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
if [ -n "$sum" ]; then
  eq "$sum" "$TARSUM" "sha256 of lynx${VER}.tar.bz2"
else
  echo "note: $PERL has no Digest::SHA; the archive was checked by cksum and size only"
fi

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of bzip2 (README).
"$BZIP2" -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure lynx.man lynx.cfg samples/lynx.lss WWW/Library/Implementation/HTTLS.c; do
  if [ ! -f "$SRC/$f" ]; then
    echo "the archive did not unpack to $SRC: no $f"
    exit 1
  fi
done

# The static archives go into the program: a directory that holds libssl.a
# and no libssl.sl is what makes ld take the archive for -lssl, and the same
# for -lncursesw and for -lz. zlib's own directory has libz.sl beside libz.a,
# and Lynx's configure puts -lz on the link line whatever LIBS already names.
mkdir -p "$K/ssl/lib" "$K/nc/lib" "$K/z/lib"
for a in libssl.a libcrypto.a; do
  [ ! -h "$K/ssl/lib/$a" ] || rm -f "${K:?}/ssl/lib/$a"
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
[ ! -h "$K/ssl/include" ] || rm -f "${K:?}/ssl/include"
ln -s "$SSL/include" "$K/ssl/include"
[ ! -h "$K/nc/lib/libncursesw.a" ] || rm -f "${K:?}/nc/lib/libncursesw.a"
ln -s "$NC/lib/libncursesw.a" "$K/nc/lib/libncursesw.a"
[ ! -h "$K/nc/include" ] || rm -f "${K:?}/nc/include"
ln -s "$NC/include" "$K/nc/include"
[ ! -h "$K/z/lib/libz.a" ] || rm -f "${K:?}/z/lib/libz.a"
ln -s "$ZLIB/lib/libz.a" "$K/z/lib/libz.a"
[ ! -h "$K/z/include" ] || rm -f "${K:?}/z/include"
ln -s "$ZLIB/include" "$K/z/include"
eq "$(ls "$K/z/lib" | tr '\n' ' ')" "libz.a " "what the directory given to ld for -lz holds"

# The short steps that nobody has seen on this host come first: they take a
# minute, and the compile takes an hour.
cd "$T"
ulimit -c 0

# vasprintf for the libc that has none. The object goes into LIBS, where
# configure finds it (HAVE_VASPRINTF), and the header with its declaration is
# forced into the compiles of Lynx's library at make time. The test prints
# through it: a 64-bit number with a width, and a string longer than the
# first buffer, which takes the path where the 11.11 vsnprintf returns -1.
cp /sd/xfer/recipes/lynx-hpux-vasprintf.h "$K/hpux-vasprintf.h"
"$CC" -O2 -c -o "$K/hpux-vasprintf.o" /sd/xfer/recipes/lynx-hpux-vasprintf.c
cat > vas.c << 'EOF'
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

static int
f(char **p, const char *fmt, ...)
{
	va_list	ap;
	int	n;

	va_start(ap, fmt);
	n = vasprintf(p, fmt, ap);
	va_end(ap);
	return (n);
}

int
main(void)
{
	char	 big[1001], *p;
	int	 i, n;

	n = f(&p, "%7lld|%lld|%s|%d|%-5s|%.3s|%c|%lu", 1234LL, 5000000000LL,
	    "abc", -42, "xy", "defgh", 'Z', 4000000000UL);
	printf("%d %s\n", n, p);
	for (i = 0; i < 1000; i++)
		big[i] = 'a' + i % 26;
	big[1000] = '\0';
	n = f(&p, "[%s]", big);
	printf("%d %d\n", n, (int)(strlen(p) == 1002 && p[0] == '[' &&
	    p[1001] == ']' && memcmp(p + 1, big, 1000) == 0));
	return (0);
}
EOF
"$CC" -O2 -include "$K/hpux-vasprintf.h" -o vas vas.c "$K/hpux-vasprintf.o"
./vas > vas.out
eq "$(sed -n 1p vas.out)" "49    1234|5000000000|abc|-42|xy   |def|Z|4000000000" "vasprintf with %lld, widths and a precision"
eq "$(sed -n 2p vas.out)" "1002 1" "vasprintf of 1002 characters, past its first buffer"

# What a program with the static libssl and libcrypto has to be linked with.
# git, ldns and net-snmp link them with nothing more; if that fails here,
# -ldld and -lpthread are tried. The program is linked and not run.
cat > sslprobe.c << 'EOF'
#include <openssl/ssl.h>

int
main(void)
{
	return (SSL_shutdown((SSL *)0));
}
EOF
SSLX=
found=0
for x in "" "-ldld" "-lpthread" "-ldld -lpthread"; do
  if "$CC" -I"$K/ssl/include" -o sslprobe sslprobe.c -L"$K/ssl/lib" -lssl -lcrypto $x > sslprobe.out 2>&1; then
    SSLX=$x
    found=1
    break
  fi
done
if [ $found = 0 ]; then
  cat sslprobe.out
  echo "REFUSE: a program with libssl.a and libcrypto.a of $SSL does not link, with or without -ldld and -lpthread"
  exit 1
fi
echo "static OpenSSL links with: -lssl -lcrypto $SSLX"

# zlib as Lynx will use it. With 64-bit file offsets zlib.h turns gzopen()
# into gzopen64(), and the archive has that function only if zlib found
# off64_t when it was built; a missing one would show at the link, after
# the whole compile. The probe reads a file of the smoke test: 123 bytes,
# "gzip -9n" of a page of 126 bytes.
"$PERL" -e 'binmode STDOUT; print pack("H*", $ARGV[0])' \
  1f8b0800000000000203258d4b0ac3300c44f739c59ca086d255113a43363d405c0b2ce2b8068912e7f4f92d8799f786b22f8529cb94985cbd088fd3779644e14e14ee2efe52e7811a7f6abb06881d9e055bd108ada649507a5ddf305de1ba88c1e42f156a783d1f14dac187cb7348cfdb610799584ce67e000000 \
  > zpage.html.gz
eq "$(wc -c < zpage.html.gz | tr -d ' ')" "123" "bytes of the gzip test file"
cat > zprobe.c << 'EOF'
#include <stdio.h>
#include <zlib.h>

int
main(int argc, char **argv)
{
	char	buf[512];
	gzFile	g;
	int	n;

	if (argc != 2 || (g = gzopen(argv[1], "rb")) == NULL)
		return (1);
	n = gzread(g, buf, (unsigned)sizeof(buf) - 1);
	if (n < 0 || gzclose(g) != Z_OK)
		return (2);
	buf[n] = '\0';
	fputs(buf, stdout);
	return (0);
}
EOF
"$CC" -O2 -D_LARGEFILE_SOURCE -D_FILE_OFFSET_BITS=64 -I"$ZLIB/include" -o zprobe zprobe.c "$ZLIB/lib/libz.a" > zprobe.out 2>&1 || {
  cat zprobe.out
  echo "REFUSE: a program compiled for 64-bit file offsets does not link gzopen() from $ZLIB/lib/libz.a"
  exit 1
}
eq "$(./zprobe zpage.html.gz | grep -c 'six times seven is 42')" "1" "lines of the gzip page read with gzopen() and gzread()"

# The manual, through tools/man-hpux.pl and then the pipeline HP's man uses.
# lynx.man has \(en in its title line, which HP's nroff prints as nothing;
# its other special characters are in branches that only groff and troff
# take. The two phrases: the NAME line, and a pair of the quotes the page
# defines as strings.
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$SRC/lynx.man" > lynx.1
tbl -TX lynx.1 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
head -n 20 man.err
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in lynx.1"
"$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual does not say [$w]\n" }' \
  'lynx - a general purpose' '"lynx -help"' < man.txt

cd "$SRC"

# The seeding loop of HTSSLInitPRNG() gets an end.
/usr/bin/patch -p0 < /sd/xfer/recipes/lynx-prng-loop.patch
if [ -f WWW/Library/Implementation/HTTLS.c.rej ]; then
  echo "lynx-prng-loop.patch did not apply"
  exit 1
fi
grep 'tries < 8 && RAND_status() == 0' WWW/Library/Implementation/HTTLS.c > /dev/null ||
  { echo "lynx-prng-loop.patch left no bounded loop in HTTLS.c"; exit 1; }

# Lynx's own sources hold no printf format that the 11.11 libc cannot print
# (%zu, %jd, %td) and no %lc, so the package is not compiled against
# tools/hpuxc99.c. This is the check of that, on the tree that is built.
"$PERL" -ne 'print "$ARGV:$.: $_" if /%[-+ #0-9.*]*([jtz][diouxX]|lc)/; close ARGV if eof' \
  src/*.c src/*.h src/chrtrans/*.c src/chrtrans/*.h \
  WWW/Library/Implementation/*.c WWW/Library/Implementation/*.h ./*.h > "$T/c99fmt.txt"
cat "$T/c99fmt.txt"
eq "$(wc -l < "$T/c99fmt.txt" | tr -d ' ')" "0" "lines of the sources with a C99-only printf format"

# configure. The choices are explained at the top; the rest:
# --with-screen=ncursesw --with-curses-dir --enable-widec: wide ncurses from
#   the directory that holds only the archive.
# --with-ssl="$K/ssl": -I and -L of that directory, then -lssl -lcrypto.
# --with-zlib="$K/z": -I and -L of that directory, then -lz, which there
#   can only be the archive (ld prefers libz.sl to libz.a where it has both).
#   The first run named the archive in LIBS and gave no directory: configure
#   added -lz all the same, ld found no library of that name, and every link
#   test after that one failed ("Configuration does not support
#   color-styles" was where configure gave up).
# LIBS: the vasprintf object and what the probe above found.
# --with-mime-libdir: mailcap and mime.types are looked for in /etc
#   otherwise.
# --disable-rpath-hack: no run-time library path from the -L options.
# --disable-japanese-utf8, --disable-idna, --without-bzlib, --without-brotli,
# --without-zstd: all of them default to "use it if it is there".
am_cv_func_iconv=no NCURSES_CONFIG=none \
  CC="$CC" CFLAGS="-O2" CPPFLAGS="-DUSE_OPENSSL_INCL" \
  LIBS="$K/hpux-vasprintf.o $SSLX" \
  ./configure --prefix=/opt/lynx --sysconfdir=/opt/lynx/etc \
  --mandir=/opt/lynx/share/man --datadir=/opt/lynx/share \
  --with-mime-libdir=/opt/lynx/etc \
  --disable-dired \
  --with-screen=ncursesw --with-curses-dir="$K/nc" --enable-widec --without-pkg-config \
  --with-ssl="$K/ssl" --with-zlib="$K/z" --without-bzlib --without-brotli --without-zstd \
  --disable-idna --disable-japanese-utf8 \
  --disable-link-prefix --disable-rpath-hack

# What configure made of it. config.status keeps the comment of the template
# behind a define, so the lines are matched from their start only.
for d in USE_SSL USE_X509_SUPPORT USE_ZLIB HAVE_VASPRINTF NCURSES WIDEC_CURSES; do
  eq "$(grep -c "^#define $d 1" lynx_cfg.h || true)" "1" "$d in lynx_cfg.h"
done
for d in DIRED_SUPPORT OK_PERMIT USE_BZLIB USE_BROTLI USE_ZSTD USE_IDNA USE_IDN2 \
    ENABLE_IPV6 ENABLE_NLS HAVE_ICONV USE_JAPANESEUTF8_SUPPORT EXP_CHINESEUTF8_SUPPORT \
    USE_GNUTLS_INCL USE_EXTERNALS EXEC_LINKS EXEC_SCRIPTS LYNXCGI_LINKS \
    SYSLOG_REQUESTED_URLS; do
  eq "$(grep -c "^#define $d[ 	]" lynx_cfg.h || true)" "0" "$d in lynx_cfg.h"
done
# USE_OPENSSL_INCL is not in lynx_cfg.h: configure writes it there only when
# it found the headers in a directory named openssl. It comes from CPPFLAGS,
# in both makefiles that compile.
for f in src/makefile WWW/Library/Implementation/makefile; do
  eq "$(grep -c '^CPPFLAGS[ 	]*=.*-DUSE_OPENSSL_INCL' "$f" || true)" "1" "-DUSE_OPENSSL_INCL in the CPPFLAGS of $f"
done
eq "$(grep -c '^#define LYNX_CFG_FILE "/opt/lynx/etc/lynx.cfg"' lynx_cfg.h || true)" "1" "the path of lynx.cfg in lynx_cfg.h"
eq "$(grep -c '^#define LYNX_LSS_FILE "/opt/lynx/etc/lynx.lss"' lynx_cfg.h || true)" "1" "the path of lynx.lss in lynx_cfg.h"
eq "$(grep -c '^#define MIME_LIBDIR "/opt/lynx/etc/"' lynx_cfg.h || true)" "1" "the directory of mailcap and mime.types in lynx_cfg.h"
# The programs lynx will start, with the paths configure found them at.
# Every one has to be in a directory of HP-UX itself: nothing from /opt or
# /usr/local, which the box that installs the depot may not have. A program
# that configure did not find gets no line, and lynx then has no use of it.
grep -E '^#define[ 	]+([A-Z0-9_]+_PATH|SYSTEM_MAIL)[ 	]' lynx_cfg.h | grep -v 'LYNX_CFG_PATH' > "$T/progs.txt" || true
cat "$T/progs.txt"
eq "$(grep -v -c -E '^#define[ 	]+[A-Z0-9_]+[ 	]+"/(usr/bin|usr/sbin|sbin|usr/contrib/bin|usr/lib)/[^/" ]+"' "$T/progs.txt" || true)" "0" \
  "programs compiled in from outside HP-UX's own directories"
# The flags of the link, for the log. Every -L is a directory made above,
# which holds archives only; none of HP's own terminal libraries beside the
# ncurses archive (README, termcap and curses), and nothing from /usr/local.
grep -E '^(CPPFLAGS|LDFLAGS|LIBS|CFLAGS)[ 	]*=' src/makefile
eq "$(grep -E '^(CPPFLAGS|LDFLAGS|LIBS)[ 	]*=' src/makefile | grep -c -E '/usr/local|[ 	]-l(bz2|iconv|intl|idn|idn2|brotlidec|zstd|curses|xcurses|Hcurses|cur_colr|termcap|termlib)([ 	]|$)' || true)" "0" \
  "flags in src/makefile that name /usr/local or a library that was to be absent"
eq "$(grep -E '^(LDFLAGS|LIBS)[ 	]*=' src/makefile | tr ' 	' '\n\n' | grep '^-L' | grep -v -c -E "^-L$K/(ssl|nc|z)/lib\$" || true)" "0" \
  "-L options in src/makefile that are not a directory of archives made above"
eq "$(grep -c '^LINK[ 	]*=.*plink' src/makefile || true)" "0" "plink.sh in the link command"

# SITE_LYDEFS reaches the compiles of WWW/Library/Implementation only, where
# HTString.c is the one caller of vasprintf.
"$MAKE" -j1 SITE_LYDEFS="-include $K/hpux-vasprintf.h" > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
grep 'implicit declaration' make.out || true
eq "$(grep -c 'implicit declaration' make.out || true)" "0" "functions used without a declaration"
grep 'HTString\.c' make.out | head -n 2 || true
if [ ! -f lynx ]; then
  tail -n 40 make.out
  echo "make ended without a lynx program"
  exit 1
fi
# DirEd is src/LYLocal.c, and nothing compiled it.
if [ -f src/LYLocal.o ]; then
  echo "SMOKE FAIL: src/LYLocal.o was compiled: DirEd is in the build"
  exit 1
fi
# The names of the help pages were put into LYHelp.h by a sed script that
# make writes with HP's sed.
eq "$(grep -c '@' LYHelp.h || true)" "0" "placeholders left in LYHelp.h"
grep '"keystrokes/keystroke_help.html"' LYHelp.h > /dev/null ||
  { echo "LYHelp.h does not name keystrokes/keystroke_help.html"; exit 1; }

# Staging by hand: the files the install, install-help and install-doc
# targets would put there.
mkdir -p "$P/bin" "$P/etc" "$P/share/man/man1" "$P/share/lynx_help/keystrokes" "$P/share/doc/lynx"
# Not stripped: tools/depot-fnmatch.sh and its kind read the symbols.
cp lynx "$P/bin/lynx"
chmod 755 "$P/bin/lynx"
cp "$T/lynx.1" "$P/share/man/man1/lynx.1"
# lynx.cfg as install-help leaves it: the help pages of this depot instead of
# the ones on the Internet. And one more line: an empty XLOADIMAGE_COMMAND
# is how lynx.cfg says there is no image viewer for X; the default is
# "xli %s &", which this box does not have.
"$PERL" -pe 's/^HELPFILE:http/#HELPFILE:http/; s/^#(HELPFILE:file:)/$1/; s,/PATH_TO/lynx_help,/opt/lynx/share/lynx_help, if /^[A-Za-z_]*:file:/; s/^#XLOADIMAGE_COMMAND:xli %s &$/XLOADIMAGE_COMMAND:/' \
  lynx.cfg > "$P/etc/lynx.cfg"
eq "$(grep '^[A-Za-z_]*:' "$P/etc/lynx.cfg" | tr '\n' '|')" \
  "STARTFILE:https://lynx.invisible-island.net/|HELPFILE:file://localhost/opt/lynx/share/lynx_help/lynx_help_main.html|DEFAULT_INDEX_FILE:http://scout.wisc.edu/|MINIMAL_COMMENTS:TRUE|XLOADIMAGE_COMMAND:|COLOR:6:brightred:black|" \
  "the settings of the staged lynx.cfg"
cp samples/lynx.lss "$P/etc/lynx.lss"
# The help pages have no placeholders, and help_files.sed changes nothing in
# them when the help is not compressed, so they are copied as they are.
for f in lynx_help/*.html lynx_help/keystrokes/*.html; do
  cp "$f" "$P/share/$f"
done
eq "$(ls "$P/share/lynx_help"/*.html "$P/share/lynx_help/keystrokes"/*.html | wc -l | tr -d ' ')" "24" "help pages in the staged tree"
# about_lynx.html links to these two beside it.
cp COPYING COPYHEADER "$P/share/lynx_help/"
cp COPYING COPYHEADER README "$P/share/doc/lynx/"
chmod 644 "$P/etc/lynx.cfg" "$P/etc/lynx.lss" "$P/share/man/man1/lynx.1" \
  "$P/share/lynx_help"/*.html "$P/share/lynx_help/keystrokes"/*.html \
  "$P/share/lynx_help/COPYING" "$P/share/lynx_help/COPYHEADER" "$P/share/doc/lynx"/*
eq "$(find "$P" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"

# Smoke test from the staged tree.
X="$P/bin/lynx"
cd "$T"
mkdir home tmp d www
# lynx makes a directory of its own inside a temporary directory that others
# can write to; this one is root's alone, so its files go straight into it.
chmod 700 home tmp

# Start one lynx: no proxy, display or trace setting from the environment of
# the build, every file it may write inside the scratch directory, and an
# alarm that ends a run that hangs (lynx sets no handler for SIGALRM, so the
# run then ends with status 142). The second argument is the staged
# lynx.lss; the third is a file of CA certificates, or nothing.
cat > run.pl << 'EOF'
use strict;
use warnings;

my ($t, $lss, $ca, @cmd) = @ARGV;
# The installed perl deletes an environment variable with putenv("NAME="),
# because this libc has no unsetenv(): the child would find the name set,
# with an empty value. So the names are taken out of a copy, and the copy
# is assigned to %ENV, which empties the environment first.
my %env = %ENV;
delete @env{qw(http_proxy https_proxy ftp_proxy gopher_proxy news_proxy
    nntp_proxy snews_proxy wais_proxy finger_proxy cso_proxy rlogin_proxy
    no_proxy HTTP_PROXY HTTPS_PROXY FTP_PROXY NO_PROXY SOCKS5_PROXY
    WWW_HOME LYNX_CFG_PATH LYNX_HELPFILE LYNX_LOCALEDIR LYNX_SAVE_SPACE
    LYNX_TRACE LYNX_TRACE_FILE lynx_cfg lynx_lss NNTPSERVER NOCMDLINE
    SSL_CERT_FILE SSL_CERT_DIR SSL_CLIENT_CERT_FILE SSL_CLIENT_KEY_FILE
    RANDFILE DISPLAY TMPDIR TMP TEMP COLUMNS LINES LC_CTYPE)};
%ENV = %env;
$ENV{HOME} = "$t/home";
$ENV{LYNX_CFG} = "$t/lynx.cfg";
$ENV{LYNX_LSS} = $lss;
$ENV{LYNX_TEMP_SPACE} = "$t/tmp";
$ENV{TERM} = 'vt100';
$ENV{LC_ALL} = 'C';
$ENV{LANG} = 'C';
$ENV{SSL_CERT_FILE} = $ca if $ca ne '';
alarm 120;
exec { $cmd[0] } @cmd;
die "exec $cmd[0]: $!\n";
EOF
CA=
lx() {
  "$PERL" "$T/run.pl" "$T" "$P/etc/lynx.lss" "$CA" "$X" "$@" < /dev/null
}
# One run of lynx: the exit status it has to end with, what the run is, and
# its arguments. stdout goes to out.txt and the messages to err.txt.
run() {
  want=$1
  what=$2
  shift 2
  rc=0
  lx "$@" > out.txt 2> err.txt || rc=$?
  if [ "$rc" != "$want" ]; then
    cat out.txt
    cat err.txt
    echo "SMOKE FAIL: $what: exit $rc, want $want"
    exit 1
  fi
}
# The words of a file on one line. The page layout of a dump (centring,
# margins, the spacing of table cells) was not seen on any host, so the
# dumps are compared word by word.
words() {
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = "" unless defined $_; print join(" ", split), "\n"' < "$1"
}
# After a process was stopped: it is gone, or the test fails.
gone() {
  n=0
  while kill -0 "$1" 2> /dev/null && [ $n -lt 10 ]; do
    sleep 1
    n=$((n + 1))
  done
  if kill -0 "$1" 2> /dev/null; then
    echo "SMOKE FAIL: $2 (process $1) is still running"
    exit 1
  fi
}

# The configuration of the tests: the staged lynx.cfg, the display character
# set of lynx.cfg and not of the locale, and no cookie file. The start page
# of the staged file is on the Internet; here it is a file of the test, so
# that a run that was given no address cannot leave the box.
cp "$P/etc/lynx.cfg" lynx.cfg
cat >> lynx.cfg << EOF
STARTFILE:file://localhost$T/page.html
LOCALE_CHARSET:FALSE
PERSISTENT_COOKIES:FALSE
COOKIE_FILE:$T/home/cookies
COOKIE_SAVE_FILE:$T/home/cookies
EOF

run 0 "lynx -version" -version
cat out.txt
eq "$(sed -n 1p out.txt)" "Lynx Version $VER (26 May 2026)" "the first line of lynx -version"
v2=$(sed -n 2p out.txt)
case "$v2" in
"libwww-FM 2.14, SSL-MM 1.4.1, OpenSSL 3.5.10, ncurses 6.6."*"(wide)") ;;
*)
  echo "SMOKE FAIL: the second line of lynx -version: got [$v2], want [libwww-FM 2.14, SSL-MM 1.4.1, OpenSSL 3.5.10, ncurses 6.6.<date>(wide)]"
  exit 1
  ;;
esac

# The libraries it loads are in /usr/lib.
/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' > loadlist.txt || true
cat loadlist.txt
if [ ! -s loadlist.txt ]; then
  echo "SMOKE FAIL: odump lists no library for $X"
  exit 1
fi
eq "$(grep -v -c -E '[ 	]/usr/lib/[^/ 	]+$' loadlist.txt || true)" "0" "libraries in the load list from outside /usr/lib"

# DirEd is out. One: no DIRED_SUPPORT in lynx_cfg.h and no LYLocal.o, above.
# Two: none of the functions of LYLocal.c is in the program, and vasprintf
# and mainloop are, which shows that nm reads the symbols.
/usr/ccs/bin/nm "$X" 2> /dev/null | "$PERL" -ne 'print "$_\n" for grep { length } split /[\s|]+/' > syms.txt
eq "$(grep -c -E '^(local_dired|dired_options|local_remove|local_modify|local_create|local_install|add_menu_item|reset_dired_menu|clear_tags|tagflag|showtags)$' syms.txt || true)" "0" \
  "functions of the file manager in the program"
for s in mainloop vasprintf; do
  if [ "$(grep -c "^$s\$" syms.txt || true)" -lt 1 ]; then
    echo "SMOKE FAIL: nm does not list $s in $X, so it proves nothing about the DirEd functions"
    exit 1
  fi
done
# Three: the list of restrictions. Lynx has the entries dired_support and
# change_exec_perms only when it is compiled with DirEd; disk_save is there
# in every build.
run 0 "lynx -dump -restrictions" -dump -restrictions
eq "$(grep -c '^USAGE: lynx -restrictions=' out.txt || true)" "1" "the usage line of the list of restrictions"
if [ "$(grep -c 'disk_save' out.txt || true)" -lt 1 ]; then
  cat out.txt
  echo "SMOKE FAIL: the list of restrictions does not name disk_save, so it proves nothing about dired_support"
  exit 1
fi
eq "$(grep -c -E 'dired_support|change_exec_perms' out.txt || true)" "0" "DirEd restrictions in the list"

# A page with two headings, a list, a table, two links and three entities.
cat > page.html << 'EOF'
<html><head><title>Depot page</title></head><body>
<h1>Depot check</h1>
<p>Fish &amp; chips cost &lt;5&gt; coins.</p>
<h2>Parts</h2>
<ul>
<li>alpha</li>
<li>beta</li>
</ul>
<table>
<tr><td>north</td><td>south</td></tr>
<tr><td>east</td><td>west</td></tr>
</table>
<p>See <a href="http://example.com/one">first link</a> and
<a href="http://example.invalid/two">second link</a>.</p>
<p>The quick brown fox jumps over the lazy dog near the bank of the river while the sun goes down.</p>
</body></html>
EOF
WANT='Depot check Fish & chips cost <5> coins. Parts * alpha * beta north south east west See [1]first link and [2]second link. The quick brown fox jumps over the lazy dog near the bank of the river while the sun goes down. References 1. http://example.com/one 2. http://example.invalid/two'
run 0 "dump of a local page" -dump "file://localhost$T/page.html"
cat out.txt
eq "$(words out.txt)" "$WANT" "the words of the dump of the local page"
cp out.txt w80.txt
# The links alone. This one is compared byte for byte: LYList.c prints an
# empty line, the heading, an empty line, and each address after "%4d. ".
run 0 "dump with -listonly" -dump -listonly "file://localhost$T/page.html"
eq "$(tr '\n' '|' < out.txt)" "|References||   1. http://example.com/one|   2. http://example.invalid/two|" "the output of -dump -listonly"
# The source, by the path of the file. -source is a dump too.
run 0 "lynx -source of a local file" -source "$T/page.html"
cmp out.txt page.html
# On a screen. Every run above and below is a dump, and a dump reads no
# lynx.lss, starts no curses and looks up no terminal. This run does all
# three: lynx in a pane of 80 by 24, on the local page, through run.pl like
# the others (TERM=vt100, an end after 120 seconds). q asks "Are you sure
# you want to quit?" and y answers it. The empty echo puts the status on a
# line of its own whatever lynx left on the last line of the screen.
pane() {
  "$TM" -S "$T/tmux.sock" capture-pane -p -t n
}
"$TM" -S "$T/tmux.sock" -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T"
sleep 2
# The command is in a file and what is typed is short: a shell in a pane on
# this host gets 253 characters of a typed line and the rest is dropped
# (measured 2026-12-25). Typed whole, the command was 255 characters long,
# and the last line of the screen read "lynx-exit-$".
cat > go.sh << EOF
$PERL $T/run.pl $T $P/etc/lynx.lss '' $X file://localhost$T/page.html
rc=\$?
echo
echo lynx-exit-\$rc
EOF
"$TM" -S "$T/tmux.sock" send-keys -t n "sh $T/go.sh" Enter
i=0
while ! pane | grep 'Depot check' > /dev/null; do
  i=$((i + 1))
  if [ $i -gt 30 ]; then
    echo "SMOKE FAIL: lynx did not draw the page in the pane; the screen:"
    pane || true
    exit 1
  fi
  sleep 1
done
pane > screen1.txt
cat screen1.txt
for w in 'Fish & chips cost <5> coins' 'first link' 'north' 'the lazy dog'; do
  grep -e "$w" screen1.txt > /dev/null ||
    { echo "SMOKE FAIL: the screen does not show \"$w\""; exit 1; }
done
"$TM" -S "$T/tmux.sock" send-keys -t n q
sleep 2
pane > screen2.txt
grep 'Are you sure you want to quit' screen2.txt > /dev/null ||
  { echo "SMOKE FAIL: no question after q; the screen:"; cat screen2.txt; exit 1; }
"$TM" -S "$T/tmux.sock" send-keys -t n y
i=0
while ! pane | grep '^lynx-exit-' > /dev/null; do
  i=$((i + 1))
  if [ $i -gt 30 ]; then
    echo "SMOKE FAIL: lynx did not end after q and y; the screen:"
    pane || true
    exit 1
  fi
  sleep 1
done
pane > screen3.txt
eq "$(grep -c '^lynx-exit-0$' screen3.txt || true)" "1" "exit status of lynx after q and y on the screen"
"$TM" -S "$T/tmux.sock" kill-server
# 40 columns: the same words on more and shorter lines.
run 0 "dump at 40 columns" -dump -width=40 "file://localhost$T/page.html"
cat out.txt
eq "$(words out.txt)" "$WANT" "the words of the dump at -width=40"
m=$("$PERL" -ne 'chomp; $m = length($_) if length($_) > ($m || 0); END { print(($m || 0), "\n") }' out.txt)
if [ "$m" -gt 40 ]; then
  echo "SMOKE FAIL: the longest line of the dump at -width=40 has $m characters"
  exit 1
fi
n80=$(wc -l < w80.txt | tr -d ' ')
n40=$(wc -l < out.txt | tr -d ' ')
if [ "$n40" -le "$n80" ]; then
  echo "SMOKE FAIL: the dump at -width=40 has $n40 lines and the one at 80 columns has $n80"
  exit 1
fi

# An entity outside ASCII, in the character set of lynx.cfg (ISO 8859-1) and
# in UTF-8. The bytes, in hexadecimal, without the white space around them.
cat > ent.html << 'EOF'
<html><head><title>Entity</title></head><body>
<p>caf&eacute;</p>
</body></html>
EOF
run 0 "dump of an entity" -dump -nolist "file://localhost$T/ent.html"
eq "$("$PERL" -e 'local $/; $_ = <STDIN>; s/\s+//g; print unpack("H*", $_), "\n"' < out.txt)" "636166e9" "the bytes of caf&eacute; in ISO 8859-1"
run 0 "dump of an entity in UTF-8" -dump -nolist -display_charset=utf-8 "file://localhost$T/ent.html"
eq "$("$PERL" -e 'local $/; $_ = <STDIN>; s/\s+//g; print unpack("H*", $_), "\n"' < out.txt)" "636166c3a9" "the bytes of caf&eacute; with -display_charset=utf-8"

# A gzip file is unpacked by the zlib in the program: zpage.html.gz, which
# the zlib probe read before the build.
run 0 "dump of a gzip file" -dump -nolist "file://localhost$T/zpage.html.gz"
eq "$(words out.txt)" "Unpacked by the zlib inside lynx: six times seven is 42." "the words of the page in the gzip file"

# A directory listing. The size column is printed with %lld of a 64-bit
# off_t: this is the line that vasprintf is there for.
"$PERL" -e 'print "x" x 1233, "\n"' > d/sized.txt
run 0 "dump of a directory" -dump "file://localhost$T/d/"
cat out.txt
eq "$(grep -c -E '[ 	]1234[ 	].*sized\.txt' out.txt || true)" "1" "lines of the listing with the size 1234 and the name sized.txt"

# A page of the staged help, by its path in the stage.
run 0 "dump of the help main page" -dump -nolist "file://localhost$P/share/lynx_help/lynx_help_main.html"
case "$(words out.txt)" in
*"Lynx Users Guide"*"Key-stroke Commands"*) ;;
*)
  cat out.txt
  echo "SMOKE FAIL: the dump of the help main page does not name the Users Guide and the key-stroke page"
  exit 1
  ;;
esac

# HTTP. A server on a port of 127.0.0.1 that the system picks
# (recipes/lynx/httpd.pl). It answers five connections and ends: a page, a
# redirect, the page the redirect names, a 404 and the first page again.
cat > www/index.html << 'EOF'
<html><head><title>Stand-in</title></head><body>
<h1>Served page</h1>
<p>This page came over HTTP from the stand-in server on 127.0.0.1.</p>
</body></html>
EOF
cat > www/new.html << 'EOF'
<html><head><title>Moved</title></head><body>
<p>The redirect ended at the new page.</p>
</body></html>
EOF
"$PERL" /sd/xfer/recipes/lynx-httpd.pl "$T/port" "$T/srv.log" "$T/www" 5 > srv.out 2>&1 &
BG=$!
i=0
while [ ! -f port ] && [ $i -lt 20 ]; do
  sleep 1
  i=$((i + 1))
done
if [ ! -f port ]; then
  echo "SMOKE FAIL: the test server wrote no port file:"
  cat srv.out
  exit 1
fi
PORT=$(cat port)
U="http://127.0.0.1:$PORT"
run 0 "dump over HTTP" -dump "$U/"
eq "$(words out.txt)" "Served page This page came over HTTP from the stand-in server on 127.0.0.1." "the words of the page over HTTP"
# A 302 is followed without a question.
run 0 "dump of a redirected address" -dump "$U/old"
eq "$(words out.txt)" "The redirect ended at the new page." "the words of the page after the redirect"
# A 404: the page the server sent with it is shown, and the exit status is 1.
run 1 "dump of an address the server does not have" -dump "$U/missing"
eq "$(words out.txt)" "Not here No such page on the stand-in server." "the words of the page that came with the 404"
run 0 "lynx -source over HTTP" -source "$U/"
cmp out.txt www/index.html
# What the server saw, and how lynx named itself.
eq "$(grep '^REQ ' srv.log | tr '\n' '|')" "REQ GET /|REQ GET /old|REQ GET /new|REQ GET /missing|REQ GET /|" "the requests the server saw"
grep '^UA ' srv.log | sort -u
eq "$(grep -c '^UA Lynx/2\.9\.3 libwww-FM/2\.14 SSL-MM/1\.4\.1 OpenSSL/3\.5\.10$' srv.log || true)" "5" "requests with the User-Agent of this build"
# It has answered its five connections and ends by itself.
rc=0
wait $BG || rc=$?
gone $BG "the test server"
BG=
eq "$rc" "0" "exit status of the test server after five connections"
# Nobody listens there now: no page, and exit status 1.
run 1 "dump from a port with no server" -dump "$U/"
cat err.txt
eq "$(grep -c 'Served page' out.txt || true)" "0" "lines of the page on stdout when the server is gone"

# https. The server is the openssl program on a port of 127.0.0.1, with a key
# and a certificate made here for two days; with -WWW it sends the file the
# address names. Lynx is given the certificate in SSL_CERT_FILE and shows
# the page. Without it lynx has nothing to check the certificate against; in
# a dump the question "continue?" is answered no, and nothing may come out.
# Four starts of OpenSSL in all (README, Entropy).
cat > tls.html << 'EOF'
<html><head><title>TLS</title></head><body>
<p>This page came over TLS from 127.0.0.1.</p>
</body></html>
EOF
TP=$((20000 + $$ % 20000))
i=0
while netstat -an | grep "\.$TP .*LISTEN" > /dev/null && [ $i -lt 20 ]; do
  TP=$((TP + 1))
  i=$((i + 1))
done
HOME="$T/home" SHLIB_PATH=$OSSLLIB "$OSSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 -days 2 \
  -keyout key.txt -out cert.txt 2> req.err || { cat req.err; exit 1; }
# HP's sh does not pass an assignment written in front of exec to the program.
# The server gets ten minutes of its own: an alarm set before an exec stays
# with the process, so it ends even if nobody is left to stop it.
( HOME="$T/home" && SHLIB_PATH=$OSSLLIB && export HOME SHLIB_PATH &&
  exec "$PERL" -e 'alarm 600; exec @ARGV; die "exec $ARGV[0]: $!\n"' \
    "$OSSL" s_server -accept 127.0.0.1:$TP -cert cert.txt -key key.txt -WWW -quiet > s_server.out 2>&1 ) &
SP=$!
i=0
while ! netstat -an | grep "\.$TP .*LISTEN" > /dev/null; do
  i=$((i + 1))
  if [ $i -gt 30 ] || ! kill -0 $SP 2> /dev/null; then
    cat s_server.out
    echo "SMOKE FAIL: the TLS server did not start listening on port $TP"
    exit 1
  fi
  sleep 1
done
CA="$T/cert.txt"
run 0 "dump over https with the certificate in SSL_CERT_FILE" -dump "https://127.0.0.1:$TP/tls.html"
eq "$(words out.txt)" "This page came over TLS from 127.0.0.1." "the words of the page over https"
CA=
run 1 "dump over https with no certificate to check against" -dump "https://127.0.0.1:$TP/tls.html"
cat err.txt
eq "$(grep -c 'came over TLS' out.txt || true)" "0" "lines of the page from the server lynx could not check"
kill $SP 2> /dev/null || true
wait $SP || true
gone $SP "the TLS server"
SP=
rm -f "${T:?}/key.txt"

for f in vas.c vas vas.out sslprobe.c sslprobe sslprobe.out zprobe.c zprobe zprobe.out \
    lynx.1 man.err man.txt c99fmt.txt \
    progs.txt run.pl lynx.cfg out.txt err.txt loadlist.txt syms.txt page.html w80.txt ent.html \
    screen1.txt screen2.txt screen3.txt tmux.sock go.sh \
    zpage.html.gz d/sized.txt www/index.html www/new.html port port.tmp srv.out srv.log \
    tls.html cert.txt req.err s_server.out home/.rnd; do
  rm -f "${T:?}/$f"
done
# Anything else in these is a file the test did not expect lynx to write.
for d in d www home tmp; do
  rmdir "$T/$d" || { echo "SMOKE FAIL: the smoke test left files behind in $T/$d:"; ls -la "$T/$d"; exit 1; }
done
cd /build/tmp
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# 64-bit file offsets: no 32-bit pread or pwrite. No libc iconv and no libc
# fnmatch.
sh /sd/xfer/tools/depot-pread.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"
sh /sd/xfer/tools/depot-fnmatch.sh "$P"
# printf formats of C99, as a report: the program holds OpenSSL, which has
# such formats and prints them itself, so a line here is expected. Lynx's
# own sources were checked before the build.
sh /sd/xfer/tools/depot-printf.sh "$P" || true

cp /sd/xfer/recipes/lynx.psf "$PSF"
for cs in lynx.configure lynx.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/lynx-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/lynx-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/lynx-build.status
trap - EXIT

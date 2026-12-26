#!/bin/sh
# Build GNU Wget 1.25.0, the non-interactive downloader for http, https and
# ftp. 11.11 has no wget; the depot links it as /usr/local/bin/wget.
#
# Written from the source of 1.25.0 and from the traps in README. Built on
# the host on 2026-12-25, on the second run: the first stopped at a count of
# compiler warnings that took two of gnulib's files for a fault (see the
# make step below).
#
# Source: https://ftp.gnu.org/gnu/wget/wget-1.25.0.tar.gz
#   sha256 766e48423e79359ea31e41db9e5c289675947a7fcf2efdcedb726ac9d0da3784
#   checked on the workstation with gpgv against wget-1.25.0.tar.gz.sig and
#   https://ftp.gnu.org/gnu/gnu-keyring.gpg: a good signature of key
#   6B98F637D879C5236E277C5C64FF90AAE8C70AF9. The recipe compares the cksum.
#
# The program has OpenSSL 3.5.10 and zlib linked into it from their
# archives, so it runs with neither depot installed. It is built without
# NLS, IRI and IDN, iconv, libpsl, libuuid, PCRE, c-ares, metalink, IPv6 and
# threads.
#
# What the recipe does for 11.11:
# - No pkg-config. configure asks it for openssl and zlib, and without an
#   answer goes looking with -lssl, -lcrypto and -lz; with OPENSSL_CFLAGS,
#   OPENSSL_LIBS, ZLIB_CFLAGS and ZLIB_LIBS set it asks nothing and takes
#   them as they are. The three archives are given by file name: with -lz ld
#   takes libz.sl when one lies beside the archive.
# - The gnulib answers of recipes/gsed and recipes/ggrep: every printf call
#   to tools/hpuxc99.c, _PSTAT64, _LARGEFILE_SOURCE, the truth about the libc
#   snprintf, gnulib's fnmatch instead of the libc one, no year 2038.
# - No IPv6: socket() for AF_INET6 fails on this host (README, Network
#   programs), and socat, iperf3, net-snmp and whois are built without it
#   too. wget then looks names up with gethostbyname.
# - No threads: wget starts none, and with --disable-threads gnulib asks for
#   no thread library.
# - No iconv: without IRI wget would call it only to convert the name of the
#   file it saves (url.c, convert_fname), and it ends that conversion with
#   the null input pointer the libc iconv faults on (README).
# - No lex: src/css.c comes with the archive. flex would run HP's m4.
# - The manual. doc/wget.1 is not in the archive; doc/Makefile writes it
#   from wget.texi with texi2pod.pl and pod2man, and would also want
#   makeinfo, which is not here. The recipe runs the two perl programs
#   itself. The AUTHOR section has two names in UTF-8, which HP's nroff does
#   not read; the page gets them as the package's AUTHORS file and their own
#   mail addresses spell them, Niksic and Ruehsen. The page says
#   /opt/wget/etc/wgetrc where the source says /usr/local/etc/wgetrc.
# - "make" runs in lib and in src only. The other directories are the
#   documentation, the message catalogues, the fuzzers and two test suites
#   that need perl's HTTP::Daemon or python 3.
#
# Certificates. wget checks the certificate of an https server, and the
# depot carries no CA certificates, as recipes/curl and recipes/git carry
# none. The OpenSSL inside wget looks where recipes/openssl told it to
# (/opt/openssl/ssl/cert.pem and /opt/openssl/ssl/certs) and at
# SSL_CERT_FILE and SSL_CERT_DIR; a file is named with --ca-certificate or
# with ca_certificate in /opt/wget/etc/wgetrc. The depot installs no wgetrc,
# so that swinstall never overwrites one; etc/README says the above.
# Every https start takes a seed for OpenSSL from prngd, as curl does
# (README, Entropy).
#
# The smoke test talks only to 127.0.0.1: to recipes/wget/srv.pl for http
# and to "openssl s_server" for https. The test's own starts of OpenSSL are
# four: one req, one s_server and two of wget.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# BG is the HTTP server of the smoke test while it runs, SP the TLS server,
# and key.txt the key that was made for it. stopall stops both by their
# process ids, waits for them to go and says so when one stays.
BG=
SP=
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
  rm -f "/build/tmp/wget-check.$$/key.txt"
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/wget-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=1.25.0
SRC=/build/src/wget-${VER}
STAGE=/build/pkg/wget-${VER}
DEPOT=/build/depots/wget-${VER}
PSF=/build/src/wget.psf
P="$STAGE/opt/wget"
T=/build/tmp/wget-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
PERL=/opt/perl/bin/perl
# The openssl program of the https test. It finds its libraries only through
# SHLIB_PATH.
OSSL=/opt/openssl/bin/openssl
OSSLLIB=/opt/openssl/lib/pa1.1

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks in
# /wrk/pa20_32-4.6.1/lib. The other recipes make that link when it is
# missing; this one makes no link and says so instead.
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
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# Nothing of the caller's environment sends wget to a proxy, to another
# wgetrc or to another set of certificates.
for v in http_proxy https_proxy ftp_proxy no_proxy HTTP_PROXY HTTPS_PROXY \
    WGETRC SYSTEM_WGETRC SSL_CERT_FILE SSL_CERT_DIR; do
  unset $v || true
done

# The staged OpenSSL and zlib when there are any, else the installed ones.
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
if [ ! -f "$SSL/lib/pa1.1/libssl.a" ] || [ ! -f "$SSL/lib/pa1.1/libcrypto.a" ] ||
    [ ! -f "$SSL/include/openssl/ssl.h" ]; then
  echo "REFUSE: no libssl.a, libcrypto.a and headers of recipes/openssl in /build/pkg/openssl-3.5.10 or /opt/openssl"
  exit 1
fi
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib
if [ ! -f "$ZLIB/lib/libz.a" ] || [ ! -f "$ZLIB/include/zlib.h" ]; then
  echo "REFUSE: no libz.a and zlib.h of recipes/zlib in /build/pkg/zlib-1.4 or /opt/zlib"
  exit 1
fi
echo "archives: $SSL/lib/pa1.1/libssl.a $SSL/lib/pa1.1/libcrypto.a $ZLIB/lib/libz.a"
# What the build, the manual, the smoke test and the packaging need, asked
# for before an hour of compiling.
for f in "$CC" "$MAKE" "$GTAR" "$PERL" /opt/perl/bin/pod2man "$OSSL" /usr/contrib/bin/gzip; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in /sd/xfer/src/wget-${VER}.tar.gz /sd/xfer/recipes/wget-srv.pl \
    /sd/xfer/recipes/wget.psf /sd/xfer/recipes/wget.configure \
    /sd/xfer/recipes/wget.unconfigure /sd/xfer/tools/hpuxc99.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pstat.sh /sd/xfer/tools/depot-fnmatch.sh \
    /sd/xfer/tools/depot-iconv.sh /sd/xfer/tools/depot-pread.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
"$PERL" -c /sd/xfer/recipes/wget-srv.pl

# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and the package is compiled so that all its printf calls go there.
C99=/build/src/wget-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"

# The archive is the one whose signature was checked (sha256 above).
eq "$(cksum < /sd/xfer/src/wget-${VER}.tar.gz | awk '{ print $1, $2 }')" "2333011135 5263736" \
  "cksum and size of wget-${VER}.tar.gz"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/wget-${VER}.tar.gz
mkdir -p "$T"

# The manual first: it takes seconds, and it is the step nobody has seen on
# this host. texi2pod.pl reads version.texi and the other included files
# from the directory it runs in.
cd "$SRC/doc"
"$PERL" texi2pod.pl -D VERSION="$VER" wget.texi wget.pod
# The two names (the bytes are UTF-8 for s with caron, c with acute and u
# with diaeresis) and the path of the system wgetrc.
"$PERL" -pe 's/Nik\xc5\xa1i\xc4\x87/Niksic/g; s/R\xc3\xbchsen/Ruehsen/g; s|/usr/local/etc/wgetrc|/opt/wget/etc/wgetrc|g' \
  wget.pod > wget.pod.new
eq "$("$PERL" -ne '$n += tr/\200-\377//; END { print $n + 0, "\n" }' wget.pod.new)" "0" "bytes outside ASCII left in wget.pod"
eq "$(grep -c 'Hrvoje Niksic' wget.pod.new)" "1" "lines of the manual with the first author's name"
eq "$(grep -c '/opt/wget/etc/wgetrc' wget.pod.new)" "1" "lines of the manual that name the system wgetrc"
mv wget.pod.new wget.pod
/opt/perl/bin/pod2man --center="GNU Wget" --release="GNU Wget $VER" wget.pod > wget.1
eq "$("$PERL" -ne '$n += tr/\200-\377//; END { print $n + 0, "\n" }' wget.1)" "0" "bytes outside ASCII in wget.1"
# Through the pipeline HP's man uses.
tbl -TX wget.1 2> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
head -n 20 "$T/man.err"
eq "$(wc -l < "$T/man.err" | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in wget.1"
for w in '/opt/wget/etc/wgetrc' 'SSL verification failure' 'Server issued an error response'; do
  grep "$w" "$T/man.txt" > /dev/null ||
    { echo "SMOKE FAIL: the formatted manual does not say \"$w\""; exit 1; }
done
cd "$SRC"

# CPPFLAGS: HP's stdio.h declares ftello and fseeko only under
# _LARGEFILE_SOURCE; without it gnulib declares them itself with a 64-bit
# off_t over the 32-bit libc functions (recipes/gpatch). _PSTAT64: gnulib
# takes the program's name for its error messages from pstat_getproc, and
# the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh).
# OPENSSL_* and ZLIB_*: see the head of this file. PKG_CONFIG names a
# program that answers no, so that configure asks it for nothing else even
# if a pkg-config turns up on PATH. LEX=: keeps configure from trying HP's
# lex.
# --with-included-libunistring and the --without-lib*-prefix options: no
# search for a libunistring, libiconv or libintl outside the package.
# am_cv_func_iconv=no: wget without iconv. ac_cv_header_uuid_h=no: with
# --without-libuuid configure still looks for uuid_create() of a uuid.h; a
# WARC file then gets a UUID from wget's own random numbers.
# gl_cv_func_snprintf_retval_c99=no is the truth about the libc snprintf,
# which returns -1 when the output does not fit. configure's test cannot
# see it through hpuxc99.h and GCC 9.
# gl_cv_func_fnmatch_gnu=no: configure tries the libc fnmatch in the C
# locale, where it is right; outside it the libc fnmatch is wrong
# (tools/depot-fnmatch.sh). wget matches the patterns of -A, -R, -I and -X
# and the wildcards of an ftp URL with fnmatch.
# time_t is 32 bits on 11.11, so no year 2038.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" \
  LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  OPENSSL_CFLAGS="-I$SSL/include" OPENSSL_LIBS="$SSL/lib/pa1.1/libssl.a $SSL/lib/pa1.1/libcrypto.a" \
  ZLIB_CFLAGS="-I$ZLIB/include" ZLIB_LIBS="$ZLIB/lib/libz.a" \
  PKG_CONFIG=/usr/bin/false LEX=: \
  ./configure --prefix=/opt/wget --sysconfdir=/opt/wget/etc \
  --with-ssl=openssl --without-libpsl --without-libuuid --without-metalink --without-cares \
  --disable-iri --disable-pcre --disable-pcre2 --disable-ipv6 --disable-nls --disable-xattr \
  --disable-threads --disable-year2038 --disable-rpath --with-included-libunistring \
  --without-libiconv-prefix --without-libintl-prefix --without-libunistring-prefix \
  --disable-manywarnings --disable-dependency-tracking --disable-silent-rules \
  am_cv_func_iconv=no ac_cv_header_uuid_h=no \
  gl_cv_func_snprintf_retval_c99=no gl_cv_func_fnmatch_gnu=no

# What configure made of it. For the log: the tests that ended on a
# declaration. gnulib asks some of its questions that way, so a line here
# is not a failure by itself.
grep 'error: conflicting types for' config.log | sort -u
for d in HAVE_LIBSSL HAVE_LIBZ ENABLE_NTLM ENABLE_DIGEST ENABLE_OPIE ENABLE_DEBUG; do
  eq "$(grep -c "^#define $d 1" src/config.h)" "1" "$d in config.h"
done
for d in ENABLE_IPV6 ENABLE_IRI ENABLE_NLS HAVE_ICONV HAVE_LIBPSL HAVE_LIBUUID HAVE_UUID_CREATE \
    HAVE_LIBPCRE HAVE_LIBPCRE2 HAVE_METALINK HAVE_LIBCARES HAVE_SNPRINTF_RETVAL_C99; do
  eq "$(grep -c "^#define $d " src/config.h)" "0" "$d in config.h"
done
eq "$(grep -c '^REPLACE_FNMATCH = 1' lib/Makefile)" "1" "gnulib's fnmatch chosen in lib/Makefile"
# The libraries of the link, for the log, and none of them by -l where an
# archive was meant.
grep -E '^(LIBS|CLOCK_TIME_LIB|NANOSLEEP_LIB|LIBTHREAD|HOSTENT_LIB|SERVENT_LIB|GETADDRINFO_LIB|INET_NTOP_LIB|LIBSOCKET|SELECT_LIB|POSIX_SPAWN_LIB|PTHREAD_SIGMASK_LIB|GETRANDOM_LIB|LIB_CRYPTO|LIBUNISTRING|LIBICONV|LIBINTL) = ' src/Makefile
grep -E '^#define (HAVE_RAND_EGD|_FILE_OFFSET_BITS|HAVE_CLOCK_GETTIME|HAVE_GETADDRINFO) ' src/config.h || true
eq "$(grep '^LIBS = ' src/Makefile | grep -c -E -e '-l(ssl|crypto|z|iconv|intl|psl|idn2|uuid|pcre|pcre2-8)( |$)')" "0" \
  "libraries named with -l in LIBS that were to be archives or absent"

# lib first, then src, as the package's own fuzz-coverage target does. The
# top Makefile would go on into doc, po, fuzz and the test suites.
# lib/tempname.c multiplies by one 64-bit constant (tools/src-mul64.sh),
# which costs GCC 9.5 about a minute; nothing else in lib or src does.
"$MAKE" -C lib -j1 > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
"$MAKE" -C src -j1 >> make.out 2>&1 || { tail -n 30 make.out; exit 1; }
# No call may be left to a function the compiler had no declaration for, but
# for two that gnulib makes on purpose: vasnprintf.c and strerror.c take the
# macro off snprintf and sprintf and call the libc's own, with formats any
# printf knows (tools/depot-printf.sh looks at those formats below). Under
# the forced header <stdio.h> has declared the two by the header's names, so
# the libc's names have no declaration there and GCC says so.
grep 'implicit declaration' make.out > implicit.out || true
sort implicit.out | uniq -c
eq "$(grep -v -c -E "^(vasnprintf|strerror)\.c:[0-9]+:[0-9]+: warning: (incompatible )?implicit declaration of (built-in )?function .(snprintf|sprintf)." implicit.out || true)" "0" \
  "functions used without a declaration, beside snprintf and sprintf in gnulib's vasnprintf.c and strerror.c"
grep -e "-include $C99/hpuxc99.h" make.out > /dev/null ||
  { echo "the compile lines in make.out do not carry -include $C99/hpuxc99.h"; exit 1; }
grep -e ' -o wget ' make.out || true
test -x src/wget

# "make install" is not run: it goes through doc and po. The program in the
# build tree is the finished one.
mkdir -p "$P/bin" "$P/etc" "$P/share/man/man1" "$P/share/info" "$P/share/doc/wget"
cp src/wget "$P/bin/wget"
chmod 755 "$P/bin/wget"
cp doc/wget.1 "$P/share/man/man1/wget.1"
cp doc/wget.info "$P/share/info/wget.info"
cp COPYING README NEWS AUTHORS doc/sample.wgetrc "$P/share/doc/wget/"
chmod 644 "$P/share/man/man1/wget.1" "$P/share/info/wget.info" "$P"/share/doc/wget/*
cat > "$P/etc/README" << 'EOF'
wget reads /opt/wget/etc/wgetrc when there is one, and then ~/.wgetrc or
the file WGETRC names. The depot installs neither, so that a later
swinstall does not overwrite a file that was written here.
/opt/wget/share/doc/wget/sample.wgetrc is the sample that comes with Wget.

https: wget checks the server's certificate, and the depot carries no CA
certificates. The OpenSSL inside the program looks for them in
/opt/openssl/ssl/cert.pem and /opt/openssl/ssl/certs, and in the file and
directory that SSL_CERT_FILE and SSL_CERT_DIR name. A bundle for every user
of this host goes into /opt/wget/etc/wgetrc as
    ca_certificate = /path/to/ca-bundle.pem
and one download takes it as --ca-certificate=/path/to/ca-bundle.pem.
With no certificate to check against, an https download ends with exit
status 5.

HP-UX 11.11 has no /dev/urandom: an https download takes its random numbers
from prngd, through /var/run/egd-pool.
EOF
chmod 644 "$P/etc/README"

# Smoke test from the staged tree, in a directory of its own. HOME is that
# directory for every run of wget, so that no ~/.wgetrc, ~/.netrc or
# ~/.wget-hsts is read or written.
X="$P/bin/wget"
cd "$T"
ulimit -c 0
HOME="$T" "$X" --version > version.txt
cat version.txt
eq "$(sed -n 1p version.txt | cut -d' ' -f1-3)" "GNU Wget $VER" "wget --version"
tr -s ' ' '\n' < version.txt > words.txt
for w in +https +ssl/openssl +large-file +digest +ntlm +opie -ipv6 -iri -nls -psl -metalink -cares; do
  grep -x -e "$w" words.txt > /dev/null ||
    { echo "SMOKE FAIL: wget --version does not list $w"; exit 1; }
done
eq "$(grep -c '^    /opt/wget/etc/wgetrc (system)$' version.txt)" "1" "the system wgetrc in wget --version"
# OpenSSL and zlib are inside the program: nothing is loaded from outside
# /usr/lib, and no library of that kind is loaded at all.
/usr/ccs/bin/odump -sllibloadlist "$X" > loadlist.txt
cat loadlist.txt
eq "$(awk '$1 ~ /^[0-9]+$/ && $1 > 0 && $NF !~ /^\/usr\/lib\//' loadlist.txt | wc -l | tr -d ' ')" "0" \
  "libraries from outside /usr/lib in the load list"
eq "$(grep -c -E 'lib(ssl|crypto|z|iconv|intl|psl|idn2|unistring|uuid|pcre)[.]' loadlist.txt)" "0" \
  "libraries in the load list that were to be inside the program"

# The file the servers give out: 300000 bytes with every byte value in
# them, in two halves, and the same bytes through gzip.
"$PERL" -e 'binmode STDOUT; my ($k, $n) = @ARGV; print join("", map { chr(($_ * 131 + int($_ / 251) + $k) % 256) } 0 .. $n - 1)' 0 150000 > half.bin
"$PERL" -e 'binmode STDOUT; my ($k, $n) = @ARGV; print join("", map { chr(($_ * 131 + int($_ / 251) + $k) % 256) } 0 .. $n - 1)' 77 150000 > rest.bin
cat half.bin rest.bin > body.bin
eq "$(wc -c < body.bin | tr -d ' ')" "300000" "bytes in the file the test servers give out"
/usr/contrib/bin/gzip -c body.bin > body.gz
WANT=$(cksum < body.bin)

# wget as the test runs it: no wgetrc, no HSTS file, no proxy, one try, and
# only the errors and one line for each file on stderr.
wg() {
  HOME="$T" "$X" --no-config --no-hsts --no-proxy -nv -t 1 -T 60 "$@"
}
# One run of wget: the exit status it has to end with, what the run is, and
# its arguments. stdout goes to out.bin and the messages to err.txt.
run() {
  want=$1
  what=$2
  shift 2
  rc=0
  wg "$@" > out.bin 2> err.txt || rc=$?
  if [ "$rc" != "$want" ]; then
    cat err.txt
    [ ! -f s_server.out ] || cat s_server.out
    echo "SMOKE FAIL: $what: exit $rc, want $want"
    exit 1
  fi
}
# The last lines of the server's log, one request each.
lastreq() {
  tail -n "$1" srv.log | tr '\n' '|'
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

# An HTTP server on a port of 127.0.0.1 that the system picks
# (recipes/wget/srv.pl). It writes one line to srv.log for each request.
"$PERL" /sd/xfer/recipes/wget-srv.pl "$T/port" "$T/body.bin" "$T/body.gz" "$T/srv.log" > srv.out 2>&1 &
BG=$!
i=0
while [ ! -f port ] && [ $i -lt 20 ]; do
  sleep 1
  i=$((i + 1))
done
[ -f port ] || { echo "SMOKE FAIL: the test server wrote no port file:"; cat srv.out; exit 1; }
PORT=$(cat port)
U="http://127.0.0.1:$PORT"
# What every request of this wget carries unless a test says otherwise.
H="ua=Wget/$VER range=- ae=identity"

run 0 "GET of a file" -O get.bin "$U/file.bin"
eq "$(cksum < get.bin)" "$WANT" "cksum and size of the file wget fetched"
eq "$(lastreq 1)" "GET /file.bin 200 $H|" "the request wget sent, with its User-Agent"

run 0 "a 302 that is followed" -O moved.bin "$U/moved"
eq "$(cksum < moved.bin)" "$WANT" "cksum and size of the file behind the redirect"
eq "$(lastreq 2)" "GET /moved 302 $H|GET /file.bin 200 $H|" "the two requests of the redirect"
run 8 "the same redirect with --max-redirect=0" --max-redirect=0 -O nomove.bin "$U/moved"
eq "$(wc -c < nomove.bin | tr -d ' ')" "0" "bytes saved when the redirect was not followed"

run 8 "a page the server does not have" -O missing.bin "$U/missing"
eq "$(lastreq 1)" "GET /missing 404 $H|" "the request that got the 404"
eq "$(wc -c < missing.bin | tr -d ' ')" "0" "bytes saved from the 404"

# -c: the first half of the file is there, and wget asks for the rest with
# a Range request. A second -c finds the file complete: the server answers
# 416 and wget changes nothing.
cp half.bin range.bin
run 0 "-c on a file that is half there" -c "$U/range.bin"
eq "$(cksum < range.bin)" "$WANT" "cksum and size of the file that -c completed"
eq "$(lastreq 1)" "GET /range.bin 206 ua=Wget/$VER range=bytes=150000- ae=identity|" "the Range request of -c"
run 0 "-c on a file that is complete" -c "$U/range.bin"
eq "$(cksum < range.bin)" "$WANT" "cksum and size of the complete file after another -c"
eq "$(lastreq 1)" "GET /range.bin 416 ua=Wget/$VER range=bytes=300000- ae=identity|" "the Range request for a complete file"

run 0 "--spider on a file that is there" --spider "$U/file.bin"
eq "$(lastreq 1)" "HEAD /file.bin 200 $H|" "the request of --spider"
[ ! -f file.bin ] || { echo "SMOKE FAIL: --spider saved a file"; exit 1; }
run 8 "--spider on a page that is not there" --spider "$U/missing"
eq "$(lastreq 1)" "HEAD /missing 404 $H|" "the request of --spider for a missing page"

run 0 "-O - to stdout" -O - "$U/file.bin"
eq "$(cksum < out.bin)" "$WANT" "cksum and size of what -O - wrote to stdout"

run 0 "a POST with --post-data" --post-data='name=value&n=42' -O post.txt "$U/echo"
eq "$(cat post.txt)" "method=POST length=15 type=application/x-www-form-urlencoded body=name=value&n=42" \
  "the POST as the server got it"

# zlib: the server sends the file gzip-encoded and wget saves it unpacked.
run 0 "a gzip-encoded answer with --compression=auto" --compression=auto -O gz.bin "$U/packed"
eq "$(cksum < gz.bin)" "$WANT" "cksum and size of the file that came gzip-encoded"
eq "$(lastreq 1)" "GET /packed 200 ua=Wget/$VER range=- ae=gzip|" "the request that asked for gzip"

eq "$(wc -l < srv.log | tr -d ' ')" "12" "requests the test server saw"
kill $BG || { echo "SMOKE FAIL: the test server was gone before the recipe stopped it:"; cat srv.out; exit 1; }
wait $BG || true
gone $BG "the test server"
BG=
# Nobody listens there now: a network failure is exit status 4.
run 4 "a port with no server" -O none.bin "$U/file.bin"

# https, with the certificate checked. The server is the installed openssl
# program on a port of 127.0.0.1, with a key and a certificate made here for
# two days. It gives out tls.http, a whole HTTP answer with its headers, and
# ends by itself after two connections. wget gets the certificate with
# --ca-certificate and takes the file; without it wget has nothing to check
# the certificate against and has to refuse with exit status 5.
"$PERL" -e 'binmode STDOUT; my $f = shift; printf "HTTP/1.0 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: %d\r\n\r\n", -s $f; open my $h, "<", $f or die "$f: $!\n"; binmode $h; local $/; print <$h>' body.bin > tls.http
TP=$((20000 + $$ % 20000))
i=0
while netstat -an | grep "\.$TP .*LISTEN" > /dev/null && [ $i -lt 20 ]; do
  TP=$((TP + 1))
  i=$((i + 1))
done
HOME="$T" SHLIB_PATH=$OSSLLIB "$OSSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 -days 2 \
  -keyout key.txt -out cert.txt 2> req.err || { cat req.err; exit 1; }
# HP's sh does not pass an assignment written in front of exec to the program.
# The server gets ten minutes of its own: an alarm set before an exec stays
# with the process, so it ends even if nobody is left to stop it.
( HOME="$T" && SHLIB_PATH=$OSSLLIB && export HOME SHLIB_PATH &&
  exec "$PERL" -e 'alarm 600; exec @ARGV; die "exec $ARGV[0]: $!\n"' \
    "$OSSL" s_server -accept 127.0.0.1:$TP -cert cert.txt -key key.txt -HTTP -naccept 2 -quiet > s_server.out 2>&1 ) &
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
run 0 "https with --ca-certificate" --ca-certificate="$T/cert.txt" -O tls.bin "https://127.0.0.1:$TP/tls.http"
eq "$(cksum < tls.bin)" "$WANT" "cksum and size of the file that came over TLS"
run 5 "https with no certificate to check against" -O tls2.bin "https://127.0.0.1:$TP/tls.http"
cat err.txt
eq "$(wc -c < tls2.bin | tr -d ' ')" "0" "bytes saved from the server wget could not check"
# The server has ended after its second connection, or is stopped here.
kill $SP 2> /dev/null || true
wait $SP || true
gone $SP "the TLS server"
SP=
rm -f "${T:?}/key.txt"

for f in man.err man.txt version.txt words.txt loadlist.txt half.bin rest.bin body.bin body.gz \
    port srv.out srv.log out.bin err.txt get.bin moved.bin nomove.bin missing.bin range.bin \
    post.txt gz.bin none.bin tls.http cert.txt req.err s_server.out tls.bin tls2.bin .rnd; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
# Anything else in there is a file the test did not expect wget to write.
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# And no object of the package may call the libc printf family by its own
# name: every format has to go through hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
# Nor may the program take its name from the 32-bit pstat_getproc, match
# with the libc fnmatch, call the libc iconv, or read with pread at a 64-bit
# offset.
sh /sd/xfer/tools/depot-pstat.sh "$P"
sh /sd/xfer/tools/depot-fnmatch.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"
sh /sd/xfer/tools/depot-pread.sh "$P"

cp /sd/xfer/recipes/wget.psf "$PSF"
for cs in wget.configure wget.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/wget-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/wget-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/wget-build.status
trap - EXIT

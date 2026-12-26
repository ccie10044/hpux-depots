#!/usr/bin/sh
# nginx 1.30.9 for HP-UX 11.11 (PA-RISC, 32-bit) with GCC 9.5.0, as the depot
# nginx-1.30.9-hppa-11.11.depot, installed under /opt/nginx.
#
# Source: https://nginx.org/download/nginx-1.30.9.tar.gz
# sha256 ac9d2bdee6da1f98e12eedf25775048dab2ca2253a4979f54f0402eaaf414039.
# FreeBSD's www/nginx/distinfo publishes this sha256 and the size 1335461.
# nginx.org signs the archive: nginx-1.30.9.tar.gz.asc is a good signature of
# the key 43387825DDB1BB97EC36BA5D007C8D7C15D87369 from
# https://nginx.org/keys/arut.key (checked on the workstation; the key comes
# from the same site as the archive).
#
# Staged by the launching session: this file as
# /sd/xfer/recipes/build-nginx.sh, the other files of recipes/nginx as
# /sd/xfer/recipes/nginx-<file> (hpux.patch, probe.c, run.pl, client.pl,
# backend.pl, h2.pl, sample.conf, README.hpux), and nginx.psf,
# nginx.configure and nginx.unconfigure under their own names.
#
# Built on its first run, 2026-12-26. What was decided before that, and
# why, from reading the 1.30.9 source:
#
# 1. Libraries. OpenSSL, PCRE2 and zlib are static. --with-openssl=DIR would
#    build OpenSSL, so nginx is given a directory of links, deps/ in its own
#    source tree, that holds the four archives and the headers and nothing
#    else. The path is relative, as configure and make run in that tree:
#    "nginx -V" prints the options as they were given, and they are true and
#    name no directory of the build host. +b,/usr/lib is the path the loader
#    searches; without it ld would write down deps/lib and the compiler's
#    own directories.
# 2. Events. /dev/poll exists on 11.11, <sys/devpoll.h> does not, so
#    auto/unix answers "not found". kqueue, epoll and eventport belong to
#    other systems. poll and select are left, and with both compiled in the
#    default at run time is select (ngx_event_core_init_conf), so every
#    configuration here says "use poll;".
# 3. Atomic operations. PA-RISC has no compare-and-swap and GCC 9.5 calls
#    __sync functions no library has: the test of auto/cc/conf does not
#    link, NGX_HAVE_ATOMIC_OPS is 0, ngx_spinlock() is empty and
#    ngx_shmtx.c takes fcntl() locks on files. "zone" in upstream needs
#    ngx_rwlock.c, which ends in #error without a real compare-and-swap:
#    the two upstream_zone modules are off. README.hpux says what is safe
#    with more than one worker and what is only close.
# 4. hpux.patch, each hunk with its reason in it:
#      auto/feature       six features are not asked about on HP-UX
#      auto/unix          MAP_ANON is MAP_ANONYMOUS here
#      ngx_posix_config.h the same, and CMSG_SPACE and CMSG_LEN
#      ngx_process.c      no FIOASYNC and F_SETOWN on the master's channel
#      ngx_shmtx.c        EACCES and EAGAIN of F_SETLK mean "locked" (nginx
#                         takes EWOULDBLOCK for EAGAIN on HP-UX, and they
#                         are two numbers), and EINTR of F_SETLKW is not
#                         the end of a worker
#      ngx_errno.c        no malloc(0) for an empty text of strerror()
# 5. Offsets. -D_FILE_OFFSET_BITS=64 comes from here (the HP-UX case of
#    auto/os/conf does not set it), and pread and pwrite are sent to their
#    64-bit calls by name, as README.md of this repository says.
# 6. configure is run by bash: auto/options puts \( \) of a sed command
#    inside back quotes inside double quotes. GNU sed and grep are first in
#    its PATH. It compiles and runs small programs. The ones that run: an
#    empty main, the variadic macros, sys_nerr, mmap with MAP_ANON and of
#    /dev/zero, shmget with IPC_RMID, the sizes of types and the byte order.
#    None opens a socket. Every other test is compiled and linked only.
#    Its "rm -rf objs/autotest*" becomes "rm -f": the names are files.
# 7. Modules off: http_v3 (QUIC is UDP with ancillary data nobody has tried
#    on 11.11), mail, dav, image_filter, geoip, xslt, perl, threads.
# 8. The account compiled in is "nginx", which the host does not have. A
#    configuration that names no other account stops with "getpwnam("nginx")
#    failed" and does not run as somebody else's account.
# 9. OpenSSL's generator is started five times in one run: openssl req, the
#    master and the worker of the TLS instance, openssl s_client, and one
#    curl for two addresses. The first instance has no TLS configured.
#
# The build host has no /dev/random; prngd answers on /var/run/egd-pool.
set -e
BGNGX=
BGBACK=
# Every program the test leaves running was started through nginx-run.pl (or
# is backend.pl, which has an alarm). TERM to run.pl makes it stop the whole
# process group of its program, with KILL after two seconds.
stopall() {
  for p in $BGNGX $BGBACK; do
    kill "$p" 2> /dev/null || true
  done
  for p in $BGNGX $BGBACK; do
    n=0
    while kill -0 "$p" 2> /dev/null && [ $n -lt 15 ]; do
      sleep 1
      n=$((n + 1))
    done
    if kill -0 "$p" 2> /dev/null; then
      echo "process $p of the smoke test does not end"
    fi
  done
}
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nginx-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM
VER=1.30.9
TARSUM=ac9d2bdee6da1f98e12eedf25775048dab2ca2253a4979f54f0402eaaf414039
TARCK="2510125547 1335461"
TARBALL=/sd/xfer/src/nginx-${VER}.tar.gz
SRC=/build/src/nginx-${VER}
STAGE=/build/pkg/nginx-${VER}
DEPOT=/build/depots/nginx-${VER}
PSF=/build/src/nginx.psf
P="$STAGE/opt/nginx"
X="$P/sbin/nginx"
T=/build/tmp/nginx-smoke-check.$$
H="$T/home-of-the-nginx-test"
W="$T/html"
L="$T/logs"
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
GCC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GSED=/opt/gsed/bin/sed
GGREP=/opt/ggrep/bin/grep
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
SHB=/opt/bash/bin/bash
[ -x "$SHB" ] || SHB=/build/pkg/bash-5.3/opt/bash/bin/bash
MANDOC=/build/pkg/mandoc-1.14.6/opt/mandoc/bin/mandoc
[ -x "$MANDOC" ] || MANDOC=/opt/mandoc/bin/mandoc
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
PCRE=/build/pkg/pcre2-10.50/opt/pcre2
[ -f "$PCRE/lib/libpcre2-8.a" ] || PCRE=/opt/pcre2
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib
CURL=/build/pkg/curl-8.24.0/opt/curl/bin/curl
[ -x "$CURL" ] || CURL=/opt/curl/bin/curl
OSSL="$SSL/bin/openssl"
SEED=/var/run/egd-pool

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
umask 022
ulimit -c 0
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
LC_ALL=C
export LC_ALL
TMPDIR0=${TMPDIR:-}
TMPDIR=/build/tmp
export TMPDIR
# "|| true": unset of an unset variable returns 1.
unset COLUMNS LINES || true
unset CC CFLAGS CPPFLAGS LDFLAGS LIBS MAKEFLAGS MFLAGS MAKELEVEL GZIP || true
unset NGINX OPENSSL_CONF SHLIB_PATH || true

# Everything the build, the smoke test and the packaging use is asked for
# here, before the compile.
for f in "$TARBALL" $R/nginx.psf $R/nginx.configure $R/nginx.unconfigure \
    $R/nginx-hpux.patch $R/nginx-probe.c $R/nginx-run.pl $R/nginx-client.pl \
    $R/nginx-backend.pl $R/nginx-h2.pl $R/nginx-sample.conf \
    $R/nginx-README.hpux \
    $TOOLS/man-hpux.pl $TOOLS/man-body.pl $TOOLS/man-scan.pl $TOOLS/man-check.pl \
    $TOOLS/make-implicit.sh $TOOLS/depot-buildpaths.pl $TOOLS/depot-deps.sh \
    $TOOLS/depot-printf.sh $TOOLS/depot-pread.sh $TOOLS/egd-level.pl \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h" \
    "$PCRE/lib/libpcre2-8.a" "$PCRE/include/pcre2.h" \
    "$ZLIB/lib/libz.a" "$ZLIB/include/zlib.h" "$ZLIB/include/zconf.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing (the helpers of recipes/nginx are staged as $R/nginx-<file>, the tools under $TOOLS; the archives come from recipes/openssl, recipes/pcre2 and recipes/zlib)"
    exit 1
  fi
done
for f in "$GCC" "$MAKE" "$PERL" "$GSED" "$GGREP" "$GTAR" "$SHB" "$MANDOC" \
    "$CURL" "$OSSL" /usr/contrib/bin/gzip /usr/bin/patch /usr/bin/env \
    /usr/bin/id /usr/ccs/bin/odump /usr/ccs/bin/nm /usr/sbin/swpackage \
    /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for c in tbl neqn nroff col awk sed grep find sort uniq cmp wc tr head tail ls ps \
    netstat cksum strings date uname; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
if [ "$(/usr/bin/id -u)" != 0 ]; then
  echo "REFUSE: the master process of nginx has to start as root to give its workers the account bin"
  exit 1
fi
if ! "$PERL" -e 'my @u = getpwnam("bin"); my @g = getgrnam("bin"); exit((@u && $u[2] != 0 && @g && $g[2] != 0) ? 0 : 1)'; then
  echo "REFUSE: no user bin or no group bin, or one of them has the id 0 (the workers of the test run as bin)"
  exit 1
fi
if ! "$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' "$SEED"; then
  echo "REFUSE: $SEED is not a socket. Without prngd OpenSSL has no seed and the TLS part of the test cannot run."
  exit 1
fi
OV=$("$PERL" -ne 'print $1 if /^\s*#\s*define\s+OPENSSL_VERSION_TEXT\s+"(.*)"/' "$SSL/include/openssl/opensslv.h")
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: $SSL/include/openssl/opensslv.h says [$OV]; nginx.psf and README.hpux say OpenSSL 3.5.10"; exit 1 ;;
esac

# The archive.
ls -l "$TARBALL"
got=$(cksum < "$TARBALL" | awk '{ print $1, $2 }')
if [ "$got" != "$TARCK" ]; then
  echo "FAIL: cksum and size of $TARBALL: got [$got], want [$TARCK]"
  exit 1
fi
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
if [ "$sum" != "$TARSUM" ]; then
  echo "FAIL: sha256 of $TARBALL: got [$sum], want [$TARSUM]"
  exit 1
fi
echo "sha256 $sum"

# A tree of an earlier run is moved aside, not deleted.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir "$T" "$H" "$W" "$L"
cd "$T"

# ---------------------------------------------------------------------
# Functions of the checks.
eq() {
  if [ "$1" != "$2" ]; then
    echo "FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# has <file> <pattern> <what>, hasnot <file> <pattern> <what>: extended
# regular expressions, without \> and \<, which HP's grep -E does not know.
# hasf <file> <text> <what>: the text as it is written.
has() {
  if ! grep -E -e "$2" "$1" > /dev/null; then
    cat "$1"
    echo "FAIL: $3: no line with [$2] in $1"
    exit 1
  fi
}
hasnot() {
  if grep -E -e "$2" "$1"; then
    echo "FAIL: $3: the lines above, with [$2], are in $1"
    exit 1
  fi
}
hasf() {
  if ! grep -F -e "$2" "$1" > /dev/null; then
    cat "$1"
    echo "FAIL: $3: no line with the text [$2] in $1"
    exit 1
  fi
}
same() {
  if ! cmp "$1" "$2"; then
    ls -l "$1" "$2"
    echo "FAIL: $3: the two files differ"
    exit 1
  fi
}
# emptydir <directory>: remove it; a file nobody expected is a failure.
emptydir() {
  if ! rmdir "$1"; then
    ls -la "$1"
    echo "FAIL: files nobody expected are in $1"
    exit 1
  fi
}
# ended <pid> <seconds> <what>: the process ends within that time.
ended() {
  n=0
  while kill -0 "$1" 2> /dev/null; do
    if [ $n -ge "$2" ]; then
      echo "FAIL: $3 (process $1) still runs after $2 seconds"
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
}
# pickport <first>: PORT becomes the first port from there on that nothing
# listens on.
pickport() {
  PORT=$1
  i=0
  while netstat -an | grep "\.$PORT .*LISTEN" > /dev/null && [ $i -lt 50 ]; do
    PORT=$((PORT + 1))
    i=$((i + 1))
  done
}
# onlylocal <port> <what>: one listener on the port, bound to 127.0.0.1.
onlylocal() {
  netstat -an | grep "\.$1 .*LISTEN" > listen.txt || true
  cat listen.txt
  eq "$(wc -l < listen.txt | tr -d ' ')" "1" "listeners on port $1 ($2)"
  has listen.txt "127\.0\.0\.1\.$1 .*LISTEN" "the listener of $2 on 127.0.0.1"
}
nolisten() {
  netstat -an | grep "\.$1 .*LISTEN" > listen.txt || true
  if [ -s listen.txt ]; then
    cat listen.txt
    echo "FAIL: something still listens on port $1 after $2 ended"
    exit 1
  fi
}
# bits: BITS becomes what prngd counts. seedwait <what>: up to ten minutes
# for 8,192 bits, so that a login (2,048) still gets its seed after the
# starts of OpenSSL's generator that follow (about 350 each).
bits() {
  rc=0
  "$PERL" $R/nginx-run.pl 30 "$T" "$H" "$PERL" $TOOLS/egd-level.pl "$SEED" > egd.txt 2>&1 || rc=$?
  BITS=$(sed -n 's/^.*: \([0-9][0-9]*\) bits counted$/\1/p' egd.txt)
  case "$BITS" in
    ''|*[!0-9]*)
      cat egd.txt
      echo "FAIL: prngd on $SEED gave no count (exit $rc)"
      exit 1
      ;;
  esac
}
seedwait() {
  bits
  i=0
  while [ "$BITS" -lt 8192 ]; do
    i=$((i + 1))
    if [ $i -gt 20 ]; then
      echo "FAIL: prngd counts $BITS bits after ten minutes of waiting, before $1"
      exit 1
    fi
    echo "prngd counts $BITS bits; waiting for 8,192 before $1"
    sleep 30
    bits
  done
  echo "prngd counts $BITS bits before $1"
}

# ---------------------------------------------------------------------
echo "== unpack: $(date)"
# In two steps: a pipeline would hide a failure of gzip.
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure auto/feature auto/unix auto/options src/core/nginx.c \
    src/core/ngx_shmtx.c src/os/unix/ngx_posix_config.h \
    src/os/unix/ngx_process.c src/os/unix/ngx_errno.c man/nginx.8 conf/mime.types LICENSE CHANGES \
    README.md html/index.html html/50x.html; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC: no $f"
    exit 1
  fi
done
cd "$SRC"
/usr/bin/patch -p0 < $R/nginx-hpux.patch
find . -name '*.rej' -print > "$T/rejects.txt"
if [ -s "$T/rejects.txt" ]; then
  cat "$T/rejects.txt"
  echo "FAIL: hpux.patch does not fit"
  exit 1
fi
eq "$(grep -c 'recipes/nginx' auto/feature)" "1" "the mark of hpux.patch in auto/feature"
eq "$(grep -c 'recipes/nginx' auto/unix)" "1" "the mark of hpux.patch in auto/unix"
eq "$(grep -c 'recipes/nginx' src/os/unix/ngx_posix_config.h)" "1" "the mark of hpux.patch in ngx_posix_config.h"
eq "$(grep -c 'recipes/nginx' src/os/unix/ngx_process.c)" "1" "the mark of hpux.patch in ngx_process.c"
eq "$(grep -c 'recipes/nginx' src/core/ngx_shmtx.c)" "2" "the marks of hpux.patch in ngx_shmtx.c"
eq "$(grep -c 'recipes/nginx' src/os/unix/ngx_errno.c)" "1" "the mark of hpux.patch in ngx_errno.c"
# The names behind these are the files objs/autotest and objs/autotest.c.
"$PERL" -pi -e 's/rm -rf (\$NGX_AUTOTEST\*)/rm -f $1/' auto/include \
  auto/feature auto/endianness auto/types/sizeof auto/types/typedef \
  auto/types/uintptr_t
cat auto/include auto/feature auto/endianness auto/types/* > "$T/auto.txt"
eq "$(grep -c 'rm -rf' "$T/auto.txt" || true)" "0" "lines with rm -rf in the tests of configure"

# The four archives and their headers, and nothing else, by a relative path.
mkdir deps deps/include deps/lib
ln -s "$SSL/include/openssl" deps/include/openssl
ln -s "$PCRE/include/pcre2.h" deps/include/pcre2.h
ln -s "$ZLIB/include/zlib.h" deps/include/zlib.h
ln -s "$ZLIB/include/zconf.h" deps/include/zconf.h
ln -s "$SSL/lib/pa1.1/libssl.a" deps/lib/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" deps/lib/libcrypto.a
ln -s "$PCRE/lib/libpcre2-8.a" deps/lib/libpcre2-8.a
ln -s "$ZLIB/lib/libz.a" deps/lib/libz.a
ls -lL deps/lib
CCOPT="-O2 -g0 -Wno-error -Ideps/include -D_FILE_OFFSET_BITS=64 -D_LARGEFILE64_SOURCE -Dpread=pread64 -Dpwrite=pwrite64"
LDOPT="-Ldeps/lib -Wl,+b,/usr/lib"

# ---------------------------------------------------------------------
# Part 0 of the smoke test, before anything long: run.pl itself, the
# questions of probe.c, and the manual page.
echo "== run.pl and the probe: $(date)"
rc=0
"$PERL" $R/nginx-run.pl 30 "$T" "$H" NAME_OF_THE_TEST=value /usr/bin/env > "$T/env.txt" 2>&1 || rc=$?
cat "$T/env.txt"
eq "$rc" "0" "exit status of env through run.pl"
# HP's env or the C library may add nothing; a name like OPENSSL_CONF or
# http_proxy from the shell of the build must not be there.
eq "$(grep -v -c -E '^(PATH|HOME|TMPDIR|LC_ALL|NAME_OF_THE_TEST)=' "$T/env.txt" || true)" "0" "names in the environment that run.pl did not set"
hasf "$T/env.txt" "HOME=$H" "HOME of a program of the test"

"$GCC" $CCOPT $LDOPT -o "$T/probe" $R/nginx-probe.c > "$T/probe.err" 2>&1 || {
  cat "$T/probe.err"
  echo "FAIL: probe.c does not compile with the headers of this host. nginx's ngx_posix_config.h includes the same ones."
  exit 1
}
cat "$T/probe.err"
sh $TOOLS/make-implicit.sh "$T/probe.err" || {
  echo "FAIL: the probe calls a function with a 64-bit argument without a declaration (the lines above), and nginx would too"
  exit 1
}
rc=0
"$PERL" $R/nginx-run.pl 90 "$T" "$H" "$T/probe" "$T" bin > "$T/probe.out" 2>&1 || rc=$?
cat "$T/probe.out"
eq "$rc" "0" "exit status of the probe"
eq "$(grep -c '^probe: FAIL ' "$T/probe.out" || true)" "0" "questions of probe.c that this host answers in another way than nginx needs"
eq "$(tail -n 1 "$T/probe.out")" "probe: done" "the last line of the probe"
eq "$(grep -c ': ok$' "$T/probe.out" || true)" "9" "questions of probe.c answered with ok"
# The probe is linked like nginx, so a path of the build tree that comes from
# the compiler's start files shows here.
"$PERL" $TOOLS/depot-buildpaths.pl -v -a "$T/probe" "$T/probe" || {
  echo "FAIL: the probe names a directory of the build tree (the lines above)"
  exit 1
}

# The manual page is mdoc, which HP's nroff does not know. The four names are
# the ones auto/install puts in.
"$GSED" -e 's|%%PREFIX%%|/opt/nginx|' -e 's|%%PID_PATH%%|/var/opt/nginx/nginx.pid|' \
  -e 's|%%CONF_PATH%%|/opt/nginx/etc/nginx.conf|' \
  -e 's|%%ERROR_LOG_PATH%%|/var/opt/nginx/error.log|' man/nginx.8 > "$T/page.mdoc"
rc=0
"$MANDOC" -Tman "$T/page.mdoc" > "$T/page.man" || rc=$?
eq "$rc" "0" "exit status of mandoc -Tman for nginx.8"
"$PERL" $TOOLS/man-hpux.pl -s < "$T/page.man" > "$T/page.8" || {
  echo "FAIL: man-hpux.pl does not take the page mandoc wrote"
  exit 1
}
cp /dev/null "$T/man.err"
tbl -TX "$T/page.8" 2>> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
if [ -s "$T/man.err" ]; then
  head -n 20 "$T/man.err"
  echo "FAIL: tbl, neqn or nroff complained about nginx.8"
  exit 1
fi
has "$T/man.txt" '^ *AUTHORS *$' "the last heading of nginx.8"
"$PERL" $TOOLS/man-body.pl < "$T/man.txt" > "$T/man.body" || {
  echo "FAIL: man-body.pl did not find the sheets of HP's man macros in nginx.8"
  exit 1
}
"$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "FAIL: the formatted nginx.8 does not say [$w]\n" }' -- \
  'nginx -t -c ~/mynginx.conf \' '-g "pid /var/run/mynginx.pid; worker_processes 2;"' \
  '/opt/nginx/etc/nginx.conf' '/var/opt/nginx/nginx.pid' '/var/opt/nginx/error.log' < "$T/man.body"

# ---------------------------------------------------------------------
echo "== configure: $(date)"
rc=0
PATH="/opt/gsed/bin:/opt/ggrep/bin:$PATH" "$SHB" ./configure \
  --prefix=/opt/nginx \
  --sbin-path=/opt/nginx/sbin/nginx \
  --conf-path=/opt/nginx/etc/nginx.conf \
  --error-log-path=/var/opt/nginx/error.log \
  --http-log-path=/var/opt/nginx/access.log \
  --pid-path=/var/opt/nginx/nginx.pid \
  --lock-path=/var/opt/nginx/nginx.lock \
  --http-client-body-temp-path=/var/opt/nginx/client_body_temp \
  --http-proxy-temp-path=/var/opt/nginx/proxy_temp \
  --http-fastcgi-temp-path=/var/opt/nginx/fastcgi_temp \
  --http-uwsgi-temp-path=/var/opt/nginx/uwsgi_temp \
  --http-scgi-temp-path=/var/opt/nginx/scgi_temp \
  --user=nginx \
  --group=nginx \
  --with-select_module \
  --with-poll_module \
  --with-http_ssl_module \
  --with-http_v2_module \
  --with-http_realip_module \
  --with-http_addition_module \
  --with-http_sub_module \
  --with-http_gunzip_module \
  --with-http_gzip_static_module \
  --with-http_auth_request_module \
  --with-http_secure_link_module \
  --with-http_slice_module \
  --with-http_stub_status_module \
  --with-stream \
  --with-stream_ssl_module \
  --with-stream_ssl_preread_module \
  --without-http_upstream_zone_module \
  --without-stream_upstream_zone_module \
  --with-cc="$GCC" \
  --with-cc-opt="$CCOPT" \
  --with-ld-opt="$LDOPT" > configure.out 2>&1 || rc=$?
cat configure.out
if [ "$rc" != 0 ]; then
  tail -n 60 objs/autoconf.err || true
  echo "FAIL: configure (exit $rc)"
  exit 1
fi
AC=objs/ngx_auto_config.h
has objs/ngx_auto_headers.h '^#define NGX_HPUX +1' "NGX_HPUX in objs/ngx_auto_headers.h"
for n in NGX_HAVE_POLL NGX_HAVE_SELECT NGX_HAVE_MAP_ANON NGX_HAVE_PREAD \
    NGX_HAVE_PWRITE NGX_HAVE_MSGHDR_MSG_CONTROL NGX_HAVE_FIONBIO \
    NGX_HAVE_UNIX_DOMAIN NGX_HAVE_GETADDRINFO NGX_PCRE2 NGX_OPENSSL \
    NGX_ZLIB NGX_HTTP_V2 NGX_STAT_STUB; do
  has $AC "^#define $n +1" "what configure was expected to find"
done
# Decisions 2, 3 and 4 rest on these being absent. If the test of the atomic
# operations links and runs after all, the recipe, README.hpux and the two
# --without options have to be read again.
for n in NGX_HAVE_GCC_ATOMIC NGX_HAVE_DEVPOLL NGX_HAVE_KQUEUE NGX_HAVE_EPOLL \
    NGX_HAVE_EVENTPORT NGX_HAVE_INET6 NGX_HAVE_POSIX_SEM NGX_HAVE_DLOPEN \
    NGX_HAVE_SCHED_YIELD NGX_HAVE_REUSEPORT NGX_HAVE_LITTLE_ENDIAN \
    NGX_HAVE_PWRITEV NGX_HAVE_ACCEPT4 NGX_HAVE_OPENAT; do
  hasnot $AC "^#define $n +1" "$n, which configure was not expected to find"
done
has $AC '^#define NGX_MAX_OFF_T_VALUE +9223372036854775807LL' "an off_t of 8 bytes"
has $AC '^#define NGX_PTR_SIZE +4' "pointers of 4 bytes"
has configure.out '^checking for OpenSSL library \.\.\. found' "OpenSSL found in deps/lib and not elsewhere"
has configure.out '^checking for PCRE2 library \.\.\. found' "PCRE2 found in deps/lib and not elsewhere"
has configure.out '^checking for zlib library \.\.\. found' "zlib found in deps/lib and not elsewhere"
hasnot objs/Makefile '/usr/local|/opt/local|/opt/homebrew|/usr/pkg' "a directory in objs/Makefile that is not of this build"
hasf objs/Makefile '-Dpread=pread64 -Dpwrite=pwrite64' "the 64-bit names of pread and pwrite in objs/Makefile"

echo "== make: $(date)"
rc=0
"$MAKE" > make.out 2>&1 || rc=$?
tail -n 5 make.out
if [ "$rc" != 0 ]; then
  # Once more with -k, so that one run shows every file that stops.
  "$MAKE" -k > make-k.out 2>&1 || true
  grep -E 'error:|undefined|Unsatisfied|FATAL' make-k.out | head -n 60 || true
  echo "FAIL: make (exit $rc)"
  exit 1
fi
sh $TOOLS/make-implicit.sh make.out || {
  echo "FAIL: make-implicit.sh: a function that returns more than an int, or takes 64 bits, is called without a declaration (the lines above)"
  exit 1
}
grep 'warning:' make.out > "$T/warnings.txt" || true
head -n 40 "$T/warnings.txt"
echo "warnings of the compiler: $(wc -l < "$T/warnings.txt" | tr -d ' ')"
same objs/nginx.8 "$T/page.mdoc" "the manual page make fills in, and the one checked above"

# ---------------------------------------------------------------------
echo "== stage: $(date)"
# By hand: "make install" would also make directories under /var in the
# stage and write etc/nginx.conf.
mkdir -p "$P/sbin" "$P/etc" "$P/html" "$P/share/man/man8" "$P/share/doc/nginx"
cp objs/nginx "$X"
for f in mime.types fastcgi_params fastcgi.conf uwsgi_params scgi_params; do
  cp conf/$f "$P/etc/$f"
  cp conf/$f "$P/etc/$f.default"
done
cp $R/nginx-sample.conf "$P/etc/nginx.conf.default"
cp html/index.html html/50x.html "$P/html/"
cp "$T/page.8" "$P/share/man/man8/nginx.8"
cp LICENSE CHANGES README.md "$P/share/doc/nginx/"
cp $R/nginx-README.hpux "$P/share/doc/nginx/README.hpux"
find "$P" -type f -exec chmod 644 {} \;
chmod 755 "$X"
ls -l "$X"
cat > "$T/files.want" << 'EOF'
etc/fastcgi.conf
etc/fastcgi.conf.default
etc/fastcgi_params
etc/fastcgi_params.default
etc/mime.types
etc/mime.types.default
etc/nginx.conf.default
etc/scgi_params
etc/scgi_params.default
etc/uwsgi_params
etc/uwsgi_params.default
html/50x.html
html/index.html
sbin/nginx
share/doc/nginx/CHANGES
share/doc/nginx/LICENSE
share/doc/nginx/README.hpux
share/doc/nginx/README.md
share/man/man8/nginx.8
EOF
cd "$T"
find "$STAGE" -type f -print | sed "s|^$P/||" | sort > files.txt
if ! cmp files.txt files.want; then
  cat files.txt
  echo "FAIL: the files of the stage are not the ones the recipe names"
  exit 1
fi
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the stage"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "things in the stage that are neither a file nor a directory"
/usr/ccs/bin/odump -sllibloadlist "$X" > loadlist.txt
cat loadlist.txt
eq "$(grep -E '^ +[1-9][0-9]* ' loadlist.txt | grep -v -c -E '/usr/lib/(libc|libdld)\.2$' || true)" "0" "shared libraries of nginx other than libc and libdld"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P" || {
  echo "FAIL: the staged files above name a directory of the build tree"
  exit 1
}
rc=0
"$PERL" $TOOLS/man-scan.pl "$P" || rc=$?
eq "$rc" "0" "exit status of man-scan.pl (1: it lists a page above; 2: it read no page)"
rc=0
"$PERL" $TOOLS/man-check.pl "$P" || rc=$?
eq "$rc" "0" "exit status of man-check.pl (1: HP's man does not print a page above to its end; 2: it read no page)"
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "FAIL: depot-deps.sh: exit $rc"
  exit 1
fi
sh $TOOLS/depot-pread.sh "$P" || { echo "FAIL: depot-pread.sh: nginx calls the 32-bit pread or pwrite"; exit 1; }
# nginx has formats of its own (%z, %V) and prints with a function of its
# own. The question for its objects is whether one calls the libc printf
# family; the archives of OpenSSL, PCRE2 and zlib are not objects under $SRC.
rc=0
sh $TOOLS/depot-printf.sh -t "$SRC" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: depot-printf.sh -t: exit $rc (1: an object above calls the libc printf family or holds %lc; 2: it found no object)"
  exit 1
fi

# ---------------------------------------------------------------------
# The smoke test. Everything is on 127.0.0.1 and every address in a
# configuration is in digits. nginx is started by run.pl as root, from the
# scratch directory, with "daemon off", and its workers run as bin.
#   -e   the error log until the configuration names one: without it nginx
#        opens /var/opt/nginx/error.log first
#   OPENSSL_CONF   an empty file: the OpenSSL inside nginx reads
#        /opt/openssl/ssl/openssl.cnf otherwise
echo "== smoke test: $(date)"
echo "# The OpenSSL configuration of the smoke test of recipes/nginx. No setting." > openssl-of-the-test.cnf
NOCONF="OPENSSL_CONF=$T/openssl-of-the-test.cnf"
# ngx <seconds> <nginx argument>...: one nginx that ends by itself. Its
# output, all of it on standard error, goes to ngx.txt, its status to RC.
ngx() {
  secs=$1
  shift
  RC=0
  "$PERL" $R/nginx-run.pl "$secs" "$T" "$H" "$NOCONF" "$X" "$@" > ngx.txt 2>&1 || RC=$?
}

# 1. What the program says about itself.
ngx 60 -v
cat ngx.txt
eq "$RC" "0" "exit status of nginx -v"
eq "$(cat ngx.txt)" "nginx version: nginx/$VER" "nginx -v"
ngx 60 -V
cat ngx.txt
eq "$RC" "0" "exit status of nginx -V"
has ngx.txt '^built by gcc 9\.5\.0' "the compiler in nginx -V"
hasf ngx.txt "built with $OV" "the OpenSSL in nginx -V"
hasnot ngx.txt 'running with' "another OpenSSL at run time than the one of the headers"
hasf ngx.txt "TLS SNI support enabled" "SNI in nginx -V"
has ngx.txt '^configure arguments: .*--with-ld-opt=' "the options in nginx -V"
hasnot ngx.txt '/build' "a path of the build tree in nginx -V"
ngx 60 -h
eq "$RC" "0" "exit status of nginx -h"
hasf ngx.txt "(default: /opt/nginx/)" "the prefix in nginx -h"
hasf ngx.txt "(default: /var/opt/nginx/error.log)" "the error log in nginx -h"
hasf ngx.txt "(default: /opt/nginx/etc/nginx.conf)" "the configuration file in nginx -h"

# 2. The files the servers of the test hand out.
"$PERL" -e '
  my $w = shift @ARGV;
  sub out { my ($n, $d) = @_; open my $h, ">", $n or die "$n: $!\n"; binmode $h; print $h $d; close $h or die "$n: $!\n" }
  my $bin = "";
  for my $i (0 .. 374999) { $bin .= pack "NN", $i, (($i % 65521) * 40503) % 65521 }
  out("$w/file-of-three-megabytes.bin", $bin);
  out("$w/file-of-forty-thousand.bin", substr $bin, 0, 40000);
  out("body-of-the-post-request.bin", substr $bin, 1000000, 300000);
  out("range.want", substr $bin, 1000000, 5000);
  my $text = "";
  for my $i (1 .. 2000) { $text .= "line $i of the text file, from 192.0.2.1\n" }
  out("$w/plain-text-file.txt", $text);
  $text =~ s/192\.0\.2\.1/198.51.100.7/g;
  out("substituted.want", $text);
  out("$w/first-release-of-the-page.txt", "one\n");
  out("$w/second-release-of-the-page.txt", "two\n");
' "$W"
/usr/contrib/bin/gzip -c "$W/plain-text-file.txt" > "$W/only-packed-file.txt.gz"
cksum "$W/file-of-three-megabytes.bin" "$W/plain-text-file.txt"
# The password is documentation-only, and probe.c has shown that crypt()
# of this host gives this for it.
echo 'reader:exa7FMPCL1nxA' > passwords-of-the-test.txt
cp "$P/etc/mime.types" include-for-the-test-types.conf
cp "$P/etc/mime.types" mime.types

"$PERL" $R/nginx-backend.pl "$T/backend.port" "$T/backend.log" "$W/file-of-three-megabytes.bin" > backend.out 2>&1 < /dev/null &
BGBACK=$!
n=0
while [ ! -f backend.port ]; do
  if [ $n -ge 30 ] || ! kill -0 $BGBACK 2> /dev/null; then
    cat backend.out
    echo "FAIL: the server behind the proxy did not start"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
PB=$(cat backend.port)
pickport 18080
P1=$PORT
pickport $((P1 + 1))
P2=$PORT
pickport $((P2 + 1))
P3=$PORT
echo "ports: $P1 HTTP, $P2 TLS, $P3 stream, $PB behind the proxy"

# 3. nginx -t with the sample of the depot, with other paths, another
# account and another port. The commented lines stay comments.
mkdir sample-var
sed -e "s|/var/opt/nginx|$T/sample-var|" -e "s|/opt/nginx/html|$P/html|" \
  -e 's|^user  nginx nginx;|user  bin bin;|' \
  -e "s|listen       127.0.0.1:80;|listen       127.0.0.1:$P1;|" \
  "$P/etc/nginx.conf.default" > sample-with-other-paths.conf
hasnot sample-with-other-paths.conf '^[^#]*/var/opt/nginx' "a path the test did not replace in the sample"
hasf sample-with-other-paths.conf "listen       127.0.0.1:$P1;" "the port of the test in the sample"
hasf sample-with-other-paths.conf "user  bin bin;" "the account of the test in the sample"
ngx 60 -t -e "$L/start-of-nginx.log" -p "$T/" -c "$T/sample-with-other-paths.conf"
cat ngx.txt
eq "$RC" "0" "exit status of nginx -t for the sample"
hasf ngx.txt "the configuration file $T/sample-with-other-paths.conf syntax is ok" "nginx -t for the sample"
hasf ngx.txt "configuration file $T/sample-with-other-paths.conf test is successful" "nginx -t for the sample"
hasnot ngx.txt '\[(warn|alert|crit|emerg)\]' "a complaint about the sample"
# As it is, the sample asks for an account the depot does not make.
sed -e "s|/var/opt/nginx|$T/sample-var|" "$P/etc/nginx.conf.default" > sample-with-its-own-account.conf
if "$PERL" -e 'exit(defined(getpwnam("nginx")) ? 0 : 1)'; then
  echo "this host has an account nginx; the message about a missing one is not tried"
else
  ngx 60 -t -e "$L/start-of-nginx.log" -p "$T/" -c "$T/sample-with-its-own-account.conf"
  cat ngx.txt
  eq "$RC" "1" "exit status of nginx -t without the account nginx"
  hasf ngx.txt 'getpwnam("nginx") failed' "nginx -t without the account nginx"
fi

# 4. A wrong configuration, with the number of its line.
cat > wrong-configuration-of-the-test.conf << EOF
daemon off;
pid $L/instance-one.pid;
no_such_directive on;
events { }
EOF
ngx 60 -t -e "$L/start-of-nginx.log" -p "$T/" -c "$T/wrong-configuration-of-the-test.conf"
cat ngx.txt
eq "$RC" "1" "exit status of nginx -t for a wrong configuration"
hasf ngx.txt "unknown directive \"no_such_directive\" in $T/wrong-configuration-of-the-test.conf:3" "the line of the mistake"
hasf ngx.txt "configuration file $T/wrong-configuration-of-the-test.conf test failed" "the verdict on a wrong configuration"

# 5. The first instance: no TLS, two workers.
# mkone <file of /release> <accept_mutex>. "accept_mutex on" makes the
# workers ask for a lock the other one holds, the case hpux.patch mends in
# ngx_shmtx_trylock(). The log level info shows what a worker complains of.
CONF1="$T/configuration-of-instance-one.conf"
E1="$L/error-of-instance-one.log"
A1="$L/access-of-instance-one.log"
mkone() {
  cat > "$CONF1" << EOF
daemon off;
master_process on;
user bin bin;
worker_processes 2;
worker_rlimit_nofile 128;
error_log $E1 info;
pid $L/instance-one.pid;
lock_file $L/instance-one.lock;
events {
    worker_connections 100;
    use poll;
    accept_mutex $2;
}
http {
    include $T/include-for-the-test-*.conf;
    default_type application/octet-stream;
    client_body_temp_path $T/temp-client-body;
    proxy_temp_path $T/temp-proxy;
    fastcgi_temp_path $T/temp-fastcgi;
    uwsgi_temp_path $T/temp-uwsgi;
    scgi_temp_path $T/temp-scgi;
    log_format test '\$remote_addr "\$request" \$status \$body_bytes_sent worker=\$pid';
    access_log $A1 test;
    limit_req_zone \$server_name zone=onelimit:64k rate=1r/m;
    server {
        listen 127.0.0.1:$P1;
        server_name example.com;
        root $W;
        set_real_ip_from 127.0.0.1;
        real_ip_header X-Real-IP;
        rewrite ^/old/([a-z]+)-([0-9]+)\$ /new?name=\$1&id=\$2 last;
        location = /new { return 200 "name=\$arg_name id=\$arg_id\n"; }
        location = /who { return 200 "\$remote_addr\n"; }
        location = /release { alias $W/$1; }
        location = /status { stub_status; }
        location /zip/ {
            alias $W/;
            gzip on;
            gzip_types text/plain;
            gzip_min_length 100;
        }
        location /packed/ {
            alias $W/;
            gzip_static always;
            gunzip on;
        }
        location /substituted/ {
            alias $W/;
            sub_filter '192.0.2.1' '198.51.100.7';
            sub_filter_types text/plain;
            sub_filter_once off;
        }
        location /closed/ {
            alias $W/;
            auth_basic "closed";
            auth_basic_user_file $T/passwords-of-the-test.txt;
        }
        location /limited/ {
            alias $W/;
            limit_req zone=onelimit;
            limit_req_status 429;
        }
        location /behind/ {
            proxy_pass http://127.0.0.1:$PB/;
            proxy_set_header Host \$host;
            proxy_set_header X-Real-IP \$remote_addr;
            client_body_buffer_size 8k;
            proxy_buffer_size 4k;
            proxy_buffers 4 4k;
        }
    }
}
EOF
}
# show <error log>: what to print when a check of a running nginx fails.
show() {
  tail -n 40 "$1" 2> /dev/null || true
}
# waitstart <pid of run.pl> <pid file> <error log> <what> <port>...: the pid
# file names a process whose parent is run.pl, and every port listens. M
# becomes the id of the master process.
waitstart() {
  up=$1
  pidf=$2
  elog=$3
  what=$4
  shift 4
  n=0
  while [ ! -s "$pidf" ]; do
    if [ $n -ge 60 ] || ! kill -0 "$up" 2> /dev/null; then
      cat instance.out
      show "$elog"
      echo "FAIL: $what did not start"
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
  M=$(cat "$pidf")
  case "$M" in
    ''|*[!0-9]*) echo "FAIL: the pid file of $what holds [$M]"; exit 1 ;;
  esac
  eq "$(UNIX95=1 ps -p "$M" -o ppid= | tr -d ' ')" "$up" "the parent of the process in the pid file of $what"
  for p in "$@"; do
    onlylocal "$p" "$what"
  done
}
# kids <file>: the process ids of the children of the master, sorted.
kids() {
  UNIX95=1 ps -e -o ppid= -o pid= > ps.txt
  awk -v m="$M" '$1 == m { print $2 }' ps.txt | sort > "$1"
}
# req <status> <what> <client.pl argument>...: one request. N counts them.
N=0
req() {
  want=$1
  what=$2
  shift 2
  N=$((N + 1))
  rc=0
  "$PERL" $R/nginx-run.pl 180 "$T" "$H" "$PERL" $R/nginx-client.pl "$@" "$T/out.head" "$T/out.body" > req.txt 2>&1 || rc=$?
  line=$(cat req.txt)
  echo "$what: $line"
  case "$rc $line" in
    "0 status=$want "*) ;;
    *)
      show "$E1"
      echo "FAIL: $what: exit $rc, [$line], want status $want"
      exit 1
      ;;
  esac
}

mkone first-release-of-the-page.txt on
"$PERL" $R/nginx-run.pl 1500 "$T" "$H" "$NOCONF" "$X" -e "$L/start-of-nginx.log" -p "$T/" -c "$CONF1" > instance.out 2>&1 &
BGNGX=$!
waitstart $BGNGX "$L/instance-one.pid" "$E1" "the first instance" "$P1"
sleep 2
kids workers.before
cat workers.before
eq "$(wc -l < workers.before | tr -d ' ')" "2" "worker processes"
for w in $(cat workers.before); do
  eq "$(UNIX95=1 ps -p "$w" -o user= | tr -d ' ')" "bin" "the account of the worker $w"
done

# 5a. Files.
req 200 "a file of 3,000,000 bytes" "$P1" GET /file-of-three-megabytes.bin
same out.body "$W/file-of-three-megabytes.bin" "the file of 3,000,000 bytes"
has out.head '^Content-Length: 3000000$' "the length of the large file"
req 200 "a text file" "$P1" GET /plain-text-file.txt
same out.body "$W/plain-text-file.txt" "the text file"
has out.head '^Content-Type: text/plain$' "the type from mime.types, through include with a pattern"
has out.head "^Server: nginx/$VER\$" "the Server line"
LM=$(sed -n 's/^Last-Modified: //p' out.head)
req 304 "If-Modified-Since" -H "If-Modified-Since: $LM" "$P1" GET /plain-text-file.txt
eq "$(wc -c < out.body | tr -d ' ')" "0" "bytes behind a 304"
req 206 "a range" -H "Range: bytes=1000000-1004999" "$P1" GET /file-of-three-megabytes.bin
same out.body range.want "bytes 1000000 to 1004999"
has out.head '^Content-Range: bytes 1000000-1004999/3000000$' "the Content-Range line"
req 404 "a file that is not there" "$P1" GET /no-such-file-in-this-tree.txt
req 200 "HEAD" "$P1" HEAD /plain-text-file.txt
eq "$(wc -c < out.body | tr -d ' ')" "0" "bytes behind the answer to HEAD"

# 5b. gzip, gzip_static with gunzip, sub_filter.
req 200 "gzip" -H "Accept-Encoding: gzip" "$P1" GET /zip/plain-text-file.txt
has out.head '^Content-Encoding: gzip$' "the encoding of a compressed answer"
/usr/contrib/bin/gzip -dc < out.body > unpacked.txt
same unpacked.txt "$W/plain-text-file.txt" "the text behind gzip"
req 200 "a file that is there as .gz only, for a client without gzip" "$P1" GET /packed/only-packed-file.txt
hasnot out.head '^Content-Encoding:' "an encoding the client did not ask for"
same out.body "$W/plain-text-file.txt" "the text behind gunzip"
req 200 "sub_filter" "$P1" GET /substituted/plain-text-file.txt
same out.body substituted.want "the text with another address in it"

# 5c. rewrite with groups, realip, auth_basic, limit_req.
req 200 "rewrite" "$P1" GET /old/widget-42
eq "$(cat out.body)" "name=widget id=42" "the groups of the rewrite pattern"
req 200 "realip" -H "X-Real-IP: 203.0.113.9" "$P1" GET /who
eq "$(cat out.body)" "203.0.113.9" "the address from X-Real-IP"
req 401 "no password" "$P1" GET /closed/plain-text-file.txt
has out.head '^WWW-Authenticate: Basic realm="closed"' "the question for a password"
req 401 "a wrong password" -H "Authorization: Basic cmVhZGVyOnNvbWV0aGluZy1lbHNl" "$P1" GET /closed/plain-text-file.txt
hasf "$E1" 'user "reader": password mismatch' "the wrong password in the error log"
req 200 "the password" -H "Authorization: Basic cmVhZGVyOmRvY3VtZW50YXRpb24tb25seQ==" "$P1" GET /closed/plain-text-file.txt
same out.body "$W/plain-text-file.txt" "the text behind the password"
# One request a minute and no burst: the first passes, the next two within
# the same minute do not, whichever worker takes them.
req 200 "limit_req, first" "$P1" GET /limited/first-release-of-the-page.txt
req 429 "limit_req, second" "$P1" GET /limited/first-release-of-the-page.txt
req 429 "limit_req, third" "$P1" GET /limited/first-release-of-the-page.txt
hasf "$E1" 'by zone "onelimit"' "the limit in the error log"

# 5d. The proxy. The body of the request is larger than
# client_body_buffer_size, and the client takes nothing of the answer for
# three seconds: both go through a temporary file (pread, lseek, writev).
req 200 "a POST of 300,000 bytes through the proxy" -d "$T/body-of-the-post-request.bin" -w 3 "$P1" POST /behind/echo
same out.body body-of-the-post-request.bin "the body that came back through the proxy"
has out.head '^X-Body-Bytes: 300000$' "what the server behind the proxy counted"
hasf backend.log "POST /echo proto=HTTP/1.1 bytes=300000 host=example.com real=127.0.0.1" "the request behind the proxy"
hasf "$E1" "a client request body is buffered to a temporary file $T/temp-client-body/" "the temporary file of the request"
req 200 "3,000,000 bytes from behind the proxy" -w 3 "$P1" GET /behind/big
same out.body "$W/file-of-three-megabytes.bin" "the file from behind the proxy"
hasf "$E1" "an upstream response is buffered to a temporary file $T/temp-proxy/" "the temporary file of the answer"
for d in temp-client-body temp-proxy; do
  eq "$(ls "$d" | wc -l | tr -d ' ')" "0" "files left in $d"
done

# 5e. stub_status. Every request above was one connection and ended before
# the next began, so the counters are exact here, this request included.
req 200 "/release" "$P1" GET /release
eq "$(cat out.body)" "one" "the page of the first configuration"
req 200 "stub_status" "$P1" GET /status
cat out.body
hasf out.body "server accepts handled requests" "the second line of stub_status"
eq "$(sed -n 3p out.body | awk '{ print $1, $2, $3 }')" "$N $N $N" "accepted, handled and requested so far"
# The line of a request is written when the server closes its side, which
# may be a moment after the client saw the end.
n=0
while [ "$(wc -l < "$A1" | tr -d ' ')" != "$N" ] && [ $n -lt 10 ]; do
  sleep 1
  n=$((n + 1))
done
eq "$(wc -l < "$A1" | tr -d ' ')" "$N" "lines of the access log"
has "$A1" '^127\.0\.0\.1 "GET /file-of-three-megabytes\.bin HTTP/1\.1" 200 3000000 worker=[0-9]+$' "the first request in the access log"
echo "requests by worker:"
sed 's/^.*worker=//' "$A1" | sort | uniq -c

# 6. SIGHUP with another configuration: new workers, and the old ones end.
mkone second-release-of-the-page.txt off
kill -HUP "$M"
n=0
BODY=
while [ "$BODY" != two ]; do
  if [ $n -ge 60 ]; then
    show "$E1"
    echo "FAIL: /release still says [$BODY] 60 seconds after SIGHUP"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
  req 200 "/release after SIGHUP" "$P1" GET /release
  BODY=$(cat out.body)
done
for w in $(cat workers.before); do
  ended "$w" 60 "a worker of the first configuration"
done
kids workers.after
cat workers.after
eq "$(wc -l < workers.after | tr -d ' ')" "2" "worker processes after SIGHUP"
hasf "$E1" "reconfiguring" "SIGHUP in the error log"
req 200 "a file from a new worker" "$P1" GET /file-of-three-megabytes.bin
same out.body "$W/file-of-three-megabytes.bin" "the large file after SIGHUP"

# 7. "nginx -s reopen" sends SIGUSR1 to the process of the pid file, after
# the log was renamed. A worker may write one more line into the old file.
mv "$A1" "$L/access-before-the-reopen.log"
ngx 60 -s reopen -e "$L/start-of-nginx.log" -p "$T/" -c "$CONF1"
cat ngx.txt
eq "$RC" "0" "exit status of nginx -s reopen"
n=0
while [ ! -s "$A1" ]; do
  if [ $n -ge 60 ]; then
    show "$E1"
    ls -l "$L"
    echo "FAIL: no line in the new access log 60 seconds after nginx -s reopen"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
  req 200 "/release after the reopen" "$P1" GET /release
done
cat "$A1"
has "$A1" '^127\.0\.0\.1 "GET /release HTTP/1\.1" 200 4 worker=[0-9]+$' "a request in the new access log"
hasf "$E1" "reopening logs" "SIGUSR1 in the error log"

# 8. SIGQUIT ends the master and the workers, and nothing listens.
# The master is waited for by its own id. The shell's child is run.pl, which
# ends right after it, and kill -0 also finds a child that has ended and was
# not waited for.
kill -QUIT "$M"
ended "$M" 60 "the master process after SIGQUIT"
rc=0
wait $BGNGX || rc=$?
BGNGX=
cat instance.out
eq "$rc" "0" "exit status of the first instance (125: a worker outlived the master)"
for w in $(cat workers.after); do
  ended "$w" 5 "a worker after SIGQUIT"
done
nolisten "$P1" "the first instance"
if [ -f "$L/instance-one.pid" ]; then
  echo "FAIL: the first instance left its pid file"
  exit 1
fi
grep -v -E '\[info\]' "$E1" | tail -n 60 || true
hasf "$E1" "gracefully shutting down" "SIGQUIT in the error log"
hasnot "$E1" '\[(alert|crit|emerg)\]' "a complaint in the error log of the first instance"
hasnot "$E1" 'exited on signal' "a worker that a signal ended"
kill $BGBACK 2> /dev/null || true
wait $BGBACK 2> /dev/null || true
BGBACK=
nolisten "$PB" "the server behind the proxy"
cat backend.out backend.log

# ---------------------------------------------------------------------
# 9. The second instance: TLS and a stream proxy in front of it, one worker.
# Starts of OpenSSL's generator: G1 openssl req, G2 the master, G3 the
# worker, G4 openssl s_client, G5 curl. No reload here, and no "nginx -t"
# or "nginx -s": each reads the configuration and would be one more.
echo "== TLS: $(date)"
seedwait "G1, the certificate"
rc=0
"$PERL" $R/nginx-run.pl 120 "$T" "$H" "$NOCONF" "SHLIB_PATH=$SSL/lib/pa1.1" "$OSSL" \
  req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes \
  -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 -days 2 \
  -keyout "$T/tls-private-part.txt" -out "$T/tls-certificate.txt" > ossl-req.txt 2>&1 || rc=$?
cat ossl-req.txt
eq "$rc" "0" "exit status of openssl req"
# Only root can read it: the master reads it before the worker is bin.
chmod 600 tls-private-part.txt
CONF2="$T/configuration-of-instance-two.conf"
E2="$L/error-of-instance-two.log"
cat > "$CONF2" << EOF
daemon off;
master_process on;
user bin bin;
worker_processes 1;
worker_rlimit_nofile 128;
error_log $E2 info;
pid $L/instance-two.pid;
lock_file $L/instance-two.lock;
events {
    worker_connections 100;
    use poll;
}
stream {
    log_format preread '\$ssl_preread_protocol \$status';
    access_log $L/stream-of-instance-two.log preread;
    server {
        listen 127.0.0.1:$P3;
        ssl_preread on;
        proxy_pass 127.0.0.1:$P2;
    }
}
http {
    default_type application/octet-stream;
    client_body_temp_path $T/temp-client-body;
    proxy_temp_path $T/temp-proxy;
    fastcgi_temp_path $T/temp-fastcgi;
    uwsgi_temp_path $T/temp-uwsgi;
    scgi_temp_path $T/temp-scgi;
    log_format tls '"\$request" \$status \$ssl_protocol alpn=\$ssl_alpn_protocol sni=\$ssl_server_name';
    access_log $L/access-of-instance-two.log tls;
    server {
        listen 127.0.0.1:$P2 ssl;
        http2 on;
        server_name example.com;
        root $W;
        keepalive_timeout 5s;
        ssl_certificate $T/tls-certificate.txt;
        ssl_certificate_key $T/tls-private-part.txt;
        ssl_session_cache shared:tlssessions:1m;
    }
}
EOF
seedwait "G2 and G3, nginx with TLS"
"$PERL" $R/nginx-run.pl 1800 "$T" "$H" "$NOCONF" "$X" -e "$L/start-of-nginx.log" -p "$T/" -c "$CONF2" > instance.out 2>&1 &
BGNGX=$!
waitstart $BGNGX "$L/instance-two.pid" "$E2" "the second instance" "$P2" "$P3"

# 9a. HTTP/2. The curl of this host has none, so h2.pl writes the frames of
# one request and reads the frames of the answer, and s_client carries
# them. That ALPN chose h2 is shown twice: the answer is HTTP/2 frames, and
# nginx logs $ssl_alpn_protocol. nginx closes the idle connection after
# keepalive_timeout, which ends s_client (-quiet does not end with its
# input, and prints nothing but the data on standard output).
"$PERL" $R/nginx-h2.pl request example.com /file-of-forty-thousand.bin > h2-request.bin
seedwait "G4, openssl s_client"
rc=0
"$PERL" $R/nginx-run.pl 120 "$T" "$H" "$NOCONF" "SHLIB_PATH=$SSL/lib/pa1.1" \
  "RUN_STDIN=$T/h2-request.bin" "$OSSL" s_client -connect "127.0.0.1:$P2" \
  -servername example.com -alpn h2 -tls1_3 -quiet -nocommands \
  -CAfile "$T/tls-certificate.txt" -verify_return_error > h2-answer.bin 2> h2-client.txt || rc=$?
cat h2-client.txt
if [ "$rc" != 0 ]; then
  show "$E2"
  echo "FAIL: openssl s_client: exit $rc"
  exit 1
fi
rc=0
"$PERL" $R/nginx-h2.pl answer h2-answer.bin h2-body.bin > h2.txt 2> h2-frames.txt || rc=$?
cat h2-frames.txt h2.txt
eq "$rc" "0" "exit status of h2.pl for the answer"
eq "$(cat h2.txt)" "settings=1 status=200 bytes=40000 end=yes" "the HTTP/2 answer"
same h2-body.bin "$W/file-of-forty-thousand.bin" "the file over HTTP/2"

# 9b. HTTP/1.1 over TLS, checked against the certificate and its address,
# once directly and once through the stream proxy, by one curl.
seedwait "G5, curl"
rc=0
"$PERL" $R/nginx-run.pl 180 "$T" "$H" "$NOCONF" "$CURL" -q -sS --noproxy '*' \
  --http1.1 --max-time 150 --cacert "$T/tls-certificate.txt" \
  -w '%{http_code} %{size_download}\n' \
  -o "$T/tls-direct.bin" "https://127.0.0.1:$P2/file-of-three-megabytes.bin" \
  -o "$T/tls-stream.bin" "https://127.0.0.1:$P3/file-of-three-megabytes.bin" > curl.txt 2>&1 || rc=$?
cat curl.txt
if [ "$rc" != 0 ]; then
  show "$E2"
  echo "FAIL: curl over TLS: exit $rc"
  exit 1
fi
eq "$(grep -c '^200 3000000$' curl.txt || true)" "2" "complete answers over TLS"
same tls-direct.bin "$W/file-of-three-megabytes.bin" "the file over TLS"
same tls-stream.bin "$W/file-of-three-megabytes.bin" "the file over TLS through the stream proxy"
bits
echo "prngd counts $BITS bits after the five starts of OpenSSL's generator"

kill -QUIT "$M"
ended "$M" 90 "the master process of the second instance after SIGQUIT"
rc=0
wait $BGNGX || rc=$?
BGNGX=
cat instance.out
eq "$rc" "0" "exit status of the second instance"
nolisten "$P2" "the second instance"
nolisten "$P3" "the second instance"
cat "$L/access-of-instance-two.log" "$L/stream-of-instance-two.log"
has "$L/access-of-instance-two.log" '^"GET /file-of-forty-thousand\.bin HTTP/2\.0" 200 TLSv1\.3 alpn=h2 sni=example\.com$' "the HTTP/2 request in the log"
eq "$(grep -c -E '^"GET /file-of-three-megabytes\.bin HTTP/1\.1" 200 TLSv1\.3 alpn=http/1\.1 ' "$L/access-of-instance-two.log" || true)" "2" "HTTP/1.1 requests over TLS 1.3 in the log"
eq "$(cat "$L/stream-of-instance-two.log")" "TLSv1.3 200" "what ssl_preread saw in the stream proxy"
hasnot "$E2" '\[(alert|crit|emerg)\]' "a complaint in the error log of the second instance"
hasnot "$E2" 'exited on signal' "a worker that a signal ended"

# ---------------------------------------------------------------------
# The scratch files go one by one, and rmdir fails on anything unexpected.
echo "== smoke test done: $(date)"
ls -la "$H" "$L"
for f in rejects.txt auto.txt env.txt probe probe.err probe.out page.mdoc \
    page.man page.8 man.err man.txt man.body warnings.txt files.want files.txt \
    loadlist.txt openssl-of-the-test.cnf ngx.txt \
    body-of-the-post-request.bin range.want substituted.want \
    passwords-of-the-test.txt include-for-the-test-types.conf mime.types \
    backend.port backend.log backend.out listen.txt egd.txt \
    sample-with-other-paths.conf sample-with-its-own-account.conf \
    wrong-configuration-of-the-test.conf configuration-of-instance-one.conf \
    configuration-of-instance-two.conf instance.out ps.txt workers.before \
    workers.after req.txt out.head out.body unpacked.txt ossl-req.txt \
    tls-private-part.txt tls-certificate.txt h2-request.bin h2-answer.bin \
    h2-client.txt h2-body.bin h2.txt h2-frames.txt curl.txt tls-direct.bin \
    tls-stream.bin; do
  rm -f "${T:?}/$f"
done
for f in file-of-three-megabytes.bin file-of-forty-thousand.bin \
    plain-text-file.txt first-release-of-the-page.txt \
    second-release-of-the-page.txt only-packed-file.txt.gz; do
  rm -f "${T:?}/html/$f"
done
for f in start-of-nginx.log error-of-instance-one.log \
    access-of-instance-one.log access-before-the-reopen.log \
    error-of-instance-two.log access-of-instance-two.log \
    stream-of-instance-two.log instance-one.pid; do
  rm -f "${T:?}/logs/$f"
done
for f in error.log access.log nginx.pid; do
  rm -f "${T:?}/sample-var/$f"
done
rm -f "${T:?}/home-of-the-nginx-test/.rnd"
cd /build/tmp
for d in client_body_temp proxy_temp fastcgi_temp uwsgi_temp scgi_temp; do
  emptydir "$T/sample-var/$d"
done
for d in sample-var temp-client-body temp-proxy temp-fastcgi temp-uwsgi \
    temp-scgi html logs home-of-the-nginx-test; do
  emptydir "$T/$d"
done
emptydir "$T"

# ---------------------------------------------------------------------
echo "== swpackage: $(date)"
# swpackage and swlist get the TMPDIR the recipe was started with.
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
cp $R/nginx.psf "$PSF"
for cs in nginx.configure nginx.unconfigure; do
  cp $R/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/nginx-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$SRC/swlist-files.out" 2>&1 || {
  tail -n 20 "$SRC/swlist-files.out"
  echo "FAIL: swlist -d -l file -s $DEPOT"
  exit 1
}
for f in sbin/nginx etc/nginx.conf.default etc/mime.types html/index.html \
    share/man/man8/nginx.8 share/doc/nginx/README.hpux \
    share/doc/nginx/LICENSE; do
  # The first field of a line is the name; swlist puts a tab behind it.
  if ! awk -v n="/opt/nginx/$f" '$1 == n { found = 1 } END { exit found ? 0 : 1 }' "$SRC/swlist-files.out"; then
    grep '/opt/nginx/' "$SRC/swlist-files.out" || true
    echo "FAIL: the depot does not list /opt/nginx/$f"
    exit 1
  fi
done
if [ -d "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
echo "== copy to /sd/out: $(date)"
cp /build/depots/nginx-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/nginx-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/nginx-build.status
trap - EXIT
echo "== done: $(date)"

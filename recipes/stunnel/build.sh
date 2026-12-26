#!/bin/sh
# Build stunnel 5.83, the TLS proxy, into one depot: a program that puts TLS
# in front of a plain TCP service, or takes TLS off for a client that has
# none. HP-UX 11.11 ships nothing of the kind.
#
# Written from the source of stunnel 5.83 and from the traps in README. Not
# yet run on the host: every expectation below that was read and not seen
# says where it was read.
#
# Source: https://www.stunnel.org/downloads/stunnel-5.83.tar.gz
#   sha256 986a39247ba6531a2c5c460cd2f74beb15160e8f3ce452c37ba3622444701ff2
#   equal to stunnel-5.83.tar.gz.sha256 of the same site, and checked on the
#   workstation with gpg against stunnel-5.83.tar.gz.asc: a good signature
#   of the key AC915EA30645D9D3D4DAE4FEB1048932DD3AAAA3 (subkey
#   2BC7E4E67E3CC0C1BEA72F8C2EFC7FF0D416E014), taken from
#   https://www.stunnel.org/pgp.asc. Key and archive come from one site.
#
# What is in the depot: bin/stunnel, the manual page, and under
# share/doc/stunnel the sample configuration, COPYING.md, COPYRIGHT.md,
# README.md, NEWS.md and a README.hpux. No configuration file (stunnel
# without an argument looks for /opt/stunnel/etc/stunnel/stunnel.conf, and
# the depot does not make that directory), no certificate ("make cert" and
# "make install" are not run; the program is staged by hand), no directory
# for a pid file, no setuid bit. A check below compares the list of staged
# files with the eight that are meant.
#
# Decisions, each from configure.ac and src/:
# - Threads: --with-threads=pthread. One process, a thread for each
#   connection. The fork model starts a process for each connection, and
#   every one of them would ask the entropy daemon for a seed (README,
#   Entropy). The ucontext model is the one configure never picks by itself
#   ("do not attempt to autodetect UCONTEXT threading"). configure gets
#   PTHREAD_CFLAGS and PTHREAD_LIBS, as recipes/iperf3 does: left to itself
#   AX_PTHREAD tries -mt and -pthread first on HP-UX, and -pthread also
#   defines _POSIX_C_SOURCE.
# - The thread stack. src/common.h gives a thread 65536 bytes where
#   __ILP32__ is defined and 131072 elsewhere, sizes chosen on other
#   machines. What a handshake of OpenSSL 3.5 takes on PA-RISC was not
#   measured, and a thread that runs out of stack ends the process.
#   hpux.patch makes the default 262144; "stack = bytes" in a service
#   section still changes it.
# - Atomics. src/sthreads.c counts with __atomic_add_fetch() where the
#   compiler defines __ATOMIC_ACQ_REL. GCC 9.5 defines it, and on PA-RISC,
#   which has no such instruction, the call goes to libatomic (README,
#   Atomics). -U__ATOMIC_ACQ_REL in CPPFLAGS takes the macro away and
#   stunnel uses CRYPTO_atomic_add() of OpenSSL, as the source says it does
#   "as a fallback". The probe refuses to compile if the macro is still
#   there, and after the link nm must show no __atomic symbol.
# - Random numbers. 11.11 has no /dev/urandom. src/ssl.c (prng_init) asks
#   RAND_status() first and does nothing more when OpenSSL is seeded; the
#   OpenSSL of this repository seeds itself from prngd on /var/run/egd-pool
#   (and /dev/egd-pool, /etc/egd-pool, /etc/entropy). So nothing is
#   compiled in: no --with-egd-socket and no --with-random. With
#   --with-egd-socket the source would also stop a start: options.c sets
#   "options->egd_sock=EGD_SOCKET", a string constant, and frees it with
#   str_free() when the options are released. README.hpux says what has to
#   run, and that the options "EGD" and "RNDfile" do not replace it.
# - Names and addresses. The libc getaddrinfo() and getnameinfo() are used
#   (stunnel has copies of its own for a system without them; a check below
#   wants HAVE_GETADDRINFO and HAVE_GETNAMEINFO in config.h). stunnel prints
#   addresses with NI_NUMERICHOST and never looks a peer up by address. For
#   "accept" and "connect" it calls getaddrinfo() without AI_NUMERICHOST,
#   and whether the libc then asks "hosts: files dns" about "127.0.0.1" was
#   not seen. hpux.patch tries every address as a number first, with
#   AI_NUMERICHOST, and logs "taken as a numeric address" when that was
#   enough; only a real name goes on to the lookup. The smoke test looks
#   for that line. IPv4 only (--disable-ipv6): socket(AF_INET6) fails here.
#   src/protocol.c (the SOCKS client) calls gai_strerror() and
#   freeaddrinfo() of the libc by name, and src/prototypes.h uses struct
#   sockaddr_storage, all three without a test in configure; the probe
#   compiles and links them before anything else is built.
# - poll, not select. configure finds poll() and <poll.h>, and src/common.h
#   then defines USE_POLL; FD_SETSIZE plays no part. The number of
#   connections follows from sysconf(_SC_OPEN_MAX), see README.hpux. One
#   thing was not seen: src/network.c takes POLLHUP for "the peer closed"
#   where there is no POLLRDHUP, and what HP-UX's poll() reports for a peer
#   that has closed one direction only is unknown. The test client closes
#   the connection as a whole.
# - Missing libc functions. The source calls setenv() and unsetenv() in one
#   place with no test in configure (src/options.c, the option "setEnv").
#   setenv.c has them (the code of recipes/gawk/setenv.c), its object goes
#   into LIBS, and setenv.h, two prototypes and no #include, is forced into
#   every compile. Everything else the libc lacks is behind a HAVE_ test or
#   an #ifdef: daemon(), openpty(), pipe2(), accept4(), timegm(), wait4().
#   The pty code takes the /dev/ptmx way (grantpt, unlockpt, ptsname).
# - printf. The one format the 11.11 libc cannot print, "%zu", is under
#   DEBUG_STACK_SIZE, which is commented out in src/common.h; "%llu" and
#   PRIX64 ("llX" in HP's <inttypes.h>) are fine, and str_vprintf() grows
#   its buffer on -1 as well. tools/hpuxc99.h is not forced in. After the
#   compile the sources are searched for such a format again, so that a
#   later release with a second one stops there. The printf gate at the end
#   is a report, because OpenSSL is inside and formats for itself.
# - No engines: -DOPENSSL_NO_ENGINE. stunnel's engine code is compiled out,
#   and with it the options that dlopen() a module the depot does not have.
#   The "provider" options stay; no provider module is shipped.
# - No FIPS, no libwrap, no systemd (--disable-...). The options that exist
#   on Linux only are behind __linux__ or an #ifdef of their socket option
#   and are simply not there.
# - The hardening flags configure would add are answered "no" on its
#   command line: -fPIE and -pie (no such thing for a SOM program),
#   -fstack-protector-strong (needs libssp), -fstack-clash-protection,
#   -fcf-protection, -D_FORTIFY_SOURCE=2, and the three -Wl,-z,... options,
#   whose -z means something else to HP's ld. -Wpedantic and -Wconversion
#   are left out for the size of the log; -Wall and -Wextra stay.
# - src/dhparam.c. configure regenerates it with makedh.sh (an openssl from
#   PATH, 2048-bit parameters) when its grep does not find the release in
#   the file. It is there; the recipe runs the same grep first and compares
#   the file afterwards.
# - stunnel3 is not installed: a perl script that turns the command line of
#   stunnel 3.x into a configuration, with "#!/usr/bin/perl" in its first
#   line. libstunnel is not built: it is an LD_PRELOAD library for
#   "transparent = source", which needs Linux.
#
# The manual page is Pandoc output for groff. manfix.pl rewrites what HP's
# nroff does not know (its head says what), tools/man-hpux.pl -s does the
# rest, and the page is formatted here before the compile.
#
# The smoke test runs stunnel as a server and as a client on 127.0.0.1, see
# there. stunnel's own test suite (tests/, python) is not run.
#
# Both runs on the build host (2026-12-25) built the depot; the second had
# the search for C99 formats and the status of the printf report added.
set -e
BGE=
BGS=
BGC=
stopall() {
  for p in $BGC $BGS $BGE; do
    kill "$p" 2> /dev/null || true
  done
  for p in $BGC $BGS $BGE; do
    n=0
    while kill -0 "$p" 2> /dev/null && [ $n -lt 5 ]; do
      sleep 1 || true
      n=$((n + 1))
    done
    kill -9 "$p" 2> /dev/null || true
    wait "$p" 2> /dev/null || true
    if kill -0 "$p" 2> /dev/null; then
      echo "process $p of the smoke test is still running" || true
    fi
  done
  rm -f "/build/tmp/stunnel-check.$$/key.txt"
}
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/stunnel-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM
VER=5.83
TARSUM=986a39247ba6531a2c5c460cd2f74beb15160e8f3ce452c37ba3622444701ff2
TARBALL=/sd/xfer/src/stunnel-${VER}.tar.gz
SRC=/build/src/stunnel-${VER}
STAGE=/build/pkg/stunnel-${VER}
DEPOT=/build/depots/stunnel-${VER}
PSF=/build/src/stunnel.psf
P="$STAGE/opt/stunnel"
T=/build/tmp/stunnel-check.$$
K=/build/src/stunnel-compat
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
OSSL=/opt/openssl/bin/openssl
OSSLLIB=/opt/openssl/lib/pa1.1
if [ ! -x "$OSSL" ]; then
  OSSL=/build/pkg/openssl-3.5.10/opt/openssl/bin/openssl
  OSSLLIB=/build/pkg/openssl-3.5.10/opt/openssl/lib/pa1.1
fi

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES || true
# configure reads these two from its environment as well as from its options.
unset EGD_SOCKET RANDOM_FILE || true

# Everything the build, the smoke test and the packaging use is asked for
# here, before the compile.
for f in "$TARBALL" /sd/xfer/recipes/stunnel.psf /sd/xfer/recipes/stunnel.configure \
    /sd/xfer/recipes/stunnel.unconfigure /sd/xfer/recipes/stunnel-hpux.patch \
    /sd/xfer/recipes/stunnel-run.pl /sd/xfer/recipes/stunnel-echo.pl \
    /sd/xfer/recipes/stunnel-client.pl /sd/xfer/recipes/stunnel-manfix.pl \
    /sd/xfer/recipes/stunnel-probe.c /sd/xfer/recipes/stunnel-setenv.c \
    /sd/xfer/recipes/stunnel-setenv.h /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/make-implicit.sh \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h" \
    "$SSL/include/openssl/configuration.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing (the helpers of recipes/stunnel are staged as /sd/xfer/recipes/stunnel-<file>)"
    exit 1
  fi
done
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" /usr/contrib/bin/gzip "$OSSL" \
    /usr/bin/patch /usr/ccs/bin/nm /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for n in tbl neqn nroff col netstat cksum awk sed strings find sort; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run echo client manfix; do
  "$PERL" -c /sd/xfer/recipes/stunnel-$f.pl || { echo "REFUSE: perl does not take /sd/xfer/recipes/stunnel-$f.pl"; exit 1; }
done

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# gone <pid> <what>: the process has ended.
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
# stopit <pid> <what> <its output>: TERM to that process and to no other,
# wait for it, and leave its exit status in STATUS.
stopit() {
  if ! kill "$1" 2> /dev/null; then
    echo "SMOKE FAIL: $2 (process $1) was not running any more when the test went to stop it"
    cat "$3"
    exit 1
  fi
  STATUS=0
  wait "$1" || STATUS=$?
  gone "$1" "$2"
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
# waitlisten <pid> <port> <what> <its output>: up to 60 seconds for the
# listener of a program that is still running.
waitlisten() {
  n=0
  while ! netstat -an | grep "\.$2 .*LISTEN" > /dev/null; do
    if ! kill -0 "$1" 2> /dev/null; then
      echo "SMOKE FAIL: $3 ended before it listened on port $2"
      cat "$4"
      exit 1
    fi
    if [ $n -ge 60 ]; then
      echo "SMOKE FAIL: $3 does not listen on port $2 after 60 seconds"
      cat "$4"
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
}
# onlylocal <port> <what>: netstat shows one listener on the port, and it
# is bound to 127.0.0.1.
onlylocal() {
  netstat -an | grep "\.$1 .*LISTEN" > listen.txt || true
  cat listen.txt
  eq "$(wc -l < listen.txt | tr -d ' ')" "1" "listeners on port $1 ($2)"
  if ! grep "127\.0\.0\.1\.$1 .*LISTEN" listen.txt > /dev/null; then
    echo "SMOKE FAIL: $2 listens on port $1, but not on 127.0.0.1 alone"
    exit 1
  fi
}
# has <file> <pattern> <what>, hasnot <file> <pattern> <what>
has() {
  if ! grep "$2" "$1" > /dev/null; then
    echo "SMOKE FAIL: $3: no line with [$2] in $1"
    cat "$1"
    exit 1
  fi
}
hasnot() {
  if grep "$2" "$1" > /dev/null; then
    echo "SMOKE FAIL: $3: a line with [$2] in $1"
    cat "$1"
    exit 1
  fi
}
# manfmt <page> <name>: format the page as man does, into <name>.txt. No
# line on standard error, the last heading of the page, and phrases from
# its first lines, its examples and its last section; two of them hold a
# backslash or a quote.
manfmt() {
  tbl -TX "$1" 2> "$2.err" | neqn 2>> "$2.err" | nroff -man 2>> "$2.err" | col -bx > "$2.txt"
  head -n 20 "$2.err"
  eq "$(wc -l < "$2.err" | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $1"
  if ! grep '^ *AUTHOR' "$2.txt" > /dev/null; then
    echo "SMOKE FAIL: the formatted $1 has no AUTHOR heading, the last of the page"
    tail -n 20 "$2.txt"
    exit 1
  fi
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual does not say [$w]\n" }' \
    'stunnel - TLS offloading and load-balancing proxy' \
    '--dport <redirected_port> \' \
    'multiple "connect" targets' \
    'providerParameter = pkcs11prov:pin=123456' \
    '/opt/stunnel/bin/stunnel stunnel /opt/stunnel/etc/stunnel/imaps.conf' \
    '/opt/stunnel/etc/stunnel/stunnel.conf' \
    '<https://www.stunnel.org/>' \
    '<Michal.Trojnara@stunnel.org>' < "$2.txt"
}

# Checksums. cksum is the system's own; sha256 through perl's Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "192017858 957630" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"

# The OpenSSL the program is linked with: the release the depot's
# description names, built with threads.
OV=$(sed -n 's/^ *# *define  *OPENSSL_VERSION_TEXT  *"\(.*\)" *$/\1/p' "$SSL/include/openssl/opensslv.h")
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: $SSL/include/openssl/opensslv.h says [$OV], and stunnel.psf says OpenSSL 3.5.10"; exit 1 ;;
esac
if ! grep '^ *# *define  *OPENSSL_THREADS' "$SSL/include/openssl/configuration.h" > /dev/null; then
  echo "REFUSE: the OpenSSL of $SSL was built without threads (no OPENSSL_THREADS in configuration.h), and stunnel is built with them"
  exit 1
fi
echo "OpenSSL: $OV, from $SSL"

for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
mkdir "$T/home"
chmod 700 "$T/home"
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -xf "$T/src.tar" -C /build/src
rm -f "${T:?}/src.tar"
for f in configure src/stunnel.c src/common.h src/resolver.c src/options.c \
    src/sthreads.c src/dhparam.c doc/stunnel.8.in tools/stunnel.conf-sample.in \
    tools/ca-certs.pem COPYING.md COPYRIGHT.md README.md NEWS.md; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC/$f"
    exit 1
  fi
done

# What configure and the link see of OpenSSL: links to the two archives
# and to the headers, and nothing else. With --with-ssl=/opt/openssl the
# link would find lib/libssl.sl first. src/Makefile also names lib64 with
# -L; it is there and empty.
mkdir -p "$K/ssl/lib" "$K/ssl/lib64"
for a in libssl.a libcrypto.a; do
  [ ! -h "$K/ssl/lib/$a" ] || rm -f "${K:?}/ssl/lib/$a"
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
[ ! -h "$K/ssl/include" ] || rm -f "${K:?}/ssl/include"
ln -s "$SSL/include" "$K/ssl/include"
rm -f "${K:?}/hpux-setenv.o" "${K:?}/hpux-setenv.h"

cd "$T"
ulimit -c 0

# setenv() and unsetenv(), and the header that declares them.
cp /sd/xfer/recipes/stunnel-setenv.h "$K/hpux-setenv.h"
"$CC" -O2 -D_REENTRANT -c -o "$K/hpux-setenv.o" /sd/xfer/recipes/stunnel-setenv.c > setenv.out 2>&1 \
  || { cat setenv.out; echo "FAIL: recipes/stunnel/setenv.c does not compile"; exit 1; }
cat setenv.out

# The probe, with the flags of the build: the atomics macro is gone,
# setenv() works, a thread gets the stack of hpux.patch and can use it,
# getaddrinfo() takes 127.0.0.1 with the hints of hpux.patch, and the
# system has gai_strerror(), freeaddrinfo() and struct sockaddr_storage. It
# opens no socket. Its head says what each line means.
echo "== probe: $(date)"
"$CC" -O2 -D_REENTRANT -U__ATOMIC_ACQ_REL -DOPENSSL_NO_ENGINE -include "$K/hpux-setenv.h" \
  -o "$T/probe" /sd/xfer/recipes/stunnel-probe.c "$K/hpux-setenv.o" -lpthread > probe.out 2>&1 \
  || { cat probe.out; echo "FAIL: recipes/stunnel/probe.c does not compile or link with the flags of the build"; exit 1; }
cat probe.out
rc=0
"$PERL" /sd/xfer/recipes/stunnel-run.pl 60 "$T" "$T/home" "$T/probe" > probe.txt 2>&1 || rc=$?
cat probe.txt
eq "$rc" "0" "exit status of the probe"
if ! grep '^probe: done$' probe.txt > /dev/null; then
  echo "FAIL: the probe did not reach its last line"
  exit 1
fi

# The manual page, before the compile. doc/stunnel.8.in has the two
# directories as placeholders; manfix.pl writes them in.
echo "== manual page: $(date)"
"$PERL" /sd/xfer/recipes/stunnel-manfix.pl /opt/stunnel/bin /opt/stunnel/etc \
  < "$SRC/doc/stunnel.8.in" > fixed.8 \
  || { echo "FAIL: manfix.pl does not know something in doc/stunnel.8.in (its message is above)"; exit 1; }
"$PERL" /sd/xfer/tools/man-hpux.pl -s < fixed.8 > stunnel.8 \
  || { echo "FAIL: tools/man-hpux.pl -s found a character it cannot write for HP's nroff"; exit 1; }
manfmt stunnel.8 man

# The file of other authorities for the refusal test: certificates, and
# none of them signed the test certificate, which is made later.
n=$(grep -c 'BEGIN CERTIFICATE' "$SRC/tools/ca-certs.pem" || true)
echo "tools/ca-certs.pem: $n certificates"
if [ "$n" -lt 10 ]; then
  echo "FAIL: tools/ca-certs.pem of the archive holds $n certificates; the refusal test needs a file of authorities"
  exit 1
fi

cd "$SRC"
# configure.ac: 'if test -f src/stunnel.c && ! grep -q " built for
# ${PACKAGE_STRING} " src/dhparam.c' runs makedh.sh, which generates DH
# parameters with an openssl from PATH. The same grep, first.
if ! grep -q " built for stunnel ${VER} " src/dhparam.c 2> /dev/null; then
  echo "FAIL: \"grep -q\" does not find \" built for stunnel ${VER} \" in src/dhparam.c; configure would run makedh.sh and generate DH parameters"
  exit 1
fi
DHSUM=$(cksum < src/dhparam.c)

# hpux.patch: the default thread stack (src/common.h) and a numeric address
# tried first (src/resolver.c). HP's patch leaves the two .orig files.
/usr/bin/patch -p0 < /sd/xfer/recipes/stunnel-hpux.patch \
  || { echo "FAIL: /usr/bin/patch did not apply recipes/stunnel/hpux.patch"; exit 1; }
for f in src/common.h src/resolver.c; do
  if [ -f "$f.rej" ]; then
    echo "FAIL: recipes/stunnel/hpux.patch left $f.rej"
    cat "$f.rej"
    exit 1
  fi
done
grep '^#define DEFAULT_STACK_SIZE 262144$' src/common.h > /dev/null \
  || { echo "FAIL: src/common.h has no DEFAULT_STACK_SIZE 262144 after hpux.patch"; exit 1; }
grep 'taken as a numeric address' src/resolver.c > /dev/null \
  || { echo "FAIL: src/resolver.c has no numeric-address branch after hpux.patch"; exit 1; }

# The names of the ax_cv_ variables are the ones configure builds from each
# flag ("ax_cv_check_cflags__" and the flag, every character that is not a
# letter or a digit turned into "_"); "-fPIE -pie" is two flags to its loop.
# AWK: gawk for config.status (README). --with-bashcompdir keeps configure
# from asking a pkg-config; nothing is installed there.
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2" AWK="$GAWK" \
  CPPFLAGS="-include $K/hpux-setenv.h -U__ATOMIC_ACQ_REL -DOPENSSL_NO_ENGINE" \
  LIBS="$K/hpux-setenv.o" PTHREAD_CFLAGS="-D_REENTRANT" PTHREAD_LIBS="-lpthread" \
  ./configure --prefix=/opt/stunnel --sysconfdir=/opt/stunnel/etc \
  --localstatedir=/var/opt/stunnel --with-threads=pthread \
  --disable-ipv6 --disable-fips --disable-systemd --disable-libwrap \
  --with-ssl="$K/ssl" \
  --with-bashcompdir=/opt/stunnel/share/bash-completion/completions \
  --disable-dependency-tracking --disable-silent-rules \
  ax_cv_check_cflags___Wpedantic=no ax_cv_check_cflags___Wconversion=no \
  ax_cv_check_cflags___Wno_unused_command_line_argument=no \
  ax_cv_check_cflags___fPIE=no ax_cv_check_cflags___fstack_protector_strong=no \
  ax_cv_check_cflags___fcf_protection_full=no \
  ax_cv_check_cflags___fstack_clash_protection=no \
  ax_cv_check_cflags___D_FORTIFY_SOURCE_2=no \
  ax_cv_check_ldflags___fPIE=no ax_cv_check_ldflags___pie=no \
  ax_cv_check_ldflags___Wl__z_relro=no ax_cv_check_ldflags___Wl__z_now=no \
  ax_cv_check_ldflags___Wl__z_noexecstack=no > configure.out 2>&1 \
  || { tail -n 40 configure.out; echo "FAIL: configure (the whole output is $SRC/configure.out, and config.log beside it)"; exit 1; }
tail -n 5 configure.out
grep -E 'DH parameters|thread|PTHREAD|TLS directory|getaddrinfo|poll|default group|accepts' configure.out || true
eq "$(cksum < src/dhparam.c)" "$DHSUM" "cksum of src/dhparam.c after configure (it must not be regenerated)"

# What configure made of it. The lines of AC_USE_SYSTEM_EXTENSIONS are
# "# define", with a blank; _XOPEN_SOURCE 500 may be among them on 11.11.
grep -E '^# *define (_HPUX_ALT_XOPEN_SOCKET_API|_XOPEN_SOURCE|_FILE_OFFSET_BITS|HOST|USE_[A-Z0-9_]*|HAVE_GETADDRINFO|HAVE_GETNAMEINFO|HAVE_STRUCT_ADDRINFO|HAVE_POLL|HAVE_POLL_H|HAVE_SYS_SELECT_H|HAVE_DEV_PTMX|HAVE_DEV_PTS_AND_PTC|HAVE_PTHREAD_SIGMASK|HAVE_OSSL_PROVIDER_AVAILABLE|HAVE_STDINT_H|HAVE_INTTYPES_H|socklen_t|EGD_SOCKET|RANDOM_FILE|BROKEN_POLL) ' src/config.h || true
for d in USE_PTHREAD HAVE_POLL HAVE_POLL_H HAVE_GETADDRINFO HAVE_GETNAMEINFO HAVE_STRUCT_ADDRINFO _HPUX_ALT_XOPEN_SOCKET_API; do
  eq "$(grep -c "^# *define $d 1" src/config.h || true)" "1" "\"define $d 1\" lines in src/config.h"
done
for d in USE_FORK USE_UCONTEXT USE_IPV6 USE_FIPS USE_LIBWRAP USE_SYSTEMD EGD_SOCKET RANDOM_FILE BROKEN_POLL; do
  eq "$(grep -c "^# *define $d " src/config.h || true)" "0" "\"define $d\" lines in src/config.h"
done
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LIBS|PTHREAD_CFLAGS|PTHREAD_LIBS|SSLDIR|DEFAULT_GROUP|sysconfdir|host) = ' src/Makefile > "$T/flags.txt" || true
cat "$T/flags.txt"
has "$T/flags.txt" '^sysconfdir = /opt/stunnel/etc$' "sysconfdir in src/Makefile"
has "$T/flags.txt" '^LIBS = .*-lpthread' "the thread library in LIBS of src/Makefile"
has "$T/flags.txt" '^LIBS = .*hpux-setenv\.o' "the object with setenv() in LIBS of src/Makefile"
has "$T/flags.txt" '^CPPFLAGS = .*-U__ATOMIC_ACQ_REL' "-U__ATOMIC_ACQ_REL in CPPFLAGS of src/Makefile"
if grep -E 'fPIE|[ =]-pie|[ =]-pthread|fstack-|fcf-protection|_FORTIFY_SOURCE|Wl,-z' "$T/flags.txt" > /dev/null; then
  echo "FAIL: configure took a flag that it was told not to take (the lines above)"
  exit 1
fi
DG=$(sed -n 's/^DEFAULT_GROUP = //p' "$T/flags.txt")
if [ -z "$DG" ]; then
  echo "FAIL: src/Makefile has no DEFAULT_GROUP line (the sample configuration names that group)"
  exit 1
fi

# The program only: "make all" would also build libstunnel and stunnel3.
echo "== make: $(date)"
"$MAKE" -j1 -C src stunnel > make.out 2>&1 || { tail -n 40 make.out; echo "FAIL: make (the whole output is $SRC/make.out)"; exit 1; }
echo "== make done: $(date)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
grep 'implicit declaration' make.out || true
sh /sd/xfer/tools/make-implicit.sh make.out || {
  echo "FAIL: the compile calls a function with a 64-bit argument or result without a declaration"
  exit 1
}
# printf (see the head): one line of stunnel's sources holds a length
# modifier the 11.11 libc does not know, the stack report of sthreads.c, and
# it is compiled only with DEBUG_STACK_SIZE. A release that adds another
# such format, or turns the report on, stops here.
c99=$(grep -n -E '%[-+ 0#]*[0-9*]*(\.[0-9*]+)?(z|j|t|hh)[a-zA-Z]' src/*.c src/*.h | grep -v '^src/ui_win' || true)
echo "$c99"
eq "$(echo "$c99" | grep -c . || true)" "1" "lines of stunnel's sources with a C99 length modifier"
eq "$(echo "$c99" | grep -c '^src/sthreads\.c:.*stack_info: size=%zu' || true)" "1" "lines of them that are the stack report of sthreads.c"
eq "$(grep -c -e '-DDEBUG_STACK_SIZE' make.out || true)" "0" "compiles with -DDEBUG_STACK_SIZE"
eq "$(grep -c '^ *# *define  *DEBUG_STACK_SIZE' src/common.h || true)" "0" "lines of src/common.h that define DEBUG_STACK_SIZE"
# libtool leaves the program in src/, or in src/.libs with a script in
# src/ when it thinks a library of the build has to be found at run time.
BIN=src/stunnel
[ ! -f src/.libs/stunnel ] || BIN=src/.libs/stunnel
if [ ! -x "$BIN" ]; then
  echo "FAIL: make left no program $SRC/$BIN"
  tail -n 40 make.out
  exit 1
fi
echo "the program: $SRC/$BIN"
/usr/ccs/bin/nm "$BIN" > "$T/nm.txt" 2> "$T/nm.err" || { cat "$T/nm.err"; echo "FAIL: nm of $BIN"; exit 1; }
grep '__atomic_' "$T/nm.txt" || true
eq "$(grep -c '__atomic_' "$T/nm.txt" || true)" "0" "__atomic symbols in the program (libatomic is not linked)"
has "$T/nm.txt" 'unsetenv' "the unsetenv() of recipes/stunnel/setenv.c in the program"

# "make install" is not run: it would write the sample into etc, make a
# directory under localstatedir and install stunnel3 and libstunnel.
echo "== stage: $(date)"
umask 022
mkdir -p "$P/bin" "$P/share/man/man8" "$P/share/doc/stunnel"
cp "$BIN" "$P/bin/stunnel"
cp "$T/stunnel.8" "$P/share/man/man8/stunnel.8"
cp COPYING.md COPYRIGHT.md README.md NEWS.md "$P/share/doc/stunnel/"
# The sample, with the paths of this build, as tools/Makefile.am edits it.
# Its first line begins with a byte order mark, which stunnel's parser
# skips (src/options.c, "UTF-8 byte order mark detected").
sed -e 's|@prefix@|/opt/stunnel|g' -e 's|@bindir@|/opt/stunnel/bin|g' \
  -e 's|@localstatedir@|/var/opt/stunnel|g' -e 's|@sysconfdir@|/opt/stunnel/etc|g' \
  -e "s|@DEFAULT_GROUP@|$DG|g" -e "s|@PACKAGE_VERSION@|$VER|g" \
  tools/stunnel.conf-sample.in > "$P/share/doc/stunnel/stunnel.conf-sample"
eq "$(grep -c '@[A-Za-z_]*@' "$P/share/doc/stunnel/stunnel.conf-sample" || true)" "0" "placeholders left in the sample configuration"
cat > "$P/share/doc/stunnel/README.hpux" << EOF
stunnel ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

Built with GCC 9.5.0 by recipes/stunnel/build.sh of the hpux-depots
repository. ${OV} is linked in from its static
archives; the program loads the system's own libraries from /usr/lib and
nothing else.

In the depot

  /opt/stunnel/bin/stunnel
  /opt/stunnel/share/man/man8/stunnel.8
  /opt/stunnel/share/doc/stunnel/   this file, stunnel.conf-sample,
                                    COPYING.md, COPYRIGHT.md, README.md,
                                    NEWS.md
  /usr/local/bin/stunnel and /usr/local/man/man8/stunnel.8 are links. The
  depot's configure script makes them and its unconfigure script removes
  them.

Not in the depot

  No configuration file. Without an argument stunnel reads
  /opt/stunnel/etc/stunnel/stunnel.conf, and the depot does not make that
  directory. Give the file as the argument:
      stunnel /path/to/stunnel.conf
  stunnel.conf-sample is upstream's sample with the paths of this build.
  It is an example and not a default: the sections in it that are not
  commented out connect to mail servers on the Internet.

  No certificate and no key. None is made when the depot is built or
  installed. A server section needs "cert" (and "key" when the key is in
  a file of its own); /opt/openssl/bin/openssl makes them.

  No pid file and no directory for one. stunnel writes a pid file only
  when the configuration has "pid = /path/file".

  No setuid or setgid bit. For a port below 1024 stunnel is started by
  root; "setuid" and "setgid" in the configuration make it give the rights
  up once the ports are bound.

  No stunnel3 (a perl script that takes the command line of stunnel 3.x)
  and no libstunnel (a preload library for "transparent = source", which
  needs Linux).

Random numbers

  11.11 has no /dev/urandom and no /dev/random. The OpenSSL in this
  program takes its seed from an entropy daemon that speaks the EGD
  protocol (prngd), on the first of these sockets that answers:
      /var/run/egd-pool  /dev/egd-pool  /etc/egd-pool  /etc/entropy
  The daemon has to be running before stunnel is started. As the source
  reads, without it stunnel ends at its start with "PRNG was not seeded
  with enough random bytes" and "Failed to initialize TLS".
  The options "EGD = path" and "RNDfile = file" of the configuration are
  still read. As the source of OpenSSL 3.5 reads, they do not replace the
  daemon: what they bring is mixed in and not counted as a seed. That was
  read in the source and not tried.
  stunnel asks the daemon when it starts and again when OpenSSL renews its
  seed, not once for every connection.

Threads and connections

  One process, and a thread for every connection (--with-threads=pthread).
  A thread gets a stack of 262144 bytes in this build, where upstream
  gives 65536 on a 32-bit system; "stack = bytes" in a service section
  sets another size.
  The number of connections at a time follows from the limit on open
  files of the process (ulimit -n). With a limit below 256 it is
  (limit - 6) / 2, from 256 on it is limit * 125 / 256. With "debug = 7"
  stunnel logs the number as "Clients allowed=". Raise the limit in the
  script that starts stunnel when that is too few.

Addresses and names

  IPv4 only. An address written as a number in "accept" or "connect" is
  taken as it is, and no name service is asked about it; that is a change
  of this build (recipes/stunnel/hpux.patch). A host name is looked up as
  /etc/nsswitch.conf says, when stunnel starts, or at every connection
  with "delay = yes".

Not built in

  FIPS, libwrap, systemd socket activation, IPv6.
  The engine options ("engine", "engineCtrl", "engineId" and the like):
  the program is compiled with OPENSSL_NO_ENGINE and does not know them.
  The "provider" options are there, but the depot has no provider module
  and loading one was not tried.
  "transparent = source", and the socket options that only Linux has.

Things to know

  "foreground = yes" keeps stunnel in the foreground with its log on
  standard error. Without it stunnel becomes a daemon and logs to syslog;
  "syslog = no" and "output = /path/file" send the log to a file.

  The default cipher list has no DHE suite, and the DH parameters compiled
  in are enough for it. As the source reads, a configuration that turns
  DHE suites on without DH parameters in the certificate file makes
  stunnel compute 2048-bit parameters in a thread, which takes this
  machine a long time.

  As the source reads, a server-mode stunnel whose certificate names an
  OCSP responder fetches the answer from that responder over HTTP to
  staple it. The host then needs a route to it.

  "setEnv" works through a setenv() of the build (the libc has none).

How it was checked

  The build runs a server-mode and a client-mode stunnel on 127.0.0.1
  around an echo server: 100000 bytes with every byte value through both
  and back, the server certificate checked by chain and by address, a
  client with the wrong authorities refused, TLS 1.2 or 1.3 negotiated.
  stunnel's own test suite (tests/, python) was not run.
EOF
chmod 755 "$P/bin/stunnel"
chmod 644 "$P/share/man/man8/stunnel.8" "$P/share/doc/stunnel/COPYING.md" \
  "$P/share/doc/stunnel/COPYRIGHT.md" "$P/share/doc/stunnel/README.md" \
  "$P/share/doc/stunnel/NEWS.md" "$P/share/doc/stunnel/stunnel.conf-sample" \
  "$P/share/doc/stunnel/README.hpux"
cd "$T"
# Nothing but these eight files: no configuration, no certificate, no
# directory for a pid file. And no setuid or setgid bit anywhere.
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > staged.txt
cat staged.txt
eq "$(tr '\n' ' ' < staged.txt)" "bin/stunnel share/doc/stunnel/COPYING.md share/doc/stunnel/COPYRIGHT.md share/doc/stunnel/NEWS.md share/doc/stunnel/README.hpux share/doc/stunnel/README.md share/doc/stunnel/stunnel.conf-sample share/man/man8/stunnel.8 " "the files of the staged tree"
eq "$(find "$STAGE" -type d -print | wc -l | tr -d ' ')" "9" "directories of the staged tree (opt, opt/stunnel, bin, share, man, man8, doc, doc/stunnel and the top)"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "things in the staged tree that are neither file nor directory"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"
ls -l "$P/bin/stunnel"
# src/options.c: name=CONFDIR "/" "stunnel.conf", one string in the program.
if ! strings -a "$P/bin/stunnel" | grep '/opt/stunnel/etc/stunnel/stunnel\.conf' > /dev/null; then
  echo "FAIL: the program does not hold the path /opt/stunnel/etc/stunnel/stunnel.conf that README.hpux names as its default"
  exit 1
fi

# ---------------------------------------------------------------------------
# The smoke test. Everything in it is on 127.0.0.1: no name is looked up
# (every address in a configuration is a number, and hpux.patch keeps the
# name services out of those), nothing leaves the box. Each listener is
# shown by netstat to be bound to 127.0.0.1 and to nothing else. Every
# stunnel runs with "foreground = yes", writes no pid file, logs into the
# scratch directory, is started there by run.pl with a time limit of its
# own and a HOME of the test, and is stopped by its process id.
#
# OpenSSL is started seven times, and nowhere in a loop (README, Entropy;
# the limit is eight): "openssl req" once, "stunnel -version" once, the
# server-mode stunnel once, a client-mode stunnel twice, and two TLS
# handshakes inside those processes, one that completes and one that the
# client refuses.
# ---------------------------------------------------------------------------
echo "== smoke test: $(date)"
X="$P/bin/stunnel"

# 1. -version: the release, the OpenSSL it was built with, the threading
# model. src/stunnel.c (stunnel_info):
#   s_log(level, "stunnel " STUNNEL_VERSION " on " HOST " platform");
#   s_log(level, "Compiled/running with " OPENSSL_VERSION_TEXT);
#   "Threading:" "PTHREAD" " Sockets:" "POLL" ",IPv4" " TLS:" and then
#   "ENGINE" unless OPENSSL_NO_ENGINE, "FIPS", "OCSP", "PSK", "SNI",
#   and " Auth:LIBWRAP" with libwrap.
# The lines go to standard error without a time stamp (src/log.c,
# LOG_MODE_INFO), and src/options.c answers -version with the defaults and
# the status 0.
rc=0
"$PERL" /sd/xfer/recipes/stunnel-run.pl 60 "$T" "$T/home" "$X" -version > version.txt 2>&1 || rc=$?
head -n 12 version.txt
eq "$rc" "0" "exit status of stunnel -version"
has version.txt "^stunnel ${VER} on .* platform\$" "the release in stunnel -version"
if ! grep -F "Compiled/running with $OV" version.txt > /dev/null; then
  echo "SMOKE FAIL: stunnel -version does not say \"Compiled/running with $OV\""
  exit 1
fi
has version.txt '^Threading:PTHREAD Sockets:POLL,IPv4 TLS:' "the threading model, poll and IPv4 in stunnel -version"
grep '^Threading:' version.txt > features.txt || true
hasnot features.txt 'ENGINE' "engines in the feature line of stunnel -version"
hasnot features.txt 'FIPS' "FIPS in the feature line of stunnel -version"
hasnot features.txt 'LIBWRAP' "libwrap in the feature line of stunnel -version"
hasnot features.txt 'IPv6' "IPv6 in the feature line of stunnel -version"

# 2. The manual page of the depot formats, as man would show it.
manfmt "$P/share/man/man8/stunnel.8" man2

# 3. An echo server, a server-mode stunnel in front of it, a client-mode
# stunnel in front of that, and a plain client:
#   client.pl -> 127.0.0.1:CP  stunnel, client = yes  -> TLS ->
#   127.0.0.1:TP  stunnel, server  -> 127.0.0.1:EPORT  echo.pl
# The payload: 100000 bytes, every byte value among them.
"$PERL" -e 'binmode STDOUT; print pack("C*", map { ($_ * 7 + int($_ / 256)) % 256 } 0 .. 99999)' > payload.bin
eq "$(wc -c < payload.bin | tr -d ' ')" "100000" "bytes of the payload"
eq "$("$PERL" -e 'local $/; binmode STDIN; my %s; $s{$_} = 1 for unpack("C*", <STDIN>); print scalar(keys %s)' < payload.bin)" "256" "different byte values in the payload"

# The echo server picks its port and ends by itself after 600 seconds.
HOME="$T/home" TMPDIR="$T/home" "$PERL" /sd/xfer/recipes/stunnel-echo.pl "$T/port" "$T/echo.log" > echo.out 2>&1 &
BGE=$!
n=0
while [ ! -s port ]; do
  if ! kill -0 $BGE 2> /dev/null; then
    echo "SMOKE FAIL: the echo server ended before it wrote its port"
    cat echo.out
    exit 1
  fi
  if [ $n -ge 30 ]; then
    echo "SMOKE FAIL: the echo server wrote no port file in 30 seconds"
    cat echo.out
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
EPORT=$(cat port)
case "$EPORT" in
  ''|*[!0-9]*) echo "SMOKE FAIL: the port file of the echo server holds [$EPORT]"; exit 1 ;;
esac
onlylocal "$EPORT" "the echo server"

# The test certificate, as recipes/wget and recipes/lynx make theirs: one
# EC key, generated once, a certificate for the address 127.0.0.1 that is
# its own authority. The key is removed on every way out (stopall).
SHLIB_PATH=$OSSLLIB "$PERL" /sd/xfer/recipes/stunnel-run.pl 120 "$T" "$T/home" "$OSSL" req -x509 -newkey ec \
  -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj /CN=127.0.0.1 \
  -addext subjectAltName=IP:127.0.0.1 -days 2 -keyout key.txt -out cert.txt 2> req.err \
  || { cat req.err; echo "SMOKE FAIL: openssl req did not make the test certificate"; exit 1; }
chmod 600 key.txt
# The other authorities, for the refusal: the list stunnel ships.
cp "$SRC/tools/ca-certs.pem" otherca.txt

pickport $((20000 + $$ % 20000))
TP=$PORT
pickport $((TP + 1))
CP=$PORT
pickport $((CP + 1))
CP2=$PORT
echo "ports: echo $EPORT, server-mode stunnel $TP, client-mode stunnel $CP and then $CP2"

cat > server.conf << EOF
foreground = yes
syslog = no
debug = 7
output = $T/server.log

[echo-tls]
accept = 127.0.0.1:$TP
connect = 127.0.0.1:$EPORT
cert = $T/cert.txt
key = $T/key.txt
EOF
"$PERL" /sd/xfer/recipes/stunnel-run.pl 600 "$T" "$T/home" "$X" "$T/server.conf" > server.out 2>&1 &
BGS=$!
waitlisten $BGS "$TP" "the server-mode stunnel" server.out
onlylocal "$TP" "the server-mode stunnel"

# The client-mode stunnel checks the server's certificate by chain, with
# the test certificate as the only authority, and by name: the address it
# connects to has to be in the certificate.
cat > client1.conf << EOF
foreground = yes
syslog = no
debug = 7
output = $T/client1.log

[echo-client]
client = yes
accept = 127.0.0.1:$CP
connect = 127.0.0.1:$TP
verifyChain = yes
CAfile = $T/cert.txt
checkIP = 127.0.0.1
EOF
"$PERL" /sd/xfer/recipes/stunnel-run.pl 600 "$T" "$T/home" "$X" "$T/client1.conf" > client1.out 2>&1 &
BGC=$!
waitlisten $BGC "$CP" "the client-mode stunnel" client1.out
onlylocal "$CP" "the client-mode stunnel"

rc=0
HOME="$T/home" TMPDIR="$T/home" "$PERL" /sd/xfer/recipes/stunnel-client.pl "$CP" payload.bin echo.bin 120 > c1.txt 2> c1.err || rc=$?
cat c1.txt c1.err
if [ "$rc" != 0 ] || [ "$(cat c1.txt)" != "sent=100000 received=100000 end=complete" ]; then
  echo "SMOKE FAIL: the payload did not come back through the two stunnels (client.pl: status $rc)"
  echo "-- the client-mode stunnel:"
  cat client1.out
  echo "-- the server-mode stunnel:"
  cat server.out
  exit 1
fi
eq "$(wc -c < echo.bin | tr -d ' ')" "100000" "bytes of the echo"
eq "$(cksum < echo.bin)" "$(cksum < payload.bin)" "cksum of the echo against the payload"
echo "100000 bytes through both stunnels and back: cksum $(cksum < echo.bin)"

# The log file is written out when stunnel closes it, so it is read after
# the stop. src/stunnel.c: a TERM is logged as "Received %s; terminating"
# and main() returns 0.
stopit $BGC "the client-mode stunnel" client1.out
BGC=
eq "$STATUS" "0" "exit status of the client-mode stunnel after TERM"
# src/verify.c:
#   s_log(LOG_INFO, "CERT: IP address \"%s\" matched", ...
#   "Certificate accepted at depth=%d: %s", depth, subject
# src/client.c:
#   s_log(LOG_INFO, "%s ciphersuite: %s (%d-bit encryption)",
#       SSL_get_version(c->ssl), ...
# hpux.patch, src/resolver.c:
#   "getaddrinfo: \"%s\" taken as a numeric address"
has client1.log 'CERT: IP address "127\.0\.0\.1" matched' "the name check of the client-mode stunnel"
has client1.log 'Certificate accepted at depth=0' "the chain check of the client-mode stunnel"
has client1.log ': TLSv1\.[23] ciphersuite: ' "the protocol the client-mode stunnel negotiated"
has client1.log 'getaddrinfo: "127\.0\.0\.1" taken as a numeric address' "the numeric address of hpux.patch in the client-mode stunnel's log"
hasnot client1.log 'Rejected by CERT' "a refused certificate in the good run"

# 4. The same client-mode stunnel with authorities that did not sign the
# server's certificate has to refuse: the plain client gets nothing back,
# and the log says why. src/verify.c:
#   s_log(LOG_WARNING, "CERT: Pre-verification error: %s%s", ...
#   s_log(LOG_WARNING, "Rejected by CERT at depth=%d: %s", depth, subject);
sed -e "s|^output = .*|output = $T/client2.log|" -e "s|^accept = .*|accept = 127.0.0.1:$CP2|" \
  -e "s|^CAfile = .*|CAfile = $T/otherca.txt|" client1.conf > client2.conf
has client2.conf "^CAfile = $T/otherca.txt\$" "the other authorities in client2.conf"
has client2.conf "^accept = 127\.0\.0\.1:$CP2\$" "the port in client2.conf"
"$PERL" /sd/xfer/recipes/stunnel-run.pl 600 "$T" "$T/home" "$X" "$T/client2.conf" > client2.out 2>&1 &
BGC=$!
waitlisten $BGC "$CP2" "the client-mode stunnel with the other authorities" client2.out
onlylocal "$CP2" "the client-mode stunnel with the other authorities"
rc=0
HOME="$T/home" TMPDIR="$T/home" "$PERL" /sd/xfer/recipes/stunnel-client.pl "$CP2" payload.bin echo2.bin 60 > c2.txt 2> c2.err || rc=$?
cat c2.txt c2.err
eq "$rc" "0" "exit status of client.pl in the refusal test"
# The client's end of it: the connection is closed or reset, and not one
# byte came back. How many bytes it could send before that varies.
case "$(cat c2.txt)" in
  "sent="*" received=0 end=eof"|"sent="*" received=0 end=reset "*) ;;
  *)
    echo "SMOKE FAIL: with the wrong authorities the plain client was not turned away: [$(cat c2.txt)]"
    cat client2.out
    exit 1
    ;;
esac
eq "$(wc -c < echo2.bin | tr -d ' ')" "0" "bytes that came back in the refusal test"
stopit $BGC "the client-mode stunnel with the other authorities" client2.out
BGC=
eq "$STATUS" "0" "exit status of the second client-mode stunnel after TERM"
has client2.log 'CERT: Pre-verification error' "the verification failure in the log of the refusing stunnel"
has client2.log 'Rejected by CERT at depth=0' "the refused certificate in the log of the refusing stunnel"
hasnot client2.log 'Certificate accepted' "an accepted certificate in the log of the refusing stunnel"
hasnot client2.log ' ciphersuite: ' "a finished handshake in the log of the refusing stunnel"
grep 'CERT' client2.log || true

# 5. The server's log: the protocol of the connection that carried the
# payload, TLS 1.2 or 1.3 and no other. src/client.c:
#   s_log(LOG_NOTICE, "Service [%s] accepted connection from %s", ...
#   s_log(LOG_INFO, "%s ciphersuite: %s (%d-bit encryption)", ...
stopit $BGS "the server-mode stunnel" server.out
BGS=
rm -f "${T:?}/key.txt"
eq "$STATUS" "0" "exit status of the server-mode stunnel after TERM"
grep ' ciphersuite: ' server.log || true
has server.log 'Service \[echo-tls\] accepted connection from 127\.0\.0\.1:' "the accepted connection in the server's log"
has server.log ': TLSv1\.[23] ciphersuite: ' "TLS 1.2 or 1.3 in the server's log"
eq "$(grep -c ' ciphersuite: ' server.log || true)" "$(grep -c ': TLSv1\.[23] ciphersuite: ' server.log || true)" "ciphersuite lines of the server's log against those that say TLSv1.2 or TLSv1.3"
has server.log 'getaddrinfo: "127\.0\.0\.1" taken as a numeric address' "the numeric address of hpux.patch in the server's log"
grep 'Clients allowed' server.log || true
grep 'Received .*terminating' server.log || true

# The echo server saw the payload once, whole, and sent it back whole. It
# writes its line when the connection to it is closed, which the stop of
# the server-mode stunnel has done at the latest.
n=0
while ! grep '^CONN ' echo.log > /dev/null 2>&1 && [ $n -lt 20 ]; do
  sleep 1
  n=$((n + 1))
done
stopit $BGE "the echo server" echo.out
BGE=
eq "$STATUS" "0" "exit status of the echo server after TERM"
cat echo.log
eq "$(grep -c '^CONN .* in=100000 out=100000 ' echo.log || true)" "1" "connections in the echo server's log that carried the 100000 bytes both ways"
eq "$(grep -c '^CONN ' echo.log || true)" "1" "connections the echo server saw (the refused client must not reach it)"

# Nothing of the test listens any more.
for p in "$EPORT" "$TP" "$CP" "$CP2"; do
  if netstat -an | grep "127\.0\.0\.1\.$p .*LISTEN" > /dev/null; then
    echo "SMOKE FAIL: something still listens on 127.0.0.1 port $p after the test"
    exit 1
  fi
done
echo "== smoke test done: $(date)"

# The scratch files go one by one, and rmdir fails on anything unexpected.
for f in setenv.out probe probe.out probe.txt fixed.8 stunnel.8 man.err man.txt \
    flags.txt nm.txt nm.err staged.txt version.txt features.txt man2.err man2.txt \
    payload.bin echo.bin echo2.bin port port.tmp echo.log echo.out listen.txt \
    key.txt cert.txt req.err otherca.txt server.conf client1.conf client2.conf \
    server.log client1.log client2.log server.out client1.out client2.out \
    c1.txt c1.err c2.txt c2.err; do
  rm -f "${T:?}/$f"
done
rm -f "${T:?}/home/.rnd"
cd /build/tmp
rmdir "$T/home" || { echo "SMOKE FAIL: the smoke test left files behind in $T/home"; ls -la "$T/home"; exit 1; }
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind in $T"; ls -la "$T"; exit 1; }

# Gates. The program loads libraries from /usr/lib only; it reads and
# writes no file by offset; and the printf report, which is report only:
# the formats it lists are OpenSSL's, which prints them with a formatter of
# its own, and stunnel's one "%zu" is not compiled (see the head).
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh /sd/xfer/tools/depot-pread.sh "$P"
rc=0
sh /sd/xfer/tools/depot-printf.sh "$P" || rc=$?
echo "depot-printf.sh: exit $rc (a report: 1 is expected, for OpenSSL's formats)"
if [ "$rc" != 0 ] && [ "$rc" != 1 ]; then
  echo "depot-printf.sh did not look at the depot"
  exit 1
fi

cp /sd/xfer/recipes/stunnel.psf "$PSF"
for cs in stunnel.configure stunnel.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/stunnel-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/stunnel-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/stunnel-build.status
trap - EXIT

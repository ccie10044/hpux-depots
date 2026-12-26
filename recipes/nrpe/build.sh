#!/usr/bin/sh
# NRPE 4.2.0 (Nagios Remote Plugin Executor: the nrpe daemon and the
# check_nrpe client) for HP-UX 11.11 PA-RISC, with GCC 9.5.0 and the static
# OpenSSL 3.5.10 of recipes/openssl. One depot, /opt/nrpe.
#
# Source: https://github.com/NagiosEnterprises/nrpe/releases/download/nrpe-4.2.0/nrpe-4.2.0.tar.gz
#   sha256 0d1eac6845d360b200b037f2b8c0199f1acbe3bea36ad72236ad619e5447e555,
#   equal to the digest the GitHub release API gives for the asset. Upstream
#   publishes no checksum file and no signature.
#
# Staged from the workstation, flat:
#   /sd/xfer/src/nrpe-4.2.0.tar.gz
#   /sd/xfer/recipes/nrpe.psf nrpe.configure nrpe.unconfigure
#   /sd/xfer/recipes/nrpe-hpux.patch nrpe-probe.c nrpe-run.pl
#   /sd/xfer/recipes/nrpe-setenv.c nrpe-setenv.h
#   /sd/xfer/tools/...   (the list is in the loop below)
#
# What the depot holds
#   sbin/nrpe          the daemon. Not linked into /usr/local.
#   bin/check_nrpe     the client, linked as /usr/local/bin/check_nrpe.
#                      Upstream's "make install-plugin" puts it into the
#                      Nagios plugin directory (libexec, mode 775, owner and
#                      group nagios), because on a Nagios server it is one
#                      plugin among the others. This depot has no Nagios
#                      and no plugin directory; here it is the program an
#                      administrator runs to ask a daemon, so it is in bin.
#   share/doc/nrpe     README.hpux, the licence (LICENSE.md, LEGAL),
#                      README.md, README.SSL.md, SECURITY.md, CHANGELOG.md,
#                      THANKS, NRPE.pdf and nrpe.cfg.sample, the sample
#                      configuration configure generates.
#   No etc/nrpe.cfg, no key, no certificate, no plugin, and no manual page:
#   the release has none. The depot's configure script makes the one link
#   and nothing else: no user or group, nothing in /sbin/init.d,
#   /etc/rc.config.d, /etc/services or /etc/inetd.conf. README.hpux says
#   what the owner of a host does for each.
#
# Decisions
#   1 Command arguments and bash command substitution are not compiled in.
#     configure defines ENABLE_COMMAND_ARGUMENTS whenever the option is
#     named at all, "--disable-command-args" included, so neither option is
#     on configure's line. The daemon then answers a request that has
#     arguments with nothing: validate_request() logs "Error: Request
#     contained command arguments!", handle_connection() logs "Client
#     request from <host> was invalid, bailing out..." and closes.
#   2 SSL/TLS with the static OpenSSL. configure sees a directory of links
#     to libssl.a, libcrypto.a and the headers (--with-ssl-inc,
#     --with-ssl-lib; pkg-config is then not asked). With OpenSSL 3 it
#     defines AUTO_SSL_DH: the daemon calls SSL_CTX_set_dh_auto() and no
#     DH parameters are generated at build time, by an openssl program or
#     otherwise. Without a certificate the daemon keeps upstream's
#     defaults: cipher list "ALL:!MD5:@STRENGTH:@SECLEVEL=0", TLS 1.0 and
#     above, limited to TLS 1.2 so that an anonymous (ADH or AECDH) suite
#     can be agreed. That is encryption without authentication, and
#     README.hpux says so.
#   3 Random bytes outside OpenSSL: randomize_buffer() in src/utils.c fills
#     the unused part of a version 2 packet from /dev/urandom, and where
#     that cannot be opened, as here, from rand() seeded with time().
#     hpux.patch makes a run with SSL take those bytes from RAND_bytes().
#     A run with -n keeps the time-seeded filler: it must not start
#     OpenSSL's generator, which takes a seed from prngd at each start.
#   4 Logging. The daemon calls openlog() before it reads its
#     configuration and syslog() for everything it logs until the
#     configuration says otherwise. Every configuration of the test begins
#     with disable_syslog=1 and log_file=<a file in the scratch
#     directory>, so the one message that could still reach syslog is
#     "Unable to open config file", and the test names files that exist.
#     check_nrpe has no log file by default and calls syslog() for its own
#     messages: every run of the test has -D, which switches that off.
#   5 Accounts. No account is made. The daemon refuses to serve as root
#     (check_privileges) and changes to nrpe_user/nrpe_group, with
#     setresuid() in place of the seteuid() this libc does not have. The
#     test runs it in the foreground as the user bin through run.pl, and
#     once started as root with nrpe_user=bin, which is the path a boot
#     script takes. bin is for the test only (it owns system files).
#   6 Missing in the 11.11 libc: setenv/unsetenv (setenv.c), getopt_long
#     (tools/hpux-getopt.c), asprintf/vasprintf (upstream's src/snprintf.c,
#     which formats them with a vsnprintf of its own; the other files get a
#     C99 snprintf and vsnprintf from tools/hpuxc99.c). No IPv6: the daemon
#     logs one "socket:" error for the AF_INET6 answer of getaddrinfo() and
#     listens on IPv4; address_family=4 avoids the line. hpux.patch asks
#     for an address in digits with AI_NUMERICHOST first, and all other
#     lookups in the two programs are getnameinfo() with NI_NUMERICHOST.
#   7 TCP wrappers: the host has none; --disable-tcpd. allowed_hosts is
#     the access list.
#   8 "make install" is not run. It would install -o nagios -g nagios,
#     make the pid directory and put an uninstall script into sbin. The
#     two programs and the documents are copied by name.
#   9 Compiled-in paths: none of NRPE's own. The daemon's default
#     configuration is "nrpe.cfg" in the directory it is started from, and
#     the pid file is named only in the configuration. Every run of the
#     test names its configuration with -c. The OpenSSL inside reads
#     /opt/openssl/ssl/openssl.cnf when that file exists; the two runs of
#     the test that reach OpenSSL are given OPENSSL_CONF, a file of the
#     scratch directory with no setting in it.
#
# hpux.patch (each hunk says its reason): "==" in configure's tests, the
# static archive in configure's search, no -Wl,+allowdups, no krb5.h from
# /usr/include, FILENAME_MAX (14 here) as a buffer size and a word store
# into that buffer, the address in digits, the filler bytes of
# decision 3, and the daemon's signal handlers set without SA_RESTART on
# HP-UX, with the wait for a connection's first child repeated after a
# signal (see probe.c at interrupted_select for what HP-UX does with
# select() otherwise).
#
# OpenSSL's random generator is started three times by this recipe (the
# limit is five), all in part 6 of the smoke test.
#
# The package's own tests (tests/*.t, perl with Test::More, Digest::CRC and
# IO::Socket::SSL, run by "prove") are not run and there is no check.sh:
# they start the daemon on port 40321 of every address, name hosts
# (nrpe.invalid, localhost) that would be looked up, use IPv6, read the key
# files the archive ships, and start OpenSSL far more than five times.
#
# Run four times on the build host, on 2026-12-26 (queue jobs 291, 293,
# 295 and 297); the fourth built the depot, in 115 seconds. The first
# stopped at a check of config.h that wanted two names configure never
# defines. The second showed the daemon listening on, 30 seconds after
# SIGTERM: HP-UX starts select() on a set of descriptors again after a
# handler with SA_RESTART (hpux.patch, probe.c at interrupted_select).
# The third had the test's new SIGHUP step find the release's daemon
# expecting SSL/TLS after SIGHUP when -n was only an option (ssl_enabled=0
# in the first daemon's file, and a paragraph of README.hpux).
#
# Nothing of this recipe had run on the build host when it was written: it
# comes from reading the source on the workstation. What it assumes about
# the host is asked first, before the compile: HP's patch on hpux.patch,
# probe.c (the head of that file lists what it asks, among it whether
# select() on a listening socket comes back after a handled signal, which
# is how the daemon notices SIGTERM and SIGHUP), and whether the user bin
# can read the scratch directory and reach prngd.
set -e
BGD=
BGP=
stopall() {
  for p in $BGP $BGD; do
    kill "$p" 2> /dev/null || true
  done
  for p in $BGD; do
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
  for p in $BGP; do
    kill -9 "$p" 2> /dev/null || true
  done
}
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nrpe-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM
VER=4.2.0
TARSUM=0d1eac6845d360b200b037f2b8c0199f1acbe3bea36ad72236ad619e5447e555
TARBALL=/sd/xfer/src/nrpe-${VER}.tar.gz
SRC=/build/src/nrpe-${VER}
STAGE=/build/pkg/nrpe-${VER}
DEPOT=/build/depots/nrpe-${VER}
PSF=/build/src/nrpe.psf
P="$STAGE/opt/nrpe"
T=/build/tmp/nrpe-smoke-check.$$
H="$T/home"
D="$T/files-of-user-bin"
K=/build/src/nrpe-compat
C99=/build/src/nrpe-hpuxc99
R=/sd/xfer/recipes
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# NRPE has no file compiled in that it reads by itself (decision 9). What
# is left of that kind is the two site files configure reads for the prefix
# it is given.
for f in /opt/nrpe/share/config.site /opt/nrpe/etc/config.site; do
  if [ -e "$f" ] || [ -h "$f" ]; then
    echo "REFUSE: $f exists, and configure with --prefix=/opt/nrpe would read it. Move the file away for the build."
    exit 1
  fi
done
umask 022
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES || true
# What configure, make and gzip would take from the environment of whoever
# started the build. The names this recipe uses itself are given on
# configure's line.
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL GZIP || true
unset CPP PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR || true

# Everything the build, the smoke test and the packaging use is asked for
# here, before the compile.
for f in "$TARBALL" $R/nrpe.psf $R/nrpe.configure $R/nrpe.unconfigure \
    $R/nrpe-hpux.patch $R/nrpe-probe.c $R/nrpe-run.pl \
    $R/nrpe-setenv.c $R/nrpe-setenv.h \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c /sd/xfer/tools/hpuxc99.h \
    /sd/xfer/tools/hpuxc99-iconv.c /sd/xfer/tools/hpuxc99-test.c \
    /sd/xfer/tools/hpux-getopt.sh /sd/xfer/tools/hpux-getopt.c \
    /sd/xfer/tools/hpux-getopt.h /sd/xfer/tools/hpux-getopt-test.c \
    /sd/xfer/tools/hpux-getopt-test.args /sd/xfer/tools/hpux-getopt-test.want \
    /sd/xfer/tools/egd-level.pl \
    /sd/xfer/tools/make-implicit.sh /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-printf.sh \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing (the helpers of recipes/nrpe are staged as /sd/xfer/recipes/nrpe-<file>, the tools under /sd/xfer/tools, and the static OpenSSL comes from recipes/openssl)"
    exit 1
  fi
done
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" /usr/contrib/bin/gzip \
    /usr/bin/patch /usr/bin/env /usr/bin/id /usr/bin/cat /usr/bin/sh /usr/bin/sleep \
    /usr/bin/echo /usr/ccs/bin/nm /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for n in netstat cksum awk sed find sort cmp wc tr head tail ls chmod chown \
    grep date ar uname; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
"$PERL" -c $R/nrpe-run.pl || { echo "REFUSE: perl does not take $R/nrpe-run.pl"; exit 1; }
"$PERL" -MDigest::SHA -MPOSIX -MSocket -e 1 ||
  { echo "REFUSE: $PERL has not got Digest::SHA, POSIX and Socket, which the checksum, run.pl and tools/egd-level.pl use"; exit 1; }
if [ "$(/usr/bin/id -u)" != "0" ]; then
  echo "REFUSE: not root. swpackage needs it, and the smoke test runs the daemon as the user bin."
  exit 1
fi
if ! "$PERL" -e 'my @pw = getpwnam("bin"); my @gr = getgrnam("bin"); exit(@pw && @gr && $pw[2] != 0 ? 0 : 1)'; then
  echo "REFUSE: no user bin, no group bin, or bin is uid 0. nrpe does not serve as root, and the smoke test runs it as bin."
  exit 1
fi
if ! "$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' /var/run/egd-pool; then
  echo "REFUSE: /var/run/egd-pool is not a socket: prngd is not running. The OpenSSL in nrpe and check_nrpe takes its seed from there."
  exit 1
fi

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
# stopd <pid> <what> <its log> <its output>: SIGTERM to that process and to
# no other. The daemon's last line is "Daemon shutdown" (cleanup() in
# src/nrpe.c, after the pid file is removed); up to 30 seconds for it, so
# that a daemon that does not come out of select() is reported here and not
# waited for until its time limit. Then its exit status goes to STATUS.
stopd() {
  if ! kill "$1" 2> /dev/null; then
    echo "SMOKE FAIL: $2 (process $1) was not running any more when the test went to stop it"
    cat "$4"
    cat "$3"
    exit 1
  fi
  n=0
  while ! grep '^\[[0-9]*\] NOTICE Daemon shutdown$' "$3" > /dev/null 2>&1; do
    if [ $n -ge 30 ]; then
      cat "$3"
      echo "SMOKE FAIL: $2 (process $1) has not logged \"Daemon shutdown\" 30 seconds after SIGTERM. Its handler only sets a flag; the loop in wait_for_connections() sees it when select() returns."
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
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
# waitlisten <pid> <port> <what> <its output> <its log>: up to 60 seconds
# for the listener of a program that is still running.
waitlisten() {
  n=0
  while ! netstat -an | grep "\.$2 .*LISTEN" > /dev/null; do
    if ! kill -0 "$1" 2> /dev/null; then
      echo "SMOKE FAIL: $3 ended before it listened on port $2"
      cat "$4"
      [ ! -f "$5" ] || cat "$5" || true
      exit 1
    fi
    if [ $n -ge 60 ]; then
      echo "SMOKE FAIL: $3 does not listen on port $2 after 60 seconds"
      cat "$4"
      [ ! -f "$5" ] || cat "$5" || true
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
# nolisten <port> <what>: nothing listens on the port any more.
nolisten() {
  if netstat -an | grep "\.$1 .*LISTEN" > /dev/null; then
    netstat -an | grep "\.$1 .*LISTEN" || true
    echo "SMOKE FAIL: something still listens on port $1 after $2 was stopped"
    exit 1
  fi
}
# has <file> <pattern> <what>, hasnot <file> <pattern> <what>: a line of
# the file matches the pattern, or none does. hasf <file> <text> <what>:
# a line of the file holds the text as it is written.
has() {
  if ! grep -e "$2" "$1" > /dev/null; then
    echo "SMOKE FAIL: $3: no line with [$2] in $1"
    cat "$1"
    exit 1
  fi
}
hasnot() {
  if grep -e "$2" "$1" > /dev/null; then
    echo "SMOKE FAIL: $3: a line with [$2] in $1"
    cat "$1"
    exit 1
  fi
}
hasf() {
  if ! grep -F -e "$2" "$1" > /dev/null; then
    echo "SMOKE FAIL: $3: no line with the text [$2] in $1"
    cat "$1"
    exit 1
  fi
}
# pl <standard input> <perl argument>...: a perl helper of the checks. It
# goes through run.pl like every other program the test starts: the
# environment and HOME of the test, and 60 seconds at most.
pl() {
  plin=$1
  shift
  "$PERL" $R/nrpe-run.pl 60 "$T" "$H" "RUN_STDIN=$plin" "$PERL" "$@"
}
# bits: BITS becomes what prngd counts. seedwait <what>: up to ten minutes
# for 8,192 bits, so that a login (2,048) still gets its seed after the
# starts of OpenSSL that follow (about 350 each).
bits() {
  rc=0
  "$PERL" $R/nrpe-run.pl 30 "$T" "$H" "$PERL" /sd/xfer/tools/egd-level.pl /var/run/egd-pool > egd.txt 2>&1 || rc=$?
  if [ "$rc" != 0 ]; then
    cat egd.txt
    echo "SMOKE FAIL: prngd on /var/run/egd-pool did not answer the count request (exit $rc)"
    exit 1
  fi
  BITS=$(sed -n 's|^/var/run/egd-pool: \([0-9][0-9]*\) bits counted$|\1|p' egd.txt)
  case "$BITS" in
    ''|*[!0-9]*)
      cat egd.txt
      echo "SMOKE FAIL: no count in the answer of tools/egd-level.pl"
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
      echo "SMOKE FAIL: prngd counts $BITS bits after ten minutes of waiting, before $1"
      exit 1
    fi
    echo "prngd counts $BITS bits; waiting for 8,192 before $1"
    sleep 30
    bits
  done
  echo "prngd counts $BITS bits before $1"
}

# Checksums. cksum is the system's own; sha256 through perl's Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "4115062535 589949" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"

# The OpenSSL the two programs are linked with: the release the depot's
# description names.
OV=$(sed -n 's/^ *# *define  *OPENSSL_VERSION_TEXT  *"\(.*\)" *$/\1/p' "$SSL/include/openssl/opensslv.h")
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: $SSL/include/openssl/opensslv.h says [$OV], and nrpe.psf says OpenSSL 3.5.10"; exit 1 ;;
esac
echo "OpenSSL: $OV, from $SSL"
ls -l /opt/openssl/ssl/openssl.cnf 2> /dev/null || echo "no /opt/openssl/ssl/openssl.cnf (OpenSSL reads it in the TLS runs of the test when it is there)"

for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
chmod 755 "$T"
mkdir "$H" "$D"
chmod 700 "$H"
chown bin "$D"
chmod 755 "$D"
# In two steps: a pipeline would hide a failure of gzip.
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar" || { echo "FAIL: gzip did not decompress $TARBALL"; exit 1; }
"$GTAR" -xf "$T/src.tar" -C /build/src || { echo "FAIL: tar did not unpack $T/src.tar into /build/src"; exit 1; }
rm -f "${T:?}/src.tar"
for f in configure src/Makefile.in src/nrpe.c src/check_nrpe.c src/utils.c \
    src/acl.c src/nrpe-ssl.c src/snprintf.c include/config.h.in \
    include/common.h.in sample-config/nrpe.cfg.in docs/NRPE.pdf \
    README.md README.SSL.md SECURITY.md LEGAL LICENSE.md CHANGELOG.md THANKS; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC/$f"
    exit 1
  fi
done

# What configure and the link see of OpenSSL: links to the two archives
# and to the headers, and nothing else. configure adds -lssl -lcrypto and
# -L<this directory> by itself; a directory with a libssl.sl in it would
# give the shared library.
mkdir -p "$K/ssl/lib"
for a in libssl.a libcrypto.a; do
  [ ! -h "$K/ssl/lib/$a" ] || rm -f "${K:?}/ssl/lib/$a"
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
[ ! -h "$K/ssl/include" ] || rm -f "${K:?}/ssl/include"
ln -s "$SSL/include" "$K/ssl/include"
eq "$(ls "$K/ssl/lib" | wc -l | tr -d ' ')" "2" "files in $K/ssl/lib (libssl.a and libcrypto.a)"

cd "$T"
ulimit -c 0

# Cheap steps nobody has seen on this host come before the compile.
#
# 1. hpux.patch (see the head). HP's patch leaves a .orig beside each file.
echo "== patch: $(date)"
cd "$SRC"
/usr/bin/patch -p0 < $R/nrpe-hpux.patch \
  || { echo "FAIL: /usr/bin/patch did not apply recipes/nrpe/hpux.patch"; exit 1; }
for f in configure src/nrpe.c src/utils.c; do
  if [ -f "$f.rej" ]; then
    echo "FAIL: recipes/nrpe/hpux.patch left $f.rej"
    exit 1
  fi
done
# Every hunk carries the name of the patch in its comment.
eq "$(grep -c 'recipes/nrpe/hpux.patch' configure || true)" "6" "hunks of hpux.patch in configure"
eq "$(grep -c 'recipes/nrpe/hpux.patch' src/nrpe.c || true)" "4" "hunks of hpux.patch in src/nrpe.c"
eq "$(grep -c 'recipes/nrpe/hpux.patch' src/utils.c || true)" "5" "hunks of hpux.patch in src/utils.c"
eq "$(grep -c 'allowdups' configure || true)" "1" "lines of configure that still name +allowdups (the comment of the hunk)"
cd "$T"
# For the log: whether this sh takes the "==" that configure had in three
# tests. hpux.patch writes "=" whatever the answer.
if /usr/bin/sh -c 'test "x" == "x"' > /dev/null 2>&1; then
  echo "/usr/bin/sh takes == in test"
else
  echo "/usr/bin/sh does not take == in test"
fi

# 2. The C99 printf family and getopt_long(), each built and tried by its
# own script, and setenv()/unsetenv().
echo "== hpuxc99, getopt_long and setenv: $(date)"
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" || { echo "FAIL: tools/hpuxc99.sh"; exit 1; }
sh /sd/xfer/tools/hpux-getopt.sh "$K/getopt" "$CC" || { echo "FAIL: tools/hpux-getopt.sh"; exit 1; }
cd "$T"
cp $R/nrpe-setenv.h "$K/hpux-setenv.h"
"$CC" -O2 -c -o "$K/hpux-setenv.o" $R/nrpe-setenv.c > "$T/setenv.out" 2>&1 || {
  cat "$T/setenv.out"
  echo "FAIL: recipes/nrpe/setenv.c does not compile"
  exit 1
}
cat "$T/setenv.out"
for f in "$C99/hpuxc99.h" "$C99/libhpuxc99.a" "$K/getopt/libhpuxgetopt.a" \
    "$K/getopt/include/getopt.h" "$K/hpux-setenv.o" "$K/hpux-setenv.h"; do
  if [ ! -f "$f" ]; then
    echo "FAIL: no $f after tools/hpuxc99.sh, tools/hpux-getopt.sh and the compile of setenv.c"
    exit 1
  fi
done
# The flags of every compile of NRPE, and what every link gets.
INC="-include $C99/hpuxc99.h -include $K/hpux-setenv.h -I$K/getopt/include"
OWNLIBS="$K/getopt/libhpuxgetopt.a $C99/libhpuxc99.a $K/hpux-setenv.o"

# 3. The probe (its head says what it asks), compiled and linked as NRPE
# will be.
echo "== probe: $(date)"
"$CC" -O2 $INC -I"$K/ssl/include" -o "$T/probe" $R/nrpe-probe.c \
  "$K/hpux-setenv.o" "$K/getopt/libhpuxgetopt.a" "$C99/libhpuxc99.a" \
  "$K/ssl/lib/libssl.a" "$K/ssl/lib/libcrypto.a" > "$T/probe.cc" 2>&1 || {
  cat "$T/probe.cc"
  echo "FAIL: recipes/nrpe/probe.c does not compile or link. It uses the names of the system that src/nrpe.c, src/utils.c and src/check_nrpe.c use (sockaddr_storage with ss_family, sockaddr_in6, socklen_t, fd_mask, getaddrinfo, setresuid) and the two archives of OpenSSL."
  exit 1
}
cat "$T/probe.cc"
sh /sd/xfer/tools/make-implicit.sh "$T/probe.cc" || {
  echo "FAIL: probe.c called a function with a 64-bit argument or result without a declaration"
  exit 1
}
rc=0
"$PERL" $R/nrpe-run.pl 60 "$T" "$H" "$T/probe" > "$T/probe.txt" 2> "$T/probe.err" || rc=$?
cat "$T/probe.txt" "$T/probe.err"
if [ "$rc" != 0 ]; then
  echo "FAIL: the probe ended with $rc. A line \"probe: FAIL\" above says which assumption of the recipe or of hpux.patch is wrong on this host."
  exit 1
fi
eq "$(tail -n 1 "$T/probe.txt")" "probe: done" "the last line of the probe"
eq "$(grep -c '^probe: FAIL' "$T/probe.txt" || true)" "0" "FAIL lines of the probe"
# With the flags hpux.patch gives the daemon's handlers select() comes
# back. With the flags of the release it is started again on this host
# (queue job 293 stopped there, the daemon still listening 30 seconds
# after SIGTERM); a host that answers "interrupted" there too does not
# need that hunk and is not harmed by it, so either answer passes and the
# log shows which one it was.
has "$T/probe.txt" '^probe: select() on a listening socket, handler with SA_NODEFER: interrupted (EINTR)$' "the probe's line about select() under the handler flags of hpux.patch"
grep -E -e '^probe: select\(\) on a listening socket, handler with SA_NODEFER \| SA_RESTART: (interrupted \(EINTR\)|started again, still waiting after 3 s)$' "$T/probe.txt" || {
  echo "FAIL: the probe has no line about select() under the handler flags of the release"
  exit 1
}
has "$T/probe.txt" '^probe: OpenSSL 3\.5\.10 ' "the OpenSSL the probe is linked with"

# 4. prngd as the user bin. The daemon of part 6 runs as bin, and each of
# its connections takes a seed in a process of its own; an account that
# cannot connect to the socket has no TLS. The count costs nothing. The
# script is copied first: bin need not be able to read /sd/xfer.
cp /sd/xfer/tools/egd-level.pl "$T/egd-level-copy.pl"
chmod 644 "$T/egd-level-copy.pl"
# First that bin can read a file of the scratch directory at all: the
# daemons of the test read their configuration and the stand-in plugins
# from there as bin.
rc=0
"$PERL" $R/nrpe-run.pl 30 "$T" "$D" RUN_USER=bin /usr/bin/cat "$T/egd-level-copy.pl" > "$T/egd-as-bin.txt" 2>&1 || rc=$?
if [ "$rc" != 0 ] || ! cmp "$T/egd-level-copy.pl" "$T/egd-as-bin.txt"; then
  cat "$T/egd-as-bin.txt"
  ls -ld /build /build/tmp "$T" || true
  echo "FAIL: the user bin cannot read a file in $T (exit $rc). The smoke test runs the daemon as bin with its configuration and its plugins in that directory."
  exit 1
fi
rc=0
"$PERL" $R/nrpe-run.pl 30 "$T" "$D" RUN_USER=bin "$PERL" "$T/egd-level-copy.pl" /var/run/egd-pool > "$T/egd-as-bin.txt" 2>&1 || rc=$?
cat "$T/egd-as-bin.txt"
if [ "$rc" != 0 ]; then
  ls -ld /var/run /var/run/egd-pool || true
  echo "FAIL: the user bin cannot ask prngd on /var/run/egd-pool (exit $rc). nrpe does not serve as root, so on this host no account but root could seed OpenSSL and the daemon would have no SSL/TLS. Either prngd's socket is opened to the account the daemon runs as, or the depot is built for use with -n only."
  exit 1
fi
has "$T/egd-as-bin.txt" '^/var/run/egd-pool: [0-9][0-9]* bits counted$' "the count prngd gives the user bin"

# configure. The directories are named one by one; they reach the sample
# configuration and nothing in the two programs. No --enable-command-args
# and no --enable-bash-command-substitution, and no --disable form of them
# either (decision 1). The cache variables: no -lnsl, -lsocket or
# -liberty (getaddrinfo() and the rest are in libc, getopt_long() is in
# OWNLIBS), no rpath, and the C99 vsnprintf that the probe has just shown
# under the same forced header (configure's own test of it calls the
# functions without a declaration). AWK: gawk for config.status.
echo "== configure: $(date)"
cd "$SRC"
CC="$CC" AWK="$GAWK" LDFLAGS= \
  CFLAGS="-O2 $INC" CPPFLAGS="$INC" LIBS="$OWNLIBS" \
  /usr/bin/sh ./configure --prefix=/opt/nrpe --exec-prefix=/opt/nrpe \
  --bindir=/opt/nrpe/bin --sbindir=/opt/nrpe/sbin \
  --libexecdir=/opt/nrpe/libexec --sysconfdir=/opt/nrpe/etc \
  --localstatedir=/var --datarootdir=/opt/nrpe/share \
  --with-pkgsysconfdir=/opt/nrpe/etc --with-pluginsdir=/opt/nrpe/libexec \
  --with-piddir=/var/run --with-logdir=/var/adm \
  --with-init-type=unknown --with-inetd-type=inetd \
  --with-ssl-inc="$K/ssl/include" --with-ssl-lib="$K/ssl/lib" \
  --disable-tcpd \
  --with-nrpe-user=nagios --with-nrpe-group=nagios --with-nrpe-port=5666 \
  ac_cv_HAVE_C99_VSNPRINTF=yes ax_cv_check_ldflags___Wl__rpath__=no \
  ac_cv_lib_nsl_main=no ac_cv_lib_socket_socket=no ac_cv_lib_wrap_main=no \
  ac_cv_lib_iberty_getopt_long=no > configure.out 2>&1 \
  || { tail -n 40 configure.out; echo "FAIL: configure (the whole output is $SRC/configure.out, and config.log beside it)"; exit 1; }
tail -n 30 configure.out
grep -E 'ssl|SSL|Kerberos|getopt|snprintf|seteuid|sockaddr_storage|socklen|tcpd|wrap' configure.out || true

# What configure made of it.
CH=include/config.h
if [ ! -f "$CH" ] || [ ! -f src/Makefile ] || [ ! -f sample-config/nrpe.cfg ] || [ ! -f include/common.h ]; then
  echo "FAIL: configure left no $CH, src/Makefile, include/common.h or sample-config/nrpe.cfg"
  exit 1
fi
grep -E '^#define (HAVE_[A-Z0-9_]*|USE_SSL_DH|AUTO_SSL_DH|ENABLE_[A-Z_]*|SETEUID|SOCKET_SIZE_TYPE|socklen_t|u_int32_t|int32_t|NRPE_LOG_FACILITY|DEFAULT_SERVER_PORT)' "$CH" || true
# HAVE_SIGACTION: with signal() in its place the handler of a command's
# time limit would be interrupted by its own kill(0, SIGTERM).
for d in HAVE_SSL USE_SSL_DH AUTO_SSL_DH HAVE_GETOPT_H HAVE_GETOPT_LONG \
    HAVE_STRUCT_SOCKADDR_STORAGE HAVE_SIGACTION HAVE_INITGROUPS \
    HAVE_C99_VSNPRINTF; do
  eq "$(grep -c "^#define $d 1\$" "$CH" || true)" "1" "\"#define $d 1\" lines in $CH"
done
# HAVE_SNPRINTF and HAVE_VSNPRINTF are in config.h.in and nothing defines
# them, on any host: configure.ac asks with AC_CHECK_FUNC and no define
# (lines 197 and 198; the line that had one, 231, is commented out), and
# the configure script does not hold either name. The first run of this
# recipe (queue job 291) wanted both defined and stopped here. Without
# them src/snprintf.c compiles its own smb_vsnprintf() and smb_snprintf()
# and its vasprintf() calls the first; every other file gets snprintf()
# and vsnprintf() from tools/hpuxc99.c through the forced header.
for d in HAVE_SNPRINTF HAVE_VSNPRINTF; do
  eq "$(grep -c "^#define $d" "$CH" || true)" "0" "\"#define $d\" lines in $CH"
done
eq "$(grep -c -E 'HAVE_SNPRINTF|HAVE_VSNPRINTF' configure || true)" "0" "lines of configure that name HAVE_SNPRINTF or HAVE_VSNPRINTF"
for d in ENABLE_COMMAND_ARGUMENTS ENABLE_BASH_COMMAND_SUBSTITUTION \
    HAVE_LIBWRAP HAVE_KRB5_H HAVE_ASPRINTF HAVE_VASPRINTF; do
  eq "$(grep -c "^#define $d" "$CH" || true)" "0" "\"#define $d\" lines in $CH"
done
# seteuid() where libc has it, setresuid() where not (the probe has called
# setresuid() the way this macro does).
grep '^#define SETEUID(id) ' "$CH" || true
eq "$(grep -c '^#define SETEUID(id) set[a-z]*uid(' "$CH" || true)" "1" "\"#define SETEUID(id)\" lines in $CH"
if [ -f include/dh.h ]; then
  echo "FAIL: configure wrote include/dh.h: Diffie-Hellman parameters were generated at build time"
  exit 1
fi
# README.hpux gives the PATH a command gets as the one written in
# clean_environ() (src/utils.c). That holds only without <paths.h>: with
# it the daemon takes _PATH_STDPATH of the host.
eq "$(grep -c '^#define HAVE_PATHS_H' "$CH" || true)" "0" "\"#define HAVE_PATHS_H\" lines in $CH (README.hpux names the PATH of the branch without it)"
grep -E '^(CC|CFLAGS|LDFLAGS|SOCKETLIBS|LIBWRAPLIBS|OTHERLIBS|SNPRINTF_O|SSLBIN|SSL_DH_HEADER|SSL_OBJS)=' src/Makefile > "$T/flags.txt" || true
cat "$T/flags.txt"
has "$T/flags.txt" '^SNPRINTF_O=snprintf\.o$' "upstream's snprintf.c for asprintf() and vasprintf(), in src/Makefile"
has "$T/flags.txt" '^SSL_OBJS=nrpe-ssl\.o$' "the SSL object in src/Makefile"
for v in SOCKETLIBS LIBWRAPLIBS OTHERLIBS SSL_DH_HEADER; do
  eq "$(grep -c "^$v= *\$" "$T/flags.txt" || true)" "1" "the line \"$v=\" with nothing after it in src/Makefile"
done
has "$T/flags.txt" "^CFLAGS=.* -include $C99/hpuxc99.h -include $K/hpux-setenv.h " "the two forced headers in CFLAGS of src/Makefile"
has "$T/flags.txt" "^CFLAGS=.* -I$K/ssl/include" "the headers of the static OpenSSL in CFLAGS of src/Makefile"
hasnot "$T/flags.txt" 'rpath' "an rpath in src/Makefile"
hasnot "$T/flags.txt" 'allowdups' "+allowdups in src/Makefile"
hasnot "$T/flags.txt" '/usr/include' "a directory of system headers in src/Makefile"
# LDFLAGS as configure left it (it holds LIBS as well): the three files it
# was given, the directory of the two archives, and -lssl -lcrypto.
# Anything else is something the recipe did not name.
LDLINE=$(sed -n 's/^LDFLAGS=//p' "$T/flags.txt")
for w in "-L$K/ssl/lib" -lssl -lcrypto $OWNLIBS; do
  case " $LDLINE " in
    *" $w "*) ;;
    *) echo "FAIL: LDFLAGS of src/Makefile is [$LDLINE], without $w"; exit 1 ;;
  esac
done
for w in $LDLINE; do
  case "$w" in
    "-L$K/ssl/lib"|-lssl|-lcrypto|"$K/getopt/libhpuxgetopt.a"|"$C99/libhpuxc99.a"|"$K/hpux-setenv.o") ;;
    *) echo "FAIL: configure put [$w] into LDFLAGS of src/Makefile, which the recipe did not name (the whole line: $LDLINE)"; exit 1 ;;
  esac
done
# The sample configuration: the values README.hpux talks about.
SAMPLE=sample-config/nrpe.cfg
has "$SAMPLE" '^pid_file=/var/run/nrpe\.pid$' "pid_file in the sample configuration"
has "$SAMPLE" '^server_port=5666$' "server_port in the sample configuration"
has "$SAMPLE" '^nrpe_user=nagios$' "nrpe_user in the sample configuration"
has "$SAMPLE" '^nrpe_group=nagios$' "nrpe_group in the sample configuration"
has "$SAMPLE" '^dont_blame_nrpe=0$' "dont_blame_nrpe in the sample configuration"
has "$SAMPLE" '^allow_bash_command_substitution=0$' "allow_bash_command_substitution in the sample configuration"
has "$SAMPLE" '^allowed_hosts=127\.0\.0\.1,::1$' "allowed_hosts in the sample configuration"
has "$SAMPLE" '^#log_file=/var/adm/nrpe\.log$' "the log_file comment in the sample configuration"
hasf "$SAMPLE" 'command[check_users]=/opt/nrpe/libexec/check_users -w 5 -c 10' "a command of the sample configuration with the plugin directory"
eq "$(grep -c '@[a-z_]*@' "$SAMPLE" || true)" "0" "names configure did not fill in, in the sample configuration"

# The two programs only: "make all" at the top is this and a page of text.
echo "== make: $(date)"
"$MAKE" -j1 -C src nrpe check_nrpe > make.out 2>&1 \
  || { tail -n 40 make.out; echo "FAIL: make (the whole output is $SRC/make.out)"; exit 1; }
echo "== make done: $(date)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
grep 'warning:' make.out || true
sh /sd/xfer/tools/make-implicit.sh make.out || {
  echo "FAIL: the compile calls a function with a 64-bit argument or result without a declaration"
  exit 1
}
if [ -f include/dh.h ]; then
  echo "FAIL: make wrote include/dh.h: Diffie-Hellman parameters were generated at build time"
  exit 1
fi
# src/Makefile: three objects (utils.o, nrpe-ssl.o, snprintf.o) and two
# link lines that compile nrpe.c, acl.c and check_nrpe.c on the way. Those
# three sources leave no object for tools/depot-printf.sh to look at, so
# here: every line that starts the compiler has the forced header.
grep -e "^$CC " make.out > "$T/cc-lines.txt" || true
eq "$(wc -l < "$T/cc-lines.txt" | tr -d ' ')" "5" "lines of make.out that start the compiler (three objects, two programs)"
eq "$(grep -c -e " -include $C99/hpuxc99.h -include $K/hpux-setenv.h " "$T/cc-lines.txt" || true)" "5" "compiler lines of make.out with the two forced headers"
eq "$(grep -c -e ' -o nrpe .* -lssl -lcrypto .*snprintf\.o' "$T/cc-lines.txt" || true)" "1" "the link line of nrpe in make.out"
eq "$(grep -c -e ' -o check_nrpe .* -lssl -lcrypto .*snprintf\.o' "$T/cc-lines.txt" || true)" "1" "the link line of check_nrpe in make.out"
for b in nrpe check_nrpe; do
  if [ ! -x "src/$b" ]; then
    echo "FAIL: make left no program $SRC/src/$b"
    tail -n 40 make.out
    exit 1
  fi
  /usr/ccs/bin/nm "src/$b" > "$T/nm.txt" 2> "$T/nm.err" || { cat "$T/nm.err"; echo "FAIL: nm of src/$b"; exit 1; }
  for s in hpux_vsnprintf getopt_long vasprintf SSL_CTX_new RAND_bytes; do
    if ! grep "$s" "$T/nm.txt" > /dev/null; then
      echo "FAIL: nm finds no $s in src/$b (tools/hpuxc99.c, tools/hpux-getopt.c, src/snprintf.c and the two archives of OpenSSL are all linked in)"
      exit 1
    fi
  done
  for s in hosts_access hosts_ctl; do
    if grep "$s" "$T/nm.txt" > /dev/null; then
      grep "$s" "$T/nm.txt"
      echo "FAIL: src/$b refers to $s of the TCP wrappers library"
      exit 1
    fi
  done
  # The libraries it loads (a line of odump's list ends with the path):
  # files of /usr/lib, and neither OpenSSL nor libnsl among them.
  # tools/depot-deps.sh looks at the same again before packaging.
  /usr/ccs/bin/odump -sllibloadlist "src/$b" | grep -E '^ +[1-9][0-9]* ' > "$T/loadlist.txt" || true
  cat "$T/loadlist.txt"
  if [ ! -s "$T/loadlist.txt" ]; then
    echo "FAIL: odump lists no library for src/$b"
    exit 1
  fi
  eq "$(grep -v -c -E '/usr/lib/[^/]*$' "$T/loadlist.txt" || true)" "0" "libraries in the load list of $b that are not files of /usr/lib"
  eq "$(grep -c -E 'libssl|libcrypto|libnsl|libwrap' "$T/loadlist.txt" || true)" "0" "OpenSSL, libnsl or libwrap in the load list of $b"
done
/usr/ccs/bin/nm src/nrpe > "$T/nm.txt" 2> "$T/nm.err" || { cat "$T/nm.err"; echo "FAIL: nm of src/nrpe"; exit 1; }
for s in unsetenv SSL_CTX_ctrl; do
  if ! grep "$s" "$T/nm.txt" > /dev/null; then
    echo "FAIL: nm finds no $s in src/nrpe (setenv.c, and SSL_CTX_set_dh_auto(), which is SSL_CTX_ctrl())"
    exit 1
  fi
done

# "make install" is not run (decision 8): the two programs, the sample and
# the documents are copied by name.
echo "== stage: $(date)"
umask 022
mkdir -p "$P/bin" "$P/sbin" "$P/share/doc/nrpe"
cp src/nrpe "$P/sbin/nrpe"
cp src/check_nrpe "$P/bin/check_nrpe"
cp README.md README.SSL.md SECURITY.md LEGAL LICENSE.md CHANGELOG.md THANKS "$P/share/doc/nrpe/"
cp docs/NRPE.pdf "$P/share/doc/nrpe/NRPE.pdf"
cp "$SAMPLE" "$P/share/doc/nrpe/nrpe.cfg.sample"
cat > "$P/share/doc/nrpe/README.hpux" << EOF
NRPE ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

  /opt/nrpe/sbin/nrpe         the daemon
  /opt/nrpe/bin/check_nrpe    the client; /usr/local/bin/check_nrpe is a
                              link to it
  /opt/nrpe/share/doc/nrpe    this file, the licence (LICENSE.md, LEGAL),
                              README.md, README.SSL.md, SECURITY.md,
                              CHANGELOG.md, THANKS, NRPE.pdf, and
                              nrpe.cfg.sample

Built with GCC 9.5.0. ${OV} is linked in, so
the two programs load only libraries of /usr/lib. The release has no
manual pages: "nrpe -h", "check_nrpe -h" and NRPE.pdf are the reference.

The depot installs the files above and makes the one link. It starts
nothing and changes nothing else on the system. What is left to the owner
of the host:

1. A configuration file. None is installed, and nrpe has no default place
   compiled in: without -c it reads "nrpe.cfg" in the directory it is
   started from. Copy nrpe.cfg.sample to /opt/nrpe/etc/nrpe.cfg (the
   directory does not exist yet) and go through it. For this system:

   address_family=4      HP-UX 11.11 has no IPv6 here. Without the line
                         the daemon logs one "socket:" error at its start
                         and then listens on IPv4 all the same.
   allowed_hosts=        the addresses of the monitoring servers, in
                         digits. Take "::1" out. A name in this list is
                         looked up again at every connection.
   nrpe_user, nrpe_group see 2.
   pid_file=/var/run/nrpe.pid
                         written by root before the daemon changes user.
   log_file=             the daemon logs through syslog (facility daemon)
                         unless this names a file and disable_syslog=1 is
                         set. It opens the file before it changes user.
   command[name]=        the checks. This depot ships no plugin; the
                         sample names /opt/nrpe/libexec, which does not
                         exist either. Give full paths: a command runs
                         through /usr/bin/sh with
                         PATH=/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin
                         and an environment that is otherwise empty (see
                         keep_env_vars).

2. An account. nrpe does not serve as root: started as root it changes to
   nrpe_user and nrpe_group, and it ends with "NRPE daemon cannot be run
   as user/group root!" when that leaves it root (an account that does
   not exist, for example). The depot makes no user and no group. The
   sample names nagios/nagios; an account of its own with no login shell
   and no password is the choice to make, for example
       groupadd nagios
       useradd -g nagios -d /opt/nrpe -s /usr/bin/false nagios
   Do not use bin: it owns the files of this depot and of the system.
   Every command[] line runs as that account; a check that needs more
   needs its own arrangement.

3. The port. /etc/services has no entry; nrpe does not need one, a line
       nrpe    5666/tcp    # Nagios Remote Plugin Executor
   is for netstat and for inetd.

4. A start at boot. Either a script in /sbin/init.d (copy
   /sbin/init.d/template; links in /sbin/rc2.d and /sbin/rc1.d, a switch
   in /etc/rc.config.d/nrpe) whose start is
       /opt/nrpe/sbin/nrpe -c /opt/nrpe/etc/nrpe.cfg -d
   and whose stop sends SIGTERM to the process named in the pid file
   (SIGHUP makes the daemon read its configuration again; see the note
   on -n below), or a line in
   /etc/inetd.conf, with the entry of 3 and "inetd -c" afterwards:
       nrpe stream tcp nowait nagios /opt/nrpe/sbin/nrpe nrpe -c /opt/nrpe/etc/nrpe.cfg -i
   Under inetd the settings server_port, server_address, nrpe_user,
   nrpe_group and allowed_hosts are not used: inetd names the port and
   the account, and nrpe checks the address of a client only in the
   daemon. Name the monitoring servers in /var/adm/inetd.sec instead
       nrpe allow 192.0.2.10
   (inetd.sec(4)). Every connection is a new process.

What this build is and is not

- Command arguments (check_nrpe -a, dont_blame_nrpe) and bash command
  substitution are not compiled in. The daemon logs a request that
  carries arguments ("Error: Request contained command arguments!") and
  closes the connection without an answer; check_nrpe then reports that
  it could not connect. Write a command[] line for each check.
- TCP wrappers are not compiled in (the system has none). allowed_hosts
  is the access list; "nrpe -h" prints upstream's warning about it.
- SSL/TLS is on unless both sides are given -n. Without a certificate
  (ssl_cert_file, ssl_privatekey_file, ssl_cacert_file: README.SSL.md) the
  daemon and check_nrpe agree on an anonymous cipher suite of TLS 1.2: the
  traffic is encrypted, and neither side knows who the other is. The depot
  ships no key and no certificate.
- OpenSSL takes its random seed from prngd (/var/run/egd-pool); the
  system has no /dev/urandom. The daemon takes one seed at its start and
  one more in the process of every connection with SSL/TLS, about 350
  bits each, and check_nrpe one at every run. The account of 2 has to be
  able to connect to that socket. prngd hands out nothing once its count
  is at zero, and the sshd of this system then refuses logins: with many
  checks a minute, watch the count, or run without SSL/TLS (-n) on a
  network where that is acceptable. A run with -n takes nothing from
  prngd.
- A daemon that is to serve without SSL/TLS needs ssl_enabled=0 in its
  configuration file, not only the option -n. At SIGHUP the daemon sets
  every setting back to its default and reads the file again, but not its
  options: started with -n alone it expects SSL/TLS after the first
  SIGHUP and no longer answers check_nrpe -n. This is the release's
  behaviour on every system.
- On HP-UX the release's daemon would notice SIGTERM and SIGHUP only at
  its next connection (select() on its sockets is started again after
  the signal handler). This build sets the handlers so that it notices
  them at once.
- Addresses in digits are not looked up anywhere. A host name given to
  check_nrpe -H, to server_address or to allowed_hosts is, through
  /etc/nsswitch.conf.
- check_nrpe writes its own messages to syslog; -D switches that off and
  -g names a file. On a Nagios server upstream installs check_nrpe into
  the plugin directory; link or copy /opt/nrpe/bin/check_nrpe there.

Tested in the build, on 127.0.0.1 with stand-in plugins: the version
answer, the text and exit status of checks that end with 0, 1 and 2, an
output of several lines and more than 1024 bytes (carried whole by the
version 4 packet, which is the default; cut to 1023 bytes with -2), a
check that outlives command_timeout, an undefined command, a request with
arguments, a client that is not in allowed_hosts, the daemon started as
root that changes to another user, and one check over TLS. The package's
own test suite was not run.
EOF
chmod 755 "$P/sbin/nrpe" "$P/bin/check_nrpe"
for f in README.md README.SSL.md SECURITY.md LEGAL LICENSE.md CHANGELOG.md THANKS \
    NRPE.pdf nrpe.cfg.sample README.hpux; do
  chmod 644 "$P/share/doc/nrpe/$f"
done
cd "$T"
cmp "$SRC/LICENSE.md" "$P/share/doc/nrpe/LICENSE.md" ||
  { echo "FAIL: the staged LICENSE.md is not the one of the release"; exit 1; }
cmp "$SRC/docs/NRPE.pdf" "$P/share/doc/nrpe/NRPE.pdf" ||
  { echo "FAIL: the staged NRPE.pdf is not the one of the release"; exit 1; }
hasf "$P/share/doc/nrpe/README.hpux" "$OV is linked in" "the OpenSSL release in README.hpux"
# Nothing but these twelve files: no configuration in effect, no etc, no
# plugin, no key, no certificate, no uninstall script. And no setuid or
# setgid bit anywhere.
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > staged.txt
cat staged.txt
eq "$(tr '\n' ' ' < staged.txt)" "bin/check_nrpe sbin/nrpe share/doc/nrpe/CHANGELOG.md share/doc/nrpe/LEGAL share/doc/nrpe/LICENSE.md share/doc/nrpe/NRPE.pdf share/doc/nrpe/README.SSL.md share/doc/nrpe/README.hpux share/doc/nrpe/README.md share/doc/nrpe/SECURITY.md share/doc/nrpe/THANKS share/doc/nrpe/nrpe.cfg.sample " "the files of the staged tree"
eq "$(find "$STAGE" -type d -print | wc -l | tr -d ' ')" "8" "directories of the staged tree (opt, opt/nrpe, bin, sbin, share, doc, doc/nrpe and the top)"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "things in the staged tree that are neither file nor directory"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"
eq "$(grep -c -E '\.(pem|key|crt)$' staged.txt || true)" "0" "keys or certificates in the staged tree"
ls -l "$P/sbin/nrpe" "$P/bin/check_nrpe"

# ---------------------------------------------------------------------------
# The smoke test. Everything in it is on 127.0.0.1 and nothing leaves the
# box: the daemons have server_address=127.0.0.1 and address_family=4,
# check_nrpe is given -4 -H 127.0.0.1, and hpux.patch resolves an address
# in digits without a name service. 192.0.2.1 is only a line of a
# configuration. Every daemon names its configuration with -c, logs to a
# file of the scratch directory and not to syslog, keeps its pid file
# there, stays in the directory it is started from (-C) and in the
# foreground (-f). Every check_nrpe has -D (no syslog). Every program goes
# through run.pl: an environment made from nothing, HOME in the scratch
# directory, a time limit. The daemons are started with RUN_EXEC, so the
# process id the shell has is the daemon's own; each is stopped by that id
# before the next is started, and ends by SIGALRM when nobody stops it.
# The plugins are stand-ins the test writes; the daemon runs them as bin.
#
# OpenSSL's random generator is started three times, all in part 6 (the
# limit is five), after prngd counts 8,192 bits:
#   R1  the daemon with SSL/TLS at its start (SSL_CTX_new)
#   R2  the process that daemon forks for the one connection
#   R3  the one check_nrpe without -n
# No other run reaches OpenSSL: init_ssl() and setup_ssl() return at once
# under -n, hpux.patch asks RAND_bytes() only when SSL is in use, and -V
# and -h end in usage().
# ---------------------------------------------------------------------------
echo "== smoke test: $(date)"
N="$P/sbin/nrpe"
X="$P/bin/check_nrpe"
DLOG=
CNENV=

# cn <status> <what> <argument>...: one check_nrpe run through run.pl, 90
# seconds at most. Standard output goes to out.txt and standard error to
# err.txt, and the exit status has to be <status>. CNENV is empty, or one
# NAME=value word for run.pl (part 6).
cn() {
  want=$1
  what=$2
  shift 2
  rc=0
  "$PERL" $R/nrpe-run.pl 90 "$T" "$H" $CNENV "$X" -D "$@" > out.txt 2> err.txt || rc=$?
  if [ "$rc" != "$want" ]; then
    echo "--- standard output:"
    cat out.txt
    echo "--- standard error:"
    cat err.txt
    if [ -n "$DLOG" ] && [ -f "$DLOG" ]; then
      echo "--- the daemon's log:"
      cat "$DLOG" || true
    fi
    echo "SMOKE FAIL: $what: check_nrpe ended with $rc, want $want"
    exit 1
  fi
}
# answer <text> <what>: the run before printed that one line and nothing on
# standard error.
answer() {
  cat out.txt
  eq "$(cat out.txt)" "$1" "$2"
  eq "$(wc -l < out.txt | tr -d ' ')" "1" "lines check_nrpe printed ($2)"
  eq "$(wc -c < err.txt | tr -d ' ')" "0" "bytes check_nrpe wrote to standard error ($2)"
}
# mkcfg <file> <log> <pid file> <port> <allowed_hosts> <command_timeout>:
# a configuration of the test. disable_syslog and log_file come first
# (decision 4). No name in it holds the word that read_config_file() takes
# for its debug setting wherever it stands in a line.
mkcfg() {
  cat > "$1" << EOF
disable_syslog=1
log_file=$2
pid_file=$3
server_address=127.0.0.1
server_port=$4
address_family=4
nrpe_user=bin
nrpe_group=bin
allowed_hosts=$5
dont_blame_nrpe=0
allow_bash_command_substitution=0
command_timeout=$6
connection_timeout=120
keep_env_vars=HOME,TMPDIR,LC_ALL
command[check_ok]=/usr/bin/sh $T/plugin-ok-with-perfdata.sh
command[check_warning]=/usr/bin/sh $T/plugin-warning-state.sh
command[check_critical]=/usr/bin/sh $T/plugin-critical-state.sh
command[check_long]=/usr/bin/sh $T/plugin-long-output.sh
command[check_sleeper]=/usr/bin/sh $T/plugin-sleeps-too-long.sh
command[check_who]=/usr/bin/id
EOF
}
# logline <file> <pattern after the time stamp> <what>: a line of the
# daemon's log file, as logit() in src/utils.c writes it: "[<seconds>]
# <priority> <text>", the priority one of " ERROR", "  WARN", "NOTICE",
# "  INFO".
logline() {
  has "$1" "^\[[0-9]*\] $2\$" "$3"
}

# 0. run.pl itself. A program started through it finds HOME and TMPDIR in
# the scratch directory, the words given to run.pl, and none of the names
# OpenSSL reads that the caller had set; it gets the file as standard
# input; its exit status comes back; a program that outlives the limit is
# stopped and reported with 124; RUN_USER makes it the user bin; and with
# RUN_EXEC it is the leader of its own process group and ends by SIGALRM.
echo "standard input of part 0" > stdin-of-part-zero.txt
rc=0
/usr/bin/env RANDFILE=/nonexistent/rnd OPENSSL_CONF=/nonexistent/openssl.cnf \
  SSL_CERT_FILE=/nonexistent/cert SSL_CERT_DIR=/nonexistent/certs \
  USER=nobody LOGNAME=nobody NRPE_MULTILINESUPPORT=0 \
  "$PERL" $R/nrpe-run.pl 30 "$T" "$H" TZ=EST5EDT "RUN_STDIN=$T/stdin-of-part-zero.txt" /usr/bin/env > env.txt 2> env.err || rc=$?
cat env.txt env.err
eq "$rc" "0" "exit status of env under run.pl"
hasf env.txt "HOME=$H" "HOME under run.pl"
hasf env.txt "TMPDIR=$H" "TMPDIR under run.pl"
has env.txt '^TZ=EST5EDT$' "a word given to run.pl in the environment"
has env.txt '^LC_ALL=C$' "LC_ALL under run.pl"
names=$(sed 's/=.*//' env.txt | LC_ALL=C sort)
names=$(echo $names)
eq "$names" "HOME LC_ALL PATH TMPDIR TZ" "the names of the environment under run.pl"
rc=0
"$PERL" $R/nrpe-run.pl 30 "$T" "$H" "RUN_STDIN=$T/stdin-of-part-zero.txt" /usr/bin/cat > out.txt 2> err.txt || rc=$?
eq "$rc" "0" "exit status of cat under run.pl"
cmp stdin-of-part-zero.txt out.txt || { echo "SMOKE FAIL: cat under run.pl did not read the file given as RUN_STDIN"; exit 1; }
rc=0
"$PERL" $R/nrpe-run.pl 30 "$T" "$H" /usr/bin/sh -c 'exit 78' > out.txt 2> err.txt || rc=$?
eq "$rc" "78" "an exit status passed on by run.pl"
rc=0
"$PERL" $R/nrpe-run.pl 2 "$T" "$H" /usr/bin/sleep 30 > out.txt 2> err.txt || rc=$?
cat err.txt
eq "$rc" "124" "exit status of run.pl for a program that outlives its limit"
has err.txt '^run\.pl: stopped after time (limit 2 s): /usr/bin/sleep 30$' "run.pl's line for a program it stopped"
rc=0
"$PERL" $R/nrpe-run.pl 30 "$T" "$D" RUN_USER=bin /usr/bin/id > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
eq "$rc" "0" "exit status of id under run.pl as bin"
has out.txt '^uid=[0-9]*(bin) gid=[0-9]*(bin)' "the user and group of a program run with RUN_USER=bin"
hasnot out.txt 'uid=0' "root as a user id of a program run with RUN_USER=bin"
rc=0
"$PERL" $R/nrpe-run.pl 30 "$T" "$H" RUN_EXEC=1 "$PERL" -e 'print((getpgrp() == $$) ? "leader\n" : "member\n")' > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
eq "$rc" "0" "exit status of a program run with RUN_EXEC"
eq "$(cat out.txt)" "leader" "the process group of a program run with RUN_EXEC"
# perl's select() does not touch the timer; with no handler SIGALRM ends
# the process, and the shell reports a status that is not 0.
rc=0
"$PERL" $R/nrpe-run.pl 2 "$T" "$H" RUN_EXEC=1 "$PERL" -e 'select(undef, undef, undef, 30); exit 0' > out.txt 2> err.txt || rc=$?
echo "a program run with RUN_EXEC and a limit of 2 seconds ended with status $rc"
if [ "$rc" = 0 ]; then
  echo "SMOKE FAIL: the alarm run.pl sets with RUN_EXEC did not end a program that waits 30 seconds: a daemon of the test would have no time limit of its own"
  exit 1
fi

# 1. What the two programs say about themselves. usage() ends with 3
# (STATE_UNKNOWN) in both, before a configuration is read or a connection
# made. -h prints what was compiled in: SSL/TLS, no TCP wrappers, and no
# warning about command arguments. The configuration of the first daemon
# (part 3) is written here already, so that these runs have the options of
# every other run.
pickport 15666
P1=$PORT
mkcfg "$T/nrpe-first-daemon.cfg" "$D/first-daemon.log" "$D/first-daemon.pid" "$P1" 127.0.0.1 5
# The first daemon is sent SIGHUP (3g). The release's reset_config() then
# sets use_ssl back to TRUE and reads the file again but not the options,
# so a daemon that has -n only as an option expects SSL/TLS from there on:
# queue job 295 showed it, the daemon logging "Limiting SSL/TLS version"
# after SIGHUP and refusing the request of check_nrpe -n. The setting in
# the file keeps it without SSL, and without a seed from prngd.
echo "ssl_enabled=0" >> "$T/nrpe-first-daemon.cfg"
rc=0
"$PERL" $R/nrpe-run.pl 60 "$T" "$H" "$N" -c "$T/nrpe-first-daemon.cfg" -n -f -C -V > version.txt 2> version.err || rc=$?
cat version.txt version.err
eq "$rc" "3" "exit status of nrpe -V"
has version.txt '^NRPE - Nagios Remote Plugin Executor$' "the name in nrpe -V"
has version.txt "^Version: $VER\$" "the version in nrpe -V"
rc=0
"$PERL" $R/nrpe-run.pl 60 "$T" "$H" "$N" -c "$T/nrpe-first-daemon.cfg" -n -f -C -h > version.txt 2> version.err || rc=$?
eq "$rc" "3" "exit status of nrpe -h"
has version.txt '^SSL/TLS Available, OpenSSL 0\.9\.6 or higher required$' "SSL/TLS in nrpe -h"
hasf version.txt 'TCP WRAPPERS ARE NOT AVAILABLE' "the line about TCP wrappers in nrpe -h"
hasnot version.txt 'TCP Wrappers Available' "TCP wrappers in nrpe -h"
hasnot version.txt 'COMMAND ARGUMENTS ARE SUPPORTED' "command arguments in nrpe -h"
has version.txt '^   -f, --no-forking ' "the mode the test uses, in nrpe -h"
if [ -f "$D/first-daemon.log" ] || [ -f "$D/first-daemon.pid" ]; then
  echo "SMOKE FAIL: nrpe -V or -h read the configuration and opened its log file or wrote its pid file"
  exit 1
fi
rc=0
"$PERL" $R/nrpe-run.pl 60 "$T" "$H" "$X" -D -n -4 -H 127.0.0.1 -p "$P1" -t 20 -V > version.txt 2> version.err || rc=$?
cat version.txt version.err
eq "$rc" "3" "exit status of check_nrpe -V"
has version.txt '^NRPE Plugin for Nagios$' "the name in check_nrpe -V"
has version.txt "^Version: $VER\$" "the version in check_nrpe -V"
rc=0
"$PERL" $R/nrpe-run.pl 60 "$T" "$H" "$X" -D -n -4 -H 127.0.0.1 -p "$P1" -t 20 -h > version.txt 2> version.err || rc=$?
eq "$rc" "3" "exit status of check_nrpe -h"
has version.txt '^SSL/TLS Available: OpenSSL 0\.9\.6 or higher required$' "SSL/TLS in check_nrpe -h"
has version.txt '^ -D, ' "the option that switches syslog off, in check_nrpe -h"

# 2. The stand-in plugins. One line with performance data and exit 0, a
# warning (1), a critical (2), thirty lines that come to more than 1024
# bytes, and one that writes its process id and then sleeps for longer
# than any command_timeout of the test (and ends by itself after a
# minute when nothing ends it).
cat > plugin-ok-with-perfdata.sh << 'EOF'
#!/usr/bin/sh
echo "DISK OK - free space: / 3326 MB (56%) | /=2643MB;5948;5958;0;5968"
exit 0
EOF
cat > plugin-warning-state.sh << 'EOF'
#!/usr/bin/sh
echo "LOAD WARNING - load average: 5.04, 4.60, 4.10"
exit 1
EOF
cat > plugin-critical-state.sh << 'EOF'
#!/usr/bin/sh
echo "PROCS CRITICAL: 0 processes with command name example"
exit 2
EOF
cat > plugin-long-output.sh << 'EOF'
#!/usr/bin/sh
i=1
while [ $i -le 30 ]; do
  echo "LONG OK - line $i of 30: 0123456789 abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ 0123456789"
  i=$((i + 1))
done
exit 0
EOF
cat > plugin-sleeps-too-long.sh << EOF
#!/usr/bin/sh
echo \$\$ > $D/sleeping-plugin.pid
exec /usr/bin/sleep 60
EOF
chmod 755 plugin-ok-with-perfdata.sh plugin-warning-state.sh \
  plugin-critical-state.sh plugin-long-output.sh plugin-sleeps-too-long.sh
OKLINE="DISK OK - free space: / 3326 MB (56%) | /=2643MB;5948;5958;0;5968"
# What the long one prints, taken from the plugin itself, and what a
# version 2 packet holds of it: 1023 bytes (my_system_parent() reads 1024
# for such a request and ends them with a NUL), less a newline when that
# is the last of them (handle_connection() strips one).
rc=0
"$PERL" $R/nrpe-run.pl 30 "$T" "$D" RUN_USER=bin /usr/bin/sh "$T/plugin-long-output.sh" > long-output.want 2> err.txt || rc=$?
eq "$rc" "0" "exit status of the long plugin run by hand as bin"
eq "$(wc -l < long-output.want | tr -d ' ')" "30" "lines of the long plugin"
LONGSIZE=$(wc -c < long-output.want | tr -d ' ')
echo "the long plugin prints $LONGSIZE bytes"
if [ "$LONGSIZE" -le 1024 ] || [ "$LONGSIZE" -ge 65000 ]; then
  echo "SMOKE FAIL: the long plugin prints $LONGSIZE bytes; the check needs more than 1024 and less than the 64K of a version 4 packet"
  exit 1
fi
pl "$T/long-output.want" -e 'local $/; my $all = <STDIN>; my $cut = substr($all, 0, 1023); $cut =~ s/\n\z//; print $cut, "\n"' > long-output-v2.want ||
  { echo "SMOKE FAIL: perl did not write the first 1023 bytes of the long output to long-output-v2.want"; exit 1; }
eq "$(wc -c < long-output-v2.want | tr -d ' ')" "1024" "bytes of long-output-v2.want (1023 of the output and a newline)"

# 3. The first daemon: without SSL, as bin, command_timeout 5. Its
# configuration is the one written in part 1.
DLOG="$D/first-daemon.log"
"$PERL" $R/nrpe-run.pl 900 "$T" "$D" RUN_EXEC=1 RUN_USER=bin "$N" -c "$T/nrpe-first-daemon.cfg" -n -f -C > first-daemon.out 2>&1 &
BGD=$!
waitlisten $BGD "$P1" "the first daemon" first-daemon.out "$DLOG"
onlylocal "$P1" "the first daemon"
# -f does not fork and RUN_EXEC does not either: the pid file names the
# process the shell started.
eq "$(cat "$D/first-daemon.pid")" "$BGD" "the process id in the first daemon's pid file"

# 3a. No command named: check_nrpe asks for _NRPE_CHECK and the daemon
# answers with its version (handle_connection: "NRPE v%s").
cn 0 "the request without a command" -n -4 -H 127.0.0.1 -p "$P1" -t 20
answer "NRPE v$VER" "the daemon's answer to a request without a command"

# 3b. The text and the exit status of each stand-in, exactly.
cn 0 "check_ok" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_ok
answer "$OKLINE" "the output of the plugin that ends with 0"
cn 1 "check_warning" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_warning
answer "LOAD WARNING - load average: 5.04, 4.60, 4.10" "the output of the plugin that ends with 1"
cn 2 "check_critical" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_critical
answer "PROCS CRITICAL: 0 processes with command name example" "the output of the plugin that ends with 2"

# 3c. The long output, whole: check_nrpe sends a version 4 packet unless
# told otherwise, and the daemon answers in the version it was asked in,
# with up to 64K. With -2 the same check ends at 1023 bytes. A version 2
# packet is also what randomize_buffer() fills, in both programs: with -n
# from rand() seeded with the clock, since /dev/urandom is not there.
cn 0 "check_long" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_long
cmp long-output.want out.txt || {
  echo "SMOKE FAIL: the long output did not come back whole in a version 4 packet (cmp says where they differ)"
  exit 1
}
eq "$(wc -c < err.txt | tr -d ' ')" "0" "bytes check_nrpe wrote to standard error (the long output)"
cn 0 "check_long in a version 2 packet" -n -2 -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_long
cmp long-output-v2.want out.txt || {
  echo "SMOKE FAIL: with -2 the long output is not its first 1023 bytes (cmp says where they differ)"
  exit 1
}
cn 0 "check_ok in a version 2 packet" -n -2 -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_ok
answer "$OKLINE" "the output of the plugin that ends with 0, asked for with -2"

# 3d. The plugin that sleeps: after command_timeout the daemon's own
# message and status 3 (handle_connection: early_timeout), and the plugin
# is gone: my_system_sighandler() sends SIGTERM to its process group.
rc=0
"$PERL" $R/nrpe-run.pl 90 "$T" "$H" "$X" -D -n -4 -H 127.0.0.1 -p "$P1" -t 30 -c check_sleeper > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
if [ ! -s "$D/sleeping-plugin.pid" ]; then
  cat "$DLOG" || true
  echo "SMOKE FAIL: the sleeping plugin did not write its process id: the daemon did not start it"
  exit 1
fi
SLP=$(cat "$D/sleeping-plugin.pid")
case "$SLP" in
  ''|*[!0-9]*) echo "SMOKE FAIL: the sleeping plugin wrote [$SLP] as its process id"; exit 1 ;;
esac
BGP=$SLP
eq "$rc" "3" "exit status of check_nrpe for a command that ran into command_timeout"
answer "NRPE: Command timed out after 5 seconds" "the daemon's message for a command that ran into command_timeout"
n=0
while kill -0 "$BGP" 2> /dev/null && [ $n -lt 10 ]; do
  sleep 1
  n=$((n + 1))
done
if kill -0 "$BGP" 2> /dev/null; then
  echo "SMOKE FAIL: the sleeping plugin (process $BGP) is still running after the daemon reported its time limit"
  exit 1
fi
BGP=

# 3e. A command the configuration does not define.
cn 3 "an undefined command" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c no_such_command
answer "NRPE: Command 'no_such_command' not defined" "the daemon's answer for an undefined command"

# 3f. A request with arguments. The daemon gives no answer (decision 1);
# check_nrpe takes the closed connection for a daemon that does not know
# version 4 packets, asks once more in version 2, and reports that it
# could not connect, with 3. The text after the colon is whatever errno
# held. Two requests, so each of the two log lines twice.
cn 3 "a request with arguments" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_ok -a one two
cat out.txt err.txt
has out.txt '^CHECK_NRPE: Error - Could not connect to 127\.0\.0\.1: ' "check_nrpe's line for a request the daemon did not answer"
hasnot out.txt 'DISK OK' "the plugin's output for a request with arguments"
eq "$(grep -c '^\[[0-9]*\]  ERROR Error: Request contained command arguments!$' "$DLOG" || true)" "2" "log lines of the first daemon about command arguments"
eq "$(grep -c '^\[[0-9]*\]  ERROR Client request from 127\.0\.0\.1 was invalid, bailing out\.\.\.$' "$DLOG" || true)" "2" "log lines of the first daemon about an invalid request"
# The daemon serves on.
cn 0 "check_ok after the refused request" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_ok
answer "$OKLINE" "the output of the plugin after the refused request"

# 3g. SIGHUP: the daemon reads its configuration again (cleanup() and the
# loop around wait_for_connections() in src/nrpe.c), listens again and
# serves on. Like SIGTERM the signal only sets a flag that the loop reads
# when select() has returned, which is the hunk of hpux.patch in
# set_stdio_sigs(): up to 30 seconds for the second "Listening for
# connections" line.
kill -HUP $BGD
n=0
while [ "$(grep -c "^\[[0-9]*\]   INFO Listening for connections on port $P1\$" "$DLOG" || true)" != "2" ]; do
  if [ $n -ge 30 ]; then
    cat "$DLOG"
    echo "SMOKE FAIL: the first daemon (process $BGD) has not logged \"Listening for connections\" a second time 30 seconds after SIGHUP"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
logline "$DLOG" 'NOTICE Caught SIGHUP - restarting\.\.\.' "SIGHUP in the first daemon's log"
if ! kill -0 $BGD 2> /dev/null; then
  cat "$DLOG" first-daemon.out
  echo "SMOKE FAIL: the first daemon (process $BGD) ended after SIGHUP"
  exit 1
fi
cn 0 "check_ok after SIGHUP" -n -4 -H 127.0.0.1 -p "$P1" -t 20 -c check_ok
answer "$OKLINE" "the output of the plugin after SIGHUP"
hasnot "$DLOG" 'SSL' "a line about SSL in the log of the first daemon, which has ssl_enabled=0 and was sent SIGHUP"

# 3h. Stop it by its process id. Exit status 0 (main() returns STATE_OK),
# the pid file is gone, nothing listens, and the log tells the story.
stopd $BGD "the first daemon" "$DLOG" first-daemon.out
BGD=
eq "$STATUS" "0" "exit status of the first daemon after SIGTERM"
nolisten "$P1" "the first daemon"
cat "$DLOG" first-daemon.out
if [ -f "$D/first-daemon.pid" ]; then
  echo "SMOKE FAIL: the first daemon left its pid file behind"
  exit 1
fi
hasf "$DLOG" '--------------- Startup ---------------' "the first line of the daemon's log file"
logline "$DLOG" 'NOTICE Starting up daemon' "the start in the first daemon's log"
logline "$DLOG" "  INFO Server listening on 127\.0\.0\.1 port $P1\." "the listener in the first daemon's log"
logline "$DLOG" "  INFO Listening for connections on port $P1" "the port in the first daemon's log"
logline "$DLOG" '  INFO Allowing connections from: 127\.0\.0\.1' "allowed_hosts in the first daemon's log"
logline "$DLOG" 'NOTICE Caught SIGTERM - shutting down\.\.\.' "SIGTERM in the first daemon's log"
logline "$DLOG" 'NOTICE Daemon shutdown' "the end in the first daemon's log"
hasnot "$DLOG" 'socket: ' "a socket error in the first daemon's log (address_family=4)"
hasnot "$DLOG" 'Warning: ' "a warning about users, groups or the log file in the first daemon's log"
hasnot "$DLOG" 'Unknown option' "a setting of the test's configuration that the daemon does not know"

# 4. A second daemon that allows 192.0.2.1 only. The request from
# 127.0.0.1 gets no answer, and the log says why, once for each of the
# two requests check_nrpe makes (see 3f).
pickport $((P1 + 1))
P2=$PORT
mkcfg "$T/nrpe-second-daemon.cfg" "$D/second-daemon.log" "$D/second-daemon.pid" "$P2" 192.0.2.1 5
DLOG="$D/second-daemon.log"
"$PERL" $R/nrpe-run.pl 600 "$T" "$D" RUN_EXEC=1 RUN_USER=bin "$N" -c "$T/nrpe-second-daemon.cfg" -n -f -C > second-daemon.out 2>&1 &
BGD=$!
waitlisten $BGD "$P2" "the second daemon" second-daemon.out "$DLOG"
onlylocal "$P2" "the second daemon"
cn 3 "a request from a host that is not allowed" -n -4 -H 127.0.0.1 -p "$P2" -t 20 -c check_ok
cat out.txt err.txt
has out.txt '^CHECK_NRPE: Error - Could not connect to 127\.0\.0\.1: ' "check_nrpe's line for a daemon that does not allow its address"
hasnot out.txt 'DISK OK' "the plugin's output for a host that is not allowed"
stopd $BGD "the second daemon" "$DLOG" second-daemon.out
BGD=
eq "$STATUS" "0" "exit status of the second daemon after SIGTERM"
nolisten "$P2" "the second daemon"
cat "$DLOG" second-daemon.out
logline "$DLOG" '  INFO Allowing connections from: 192\.0\.2\.1' "allowed_hosts in the second daemon's log"
eq "$(grep -c '^\[[0-9]*\]  ERROR Host 127\.0\.0\.1 is not allowed to talk to us!$' "$DLOG" || true)" "2" "log lines of the second daemon about the host that is not allowed"

# 5. A third daemon started as root, the way a boot script starts it.
# It writes its pid file as root, changes group and user to bin
# (drop_privileges: setgid, initgroups, and setresuid for the effective
# user), runs a command as bin with nothing of root left (the id of a
# process whose real and effective ids differ would print "euid="), and
# takes root back to remove the pid file from a directory bin cannot
# write to.
pickport $((P2 + 1))
P3=$PORT
mkcfg "$T/nrpe-third-daemon.cfg" "$T/third-daemon.log" "$T/third-daemon.pid" "$P3" 127.0.0.1 20
DLOG="$T/third-daemon.log"
"$PERL" $R/nrpe-run.pl 600 "$T" "$H" RUN_EXEC=1 "$N" -c "$T/nrpe-third-daemon.cfg" -n -f -C > third-daemon.out 2>&1 &
BGD=$!
waitlisten $BGD "$P3" "the third daemon" third-daemon.out "$DLOG"
onlylocal "$P3" "the third daemon"
eq "$(cat "$T/third-daemon.pid")" "$BGD" "the process id in the third daemon's pid file"
cn 0 "check_who" -n -4 -H 127.0.0.1 -p "$P3" -t 20 -c check_who
cat out.txt err.txt
has out.txt '^uid=[0-9]*(bin) gid=[0-9]*(bin)' "the user and group a command of the root-started daemon runs as"
hasnot out.txt 'uid=0' "root as a user id of that command"
hasnot out.txt 'gid=0' "root's group as a group id of that command"
stopd $BGD "the third daemon" "$DLOG" third-daemon.out
BGD=
eq "$STATUS" "0" "exit status of the third daemon after SIGTERM"
nolisten "$P3" "the third daemon"
cat "$DLOG" third-daemon.out
if [ -f "$T/third-daemon.pid" ]; then
  echo "SMOKE FAIL: the third daemon left its pid file behind: it did not get root back to remove it (remove_pid_file)"
  exit 1
fi
hasnot "$DLOG" 'Warning: ' "a warning about users or groups in the third daemon's log"
hasnot "$DLOG" 'cannot be run as user/group root' "the refusal to serve as root in the third daemon's log"
hasnot "$DLOG" 'Cannot remove pidfile' "a pid file the third daemon could not remove"

# 6. SSL/TLS: one daemon, one check_nrpe, one command. No certificate on
# either side, so an anonymous suite of TLS 1.2 (decision 2). ssl_logging
# 0x3f is every bit of it: the settings at the start, and for the
# connection the protocol and the cipher (handle_conn_ssl: "Remote %s -
# SSL Version: %s", "Remote %s - %s, Cipher is %s"); the two highest bits
# make a handshake that fails say why.
pickport $((P3 + 1))
P4=$PORT
mkcfg "$T/nrpe-tls-daemon.cfg" "$D/tls-daemon.log" "$D/tls-daemon.pid" "$P4" 127.0.0.1 20
echo "ssl_logging=0x3f" >> "$T/nrpe-tls-daemon.cfg"
DLOG="$D/tls-daemon.log"
# The configuration file OpenSSL reads in these two runs: this one, and
# not the openssl.cnf of whatever OpenSSL is installed under /opt/openssl.
echo "# recipes/nrpe/build.sh: the OpenSSL configuration of the smoke test. No setting." > "$T/openssl-of-the-test.cnf"
CNENV="OPENSSL_CONF=$T/openssl-of-the-test.cnf"
seedwait "R1, the daemon with SSL/TLS"
BITS0=$BITS
"$PERL" $R/nrpe-run.pl 900 "$T" "$D" RUN_EXEC=1 RUN_USER=bin "$CNENV" "$N" -c "$T/nrpe-tls-daemon.cfg" -f -C > tls-daemon.out 2>&1 &
BGD=$!
waitlisten $BGD "$P4" "the daemon with SSL/TLS" tls-daemon.out "$DLOG"
onlylocal "$P4" "the daemon with SSL/TLS"
seedwait "R2 and R3, the connection with SSL/TLS"
cn 0 "check_ok over SSL/TLS" -4 -H 127.0.0.1 -p "$P4" -t 60 -c check_ok
CNENV=
answer "$OKLINE" "the output of the plugin over SSL/TLS"
bits
echo "prngd counts $BITS bits after the three starts of OpenSSL's generator ($BITS0 before the first)"
stopd $BGD "the daemon with SSL/TLS" "$DLOG" tls-daemon.out
BGD=
eq "$STATUS" "0" "exit status of the daemon with SSL/TLS after SIGTERM"
nolisten "$P4" "the daemon with SSL/TLS"
cat "$DLOG" tls-daemon.out
logline "$DLOG" '  INFO SSL Certificate File: None' "no certificate, in the log of the daemon with SSL/TLS"
logline "$DLOG" '  INFO SSL Private Key File: None' "no key, in the log of the daemon with SSL/TLS"
logline "$DLOG" '  INFO SSL Cipher List: ALL:!MD5:@STRENGTH:@SECLEVEL=0' "the cipher list in the log of the daemon with SSL/TLS"
logline "$DLOG" '  INFO SSL Allow ADH: 1' "anonymous suites allowed, in the log of the daemon with SSL/TLS"
logline "$DLOG" '  INFO SSL Version: TLSv1 And Above' "the protocol setting in the log of the daemon with SSL/TLS"
logline "$DLOG" '  WARN WARN: Limiting SSL/TLS version to v1\.2 to support ADH' "the limit to TLS 1.2 in the log of the daemon with SSL/TLS"
logline "$DLOG" 'NOTICE Remote 127\.0\.0\.1 - SSL Version: TLSv1\.2' "the protocol of the connection in the log of the daemon with SSL/TLS"
grep 'Cipher is ' "$DLOG" || true
eq "$(grep -c -E '^\[[0-9]+\] NOTICE Remote 127\.0\.0\.1 - [A-Za-z0-9.]+, Cipher is (ADH|AECDH)-[A-Z0-9-]+$' "$DLOG" || true)" "1" "log lines of the daemon with SSL/TLS that name an anonymous cipher suite for the connection"
hasnot "$DLOG" 'Could not complete SSL handshake' "a failed handshake in the log of the daemon with SSL/TLS"
hasnot "$DLOG" 'weak random seed' "a weak random seed in the log of the daemon with SSL/TLS"

# Nothing of the test listens or runs any more.
for p in "$P1" "$P2" "$P3" "$P4"; do
  nolisten "$p" "the daemons of the test"
done
ls -la "$H" "$D"
echo "== smoke test done: $(date)"

# The scratch files go one by one, and rmdir fails on anything unexpected.
for f in setenv.out probe probe.cc probe.txt probe.err egd-level-copy.pl \
    egd-as-bin.txt flags.txt cc-lines.txt nm.txt nm.err loadlist.txt staged.txt \
    stdin-of-part-zero.txt env.txt env.err out.txt err.txt egd.txt listen.txt \
    version.txt version.err long-output.want long-output-v2.want \
    plugin-ok-with-perfdata.sh plugin-warning-state.sh plugin-critical-state.sh \
    plugin-long-output.sh plugin-sleeps-too-long.sh \
    nrpe-first-daemon.cfg nrpe-second-daemon.cfg nrpe-third-daemon.cfg \
    nrpe-tls-daemon.cfg openssl-of-the-test.cnf first-daemon.out \
    second-daemon.out third-daemon.out tls-daemon.out third-daemon.log \
    third-daemon.pid; do
  rm -f "${T:?}/$f"
done
for f in first-daemon.log first-daemon.pid second-daemon.log second-daemon.pid \
    tls-daemon.log tls-daemon.pid sleeping-plugin.pid; do
  rm -f "${T:?}/files-of-user-bin/$f"
done
rm -f "${T:?}/home/.rnd"
rm -f "${T:?}/files-of-user-bin/.rnd"
cd /build/tmp
rmdir "$D" || { echo "SMOKE FAIL: the smoke test left files behind in $D"; ls -la "$D"; exit 1; }
rmdir "$H" || { echo "SMOKE FAIL: the smoke test left files behind in $H"; ls -la "$H"; exit 1; }
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind in $T"; ls -la "$T"; exit 1; }

# Gates. The two programs load libraries from /usr/lib only; they read and
# write no file by offset; and no object of NRPE calls the libc printf
# family by its own name or holds a %lc (the three sources that leave no
# object were checked on make's lines above). OpenSSL's archives are not
# under $SRC and format for themselves.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh /sd/xfer/tools/depot-pread.sh "$P" || { echo "FAIL: tools/depot-pread.sh"; exit 1; }
rc=0
sh /sd/xfer/tools/depot-printf.sh -t "$SRC" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: tools/depot-printf.sh -t $SRC: exit $rc (1: an object listed above calls the libc printf family or holds %lc; 2: it found no object to look at)"
  exit 1
fi

cp $R/nrpe.psf "$PSF"
for cs in nrpe.configure nrpe.unconfigure; do
  cp $R/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/nrpe-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/nrpe-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/nrpe-build.status
trap - EXIT

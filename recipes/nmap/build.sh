#!/usr/bin/sh
# Nmap 7.993 for HP-UX 11.11 (PA-RISC, 32-bit) as an SD-UX depot: nmap, ncat
# and nping under /opt/nmap, for root, on networks the owner may scan.
#
# The rule of this recipe, above every other: nothing leaves the box while
# it is built and tested. Every run of nmap, ncat and nping below names
# 127.0.0.1 by number. Every nmap run has -n and --unprivileged. The one
# address that is not 127.0.0.1 is the documentation range 192.0.2.0/30 in a
# list scan (-sL -n), which prints the addresses and opens no socket:
#   targets.cc       a target in digits is a NetBlockIPv4Netmask, made by
#                    parse_ipv4_ranges() without a DNS request; the reverse
#                    lookup is skipped for -n ("if (!o.noresolve ...)")
#   nmap.cc          for -sL the hosts are printed and the loop goes on to
#                    the next one before any scan is set up
# Never in the test: a raw scan (-sS -sU -O -PE), --traceroute, a raw mode
# of nping, a script of the release, a script category, a name as a target.
# There is no switch in this recipe that turns one of them on.
#
# What is linked in, and why
#   libpcap 1.10.7   the copy of the archive, for DLPI, as recipes/tcpdump
#                    builds it (the same presets, the same patch). The
#                    libpcap.a of recipes/tcpdump is staged and not
#                    installed, and nmap's configure takes a directory with
#                    include and lib, not a file.
#   PCRE2 10.49      the copy of the archive. The one in recipes/pcre2 is
#                    10.50, staged only, and built for other options.
#   zlib 1.3.2       the copy of the archive. An installed /opt/zlib has a
#                    libz.sl beside libz.a and HP's ld takes the .sl.
#                    --with-libz=included cannot be given: configure hands
#                    its options on to libssh2's configure, which reads the
#                    same option as "libz or nothing" and stops. The cache
#                    variable ac_cv_header_zlib_h=no has nmap take its own
#                    copy, ac_cv_libz=no has libssh2 do without (SSH
#                    compression; no script asks for it).
#   Lua 5.4.9        the copy of the archive; the Lua depot is 5.5.1, and
#                    NSE is written for 5.4. Built without
#                    LUA_USE_DLOPEN: Lua's loader for C modules would need
#                    libdld, and NSE takes package.searchers away and puts
#                    its own loader for nselib/*.lua there, so no C module
#                    can be loaded and none is needed.
#   libdnet 1.18.2   the copy of the archive; nmap has changed it.
#   liblinear        the copy of the archive (IPv6 OS detection uses it).
#   libssh2 1.11.1   the copy of the archive, on the static OpenSSL. The
#                    scripts that need it: ssh-auth-methods, ssh-brute,
#                    ssh-publickey-acceptance, ssh-run.
#   OpenSSL 3.5.10   the static archives of recipes/openssl, through a
#                    directory of links that has nothing else in it.
#   libstdc++, libgcc  static, as recipes/btop.
#   printf           tools/hpuxc99.h in every C compile. The C++ compiles
#                    get hpuxc99cxx.h, whose head says why another one.
#   libnm            HP's own, /usr/lib/libnm.sl; it has no archive. Used by
#                    libdnet for the route table (route-hpux.c) and, with
#                    hpux.patch, for the interfaces. nmap and nping load it
#                    by its path in /usr/lib, which every 11.11 has;
#                    tools/depot-deps.sh does not list what is in /usr/lib.
#
# hpux.patch (each hunk names itself and says why):
#   nbase.h            usleep() of the libc fails for a second or more
#   nbase_misc.c, nmap.cc   isfinite()
#   nse_nmaplib.cc     FILENAME_MAX is 14
#   service_scan.cc    strnlen()
#   netutil.cc         the IPv6 raw sending code is left out (no IPv6 in
#                      this kernel); the function returns -1 there
#   intf.c             interfaces through SIOCGIFCONF and libnm; no
#                      if_nametoindex(), no SIOCGIFMTU
#   eth-dlpi.c         /dev/dlpi and the PPA. Only raw sending uses it.
#   dlpisubs.c, pcap-dlpi.c   as recipes/tcpdump/libpcap.patch
#   luaconf.h          strtod() without hexadecimal, strftime() letters
#   ncat_posix.c       setenv()
#   sockaddr_u.h       SUN_LEN()
#   ncat_connect.c     no OpenSSL context in a client without --ssl
#   ncat_listen.c      a select() timeout of a second or more (-i, -q); a
#                      listener on one address with --recv-only ended at
#                      once; a part of a TLS record was taken for the end of
#                      the connection. The last two are faults of the
#                      release on any system.
#   libpcap/configure  its version is empty in the release, and nmap
#                      --version prints it
#
# What the configure scripts run. There are ten (nmap, nping, libpcap,
# libpcre, libz, libssh2, libdnet-stripped, nbase, nsock/src, ncat). None of
# the programs they run sends a packet or looks a name up:
#   byte order (nmap, nping, nbase, libssh2), memcmp (libdnet), sizes and
#   fseeko (libpcap), fork and vfork (ncat), alloca (libssh2)
#   nbase: getaddrinfo("127.0.0.1") and getnameinfo() of the same address.
#       Answered here with yes (ac_cv_working_...); probe.c asks the same
#       with the flags nmap uses.
#   the test of a pcap library (nmap, ncat, nping) is not run with
#       --with-libpcap=included
#   libz: compile and link tests, and uname
#
# Random bytes. nbase_rnd.c reads /dev/urandom or /dev/arandom. 11.11 has
# neither, so it seeds its ARC4 stream with the time of day, the process id
# and what the stack holds. Good enough to shuffle ports; a source port or a
# sequence number made from it can be guessed. README.hpux says so. TLS does
# not use it: OpenSSL asks prngd.
# OpenSSL's generator is started by five programs of a run of this recipe,
# and by no more (a login needs prngd too): openssl req, ncat --ssl twice,
# and two of nmap's. A version scan starts it even when no probe speaks TLS
# (service_scan.cc calls nsock_pool_ssl_init() and nsock_pool_dtls_init()
# before the first connect) and so does every scan with a script
# (nse_nsock.cc). Each waits until prngd counts 8,192 bits.
#
# Files the programs read by themselves, and what the recipe does about each
#   nmap  (nmap.cc, nmap_fetchfile_sub) --datadir, $NMAPDIR, .nmap in the
#         home directory of the PASSWORD FILE (not $HOME: for root that is
#         /.nmap), the directory of the program, ../share/nmap beside it,
#         and the compiled-in /opt/nmap/share/nmap. The current directory
#         is only looked at for a warning.
#   ncat  /opt/nmap/share/ncat/ca-bundle.crt, by a client with --ssl and
#         --ssl-verify and no --ssl-trustfile. The test names a trust file.
#   REFUSE at the top when /opt/nmap or root's .nmap exists; every nmap run
#   has --datadir and an environment made from nothing (run.pl).
#   nmap writes nothing that it was not asked to write (-o options). It
#   opens /dev/tty unless --noninteractive is given; run.pl gives it no
#   terminal.
#
# IPv6: the headers have the names, the kernel has no IPv6. A target in IPv6
# ends with an error from the kernel. Raw sending in IPv6 is not compiled.
#
# Raw scans as root need more than is tried here: libdnet writes to a raw
# socket (ip.c, IP_HDRINCL) or to /dev/dlpi (eth-dlpi.c), and libpcap
# captures through /dev/dlpi. That code is compiled and linked, and nothing
# here runs it, because every one of them sends or listens on lan0.
# On lo0 there is no capture: libpcap asks the DLPI driver for the PPA of
# the interface (get_dlpi_ppa() in pcap-dlpi.c, DL_HP_PPA_REQ), and the
# loopback is not a DLPI device. For 127.0.0.1 use -sT or --unprivileged.
#
# The package's own tests are not run and there is no check.sh:
#   make check-ncat    ncat/test/ncat-test.pl uses the name localhost and
#                      starts openssl; test-addrset.sh resolves
#                      scanme.nmap.org by DNS
#   make check-nsock   nsock/tests: connects of its own
#   make check-nse     loads some 110 modules of nselib and runs their
#                      self-tests in one nmap; that none of them opens a
#                      socket was not proved
#   make check-nmap    tests/nmap_dns_test and two others; data only, but
#                      each links every object of nmap again
# No dd and no recursive delete was found in them.
#
# Not seen on the build host when this was written: nothing of it. The
# recipe was written on the workstation from the source.
#
# Signature of the archive, checked on the workstation 2026-12-26 with gpgv:
# good, by key 436D 66AB 9A79 8425 FDA0 E3F8 01AF 9F03 6B93 55D0 "Nmap
# Project Signing Key", the key in docs/nmap_gpgkeys.txt of the source
# repository and the one Debian's packaging of nmap carries. The checksum
# below is also the one in nmap-7.993.tar.bz2.digest.txt.
set -e
SRVP=
LISP=
stopall() {
  for p in $LISP $SRVP; do
    kill "$p" 2> /dev/null || true
  done
  # run.pl needs up to seven seconds: TERM to its group, then KILL.
  for p in $LISP $SRVP; do
    n=0
    while kill -0 "$p" 2> /dev/null && [ $n -lt 15 ]; do
      sleep 1 || true
      n=$((n + 1))
    done
    kill -9 "$p" 2> /dev/null || true
    wait "$p" 2> /dev/null || true
    if kill -0 "$p" 2> /dev/null; then
      echo "process $p of the smoke test is still running" || true
    fi
  done
  rm -f "/build/tmp/nmap-smoke-check.$$/key.txt"
}
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/nmap-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM
VER=7.993
TARSUM=270e55f04915bfcecb5db8feb959d4c5ba86a48c094520a4f1c07571e1c79c59
TARBALL=/sd/xfer/src/nmap-${VER}.tar.bz2
PREFIX=/opt/nmap
SRC=/build/src/nmap-${VER}
STAGE=/build/pkg/nmap-${VER}
DEPOT=/build/depots/nmap-${VER}
PSF=/build/src/nmap.psf
P="$STAGE$PREFIX"
K=/build/src/nmap-compat
C99=/build/src/nmap-hpuxc99
# The scratch directory of the test: its home, its working directory, its
# files. The names are longer than 14 characters on purpose.
T=/build/tmp/nmap-smoke-check.$$
H="$T/home"
W="$T/working-directory"
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
RUN=$R/nmap-run.pl
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
FLEX=/opt/flex/bin/flex
BISON=/opt/bison/bin/bison
BZIP2=/opt/bzip2/bin/bzip2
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
PATH="/usr/local/pa20_32/bin:/opt/flex/bin:/opt/bison/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/ccs/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES || true
# What configure and make would take from the environment of whoever started
# the build.
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL || true
unset PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR || true
unset CC_FOR_BUILD CPP CXXCPP CPPFLAGS CFLAGS CXXFLAGS LDFLAGS LIBS YACC LEX || true
unset SHLIB_PATH LDOPTS LPATH || true
umask 022
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp

# Everything the build, the smoke test and the packaging use is asked for
# here, before the compile.
for f in "$TARBALL" $R/nmap.psf $R/nmap.configure $R/nmap.unconfigure \
    $R/nmap-hpux.patch $R/nmap-hpuxc99cxx.h $R/nmap-probe.c $R/nmap-probe.cc \
    $R/nmap-run.pl $R/nmap-srv.pl $R/nmap-answer.pl $R/nmap-manfix.pl \
    $R/nmap-hello.nse \
    $TOOLS/hpuxc99.sh $TOOLS/hpuxc99.c $TOOLS/hpuxc99.h \
    $TOOLS/hpuxc99-iconv.c $TOOLS/hpuxc99-test.c \
    $TOOLS/man-hpux.pl $TOOLS/man-body.pl $TOOLS/man-scan.pl $TOOLS/man-check.pl \
    $TOOLS/egd-level.pl $TOOLS/make-implicit.sh $TOOLS/depot-deps.sh \
    $TOOLS/depot-printf.sh $TOOLS/depot-pread.sh $TOOLS/depot-buildpaths.pl \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h" \
    /build/opt/gcc95/lib/libstdc++.a /usr/lib/libnm.sl /usr/include/sys/mib.h; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no $f (the helpers of recipes/nmap are staged as $R/nmap-<file>, the tools under $TOOLS, the static OpenSSL comes from recipes/openssl)"
    exit 1
  fi
done
for f in "$CC" "$CXX" "$MAKE" "$PERL" "$GAWK" "$FLEX" "$BISON" "$BZIP2" "$GTAR" "$OSSL" \
    /usr/bin/patch /usr/bin/env /usr/bin/id /usr/bin/sh \
    /usr/ccs/bin/nm /usr/ccs/bin/odump /usr/ccs/bin/strip \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f (gcc 9.5, gmake, perl, gawk, flex, bison, bzip2, gtar and openssl are depots of this repository)"
    exit 1
  fi
done
for n in tbl neqn nroff col netstat cksum awk sed find sort cmp wc tr head tail \
    ls ps chmod chown grep date ar ranlib strings uname; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run srv answer manfix; do
  "$PERL" -c $R/nmap-$f.pl || { echo "REFUSE: perl does not take $R/nmap-$f.pl"; exit 1; }
done
"$PERL" -MDigest::SHA -MIO::Socket::INET -MIO::Select -MPOSIX -e 1 ||
  { echo "REFUSE: $PERL has not got Digest::SHA, IO::Socket::INET, IO::Select and POSIX, which the smoke test uses"; exit 1; }
if [ "$(/usr/bin/id -u)" != "0" ]; then
  echo "REFUSE: not root. swpackage needs it."
  exit 1
fi
if ! "$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' /var/run/egd-pool; then
  echo "REFUSE: /var/run/egd-pool is not a socket: prngd is not running. The OpenSSL in nmap and ncat and the openssl program of the test take their seed from there."
  exit 1
fi
# What the programs of this build would read of an earlier install, and the
# .nmap directory of root (see the head).
ROOTHOME=$("$PERL" -e 'my @pw = getpwuid(0); print $pw[7]') || ROOTHOME=
if [ -z "$ROOTHOME" ]; then
  echo "REFUSE: no home directory for uid 0 in the password file; nmap looks for .nmap there"
  exit 1
fi
for f in "$PREFIX" "$ROOTHOME/.nmap"; do
  if [ -d "$f" ] || [ -f "$f" ] || [ -h "$f" ]; then
    echo "REFUSE: $f exists. An nmap of this build looks for its data files there, and the test must not depend on what an earlier install left. Remove the depot, or move the directory away, for the build."
    exit 1
  fi
done

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# The archive is the one whose signature and checksum were compared.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "3672022948 12933292" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"
OV=$(sed -n 's/^ *# *define  *OPENSSL_VERSION_TEXT  *"\(.*\)" *$/\1/p' "$SSL/include/openssl/opensslv.h")
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: $SSL/include/openssl/opensslv.h says [$OV], and nmap.psf says OpenSSL 3.5.10"; exit 1 ;;
esac
echo "OpenSSL: $OV, from $SSL; the openssl program of the test: $OSSL"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T" "$K/inc/sys" "$K/ssl/lib"
chmod 755 "$T"
mkdir "$H" "$W"
# The compiler's temporary files stay under /build, and no program of the
# build reads or writes root's home.
TMPDIR0=${TMPDIR:-}
HOME0=${HOME:-/}
TMPDIR=/build/tmp
HOME=$H
export TMPDIR HOME
# In two steps: a pipeline would hide a failure of bzip2.
"$BZIP2" -dc "$TARBALL" > "$T/src.tar" || { echo "FAIL: bzip2 did not decompress $TARBALL"; exit 1; }
"$GTAR" -C /build/src -xf "$T/src.tar" || { echo "FAIL: tar did not unpack $T/src.tar into /build/src"; exit 1; }
rm -f "${T:?}/src.tar"
for f in configure Makefile.in nmap.cc nmap.h nmap_config.h.in LICENSE \
    docs/nmap.1 docs/nmap.dtd docs/nmap.xsl docs/3rd-party-licenses.txt \
    nmap-services nmap-protocols nmap-rpc nmap-mac-prefixes nmap-os-db \
    nmap-service-probes nse_main.lua scripts/script.db nselib/stdnse.lua \
    nbase/configure nsock/src/configure ncat/configure nping/configure \
    ncat/docs/ncat.1 nping/docs/nping.1 ncat/certs/ca-bundle.crt \
    libpcap/configure libpcap/pcap-dlpi.c libpcap/grammar.c libpcap/scanner.c \
    libpcre/configure libz/configure libz/Makefile.in libssh2/configure \
    libdnet-stripped/configure libdnet-stripped/src/route-hpux.c \
    liblua/Makefile liblinear/Makefile libnetutil/Makefile.in; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC/$f"
    exit 1
  fi
done
cd "$T"
ulimit -c 0

# ---------------------------------------------------------------------
# The helpers of the checks.

# empty <file> <what>
empty() {
  if [ -s "$1" ]; then
    cat "$1"
    echo "SMOKE FAIL: $2 is not empty"
    exit 1
  fi
}
# hasf <file> <text> <what>: a line of the file holds the text as it is
# written. has: the same with a basic regular expression.
hasf() {
  if ! grep -F -e "$2" "$1" > /dev/null; then
    head -n 200 "$1"
    echo "SMOKE FAIL: $3: no line with the text [$2] in $1"
    exit 1
  fi
}
has() {
  if ! grep -e "$2" "$1" > /dev/null; then
    head -n 200 "$1"
    echo "SMOKE FAIL: $3: no line like [$2] in $1"
    exit 1
  fi
}
# gone <directory>: remove an empty directory of the test. One that still
# has something in it is listed, and that ends the recipe.
gone() {
  rmdir "$1" || { echo "SMOKE FAIL: the smoke test left something in $1:"; ls -la "$1"; exit 1; }
}
# rn <tag> <seconds> [NAME=value ...] <program> [argument ...]: run it
# through run.pl in the working directory of the test. Its output goes to
# <tag>.out and <tag>.err and into the log, its exit status to RC.
rn() {
  tag=$1
  limit=$2
  shift 2
  echo "---- $tag: $*"
  RC=0
  "$PERL" "$RUN" "$limit" "$W" "$H" "$@" > "$T/$tag.out" 2> "$T/$tag.err" || RC=$?
  cat "$T/$tag.out"
  if [ -s "$T/$tag.err" ]; then
    echo "---- $tag, standard error:"
    cat "$T/$tag.err"
  fi
  echo "---- $tag: exit $RC"
}
# pl <perl argument>...: a perl helper of the checks, 60 seconds at most.
pl() {
  "$PERL" "$RUN" 60 "$T" "$H" "$PERL" "$@"
}
# pickport <first>: PORT becomes the first port from there on that nothing
# listens on and that nmap-services has no name for.
pickport() {
  PORT=$1
  tries=0
  while [ $tries -lt 100 ]; do
    if ! netstat -an | grep "\.$PORT .*LISTEN" > /dev/null; then
      if ! awk -v p="$PORT/tcp" '$2 == p { f = 1 } END { exit f ? 0 : 1 }' "$SRC/nmap-services"; then
        return 0
      fi
    fi
    PORT=$((PORT + 1))
    tries=$((tries + 1))
  done
  echo "SMOKE FAIL: no free port in the hundred from $1 on"
  exit 1
}
# waitlisten <pid> <port> <what> <its standard error>: up to 90 seconds for
# the listener of a program that is still running, and netstat shows one
# listener on that port, bound to 127.0.0.1.
waitlisten() {
  tries=0
  while ! netstat -an | grep "\.$2 .*LISTEN" > /dev/null; do
    if ! kill -0 "$1" 2> /dev/null; then
      cat "$4"
      echo "SMOKE FAIL: $3 ended before it listened on port $2"
      exit 1
    fi
    if [ $tries -ge 90 ]; then
      cat "$4"
      echo "SMOKE FAIL: $3 does not listen on port $2 after 90 seconds"
      exit 1
    fi
    sleep 1
    tries=$((tries + 1))
  done
  netstat -an | grep "\.$2 .*LISTEN" > "$T/listen.txt" || true
  cat "$T/listen.txt"
  eq "$(wc -l < "$T/listen.txt" | tr -d ' ')" "1" "listeners on port $2 ($3)"
  has "$T/listen.txt" "127\.0\.0\.1\.$2 .*LISTEN" "$3 listens on 127.0.0.1 alone"
}
# startsrv: the stand-in on port OPEN, in the background under run.pl.
startsrv() {
  "$PERL" "$RUN" 3600 "$W" "$H" "$PERL" $R/nmap-srv.pl "$OPEN" "$T/srv.log" 3500 \
    > "$T/srv.out" 2> "$T/srv.err" &
  SRVP=$!
  waitlisten "$SRVP" "$OPEN" "the stand-in server" "$T/srv.err"
}
# stopsrv: TERM to the run.pl of the stand-in, which passes it on; it is
# gone, and so is the port.
stopsrv() {
  kill "$SRVP" || { cat "$T/srv.err"; echo "SMOKE FAIL: the stand-in server had ended by itself"; exit 1; }
  rc=0
  wait "$SRVP" || rc=$?
  SRVP=
  cat "$T/srv.err"
  eq "$rc" "124" "exit status of run.pl told to stop the stand-in server"
  eq "$(grep -c 'still has a member' "$T/srv.err" || true)" "0" "processes left of the stand-in server"
  eq "$(netstat -an | grep -c "\.$OPEN .*LISTEN" || true)" "0" "listeners on port $OPEN after the stand-in server"
}
# mancheck <page> <phrase>...: the page the way HP's man formats it. nroff
# says nothing, the last heading (NOTES in all three pages) is there, and
# so is every phrase in the body of the page.
mancheck() {
  page=$1
  shift
  cp /dev/null "$T/man.err"
  tbl -TX "$page" 2>> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
  if [ -s "$T/man.err" ]; then
    head -n 20 "$T/man.err"
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  has "$T/man.txt" '^ *NOTES *$' "the last heading of the formatted $page"
  "$PERL" $TOOLS/man-body.pl < "$T/man.txt" > "$T/man.body" ||
    { echo "SMOKE FAIL: man-body.pl did not find the sheets of HP's man macros in the formatted $page"; exit 1; }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' -- "$@" < "$T/man.body"
  echo "$page: $(wc -l < "$T/man.txt" | tr -d ' ') lines"
}
# bits: BITS becomes what prngd counts. seedwait <what>: up to ten minutes
# for 8,192 bits, so that a login still gets its seed after the start of
# OpenSSL that follows. STARTS counts those starts.
STARTS=0
bits() {
  rc=0
  pl $TOOLS/egd-level.pl /var/run/egd-pool > "$T/egd.txt" 2>&1 || rc=$?
  BITS=$(sed -n 's|^/var/run/egd-pool: \([0-9][0-9]*\) bits counted$|\1|p' "$T/egd.txt")
  case "$BITS" in
    ''|*[!0-9]*)
      cat "$T/egd.txt"
      echo "SMOKE FAIL: prngd did not answer the count request (exit $rc)"
      exit 1
      ;;
  esac
}
seedwait() {
  bits
  tries=0
  while [ "$BITS" -lt 8192 ]; do
    tries=$((tries + 1))
    if [ $tries -gt 20 ]; then
      echo "SMOKE FAIL: prngd counts $BITS bits after ten minutes of waiting, before $1"
      exit 1
    fi
    sleep 30
    bits
  done
  STARTS=$((STARTS + 1))
  echo "prngd counts $BITS bits before start $STARTS of OpenSSL's generator: $1"
}

# ---------------------------------------------------------------------
# Before the compile: what costs minutes and was never seen on this host.

# 0a. run.pl makes the environment from nothing. The names exported in front
# of it are ones nmap reads.
( NMAPDIR=/nowhere && NMAP_PRIVILEGED=1 && NMAP_ARGS=-v && COLUMNS=132 &&
  export NMAPDIR NMAP_PRIVILEGED NMAP_ARGS COLUMNS &&
  "$PERL" "$RUN" 60 "$W" "$H" NMAP_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "SMOKE FAIL: run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
HOME=$H
LC_ALL=C
NMAP_TEST_WORD=kept
PATH=$PATH
TMPDIR=$H
TZ=UTC0
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "SMOKE FAIL: the environment under run.pl is:"; cat "$T/env.sorted"; exit 1; }

# 0b. The stand-in server, a connect to it, and the port beside it on which
# a connect is refused. CLOSED is found again right before the scans.
connecttest() {
  pl -MIO::Socket::INET -MErrno=ECONNREFUSED -e '
    my ($open, $closed) = @ARGV;
    $SIG{ALRM} = sub { die "no answer in 30 seconds\n" };
    alarm 30;
    my $c = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $open, Proto => "tcp")
      or die "connect to port $open: $!\n";
    my $l = <$c>;
    close $c;
    $l = "" if !defined $l;
    $l =~ s/[\r\n]+\z//;
    my $d = IO::Socket::INET->new(PeerAddr => "127.0.0.1", PeerPort => $closed, Proto => "tcp");
    my $e = $! + 0;
    die "something listens on port $closed\n" if $d;
    print "[$l] ", ($e == ECONNREFUSED ? "refused" : "errno $e"), "\n";' "$1" "$2"
}
pickport 40110
OPEN=$PORT
pickport $((OPEN + 1))
CLOSED=$PORT
startsrv
connecttest "$OPEN" "$CLOSED" > "$T/connect.txt" || { echo "SMOKE FAIL: the connects to ports $OPEN and $CLOSED of 127.0.0.1"; exit 1; }
eq "$(cat "$T/connect.txt")" "[SSH-2.0-OpenSSH_9.3] refused" "the banner of the stand-in and the connect to the port beside it"
stopsrv
cat "$T/srv.log"
hasf "$T/srv.log" "CONN 1" "the log of the stand-in server"

# 0c. The manual pages: the filter for what groff's DocBook pages have and
# HP's nroff reads differently (manfix.pl says what), then
# tools/man-hpux.pl -s, then HP's nroff.
echo "== manual pages: $(date)"
newpage() {
  "$PERL" $R/nmap-manfix.pl $3 < "$SRC/$1" > "$T/man.tmp" ||
    { echo "FAIL: nmap-manfix.pl on $1"; exit 1; }
  "$PERL" $TOOLS/man-hpux.pl -s < "$T/man.tmp" > "$K/$2" ||
    { echo "FAIL: tools/man-hpux.pl on $1"; exit 1; }
}
newpage docs/nmap.1 nmap.1 "0 120 36"
newpage ncat/docs/ncat.1 ncat.1 "0 24 6"
newpage nping/docs/nping.1 nping.1 "15 36 4"
manphrases() {
  mancheck "$1/nmap.1" "nmap - Network exploration tool and security" "--unprivileged" "--script-updatedb"
  mancheck "$1/ncat.1" "ncat - Concatenate and redirect sockets" "--ssl-trustfile"
  mancheck "$1/nping.1" "nping - Network packet generation tool" "--tcp-connect"
}
manphrases "$K"

# 0d. The C99 printf family, the compatibility headers, the static OpenSSL.
echo "== hpuxc99: $(date)"
sh $TOOLS/hpuxc99.sh "$C99" "$CC" || { echo "FAIL: tools/hpuxc99.sh"; exit 1; }
for f in hpuxc99.h libhpuxc99.a; do
  [ -f "$C99/$f" ] || { echo "FAIL: no $C99/$f after tools/hpuxc99.sh"; exit 1; }
done
cp $R/nmap-hpuxc99cxx.h "$C99/hpuxc99cxx.h"
# The eight names are the ones of tools/hpuxc99.h.
grep '^#define .*printf' "$C99/hpuxc99.h" | awk '{ print $2, $3 }' | sort > "$T/names.c"
grep '^#define .*printf' "$C99/hpuxc99cxx.h" | awk '{ print $2, $3 }' | sort > "$T/names.cxx"
cmp "$T/names.c" "$T/names.cxx" ||
  { echo "FAIL: hpuxc99cxx.h does not rename what tools/hpuxc99.h renames:"; cat "$T/names.c" "$T/names.cxx"; exit 1; }
eq "$(wc -l < "$T/names.c" | tr -d ' ')" "8" "names in tools/hpuxc99.h"
# Links to the two archives and to the headers, and nothing else: ld prefers
# a shared library to an archive of the same name.
for a in libssl.a libcrypto.a; do
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
ln -s "$SSL/include" "$K/ssl/include"
# ncat/sys_wrap.h includes <sys/select.h> without asking; 11.11 declares
# select() in <sys/time.h>.
printf '%s\n' '/* recipes/nmap: HP-UX 11.11 has no <sys/select.h>. */' \
  '#include <sys/types.h>' '#include <sys/time.h>' > "$K/inc/sys/select.h"
# nbase.h and libssh2.h include <stdint.h>: the compiler's, when it has one.
printf '%s\n' '#include <stdint.h>' \
  'int main(void) { uint32_t a = 1; uint64_t b = 2; intptr_t c = 3; return (int) (a + b + c) - 6; }' > "$T/stdint-test.c"
if "$CC" -O2 -c -o "$T/stdint-test.o" "$T/stdint-test.c" > "$T/stdint.txt" 2>&1; then
  echo "<stdint.h>: the compiler has one"
else
  cat "$T/stdint.txt"
  echo "<stdint.h>: $K/inc has one now, which includes <inttypes.h>"
  printf '%s\n' '/* recipes/nmap: HP-UX 11.11 has no <stdint.h>. */' \
    '#include <inttypes.h>' > "$K/inc/stdint.h"
fi

# The flags of the build.
#   -D_REENTRANT   localtime_r(), gmtime_r() and ctime_r() are declared
#                  only under it
#   +b,/usr/lib    the path the loader searches; without it ld writes the
#                  -L directories there
#   CXXINC is given to make and not to configure: a configure test that
#   declares "char snprintf();" would clash with <cstdio> in C++.
CPPF="-I$K/inc -D_REENTRANT"
CFL="-O2 -include $C99/hpuxc99.h"
CXXINC="-include $C99/hpuxc99cxx.h"
LDF="-static-libstdc++ -static-libgcc -Wl,+b,/usr/lib"
LIBC99="$C99/libhpuxc99.a"

# 0e. The two probes (probe.c and probe.cc say what they ask), compiled and
# linked with those flags.
echo "== probes: $(date)"
probed() {
  cat "$T/probe.cc"
  sh $TOOLS/make-implicit.sh "$T/probe.cc" || { echo "FAIL: $1 called a function without a declaration"; exit 1; }
  eq "$(grep -c 'implicit declaration' "$T/probe.cc" || true)" "0" "functions $1 called without a declaration"
}
"$CC" $CFL -Wall $CPPF -I"$K/ssl/include" $LDF -o "$T/probe" $R/nmap-probe.c \
  "$K/ssl/lib/libssl.a" "$K/ssl/lib/libcrypto.a" -lnm -lm "$LIBC99" > "$T/probe.cc" 2>&1 ||
  { cat "$T/probe.cc"; echo "FAIL: recipes/nmap/probe.c does not compile. It includes and calls what nmap, libdnet and nsock do."; exit 1; }
probed probe.c
rn probe 120 "$T/probe"
eq "$RC" "0" "exit status of the C probe (a line with FAIL above says what is not as the recipe has it)"
eq "$(tail -n 1 "$T/probe.out")" "probe: done" "the last line of the C probe"
eq "$(grep -c 'FAIL' "$T/probe.out" || true)" "0" "FAIL lines of the C probe"
"$CXX" -O2 $CXXINC -Wall $CPPF $LDF -o "$T/probe-cxx" $R/nmap-probe.cc -lnm "$LIBC99" > "$T/probe.cc" 2>&1 ||
  { cat "$T/probe.cc"; echo "FAIL: recipes/nmap/probe.cc does not compile with hpuxc99cxx.h forced in"; exit 1; }
probed probe.cc
printf '192.0.2.1 a\nb\n' > "$T/two-lines.txt"
rn probe-cxx 120 "$T/probe-cxx" "$T/two-lines.txt"
eq "$RC" "0" "exit status of the C++ probe (a line with FAIL above says what is not as the recipe has it)"
eq "$(tail -n 1 "$T/probe-cxx.out")" "probe: C++ done" "the last line of the C++ probe"
eq "$(grep -c 'FAIL' "$T/probe-cxx.out" || true)" "0" "FAIL lines of the C++ probe"
# syslibs <program>: it loads libraries of HP-UX, by their path in /usr/lib,
# and none of ours.
syslibs() {
  /usr/ccs/bin/odump -sllibloadlist "$1" > "$T/libs.txt" 2>&1 || true
  cat "$T/libs.txt"
  has "$T/libs.txt" '/usr/lib/libc\.' "the shared libraries of $1 (the libc)"
  eq "$(grep -E '^ +[1-9][0-9]* ' "$T/libs.txt" | grep -v -c -E '/usr/lib/lib(c|m|dld|nm|nsl|xnet|pthread|sec)\.' || true)" "0" \
    "shared libraries of $1 that are not HP's own"
}
syslibs "$T/probe"
syslibs "$T/probe-cxx"

# ---------------------------------------------------------------------
# The patch.
cd "$SRC"
/usr/bin/patch -p0 < $R/nmap-hpux.patch ||
  { echo "FAIL: /usr/bin/patch did not apply recipes/nmap/hpux.patch"; exit 1; }
# hunks <file> <how many comments name the patch in it>
hunks() {
  if [ -f "$1.rej" ]; then
    echo "FAIL: recipes/nmap/hpux.patch left $1.rej"
    exit 1
  fi
  eq "$(grep -c 'recipes/nmap/hpux.patch, 2026-12-26' "$1" || true)" "$2" "comments of hpux.patch in $1"
}
hunks libpcap/configure 1
hunks libpcap/dlpisubs.c 2
hunks libpcap/pcap-dlpi.c 1
hunks liblua/luaconf.h 3
hunks libdnet-stripped/src/eth-dlpi.c 1
hunks libdnet-stripped/src/intf.c 3
hunks libnetutil/netutil.cc 2
hunks nbase/nbase.h 1
hunks nbase/nbase_misc.c 1
hunks ncat/ncat_connect.c 1
hunks ncat/ncat_listen.c 3
hunks ncat/ncat_posix.c 1
hunks ncat/sockaddr_u.h 1
hunks nmap.cc 1
hunks nse_nmaplib.cc 1
hunks service_scan.cc 1
# libz/Makefile.in ends without a newline, and HP's sed, which makes the
# Makefile of it, drops such a line.
echo >> libz/Makefile.in
# "-include makefile.dep" with a rule that makes the file with g++ -MM over
# all sources. The build starts from nothing, so it needs no dependencies.
for d in . nping ncat libnetutil nsock/src; do
  cp /dev/null "$d/makefile.dep"
done

# ---------------------------------------------------------------------
# configure. The options and the NAME=value words are handed on to the nine
# configure scripts below; CC and the flags go through the environment,
# because the hand-written one of libz reads them only there.
#   ac_cv_header_zlib_h, ac_cv_libz    see the head, at zlib
#   ac_cv_working_getaddrinfo, ac_cv_working_getnameinfo   see the head;
#       nbase would compile replacements that know no IPv6
#   ac_cv_header_hpsecurity_h          the only thing that has libdnet take
#       route-hpux.c is this header of 11.00, which that file does not
#       include
#   ac_cv_dnet_route_h_has_rt_msghdr, ac_cv_dnet_streams_mib2   the
#       readers for BSD and Solaris that it might take instead
#   ac_cv_header_net_if_arp_h, ac_cv_dnet_ioctl_arp   libdnet's test of
#       <net/if_arp.h> leaves out <sys/socket.h>, which HP's needs, and the
#       ARP module would be the one that does nothing. arp-ioctl.c includes
#       both, and reads the table through libnm.
#   the rest                           recipes/tcpdump, for libpcap
echo "== configure: $(date)"
( export CC CXX &&
  CFLAGS="$CFL" && CXXFLAGS=-O2 && CPPFLAGS="$CPPF" && LDFLAGS="$LDF" &&
  LIBS="$LIBC99" && LEX="$FLEX" && AWK="$GAWK" &&
  export CFLAGS CXXFLAGS CPPFLAGS LDFLAGS LIBS LEX AWK &&
  ./configure --prefix="$PREFIX" \
    --with-libpcap=included --with-libpcre=included --with-libssh2=included \
    --with-libdnet=included --with-liblua=included --with-liblinear=included \
    --with-openssl="$K/ssl" --without-ndiff --without-zenmap --disable-nls \
    --disable-shared --disable-jit --disable-percent-zt \
    --with-pcap=dlpi --disable-remote --without-dag --without-snf \
    --disable-usb --disable-netmap --disable-bluetooth --disable-dbus \
    --disable-rdma \
    ac_cv_header_sys_dlpi_ext_h=yes ac_cv_lib_dlpi_dlpi_walk=no \
    ac_cv_func_getifaddrs=no ac_cv_lbl_have_siocglifconf=no \
    ac_cv_func_ether_hostton=no ac_cv_have_decl_getnetbyname_r=no \
    ac_cv_have_decl_getprotobyname_r=no \
    ac_cv_header_zlib_h=no ac_cv_libz=no \
    ac_cv_working_getaddrinfo=yes ac_cv_working_getnameinfo=yes \
    ac_cv_header_hpsecurity_h=yes ac_cv_dnet_route_h_has_rt_msghdr=no \
    ac_cv_dnet_streams_mib2=no \
    ac_cv_header_net_if_arp_h=yes ac_cv_dnet_ioctl_arp=yes ) > configure.out 2>&1 ||
  { tail -n 60 configure.out; echo "FAIL: configure (all of it: $SRC/configure.out)"; exit 1; }
tail -n 30 configure.out
echo "== configure, done: $(date)"

# What configure decided, in the log and as checks. Every library is the one
# of the archive or the static OpenSSL.
for f in Makefile nping/Makefile ncat/Makefile nsock/src/Makefile libnetutil/Makefile \
    nbase/Makefile libpcap/Makefile libpcre/Makefile libz/Makefile libssh2/src/Makefile \
    libdnet-stripped/src/Makefile nmap_config.h libpcap/config.h; do
  [ -f "$f" ] || { echo "FAIL: configure made no $SRC/$f"; exit 1; }
done
grep -E '^(CC|CXX|CPPFLAGS|CFLAGS|CXXFLAGS|LDFLAGS|LIBS|OPENSSL_LIBS|ZLIB_LIBS|LIBSSH2_LIBS|NMAP_PLATFORM) *=' Makefile || true
grep -E '^(CPPFLAGS|LDFLAGS|LIBS|OPENSSL_LIBS) *=' nping/Makefile || true
grep -E '^(CPPFLAGS|LDFLAGS|LIBS|OPENSSL_LIBS|PCAP_LIBS|LUA_LIBS|HAVE_OPENSSL) *=' ncat/Makefile || true
grep '^LIBS *=' Makefile > "$T/libs.line" || true
for w in '/libpcre2-8.a' '/libpcap.a' '/libdnet.a' '/liblua.a' '/liblinear.a' '-lnm' "$LIBC99"; do
  hasf "$T/libs.line" "$w" "LIBS of nmap's Makefile"
done
has Makefile '^OPENSSL_LIBS = .*-lssl -lcrypto' "OPENSSL_LIBS of nmap's Makefile"
has Makefile '^ZLIB_LIBS = .*libz/libz\.a' "ZLIB_LIBS of nmap's Makefile"
has Makefile '^LIBSSH2_LIBS = .*libssh2/lib/libssh2\.a' "LIBSSH2_LIBS of nmap's Makefile"
grep '^LIBS *=' nping/Makefile > "$T/libs.line" || true
hasf "$T/libs.line" "-lnm" "LIBS of nping's Makefile"
hasf "$T/libs.line" "/libpcap.a" "LIBS of nping's Makefile"
hasf "$T/libs.line" "/libdnet.a" "LIBS of nping's Makefile"
eq "$(cat Makefile nping/Makefile ncat/Makefile | grep -c -E '^[A-Z0-9_]*(CPPFLAGS|LDFLAGS|LIBS) *=.*/(usr/local|opt)/' || true)" "0" \
  "flags in the three Makefiles that name a directory of /usr/local or /opt"
for w in HPUX HAVE_OPENSSL HAVE_LIBSSH2 HAVE_LIBZ LUA_INCLUDED PCAP_INCLUDED \
    DNET_INCLUDED PCRE_INCLUDED LIBSSH2_INCLUDED ZLIB_INCLUDED; do
  has nmap_config.h "^#define $w 1" "$w in nmap_config.h"
done
has nsock/include/nsock_config.h '^#define HAVE_OPENSSL 1' "HAVE_OPENSSL in nsock_config.h"
has ncat/config.h '^#define HAVE_OPENSSL 1' "HAVE_OPENSSL in ncat/config.h"
has nping/nping_config.h '^#define HAVE_OPENSSL 1' "HAVE_OPENSSL in nping_config.h"
has nbase/nbase_config.h '^#define HAVE_NANOSLEEP 1' "HAVE_NANOSLEEP in nbase_config.h, for nbase_usleep()"
has nbase/nbase_config.h '^#define HAVE_SNPRINTF 1' "HAVE_SNPRINTF in nbase_config.h"
has nbase/nbase_config.h '^#define HAVE_VSNPRINTF 1' "HAVE_VSNPRINTF in nbase_config.h"
echo "nbase replaces: $(sed -n 's/^OBJS = //p' nbase/Makefile)"
# libpcap: the DLPI module and HP's header, as recipes/tcpdump checks them.
grep '^PLATFORM_C_SRC' libpcap/Makefile || true
has libpcap/Makefile '^PLATFORM_C_SRC *=.*pcap-dlpi\.c' "the capture module of libpcap"
has libpcap/config.h '^#define PACKAGE_VERSION "1\.10\.7"' "the version in libpcap's config.h, which nmap --version prints"
has libpcap/config.h '^#define HAVE_SYS_DLPI_EXT_H 1' "HAVE_SYS_DLPI_EXT_H in libpcap's config.h"
has libpcap/config.h '^#define HAVE_HPUX10_20_OR_LATER 1' "HAVE_HPUX10_20_OR_LATER in libpcap's config.h"
# libdnet: the files it took for this host.
grep '^LTLIBOBJS' libdnet-stripped/src/Makefile || true
for w in arp-ioctl eth-dlpi route-hpux; do
  has libdnet-stripped/src/Makefile "^LTLIBOBJS = .*$w" "$w among the files of libdnet"
done
hasf libz/Makefile "crc32_vx_hooks.h" "the last line of libz/Makefile"

# ---------------------------------------------------------------------
# make, a part at a time, with a log for each. One CPU of 750 MHz: some 150
# C files and 120 C++ files, a matter of hours. There is no time limit.
# A part that fails is noted, and the recipe ends after the C libraries or
# after the C++ programs, so that one run shows what is wrong in all of them.
FAILED=
# mk <name> <make argument>...
mk() {
  log="$SRC/make-$1.out"
  echo "== make $1: $(date)"
  shift
  rc=0
  "$MAKE" -j1 NMAP_VERSION=$VER "$@" > "$log" 2>&1 || rc=$?
  if [ "$rc" != 0 ]; then
    grep -n -E 'error:|undefined|Unsatisfied|unsatisfied|\*\*\*' "$log" | head -n 80
    tail -n 25 "$log"
    echo "make: exit $rc (all of it: $log)"
    FAILED="$FAILED $log"
  fi
  imp=0
  sh $TOOLS/make-implicit.sh "$log" || imp=$?
  if [ "$imp" != 0 ]; then
    echo "make-implicit.sh: exit $imp for $log"
    FAILED="$FAILED $log(implicit)"
  fi
}
stopfailed() {
  if [ -n "$FAILED" ]; then
    echo "FAIL: make:$FAILED"
    exit 1
  fi
}
mk nbase -k -C nbase
mk libdnet build-dnet
# Not "all" in the next two: that would also build a shared library, and
# libz's two example programs, which are linked without $LIBS.
mk libpcap -k -C libpcap libpcap.a
mk libz -k -C libz libz.a
mk libpcre build-pcre
mk libssh2 build-libssh2
mk liblua -k -C liblua liblua.a CC="$CC" AR="ar rc" RANLIB=ranlib \
  MYCFLAGS="$CFL $CPPF -DLUA_USE_POSIX"
# liblinear compiles its two C++ files with $(CXX) and the CFLAGS of the C
# ones, so each language gets its header with its compiler.
mk liblinear -k -C liblinear liblinear.a CC="$CC -include $C99/hpuxc99.h" \
  CXX="$CXX $CXXINC" CFLAGS="-O2 $CPPF"
mk nsock -k -C nsock/src libnsock.a
stopfailed
for f in nbase/libnbase.a libdnet-stripped/src/.libs/libdnet.a libpcap/libpcap.a \
    libz/libz.a libpcre/.libs/libpcre2-8.a libssh2/lib/libssh2.a liblua/liblua.a \
    liblinear/liblinear.a nsock/src/libnsock.a; do
  [ -f "$f" ] || { echo "FAIL: make left no $SRC/$f"; exit 1; }
done
# The C++ part. CCOPT is added to CXXFLAGS in nmap's and nping's Makefiles;
# libnetutil's has only CXXFLAGS. nping's holds more in CXXFLAGS, so that one
# is not replaced. -o <target>: make takes the libraries as done, they are.
DONE="-o build-nbase -o build-dnet -o build-pcap -o build-zlib -o build-pcre"
DONE="$DONE -o build-libssh2 -o build-lua -o build-liblinear -o build-nsock"
mk ncat -k -C ncat -o build-lua ncat
mk libnetutil -k -C libnetutil CXXFLAGS="-O2 $CXXINC" libnetutil.a
mk nping -k -C nping CCOPT="$CXXINC" nping
mk nmap -k $DONE -o build-netutil CCOPT="$CXXINC" nmap
stopfailed
echo "== make, done: $(date)"
for f in nmap ncat/ncat nping/nping; do
  [ -f "$f" ] && [ -x "$f" ] || { echo "FAIL: make left no $SRC/$f"; exit 1; }
done

# ---------------------------------------------------------------------
# The staged tree, by hand: what "make install-nmap install-nse", nping's
# and ncat's install targets copy, and the documents.
echo "== staging: $(date)"
mkdir -p "$P/bin" "$P/share/nmap" "$P/share/ncat" "$P/share/man/man1" "$P/share/doc/nmap/licenses"
cp nmap ncat/ncat nping/nping "$P/bin/"
for f in nmap ncat nping; do
  /usr/ccs/bin/strip "$P/bin/$f"
  cp "$K/$f.1" "$P/share/man/man1/$f.1"
done
for f in nmap-services nmap-protocols nmap-rpc nmap-mac-prefixes nmap-os-db \
    nmap-service-probes nse_main.lua docs/nmap.xsl docs/nmap.dtd; do
  cp "$f" "$P/share/nmap/"
done
cp -R scripts "$P/share/nmap/scripts"
cp -R nselib "$P/share/nmap/nselib"
# The certificate authorities a client asks with --ssl --ssl-verify. Copied
# as it came; nothing here looks into it.
cp ncat/certs/ca-bundle.crt "$P/share/ncat/ca-bundle.crt"
cp LICENSE docs/3rd-party-licenses.txt "$P/share/doc/nmap/"
cp docs/licenses/* "$P/share/doc/nmap/licenses/"
cp $R/nmap-hpux.patch "$P/share/doc/nmap/hpux.patch"
find "$P" -type d -exec chmod 755 {} \;
find "$P/share" -type f -exec chmod 644 {} \;
chmod 755 "$P/bin/nmap" "$P/bin/ncat" "$P/bin/nping"
cd "$T"
D="$P/share/nmap"
eq "$(find "$D/scripts" -type f -name '*.nse' -print | wc -l | tr -d ' ')" "619" "scripts in the stage"
eq "$(find "$D/scripts" -type f -print | wc -l | tr -d ' ')" "620" "files of scripts/ in the stage (the scripts and script.db)"
eq "$(find "$D/nselib" -type f -print | wc -l | tr -d ' ')" "186" "files of nselib/ in the stage"
cat > "$T/files.want" << 'EOF'
bin/ncat
bin/nmap
bin/nping
share/doc/nmap/3rd-party-licenses.txt
share/doc/nmap/LICENSE
share/doc/nmap/hpux.patch
share/doc/nmap/licenses/BSD-modified.txt
share/doc/nmap/licenses/BSD-simplified
share/doc/nmap/licenses/LGPL-2
share/doc/nmap/licenses/LGPL-2.1
share/doc/nmap/licenses/LIBLINEAR-license.txt
share/doc/nmap/licenses/Libdnet-license.txt
share/doc/nmap/licenses/Lua-license.txt
share/doc/nmap/licenses/MIT
share/doc/nmap/licenses/MPL-1.1
share/doc/nmap/licenses/OpenSSL-license.txt
share/doc/nmap/licenses/PCRE-license.txt
share/doc/nmap/licenses/WinPcap-license.txt
share/doc/nmap/licenses/zlib-license.txt
share/man/man1/ncat.1
share/man/man1/nmap.1
share/man/man1/nping.1
share/ncat/ca-bundle.crt
share/nmap/nmap-mac-prefixes
share/nmap/nmap-os-db
share/nmap/nmap-protocols
share/nmap/nmap-rpc
share/nmap/nmap-service-probes
share/nmap/nmap-services
share/nmap/nmap.dtd
share/nmap/nmap.xsl
share/nmap/nse_main.lua
EOF
sort "$T/files.want" > "$T/files.wanted"
find "$STAGE" -type f -print | sed "s|^$P/||" | grep -v -E '^share/nmap/(scripts|nselib)/' | sort > "$T/files.txt"
cmp "$T/files.txt" "$T/files.wanted" ||
  { echo "FAIL: the files of the stage outside scripts/ and nselib/ are:"; cat "$T/files.txt"; exit 1; }
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the stage"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "things in the stage that are neither a file nor a directory"
for f in nmap ncat nping; do
  syslibs "$P/bin/$f"
  strings -a "$P/bin/$f" > "$T/strings.txt"
  hasf "$T/strings.txt" '@(#)hpuxc99.c' "the strings of $f (the C99 printf family is linked in)"
done
manphrases "$P/share/man/man1"

# ---------------------------------------------------------------------
# The smoke test. Every program runs under run.pl, with HOME and TMPDIR in
# the scratch directory and the working directory $W, which stays empty.
echo "== smoke test: $(date)"
NMAP="$P/bin/nmap"
NCAT="$P/bin/ncat"
NPING="$P/bin/nping"
# Programs of these names, and files of these names in the two temporary
# directories, before and after the test.
ours() {
  /usr/bin/env UNIX95=1 ps -eo 'pid comm' | awk '$2 ~ /^(.*\/)?(nmap|ncat|nping)$/ { print $1, $2 }'
}
tmpfiles() {
  ls -a /tmp /var/tmp | grep -i -E 'nmap|ncat|nping|^lua_' || true
}
ours > "$T/ps.before"
tmpfiles > "$T/tmp.before"
bits
echo "prngd counts $BITS bits before the smoke test"

# 1. nmap --version (nmap.cc, display_nmap_version()).
rn version 300 "$NMAP" --version
eq "$RC" "0" "exit status of nmap --version"
eq "$(head -n 1 "$T/version.out")" "Nmap version $VER ( https://nmap.org )" "the first line of nmap --version"
grep '^Compiled with:' "$T/version.out" > "$T/with.txt" || true
for w in liblua-5.4.9 openssl-3.5.10 libssh2-1.11.1 libz-1.3.2 libpcre2-10.49 libpcap-1.10.7 libdnet-1.18.2 ipv6; do
  hasf "$T/with.txt" "$w" "the line \"Compiled with\" of nmap --version"
done
has "$T/version.out" '^Available nsock engines: poll select$' "nmap --version"

# 2. The list scan of the documentation range. It opens no socket (head).
rn list 300 "$NMAP" --unprivileged --noninteractive --datadir "$D" -sL -n -oG - 192.0.2.0/30
eq "$RC" "0" "exit status of the list scan"
"$PERL" -e 'print map { "Host: 192.0.2.$_ ()\tStatus: Unknown\n" } 0 .. 3' > "$T/list.want"
grep '^Host: ' "$T/list.out" > "$T/list.got" || true
cmp "$T/list.got" "$T/list.want" || { echo "SMOKE FAIL: the host lines of the list scan"; exit 1; }

# 3. The connect scan of one open and one closed port. Neither port has a
# name in nmap-services (pickport), so the service field is empty.
pickport 40210
OPEN=$PORT
pickport $((OPEN + 1))
CLOSED=$PORT
startsrv
connecttest "$OPEN" "$CLOSED" > "$T/connect.txt" || { echo "SMOKE FAIL: the connects to ports $OPEN and $CLOSED of 127.0.0.1"; exit 1; }
eq "$(cat "$T/connect.txt")" "[SSH-2.0-OpenSSH_9.3] refused" "the stand-in and the port beside it, before the scans"
rn connect 600 "$NMAP" --unprivileged --noninteractive --datadir "$D" -sT -Pn -n -p "$OPEN,$CLOSED" -oG - 127.0.0.1
eq "$RC" "0" "exit status of the connect scan"
# output.cc: "%d/%s/%s//%s//%s/" for port, state, protocol, service, version
"$PERL" -e 'print "Host: 127.0.0.1 ()\tPorts: $ARGV[0]/open/tcp/////, $ARGV[1]/closed/tcp/////\n"' "$OPEN" "$CLOSED" > "$T/ports.want"
grep 'Ports: ' "$T/connect.out" > "$T/ports.got" || true
cmp "$T/ports.got" "$T/ports.want" ||
  { echo "SMOKE FAIL: the line with the ports is not:"; cat "$T/ports.want"; exit 1; }

# 6. The same scan in XML (output.cc: "nmaprun" and its attributes, the
# state element of a port).
rn xml 600 "$NMAP" --unprivileged --noninteractive --datadir "$D" -sT -Pn -n -p "$OPEN,$CLOSED" -oX - 127.0.0.1
eq "$RC" "0" "exit status of the scan in XML"
"$PERL" -e '
  my ($open, $closed, $ver) = @ARGV;
  local $/;
  my $x = <STDIN>;
  my ($run) = $x =~ /<nmaprun ([^>]*)>/ or die "no nmaprun element\n";
  $run =~ /(?:^| )scanner="nmap"/ or die "nmaprun has no scanner=\"nmap\"\n";
  $run =~ /(?:^| )version="\Q$ver\E"/ or die "nmaprun has no version=\"$ver\"\n";
  for ([$open, "open"], [$closed, "closed"]) {
    my ($p, $s) = @$_;
    $x =~ /<port protocol="tcp" portid="$p">\s*<state state="$s"/ or die "port $p is not $s\n";
  }
  $x =~ /<\/nmaprun>\s*\z/ or die "the end of nmaprun is missing\n";
  print "XML: port $open open, port $closed closed\n";' "$OPEN" "$CLOSED" "$VER" < "$T/xml.out" ||
  { echo "SMOKE FAIL: the XML output"; exit 1; }

# 4. Version detection. The banner meets a match of the NULL probe, which
# only listens, so nothing is sent to the stand-in (its log says how many
# bytes came). The data directory is one of the test's own, with the staged
# files behind links and an empty scripts/script.db: -sV starts the
# scripting engine with the category "version", and with an empty script.db
# no script of the release is in it.
V="$T/data-without-scripts"
mkdir "$V" "$V/scripts"
for f in nmap-services nmap-protocols nmap-rpc nmap-mac-prefixes nmap-service-probes nse_main.lua nselib; do
  ln -s "$D/$f" "$V/$f"
done
cp /dev/null "$V/scripts/script.db"
seedwait "nmap -sV"
rn banner 1800 "$NMAP" --unprivileged --noninteractive --datadir "$V" -sT -sV -Pn -n -p "$OPEN" -oG - 127.0.0.1
eq "$RC" "0" "exit status of the version scan"
hasf "$T/banner.out" "$OPEN/open/tcp//ssh//OpenSSH 9.3 (protocol 2.0)/" "the version scan"

# 5. The scripting engine: one script, named by its file. It connects to the
# stand-in through nsock, reads the banner and looks for a data file.
cp $R/nmap-hello.nse "$T/smoke-hello.nse"
seedwait "nmap --script"
rn script 1800 "$NMAP" --unprivileged --noninteractive --datadir "$D" -sT -Pn -n -p "$OPEN" \
  --script "$T/smoke-hello.nse" 127.0.0.1
eq "$RC" "0" "exit status of the scan with a script"
has "$T/script.out" "^$OPEN/tcp  *open " "the line of the open port in the normal output"
has "$T/script.out" '^| smoke-hello: ' "the first line of the script's output"
has "$T/script.out" '^| stdnse is loaded$' "the script's output (nselib/stdnse.lua)"
hasf "$T/script.out" '| first line: [SSH-2.0-OpenSSH_9.3] of 19 characters' "the script's output (the banner through nsock)"
has "$T/script.out" '^|_data file: found$' "the last line of the script's output (nmap.fetchfile)"

# 9. nping with connect(): ArgParser.cc takes --tcp-connect as a mode of its
# own, and ProbeMode.cc runs it with nsock_connect_tcp() for root as well;
# no raw socket, no route lookup, no capture.
rn nping 300 "$NPING" --unprivileged --tcp-connect -c 2 -p "$OPEN" 127.0.0.1
eq "$RC" "0" "exit status of nping --tcp-connect"
eq "$(grep -c "^SENT .*Starting TCP Handshake > 127\.0\.0\.1:$OPEN" "$T/nping.out" || true)" "2" "SENT lines of nping"
eq "$(grep -c "^RCVD .*Handshake with 127\.0\.0\.1:$OPEN completed" "$T/nping.out" || true)" "2" "RCVD lines of nping"
hasf "$T/nping.out" "TCP connection attempts: 2 | Successful connections: 2 | Failed: 0 (0.00%)" "the statistics of nping"

# The stand-in is not needed any more. Its log: every connection, and none
# of them sent it a byte.
stopsrv
cat "$T/srv.log"
eq "$(awk '$1 == "END" { n += $3 } END { print n + 0 }' "$T/srv.log")" "0" "bytes the stand-in server was sent"

# 7. The interfaces and routes: SIOCGIFCONF, SIOCGIFFLAGS and libnm
# (intf.c with hpux.patch, route-hpux.c). It reads tables of the kernel and
# sends nothing; nmap ends before any scan. What it prints was not known
# when this was written, so an empty table is reported, here and in
# README.hpux, and does not stop the build. A crash does.
rn iflist 300 "$NMAP" --unprivileged --noninteractive --datadir "$D" -n --iflist
eq "$RC" "0" "exit status of nmap --iflist"
netstat -in || true
netstat -rn || true
if grep '^lo0 .*127\.0\.0\.1/' "$T/iflist.out" > /dev/null; then
  IFSAY="It listed lo0 with 127.0.0.1 on the build host."
else
  IFSAY="On the build host it did NOT list lo0 with 127.0.0.1: raw scans, which need this table, cannot work."
fi
if grep 'ROUTES: NONE FOUND' "$T/iflist.out" > /dev/null; then
  ROSAY="It found no route on the build host: raw scans, which need this table, cannot work."
elif grep '\*ROUTES\*' "$T/iflist.out" > /dev/null; then
  ROSAY="It listed the routes of the build host."
else
  ROSAY="It printed no table of routes on the build host."
fi
echo "interfaces: $IFSAY"
echo "routes: $ROSAY"

# 10. Two errors. nbase/getopt.c prints the first message, nmap.cc the
# second and exit(-1); fatal() ends with 1.
rn badoption 120 "$NMAP" --unprivileged --noninteractive --datadir "$D" -n --no-such-option-here
eq "$RC" "255" "exit status of nmap for an unknown option"
has "$T/badoption.err" 'unrecognized option .--no-such-option-here' "the message for an unknown option"
cat "$T/badoption.out" "$T/badoption.err" > "$T/both.txt"
hasf "$T/both.txt" "See the output of nmap -h for a summary of options." "the hint behind it"
rn badport 120 "$NMAP" --unprivileged --noninteractive --datadir "$D" -sT -Pn -n -p 65536 127.0.0.1
eq "$RC" "1" "exit status of nmap for port 65536"
cat "$T/badport.out" "$T/badport.err" > "$T/both.txt"
hasf "$T/both.txt" "Ports specified must be between 0 and 65535 inclusive" "the message for port 65536"
hasf "$T/both.txt" "QUITTING!" "the end of fatal()"

# 8. ncat. listener <seconds> <argument>...: one in the background on port
# OPEN, standard output to nc.got. transfer <what> <client argument>...: the
# file of the test from a client to it; both end with 0 by themselves, and
# run.pl finds no process left of either.
rn ncversion 120 "$NCAT" --version
eq "$RC" "0" "exit status of ncat --version"
hasf "$T/ncversion.err" "Version $VER" "ncat --version"
"$PERL" -e 'my $s = ""; for my $i (0 .. 99999) { $s .= chr(($i * 167 + int($i / 256)) % 256) } binmode STDOUT; print $s' > "$T/bytes.in"
"$PERL" -e 'local $/; binmode STDIN; my $s = <STDIN>; my %h; $h{$_}++ for unpack "C*", $s; print length($s), " ", scalar(keys %h), "\n"' < "$T/bytes.in" > "$T/bytes.txt"
eq "$(cat "$T/bytes.txt")" "100000 256" "bytes, and different bytes, in the file for ncat"
# The limit of 1800 seconds leaves room for the ten minutes seedwait may take
# between the start of the TLS listener and its client.
listener() {
  pickport $((OPEN + 1))
  OPEN=$PORT
  "$PERL" "$RUN" 1800 "$W" "$H" "$NCAT" -n -l "$@" 127.0.0.1 "$OPEN" > "$T/nc.got" 2> "$T/nc.err" &
  LISP=$!
  waitlisten "$LISP" "$OPEN" "ncat -l $*" "$T/nc.err"
}
endlistener() {
  rc=0
  wait "$LISP" || rc=$?
  LISP=
  cat "$T/nc.err"
  eq "$rc" "0" "exit status of the ncat that listened ($1); 124: it did not end, 125: it left a child"
  eq "$(netstat -an | grep -c "\.$OPEN .*LISTEN" || true)" "0" "listeners on port $OPEN afterwards"
}
listener --recv-only
rn ncsend 300 "RUN_STDIN=$T/bytes.in" "$NCAT" -n 127.0.0.1 "$OPEN"
eq "$RC" "0" "exit status of the ncat that sent"
endlistener "plain"
cmp "$T/nc.got" "$T/bytes.in" || { ls -l "$T/nc.got"; echo "SMOKE FAIL: ncat did not carry the file over"; exit 1; }
echo "ncat carried 100,000 bytes over"

# --exec: ncat -l takes one connection, starts answer.pl on it and ends when
# that has ended (netexec() in ncat_posix.c, whose select() is ended by
# SIGCHLD).
cp $R/nmap-answer.pl "$T/answer.pl"
echo "a question" > "$T/question.txt"
listener --exec "$PERL $T/answer.pl"
rn ncask 300 "RUN_STDIN=$T/question.txt" "$NCAT" -n 127.0.0.1 "$OPEN"
eq "$RC" "0" "exit status of the ncat that asked"
eq "$(cat "$T/ncask.out")" "answer to [a question] from [127.0.0.1] over [TCP]" "the answer of the program behind ncat --exec"
endlistener "with --exec"

# The same file over TLS. One EC key and a certificate for 127.0.0.1 that is
# its own authority, made here; the key is removed below and on every way
# out (stopall). ncat compares the name with the common name when the
# certificate has no DNS name (ncat_ssl.c).
seedwait "openssl req"
rn req 600 "SHLIB_PATH=$OSSLLIB" "$OSSL" req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
  -nodes -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 -days 2 \
  -keyout "$T/key.txt" -out "$T/cert.txt"
if [ "$RC" != 0 ] || [ ! -s "$T/cert.txt" ] || [ ! -s "$T/key.txt" ]; then
  echo "SMOKE FAIL: openssl req did not make the test certificate"
  exit 1
fi
chmod 600 "$T/key.txt"
seedwait "ncat -l --ssl"
listener --recv-only --ssl --ssl-cert "$T/cert.txt" --ssl-key "$T/key.txt"
seedwait "ncat --ssl"
rn ncssl 300 "RUN_STDIN=$T/bytes.in" "$NCAT" -n --ssl --ssl-verify --ssl-trustfile "$T/cert.txt" 127.0.0.1 "$OPEN"
eq "$RC" "0" "exit status of the ncat that sent over TLS"
endlistener "with --ssl"
rm -f "${T:?}/key.txt"
cmp "$T/nc.got" "$T/bytes.in" || { ls -l "$T/nc.got"; echo "SMOKE FAIL: ncat did not carry the file over TLS"; exit 1; }
echo "ncat carried 100,000 bytes over TLS"
bits
echo "prngd counts $BITS bits after $STARTS starts of OpenSSL's generator"
eq "$STARTS" "5" "starts of OpenSSL's generator by this recipe"

# 11. What the test left: no program, no file of its own in the working
# directory, in HOME, in root's home or in the temporary directories.
ours > "$T/ps.after"
cmp "$T/ps.before" "$T/ps.after" ||
  { echo "SMOKE FAIL: programs named nmap, ncat or nping:"; cat "$T/ps.after"; exit 1; }
tmpfiles > "$T/tmp.after"
cmp "$T/tmp.before" "$T/tmp.after" ||
  { echo "SMOKE FAIL: new files in /tmp or /var/tmp:"; cat "$T/tmp.after"; exit 1; }
if [ -d "$ROOTHOME/.nmap" ] || [ -d "$H/.nmap" ]; then
  echo "SMOKE FAIL: the test made a .nmap directory in $ROOTHOME or $H"
  exit 1
fi

# README.hpux, now that --iflist has been seen.
cat > "$P/share/doc/nmap/README.hpux" << EOF
Nmap $VER for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0
from https://nmap.org/dist/nmap-$VER.tar.bz2
by recipes/nmap/build.sh of the hpux-depots repository.

  /opt/nmap/bin/nmap    port scanner, version detection, scripts
  /opt/nmap/bin/ncat    netcat, with TLS
  /opt/nmap/bin/nping   packet generator and connect test

Scan only hosts and networks you may scan.

Licence: the Nmap Public Source License, in LICENSE beside this file. The
source was changed: hpux.patch beside this file is every change, dated.
The bundled libraries: 3rd-party-licenses.txt and licenses/.

What was tried, and what was not

  The build ran the three programs against 127.0.0.1 only: a connect scan
  (-sT), version detection, one script, XML output, ncat plain, with --exec
  and with --ssl, nping --tcp-connect. All of it uses ordinary sockets.

  NOT tried: everything that needs a raw packet or a capture. That is
  -sS -sU -sA -sN -sF -sX -sO -sI, -O, --traceroute, host discovery with
  ICMP or ARP (what root gets without -Pn), and every mode of nping but
  --tcp-connect. The code for them (libdnet through a raw socket and
  /dev/dlpi, libpcap through /dev/dlpi) is compiled in. A build that tried
  it would send packets into the network.

  As root nmap takes the raw ways by itself. To stay with what was tried:
      nmap --unprivileged -sT -Pn -n -p 22,80 192.0.2.10
  or set NMAP_UNPRIVILEGED=1 in the environment.
  No program here has a setuid bit; the raw ways are for root.

  127.0.0.1: only with -sT -Pn or --unprivileged. The loopback of HP-UX is
  not a DLPI device, so nothing can be captured on lo0.

  nmap --iflist prints the interfaces and routes the raw ways would use.
  $IFSAY
  $ROSAY

On this system

  - Names: nmap reads /etc/hosts and /etc/resolv.conf by itself and asks the
    name servers there directly. -n switches the reverse lookups off.
  - IPv6: this kernel has none. -6 ends with an error from the kernel.
  - Random numbers: 11.11 has no /dev/urandom. nmap and nping seed their own
    generator from the time of day and the process id. The order of the
    ports is mixed well enough; source ports, sequence numbers and packet
    data can be guessed. TLS is another matter: OpenSSL takes its seed from
    prngd (/var/run/egd-pool), and so do "nmap -sV" and "nmap --script"
    each time they start, also when no TLS is spoken. A loop of many such
    runs can empty prngd, and sshd refuses logins then.
  - Descriptors: a process starts with a limit of 60 open files here. nmap
    raises it for itself to the hard limit (the kernel parameter
    maxfiles_lim) and keeps ten below it in a connect scan.
  - ncat --ssl --ssl-verify trusts /opt/nmap/share/ncat/ca-bundle.crt, the
    list of public certificate authorities that comes with ncat, dated by
    this release. --ssl-trustfile names another file.
  - Libraries: OpenSSL 3.5.10, libpcap 1.10.7, PCRE2 10.49, zlib 1.3.2,
    Lua 5.4.9, libssh2 1.11.1, liblinear, libdnet and libstdc++ are linked
    in. nmap and nping load HP's libnm besides the libc.
  - Lua: os.date knows no %F, %g, %G and %z here.
  - Not in this depot: zenmap and ndiff (Python), the translated manual
    pages.

Files

  /opt/nmap/share/nmap     nmap-services and the other tables, scripts/,
                           nselib/. A directory .nmap in the home directory
                           of the user, as the password file has it, comes
                           first.
  nmap writes no file unless an -o option names one.
EOF
chmod 644 "$P/share/doc/nmap/README.hpux"

# The files of the test go, by name.
for f in nmap-services nmap-protocols nmap-rpc nmap-mac-prefixes nmap-service-probes \
    nse_main.lua nselib scripts/script.db; do
  rm -f "${V:?}/$f"
done
gone "$V/scripts"
gone "$V"
gone "$W"
gone "$H"
for f in probe probe-cxx version list connect xml banner script nping iflist badoption \
    badport ncversion ncsend ncask req ncssl; do
  rm -f "${T:?}/$f.out" "${T:?}/$f.err"
done
for f in env.out env.want env.sorted env.wanted connect.txt srv.log srv.out srv.err \
    listen.txt man.tmp man.err man.txt man.body names.c names.cxx stdint-test.c \
    stdint-test.o stdint.txt probe probe-cxx probe.cc two-lines.txt libs.txt libs.line \
    files.want files.wanted files.txt strings.txt ps.before ps.after tmp.before \
    tmp.after egd.txt with.txt list.want list.got ports.want ports.got smoke-hello.nse \
    both.txt bytes.in bytes.txt nc.got nc.err answer.pl question.txt cert.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
gone "$T"
echo "== smoke test passed: $(date)"

# ---------------------------------------------------------------------
# The gates of every depot, and the depot. swpackage and swlist get the HOME
# and the TMPDIR the recipe was started with.
HOME=$HOME0
export HOME
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
# No path of the build tree in a staged file.
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P" ||
  { echo "FAIL: the staged files above name a directory of the build tree"; exit 1; }
rc=0
"$PERL" $TOOLS/man-scan.pl "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: man-scan.pl: exit status $rc (1: it lists a page above; 2: it read no page)"
  exit 1
fi
# Each page printed once the way HP's man does it: no message, and its last
# section heading is there.
"$PERL" $TOOLS/man-check.pl "$P"
# No object of the tree calls the printf family of the libc: a format of
# C99 could come from anywhere, the scripts' string.format included.
rc=0
sh $TOOLS/depot-printf.sh -t "$SRC" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: depot-printf.sh -t: exit status $rc (1: the objects above; 2: it looked at none)"
  exit 1
fi
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "FAIL: depot-deps.sh: exit status $rc; the programs above load a library from outside /usr/lib"
  exit 1
fi
sh $TOOLS/depot-printf.sh "$P" || { echo "FAIL: depot-printf.sh"; exit 1; }
sh $TOOLS/depot-pread.sh "$P" || { echo "FAIL: depot-pread.sh"; exit 1; }

cp $R/nmap.psf "$PSF"
for cs in nmap.configure nmap.unconfigure; do
  cp $R/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/nmap-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$SRC/swlist-files.out" 2>&1 || {
  tail -n 20 "$SRC/swlist-files.out"
  echo "FAIL: swlist -d -l file -s $DEPOT"
  exit 1
}
for f in bin/nmap bin/ncat bin/nping share/man/man1/nmap.1 share/man/man1/ncat.1 \
    share/man/man1/nping.1 share/doc/nmap/README.hpux share/doc/nmap/LICENSE \
    share/ncat/ca-bundle.crt share/nmap/nmap-service-probes share/nmap/nse_main.lua \
    share/nmap/scripts/script.db share/nmap/nselib/stdnse.lua \
    share/nmap/nselib/data/passwords.lst; do
  # The first field of a line is the name; swlist puts a tab behind it.
  if ! awk -v n="$PREFIX/$f" '$1 == n { found = 1 } END { exit found ? 0 : 1 }' "$SRC/swlist-files.out"; then
    grep "$PREFIX/" "$SRC/swlist-files.out" | head -n 40 || true
    echo "FAIL: the depot does not list $PREFIX/$f"
    exit 1
  fi
done
# 839 files: 3 programs, 620 of scripts/, 186 of nselib/, 9 tables, 1 list of
# authorities, 3 pages, 17 documents.
find "$STAGE" -type f -print | wc -l
if [ -d "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
cp /build/depots/nmap-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/nmap-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/nmap-build.status
trap - EXIT

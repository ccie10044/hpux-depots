#!/usr/bin/sh
# Monitoring Plugins 3.0.3 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0.
#
# The checks the NRPE depot does not ship: its sample configuration names
# check_users, check_load, check_disk and check_procs. Everything goes under
# /opt/monplugins. The depot starts nothing, makes no link and changes
# nothing outside that directory. A port of the recipe for 2.4.0. Releases
# 3.0.1 to 3.0.3 fix security faults, one of them the use of sudo in
# check_mailq.
#
# Sources:
#   monitoring-plugins-3.0.3.tar.gz, 3006770 bytes,
#     sha256 a1df32ef4791defd5418907b54be1549c81598fd02e339c4595d2d26107b3280
#     https://distfiles.gentoo.org/ (www.monitoring-plugins.org did not answer).
#     Upstream's own archive with its configure. FreeBSD's and OpenBSD's
#     distinfo and Homebrew's formula publish the same sha256.
#   uriparser-1.0.3.tar.xz, 203388 bytes,
#     sha256 a327e438e238d6c9093f1845acc44dec20d4264639a3de1f3caf0927bd852e3b
#     https://github.com/uriparser/uriparser/releases/download/uriparser-1.0.3/
#     FreeBSD's distinfo of net/uriparser publishes the same sha256 and size.
#
# Staged on the build host:
#   /sd/xfer/src/ the two archives
#   /sd/xfer/recipes/build-monplugins.sh (this file), monplugins.psf,
#     monplugins.configure, monplugins.unconfigure
#   /sd/xfer/recipes/monplugins-<file> for hpux.patch, probe.c, compat.h,
#     strndup.c, sleeper.c, run.pl, srv.pl, agent.pl
#   /sd/xfer/tools/ hpuxc99.*, make-implicit.sh, egd-level.pl and the gates
# Built before by their own recipes: openssl, zlib, curl (staged trees, or the
# installed depots), stunnel, net-snmp (its build tree under /build/src, for
# libnetsnmp.a and the headers, which the depot does not ship), fping
# (installed).
#
# Decisions:
#
#  1. The plugins. T: the smoke test ran it against something it can judge.
#     V: only its answer to -V was read. N: never started.
#       T  check_cluster check_curl check_disk check_dummy check_fping
#          check_http check_icmp check_load check_ping check_procs check_smtp
#          check_snmp check_ssh check_swap check_tcp check_users negate
#          urlize check_file_age check_log
#       V  check_by_ssh check_dns check_hpjd check_mrtg check_mrtgtraf
#          check_nagios check_ntp_peer check_ntp_time check_real check_time
#          check_ups, the 11 links to check_tcp, check_ircd check_mailq
#          check_rpc
#       N  check_dhcp (it broadcasts)
#     Release 3 has no check_nt, check_ntp, check_nwstat and check_overcr.
#     check_http is deprecated and check_curl replaces it. Both are shipped:
#     check_curl starts OpenSSL's random generator at every request, also
#     without TLS (libcurl does), and check_http only with -S.
#     Compiled and not shipped: check_apt (no apt here; it is in the fixed
#     list of the Makefile).
#     Not compiled: check_dig, check_game (no dig, no qstat on the host),
#     check_mysql, check_mysql_query, check_pgsql, check_ldap, check_radius,
#     check_dbi (no such library), check_ide_smart (Linux), pst3 (3).
#     Scripts not shipped: check_ifstatus, check_ifoperstatus (Net::SNMP is
#     not installed), check_uptime (reads /proc/uptime), check_sensors
#     (lm_sensors), check_disk_smb (smbclient), check_flexlm (lmstat),
#     check_oracle, check_mssql, check_breeze, check_wave.
#  2. Paths. configure looks for each program and runs some of them:
#     nslookup, ping, ps, swapinfo and "fping --version". Every path is given,
#     or its cache variable is set empty, and then configure runs only the
#     compiler, its own test programs, "/opt/fping/sbin/fping --version",
#     uname, date, perl (-M"Net::SNMP 3.6"), "cat /proc/meminfo" and the usual
#     text tools. Nothing goes to the network and no name is looked up. The
#     lines of config.h are compared below.
#  3. pst3 reads the process table of Solaris and is neither built nor named.
#     check_procs runs "UNIX95=1 ps -eo ..." through env; the columns rss and
#     etime do not exist in that ps, so --metric=RSS and ELAPSED have nothing
#     to look at, and ps cuts long argument lists.
#  4. check_icmp and check_dhcp open a raw socket or /dev/dlpi. They are
#     shipped without the setuid bit, so only root can use them; a sudo rule
#     is the owner's to write. "make install" would set the bit and is not
#     run (8).
#  5. hpux.patch (25 hunks, each with a comment) and compat.h/strndup.c for
#     strndup(), strnlen(), strtoll() and strtoull(), which the 11.11 libc has
#     not got. The rest that is missing comes from the gnulib files of the
#     package. The printf family is tools/hpuxc99.c. Static only, no threads.
#     Of the 20 hunks for 2.4.0 these are gone: SHA-256 in lib/utils_base (the
#     names of state files are made in check_snmp now, the only program that
#     has any, and it holds OpenSSL anyway), INFINITY and the uninitialised
#     rtmin in check_icmp, one of check_disk, and the old ones of check_swap,
#     where another fault took their place (the total was not added up on this
#     path).
#  6. Libraries, all static. OpenSSL 3.5.10 in check_curl check_http
#     check_smtp check_snmp check_tcp and the links to check_tcp; libcurl
#     8.24.0, zlib 1.4 and uriparser 1.0.3 in check_curl; Net-SNMP 5.9.5.2 in
#     check_snmp. configure and make see directories of links that hold these
#     archives and nothing else, because ld prefers a .sl beside an .a.
#       - curl-config is a stand-in: the real one names -pthread, which no
#         object of our libcurl.a needs, and the directories of the depots.
#         -lxnet stays: libcurl.a calls the X/Open socket functions.
#       - uriparser has CMake only. Its 29 files need two macros and one
#         header of three lines, so they are compiled by hand below.
#       - net-snmp-config is never run. Its --cflags and --libs name what the
#         net-snmp build needed; the make line gives check_snmp its own.
#  7. No NLS. The kernel has no IPv6. --without-ipv6 only keeps configure from
#     running "ping -A inet6" to learn its options; the plugins keep IPv6, so
#     hpux.patch makes AF_INET the default of the plugins and turns AF_UNSPEC
#     into AF_INET where they ask for an address. libcurl has IPv6 compiled in
#     and tries an AF_INET6 socket once before it uses one.
#  8. The files are copied by name. Upstream's install would make check_icmp
#     and check_dhcp setuid root.
#  9. --extra-opts is compiled in. A plugin reads an .ini file only when the
#     option is given (lib/extra_opts.c), so the runs of the test read none.
# 10. The targets run are "all" in gl, lib, plugins/picohttpparser, plugins,
#     plugins-root and plugins-scripts. None of them starts a test, a download
#     or help2man. The top level is not used: it would write ChangeLog and
#     THANKS. lib/tests and tap are left out.
#
# The package's own tests: plugins/t, plugins-root/t and plugins-scripts/t
# take hosts and services to ask from NPTest.pm and reach the network, and
# four .t files under plugins/tests start perl servers. Not run. Four of the
# unit tests in lib/tests need nothing but themselves and tap/tap.c, which is
# in the archive: recipes/monplugins/check.sh runs them after this build.
#
# Name lookups: getaddrinfo() of the plugins goes through hpux.patch, which
# asks with AI_NUMERICHOST first, so an address in digits never reaches
# /etc/nsswitch.conf ("hosts: files dns"). The test gives digits only; the
# one name in it (check_http -H) is a header when -I is there.
#
# The test starts OpenSSL's random generator five times, which is the limit:
# openssl req, stunnel, check_http -S, check_curl, check_snmp.
set -e
BGV=
BGS=
BGX=
BGA=
T=
stopall() {
  for p in $BGA $BGX $BGS $BGV; do
    kill "$p" 2> /dev/null || true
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
  [ -z "$T" ] || rm -f "${T:?}/key.txt" || true
}
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/monplugins-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM
VER=3.0.3
TARSUM=a1df32ef4791defd5418907b54be1549c81598fd02e339c4595d2d26107b3280
TARBALL=/sd/xfer/src/monitoring-plugins-${VER}.tar.gz
URIVER=1.0.3
URISUM=a327e438e238d6c9093f1845acc44dec20d4264639a3de1f3caf0927bd852e3b
URIBALL=/sd/xfer/src/uriparser-${URIVER}.tar.xz
SRC=/build/src/monitoring-plugins-${VER}
URISRC=/build/src/uriparser-${URIVER}
STAGE=/build/pkg/monplugins-${VER}
DEPOT=/build/depots/monplugins-${VER}
PSF=/build/src/monplugins.psf
P="$STAGE/opt/monplugins"
X="$P/libexec"
DOC="$P/share/doc/monplugins"
T=/build/tmp/monplugins-smoke-check.$$
H="$T/home"
K=/build/src/monplugins-compat
C99=/build/src/monplugins-hpuxc99
R=/sd/xfer/recipes
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
FPING=/opt/fping/sbin/fping
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib
CURL=/build/pkg/curl-8.24.0/opt/curl
[ -f "$CURL/lib/libcurl.a" ] || CURL=/opt/curl
NSNMP=/build/src/net-snmp-5.9.5.2
OSSL=/opt/openssl/bin/openssl
OSSLLIB=/opt/openssl/lib/pa1.1
if [ ! -x "$OSSL" ]; then
  OSSL=/build/pkg/openssl-3.5.10/opt/openssl/bin/openssl
  OSSLLIB=/build/pkg/openssl-3.5.10/opt/openssl/lib/pa1.1
fi
STUNNEL=/build/pkg/stunnel-5.83/opt/stunnel/bin/stunnel
[ -x "$STUNNEL" ] || STUNNEL=/opt/stunnel/bin/stunnel

# What the depot ships. The compiled plugins, the names that are links to
# check_tcp, and the scripts.
COMPILED="check_by_ssh check_cluster check_curl check_dhcp check_disk check_dns
 check_dummy check_fping check_hpjd check_http check_icmp check_load check_mrtg
 check_mrtgtraf check_nagios check_ntp_peer check_ntp_time check_ping
 check_procs check_real check_smtp check_snmp check_ssh check_swap check_tcp
 check_time check_ups check_users negate urlize"
LINKS="check_clamd check_ftp check_imap check_jabber check_nntp check_nntps
 check_pop check_simap check_spop check_ssmtp check_udp"
PERLPLUGINS="check_file_age check_ircd check_mailq check_rpc"
DOCS="ACKNOWLEDGEMENTS AUTHORS COPYING FAQ NEWS README REQUIREMENTS SUPPORT THANKS"
# The commands compiled in.
PSCMD="/usr/bin/env UNIX95=1 /usr/bin/ps -eo 'state uid pid ppid vsz pcpu comm args'"
PSFMT="%s %d %d %d %d %f %s %n"
PSVARS="procstat,&procuid,&procpid,&procppid,&procvsz,&procpcpu,procprog,&pos"
SWAPFMT="%*s %lf %*d %lf"

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# The two site files configure reads for the prefix it is given. The plugins
# read nothing of the installed prefix by themselves: the scripts take
# utils.pm and utils.sh from the directory they are started from.
for f in /opt/monplugins/share/config.site /opt/monplugins/etc/config.site; do
  if [ -e "$f" ] || [ -h "$f" ]; then
    echo "REFUSE: $f exists, and configure with --prefix=/opt/monplugins would read it. Move the file away for the build."
    exit 1
  fi
done
umask 022
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES || true
# What configure, make, gzip and xz would take from the environment of
# whoever started the build.
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL GZIP XZ_OPT XZ_DEFAULTS || true
unset CPP PKG_CONFIG PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKGCONFIG || true
unset LIBCURL LIBCURL_CPPFLAGS URIPARSER URIPARSER_CPPFLAGS || true

# Everything the build, the smoke test and the packaging use is asked for
# here, before the compile.
for f in "$TARBALL" "$URIBALL" $R/monplugins.psf $R/monplugins.configure $R/monplugins.unconfigure \
    $R/monplugins-hpux.patch $R/monplugins-probe.c $R/monplugins-compat.h \
    $R/monplugins-strndup.c $R/monplugins-sleeper.c $R/monplugins-run.pl \
    $R/monplugins-srv.pl $R/monplugins-agent.pl \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c /sd/xfer/tools/hpuxc99.h \
    /sd/xfer/tools/hpuxc99-iconv.c /sd/xfer/tools/hpuxc99-test.c \
    /sd/xfer/tools/egd-level.pl /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-pread.sh \
    /sd/xfer/tools/depot-printf.sh /sd/xfer/tools/depot-pstat.sh \
    /sd/xfer/tools/depot-fnmatch.sh /sd/xfer/tools/depot-iconv.sh \
    /sd/xfer/tools/depot-buildpaths.pl; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing (the helpers of recipes/monplugins are staged as /sd/xfer/recipes/monplugins-<file>, the tools under /sd/xfer/tools)"
    exit 1
  fi
done
for f in "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h" \
    "$ZLIB/lib/libz.a" "$ZLIB/include/zlib.h" \
    "$CURL/lib/libcurl.a" "$CURL/bin/curl-config" \
    "$CURL/include/curl/curl.h" "$CURL/include/curl/curlver.h" \
    "$NSNMP/snmplib/.libs/libnetsnmp.a" "$NSNMP/include/net-snmp/net-snmp-config.h" \
    "$NSNMP/include/net-snmp/net-snmp-includes.h" "$NSNMP/COPYING"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing. The static libraries come from recipes/openssl, recipes/zlib, recipes/curl and recipes/net-snmp; the last one has to have left its build tree $NSNMP, because its depot ships no library."
    exit 1
  fi
done
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$XZ" "$FPING" "$OSSL" "$STUNNEL" /usr/contrib/bin/gzip \
    /usr/bin/patch /usr/bin/env /usr/bin/sh /usr/bin/sleep /usr/bin/cat /usr/bin/id \
    /usr/bin/ps /usr/bin/bdf /usr/bin/uptime /usr/bin/diff /usr/sbin/ping /usr/sbin/swapinfo \
    /usr/ccs/bin/nm /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for n in netstat cksum awk sed find sort uniq cmp wc tr head tail ls chmod \
    grep date ar uname basename who; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run.pl srv.pl agent.pl; do
  "$PERL" -c $R/monplugins-$f || { echo "REFUSE: perl does not take $R/monplugins-$f"; exit 1; }
done
"$PERL" -MDigest::SHA -MPOSIX -MSocket -MIO::Socket::INET -MIO::Select -MIO::Socket::IP -MFile::stat -MEnglish -MGetopt::Long -e 1 ||
  { echo "REFUSE: $PERL has not got one of Digest::SHA, POSIX, Socket, IO::Socket::INET, IO::Select, IO::Socket::IP, File::stat, English, Getopt::Long, which the checks and the perl plugins use"; exit 1; }
if [ "$(/usr/bin/id -u)" != "0" ]; then
  echo "REFUSE: not root. swpackage needs it, and check_icmp opens a raw socket."
  exit 1
fi
if ! "$PERL" -e 'my @pw = getpwnam("bin"); exit(@pw && $pw[2] != 0 ? 0 : 1)'; then
  echo "REFUSE: no user bin, or bin is uid 0. The smoke test runs check_icmp once as that user."
  exit 1
fi
if ! "$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' /var/run/egd-pool; then
  echo "REFUSE: /var/run/egd-pool is not a socket: prngd is not running. The OpenSSL in the plugins takes its seed from there."
  exit 1
fi
# The releases the depot's description names.
OV=$(sed -n 's/^ *# *define  *OPENSSL_VERSION_TEXT  *"\(.*\)" *$/\1/p' "$SSL/include/openssl/opensslv.h")
CV=$(sed -n 's/^ *# *define  *LIBCURL_VERSION  *"\(.*\)" *$/\1/p' "$CURL/include/curl/curlver.h")
ZV=$(sed -n 's/^ *# *define  *ZLIB_VERSION  *"\(.*\)" *$/\1/p' "$ZLIB/include/zlib.h")
SV=$(sed -n 's/^ *# *define  *PACKAGE_VERSION  *"\(.*\)" *$/\1/p' "$NSNMP/include/net-snmp/net-snmp-config.h")
echo "OpenSSL [$OV] from $SSL"
echo "libcurl [$CV] from $CURL"
echo "zlib [$ZV] from $ZLIB"
echo "Net-SNMP [$SV] from $NSNMP"
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: monplugins.psf says OpenSSL 3.5.10"; exit 1 ;;
esac
if [ "$CV|$ZV|$SV" != "8.24.0|1.4|5.9.5.2" ]; then
  echo "REFUSE: monplugins.psf says libcurl 8.24.0, zlib 1.4 and Net-SNMP 5.9.5.2"
  exit 1
fi
# gcc 4.6.1 compiled libcurl.a; without this flag it loads words through odd
# pointers (recipes/curl, recipes/git).
if ! "$CURL/bin/curl-config" --configure | grep -e '-fno-tree-sra' > /dev/null; then
  echo "REFUSE: $CURL/lib/libcurl.a was not compiled with -fno-tree-sra (curl-config --configure does not name it). Run the curl recipe first."
  exit 1
fi
for w in NETSNMP_USE_OPENSSL HAVE_AES NETSNMP_DRAFT_BLUMENTHAL_AES_04; do
  if ! grep "^#define $w 1\$" "$NSNMP/include/net-snmp/net-snmp-config.h" > /dev/null; then
    echo "REFUSE: $NSNMP was configured without $w: check_snmp would have no SNMPv3 privacy"
    exit 1
  fi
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
# stopit <pid> <what> <its output>: SIGTERM to that process and to no other.
# Its exit status goes to STATUS.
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
# waitconn <n>: up to 30 seconds for the line of connection <n> in the
# stand-in server's log, which is left in conn.txt.
waitconn() {
  n=0
  while ! grep "^CONN $1 " stand-in-server.log > conn.txt 2> /dev/null; do
    if [ $n -ge 30 ]; then
      cat stand-in-server.log
      echo "SMOKE FAIL: the stand-in server's log has no line for its connection $1 after 30 seconds"
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
  cat conn.txt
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
# within <a> <b> <percent> <what>: two numbers that differ by that much at
# most.
within() {
  if ! echo "$1 $2 $3" | awk '{ d = $1 - $2; if (d < 0) d = -d; if (NF == 3 && $2 > 0 && d * 100 <= $2 * $3) ok = 1 } END { if (ok) exit 0; exit 1 }'; then
    echo "SMOKE FAIL: $4: [$1] and [$2] differ by more than $3 percent"
    exit 1
  fi
}
# bits: BITS becomes what prngd counts. seedwait <what>: up to ten minutes
# for 8,192 bits, so that a login (2,048) still gets its seed after the
# start of OpenSSL that follows.
bits() {
  rc=0
  "$PERL" $R/monplugins-run.pl 30 "$T" "$H" "$PERL" /sd/xfer/tools/egd-level.pl /var/run/egd-pool > egd.txt 2>&1 || rc=$?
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
# host <file> <what> <command>...: a program of the system whose output the
# plugins read, run the way the test runs everything. It has to end with 0
# and write nothing to standard error: check_swap, check_load and
# check_procs answer WARNING when it does.
host() {
  hfile=$1
  hwhat=$2
  shift 2
  rc=0
  "$PERL" $R/monplugins-run.pl 60 "$T" "$H" "$@" > "$hfile" 2> host.err || rc=$?
  if [ "$rc" != 0 ] || [ -s host.err ]; then
    cat "$hfile" host.err
    echo "FAIL: $hwhat ended with $rc or wrote to standard error"
    exit 1
  fi
}

# Checksums. cksum is the system's own; sha256 through perl's Digest::SHA.
# checked <archive> <cksum and size> <sha256>
checked() {
  eq "$(cksum < "$1" | awk '{ print $1, $2 }')" "$2" "cksum and size of $1"
  sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$1" 2> /dev/null) || sum=
  eq "$sum" "$3" "sha256 of $1"
}
checked "$TARBALL" "1764585226 3006770" "$TARSUM"
checked "$URIBALL" "4228028816 203388" "$URISUM"

for d in "$SRC" "$URISRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
chmod 755 "$T"
mkdir "$H"
chmod 700 "$H"
# In two steps: a pipeline would hide a failure of gzip or xz.
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar" || { echo "FAIL: gzip did not decompress $TARBALL"; exit 1; }
"$GTAR" -xf "$T/src.tar" -C /build/src || { echo "FAIL: tar did not unpack $TARBALL into /build/src"; exit 1; }
"$XZ" -dc "$URIBALL" > "$T/src.tar" || { echo "FAIL: xz did not decompress $URIBALL"; exit 1; }
"$GTAR" -xf "$T/src.tar" -C /build/src || { echo "FAIL: tar did not unpack $URIBALL into /build/src"; exit 1; }
rm -f "${T:?}/src.tar"
for f in "$SRC/configure" "$SRC/release" "$SRC/config.h.in" "$SRC/gl/Makefile.in" \
    "$SRC/lib/Makefile.in" "$SRC/plugins/Makefile.in" \
    "$SRC/plugins/picohttpparser/Makefile.in" "$SRC/plugins-root/Makefile.in" \
    "$SRC/plugins-scripts/Makefile.in" "$SRC/plugins/check_curl.c" \
    "$SRC/plugins/check_snmp.c" "$SRC/plugins-root/check_icmp.c" \
    "$SRC/plugins-scripts/utils.pm.in" "$SRC/plugins-scripts/utils.sh.in" \
    "$URISRC/include/uriparser/Uri.h" "$URISRC/src/UriParse.c" \
    "$URISRC/COPYING.BSD-3-Clause"; do
  if [ ! -f "$f" ]; then
    echo "FAIL: the archives did not unpack to $f"
    exit 1
  fi
done
for f in $DOCS; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive has no $f"
    exit 1
  fi
done

# What configure and the links see of the libraries: directories of links to
# the archives, and nothing else in them. A directory with a .sl beside the
# .a would give the shared library.
# linked <directory under $K> <where the files are> <file>...
linked() {
  ldir=$1
  lfrom=$2
  shift 2
  mkdir -p "$K/$ldir"
  for a in "$@"; do
    [ ! -h "$K/$ldir/$a" ] || rm -f "${K:?}/$ldir/$a"
    ln -s "$lfrom/$a" "$K/$ldir/$a"
  done
  eq "$(ls "$K/$ldir" | wc -l | tr -d ' ')" "$#" "files in $K/$ldir"
}
linked ssl/lib "$SSL/lib/pa1.1" libssl.a libcrypto.a
linked z/lib "$ZLIB/lib" libz.a
linked curl/lib "$CURL/lib" libcurl.a
linked netsnmp/lib "$NSNMP/snmplib/.libs" libnetsnmp.a
mkdir -p "$K/curl/bin" "$K/uri/lib" "$K/uri/obj" "$K/uri/config" "$K/shim/sys"
for w in ssl curl uri; do
  [ ! -h "$K/$w/include" ] || rm -f "${K:?}/$w/include"
done
ln -s "$SSL/include" "$K/ssl/include"
ln -s "$CURL/include" "$K/curl/include"
ln -s "$URISRC/include" "$K/uri/include"
# The words that link check_curl and check_snmp. libxnet: libcurl.a calls the
# X/Open socket functions (curl-config --static-libs names it too).
CURLLIBS="-L$K/curl/lib -lcurl -L$K/ssl/lib -lssl -lcrypto -L$K/z/lib -lz -lxnet"
SNMPLIBS="-L$K/netsnmp/lib -lnetsnmp -L$K/ssl/lib -lcrypto -lm"
# Net-SNMP's headers include <sys/select.h> because its own build had this
# file, and declare strtoull() when the program does not say it has one:
# compat.h makes that name a macro of <inttypes.h>. The other two macros are
# answers of the configure of the plugins, which does not see these headers.
# scapi.h of Net-SNMP includes headers of the OpenSSL that Net-SNMP was built
# with.
SNMPINC="-I$NSNMP/include -I$K/ssl/include -I$K/shim -DHAVE_STRTOULL=1 -DHAVE_USM_DES_PRIV_PROTOCOL=1 -DHAVE_USM_AES_PRIV_PROTOCOL=1"
cat > "$K/shim/sys/select.h" << 'EOF'
#include <sys/types.h>
#include <sys/time.h>
EOF
cat > "$K/curl/bin/curl-config" << EOF
#!/usr/bin/sh
# Written by recipes/monplugins/build.sh: the questions the configure script
# of the Monitoring Plugins asks, answered for the static libcurl.
case "\$1" in
  --version) echo "libcurl $CV" ;;
  --cflags) echo "-I$K/curl/include" ;;
  --libs) echo "$CURLLIBS" ;;
  --feature) echo SSL ;;
  --protocols) echo HTTP; echo HTTPS ;;
  *) echo "curl-config of recipes/monplugins: no answer to \$1" >&2; exit 1 ;;
esac
EOF
chmod 755 "$K/curl/bin/curl-config"

cd "$T"
ulimit -c 0

# ---------------------------------------------------------------------------
# Cheap steps nobody has seen on this host come before the compile.
#
# 1. hpux.patch. HP's patch leaves a .orig beside each file. Every hunk has
# the name of the patch in its comment.
echo "== patch: $(date)"
cd "$SRC"
/usr/bin/patch -p0 < $R/monplugins-hpux.patch \
  || { echo "FAIL: /usr/bin/patch did not apply recipes/monplugins/hpux.patch"; exit 1; }
for w in gl/mountlist.c:1 plugins/netutils.h:2 plugins/netutils.c:4 plugins/check_tcp.c:1 \
    plugins/check_ntp_time.c:1 plugins/check_swap.d/swap.c:1 plugins/check_disk.c:2 \
    plugins/check_smtp.c:2 plugins/check_curl.d/check_curl_helpers.c:2 \
    plugins/check_snmp.d/check_snmp_helpers.c:2 plugins-root/check_dhcp.c:1 \
    plugins-root/check_icmp.c:5 plugins-scripts/check_log.sh:2; do
  f=$(echo "$w" | sed 's/:.*//')
  c=$(echo "$w" | sed 's/.*://')
  if [ -f "$f.rej" ]; then
    echo "FAIL: recipes/monplugins/hpux.patch left $f.rej"
    exit 1
  fi
  eq "$(grep -c 'recipes/monplugins/hpux.patch' "$f" || true)" "$c" "comments of hpux.patch in $f"
done
cd "$T"

# 2. The C99 printf family, built and tried by its own script, and the two
# string functions.
echo "== hpuxc99 and strndup: $(date)"
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" || { echo "FAIL: tools/hpuxc99.sh"; exit 1; }
cd "$T"
cp $R/monplugins-compat.h "$K/hpux-compat.h"
"$CC" -O2 -c -o "$K/strndup.o" $R/monplugins-strndup.c || { echo "FAIL: recipes/monplugins/strndup.c does not compile"; exit 1; }
[ ! -f "$K/libmpcompat.a" ] || rm -f "${K:?}/libmpcompat.a"
ar rc "$K/libmpcompat.a" "$K/strndup.o" || { echo "FAIL: ar did not make $K/libmpcompat.a"; exit 1; }
for f in "$C99/hpuxc99.h" "$C99/libhpuxc99.a" "$K/libmpcompat.a" "$K/hpux-compat.h"; do
  if [ ! -f "$f" ]; then
    echo "FAIL: no $f"
    exit 1
  fi
done
# The flags of every compile and every link. _PSTAT64: the 32-bit pstat calls
# fail now and then on the 64-bit kernel (tools/depot-pstat.sh).
INC="-include $C99/hpuxc99.h -include $K/hpux-compat.h -D_PSTAT64"
LDF="-L$C99 -L$K"
# -lm for every program: cJSON in lib/libmonitoringplug.a calls isinf(),
# which is _Isinf() in HP's libm, and the Makefile gives -lm to three only.
OWNLIBS="-lmpcompat -lhpuxc99 -lm"

# 3. uriparser. CMake would write UriConfig.h with a version and two answers.
# Without URI_NO_UNICODE it compiles each function a second time for wchar_t.
echo "== uriparser: $(date)"
cat > "$K/uri/config/UriConfig.h" << EOF
/* recipes/monplugins/build.sh: HAVE_WPRINTF and HAVE_REALLOCARRAY stay
   undefined. The library then multiplies and calls realloc() itself. */
#define PACKAGE_VERSION "$URIVER"
EOF
eq "$(ls "$URISRC"/src/*.c | wc -l | tr -d ' ')" "29" "C files of uriparser"
[ ! -f "$K/uri/lib/liburiparser.a" ] || rm -f "${K:?}/uri/lib/liburiparser.a"
cp /dev/null uri.cc
for f in "$URISRC"/src/*.c; do
  o="$K/uri/obj/$(basename "$f" .c).o"
  "$CC" -O2 $INC -DURI_LIBRARY_BUILD -DURI_NO_UNICODE -I"$K/uri/config" -I"$URISRC/include" \
    -I"$URISRC/src" -c -o "$o" "$f" >> uri.cc 2>&1 || {
    cat uri.cc
    echo "FAIL: $f does not compile"
    exit 1
  }
  ar rc "$K/uri/lib/liburiparser.a" "$o" || { echo "FAIL: ar did not take $o"; exit 1; }
done
cat uri.cc
eq "$(grep -c 'implicit declaration' uri.cc || true)" "0" "calls without a declaration in uriparser"
eq "$(ls "$K/uri/lib" | wc -l | tr -d ' ')" "1" "files in $K/uri/lib (liburiparser.a)"

# 4. The probe (its head says what it asks), compiled and linked as the
# plugins will be, the headers of check_dhcp.c by themselves, and the three
# libraries of check_curl and check_snmp in one program. A failure here is
# the failure of the plugin some hours later.
echo "== probe: $(date)"
"$CC" -O2 $INC -o probe $R/monplugins-probe.c $LDF $OWNLIBS > probe.cc 2>&1 || {
  cat probe.cc
  echo "FAIL: recipes/monplugins/probe.c does not compile or link. It uses the headers and calls of the system that the plugins use."
  exit 1
}
"$CC" -O2 $INC -DPROBE_DHCP_HEADERS -c -o probe-dhcp.o $R/monplugins-probe.c >> probe.cc 2>&1 || {
  cat probe.cc
  echo "FAIL: the headers of plugins-root/check_dhcp.c do not compile (probe.c, -DPROBE_DHCP_HEADERS)"
  exit 1
}
"$CC" -O2 $INC -DPROBE_LIBS "-I$K/curl/include" "-I$K/uri/include" $SNMPINC \
  -o probe-libs $R/monplugins-probe.c $LDF "-L$K/netsnmp/lib" -lnetsnmp \
  "-L$K/uri/lib" -luriparser $CURLLIBS -lm $OWNLIBS >> probe.cc 2>&1 || {
  cat probe.cc
  echo "FAIL: a program with the headers and archives of libcurl, uriparser and Net-SNMP does not compile or link (probe.c, -DPROBE_LIBS)"
  exit 1
}
cat probe.cc
sh /sd/xfer/tools/make-implicit.sh probe.cc || {
  echo "FAIL: probe.c called a function with a 64-bit argument or result without a declaration"
  exit 1
}
for p in probe probe-libs; do
  rc=0
  "$PERL" $R/monplugins-run.pl 60 "$T" "$H" "$T/$p" > $p.txt 2> probe.err || rc=$?
  cat $p.txt probe.err
  if [ "$rc" != 0 ]; then
    echo "FAIL: $p ended with $rc. A line \"probe: FAIL\" above says which assumption of the recipe or of hpux.patch is wrong on this host."
    exit 1
  fi
  eq "$(tail -n 1 $p.txt)" "probe: done" "the last line of $p"
  # The directories of the link line must not stay in a program: the depot's
  # programs are linked with the same ones (gate at the end).
  "$PERL" /sd/xfer/tools/depot-buildpaths.pl -v -a "$T/$p" "$T/$p" || {
    echo "FAIL: tools/depot-buildpaths.pl on $p: a program linked this way names a directory of the build"
    exit 1
  }
done
has probe.txt '^probe: off_t has 8 bytes$' "the size of off_t"
has probe.txt '^probe: swapinfo line: 2 values, 3072 and 3072$' "the probe's reading of a line of swapinfo"
has probe.txt '^probe: ps line: 7 values, uid 0 pid 1234 ppid 1 vsz 420 cpu 0\.02 prog mpsleeptest, the arguments at [0-9][0-9]*$' "the probe's reading of a line of ps"
has probe-libs.txt '^probe: libcurl: libcurl/8\.24\.0 OpenSSL/3\.5\.10 zlib/1\.4' "the version of the static libcurl"
has probe-libs.txt '^probe: Net-SNMP: 5\.9\.5\.2$' "the version of the static libnetsnmp"
has probe-libs.txt '^probe: uriparser: host 127\.0\.0\.1, port 8080, an IPv4 address: yes$' "uriparser's reading of a URL"

# 5. What the programs of the system print. The plugins take the numbers out
# of these lines; a line of another shape gives UNKNOWN or a wrong number.
echo "== the commands the plugins read: $(date)"
host swapinfo.txt "swapinfo -dfm" /usr/sbin/swapinfo -dfm
cat swapinfo.txt
SWAPTOTAL=$(awk '
  NR == 1 { if ($0 !~ /Mb/) bad = 1; next }
  NR == 2 { if ($1 != "TYPE" || $2 != "AVAIL" || $4 != "FREE") bad = 1; next }
  $1 != "dev" && $1 != "localfs" && $1 != "network" { bad = 1 }
  $2 !~ /^[0-9]+$/ || $3 !~ /^[0-9]+$/ || $4 !~ /^[0-9]+$/ { bad = 1 }
  { n++; t += $2 }
  END { if (bad || n == 0) print "bad"; else print t }' swapinfo.txt)
case "$SWAPTOTAL" in
  ''|*[!0-9]*)
    echo "FAIL: swapinfo -dfm does not print two heading lines (Mb; TYPE AVAIL USED FREE) and then only lines of dev, localfs or network with whole numbers. check_swap reads column 2 and column 4 of every line after the first."
    exit 1
    ;;
esac
host uptime.txt "uptime" /usr/bin/uptime
cat uptime.txt
has uptime.txt ' load average: [0-9.]*, [0-9.]*, [0-9.]*$' "the load average of uptime"
host ping.txt "ping" /usr/sbin/ping 127.0.0.1 -n 1
cat ping.txt
has ping.txt '^1 packets transmitted, 1 packets received, 0% packet loss$' "the packet line of ping"
has ping.txt '^round-trip (ms) *min/avg/max = [0-9]*/[0-9]*/[0-9]*' "the round-trip line of ping"
# configure runs "fping --version" and compiles other options into check_fping
# from 5.2 and from 5.3 on.
host fping.txt "fping --version" "$FPING" --version
cat fping.txt
has fping.txt 'fping: Version 5\.[3-9]$' "the version of $FPING (5.3 or later)"
# ps, with the process that check_procs counts later. sleeper.c ends by
# itself after 100 seconds; run.pl sets an alarm as well.
"$CC" -O2 -o "$T/mpsleeptest" $R/monplugins-sleeper.c || { echo "FAIL: recipes/monplugins/sleeper.c does not compile"; exit 1; }
"$PERL" $R/monplugins-run.pl 120 "$T" "$H" RUN_EXEC=1 "$T/mpsleeptest" 100 > sleeper.out 2>&1 &
BGX=$!
n=0
while ! grep '^sleeping$' sleeper.out > /dev/null 2>&1; do
  if [ $n -ge 20 ]; then
    cat sleeper.out
    echo "FAIL: mpsleeptest did not start"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
host ps.txt "ps" /usr/bin/env UNIX95=1 /usr/bin/ps -eo 'state uid pid ppid vsz pcpu comm args'
head -n 3 ps.txt
PSHEAD=$(head -n 1 ps.txt)
PSHEAD=$(echo $PSHEAD)
eq "$PSHEAD" "S UID PID PPID VSZ %CPU COMMAND COMMAND" "the heading of ps"
awk -v p="$BGX" '$3 == p' ps.txt > ps-line.txt
cat ps-line.txt
PSGOT=$(awk '{ n = split($7, a, "/"); print $2, a[n] }' ps-line.txt)
eq "$PSGOT" "0 mpsleeptest" "user and command name of the test's own process in ps"
stopit $BGX "mpsleeptest" sleeper.out
BGX=

# ---------------------------------------------------------------------------
# configure (decisions 2, 3, 6 and 7). The cache variables:
#   ac_cv_lib_*              no library outside libc and libm, whatever the
#                            host has under /usr/lib
#   ac_cv_lib_crypto_main=no "-lcrypto" would go on the link line of every
#                            plugin; the TLS ones have it by SSLLIBS
#   gl_cv_cc_wallow=none  gnulib collects its -Wno-... flags from the output
#       of the preprocessor, and with compat.h forced in front the words of
#       the declaration of strndup() would be among them
#   gl_cv_func_snprintf_retval_c99=no  the truth about the libc snprintf,
#                            which configure's test cannot see through the
#                            forced header and GCC 9
#   ac_cv_path_PATH_TO_*=    empty: not on this host
#   ac_cv_prog_PKGCONFIG=no  uriparser by its directory, not by pkg-config
#   ac_cv_swap_*             -m for megabytes, and a format for the variables
#                            of check_swap.d/swap.c, which are of the type
#                            double. Upstream's is %lu.
echo "== configure: $(date)"
cd "$SRC"
CC="$CC" AWK="$GAWK" CFLAGS="-O2" CPPFLAGS="$INC" LDFLAGS="$LDF" LIBS="$OWNLIBS" \
  /usr/bin/sh ./configure --prefix=/opt/monplugins \
  --libexecdir=/opt/monplugins/libexec --sysconfdir=/opt/monplugins/etc \
  --localstatedir=/var/opt/monplugins --datarootdir=/opt/monplugins/share \
  --disable-maintainer-mode --disable-dependency-tracking \
  --disable-shared --enable-static --disable-nls --disable-rpath \
  --disable-threads --disable-year2038 --disable-perl-modules \
  --disable-redhat-pthread-workaround --disable-libtap \
  --without-pgsql --without-dbi --without-radius --without-ldap \
  --without-systemd --without-mysql --without-gnutls --without-ipv6 \
  --without-libiconv-prefix --without-libintl-prefix --without-linux-crypto \
  --with-openssl="$K/ssl" --with-libcurl="$K/curl" --with-uriparser="$K/uri" \
  --with-trusted-path=/usr/bin:/usr/sbin:/sbin --with-perl="$PERL" \
  --with-ps-command="$PSCMD" --with-ps-format="$PSFMT" \
  --with-ps-cols=8 --with-ps-varlist="$PSVARS" \
  --with-ping-command="/usr/sbin/ping %s -n %d" \
  --with-nslookup-command=/usr/bin/nslookup \
  --with-uptime-command=/usr/bin/uptime \
  --with-rpcinfo-command=/usr/bin/rpcinfo \
  --with-netsnmpconfig-command=/opt/net-snmp/bin/net-snmp-config \
  --with-snmpget-command=/opt/net-snmp/bin/snmpget \
  --with-snmpgetnext-command=/opt/net-snmp/bin/snmpgetnext \
  --with-fping-command="$FPING" \
  --with-ssh-command=/opt/openssh/bin/ssh \
  --with-mailq-command=/usr/bin/mailq \
  ac_cv_path_PATH_TO_PING6= ac_cv_path_PATH_TO_LMSTAT= \
  ac_cv_path_PATH_TO_SMBCLIENT= ac_cv_path_PATH_TO_QUAKESTAT= \
  ac_cv_path_PATH_TO_QSTAT= \
  ac_cv_path_PATH_TO_QMAIL_QSTAT= ac_cv_path_PATH_TO_DIG= \
  ac_cv_path_PATH_TO_APTGET= \
  ac_cv_path_PATH_TO_SWAP= ac_cv_path_PATH_TO_SWAPINFO= ac_cv_path_PATH_TO_LSPS= \
  ac_cv_have_decl_swapctl=no ac_cv_have_swap=yes \
  ac_cv_swap_command="/usr/sbin/swapinfo -dfm" \
  ac_cv_swap_format="$SWAPFMT" ac_cv_swap_conv=1 \
  gl_cv_cc_wallow=none gl_cv_func_snprintf_retval_c99=no ac_cv_prog_PKGCONFIG=no \
  ac_cv_lib_crypto_main=no \
  ac_cv_lib_dce_main=no ac_cv_lib_nsl_main=no ac_cv_lib_socket_socket=no \
  ac_cv_lib_resolv_main=no ac_cv_lib_bsd_pow=no ac_cv_lib_crypt_main=no \
  ac_cv_lib_dl_dlopen=no ac_cv_lib_dl_shl_load=no ac_cv_lib_pthread_main=no \
  ac_cv_lib_pthread_pthread_kill=no ac_cv_lib_c_r_pthread_kill=no \
  ac_cv_lib_thr_pthread_kill=no ac_cv_lib_rt_sched_yield=no \
  ac_cv_lib_posix4_sched_yield=no ac_cv_lib_stdthreads_thrd_create=no \
  ac_cv_lib_tap_plan_tests=no ac_cv_lib_elf_elf_begin=no \
  ac_cv_lib_kvm_kvm_open=no ac_cv_lib_util_getloadavg=no \
  ac_cv_lib_getloadavg_getloadavg=no ac_cv_lib_kstat_kstat_open=no \
  ac_cv_lib_perfstat_perfstat_cpu_total=no > configure.out 2>&1 \
  || { tail -n 40 configure.out; echo "FAIL: configure (the whole output is $SRC/configure.out, and config.log beside it)"; exit 1; }
echo "== configure done: $(date)"
tail -n 30 configure.out
grep -i -E 'openssl|ssl_|libcurl|uriparser|snmp|swap|ping|for ps|loadavg|snprintf|getaddrinfo|utmpx' configure.out || true
for f in config.h gl/Makefile lib/Makefile plugins/Makefile plugins/picohttpparser/Makefile \
    plugins-root/Makefile plugins-scripts/Makefile; do
  if [ ! -f "$f" ]; then
    echo "FAIL: configure left no $f"
    exit 1
  fi
done

# Every command, path and format in config.h, compared one by one. cfg
# <name> <value as it stands in the line>; cfgno <name>: not defined.
echo "--- commands and formats in config.h"
grep -E '^#define [A-Z0-9_]*(PATH_TO_|_COMMAND|_FORMAT|_CONVERSION|PS_COLS|PS_VARLIST|PS_USES|PING_|WHO_)' config.h || true
cfg() {
  eq "$(grep "^#define $1 " config.h || true)" "#define $1 $2" "the line of $1 in config.h"
}
cfgno() {
  eq "$(grep -c "^#define $1 " config.h || true)" "0" "lines that define $1 in config.h"
}
cfg PS_COMMAND "\"$PSCMD\""
cfg PS_FORMAT "\"$PSFMT\""
cfg PS_COLS 8
cfg PS_VARLIST "$PSVARS"
cfg PS_USES_PROCPCPU '"yes"'
cfg PING_COMMAND '"/usr/sbin/ping %s -n %d"'
cfg SWAP_COMMAND '"/usr/sbin/swapinfo -dfm"'
cfg SWAP_FORMAT "\"$SWAPFMT\""
cfg SWAP_CONVERSION 1
cfg NSLOOKUP_COMMAND '"/usr/bin/nslookup"'
cfg PATH_TO_UPTIME '"/usr/bin/uptime"'
cfg PATH_TO_RPCINFO '"/usr/bin/rpcinfo"'
cfg PATH_TO_SNMPGET '"/opt/net-snmp/bin/snmpget"'
cfg PATH_TO_NETSNMPCONFIG '"/opt/net-snmp/bin/net-snmp-config"'
cfg PATH_TO_FPING "\"$FPING\""
cfg FPING_VERSION_5_2_OR_HIGHER '"true"'
cfg FPING_VERSION_5_3_OR_HIGHER '"true"'
cfg SSH_COMMAND '"/opt/openssh/bin/ssh"'
cfg PATH_TO_MAILQ '"/usr/bin/mailq"'
cfg PATH_TO_APTGET '""'
cfg HAVE_SWAP 1
cfg HAVE_SSL 1
cfg MOPL_USE_OPENSSL 1
cfg HAVE_LIBCURL 1
cfg HAVE_URIPARSER 1
cfg HAVE_INTTYPES_H 1
cfg HAVE_UTMPX_H 1
cfg HAVE_PSTAT_GETDYNAMIC 1
cfg _FILE_OFFSET_BITS 64
has config.h '^ *# *define _HPUX_ALT_XOPEN_SOCKET_API 1$' "the X/Open socket calls of the libc in config.h"
for d in PING6_COMMAND PING_PACKETS_FIRST PING_HAS_TIMEOUT PATH_TO_SUDO \
    PATH_TO_DIG PATH_TO_LMSTAT PATH_TO_SMBCLIENT PATH_TO_QSTAT \
    PATH_TO_QMAIL_QSTAT PS_USES_PROCETIME WHO_COMMAND USE_GNUTLS \
    HAVE_PROC_MEMINFO ENABLE_NLS; do
  cfgno $d
done
eq "$(grep -v '^/[*]' config.h | grep -c '/build/' || true)" "0" "lines of config.h that name a directory of the build"

# mkvar <file> <name>: the value of a variable in a Makefile, blanks folded.
mkvar() {
  v=$(sed -n "s/^$2 = *//p" "$1" | head -n 1)
  echo $v
}
# sorted <word>...: the words in order, on one line.
sorted() {
  for w in "$@"; do echo "$w"; done | LC_ALL=C sort | tr '\n' ' '
}
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LIBS|LTLIBINTL|SSLLIBS|SSLINCLUDE|LIB_CRYPTO|MATHLIBS|SOCKETLIBS|LIBCURLLIBS|LIBCURLCFLAGS|URIPARSERLIBS|URIPARSERCFLAGS|EXTRAS|EXTRAS_ROOT|EXTRA_NETOBJS|EXTRA_TEST|EXTRA_PLUGIN_TESTS|DEPLIBS|check_tcp_ssl|NP_VERSION|PERL|SHELL|with_trusted_path) =' plugins/Makefile || true
E=$(mkvar plugins/Makefile EXTRAS | sed 's/\$(EXEEXT)//g')
eq "$(sorted $E)" "check_by_ssh check_curl check_dns check_fping check_hpjd check_nagios check_procs check_snmp check_swap " "the plugins configure added (EXTRAS in plugins/Makefile)"
eq "$(mkvar plugins-root/Makefile EXTRAS_ROOT)" "" "EXTRAS_ROOT in plugins-root/Makefile (pst3 would be there)"
eq "$(mkvar plugins/Makefile EXTRA_PLUGIN_TESTS)" "" "EXTRA_PLUGIN_TESTS in plugins/Makefile"
eq "$(mkvar plugins/Makefile check_tcp_ssl)" "check_simap check_spop check_jabber check_nntps check_ssmtp" "the links to check_tcp that need TLS"
eq "$(mkvar plugins/Makefile NP_VERSION)" "$VER" "NP_VERSION in plugins/Makefile"
eq "$(mkvar plugins/Makefile PERL)" "$PERL" "PERL in plugins/Makefile"
eq "$(mkvar plugins/Makefile SSLLIBS)" "-lssl -lcrypto" "SSLLIBS in plugins/Makefile"
# With OpenSSL given, configure stops when its SHA256 test fails, so this is
# on every link line. The archive is static: a plugin that calls nothing of
# it takes nothing, and the symbol check of the staged plugins says so.
eq "$(mkvar plugins/Makefile LIB_CRYPTO)" "-lcrypto" "LIB_CRYPTO in plugins/Makefile"
eq "$(mkvar plugins/Makefile LIBCURLLIBS)" "$CURLLIBS" "LIBCURLLIBS in plugins/Makefile"
eq "$(mkvar plugins/Makefile URIPARSERLIBS)" "-L$K/uri/lib -luriparser" "URIPARSERLIBS in plugins/Makefile"
# Nothing the recipe did not name: libraries, and directories they are looked
# for in ("-L." is configure's own).
for w in $(mkvar plugins/Makefile LDFLAGS) $(mkvar plugins/Makefile LIBS) \
    $(mkvar plugins/Makefile SOCKETLIBS) $(mkvar plugins/Makefile MATHLIBS); do
  case "$w" in
    "-L$C99"|"-L$K"|"-L$K/ssl/lib"|-L.|-lmpcompat|-lhpuxc99|-lm) ;;
    *) echo "FAIL: configure put [$w] on the link lines of plugins/Makefile, which the recipe did not name"; exit 1 ;;
  esac
done

# ---------------------------------------------------------------------------
echo "== make: $(date)"
# A make that fails is run once more with -k, so that one run of the recipe
# shows every file that does not compile and not the first one alone.
mk() {
  if ! "$MAKE" -j1 V=1 "$@" >> make.out 2>&1; then
    tail -n 25 make.out
    echo "== the same make with -k: $(date)"
    "$MAKE" -j1 V=1 -k "$@" > make-k.out 2>&1 || true
    grep -E 'error:|undefined|Unsatisfied|FATAL' make-k.out | head -n 60 || true
    echo "FAIL: make $* (the whole output is $SRC/make.out, and make-k.out of the second run)"
    exit 1
  fi
}
cp /dev/null make.out
mk -C gl
echo "== gl done: $(date)"
mk -C lib SUBDIRS=.
mk -C plugins/picohttpparser
# The three variables of check_snmp call net-snmp-config; these do not.
# libnetsnmp.a comes first: it and gl/libgnu.a each have a setenv(), and ld
# takes the second one too when gl's was first ("Duplicate symbol").
mk -C plugins SUBDIRS= "check_snmp_CFLAGS=\$(AM_CFLAGS) $SNMPINC" \
  'check_snmp_LDFLAGS=$(AM_LDFLAGS)' "check_snmp_LDADD=$SNMPLIBS \$(BASEOBJS)"
echo "== plugins done: $(date)"
mk -C plugins-root
mk -C plugins-scripts
echo "== make done: $(date)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
grep 'warning:' make.out | head -n 60 || true
sh /sd/xfer/tools/make-implicit.sh make.out || {
  echo "FAIL: the compile calls a function with a 64-bit argument or result without a declaration"
  exit 1
}
eq "$(grep -c -e 'net-snmp-config --' make.out || true)" "0" "lines of make.out that start net-snmp-config"
# Every line that compiles has the two forced headers.
grep -e "^$CC .* -c " make.out > "$T/cc-lines.txt" || true
NCC=$(wc -l < "$T/cc-lines.txt" | tr -d ' ')
echo "$NCC compile lines"
if [ "$NCC" -lt 50 ]; then
  echo "FAIL: only $NCC lines of make.out start with \"$CC\" and compile; the check of the forced headers sees too little"
  exit 1
fi
eq "$(grep -c -e " -include $C99/hpuxc99.h -include $K/hpux-compat.h " "$T/cc-lines.txt" || true)" "$NCC" "compile lines of make.out with the two forced headers"
if [ -f plugins-root/pst3 ]; then
  echo "FAIL: make built plugins-root/pst3"
  exit 1
fi

# ---------------------------------------------------------------------------
echo "== stage: $(date)"
umask 022
mkdir -p "$X" "$DOC"
for p in $COMPILED; do
  d=plugins
  case "$p" in check_dhcp|check_icmp) d=plugins-root ;; esac
  if [ ! -x "$d/$p" ]; then
    echo "FAIL: make left no program $SRC/$d/$p"
    exit 1
  fi
  cp "$d/$p" "$X/$p"
  chmod 755 "$X/$p"
done
for p in $LINKS; do
  ln -s check_tcp "$X/$p"
done
for p in $PERLPLUGINS check_log; do
  cp "plugins-scripts/$p" "$X/$p"
  chmod 755 "$X/$p"
done
for p in utils.pm utils.sh; do
  cp "plugins-scripts/$p" "$X/$p"
  chmod 644 "$X/$p"
done
for f in $DOCS; do
  cp "$f" "$DOC/$f"
  chmod 644 "$DOC/$f"
done
cp "$URISRC/COPYING.BSD-3-Clause" "$DOC/COPYING.uriparser"
cp "$NSNMP/COPYING" "$DOC/COPYING.net-snmp"
chmod 644 "$DOC/COPYING.uriparser" "$DOC/COPYING.net-snmp"
cat > "$DOC/README.hpux" << EOF
Monitoring Plugins ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

  /opt/monplugins/libexec               the plugins, utils.pm, utils.sh
  /opt/monplugins/share/doc/monplugins  this file, the licence (COPYING, GNU
                                        GPL version 3), upstream's texts, and
                                        the licences of uriparser and Net-SNMP

Built with GCC 9.5.0 from upstream's ${VER} archive. ${OV}
is linked in in check_curl, check_http, check_smtp, check_snmp, check_tcp and
the links to check_tcp; libcurl ${CV}, zlib ${ZV} and uriparser ${URIVER} in
check_curl; the Net-SNMP ${SV} library in check_snmp. All programs load only
libraries of /usr/lib. The depot installs these files and nothing else: no
link, no account, no configuration, no setuid bit.
"<plugin> --help" is the manual; the release has no manual pages.

THE PLUGINS

"tested" means that the build ran the plugin on 127.0.0.1 or on the build
host itself and compared the answer. "version only" means that the build read
its answer to -V and nothing more.

  check_by_ssh     /opt/openssh/bin/ssh and a key; version only
  check_clamd      link to check_tcp; version only
  check_cluster    nothing; tested
  check_curl       prngd, also without TLS; tested with TLS and a redirect to a
                   page without
  check_dhcp       root, /dev/dlpi, and -i lan0 (the default interface name is
                   a Linux one). It broadcasts, and the build never started it
  check_disk       nothing; tested
  check_dns        /usr/bin/nslookup; version only
  check_dummy      nothing; tested
  check_file_age   /opt/perl; tested. Ranges for -w -c -W -C need the perl
                   module Monitoring::Plugin, which is not shipped
  check_fping      /opt/fping/sbin/fping (the fping depot), which sends from a
                   raw socket: root; tested
  check_ftp        link to check_tcp; version only
  check_hpjd       /opt/net-snmp/bin/snmpget (the net-snmp depot); version only
  check_http       nothing; tested, with and without TLS. Deprecated upstream,
                   which wants check_curl used
  check_icmp       root (raw socket); tested
  check_imap       link to check_tcp; version only
  check_ircd       /opt/perl; version only
  check_jabber     link to check_tcp; version only
  check_load       nothing; tested
  check_log        diff and grep; tested. -p needs a grep with -P, which HP's
                   is not
  check_mailq      /opt/perl, /usr/bin/mailq; version only. It has no sudo any
                   more: the account needs the right to read the queue
  check_mrtg       a log file of MRTG; version only
  check_mrtgtraf   a log file of MRTG; version only
  check_nagios     /usr/bin/ps and the status file of Nagios; version only
  check_nntp       link to check_tcp; version only
  check_nntps      link to check_tcp; version only
  check_ntp_peer   an NTP server to ask; version only
  check_ntp_time   an NTP server to ask; version only
  check_ping       /usr/sbin/ping; tested
  check_pop        link to check_tcp; version only
  check_procs      /usr/bin/ps; tested. See below
  check_real       a RealMedia server to ask; version only
  check_rpc        /opt/perl, /usr/bin/rpcinfo; version only
  check_simap      link to check_tcp; version only
  check_smtp       nothing; tested without TLS
  check_snmp       prngd; tested with SNMPv2c. See below
  check_spop       link to check_tcp; version only
  check_ssh        nothing; tested
  check_ssmtp      link to check_tcp; version only
  check_swap       /usr/sbin/swapinfo; tested
  check_tcp        nothing; tested without TLS
  check_time       a time server (port 37) to ask; version only
  check_udp        link to check_tcp; version only
  check_ups        a NUT server to ask; version only
  check_users      nothing; tested
  negate           another plugin; tested
  urlize           another plugin; tested. Give the URL as the first word; the
                   option -u of this release takes the wrong word

Not shipped: check_apt check_breeze check_dbi check_dig check_disk_smb
check_flexlm check_game check_ide_smart check_ifoperstatus check_ifstatus
check_ldap check_mssql check_mysql check_mysql_query check_oracle check_pgsql
check_radius check_sensors check_uptime check_wave. Each needs a program, a
library, a perl module or a system this one has not got.

FROM RELEASE 2.4.0 TO 3.0.3

- Upstream removed check_nt, check_ntp, check_nwstat and check_overcr. For
  check_ntp use check_ntp_peer or check_ntp_time.
- Most plugins print more than one line: a summary, then one line for each
  check in it, then the numbers behind a "|". Nagios shows the first line in
  its overview. NRPE's protocol version 2 has room for 1024 bytes and cuts
  what is longer.
- check_snmp asks by itself and does not start snmpget any more.
- check_load reads the load from the kernel and does not start uptime any
  more.

WITH THE NRPE DEPOT

NRPE's sample configuration names its plugins in /opt/nrpe/libexec, which
that depot does not create. Either write the full path in each line,
    command[check_load]=/opt/monplugins/libexec/check_load -w 5,4,3 -c 10,8,6
or make the link once:
    ln -s /opt/monplugins/libexec /opt/nrpe/libexec

WHAT IS DIFFERENT HERE

- check_icmp, check_dhcp and check_fping have to run as root. Upstream
  installs the first two setuid root; this depot does not. An account such as
  the one NRPE runs as can be given them with a line for sudo, for example
      nagios ALL=(root) NOPASSWD: /opt/monplugins/libexec/check_icmp
  Without root there is check_ping, through /usr/sbin/ping.
- check_procs reads "ps" with UNIX95=1. That ps knows no resident size and no
  elapsed time, so --metric=RSS and --metric=ELAPSED, and -r, do not see real
  numbers: use --metric=PROCS, VSZ or CPU. ps cuts long argument lists, so
  look for words near the front with --argument-array and --ereg-argument-array.
- check_swap adds up the devices and file systems of "swapinfo -dfm". The
  pseudo-swap in memory is not counted.
- check_disk -l leaves out NFS and keeps vxfs, which is the local file system
  here. Upstream counts vxfs as a file system of the network.
- check_load -r divides by the number of processors where the system tells it.
- OpenSSL takes a seed from prngd (/var/run/egd-pool); the system has no
  /dev/urandom. When prngd's count is at zero, sshd refuses logins: watch the
  count before running many such checks a minute. check_curl and check_snmp
  take a seed at every run. check_http, check_smtp and check_tcp take one with
  TLS and none without it, so check_http costs less for a page without TLS.
- A certificate is not verified against an authority. -C checks its
  date. check_curl verifies with -D, and needs a file of authorities for it.
- check_snmp looks for MIB files in /opt/net-snmp/share/snmp/mibs (the
  net-snmp depot) and for snmp.conf in /opt/net-snmp/etc/snmp and in
  \$HOME/.snmp. Give object identifiers in digits when that depot is not
  installed. SNMPv3 was not tested.
- check_snmp --rate keeps its last answer under /var/opt/monplugins, which the
  depot does not create (MP_STATE_PATH names another place); not tested.
- --extra-opts reads monitoring-plugins.ini and its kind from the directories
  "--help" names; not tested. Without the option no such file is read.
- check_log makes its temporary file in a directory of its own under TMPDIR,
  or /var/tmp. It needs the file of -O to be writable.
- utils.sh is for the plugins here. Its function check_range uses "local",
  which /usr/bin/sh has not got.
- No IPv6 (the kernel has none), no translations.

FAULTS OF THIS RELEASE THAT ARE STILL HERE

- check_disk --display-unit prints wrong numbers in the text: leave it out.
- check_smtp ends with WARNING and prints nothing when the server's greeting
  is not the expected one.
- A value and a threshold that are both negative fractions are compared the
  wrong way round.
- check_snmp -m has no effect; MIBS in the environment has.

The package's own test suite was not run: most of it asks servers on the
network.
EOF
chmod 644 "$DOC/README.hpux"

cd "$T"
cmp "$SRC/COPYING" "$DOC/COPYING" || { echo "FAIL: the staged COPYING is not the one of the release"; exit 1; }
hasf "$DOC/README.hpux" "archive. $OV" "the OpenSSL release in README.hpux"
hasnot "$DOC/README.hpux" '/build/' "a directory of the build in README.hpux"
# Exactly these files, a line in README.hpux for each plugin, the links as
# links, and no setuid or setgid bit anywhere.
cp /dev/null staged-want.tmp
for p in $COMPILED $LINKS $PERLPLUGINS check_log; do
  echo "libexec/$p" >> staged-want.tmp
  eq "$(grep -c "^  $p  *[^ ]" "$DOC/README.hpux" || true)" "1" "lines of README.hpux for $p"
done
for p in utils.pm utils.sh; do echo "libexec/$p" >> staged-want.tmp; done
for f in $DOCS COPYING.uriparser COPYING.net-snmp README.hpux; do
  echo "share/doc/monplugins/$f" >> staged-want.tmp
done
LC_ALL=C sort staged-want.tmp > staged-want.txt
find "$P" ! -type d -print | sed "s|^$P/||" | LC_ALL=C sort > staged.txt
cmp staged-want.txt staged.txt || {
  cat staged.txt
  echo "FAIL: the staged tree does not hold the files it should (staged-want.txt and staged.txt in $T)"
  exit 1
}
wc -l < staged.txt
eq "$(find "$P" -type l -print | wc -l | tr -d ' ')" "11" "symbolic links in the staged tree"
eq "$(find "$STAGE" ! -type f ! -type d ! -type l -print | wc -l | tr -d ' ')" "0" "things in the staged tree that are neither file, directory nor link"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"
echo "--- size of each program in bytes, and of the whole in kilobytes"
for p in $COMPILED; do
  wc -c "$X/$p" | awk '{ n = split($2, a, "/"); print $1, a[n] }'
done
du -sk "$P"
# The scripts: the interpreter by its full path, and no name left that
# configure or make should have filled in.
for p in $PERLPLUGINS; do
  eq "$(head -n 1 "$X/$p")" "#!/opt/perl/bin/perl -w" "the first line of $p"
done
eq "$(head -n 1 "$X/check_log")" "#!/bin/sh" "the first line of check_log"
for p in $PERLPLUGINS check_log utils.pm utils.sh; do
  eq "$(grep -c '@[A-Za-z_]*@' "$X/$p" || true)" "0" "names not filled in, in $p"
done
grep '^\$PATH_TO_' "$X/utils.pm" || true
has "$X/utils.pm" '^\$PATH_TO_MAILQ  *= "/usr/bin/mailq";$' "the path of mailq in utils.pm"
has "$X/utils.pm" '^\$PATH_TO_RPCINFO  *= "/usr/bin/rpcinfo"' "the path of rpcinfo in utils.pm"
hasnot "$X/check_mailq" 'PATH_TO_SUDO' "sudo in check_mailq"
has "$X/check_log" '^PATH="/usr/bin:/usr/sbin:/sbin"$' "the trusted path in check_log"
# The libraries the programs load: files of /usr/lib, and none of the static
# ones and no thread library among them. libxnet is in check_curl alone.
cp /dev/null loadlist.txt
XNET=
for p in $COMPILED; do
  /usr/ccs/bin/odump -sllibloadlist "$X/$p" | grep -E '^ +[1-9][0-9]* ' > loadlist.one || true
  if [ ! -s loadlist.one ]; then
    echo "FAIL: odump lists no library for $p"
    exit 1
  fi
  if grep 'libxnet' loadlist.one > /dev/null; then XNET="$XNET $p"; fi
  cat loadlist.one >> loadlist.txt
done
awk '{ print $NF }' loadlist.txt | sort | uniq -c
eq "$(grep -v -c -E '/usr/lib/[^/]*$' loadlist.txt || true)" "0" "libraries in the load lists that are not files of /usr/lib"
eq "$(grep -c -E 'libssl|libcrypto|libcurl|libz|libnetsnmp|liburiparser|libpthread|libnsl' loadlist.txt || true)" "0" "OpenSSL, curl, zlib, Net-SNMP, uriparser, thread or nsl libraries in the load lists"
eq "$XNET" " check_curl" "programs that load libxnet"
# Each library is in the programs that need it and in no other.
# holding <expression>: HOLD becomes the programs whose nm has such a name.
holding() {
  HOLD=
  for p in $COMPILED; do
    /usr/ccs/bin/nm "$X/$p" > nm.txt 2> nm.err || { cat nm.err; echo "FAIL: nm of $p"; exit 1; }
    if grep -E "$1" nm.txt > /dev/null; then HOLD="$HOLD $p"; fi
  done
  HOLD=$(sorted $HOLD)
}
holding 'EVP_|OPENSSL_'
eq "$HOLD" "check_curl check_http check_smtp check_snmp check_tcp " "programs with OpenSSL inside"
holding 'SSL_CTX_new'
eq "$HOLD" "check_curl check_http check_smtp check_tcp " "programs with TLS inside"
holding 'curl_easy_perform|uriParseUri'
eq "$HOLD" "check_curl " "programs with libcurl or uriparser inside"
holding 'snmp_synch_response'
eq "$HOLD" "check_snmp " "programs with the Net-SNMP library inside"

# ---------------------------------------------------------------------------
# The smoke test. Everything in it is on 127.0.0.1 and nothing leaves the
# box; addresses are given in digits. Every program goes through run.pl: an
# environment made from nothing, HOME and TMPDIR in the scratch directory, a
# time limit. The stand-in server, the stand-in agent, stunnel and
# mpsleeptest are started with RUN_EXEC, so the process id the shell has is
# their own; each is stopped by that id, and ends by itself when nobody stops
# it.
#
# The plugins of release 3 that lib/output.c prints for begin with
#   [STATE] - summary
# and go on with a tab, "\_[STATE] - text" for each check, and the numbers
# behind a "|". The patterns below take the words from the plugin's own
# xasprintf() calls and leave the blanks in front of them alone.
#
# OpenSSL's random generator is started five times, all in part 9, each after
# prngd counts 8,192 bits: R1 openssl req, R2 stunnel, R3 check_http -S,
# R4 check_curl (curl_global_init() takes random bytes, with TLS or without),
# R5 check_snmp (init_snmp() does). No other run may start it: check_http,
# check_smtp and check_tcp do so in np_net_ssl_init() only, which no other
# run reaches; check_curl runs with -V alone before R4; check_snmp calls
# init_snmp() before it reads its options and is not run at all before R5.
# check_tcp -S would be the sixth. It uses the same functions of
# plugins/sslutils.c as check_http -S.
# ---------------------------------------------------------------------------
echo "== smoke test: $(date)"
MPENV=
L="(monitoring-plugins $VER)"
# mp <status> <what> <program> <argument>...: one run through run.pl, 90
# seconds at most. Standard output goes to out.txt, standard error to
# err.txt, the first line to LINE1. The exit status has to be <status>, and
# nothing may be on standard error. MPENV is empty or NAME=value words.
# With MPERR=shown a line on standard error is printed and does not fail the
# run: for the five scripts, whose perl or sh may warn about old code.
MPERR=
mp() {
  want=$1
  what=$2
  shift 2
  rc=0
  "$PERL" $R/monplugins-run.pl 90 "$T" "$H" $MPENV "$@" > out.txt 2> err.txt || rc=$?
  LINE1=$(head -n 1 out.txt)
  if [ -s err.txt ] && [ "$MPERR" = shown ] && [ "$rc" = "$want" ]; then
    echo "--- $what wrote to standard error:"
    cat err.txt
    cp /dev/null err.txt
  fi
  if [ "$rc" != "$want" ] || [ -s err.txt ]; then
    echo "--- standard output:"
    cat out.txt
    echo "--- standard error:"
    cat err.txt
    echo "SMOKE FAIL: $what: ended with $rc, want $want and nothing on standard error"
    exit 1
  fi
  echo "$what: $rc: $LINE1"
}

# 0. run.pl itself: the environment, the file on standard input, the exit
# status, the time limit, the user bin, and the alarm under RUN_EXEC.
echo "standard input of part 0" > stdin-of-part-zero.txt
rc=0
/usr/bin/env OPENSSL_CONF=/nonexistent/openssl.cnf MP_CONFIG_FILE=/nonexistent/a.ini \
  NAGIOS_CONFIG_PATH=/nonexistent MP_STATE_PATH=/nonexistent USER=nobody \
  http_proxy=http://192.0.2.1:1/ SNMPCONFPATH=/nonexistent \
  "$PERL" $R/monplugins-run.pl 30 "$T" "$H" TZ=EST5EDT /usr/bin/env > env.txt 2> env.err || rc=$?
cat env.txt env.err
eq "$rc" "0" "exit status of env under run.pl"
hasf env.txt "HOME=$H" "HOME under run.pl"
hasf env.txt "TMPDIR=$H" "TMPDIR under run.pl"
names=$(sed 's/=.*//' env.txt | LC_ALL=C sort)
names=$(echo $names)
eq "$names" "HOME LC_ALL PATH TMPDIR TZ" "the names of the environment under run.pl"
rc=0
"$PERL" $R/monplugins-run.pl 30 "$T" "$H" "RUN_STDIN=$T/stdin-of-part-zero.txt" /usr/bin/cat > out.txt 2> err.txt || rc=$?
eq "$rc" "0" "exit status of cat under run.pl"
cmp stdin-of-part-zero.txt out.txt || { echo "SMOKE FAIL: cat under run.pl did not read the file given as RUN_STDIN"; exit 1; }
rc=0
"$PERL" $R/monplugins-run.pl 30 "$T" "$H" /usr/bin/sh -c 'exit 78' > out.txt 2> err.txt || rc=$?
eq "$rc" "78" "an exit status passed on by run.pl"
rc=0
"$PERL" $R/monplugins-run.pl 2 "$T" "$H" /usr/bin/sleep 30 > out.txt 2> err.txt || rc=$?
cat err.txt
eq "$rc" "124" "exit status of run.pl for a program that outlives its limit"
rc=0
"$PERL" $R/monplugins-run.pl 30 "$T" "$H" RUN_USER=bin /usr/bin/id > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
eq "$rc" "0" "exit status of id under run.pl as bin"
has out.txt '^uid=[0-9]*(bin) gid=[0-9]*(bin)' "the user and group of a program run with RUN_USER=bin"
rc=0
"$PERL" $R/monplugins-run.pl 2 "$T" "$H" RUN_EXEC=1 "$PERL" -e 'select(undef, undef, undef, 30); exit 0' > out.txt 2> err.txt || rc=$?
echo "a program run with RUN_EXEC and a limit of 2 seconds ended with status $rc"
if [ "$rc" = 0 ]; then
  echo "SMOKE FAIL: the alarm run.pl sets with RUN_EXEC did not end a program that waits 30 seconds"
  exit 1
fi

# 1. The version line of everything but check_dhcp and check_snmp.
# print_revision() in plugins/utils.c: "%s v%s (%s %s)". All end with 3 now,
# negate as well, which gave 0 in 2.4.0. urlize with fewer than two words
# prints its help, which begins with the same line, and check_curl adds the
# version of libcurl. utils.pm and utils.sh print the warranty behind it.
echo "== versions: $(date)"
for p in $COMPILED $LINKS; do
  case "$p" in
    check_dhcp|check_snmp|check_curl|urlize) continue ;;
  esac
  mp 3 "$p -V" "$X/$p" -V
  eq "$(cat out.txt)" "$p v$VER $L" "the answer of $p -V"
done
mp 3 "check_curl -V" "$X/check_curl" -V
cat out.txt
eq "$LINE1" "check_curl v$VER $L" "the first line of check_curl -V"
hasf out.txt "libcurl/8.24.0" "the version of libcurl in check_curl -V"
mp 3 "urlize -V" "$X/urlize" -V
eq "$LINE1" "urlize v$VER $L" "the first line of urlize -V"
MPERR=shown
for p in $PERLPLUGINS check_log; do
  mp 3 "$p -V" "$X/$p" -V
  eq "$LINE1" "$p v$VER $L" "the first line of $p -V"
  has out.txt '^The Monitoring Plugins come with ABSOLUTELY NO WARRANTY\.' "the warranty $p prints"
done
MPERR=
if ! "$PERL" -e 'open my $f, "<", $ARGV[0] or die; binmode $f; local $/; my $b = <$f>; exit(index($b, "\0" . $ARGV[1] . "\0") >= 0 ? 0 : 1)' "$X/check_snmp" "$VER"; then
  echo "SMOKE FAIL: the string $VER is not in check_snmp"
  exit 1
fi

# 2. check_dummy: the four states, a number that is none, no number.
echo "== local checks: $(date)"
mp 0 "check_dummy 0" "$X/check_dummy" 0 "text of the test"
eq "$(cat out.txt)" "OK: text of the test" "check_dummy 0"
mp 1 "check_dummy 1" "$X/check_dummy" 1 "text of the test"
eq "$(cat out.txt)" "WARNING: text of the test" "check_dummy 1"
mp 2 "check_dummy 2" "$X/check_dummy" 2 "text of the test"
eq "$(cat out.txt)" "CRITICAL: text of the test" "check_dummy 2"
mp 3 "check_dummy 3" "$X/check_dummy" 3 "text of the test"
eq "$(cat out.txt)" "UNKNOWN: text of the test" "check_dummy 3"
mp 3 "check_dummy 7" "$X/check_dummy" 7
hasf out.txt "Status 7 is not a supported error state" "check_dummy 7"
mp 3 "check_dummy x" "$X/check_dummy" x
hasf out.txt "Arguments to check_dummy must be an integer" "check_dummy x"

# 3. check_users, check_load, check_swap: thresholds that cannot fail,
# "@0:..." (alert inside the range) for a certain WARNING, and thresholds the
# source turns down.
mp 0 "check_users" "$X/check_users" -w 1000 -c 2000
cat out.txt
has out.txt '^\[OK\] - Users on the system: [0-9][0-9]*$' "check_users"
has out.txt '\[OK\] - [0-9][0-9]* users currently logged in' "check_users, the check"
has out.txt "|'users'=[0-9][0-9]*;~:1000;~:2000;" "the numbers of check_users"
echo "who counts: $(who | wc -l | tr -d ' ')"
mp 1 "check_users with a range that alerts inside" "$X/check_users" -w @0:1000000 -c 2000000
has out.txt '\[WARNING\] - [0-9][0-9]* users currently logged in\. This violates the warning threshold' "check_users with a range that alerts inside"
mp 3 "check_users without -c" "$X/check_users" -w 10
hasf out.txt "Critical threshold missing" "check_users without -c"
mp 3 "check_users with a range that is none" "$X/check_users" -w abc -c 30
hasf out.txt "Failed to parse warning range: abc" "check_users with a range that is none"

# The load comes from pstat_getdynamic() now (gl/getloadavg.c) and is
# compared with what uptime prints right after it: the 15-minute value moves
# slowly.
mp 0 "check_load" "$X/check_load" -w 1000,1000,1000 -c 2000,2000,2000
cat out.txt
has out.txt '^\[OK\] - Load: 1m: [0-9.]* - 5m: [0-9.]* - 15m: [0-9.]*$' "check_load"
has out.txt "'load1'=[0-9.]*;~:1000\.0*;~:2000\.0*;" "the numbers of check_load"
LOAD15=$(sed -n 's/^\[OK\] - Load: .* - 15m: \([0-9.]*\)$/\1/p' out.txt)
host uptime.txt "uptime" /usr/bin/uptime
cat uptime.txt
UP15=$(sed -n 's/.* load average: [0-9.]*, [0-9.]*, \([0-9.]*\)$/\1/p' uptime.txt)
if ! echo "$LOAD15 $UP15" | awk '{ d = $1 - $2; if (d < 0) d = -d; if (NF == 2 && d <= 0.5) ok = 1 } END { if (ok) exit 0; exit 1 }'; then
  echo "SMOKE FAIL: the load of 15 minutes is [$LOAD15] in check_load and [$UP15] in uptime"
  exit 1
fi
mp 3 "check_load with a threshold that is no number" "$X/check_load" -w abc -c 1
hasf out.txt "Warning threshold must be float or float triplet" "check_load with a threshold that is no number"

mp 0 "check_swap" "$X/check_swap" -w 2% -c 1%
cat out.txt
has out.txt '^\[OK\] - Swap' "check_swap"
has out.txt "\[OK\] - [0-9.]*% free ([0-9]*MiB out of ${SWAPTOTAL}MiB)" "check_swap with the total of swapinfo"
# The total in bytes needs more than 32 bits from 4 GB on, and 32 bits
# unsigned at 3 GB.
SWAPBYTES=$("$GAWK" -v m="$SWAPTOTAL" 'BEGIN { printf "%.0f", m * 1048576 }')
hasf out.txt ";0;$SWAPBYTES" "the total of check_swap in bytes"
mp 3 "check_swap with -w below -c" "$X/check_swap" -w 5% -c 10%
hasf out.txt "Warning should be more than critical" "check_swap with -w below -c"

# 4. check_disk on /build against bdf. The file system is larger than 4 GB,
# so its bytes need 64 bits. The number in the text is the used space.
/usr/bin/bdf /build > bdf.txt
cat bdf.txt
BDF=$(awk 'NR > 1 { for (i = 1; i <= NF; i++) a[++n] = $i } END { print a[2], a[3] }' bdf.txt)
KTOTAL=$(echo "$BDF" | awk '{ print $1 }')
KUSED=$(echo "$BDF" | awk '{ print $2 }')
mp 0 "check_disk" "$X/check_disk" -w 1 -c 1 -p /build
cat out.txt
has out.txt '^\[OK\] - Filesystem checks succeeded$' "check_disk"
has out.txt '\[OK\] - /build (vxfs)' "check_disk, the file system"
has out.txt 'Free space percentage: [0-9.]*%' "check_disk, the percentage"
BUSED=$(sed -n "s/.*'\/build'=\([0-9]*\)B;.*/\1/p" out.txt)
BTOTAL=$(sed -n "s/.*'\/build'=[^ ]*;0;\([0-9]*\).*/\1/p" out.txt)
BWANT=$("$GAWK" -v k="$KUSED" 'BEGIN { printf "%.0f", k * 1024 }')
BSIZE=$("$GAWK" -v k="$KTOTAL" 'BEGIN { printf "%.0f", k * 1024 }')
within "$BUSED" "$BWANT" 3 "used bytes of check_disk and of bdf"
within "$BTOTAL" "$BSIZE" 3 "size in bytes of check_disk and of bdf"
mp 2 "check_disk with 100% wanted" "$X/check_disk" -w 100% -c 100% -p /build
has out.txt '\[CRITICAL\] - Free space percentage: ' "check_disk with 100% wanted"
# -l with an NFS file system mounted: the release never ends there and takes
# vxfs for a file system of the network (hpux.patch, two hunks). /sd/out is
# mounted (asked at the top). The plugin drops it by the colon in its name,
# before any call that would reach the server. A local file system without a free megabyte gives
# CRITICAL, which is no fault of the plugin.
rc=0
"$PERL" $R/monplugins-run.pl 90 "$T" "$H" "$X/check_disk" -w 1 -c 1 -l > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
case "$rc" in
  0|2) ;;
  *) echo "SMOKE FAIL: check_disk -l ended with $rc (124: it did not end by itself)"; exit 1 ;;
esac
hasf out.txt "/build (vxfs)" "a local file system in check_disk -l"
hasnot out.txt '/sd/out' "the NFS file system in check_disk -l"

# 5. check_procs: one process of the test's own name, then none.
"$PERL" $R/monplugins-run.pl 700 "$T" "$H" RUN_EXEC=1 "$T/mpsleeptest" 600 > sleeper.out 2>&1 &
BGX=$!
n=0
while ! grep '^sleeping$' sleeper.out > /dev/null 2>&1; do
  if [ $n -ge 20 ]; then
    cat sleeper.out
    echo "SMOKE FAIL: mpsleeptest did not start"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
mp 0 "check_procs with one process" "$X/check_procs" -C mpsleeptest -w 1:1 -c 1:1
has out.txt "^PROCS OK: 1 process with command name 'mpsleeptest' *| *procs=1;" "check_procs with one process"
stopit $BGX "mpsleeptest" sleeper.out
BGX=
echo "mpsleeptest ended with status $STATUS after SIGTERM"
if [ "$STATUS" = 0 ]; then
  echo "SMOKE FAIL: mpsleeptest had ended by itself"
  exit 1
fi
mp 2 "check_procs with no process" "$X/check_procs" -C mpsleeptest -c 1:
has out.txt "^PROCS CRITICAL: 0 processes with command name 'mpsleeptest' *| *procs=0;" "check_procs with no process"

# 6. check_cluster, negate and urlize. negate turns OK into CRITICAL and
# CRITICAL into OK, and with -s the word in the text as well.
mp 0 "check_cluster" "$X/check_cluster" -s -d 0,0,0
has out.txt '\[OK\] - Service cluster: 3 ok, 0 warning, 0 unknown, 0 critical' "check_cluster"
mp 2 "check_cluster with two failed" "$X/check_cluster" -s -d 0,2,2 -c 1
has out.txt '\[CRITICAL\] - Service cluster: 1 ok, 0 warning, 0 unknown, 2 critical' "check_cluster with two failed"
mp 2 "negate of an OK" "$X/negate" "$X/check_dummy" 0 text
eq "$(cat out.txt)" "OK: text" "negate of an OK"
mp 0 "negate -s of a CRITICAL" "$X/negate" -s "$X/check_dummy" 2 text
eq "$(cat out.txt)" "OK: text" "negate -s of a CRITICAL"
mp 0 "urlize" "$X/urlize" http://www.example.com/ "$X/check_dummy" 0 text
eq "$(cat out.txt)" '<A href="http://www.example.com/">OK: text</A>' "urlize"

# 7. The stand-in server (srv.pl): four listeners on 127.0.0.1.
echo "== network checks on 127.0.0.1: $(date)"
"$PERL" $R/monplugins-run.pl 3600 "$T" "$H" RUN_EXEC=1 "$PERL" $R/monplugins-srv.pl \
  "$T/stand-in-server.ports" "$T/stand-in-server.log" 3600 > server.out 2>&1 &
BGV=$!
n=0
while [ ! -f stand-in-server.ports ]; do
  if ! kill -0 $BGV 2> /dev/null || [ $n -ge 60 ]; then
    cat server.out
    echo "SMOKE FAIL: the stand-in server did not write its ports"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
cat stand-in-server.ports
PHTTP=$(awk '$1 == "http" { print $2 }' stand-in-server.ports)
PBAN=$(awk '$1 == "banner" { print $2 }' stand-in-server.ports)
PSMTP=$(awk '$1 == "smtp" { print $2 }' stand-in-server.ports)
PSSH=$(awk '$1 == "ssh" { print $2 }' stand-in-server.ports)
for p in "$PHTTP" "$PBAN" "$PSMTP" "$PSSH"; do
  onlylocal "$p" "the stand-in server"
done
pickport 47610
PNONE=$PORT
NC=0
PAGE=/page-of-the-test.html
MOVED=/moved-in-the-test.html

# check_tcp: the greeting it expects, one it does not get, and no listener.
mp 0 "check_tcp" "$X/check_tcp" -H 127.0.0.1 -p "$PBAN" -e "220 stand-in"
cat out.txt
has out.txt '^\[OK\] - Connection succeeded$' "check_tcp"
has out.txt "\[OK\] - Connection to 127\.0\.0\.1 on port $PBAN was a SUCCESS" "check_tcp, the connection"
has out.txt '\[OK\] - The answer of the server matched the expectation' "check_tcp, the answer"
has out.txt "| *'time'=[0-9.]*s;;;" "the numbers of check_tcp"
NC=$((NC + 1))
waitconn $NC
has conn.txt ' banner got=\[\] end=done$' "check_tcp in the server's log"
mp 1 "check_tcp with another greeting" "$X/check_tcp" -H 127.0.0.1 -p "$PBAN" -e "no such words"
has out.txt '\[WARNING\] - Answer failed to match expectation' "check_tcp with another greeting"
NC=$((NC + 1))
waitconn $NC
mp 2 "check_tcp without a listener" "$X/check_tcp" -H 127.0.0.1 -p "$PNONE"
has out.txt "\[CRITICAL\] - Connection to 127\.0\.0\.1 on port $PNONE was REFUSED" "check_tcp without a listener"

# check_http. With -I the connection goes to that address, and -H is the
# Host header and nothing else: check_http() calls my_tcp_connect() with
# server_address, which -H fills only when -I has not
# (plugins/check_http.c, process_arguments()).
mp 0 "check_http" "$X/check_http" -I 127.0.0.1 -p "$PHTTP" -u "$PAGE" -s "quick brown fox"
has out.txt '^HTTP OK: HTTP/1\.0 200 OK - [0-9][0-9]* bytes in [0-9]*\.[0-9][0-9][0-9] second response time |time=[0-9.]*s;;;0\.000000;10\.000000 size=[0-9]*B;;;0' "check_http"
BYTES=$(sed -n 's/^HTTP OK: .* - \([0-9]*\) bytes in .*/\1/p' out.txt)
NC=$((NC + 1))
waitconn $NC
has conn.txt " http request=\[GET $PAGE HTTP/1\.0\] host=\[\] agent=\[check_http/v3\.0\.3 (monitoring-plugins 3\.0\.3)\] status=200 " "the request of check_http in the server's log"
eq "$(sed -n 's/.* sent=\([0-9]*\) .*/\1/p' conn.txt)" "$BYTES" "bytes the server sent and check_http counted"
mp 0 "check_http with a name for the header" "$X/check_http" -I 127.0.0.1 -H www.example.com -p "$PHTTP" -u "$PAGE"
has out.txt '^HTTP OK: HTTP/1\.0 200 OK - ' "check_http with a name for the header"
NC=$((NC + 1))
waitconn $NC
has conn.txt " http request=\[GET $PAGE HTTP/1\.1\] host=\[www\.example\.com:$PHTTP\] " "the Host header of check_http in the server's log"
mp 1 "check_http of a missing page" "$X/check_http" -I 127.0.0.1 -p "$PHTTP" -u /no-such-page.html
has out.txt '^HTTP WARNING: HTTP/1\.0 404 Not Found - ' "check_http of a missing page"
NC=$((NC + 1))
waitconn $NC
mp 2 "check_http with a text that is not there" "$X/check_http" -I 127.0.0.1 -p "$PHTTP" -u "$PAGE" -s "slow white fox"
has out.txt "^HTTP CRITICAL: HTTP/1\.0 200 OK - string 'slow white fox' not found on " "check_http with a text that is not there"
NC=$((NC + 1))
waitconn $NC
mp 2 "check_http without a listener" "$X/check_http" -I 127.0.0.1 -p "$PNONE" -u "$PAGE"
hasf out.txt "HTTP CRITICAL - Unable to open TCP socket" "check_http without a listener"

# check_smtp. -F gives the name for HELO, so the host's own is not asked for.
# The second run has a warning time no connection keeps: the release sets the
# two thresholds the wrong way round (hpux.patch), and would say CRITICAL.
mp 0 "check_smtp" "$X/check_smtp" -H 127.0.0.1 -p "$PSMTP" -F host.example.com
cat out.txt
has out.txt '^\[OK\] - ' "check_smtp"
has out.txt "\[OK\] - received valid SMTP response '220' from host: '220 " "check_smtp, the greeting"
has out.txt '\[OK\] - connection time: [0-9.e-]*s' "check_smtp, the time"
NC=$((NC + 1))
waitconn $NC
has conn.txt ' smtp helo=\[host\.example\.com\] quit=yes end=done$' "check_smtp in the server's log"
mp 1 "check_smtp with a warning time of a microsecond" "$X/check_smtp" -H 127.0.0.1 -p "$PSMTP" -F host.example.com -w 0.000001 -c 1000
has out.txt '\[WARNING\] - connection time: [0-9.e-]*s' "check_smtp with a warning time of a microsecond"
NC=$((NC + 1))
waitconn $NC

# check_ssh reads the greeting and sends its own; no key exchange.
mp 0 "check_ssh" "$X/check_ssh" -H 127.0.0.1 -p "$PSSH"
cat out.txt
has out.txt '^\[OK\] - SSH check was successful$' "check_ssh"
has out.txt '\[OK\] - SSH server version: StandIn_1\.0 (protocol version: 2\.0)' "check_ssh, the version"
NC=$((NC + 1))
waitconn $NC
has conn.txt ' ssh client=\[SSH-2\.0-check_ssh_3\.0\.3\] end=done$' "check_ssh in the server's log"
mp 2 "check_ssh with another version wanted" "$X/check_ssh" -r Other_2.0 -H 127.0.0.1 -p "$PSSH"
has out.txt "\[CRITICAL\] - StandIn_1\.0 (protocol 2\.0) version mismatch, expected 'Other_2\.0'" "check_ssh with another version wanted"
NC=$((NC + 1))
waitconn $NC

# check_ping through /usr/sbin/ping, check_fping through the installed fping,
# and check_icmp. The last two need root.
mp 0 "check_ping" "$X/check_ping" -H 127.0.0.1 -w 1000,50% -c 2000,80% -p 2
has out.txt '^PING OK - Packet loss = 0%, RTA = [0-9]*\.[0-9][0-9] ms|rta=[0-9.]*ms;1000\.000000;2000\.000000;0\.000000 pl=0%;50;80;0' "check_ping"
mp 0 "check_fping" RUN_GRACE=3 "$X/check_fping" -H 127.0.0.1
has out.txt '^FPING OK - 127\.0\.0\.1 (loss=0%, rta=[0-9.]* ms)|loss=0%;' "check_fping"
mp 0 "check_icmp" "$X/check_icmp" -H 127.0.0.1
cat out.txt
has out.txt '^\[OK\] - ' "check_icmp"
has out.txt '\[OK\] - 127\.0\.0\.1' "check_icmp, the host"
has out.txt '\[OK\] - rta [0-9]*\.[0-9][0-9][0-9]ms' "check_icmp, the round trip"
has out.txt '\[OK\] - packet loss 0\.0%' "check_icmp, the loss"
has out.txt "'127\.0\.0\.1rta'=[0-9.]*" "the numbers of check_icmp"
mp 3 "check_icmp as the user bin" "$PERL" $R/monplugins-run.pl 60 "$T" "$H" RUN_USER=bin "$X/check_icmp" -H 127.0.0.1
has out.txt '^check_icmp: Failed to obtain ICMP' "check_icmp as the user bin"

# 8. check_file_age and check_log.
echo "== file checks: $(date)"
MPERR=shown
echo "nineteen characters" > file-of-the-age-test.txt
mp 0 "check_file_age" "$X/check_file_age" -f "$T/file-of-the-age-test.txt"
has out.txt '^FILE_AGE OK: .*/file-of-the-age-test\.txt is [0-9]* seconds old and 20 bytes | age=[0-9]*s;240;600 size=20B;0;0;0$' "check_file_age"
"$PERL" -e 'my $t = time - 7200; utime($t, $t, $ARGV[0]) == 1 or die "utime: $!\n"' "$T/file-of-the-age-test.txt"
mp 2 "check_file_age of an old file" "$X/check_file_age" -f "$T/file-of-the-age-test.txt"
has out.txt '^FILE_AGE CRITICAL: .* is 7[2-9][0-9][0-9] seconds old and 20 bytes | ' "check_file_age of an old file"
mp 2 "check_file_age of no file" "$X/check_file_age" -f "$T/there-is-no-such-file.txt"
eq "$(cat out.txt)" "FILE_AGE CRITICAL: File not found - $T/there-is-no-such-file.txt" "check_file_age of no file"
mp 3 "check_file_age without a name" "$X/check_file_age"
hasf out.txt "FILE_AGE UNKNOWN: No file specified" "check_file_age without a name"

echo "first line of the log" > log-of-the-test.txt
echo "second line of the log" >> log-of-the-test.txt
mp 0 "check_log, first run" "$X/check_log" -F "$T/log-of-the-test.txt" -O "$T/log-of-the-test.old" -q DISKFULL
eq "$(cat out.txt)" "Log check data initialized..." "check_log, first run"
cmp log-of-the-test.txt log-of-the-test.old || { echo "SMOKE FAIL: check_log did not keep a copy of the log"; exit 1; }
echo "DISKFULL on the volume of the test" >> log-of-the-test.txt
mp 2 "check_log with a match" "$X/check_log" -F "$T/log-of-the-test.txt" -O "$T/log-of-the-test.old" -q DISKFULL
eq "$(cat out.txt)" "(1) < DISKFULL on the volume of the test" "check_log with a match"
mp 0 "check_log with nothing new" "$X/check_log" -F "$T/log-of-the-test.txt" -O "$T/log-of-the-test.old" -q DISKFULL
eq "$(cat out.txt)" "Log check ok - 0 pattern matches found" "check_log with nothing new"
mp 3 "check_log of no file" "$X/check_log" -F "$T/there-is-no-such-file.txt" -O "$T/log-of-the-test.old" -q DISKFULL
eq "$(cat out.txt)" "Log check error: Log file $T/there-is-no-such-file.txt does not exist!" "check_log of no file"
eq "$(ls "$H" | wc -l | tr -d ' ')" "0" "files the plugins left in TMPDIR"
MPERR=

# 9. TLS: stunnel in front of the stand-in web server, with a certificate for
# 127.0.0.1 made here. The key is removed on every way out (stopall).
echo "== TLS: $(date)"
seedwait "R1, openssl req"
BITS0=$BITS
rc=0
"$PERL" $R/monplugins-run.pl 300 "$T" "$H" "SHLIB_PATH=$OSSLLIB" "$OSSL" req -x509 -newkey ec \
  -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj /CN=127.0.0.1 \
  -addext subjectAltName=IP:127.0.0.1 -days 30 -keyout key.txt -out cert.txt > req.out 2> req.err || rc=$?
if [ "$rc" != 0 ] || [ ! -s cert.txt ] || [ ! -s key.txt ]; then
  cat req.out req.err
  echo "SMOKE FAIL: openssl req did not make the test certificate (exit $rc)"
  exit 1
fi
chmod 600 key.txt
pickport 47640
TP1=$PORT
cat > stunnel.conf << EOF
foreground = yes
syslog = no
debug = 7
output = $T/stunnel.log

[http-tls]
accept = 127.0.0.1:$TP1
connect = 127.0.0.1:$PHTTP
cert = $T/cert.txt
key = $T/key.txt
EOF
seedwait "R2, stunnel"
"$PERL" $R/monplugins-run.pl 3600 "$T" "$H" RUN_EXEC=1 "$STUNNEL" "$T/stunnel.conf" > stunnel.out 2>&1 &
BGS=$!
waitlisten $BGS "$TP1" "stunnel" stunnel.out
onlylocal "$TP1" "stunnel"
# An empty OpenSSL configuration of the test's own in place of the one
# compiled in.
cp /dev/null openssl-of-the-test.cnf
MPENV="OPENSSL_CONF=$T/openssl-of-the-test.cnf"
# Certificate and page in one connection: valid for 30 days, 5 wanted.
seedwait "R3, check_http with TLS"
mp 0 "check_http with TLS" "$X/check_http" -I 127.0.0.1 -p "$TP1" -u "$PAGE" -S -C 5 --continue-after-certificate -s "quick brown fox"
cat out.txt
has out.txt "^OK - Certificate '127\.0\.0\.1' will expire on " "the certificate line of check_http"
has out.txt '^HTTP OK: HTTP/1\.0 200 OK - ' "check_http with TLS"
NC=$((NC + 1))
waitconn $NC
has conn.txt " http request=\[GET $PAGE HTTP/1\.0\] .* status=200 .* end=done\$" "the request that came through TLS in the server's log"
# check_curl in one run: TLS, the certificate, a redirect that uriparser
# takes apart, and the page without TLS behind it. No -H: the plugin has no
# name to look up then.
seedwait "R4, check_curl with TLS and a redirect"
mp 0 "check_curl" "$X/check_curl" -I 127.0.0.1 -p "$TP1" -S -C 5 --continue-after-certificate \
  -u "$MOVED" -f follow -s "quick brown fox"
cat out.txt
has out.txt '^\[OK\] - ' "check_curl"
has out.txt "Testing https://127\.0\.0\.1:$TP1$MOVED" "check_curl, the first address"
has out.txt "Certificate '127\.0\.0\.1' will expire on " "check_curl, the certificate"
has out.txt 'HTTP/1\.[01] 302 Found' "check_curl, the redirect"
has out.txt "Testing http://127\.0\.0\.1:$PHTTP$PAGE" "check_curl, the second address"
has out.txt 'HTTP/1\.[01] 200 OK' "check_curl, the page"
has out.txt '\[OK\] - .*quick brown fox' "check_curl, the text in the page"
NC=$((NC + 1))
waitconn $NC
has conn.txt " http request=\[GET $MOVED HTTP/1\.[01]\] .* agent=\[check_curl/v3\.0\.3 (monitoring-plugins 3\.0\.3, libcurl/8\.24\.0.* status=302 .* end=done\$" "the first request of check_curl in the server's log"
NC=$((NC + 1))
waitconn $NC
has conn.txt " http request=\[GET $PAGE HTTP/1\.[01]\] .* agent=\[check_curl/v3\.0\.3 .* status=200 .* end=done\$" "the second request of check_curl in the server's log"
stopit $BGS "stunnel" stunnel.out
BGS=
rm -f "${T:?}/key.txt"
eq "$STATUS" "0" "exit status of stunnel after TERM"
grep ' ciphersuite: ' stunnel.log || true
eq "$(grep -c 'Service \[http-tls\] accepted connection from 127\.0\.0\.1:' stunnel.log || true)" "2" "connections in stunnel's log (check_http, check_curl)"
has stunnel.log ': TLSv1\.[23] ciphersuite: ' "TLS 1.2 or 1.3 in stunnel's log"

# 10. check_snmp against the stand-in agent (agent.pl). The library gets
# empty directories of the test's own for its configuration, its MIB files
# and its state. A Counter64 above 2^32 and below 2^64: 5000000000, with a
# warning at 4999999999, which belongs to the first object alone.
echo "== SNMP: $(date)"
mkdir snmp-conf snmp-mibs snmp-state
seedwait "R5, check_snmp"
"$PERL" $R/monplugins-run.pl 600 "$T" "$H" RUN_EXEC=1 "$PERL" $R/monplugins-agent.pl \
  "$T/stand-in-agent.port" 600 > agent.log 2>&1 &
BGA=$!
n=0
while [ ! -f stand-in-agent.port ]; do
  if ! kill -0 $BGA 2> /dev/null || [ $n -ge 60 ]; then
    cat agent.log
    echo "SMOKE FAIL: the stand-in agent did not write its port"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
PSNMP=$(cat stand-in-agent.port)
netstat -an | grep "\.$PSNMP " || true
MPENV="OPENSSL_CONF=$T/openssl-of-the-test.cnf SNMPCONFPATH=$T/snmp-conf SNMP_PERSISTENT_DIR=$T/snmp-state MIBDIRS=$T/snmp-mibs MIBS="
mp 1 "check_snmp" "$X/check_snmp" -H 127.0.0.1 -p "$PSNMP" -C public \
  -o 1.3.6.1.2.1.31.1.1.1.6.1,1.3.6.1.2.1.1.1.0 -w 4999999999
MPENV=
cat out.txt
has out.txt '^\[WARNING\] - ' "check_snmp"
has out.txt '\[OK\] - SNMP query was successful' "check_snmp, the query"
has out.txt '\[WARNING\] - .*3\.6\.1\.2\.1\.31\.1\.1\.1\.6\.1 .*Value: 5000000000 - number violates warning threshold' "check_snmp, the counter of 64 bits"
has out.txt '\[OK\] - .*3\.6\.1\.2\.1\.1\.1\.0 .*test agent' "check_snmp, the string"
has out.txt '=5000000000c;' "the numbers of check_snmp"
stopit $BGA "the stand-in agent" agent.log
BGA=
eq "$STATUS" "0" "exit status of the stand-in agent after TERM"
cat agent.log
eq "$(grep '^GET ' agent.log)" "GET 1.3.6.1.2.1.31.1.1.1.6.1 1.3.6.1.2.1.1.1.0" "what the agent was asked, in one request"
eq "$(grep -c '^IGNORED ' agent.log || true)" "0" "requests the agent did not answer"
bits
echo "prngd counts $BITS bits after the five starts of OpenSSL's generator ($BITS0 before the first)"

# The server saw the connections of the test and no other.
stopit $BGV "the stand-in server" server.out
BGV=
eq "$STATUS" "0" "exit status of the stand-in server after TERM"
cat stand-in-server.log server.out
has stand-in-server.log "^END term conns=$NC\$" "the last line of the server's log"
eq "$(grep -c ' end=done$' stand-in-server.log || true)" "$NC" "connections in the server's log that ended as planned"
eq "$(wc -c < server.out | tr -d ' ')" "0" "bytes the server wrote to its standard output and error"
for p in "$PHTTP" "$PBAN" "$PSMTP" "$PSSH" "$TP1"; do
  if netstat -an | grep "127\.0\.0\.1\.$p .*LISTEN" > /dev/null; then
    echo "SMOKE FAIL: something still listens on 127.0.0.1 port $p after the test"
    exit 1
  fi
done
ls -la "$H"
echo "== smoke test done: $(date)"

# The scratch files go one by one, and rmdir fails on anything unexpected.
for f in probe probe-libs probe-dhcp.o probe.cc probe.txt probe-libs.txt probe.err uri.cc \
    swapinfo.txt uptime.txt ping.txt fping.txt host.err mpsleeptest sleeper.out ps.txt \
    ps-line.txt cc-lines.txt staged-want.tmp staged-want.txt staged.txt loadlist.one \
    loadlist.txt nm.txt nm.err stdin-of-part-zero.txt env.txt env.err out.txt err.txt \
    egd.txt bdf.txt listen.txt conn.txt server.out stand-in-server.ports \
    stand-in-server.log stand-in-agent.port agent.log file-of-the-age-test.txt \
    log-of-the-test.txt log-of-the-test.old cert.txt req.out req.err stunnel.conf \
    stunnel.out stunnel.log openssl-of-the-test.cnf; do
  rm -f "${T:?}/$f"
done
rm -f "${T:?}/home/.rnd"
# What the Net-SNMP library may write of its own accord.
rm -f "${T:?}/snmp-mibs/.index" "${T:?}/snmp-state/snmpapp.conf" "${T:?}/snmp-state/check_snmp.conf"
cd /build/tmp
for d in "$T/snmp-conf" "$T/snmp-mibs" "$T/snmp-state" "$H" "$T"; do
  rmdir "$d" || { echo "SMOKE FAIL: the smoke test left files behind in $d"; ls -laR "$d"; exit 1; }
done

# ---------------------------------------------------------------------------
# Gates. tools/depot-names.sh is not among them: it looks at bin/, and this
# depot has none.
echo "== gates: $(date)"
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "FAIL: tools/depot-deps.sh: exit $rc"
  exit 1
fi
for g in depot-pread.sh depot-pstat.sh depot-iconv.sh; do
  rc=0
  sh /sd/xfer/tools/$g "$P" || rc=$?
  if [ "$rc" != 0 ]; then
    echo "FAIL: tools/$g: exit $rc (1: the programs listed above; 2: it could not look)"
    exit 1
  fi
done
# libcurl.a may call the libc fnmatch (lib/curl_fnmatch.c), for the wildcards
# of an FTP address, which check_curl never asks for. No other program may.
rc=0
fnm=$(sh /sd/xfer/tools/depot-fnmatch.sh "$P") || rc=$?
echo "$fnm"
case "$rc:$fnm" in
  "0:"|"1:LIBCFNMATCH:$X/check_curl") ;;
  *)
    echo "FAIL: tools/depot-fnmatch.sh: exit $rc; the recipe allows check_curl and no other program (2: it could not look)"
    exit 1
    ;;
esac
rc=0
sh /sd/xfer/tools/depot-printf.sh -t "$SRC" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: tools/depot-printf.sh -t $SRC: exit $rc (1: an object listed above calls the libc printf family or holds %lc; 2: it found no object to look at)"
  exit 1
fi
rc=0
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: tools/depot-buildpaths.pl: exit $rc (1: a file listed above names a directory of the build host; 2: it could not look)"
  exit 1
fi

echo "== package: $(date)"
cp $R/monplugins.psf "$PSF"
for cs in monplugins.configure monplugins.unconfigure; do
  cp $R/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/monplugins-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
echo "== copy to /sd/out: $(date)"
cp /build/depots/monplugins-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/monplugins-build.status
trap - EXIT

#!/usr/bin/sh
# msmtp 1.8.34 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0, with
# the static OpenSSL 3.5.10 of recipes/openssl linked in.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
# Run four times on 2026-12-26 (queue jobs 277, 280, 283 and 285); the
# fourth built the depot. The three before stopped at the manual page
# (groff's "\:"), at EX_CONFIG, and at a log line the test had written
# down without two of its fields; each place below says so.
#
# Source: https://marlam.de/msmtp/releases/msmtp-1.8.34.tar.xz (2026-07-31,
#   the newest release on https://marlam.de/msmtp/download/).
#   sha256 84e8fe2a5a80a1ee7802013b3fbdb846a3f27a4163cf37a1c6d7c7f888873ead
#   cksum 129820654, 463940 bytes.
#   Upstream publishes no checksum file. It publishes a detached OpenPGP
#   signature, msmtp-1.8.34.tar.xz.sig, and on https://marlam.de/msmtp/contact/
#   a link to the key, https://marlam.de/key.txt. On the workstation gpg
#   answered "Good signature" for the archive with that key (RSA 2048,
#   2F61 B482 8BBA 779A ECB3 F327 03A2 A4AB 1E32 FD34, Martin Lambers). The
#   key came from the same site as the archive and nothing else vouches for
#   it: the check says that the archive is the one that key signed.
#
# Staged by the launching session before the run:
#   /sd/xfer/src/msmtp-1.8.34.tar.xz
#   /sd/xfer/recipes/build-msmtp.sh (this file), msmtp.psf, msmtp.configure,
#   msmtp.unconfigure, and the helpers of recipes/msmtp as msmtp-<file>:
#   msmtp-hpux.patch msmtp-probe.c msmtp-run.pl msmtp-relay.pl
#   /sd/xfer/tools/: hpuxc99.sh hpuxc99.c hpuxc99.h hpuxc99-iconv.c
#   hpuxc99-test.c hpux-getopt.sh hpux-getopt.c hpux-getopt.h
#   hpux-getopt-test.c hpux-getopt-test.args hpux-getopt-test.want
#   man-hpux.pl egd-level.pl make-implicit.sh depot-deps.sh depot-pread.sh
#   depot-printf.sh
# It needs, built or installed: the static OpenSSL of recipes/openssl
# (/build/pkg/openssl-3.5.10), an openssl program, the staged stunnel of
# recipes/stunnel (/build/pkg/stunnel-5.83), /opt/pkgconf, /opt/xz, prngd.
#
# What is in the depot (/opt/msmtp)
#   bin/msmtp, share/man/man1/msmtp.1, and in share/doc/msmtp the licence
#   (COPYING), AUTHORS, NEWS, README, THANKS, upstream's two example
#   configuration files and README.hpux. The depot's configure script links
#   /usr/local/bin/msmtp and /usr/local/man/man1/msmtp.1 and nothing else.
# What is not
#   - No configuration file, and no directory etc. The configure script
#     writes none.
#   - No link named sendmail or mailx.
#   - No certificate bundle. README.hpux says that tls_trust_file has to be
#     set, and names no file.
#   - No msmtpd (--with-msmtpd=no). src/msmtpd.c needs strnlen(), vsyslog(),
#     setlinebuf(), CLOCK_MONOTONIC and strftime("%F"), none of which this
#     libc has as msmtpd wants them, it asks the name service about every
#     client (two getnameinfo() calls with NI_NAMEREQD), and it is a server
#     that would want a start script. That is a port of its own, not a
#     patch of a few lines.
#   - None of scripts/ (msmtpq, msmtpqueue, find_alias, set_sendmail): they
#     are bash scripts, and the first two keep a queue in the user's home.
#   - No NLS, no libidn2, no libsecret or other keyring, no GNU SASL, no
#     GnuTLS. Without GNU SASL msmtp authenticates with its own code: plain,
#     login, cram-md5, external, oauthbearer and xoauth2 (src/smtp.c,
#     smtp_client_supports_authmech). No scram-*, digest-md5, gssapi, ntlm.
#   - No setuid or setgid bit (checked on the staged tree).
#
# TLS: OpenSSL, directly. msmtp 1.8.34 has three TLS back ends (GnuTLS,
#   OpenSSL, libtls) and takes OpenSSL with --with-tls=openssl, so LibreTLS
#   is not needed. configure finds the library with pkg-config only
#   (PKG_CHECK_MODULES([libssl], [openssl >= 0.0])); the macro takes
#   libssl_CFLAGS and libssl_LIBS from the environment instead, and those
#   name the two static archives through links under /build/src (as
#   recipes/stunnel and recipes/lynx do), so that no libssl.sl can be
#   picked. configure still wants a pkg-config program to exist: the
#   installed /opt/pkgconf one is named, with an empty directory as its
#   only search path. recipes/wget links the same two archives with
#   nothing more.
#
# Changes to the source (hpux.patch, six files, each hunk says its trap):
#   - src/tools.c, print_time_rfc2822(): the Date header msmtp adds. The
#     11.11 strftime() writes the name of the zone for %z; the patch
#     computes the offset from localtime() and gmtime().
#   - src/tools.c and tools.h, hpux_tmpfile(): msmtp keeps the header of
#     every mail in a tmpfile(). HP's tmpfile() makes its file in /var/tmp
#     whatever TMPDIR says (tmpfile(3S) on 11.11, as read; not seen on the
#     host). The replacement makes it in TMPDIR, or /var/tmp, with mkstemp()
#     under umask 077, and unlinks it at once. The smoke test would write
#     to /var/tmp without it.
#   - src/net.c, net_open_socket(): a host that is an IPv4 address in
#     digits is resolved with AI_NUMERICHOST first, and --serverinfo makes
#     no reverse lookup for it.
#   - src/net.c and src/msmtp.c: HAVE_LIBRESOLV is taken away. The SRV
#     lookup of --configure reads the answer through an unsigned short
#     pointer (a bus error on PA-RISC for an odd address) and cannot be
#     tried without a name server. --configure then says "this system lacks
#     libresolv" and ends with 69. No resolver library is linked.
#   - src/xalloc.c: <limits.h> for INT_MAX.
#   - src/msgid.c: CLOCK_BOOTTIME and CLOCK_MONOTONIC do not exist here;
#     the real time is read twice. And the name hashed into a Message-ID
#     is gethostname()'s, not the canonical name from the name service.
#
# Files msmtp opens, and what the recipe does about each
#   - SYSCONFDIR/msmtprc = /opt/msmtp/etc/msmtprc: read by every run that
#     sends, asks --serverinfo or --pretend, unless --host is given; a
#     missing file is passed over. REFUSE at the top when it exists.
#   - SYSCONFDIR/netrc and ~/.netrc: only for an account with "auth" and no
#     password. REFUSE at the top for the first; HOME is in the scratch
#     directory for the second, and no test has such an account.
#   - SYSCONFDIR/mailname: only for %M in "from". REFUSE at the top.
#   - ~/.msmtprc or $XDG_CONFIG_HOME/msmtp/config: every run of the test
#     names its file with --file and has HOME and XDG_CONFIG_HOME in the
#     scratch directory (run.pl makes the environment from nothing).
#     --version only asks whether the two exist.
#   - /dev/tty and getpass(): the password prompt, for "auth" without a
#     password anywhere. Not exercised.
#   - the log file ("logfile", opened for append and locked with fcntl):
#     in the scratch directory. "syslog off" in every account of the test.
#   - the temporary files: hpux_tmpfile() above, TMPDIR in the scratch
#     directory.
#   - through OpenSSL, in a run with "tls on": /opt/openssl/ssl/openssl.cnf
#     when it exists (left as it is, as recipes/stunnel does; the recipe
#     prints whether it is there), the trust file, and ~/.rnd only when
#     OpenSSL has no seed.
#   - /opt/msmtp/share/config.site and /opt/msmtp/etc/config.site would be
#     read by configure: REFUSE at the top, and CONFIG_SITE is unset.
#
# Name lookups, every one in the source of the program that is built
#   - src/net.c net_open_socket(): getaddrinfo() for "host" (and for a
#     proxy). With hpux.patch an address in digits is taken with
#     AI_NUMERICHOST. Every account of the test has host 127.0.0.1.
#   - the same function: getnameinfo(NI_NAMEREQD), only for --serverinfo;
#     skipped for an address in digits (hpux.patch). The other
#     getnameinfo() there has NI_NUMERICHOST.
#   - src/net.c net_get_canonical_hostname(): gethostname() and
#     getaddrinfo(AI_CANONNAME). Called for a generated Message-ID (taken
#     out by hpux.patch) and for %C in "from" or "domain". No test uses %C;
#     "domain" is a literal in every account.
#   - src/tools.c get_hostname(): gethostname() only, for %H and now for
#     the Message-ID.
#   - src/net.c net_get_srv_record(): res_query(). Not compiled (above).
#   - getservbyname(): not called; "port" is a number.
#
# printf: the 11.11 libc printf family is pre-C99. msmtp's own formats are
#   plain (no %zu, %jd, %td, %lld in src/), but two places rely on what
#   vsnprintf() returns: the vasprintf() of src/xalloc.c measures with a
#   null buffer, and smtp_send_cmd() and msmtp_get_log_info() compare the
#   return with the buffer size. The libc function returns -1 there. So
#   tools/hpuxc99.h is forced into every compile and libhpuxc99.a linked;
#   tools/depot-printf.sh -t looks at every object at the end.
# 64-bit offsets: configure decides (AC_SYS_LARGEFILE), and the probe under
#   config.h prints the size of off_t the build has. The only offset calls
#   are three fseeko(f, 0, SEEK_SET); -D_LARGEFILE_SOURCE is given as
#   recipes/wget gives it, and tools/make-implicit.sh stops the build when
#   the function was called without a declaration.
# Replacement functions: the source brings strndup() and vasprintf() for
#   itself (AC_CHECK_FUNCS); getopt_long() and <getopt.h> come from
#   tools/hpux-getopt.c, which ends the options at the first operand, so
#   the tests write the options first and "--" before the recipients.
# Timeouts (src/net.c): "timeout" is off unless set. With a value the
#   connect is made non-blocking and waited for with select(); reads and
#   writes are limited with setsockopt(SO_RCVTIMEO, SO_SNDTIMEO), whose
#   result msmtp throws away. Whether 11.11 honours the two options is
#   what probe.c reports, and README.hpux gets its sentence from that line.
#   Every run of the test also has the limit of run.pl.
#
# The package's own tests (tests/*.sh) are bash scripts that start msmtpd
#   on ::1 ports 12345 and 12346 and send through it. This build has no
#   msmtpd and the host no IPv6, so they are not run and there is no
#   check.sh. None of them calls dd.
#
# Not seen on the build host when this was written: nothing of it. The
# recipe was written on the workstation from the source.
set -e
BGR=
BGS=
stopall() {
  for p in $BGS $BGR; do
    kill "$p" 2> /dev/null || true
  done
  for p in $BGS $BGR; do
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
  rm -f "/build/tmp/msmtp-smoke-check.$$/key.txt"
}
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/msmtp-build.status; stopall || true' EXIT
trap 'exit 143' HUP INT TERM
VER=1.8.34
TARSUM=84e8fe2a5a80a1ee7802013b3fbdb846a3f27a4163cf37a1c6d7c7f888873ead
TARBALL=/sd/xfer/src/msmtp-${VER}.tar.xz
SRC=/build/src/msmtp-${VER}
STAGE=/build/pkg/msmtp-${VER}
DEPOT=/build/depots/msmtp-${VER}
PSF=/build/src/msmtp.psf
P="$STAGE/opt/msmtp"
T=/build/tmp/msmtp-smoke-check.$$
H="$T/home"
K=/build/src/msmtp-compat
C99=/build/src/msmtp-hpuxc99
R=/sd/xfer/recipes
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
PKGCONF=/opt/pkgconf/bin/pkg-config
STUNNEL=/build/pkg/stunnel-5.83/opt/stunnel/bin/stunnel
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
# Files the program that is built here has compiled in and reads when they
# exist, and the two site files configure would read. One of them from an
# earlier install would change what the test sees.
for f in /opt/msmtp/etc/msmtprc /opt/msmtp/etc/netrc /opt/msmtp/etc/mailname \
    /opt/msmtp/share/config.site /opt/msmtp/etc/config.site; do
  if [ -e "$f" ] || [ -h "$f" ]; then
    echo "REFUSE: $f exists. The msmtp of this build reads /opt/msmtp/etc/msmtprc, netrc and mailname by itself, and its configure reads the config.site files; the build and its test must not depend on what an earlier install left there. Move the file away for the build."
    exit 1
  fi
done
if [ ! -x "$STUNNEL" ]; then
  echo "REFUSE: no $STUNNEL. The smoke test puts the staged stunnel of recipes/stunnel in front of its stand-in relay for the TLS check; build stunnel first."
  exit 1
fi
if [ ! -x "$PKGCONF" ]; then
  echo "REFUSE: no $PKGCONF. msmtp's configure stops without a pkg-config program (PKG_PROG_PKG_CONFIG), also when the library is named to it."
  exit 1
fi
umask 022
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES || true
# What configure would take from the environment of whoever started the
# build. The names this recipe uses itself are given on configure's line.
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL || true
unset PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR || true
unset libgnutls_CFLAGS libgnutls_LIBS libtls_CFLAGS libtls_LIBS || true
unset libgsasl_CFLAGS libgsasl_LIBS libidn2_CFLAGS libidn2_LIBS || true
unset libsecret_CFLAGS libsecret_LIBS || true

# Everything the build, the smoke test and the packaging use is asked for
# here, before the compile.
for f in "$TARBALL" $R/msmtp.psf $R/msmtp.configure $R/msmtp.unconfigure \
    $R/msmtp-hpux.patch $R/msmtp-probe.c $R/msmtp-run.pl $R/msmtp-relay.pl \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c /sd/xfer/tools/hpuxc99.h \
    /sd/xfer/tools/hpuxc99-iconv.c /sd/xfer/tools/hpuxc99-test.c \
    /sd/xfer/tools/hpux-getopt.sh /sd/xfer/tools/hpux-getopt.c \
    /sd/xfer/tools/hpux-getopt.h /sd/xfer/tools/hpux-getopt-test.c \
    /sd/xfer/tools/hpux-getopt-test.args /sd/xfer/tools/hpux-getopt-test.want \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/egd-level.pl \
    /sd/xfer/tools/make-implicit.sh /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-printf.sh \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing (the helpers of recipes/msmtp are staged as /sd/xfer/recipes/msmtp-<file>, the tools under /sd/xfer/tools, and the static OpenSSL comes from recipes/openssl)"
    exit 1
  fi
done
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$XZ" "$OSSL" "$PKGCONF" "$STUNNEL" \
    /usr/bin/patch /usr/bin/env /usr/bin/id /usr/bin/cat /usr/bin/sh /usr/bin/sleep \
    /usr/ccs/bin/nm /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for n in tbl neqn nroff col netstat cksum awk sed find sort cmp wc tr head tail \
    ls chmod chown grep date ar; do
  if ! type "$n" > /dev/null 2>&1; then
    echo "REFUSE: no $n in $PATH"
    exit 1
  fi
done
for f in run relay; do
  "$PERL" -c $R/msmtp-$f.pl || { echo "REFUSE: perl does not take $R/msmtp-$f.pl"; exit 1; }
done
"$PERL" -MDigest::SHA -MTime::Local -MMIME::Base64 -MPOSIX -e 1 ||
  { echo "REFUSE: $PERL has not got Digest::SHA, Time::Local, MIME::Base64 and POSIX, which the checks of the smoke test use"; exit 1; }
if [ "$(/usr/bin/id -u)" != "0" ]; then
  echo "REFUSE: not root. swpackage needs it, and one check of the smoke test runs msmtp as the user bin (root is not asked for the mode of its configuration file)."
  exit 1
fi
if ! "$PERL" -e 'my @pw = getpwnam("bin"); exit(@pw && $pw[2] != 0 ? 0 : 1)'; then
  echo "REFUSE: no user bin (or bin is uid 0). The smoke test runs msmtp as bin for the check of the configuration file's owner and mode."
  exit 1
fi
if ! "$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' /var/run/egd-pool; then
  echo "REFUSE: /var/run/egd-pool is not a socket: prngd is not running. The OpenSSL in msmtp, in stunnel and in the openssl program of the TLS check takes its seed from there."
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
# mancheck <page> <last section heading> <phrase>...: the page as HP's man
# would format it. No line on stderr, the last heading is there (nroff
# stops printing at what it cannot read), and each phrase is in the text.
mancheck() {
  page=$1
  last=$2
  shift 2
  cp /dev/null "$T/man.err"
  tbl -TX "$page" 2>> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
  if [ -s "$T/man.err" ]; then
    head -n 20 "$T/man.err"
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" "$T/man.txt" > /dev/null || {
    echo "SMOKE FAIL: no heading '$last' in the formatted $page"
    tail -n 20 "$T/man.txt"
    exit 1
  }
  pl "$T/man.txt" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' "$@"
}
# pl <standard input> <perl argument>...: a perl helper of the checks. It
# goes through run.pl like every other program the test starts: the
# environment and HOME of the test, and 60 seconds at most.
pl() {
  plin=$1
  shift
  "$PERL" $R/msmtp-run.pl 60 "$T" "$H" "RUN_STDIN=$plin" "$PERL" "$@"
}
# The phrases. Each is one word, or one short line of its own in the page,
# so that no line break, no page break and no hyphen can fall into it: the
# NAME line, a line of the example with its backslash, two words with
# double quotes (lines 317 and 690 of doc/msmtp.1), a line of the aliases
# example and the last line of the page.
manphrases() {
  mancheck "$1" "SEE ALSO" 'msmtp - An SMTP client' \
    '# $ secret-tool store --label=msmtp \' '("smtp"),' '%H:%M:%S").' \
    'default: admin@domain.example' 'sendmail(8), netrc(5) or ftp(1)'
}
# probe <label> <compiler flag>...: recipes/msmtp/probe.c compiled with
# the flags of the build and the ones given, and run. Its lines are left
# in probe.txt.
probe() {
  label=$1
  shift
  rm -f "${T:?}/probe"
  "$CC" -O2 -Wall -D_LARGEFILE_SOURCE "$@" -include "$C99/hpuxc99.h" -o "$T/probe" \
    $R/msmtp-probe.c "$C99/libhpuxc99.a" > "$T/probe.cc" 2>&1 || {
    cat "$T/probe.cc"
    echo "FAIL: recipes/msmtp/probe.c does not compile ($label). Its head says which names of the system it needs; src/net.c and src/tools.c need the same."
    exit 1
  }
  cat "$T/probe.cc"
  sh /sd/xfer/tools/make-implicit.sh "$T/probe.cc" || {
    echo "FAIL: probe.c ($label) called a function with a 64-bit argument without a declaration; src/msmtp.c calls fseeko() the same way"
    exit 1
  }
  rc=0
  "$PERL" $R/msmtp-run.pl 60 "$T" "$H" TZ=EST5EDT "$T/probe" > "$T/probe.txt" 2> "$T/probe.err" || rc=$?
  cat "$T/probe.txt" "$T/probe.err"
  if [ "$rc" != 0 ]; then
    echo "FAIL: the probe ($label) ended with $rc. A line \"probe: FAIL\" above says which assumption of the recipe or of hpux.patch is wrong on this host."
    exit 1
  fi
  eq "$(tail -n 1 "$T/probe.txt")" "probe: done" "the last line of the probe ($label)"
  eq "$(grep -c 'FAIL' "$T/probe.txt" || true)" "0" "FAIL lines of the probe ($label)"
  # TZ=EST5EDT is five hours behind UTC, four in summer.
  has "$T/probe.txt" '^probe: zone offset -0[45]00 (TZ is EST5EDT)$' "the zone offset hpux.patch computes, under TZ=EST5EDT ($label)"
  has "$T/probe.txt" '^probe: SO_RCVTIMEO [a-z]' "the SO_RCVTIMEO line of the probe ($label)"
}

# Checksums. cksum is the system's own; sha256 through perl's Digest::SHA.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "129820654 463940" "cksum and size of $TARBALL"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of $TARBALL"

# The OpenSSL the program is linked with: the release the depot's
# description names.
OV=$(sed -n 's/^ *# *define  *OPENSSL_VERSION_TEXT  *"\(.*\)" *$/\1/p' "$SSL/include/openssl/opensslv.h")
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: $SSL/include/openssl/opensslv.h says [$OV], and msmtp.psf says OpenSSL 3.5.10"; exit 1 ;;
esac
echo "OpenSSL: $OV, from $SSL"
echo "the openssl program of the test: $OSSL"
ls -l /opt/openssl/ssl/openssl.cnf 2> /dev/null || echo "no /opt/openssl/ssl/openssl.cnf (OpenSSL reads it in the TLS runs of the test when it is there)"

for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
chmod 755 "$T"
mkdir "$H"
chmod 700 "$H"
# In two steps: a pipeline would hide a failure of xz.
"$XZ" -dc "$TARBALL" > "$T/src.tar" || { echo "FAIL: xz did not decompress $TARBALL"; exit 1; }
"$GTAR" -xf "$T/src.tar" -C /build/src || { echo "FAIL: tar did not unpack $T/src.tar into /build/src"; exit 1; }
rm -f "${T:?}/src.tar"
for f in configure src/Makefile.in src/msmtp.c src/net.c src/tools.c src/tools.h \
    src/xalloc.c src/msgid.c src/smtp.c src/conf.c src/mtls-openssl.c \
    doc/msmtp.1 doc/msmtprc-system.example doc/msmtprc-user.example \
    COPYING AUTHORS NEWS README THANKS; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC/$f"
    exit 1
  fi
done

# What configure and the link see of OpenSSL: links to the two archives
# and to the headers, and nothing else. And an empty directory for
# pkg-config to search.
mkdir -p "$K/ssl/lib" "$K/nopc"
for a in libssl.a libcrypto.a; do
  [ ! -h "$K/ssl/lib/$a" ] || rm -f "${K:?}/ssl/lib/$a"
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
[ ! -h "$K/ssl/include" ] || rm -f "${K:?}/ssl/include"
ln -s "$SSL/include" "$K/ssl/include"
eq "$(ls "$K/nopc" | wc -l | tr -d ' ')" "0" "files in $K/nopc, the directory pkg-config is given to search"

cd "$T"
ulimit -c 0

# Three cheap steps nobody has seen on this host come before the compile.
#
# 1. The manual page. doc/msmtp.1 is plain man(7): .TH .SH .IP .PP .RS .RE
# .B .BR .br and nothing else, no table. It prints the backslash at the
# end of three example lines as "\\", which is the escape of copy mode;
# "\e" is what every nroff prints as a backslash, HP's among them (the
# pages of recipes/stunnel and recipes/logrotate have it). Those three
# lines are rewritten, and tools/man-hpux.pl -s looks at the rest. The
# rest had one more thing in it: the example fingerprint is written with
# groff's break point between its bytes, 19 times "\:", and HP's nroff
# prints a vertical tab for each, which col reads as "one line up". The
# first run of this recipe (queue job 277) found half of that example
# printed over the 19 lines above it. tools/man-hpux.pl now takes the
# escape out, and the last check below is that none is left in the page.
echo "== manual page: $(date)"
eq "$(grep -c ' \\\\$' "$SRC/doc/msmtp.1" || true)" "3" "lines of doc/msmtp.1 that end in a doubled backslash"
"$PERL" -pe 's/ \\\\$/ \\e/' "$SRC/doc/msmtp.1" > "$T/man.tmp"
eq "$(grep -c ' \\\\$' "$T/man.tmp" || true)" "0" "lines that still end in a doubled backslash"
eq "$(grep -c ' \\e$' "$T/man.tmp" || true)" "3" "lines that end in the escape for a printed backslash"
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/man.tmp" > "$T/msmtp.1" || {
  echo "FAIL: tools/man-hpux.pl refused doc/msmtp.1"
  exit 1
}
manphrases "$T/msmtp.1"
echo "the manual page formats: $(wc -l < "$T/man.txt" | tr -d ' ') lines"
eq "$(grep -c '[^\\]\\:' "$T/msmtp.1" || true)" "0" "break-point escapes left in the manual page"

# 2. The C99 printf family and getopt_long(), each built and tried by its
# own script.
echo "== hpuxc99 and getopt_long: $(date)"
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" || { echo "FAIL: tools/hpuxc99.sh"; exit 1; }
sh /sd/xfer/tools/hpux-getopt.sh "$K/getopt" "$CC" || { echo "FAIL: tools/hpux-getopt.sh"; exit 1; }
for f in "$C99/hpuxc99.h" "$C99/libhpuxc99.a" "$K/getopt/libhpuxgetopt.a" "$K/getopt/include/getopt.h"; do
  if [ ! -f "$f" ]; then
    echo "FAIL: no $f after tools/hpuxc99.sh and tools/hpux-getopt.sh"
    exit 1
  fi
done
cd "$T"

# 3. The probe (its head says what it asks). Here with the 64-bit off_t
# given by hand; after configure it runs again under config.h itself.
echo "== probe: $(date)"
probe "before configure" -D_FILE_OFFSET_BITS=64
has probe.txt '^probe: sizeof time_t [0-9]*, long [0-9]*, off_t 8, ' "an off_t of 8 bytes with -D_FILE_OFFSET_BITS=64"

cd "$SRC"
# hpux.patch (see the head). HP's patch leaves a .orig beside each file.
/usr/bin/patch -p0 < $R/msmtp-hpux.patch \
  || { echo "FAIL: /usr/bin/patch did not apply recipes/msmtp/hpux.patch"; exit 1; }
for f in src/msgid.c src/msmtp.c src/net.c src/tools.c src/tools.h src/xalloc.c; do
  if [ -f "$f.rej" ]; then
    echo "FAIL: recipes/msmtp/hpux.patch left $f.rej"
    exit 1
  fi
done
# Every hunk carries the name of the patch in its comment.
eq "$(grep -c 'recipes/msmtp/hpux.patch' src/msgid.c || true)" "2" "hunks of hpux.patch in src/msgid.c"
eq "$(grep -c 'recipes/msmtp/hpux.patch' src/msmtp.c || true)" "1" "hunks of hpux.patch in src/msmtp.c"
eq "$(grep -c 'recipes/msmtp/hpux.patch' src/net.c || true)" "4" "hunks of hpux.patch in src/net.c"
eq "$(grep -c 'recipes/msmtp/hpux.patch' src/tools.c || true)" "2" "hunks of hpux.patch in src/tools.c"
eq "$(grep -c 'recipes/msmtp/hpux.patch' src/tools.h || true)" "1" "hunks of hpux.patch in src/tools.h"
eq "$(grep -c 'recipes/msmtp/hpux.patch' src/xalloc.c || true)" "1" "hunks of hpux.patch in src/xalloc.c"

# configure. libssl_CFLAGS and libssl_LIBS answer PKG_CHECK_MODULES, so
# pkg-config is asked about nothing; it is still given an empty directory
# to search and no other. The --with and --disable options name every
# library configure would look for by itself. AWK: gawk for config.status.
# EX_CONFIG: HP's <sysexits.h> ends at EX_NOPERM (77) and has no EX_CONFIG.
# configure finds the header, so src/tools.h does not use its own list, and
# src/msmtp.c stopped at "'EX_CONFIG' undeclared" (the second run of this
# recipe, queue job 280). 78 is the value of that list and of sendmail.
echo "== configure: $(date)"
eq "$(grep -c 'EX_CONFIG' /usr/include/sysexits.h || true)" "0" "lines of /usr/include/sysexits.h that name EX_CONFIG"
CC="$CC" CFLAGS="-O2" AWK="$GAWK" LDFLAGS= \
  CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -DEX_CONFIG=78 -I$K/getopt/include" \
  LIBS="$K/getopt/libhpuxgetopt.a $C99/libhpuxc99.a" \
  PKG_CONFIG="$PKGCONF" PKG_CONFIG_LIBDIR="$K/nopc" PKG_CONFIG_PATH= \
  libssl_CFLAGS="-I$K/ssl/include" \
  libssl_LIBS="$K/ssl/lib/libssl.a $K/ssl/lib/libcrypto.a" \
  ./configure --prefix=/opt/msmtp --sysconfdir=/opt/msmtp/etc \
  --with-tls=openssl --with-libgsasl=no --with-libidn=no --with-libsecret=no \
  --without-macosx-keyring --with-msmtpd=no --disable-gai-idn --disable-nls \
  --disable-dependency-tracking --disable-silent-rules > configure.out 2>&1 \
  || { tail -n 40 configure.out; echo "FAIL: configure (the whole output is $SRC/configure.out, and config.log beside it)"; exit 1; }
tail -n 12 configure.out
grep -E 'res_query|nanosleep|socket|fseeko|fmemopen|vasprintf|strndup|sysexits|select|pkg-config|libssl|large files|getpass|syslog' configure.out || true

# What configure made of it: its own summary, line by line as configure.ac
# writes it for these options. Nothing was found that was not named.
hasf configure.out 'Install prefix ......... : /opt/msmtp' "the prefix in configure's summary"
hasf configure.out 'NLS support ............ : no' "NLS in configure's summary"
hasf configure.out 'TLS support ............ : yes (Library: OpenSSL)' "TLS in configure's summary"
hasf configure.out 'IDN support ............ : no' "IDN in configure's summary"
hasf configure.out 'GNU SASL support ....... : no' "GNU SASL in configure's summary"
hasf configure.out 'Libsecret support (GNOME): no' "libsecret in configure's summary"
hasf configure.out 'MacOS X Keychain support : no' "the keychain in configure's summary"
hasf configure.out 'Build msmtpd ............: no' "msmtpd in configure's summary"
# config.h. The lines of AC_USE_SYSTEM_EXTENSIONS are "# define", with a
# blank. For the log: what the libc was found to have.
grep -E '^# *define (_HPUX_ALT_XOPEN_SOCKET_API|_XOPEN_SOURCE|_FILE_OFFSET_BITS|_LARGE_FILES|_LARGEFILE_SOURCE|PLATFORM|HAVE_[A-Z0-9_]*) ' config.h || true
for d in HAVE_LIBSSL HAVE_TLS; do
  eq "$(grep -c "^# *define $d 1" config.h || true)" "1" "\"define $d 1\" lines in config.h"
done
for d in HAVE_LIBGNUTLS HAVE_LIBTLS HAVE_LIBGSASL HAVE_LIBIDN HAVE_LIBSECRET \
    HAVE_GAI_IDN HAVE_MACOSXKEYRING ENABLE_NLS; do
  eq "$(grep -c "^# *define $d " config.h || true)" "0" "\"define $d\" lines in config.h"
done
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LIBS|LIBINTL|tls_CFLAGS|tls_LIBS|libgsasl_LIBS|libidn2_LIBS|libsecret_LIBS|sysconfdir|host) = ' src/Makefile > "$T/flags.txt" || true
cat "$T/flags.txt"
has "$T/flags.txt" '^sysconfdir = /opt/msmtp/etc$' "sysconfdir in src/Makefile"
has "$T/flags.txt" "^tls_LIBS = $K/ssl/lib/libssl.a $K/ssl/lib/libcrypto.a\$" "the two static archives, and nothing else, as tls_LIBS in src/Makefile"
has "$T/flags.txt" "^CPPFLAGS = .*-include $C99/hpuxc99.h " "the forced header in CPPFLAGS of src/Makefile"
for v in LIBINTL libgsasl_LIBS libidn2_LIBS libsecret_LIBS LDFLAGS; do
  eq "$(grep -c "^$v = *\$" "$T/flags.txt" || true)" "1" "the line \"$v =\" with nothing after it in src/Makefile"
done
# LIBS as configure left it: the two archives it was given, and -lresolv
# when its test for res_query() added that. Anything else is a library
# the recipe did not name. make gets LIBS without -lresolv below.
LIBSLINE=$(sed -n 's/^LIBS = //p' "$T/flags.txt")
case " $LIBSLINE " in
  *" $K/getopt/libhpuxgetopt.a $C99/libhpuxc99.a "*) ;;
  *) echo "FAIL: LIBS of src/Makefile is [$LIBSLINE], without the two archives configure was given"; exit 1 ;;
esac
for w in $LIBSLINE; do
  case "$w" in
    "$K/getopt/libhpuxgetopt.a"|"$C99/libhpuxc99.a"|-lresolv) ;;
    *) echo "FAIL: configure put [$w] into LIBS of src/Makefile, which the recipe did not name (the whole line: $LIBSLINE)"; exit 1 ;;
  esac
done

# The probe again, now under the config.h of the build: the feature test
# macros configure chose (AC_USE_SYSTEM_EXTENSIONS, AC_SYS_LARGEFILE) are
# the ones every file of msmtp is compiled with.
echo "== probe under config.h: $(date)"
probe "under config.h" -include "$SRC/config.h"
grep '^probe: sizeof ' "$T/probe.txt"
RCVT=$(sed -n 's/^probe: SO_RCVTIMEO \([a-z]*\).*$/\1/p' "$T/probe.txt")
echo "SO_RCVTIMEO on this host: $RCVT"
case "$RCVT" in
  honoured)
    TMOTEXT="The build's probe set a receive timeout of one second on a
  connection to itself and its read came back after that time, so on this
  system the setting limits the wait for the server's answers as well." ;;
  refused)
    TMOTEXT="In the build's probe setsockopt() refused SO_RCVTIMEO, and msmtp does
  not look at that result: on this system the setting limits the connect
  and nothing after it. A server that stops answering in the middle of a
  session keeps msmtp waiting; give msmtp a time limit of your own where
  that matters." ;;
  ignored)
    TMOTEXT="In the build's probe setsockopt() took SO_RCVTIMEO and the read waited
  all the same: on this system the setting limits the connect and nothing
  after it. A server that stops answering in the middle of a session
  keeps msmtp waiting; give msmtp a time limit of your own where that
  matters." ;;
  *)
    TMOTEXT="The build's probe could not tell whether this system honours the two
  options (its line began \"SO_RCVTIMEO $RCVT\"). Take it that the setting
  limits the connect only." ;;
esac

# The program only: "make all" at the top would also go into po, tests,
# doc and scripts.
echo "== make: $(date)"
"$MAKE" -j1 V=1 -C src LIBS="$K/getopt/libhpuxgetopt.a $C99/libhpuxc99.a" > make.out 2>&1 \
  || { tail -n 40 make.out; echo "FAIL: make (the whole output is $SRC/make.out)"; exit 1; }
echo "== make done: $(date)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
grep 'warning:' make.out || true
sh /sd/xfer/tools/make-implicit.sh make.out || {
  echo "FAIL: the compile calls a function with a 64-bit argument or result without a declaration"
  exit 1
}
# src/Makefile.am: seventeen sources and, with OpenSSL, mtls.c and
# mtls-openssl.c. Every one was compiled with the forced header.
NOBJ=$(ls src/*.o | wc -l | tr -d ' ')
eq "$NOBJ" "19" "objects in src/ (17 sources, mtls.c and mtls-openssl.c)"
eq "$(grep -c -e "-include $C99/hpuxc99.h" make.out || true)" "19" "compiles of make.out with the forced hpuxc99.h"
hasnot make.out 'lresolv' "a resolver library on a line of make.out"
BIN=src/msmtp
if [ ! -x "$BIN" ]; then
  echo "FAIL: make left no program $SRC/$BIN"
  tail -n 40 make.out
  exit 1
fi
if [ -f src/msmtpd ] || [ -f src/msmtpd.o ]; then
  echo "FAIL: make built msmtpd, which configure was told not to build"
  exit 1
fi
/usr/ccs/bin/nm "$BIN" > "$T/nm.txt" 2> "$T/nm.err" || { cat "$T/nm.err"; echo "FAIL: nm of $BIN"; exit 1; }
for s in hpux_tmpfile hpux_vsnprintf getopt_long SSL_connect; do
  if ! grep "$s" "$T/nm.txt" > /dev/null; then
    echo "FAIL: nm finds no $s in $BIN (hpux.patch, tools/hpuxc99.c, tools/hpux-getopt.c and libssl.a are all linked in)"
    exit 1
  fi
done
for s in res_query ns_initparse dn_expand; do
  if grep "$s" "$T/nm.txt" > /dev/null; then
    grep "$s" "$T/nm.txt"
    echo "FAIL: $BIN refers to $s: the SRV lookup hpux.patch takes out is in the program"
    exit 1
  fi
done
# The libraries it loads, read as recipes/ckermit reads them (a line of
# odump's list ends with the path): files of /usr/lib, and no resolver
# library. tools/depot-deps.sh looks at the same again before packaging.
/usr/ccs/bin/odump -sllibloadlist "$BIN" | grep -E '^ +[1-9][0-9]* ' > "$T/loadlist.txt" || true
cat "$T/loadlist.txt"
if [ ! -s "$T/loadlist.txt" ]; then
  echo "FAIL: odump lists no library for $BIN"
  exit 1
fi
eq "$(grep -v -c -E '/usr/lib/[^/]*$' "$T/loadlist.txt" || true)" "0" "libraries in the load list that are not files of /usr/lib"
eq "$(grep -c 'resolv' "$T/loadlist.txt" || true)" "0" "resolver libraries in the load list"

# "make install" is not run: the program, the page and the documents are
# copied by name.
echo "== stage: $(date)"
umask 022
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/msmtp"
cp "$BIN" "$P/bin/msmtp"
cp "$T/msmtp.1" "$P/share/man/man1/msmtp.1"
cp COPYING AUTHORS NEWS README THANKS "$P/share/doc/msmtp/"
cp doc/msmtprc-system.example doc/msmtprc-user.example "$P/share/doc/msmtp/"
cat > "$P/share/doc/msmtp/README.hpux" << EOF
msmtp ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

Built with GCC 9.5.0 by recipes/msmtp/build.sh of the hpux-depots
repository, from https://marlam.de/msmtp/releases/msmtp-${VER}.tar.xz.
${OV} is linked in from its static archives; the
program loads the system's own libraries from /usr/lib and nothing else.

msmtp hands one mail to an SMTP server. It takes the command line of
sendmail, reads the mail on standard input and ends with a status of
sysexits.h. It keeps no queue: when the server cannot be reached the
status is 75 and the mail is still with the caller.

In the depot

  /opt/msmtp/bin/msmtp
  /opt/msmtp/share/man/man1/msmtp.1
  /opt/msmtp/share/doc/msmtp/      this file, COPYING, AUTHORS, NEWS,
                                   README, THANKS, msmtprc-system.example
                                   and msmtprc-user.example
  /usr/local/bin/msmtp and /usr/local/man/man1/msmtp.1 are links. The
  depot's configure script makes them and its unconfigure script removes
  them.

Not in the depot

  No configuration file. msmtp reads /opt/msmtp/etc/msmtprc when it is
  there and then ~/.msmtprc (or \$XDG_CONFIG_HOME/msmtp/config); the
  option --file names another file in place of the second. The depot
  makes none of them and no directory /opt/msmtp/etc. The two example
  files are upstream's and are examples, not defaults. Lines in them that
  do not fit this build: "msmtp --configure", the keyring ("secret-tool")
  and "tls_trust_file" left to its default (see TLS below).

  No link named sendmail or mailx. /usr/sbin/sendmail and /usr/bin/mailx
  of the system stay what they are. A program that is to send through
  msmtp is given the path /usr/local/bin/msmtp.

  No certificate bundle (see TLS below).

  No msmtpd, the small SMTP server of the package, and none of its
  scripts (msmtpq, msmtpqueue, find_alias, set_sendmail), which are bash
  scripts.

  No setuid or setgid bit.

TLS

  "tls on" needs to be told which authorities to trust, and this depot
  brings no list of them. Set tls_trust_file in every account that has
  "tls on", to a file of certificates in PEM format that you keep:

      tls on
      tls_trust_file <file>

  Without that line msmtp takes the value "system" and asks OpenSSL for
  its default places, which for the OpenSSL linked in are under
  /opt/openssl/ssl. This depot puts nothing there. As the source reads,
  with nothing there no server certificate passes: msmtp says "TLS
  certificate verification failed" and ends with the status 69.
  tls_fingerprint pins one server certificate instead of a list.

  The server's name is compared with the DNS names and the common name
  of its certificate. "host" given as an address matches a certificate
  whose common name is that address.

  msmtp's OpenSSL code does not have tls_priorities, tls_crl_file and
  tls_min_dh_prime_bits: an account that sets one of them ends with
  "feature not yet implemented for OpenSSL". It does not print the TLS
  version and cipher either: --debug and --serverinfo print "not
  available" under "TLS session parameters".

  time_t has 32 bits on this system. --debug and --serverinfo print the
  dates of the server's certificate and, as the source reads, stop with
  "cannot get TLS certificate info" for a certificate that ends after
  January 2038. A run without those options does not read the dates.
  That was read in src/mtls-openssl.c and not tried.

Random numbers

  11.11 has no /dev/urandom and no /dev/random. The OpenSSL in this
  program takes its seed from an entropy daemon that speaks the EGD
  protocol (prngd), on the first of these sockets that answers:
      /var/run/egd-pool  /dev/egd-pool  /etc/egd-pool  /etc/entropy
  Only an account with "tls on" needs it. As the source reads, without a
  seed msmtp looks for the file RANDFILE names or ~/.rnd and ends with
  "cannot initialize TLS library" and the status 70 when there is none.
  A mail sent without TLS calls nothing of OpenSSL.

Authentication

  Built without GNU SASL. The methods msmtp has in its own code are left:
  plain, login, cram-md5, external, oauthbearer and xoauth2. There is no
  scram-sha-*, digest-md5, gssapi or ntlm. "auth on" picks plain,
  cram-md5 or login, in that order, and only on a TLS connection; without
  TLS a method has to be named ("auth cram-md5").

  The password comes from "password" in the configuration file, from the
  command "passwordeval" names, from ~/.netrc or /opt/msmtp/etc/netrc, or
  from a prompt on the terminal. There is no keyring.

  A configuration file with a "password" line has to belong to the user
  who runs msmtp and may have no permission beyond read and write for
  that user (chmod 600). Otherwise msmtp ends with the status 78. msmtp
  does not make this check when it runs as root.

Names and addresses

  IPv4 only: this system makes no IPv6 socket.

  "host" written as an IPv4 address is used as it is, and no name service
  is asked about it; that is a change of this build
  (recipes/msmtp/hpux.patch). --serverinfo prints such a host without a
  name. A host name is looked up as /etc/nsswitch.conf says.

  A Message-ID that msmtp adds is made from the time, the process id,
  the sender and the name gethostname() gives. Upstream asks the name
  service for the canonical name of the host at this place; this build
  does not.

  "%C" in "from" or "domain" still asks the name service for the
  canonical name of this host. "%H" is the name gethostname() gives, or
  HOSTNAME from the environment.

  --configure, which makes an account from the SRV records of a mail
  domain, is not in this build: it says "this system lacks libresolv"
  and ends with the status 69.

Things to know

  Options come before the recipients. The libc has no getopt_long(); the
  one of this build ends the options at the first argument that is not
  one, so in "msmtp user@example.com -t" the "-t" is a recipient. "--"
  ends the options: msmtp -t -- user@example.com

  "timeout" is off unless it is set. With a number of seconds msmtp
  limits the connect with select() and asks the system to limit every
  read and write (SO_RCVTIMEO and SO_SNDTIMEO).
  ${TMOTEXT}

  msmtp keeps the header of a mail in a temporary file while it reads it.
  In this build the file is made in the directory TMPDIR names, or in
  /var/tmp, with mode 600, and is unlinked at once. With a TMPDIR that
  is not a directory msmtp ends with "cannot create temporary file" and
  the status 74.

  The Date header msmtp adds to a mail that has none gives the zone as
  an offset from UTC (-0500), computed in this build; the system's
  strftime() writes the zone's name at that place.

  "logfile" gets one line for every mail msmtp tried to send, with the
  host, the sender, the recipients and "exitcode=". "syslog on" was not
  tried.

Not built in

  NLS (the messages are English), IDN (libidn2), a keyring (libsecret),
  GNU SASL, GnuTLS.

How it was checked

  The build sends mails to a stand-in relay on 127.0.0.1: one with lines
  that start with a dot, a line of 998 characters and no newline at its
  end, compared byte for byte with what arrived; one whose recipients
  come from To, Cc and Bcc (-t), with the Bcc header gone and the Date
  and Message-ID that msmtp added; one authenticated with CRAM-MD5 against
  a known answer; one through TLS (the staged stunnel of this repository
  in front of the relay), with the certificate checked, and one where the
  certificate does not match and nothing is delivered. It checks the
  exit status and the message for a refused recipient, a wrong password,
  a port nobody listens on, a missing and a faulty configuration file,
  and the refusal of a configuration file with a password that others
  can read. msmtp's own test suite needs msmtpd and was not run.
EOF
chmod 755 "$P/bin/msmtp"
chmod 644 "$P/share/man/man1/msmtp.1" "$P/share/doc/msmtp/COPYING" \
  "$P/share/doc/msmtp/AUTHORS" "$P/share/doc/msmtp/NEWS" \
  "$P/share/doc/msmtp/README" "$P/share/doc/msmtp/THANKS" \
  "$P/share/doc/msmtp/msmtprc-system.example" \
  "$P/share/doc/msmtp/msmtprc-user.example" "$P/share/doc/msmtp/README.hpux"
cd "$T"
eq "$(grep -c "build's probe" "$P/share/doc/msmtp/README.hpux" || true)" "1" "lines of README.hpux that name the build's probe (the sentence about SO_RCVTIMEO)"
cmp "$SRC/doc/msmtprc-user.example" "$P/share/doc/msmtp/msmtprc-user.example" ||
  { echo "FAIL: the staged msmtprc-user.example is not the one of the release"; exit 1; }
cmp "$SRC/COPYING" "$P/share/doc/msmtp/COPYING" ||
  { echo "FAIL: the staged COPYING is not the one of the release"; exit 1; }
# Nothing but these ten files: no configuration, no etc, no msmtpd. And no
# setuid or setgid bit anywhere.
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > staged.txt
cat staged.txt
eq "$(tr '\n' ' ' < staged.txt)" "bin/msmtp share/doc/msmtp/AUTHORS share/doc/msmtp/COPYING share/doc/msmtp/NEWS share/doc/msmtp/README share/doc/msmtp/README.hpux share/doc/msmtp/THANKS share/doc/msmtp/msmtprc-system.example share/doc/msmtp/msmtprc-user.example share/man/man1/msmtp.1 " "the files of the staged tree"
eq "$(find "$STAGE" -type d -print | wc -l | tr -d ' ')" "9" "directories of the staged tree (opt, opt/msmtp, bin, share, man, man1, doc, doc/msmtp and the top)"
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "things in the staged tree that are neither file nor directory"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the staged tree"
ls -l "$P/bin/msmtp"

# ---------------------------------------------------------------------------
# The smoke test. Everything in it is on 127.0.0.1 and nothing leaves the
# box: every account has "host 127.0.0.1", which hpux.patch resolves
# without a name service, a literal "domain" and "syslog off"; the
# addresses in the mails are of example.com, example.net, example.org and
# example.invalid and are only data. Every msmtp run names its
# configuration with --file (mode 600, in the scratch directory) and goes
# through run.pl, which gives it an environment made from nothing (HOME,
# TMPDIR and XDG_CONFIG_HOME in the scratch directory) and a time limit.
# The stand-in relay (relay.pl) and the stunnel in front of it are bound
# to 127.0.0.1, shown by netstat, started through run.pl with a limit of
# their own and stopped by process id.
#
# OpenSSL's random generator is started four times, and nowhere in a
# loop (the limit is five); each start waits for prngd to count 8,192
# bits first:
#   R1  "openssl req", once: the key and the certificate of the test
#   R2  the stunnel in front of the relay, once
#   R3  msmtp with "tls on" that delivers
#   R4  msmtp with "tls on" that must refuse the certificate
# No other run reaches OpenSSL: src/msmtp.c calls mtls_lib_init() only for
# an account with "tls on", --version prints a compiled-in name, and the
# MD5 of CRAM-MD5 and of the Message-ID is msmtp's own (src/md5.c).
# ---------------------------------------------------------------------------
echo "== smoke test: $(date)"
X="$P/bin/msmtp"
MMENV=
NC=0
mkdir "$T/spool" "$T/binhome"
chown bin "$T/binhome"
chmod 700 "$T/binhome"

# mm <status> <what> <standard input> <argument>...: one msmtp run through
# run.pl, 120 seconds at most, with the words of MMENV as more environment.
# Standard output goes to out.txt and standard error to err.txt, and the
# exit status has to be <status>.
mm() {
  want=$1
  what=$2
  mmin=$3
  shift 3
  rc=0
  "$PERL" $R/msmtp-run.pl 120 "$T" "$H" "RUN_STDIN=$mmin" $MMENV "$X" "$@" > out.txt 2> err.txt || rc=$?
  if [ "$rc" != "$want" ]; then
    echo "--- standard output:"
    cat out.txt
    echo "--- standard error:"
    cat err.txt
    echo "SMOKE FAIL: $what: msmtp ended with $rc, want $want"
    exit 1
  fi
}
# silent <what>: the run before printed nothing at all.
silent() {
  if [ -s out.txt ] || [ -s err.txt ]; then
    cat out.txt err.txt
    echo "SMOKE FAIL: $1: msmtp printed something for a mail it delivered (a line \"cannot log to\" means the log file could not be locked or written)"
    exit 1
  fi
}
# waitconn <n>: up to 30 seconds for the relay's log to hold the line of
# its connection <n>, which is left in conn.txt. The relay writes the line
# when the connection is over.
waitconn() {
  n=0
  while ! grep "^CONN $1 " relay.log > conn.txt 2> /dev/null; do
    if [ $n -ge 30 ]; then
      cat relay.log
      echo "SMOKE FAIL: the relay's log has no line for its connection $1 after 30 seconds"
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
  cat conn.txt
}
# stored <n> <mail as it has to arrive> <envelope>: message <n> is in the
# relay's spool, its data is the file byte for byte, and its envelope
# (helo, from, rcpt in the order they came) reads as given.
stored() {
  for s in env data count; do
    if [ ! -f "spool/msg.$1.$s" ]; then
      ls -l spool
      echo "SMOKE FAIL: the relay stored no msg.$1.$s"
      exit 1
    fi
  done
  cmp "$2" "spool/msg.$1.data" || {
    echo "SMOKE FAIL: message $1 did not arrive as $2 (cmp says where they differ)"
    exit 1
  }
  words=$(cat "spool/msg.$1.env")
  words=$(echo $words)
  eq "$words" "$3" "the envelope of message $1 at the relay"
  eq "$(ls spool | grep -c '\.data$' || true)" "$1" "messages in the relay's spool"
}
# bits: BITS becomes what prngd counts. seedwait <what>: up to ten minutes
# for 8,192 bits, so that a login (2,048) still gets its seed after the
# start of OpenSSL that follows (about 350).
bits() {
  rc=0
  "$PERL" $R/msmtp-run.pl 30 "$T" "$H" "$PERL" /sd/xfer/tools/egd-level.pl /var/run/egd-pool > egd.txt 2>&1 || rc=$?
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

# 0. run.pl itself. A program started through it finds HOME, TMPDIR and
# XDG_CONFIG_HOME in the scratch directory, the words given to run.pl, and
# none of the names msmtp and OpenSSL read that the caller had set; it
# gets the file as standard input; its exit status comes back; and a
# program that outlives the limit is stopped and reported with 124.
echo "standard input of part 0" > stdin-of-part-zero.txt
rc=0
/usr/bin/env EMAIL=nobody@example.invalid SMTPSERVER=192.0.2.1 HOSTNAME=wrong.example.invalid \
  USER=nobody LOGNAME=nobody RANDFILE=/nonexistent/rnd OPENSSL_CONF=/nonexistent/openssl.cnf \
  SSL_CERT_FILE=/nonexistent/cert SSL_CERT_DIR=/nonexistent/certs \
  "$PERL" $R/msmtp-run.pl 30 "$T" "$H" TZ=EST5EDT "RUN_STDIN=$T/stdin-of-part-zero.txt" /usr/bin/env > env.txt 2> env.err || rc=$?
cat env.txt env.err
eq "$rc" "0" "exit status of env under run.pl"
hasf env.txt "HOME=$H" "HOME under run.pl"
hasf env.txt "TMPDIR=$H" "TMPDIR under run.pl"
hasf env.txt "XDG_CONFIG_HOME=$H/xdg" "XDG_CONFIG_HOME under run.pl"
has env.txt '^TZ=EST5EDT$' "a word given to run.pl in the environment"
has env.txt '^LC_ALL=C$' "LC_ALL under run.pl"
eq "$(grep -c -E '^(EMAIL|SMTPSERVER|HOSTNAME|USER|LOGNAME|RANDFILE|OPENSSL_CONF|SSL_CERT_FILE|SSL_CERT_DIR|RUN_STDIN)=' env.txt || true)" "0" "names under run.pl that the caller had set and that msmtp or OpenSSL would read"
names=$(sed 's/=.*//' env.txt | LC_ALL=C sort)
names=$(echo $names)
eq "$names" "HOME LC_ALL PATH TMPDIR TZ XDG_CONFIG_HOME" "the names of the environment under run.pl"
rc=0
"$PERL" $R/msmtp-run.pl 30 "$T" "$H" "RUN_STDIN=$T/stdin-of-part-zero.txt" /usr/bin/cat > out.txt 2> err.txt || rc=$?
eq "$rc" "0" "exit status of cat under run.pl"
cmp stdin-of-part-zero.txt out.txt || { echo "SMOKE FAIL: cat under run.pl did not read the file given as RUN_STDIN"; exit 1; }
rc=0
"$PERL" $R/msmtp-run.pl 30 "$T" "$H" /usr/bin/sh -c 'exit 78' > out.txt 2> err.txt || rc=$?
eq "$rc" "78" "the exit status run.pl passes on"
t0=$(pl /dev/null -e 'print time') || t0=0
rc=0
"$PERL" $R/msmtp-run.pl 3 "$T" "$H" /usr/bin/sleep 300 > out.txt 2> err.txt || rc=$?
t1=$(pl /dev/null -e 'print time') || t1=999999
cat err.txt
eq "$rc" "124" "exit status of run.pl for a program that outlived its limit of 3 seconds"
hasf err.txt 'run.pl: stopped after time' "the report of run.pl about the stopped program"
if [ $((t1 - t0)) -gt 60 ]; then
  echo "SMOKE FAIL: run.pl took $((t1 - t0)) seconds to stop a program with a limit of 3"
  exit 1
fi
# RUN_USER: the program runs as that user, and the user reaches the
# scratch directory and the staged program.
rc=0
"$PERL" $R/msmtp-run.pl 30 "$T" "$T/binhome" RUN_USER=bin /usr/bin/id > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
eq "$rc" "0" "exit status of id as the user bin under run.pl"
has out.txt '^uid=[0-9]*(bin) ' "the user id of a program run with RUN_USER=bin"
hasnot out.txt 'uid=0' "root as the user id of a program run with RUN_USER=bin"

# 2. The manual page of the depot, as man would show it.
manphrases "$P/share/man/man1/msmtp.1"

# The stand-in relay. It picks its port and ends by itself after an hour.
"$PERL" $R/msmtp-run.pl 3700 "$T" "$H" RUN_EXEC=1 "$PERL" $R/msmtp-relay.pl "$T/port" "$T/spool" "$T/relay.log" 3600 > relay.out 2>&1 &
BGR=$!
n=0
while [ ! -s port ]; do
  if ! kill -0 $BGR 2> /dev/null; then
    echo "SMOKE FAIL: the relay ended before it wrote its port"
    cat relay.out
    exit 1
  fi
  if [ $n -ge 30 ]; then
    echo "SMOKE FAIL: the relay wrote no port file in 30 seconds"
    cat relay.out
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
RPORT=$(cat port)
case "$RPORT" in
  ''|*[!0-9]*) echo "SMOKE FAIL: the port file of the relay holds [$RPORT]"; exit 1 ;;
esac
onlylocal "$RPORT" "the stand-in relay"
pickport $((20000 + $$ % 20000))
TP=$PORT
pickport $((TP + 1))
NPORT=$PORT
echo "ports: relay $RPORT, stunnel $TP, and $NPORT for the run that finds no listener"

# The accounts. One file each, mode 600; all log to the same file.
umask 077
cat > msmtprc-plain-account.txt << EOF
account default
host 127.0.0.1
port $RPORT
from sender@example.com
domain client.example.com
auth off
tls off
syslog off
logfile $T/msmtp.log
EOF
cat > msmtprc-with-a-timeout.txt << EOF
account default
host 127.0.0.1
port $RPORT
timeout 30
from sender@example.com
domain client.example.com
auth off
tls off
syslog off
logfile $T/msmtp.log
EOF
# CRAM-MD5: the user and the secret of the example in RFC 2195, which
# relay.pl knows the answer for. Not a password of anything.
cat > msmtprc-cram-md5-account.txt << EOF
account default
host 127.0.0.1
port $RPORT
from sender@example.com
domain client.example.com
auth cram-md5
user tim
password tanstaaftanstaaf
tls off
syslog off
logfile $T/msmtp.log
EOF
cat > msmtprc-wrong-password.txt << EOF
account default
host 127.0.0.1
port $RPORT
from sender@example.com
domain client.example.com
auth cram-md5
user tim
password not-the-secret-of-the-rfc
tls off
syslog off
logfile $T/msmtp.log
EOF
cat > msmtprc-no-listener.txt << EOF
account default
host 127.0.0.1
port $NPORT
from sender@example.com
domain client.example.com
auth off
tls off
syslog off
logfile $T/msmtp.log
EOF
cat > msmtprc-syntax-error.txt << EOF
account default
host 127.0.0.1
nosuchcommand 1
EOF
cat > msmtprc-tls-account.txt << EOF
account default
host 127.0.0.1
port $TP
from sender@example.com
domain client.example.com
auth off
tls on
tls_starttls off
tls_trust_file $T/cert.txt
syslog off
logfile $T/msmtp.log
EOF
cat > msmtprc-tls-wrong-name.txt << EOF
account default
host 127.0.0.1
port $TP
from sender@example.com
domain client.example.com
auth off
tls on
tls_starttls off
tls_trust_file $T/cert.txt
tls_host_override example.invalid
syslog off
logfile $T/msmtp.log
EOF
umask 022
ls -l msmtprc-*.txt
eq "$(ls -l msmtprc-*.txt | grep -c '^-rw------- ' || true)" "8" "configuration files of the test with mode 600"

# 1. --version, with the HOME and the --file of every other run: the
# release, the TLS library, the methods of authentication that are left,
# and the two file names. src/msmtp.c, msmtp_print_version().
rc=0
"$PERL" $R/msmtp-run.pl 60 "$T" "$H" "$X" --file="$T/msmtprc-plain-account.txt" --version > version.txt 2> version.err || rc=$?
cat version.txt version.err
eq "$rc" "0" "exit status of msmtp --version"
eq "$(wc -c < version.err | tr -d ' ')" "0" "bytes msmtp --version wrote to standard error"
has version.txt "^msmtp version $VER\$" "the release in msmtp --version"
has version.txt '^TLS/SSL library: OpenSSL$' "the TLS library in msmtp --version"
has version.txt '^Authentication library: built-in$' "the authentication library in msmtp --version"
methods=$(awk 'p { print; exit } /^Supported authentication methods:/ { p = 1 }' version.txt)
methods=$(echo $methods)
eq "$methods" "plain external oauthbearer cram-md5 login xoauth2" "the authentication methods in msmtp --version"
has version.txt '^IDN support: disabled$' "IDN in msmtp --version"
has version.txt '^NLS: disabled$' "NLS in msmtp --version"
has version.txt '^Keyring support: none$' "the keyring in msmtp --version"
has version.txt '^System configuration file name: /opt/msmtp/etc/msmtprc$' "the system configuration file in msmtp --version"
hasf version.txt "User configuration file name: $H/" "a user configuration file under the HOME of the test in msmtp --version"
# The same as the user bin, whom the check of the configuration file's
# owner and mode needs further down: bin has to reach the staged program.
rc=0
"$PERL" $R/msmtp-run.pl 60 "$T" "$T/binhome" RUN_USER=bin "$X" --file="$T/msmtprc-plain-account.txt" --version > out.txt 2> err.txt || rc=$?
if [ "$rc" != 0 ]; then
  cat out.txt err.txt
  ls -ld /build /build/tmp "$T" /build/pkg "$STAGE" "$P" "$P/bin" "$X"
  echo "SMOKE FAIL: the user bin cannot run $X (exit $rc). The check of the configuration file's mode has to run msmtp as a user who is not root; bin needs search permission on the directories above."
  exit 1
fi

# The mails. The first has what SMTP changes on the way: lines that start
# with a dot (one of them the dot alone), a line of 998 characters, and no
# newline at its end. Its To header names nobody the mail is sent to.
cat > message-head.txt << 'EOF'
From: Sender Example <sender@example.com>
To: header-only@example.org
Subject: recipes/msmtp smoke test, the mail with the dots
Date: Fri, 25 Dec 2026 12:00:00 +0000
Message-ID: <smoke-test-one@example.com>

The first line of the body.
.a line that starts with a dot
.
..a line that starts with two dots
EOF
pl "$T/message-head.txt" -e 'binmode STDIN; binmode STDOUT; local $/; print <STDIN>; print "x" x 998, "\n", "the last line has no newline"' \
  > message-with-dots-and-a-long-line.txt || { echo "SMOKE FAIL: perl did not write the first mail"; exit 1; }
pl "$T/message-with-dots-and-a-long-line.txt" -e 'binmode STDIN; binmode STDOUT; local $/; print <STDIN>, "\n"' \
  > message-one.want || { echo "SMOKE FAIL: perl did not write the first mail as it has to arrive"; exit 1; }
shape=$(pl "$T/message-with-dots-and-a-long-line.txt" -e 'local $/; $_ = <STDIN>; print((/\n\z/ ? "newline" : "none"), " ", (sort { $b <=> $a } map { length } split /\n/)[0])') || shape=
eq "$shape" "none 998" "the end of the first mail and the length of its longest line"
NL1=$(wc -l < message-one.want | tr -d ' ')
eq "$NL1" "12" "lines of the first mail as it has to arrive"
cat > message-for-option-t.txt << 'EOF'
From: Sender Example <sender@example.com>
To: to-one@example.com, To Two <to-two@example.net>
Cc: cc-three@example.org
Bcc: bcc-four@example.com
Subject: recipes/msmtp smoke test, the mail for -t

The recipients of this mail are in its header.
EOF
grep -v '^Bcc:' message-for-option-t.txt > message-two.want
eq "$(wc -l < message-two.want | tr -d ' ')" "6" "lines of the second mail without its Bcc header"
cat > message-plain.txt << 'EOF'
From: Sender Example <sender@example.com>
To: first@example.com
Subject: recipes/msmtp smoke test, a plain mail
Date: Fri, 25 Dec 2026 12:00:00 +0000
Message-ID: <smoke-test-plain@example.com>

One line of text.
EOF

# 3. --serverinfo: the greeting and the extensions the relay offers, and
# the host without a name (hpux.patch: no reverse lookup for an address).
# src/msmtp.c, msmtp_serverinfo().
mm 0 "--serverinfo" /dev/null --serverinfo --file="$T/msmtprc-plain-account.txt"
cat out.txt err.txt
hasf out.txt "SMTP server at 127.0.0.1 ([127.0.0.1]), port $RPORT:" "the first line of --serverinfo, the address without a name"
hasf out.txt 'relay.example.invalid ESMTP stand-in relay of recipes/msmtp' "the greeting of the relay in --serverinfo"
has out.txt '^Capabilities:$' "the list of capabilities in --serverinfo"
has out.txt '^ *SIZE 10485760:$' "SIZE in --serverinfo"
hasf out.txt 'Maximum message size is 10485760 bytes = 10.00 MiB' "the size limit in --serverinfo"
has out.txt '^ *PIPELINING:$' "PIPELINING in --serverinfo"
has out.txt '^ *AUTH:$' "AUTH in --serverinfo"
has out.txt '^ *CRAM-MD5 *$' "the one method the relay offers in --serverinfo"
hasnot out.txt 'STARTTLS' "STARTTLS in --serverinfo (the relay does not offer it)"
eq "$(wc -c < err.txt | tr -d ' ')" "0" "bytes --serverinfo wrote to standard error"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 1 helo=client\.example\.com auth=- from=- rcpt=0 refused=0 stored=0 end=quit$' "the connection of --serverinfo in the relay's log"

# 4. A mail on standard input for two recipients. It arrives byte for byte
# but for the newline msmtp adds to a last line that has none; every line
# went out with CR LF and the three lines with a dot went out with one dot
# more (the relay counts both); the envelope is the sender given with -f
# and the two recipients of the command line, and not the To header.
mm 0 "the mail with the dots" "$T/message-with-dots-and-a-long-line.txt" \
  --file="$T/msmtprc-plain-account.txt" -f envelope@example.com -- first@example.com second@example.net
silent "the mail with the dots"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 2 .* from=envelope@example\.com rcpt=2 refused=0 stored=1 end=quit$' "the first mail in the relay's log"
stored 1 message-one.want "helo client.example.com from envelope@example.com rcpt first@example.com rcpt second@example.net"
cat spool/msg.1.count
eq "$(cat spool/msg.1.count)" "lines=$NL1 crlf=$NL1 stuffed=3" "lines, lines that ended in CR LF and lines with a doubled dot of the first mail on the wire"
SIZE1=$(wc -c < spool/msg.1.data | tr -d ' ')
# After a delivery the line has the relay's last answer between the size
# and the exit code (src/msmtp.c, msmtp_get_log_info: "smtpstatus" and
# "smtpmsg" whenever an SMTP message is at hand). The third run of this
# recipe (queue job 283) looked for the size right in front of the exit
# code and stopped here, with the mail delivered and the size right.
has msmtp.log " from=envelope@example\.com recipients=first@example\.com,second@example\.net mailsize=$SIZE1 smtpstatus=250 smtpmsg='250 2\.0\.0 Ok: queued as 1' exitcode=EX_OK\$" "the log line of the first mail, with its size and the relay's answer"

# 5. -t: the recipients come from To, Cc and Bcc, the Bcc header is not in
# what arrives, and the mail, which has no Date and no Message-ID, gets
# both from msmtp in front of its header (src/msmtp.c). The Date is the
# one hpux.patch makes: with TZ=EST5EDT the zone is -0500 or -0400 in
# digits, and the header names the present moment. The Message-ID is 32
# hexadecimal digits of msmtp's MD5 and the "domain" of the account.
MMENV="TZ=EST5EDT"
mm 0 "the mail for -t" "$T/message-for-option-t.txt" --file="$T/msmtprc-plain-account.txt" -t
MMENV=
silent "the mail for -t"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 3 .* from=sender@example\.com rcpt=4 refused=0 stored=2 end=quit$' "the second mail in the relay's log"
for s in env data count; do
  if [ ! -f "spool/msg.2.$s" ]; then
    echo "SMOKE FAIL: the relay stored no msg.2.$s"
    exit 1
  fi
done
cat spool/msg.2.env
eq "$(sed -n 1,2p spool/msg.2.env | tr '\n' ' ')" "helo client.example.com from sender@example.com " "helo and sender of the second mail at the relay"
rcpts=$(sed -n 's/^rcpt //p' spool/msg.2.env | LC_ALL=C sort)
rcpts=$(echo $rcpts)
eq "$rcpts" "bcc-four@example.com cc-three@example.org to-one@example.com to-two@example.net" "the recipients of the second mail at the relay, sorted"
head -n 2 spool/msg.2.data
eq "$(grep -c -i '^Bcc:' spool/msg.2.data || true)" "0" "Bcc headers in the second mail as it arrived"
pl "$T/spool/msg.2.data" -MTime::Local -e '
  my $l = <STDIN>;
  defined $l or die "SMOKE FAIL: the second mail arrived empty\n";
  $l =~ /^Date: (Mon|Tue|Wed|Thu|Fri|Sat|Sun), (\d\d) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (\d{4}) (\d\d):(\d\d):(\d\d) ([-+])(\d\d)(\d\d)$/
    or die "SMOKE FAIL: the first line of the second mail is not a Date header with the zone in digits: $l";
  my ($mday, $mon, $year, $h, $mi, $s, $sign, $zh, $zm) = ($2, $3, $4, $5, $6, $7, $8, $9, $10);
  my %m;
  @m{qw(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)} = (0 .. 11);
  my $off = ($zh * 60 + $zm) * 60;
  $off = -$off if $sign eq "-";
  my $d = time - (timegm($s, $mi, $h, $mday, $m{$mon}, $year) - $off);
  print "the Date header msmtp made is $d seconds old, zone $sign$zh$zm\n";
  abs($d) <= 600 or die "SMOKE FAIL: the Date header msmtp made does not name the present moment\n";
  "$sign$zh$zm" =~ /^-0[45]00$/ or die "SMOKE FAIL: the zone of the Date header is not the one of TZ=EST5EDT\n";
' || exit 1
pl "$T/spool/msg.2.data" -e '
  my $l = <STDIN>;
  $l = <STDIN>;
  defined $l or die "SMOKE FAIL: the second mail has no second line\n";
  $l =~ /^Message-ID: <[0-9a-f]{32}\@client\.example\.com>$/
    or die "SMOKE FAIL: the second line of the second mail is not the Message-ID msmtp makes: $l";
' || exit 1
sed 1,2d spool/msg.2.data > message-two.rest
cmp message-two.want message-two.rest || {
  echo "SMOKE FAIL: the second mail did not arrive as it was sent, less its Bcc header and after the two headers msmtp added"
  exit 1
}
eq "$(ls spool | grep -c '\.data$' || true)" "2" "messages in the relay's spool"

# 6. The exit statuses of sysexits.h that msmtp documents ("EXIT STATUS"
# in msmtp.1), each with its message.
# 6a. A recipient the relay refuses with 550: 65 (EX_DATAERR, src/smtp.c
# smtp_exitcode for SMTP_EINVAL), the relay's own line on standard error,
# and nothing stored. msmtp hangs up after the refusal, so the relay's
# line for the connection ends with eof or error; that is not compared.
mm 65 "the refused recipient" "$T/message-plain.txt" --file="$T/msmtprc-plain-account.txt" \
  -- first@example.com refused@example.invalid
cat err.txt
hasf err.txt 'msmtp: recipient address refused@example.invalid not accepted by the server' "msmtp's message for the refused recipient"
hasf err.txt 'msmtp: server message: 550 5.1.1 <refused@example.invalid>: Recipient address rejected: not known to the stand-in relay' "the relay's own text on standard error"
hasf err.txt 'msmtp: could not send mail (account default from ' "the last line of msmtp for a mail it could not send"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 4 .* from=sender@example\.com rcpt=1 refused=1 stored=0 end=' "the refused recipient in the relay's log"
eq "$(ls spool | grep -c '\.data$' || true)" "2" "messages in the relay's spool after the refused recipient"

# CRAM-MD5 (RFC 2195) with msmtp's own MD5 on this big-endian machine,
# against the answer relay.pl holds for its fixed challenge: 235 and the
# mail stored, and a password that is not the secret: 535, the status 77
# (EX_NOPERM, SMTP_EAUTHFAIL) and nothing stored.
mm 0 "the mail with CRAM-MD5" "$T/message-plain.txt" --file="$T/msmtprc-cram-md5-account.txt" -- first@example.com
silent "the mail with CRAM-MD5"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 5 helo=client\.example\.com auth=ok from=sender@example\.com rcpt=1 refused=0 stored=3 end=quit$' "the authenticated mail in the relay's log"
stored 3 message-plain.txt "helo client.example.com from sender@example.com rcpt first@example.com"
mm 77 "the wrong password" "$T/message-plain.txt" --file="$T/msmtprc-wrong-password.txt" -- first@example.com
cat err.txt
hasf err.txt 'msmtp: authentication failed (method CRAM-MD5)' "msmtp's message for the refused password"
hasf err.txt 'msmtp: server message: 535 5.7.8 Error: authentication failed' "the relay's answer to the wrong password on standard error"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 6 helo=client\.example\.com auth=bad from=- rcpt=0 refused=0 stored=0 end=' "the refused password in the relay's log"
eq "$(ls spool | grep -c '\.data$' || true)" "3" "messages in the relay's spool after the wrong password"

# "timeout 30": the connect is made non-blocking and waited for with
# select(), and the socket gets SO_RCVTIMEO and SO_SNDTIMEO (src/net.c).
# The mail has to arrive all the same.
mm 0 "the mail with a timeout set" "$T/message-plain.txt" --file="$T/msmtprc-with-a-timeout.txt" -- first@example.com
silent "the mail with a timeout set"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 7 .* stored=4 end=quit$' "the mail sent with a timeout in the relay's log"
stored 4 message-plain.txt "helo client.example.com from sender@example.com rcpt first@example.com"

# 6b. A port nobody listens on: 75 (EX_TEMPFAIL, src/net.c net_exitcode
# for NET_ECONNECT).
if netstat -an | grep "\.$NPORT .*LISTEN" > /dev/null; then
  echo "SMOKE FAIL: something listens on port $NPORT, which was picked because nothing did"
  exit 1
fi
mm 75 "the port without a listener" "$T/message-plain.txt" --file="$T/msmtprc-no-listener.txt" -- first@example.com
cat err.txt
hasf err.txt "msmtp: cannot connect to 127.0.0.1, port $NPORT: " "msmtp's message for a port without a listener"
# 6c. A configuration file that is not there: 74 (EX_IOERR; a file named
# with --file has to open, src/msmtp.c msmtp_get_conffile_accounts).
mm 74 "the missing configuration file" "$T/message-plain.txt" --file="$T/msmtprc-that-does-not-exist.txt" -- first@example.com
cat err.txt
hasf err.txt "msmtp: $T/msmtprc-that-does-not-exist.txt: " "msmtp's message for a missing configuration file"
# 6d. A configuration file with a command msmtp does not know: 78
# (EX_CONFIG), and the line number.
mm 78 "the faulty configuration file" "$T/message-plain.txt" --file="$T/msmtprc-syntax-error.txt" -- first@example.com
cat err.txt
hasf err.txt "msmtp: $T/msmtprc-syntax-error.txt: line 3: unknown command nosuchcommand" "msmtp's message for an unknown command"
# 6e. --configure: not in this build (hpux.patch), 69 (EX_UNAVAILABLE) and
# no lookup.
mm 69 "--configure" /dev/null --file="$T/msmtprc-plain-account.txt" --configure=user@example.invalid
cat err.txt
hasf err.txt 'this system lacks libresolv' "msmtp's message for --configure"
# 6f. The temporary file of hpux.patch is made where TMPDIR says: with a
# TMPDIR that is no directory msmtp cannot make it and says so, 74
# (EX_IOERR), before it opens any connection.
MMENV="TMPDIR=$T/no-such-directory"
mm 74 "the TMPDIR that does not exist" "$T/message-plain.txt" --file="$T/msmtprc-plain-account.txt" -- first@example.com
MMENV=
cat err.txt
hasf err.txt 'msmtp: cannot create temporary file: ' "msmtp's message when it cannot make its temporary file"
eq "$(ls spool | grep -c '\.data$' || true)" "4" "messages in the relay's spool after the runs that had to fail"
eq "$(ls "$H" | wc -l | tr -d ' ')" "0" "files msmtp left in its HOME and TMPDIR"

# 8. --pretend prints the settings a mail would be sent with (the account,
# the host and port, the sender) and opens no connection: the relay's log
# and msmtp's log are what they were. It also shows that no system
# configuration file was read.
LOGN=$(wc -l < msmtp.log | tr -d ' ')
CONNN=$(grep -c '^CONN ' relay.log || true)
mm 0 "--pretend" "$T/message-plain.txt" --pretend --file="$T/msmtprc-plain-account.txt" \
  -f envelope@example.com -- first@example.com second@example.net
cat out.txt err.txt
has out.txt '^ignoring system configuration file /opt/msmtp/etc/msmtprc: ' "the system configuration file that is not there, in --pretend"
hasf out.txt "loaded user configuration file $T/msmtprc-plain-account.txt" "the file named with --file in --pretend"
hasf out.txt "using account default from $T/msmtprc-plain-account.txt" "the account in --pretend"
has out.txt '^host = 127\.0\.0\.1$' "the host in --pretend"
has out.txt "^port = $RPORT\$" "the port in --pretend"
has out.txt '^timeout = off$' "the timeout in --pretend"
has out.txt '^domain = client\.example\.com$' "the domain in --pretend"
has out.txt '^auth = none$' "auth in --pretend"
has out.txt '^tls = off$' "tls in --pretend"
has out.txt '^from = envelope@example\.com$' "the sender given with -f in --pretend"
hasf out.txt "logfile = $T/msmtp.log" "the log file in --pretend"
has out.txt '^reading recipients from the command line$' "where the recipients come from, in --pretend"
eq "$(wc -c < err.txt | tr -d ' ')" "0" "bytes --pretend wrote to standard error"
sleep 2
eq "$(grep -c '^CONN ' relay.log || true)" "$CONNN" "connections in the relay's log after --pretend"
eq "$(wc -l < msmtp.log | tr -d ' ')" "$LOGN" "lines of msmtp's log after --pretend"

# The refusal of a configuration file with a password that others can
# read. msmtp makes the check only when it does not run as root
# (src/msmtp.c: securitycheck = (geteuid() != 0)), so these runs are made
# as the user bin, with a HOME that is bin's. All four are --pretend: the
# check is part of reading the file, and nothing is sent.
cp msmtprc-cram-md5-account.txt binhome/msmtprc-with-a-password.txt
chown bin binhome/msmtprc-with-a-password.txt
chmod 644 binhome/msmtprc-with-a-password.txt
ls -l binhome/msmtprc-with-a-password.txt
rc=0
"$PERL" $R/msmtp-run.pl 60 "$T" "$T/binhome" RUN_USER=bin "RUN_STDIN=$T/message-plain.txt" "$X" --pretend \
  --file="$T/binhome/msmtprc-with-a-password.txt" -- first@example.com > out.txt 2> err.txt || rc=$?
cat err.txt
eq "$rc" "78" "exit status of msmtp, as bin, for a configuration file with a password and mode 644"
hasf err.txt 'contains secrets and therefore must have no more than user read/write permissions' "msmtp's refusal of a configuration file with a password that others can read"
chmod 600 binhome/msmtprc-with-a-password.txt
rc=0
"$PERL" $R/msmtp-run.pl 60 "$T" "$T/binhome" RUN_USER=bin "RUN_STDIN=$T/message-plain.txt" "$X" --pretend \
  --file="$T/binhome/msmtprc-with-a-password.txt" -- first@example.com > out.txt 2> err.txt || rc=$?
cat err.txt
eq "$rc" "0" "exit status of msmtp, as bin, for the same file with mode 600"
has out.txt '^password = \*$' "the password, shown as an asterisk, in --pretend"
has out.txt '^auth = CRAM-MD5$' "the method of the account in --pretend"
hasnot out.txt 'tanstaaf' "the password itself in the output of --pretend"
chown root binhome/msmtprc-with-a-password.txt
chmod 644 binhome/msmtprc-with-a-password.txt
rc=0
"$PERL" $R/msmtp-run.pl 60 "$T" "$T/binhome" RUN_USER=bin "RUN_STDIN=$T/message-plain.txt" "$X" --pretend \
  --file="$T/binhome/msmtprc-with-a-password.txt" -- first@example.com > out.txt 2> err.txt || rc=$?
cat err.txt
eq "$rc" "78" "exit status of msmtp, as bin, for a configuration file with a password that belongs to root"
hasf err.txt 'contains secrets and therefore must be owned by you' "msmtp's refusal of a configuration file with a password that belongs to another user"
# And root is not asked: the same file, mode 644, read as root.
mm 0 "--pretend as root with a configuration file of mode 644" "$T/message-plain.txt" --pretend \
  --file="$T/binhome/msmtprc-with-a-password.txt" -- first@example.com
eq "$(ls "$T/binhome" | wc -l | tr -d ' ')" "1" "files in the HOME of the runs as bin (the configuration file and no temporary file)"
eq "$(grep -c '^CONN ' relay.log || true)" "$CONNN" "connections in the relay's log after the runs as bin"

# 9. TLS. The certificate of the test: one EC key, generated once, and a
# certificate for 127.0.0.1 that is its own authority, as recipes/stunnel
# makes its own. The key is removed on every way out (stopall); the recipe
# ships neither.
seedwait "R1, openssl req"
rc=0
"$PERL" $R/msmtp-run.pl 300 "$T" "$H" "SHLIB_PATH=$OSSLLIB" "$OSSL" req -x509 -newkey ec \
  -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj /CN=127.0.0.1 \
  -addext subjectAltName=IP:127.0.0.1 -days 2 -keyout key.txt -out cert.txt > req.out 2> req.err || rc=$?
if [ "$rc" != 0 ] || [ ! -s cert.txt ] || [ ! -s key.txt ]; then
  cat req.out req.err
  echo "SMOKE FAIL: openssl req did not make the test certificate (exit $rc)"
  exit 1
fi
chmod 600 key.txt
has cert.txt '^-----BEGIN CERTIFICATE-----$' "the certificate of the test"
# Its SHA-256 fingerprint, computed here with perl: msmtp --debug has to
# print the same for the certificate the server showed it.
FP=$(pl "$T/cert.txt" -MDigest::SHA=sha256_hex -MMIME::Base64 -e 'local $/; my $p = <STDIN>; $p =~ /-----BEGIN CERTIFICATE-----(.*?)-----END CERTIFICATE-----/s or exit 1; print join(":", unpack("(A2)*", uc sha256_hex(decode_base64($1))))') || FP=
eq "$(echo "$FP" | wc -c | tr -d ' ')" "96" "characters of the certificate's fingerprint and a newline (32 bytes in hexadecimal with colons)"

cat > stunnel.conf << EOF
foreground = yes
syslog = no
debug = 7
output = $T/stunnel.log

[relay-tls]
accept = 127.0.0.1:$TP
connect = 127.0.0.1:$RPORT
cert = $T/cert.txt
key = $T/key.txt
EOF
seedwait "R2, stunnel"
"$PERL" $R/msmtp-run.pl 1800 "$T" "$H" RUN_EXEC=1 "$STUNNEL" "$T/stunnel.conf" > stunnel.out 2>&1 &
BGS=$!
waitlisten $BGS "$TP" "the stunnel in front of the relay" stunnel.out
onlylocal "$TP" "the stunnel in front of the relay"

# R3. "tls on", "tls_starttls off", tls_trust_file naming the certificate:
# the mail is delivered. --debug prints the certificate msmtp saw (subject
# and fingerprint) and the SMTP dialogue. It cannot print the TLS version:
# src/mtls-openssl.c leaves the description of the session empty ("not
# available"), so the version is read in stunnel's log below.
seedwait "R3, msmtp with TLS"
mm 0 "the mail through TLS" "$T/message-plain.txt" --debug --file="$T/msmtprc-tls-account.txt" -- first@example.com
cat out.txt err.txt
has out.txt '^tls = on$' "tls in the settings --debug prints"
has out.txt '^tls_starttls = off$' "tls_starttls in the settings --debug prints"
hasf out.txt "tls_trust_file = $T/cert.txt" "the trust file in the settings --debug prints"
has out.txt '^TLS certificate information:$' "the certificate information of --debug"
has out.txt 'CN=127\.0\.0\.1' "the subject of the test certificate in --debug"
hasf out.txt "SHA256: $FP" "the fingerprint of the test certificate, as perl computed it, in --debug"
hasf out.txt '<-- 220 relay.example.invalid ESMTP stand-in relay' "the relay's greeting, through TLS, in --debug"
hasf out.txt '<-- 250 2.0.0 Ok: queued as 5' "the relay's acceptance of the mail in --debug"
NC=$((NC + 1))
waitconn $NC
has conn.txt '^CONN 8 helo=client\.example\.com auth=- from=sender@example\.com rcpt=1 refused=0 stored=5 end=quit$' "the mail that came through TLS in the relay's log"
stored 5 message-plain.txt "helo client.example.com from sender@example.com rcpt first@example.com"
has msmtp.log " host=127\.0\.0\.1 tls=on auth=off from=sender@example\.com recipients=first@example\.com mailsize=[0-9]* smtpstatus=250 smtpmsg='250 2\.0\.0 Ok: queued as [0-9]*' exitcode=EX_OK\$" "the log line of the mail sent through TLS"

# R4. The same server, and a name its certificate does not have
# (tls_host_override; the connection still goes to 127.0.0.1 and no name
# is looked up): 69 (EX_UNAVAILABLE, src/mtls.c mtls_exitcode for
# TLS_ECERT), and nothing is delivered.
seedwait "R4, msmtp with TLS and the wrong name"
mm 69 "the certificate that does not match" "$T/message-plain.txt" --file="$T/msmtprc-tls-wrong-name.txt" -- first@example.com
cat err.txt
hasf err.txt 'msmtp: TLS certificate verification failed: the certificate owner does not match hostname example.invalid' "msmtp's refusal of the certificate"
eq "$(ls spool | grep -c '\.data$' || true)" "5" "messages in the relay's spool after the refused certificate"
bits
echo "prngd counts $BITS bits after the four starts of OpenSSL"

# stunnel's log is written out when stunnel closes it, so it is read after
# the stop. src/client.c of stunnel 5.83:
#   s_log(LOG_NOTICE, "Service [%s] accepted connection from %s", ...
#   s_log(LOG_INFO, "%s ciphersuite: %s (%d-bit encryption)", ...
stopit $BGS "the stunnel in front of the relay" stunnel.out
BGS=
rm -f "${T:?}/key.txt"
eq "$STATUS" "0" "exit status of stunnel after TERM"
grep ' ciphersuite: ' stunnel.log || true
has stunnel.log 'Service \[relay-tls\] accepted connection from 127\.0\.0\.1:' "the accepted connection in stunnel's log"
has stunnel.log ': TLSv1\.[23] ciphersuite: ' "TLS 1.2 or 1.3 in stunnel's log"
eq "$(grep -c ' ciphersuite: ' stunnel.log || true)" "$(grep -c ': TLSv1\.[23] ciphersuite: ' stunnel.log || true)" "ciphersuite lines of stunnel's log against those that say TLSv1.2 or TLSv1.3"

# 7. msmtp's log: one line for every mail msmtp tried to send, and none
# for --serverinfo, --pretend, --configure and the runs that ended before
# a connection was tried (configuration, temporary file). Five delivered,
# and one each refused by recipient, by password, by a closed port and by
# certificate. Each line starts with the time ("%b %d %H:%M:%S") and the
# host.
cat msmtp.log
eq "$(wc -l < msmtp.log | tr -d ' ')" "9" "lines of msmtp's log"
eq "$(grep -c '^[A-Z][a-z][a-z] [ 0-9][0-9] [0-9][0-9]:[0-9][0-9]:[0-9][0-9] host=127\.0\.0\.1 tls=o[nf]f* auth=o[nf]f* ' msmtp.log || true)" "9" "lines of msmtp's log that start with the time, the host, tls= and auth="
eq "$(grep -c ' exitcode=EX_OK$' msmtp.log || true)" "5" "log lines of delivered mails"
eq "$(grep -c " mailsize=[0-9][0-9]* smtpstatus=250 smtpmsg='250 2\.0\.0 Ok: queued as [0-9][0-9]*' exitcode=EX_OK\$" msmtp.log || true)" "5" "log lines of delivered mails with their size and the relay's answer"
has msmtp.log " recipients=first@example\.com,refused@example\.invalid smtpstatus=550 smtpmsg='550 5\.1\.1 .* errormsg='recipient address refused@example\.invalid not accepted by the server' exitcode=EX_DATAERR\$" "the log line of the refused recipient"
has msmtp.log " auth=on user=tim from=sender@example\.com recipients=first@example\.com mailsize=[0-9]* smtpstatus=250 smtpmsg='250 2\.0\.0 Ok: queued as [0-9]*' exitcode=EX_OK\$" "the log line of the authenticated mail"
has msmtp.log " auth=on user=tim .* smtpstatus=535 .* exitcode=EX_NOPERM\$" "the log line of the refused password"
has msmtp.log " errormsg='cannot connect to 127\.0\.0\.1, port $NPORT: .*' exitcode=EX_TEMPFAIL\$" "the log line of the port without a listener"
has msmtp.log " tls=on .* errormsg='TLS certificate verification failed: .*' exitcode=EX_UNAVAILABLE\$" "the log line of the refused certificate"
hasnot msmtp.log 'tanstaaf' "the password in msmtp's log"

# The relay: stopped by its process id, five messages stored, and what is
# in its spool is those five and nothing else.
sleep 1
stopit $BGR "the stand-in relay" relay.out
BGR=
eq "$STATUS" "0" "exit status of the relay after TERM"
cat relay.log relay.out
has relay.log '^END term conns=[0-9]* msgs=5$' "the last line of the relay's log: five messages"
eq "$(grep -c ' stored=[1-9]' relay.log || true)" "5" "connections in the relay's log that stored a message"
eq "$(wc -c < relay.out | tr -d ' ')" "0" "bytes the relay wrote to its standard output and error"
ls spool > spool.txt
eq "$(tr '\n' ' ' < spool.txt)" "msg.1.count msg.1.data msg.1.env msg.2.count msg.2.data msg.2.env msg.3.count msg.3.data msg.3.env msg.4.count msg.4.data msg.4.env msg.5.count msg.5.data msg.5.env " "the files of the relay's spool"

# Nothing of the test listens any more.
for p in "$RPORT" "$TP"; do
  if netstat -an | grep "127\.0\.0\.1\.$p .*LISTEN" > /dev/null; then
    echo "SMOKE FAIL: something still listens on 127.0.0.1 port $p after the test"
    exit 1
  fi
done
ls -la "$H"
echo "== smoke test done: $(date)"

# The scratch files go one by one, and rmdir fails on anything unexpected.
for f in man.tmp msmtp.1 man.err man.txt probe probe.cc probe.txt probe.err \
    flags.txt nm.txt nm.err loadlist.txt staged.txt \
    stdin-of-part-zero.txt env.txt env.err out.txt err.txt egd.txt \
    version.txt version.err relay.log relay.out port port.tmp conn.txt listen.txt \
    msmtp.log msmtprc-plain-account.txt msmtprc-with-a-timeout.txt \
    msmtprc-cram-md5-account.txt msmtprc-wrong-password.txt msmtprc-no-listener.txt \
    msmtprc-syntax-error.txt msmtprc-tls-account.txt msmtprc-tls-wrong-name.txt \
    message-head.txt message-with-dots-and-a-long-line.txt message-one.want \
    message-for-option-t.txt message-two.want message-two.rest message-plain.txt \
    key.txt cert.txt req.out req.err stunnel.conf stunnel.log stunnel.out spool.txt; do
  rm -f "${T:?}/$f"
done
for n in 1 2 3 4 5; do
  for s in env data count; do
    rm -f "${T:?}/spool/msg.$n.$s"
  done
done
rm -f "${T:?}/binhome/msmtprc-with-a-password.txt"
rm -f "${T:?}/home/.rnd"
cd /build/tmp
rmdir "$T/spool" || { echo "SMOKE FAIL: the smoke test left files behind in $T/spool"; ls -la "$T/spool"; exit 1; }
rmdir "$T/binhome" || { echo "SMOKE FAIL: the smoke test left files behind in $T/binhome"; ls -la "$T/binhome"; exit 1; }
rmdir "$T/home" || { echo "SMOKE FAIL: the smoke test left files behind in $T/home"; ls -la "$T/home"; exit 1; }
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind in $T"; ls -la "$T"; exit 1; }

# Gates. The program loads libraries from /usr/lib only; it reads and
# writes no file by offset; and no object of msmtp calls the libc printf
# family by its own name (every compile had hpuxc99.h forced in) or holds
# a %lc. OpenSSL's archives are not under $SRC and format for themselves.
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

cp $R/msmtp.psf "$PSF"
for cs in msmtp.configure msmtp.unconfigure; do
  cp $R/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/msmtp-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/msmtp-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/msmtp-build.status
trap - EXIT

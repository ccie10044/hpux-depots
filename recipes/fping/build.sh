#!/bin/sh
# Build fping 5.6: ICMP echo requests to many targets in one run. 11.11
# ships no fping; the depot links the program as /usr/local/bin/fping.
#
# Written from the source and from the traps in README. Built on the host
# on 2026-12-25, on the first run: every expected answer of the smoke test
# below had been read from the source, and the program gave each of them.
#
# Source:
#   https://fping.org/dist/fping-5.6.tar.gz
#     sha256 fb5a15e1ad5ce8f287383d985ba18818c83d2460c7a5df4f65b2362300035d93
#   The same file is the asset of the GitHub release v5.6 of
#   schweikert/fping, and the sha256 is the digest GitHub's API gives for
#   that asset. gpg on the workstation, with fping-5.6.tar.gz.asc from
#   fping.org/dist: a good signature of the DSA key
#   8D1E89B8FBA920A5A609F2615A11A22BC5A1F734. fping.org publishes neither
#   the key nor its fingerprint; the key was taken from Debian's
#   debian/upstream/signing-key.asc for fping, so the signature says no more
#   than "the key Debian trusts for fping". The recipe compares the cksum.
#
# One depot, one program, IPv4 only, for root:
# - --disable-ipv6. socket(AF_INET6) fails on this kernel, as socat, iperf3,
#   net-snmp, whois, wget and lynx found. -6 answers "IPv6 not supported by
#   this binary"; there is no fping6.
# - No setuid bit. HP-UX gives a raw socket to root alone and has no ICMP
#   datagram socket, which fping tries second (open_ping_socket_ipv4() in
#   src/socket4.c): any other user gets "can't create socket (must run as
#   root?)" and status 4. share/doc/fping/README.hpux says so.
#
# What the source wants of the host, and what it gets here:
# - A clock. fping.c takes CLOCK_MONOTONIC when <time.h> defines it and
#   CLOCK_REALTIME otherwise (its own #else, nothing to patch). 11.11 has
#   only CLOCK_REALTIME, so a round trip is the difference of two readings
#   of the clock that date and ntpd set: a step back gives 0 ms (fping clamps
#   a negative time), a step forward adds the step to the round trip, and a
#   reply that is then later than the timeout is dropped and counted as lost.
#   The send schedule runs on the same clock. README.hpux says so.
# - A time for each received packet. With SO_TIMESTAMPNS or SO_TIMESTAMP
#   the kernel gives one; <sys/socket.h> has neither, and wait_for_reply()
#   then reads the clock after recvmsg() returned. --disable-timestamp keeps
#   configure from asking.
# - recvmsg() with a control buffer, for that timestamp and for the TOS and
#   TTL of a reply. None of the three can arrive here: no SO_TIMESTAMP, the
#   TOS and TTL messages are asked for only on a socket that strips the IP
#   header (a Linux ICMP datagram socket; the raw socket hands the header
#   over and decode_icmp_ipv4() reads both from it), and IPv6 is off. HP's
#   CMSG_FIRSTHDR() is the control pointer itself, whatever msg_controllen
#   says, and CMSG_NXTHDR() steps by cmsg_len, so the walk over a buffer the
#   kernel did not fill could stay on one header. recipes/fping/hpux.patch
#   takes the buffer and the walk out for __hpux; recvmsg() gets a null
#   control pointer. The patched code compiles with either form of struct
#   msghdr. GCC 9.5 defines _XOPEN_SOURCE_EXTENDED on 11.11 by itself
#   (gcc/config/pa/pa-hpux11.h), so the X/Open form is the one in use, and
#   config.h defines _HPUX_ALT_XOPEN_SOCKET_API (autoconf 2.73), with which
#   <sys/socket.h> sends socket(), sendto() and recvmsg() to the _xpg_
#   functions of the libc: no libxnet. net-snmp, ntp, mtr and tmux of this
#   repository are linked that way. configure's test for msg_control would
#   put "_XOPEN_SOURCE 600" into config.h on a "no"; the patched source has
#   no use for the member, so the recipe gives the answer.
# - struct ip and struct icmp of <netinet/ip.h> and <netinet/ip_icmp.h>:
#   ip_hl, ip_tos, ip_ttl, ip_p and ip_dst, the ICMP type, code, id, sequence
#   number, checksum and the three timestamps. ip_len and ip_off are never
#   read and IP_HDRINCL is never set, so the byte order a raw socket gives
#   those two does not come up. The size fping prints is what recvmsg()
#   returned less the header length.
# - getopt: none. fping carries its own parser (src/optparse.c).
# - printf: no format of the sources has a C99 length modifier (j, t, z) and
#   no snprintf() return value is used; int64_t goes out with PRId64. No
#   tools/hpuxc99.h. The scan runs again below, tools/depot-printf.sh looks
#   at the program at the end.
# - Name lookups. add_name() hands every target to getaddrinfo() without
#   AI_NUMERICHOST, a numeric address too. hpux.patch asks with
#   AI_NUMERICHOST first, so that a numeric address never depends on what
#   this libc does with the text "127.0.0.1" and "hosts: files dns". A
#   reverse lookup happens only with -n or -d. The smoke test gives
#   127.0.0.1 and neither option.
# - What 11.11 has not, and hpux.patch or the recipe supplies: seteuid() and
#   setlinebuf() (setresuid() and setvbuf() do the same), <sys/select.h>
#   (one header of two lines on -I), if_nametoindex() behind --oiface (the
#   option stays off even if <netinet/in.h> had IP_PKTINFO). Nothing of
#   strtoll(), strlcpy(), setenv(), strsignal(), getifaddrs(), getopt_long()
#   or flock() is called.
# - No 64-bit multiplication by a constant over 32 bits (tools/src-mul64.sh
#   lists none), so GCC 9.5 does not sit on fping.c.
#
# The smoke test pings 127.0.0.1 and nothing else, 19 packets in all, each
# fping under a time limit (recipes/fping/run.pl). No unreachable target:
# with one address that answers there is none that provably does not, so
# "is unreachable", retries (-r), backoff (-B) and the effect of -t are not
# tested.
#
# Not run: fping's own tests. ci/test-*.pl ping addresses on the Internet
# and resolve names there, and "make check" builds four more programs for
# unit tests nobody has tried here.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/fping-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=5.6
SRC=/build/src/fping-${VER}
STAGE=/build/pkg/fping-${VER}
DEPOT=/build/depots/fping-${VER}
PSF=/build/src/fping.psf
P="$STAGE/opt/fping"
X="$P/sbin/fping"
# One header for the compiler, see <sys/select.h> below.
K=/build/src/fping-compat
T=/build/tmp/fping-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks in
# /wrk/pa20_32-4.6.1/lib. The other recipes make that link when it is
# missing; this one writes nothing outside /build and says so instead.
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
# The smoke test opens a raw socket.
if [ "$(/usr/bin/id -u)" != 0 ]; then
  echo "REFUSE: not root: fping needs a raw socket for its smoke test"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" /usr/contrib/bin/gzip \
    /usr/bin/patch /usr/ccs/bin/odump /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for c in tbl neqn nroff col su cksum awk; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in /sd/xfer/src/fping-${VER}.tar.gz /sd/xfer/recipes/fping-hpux.patch \
    /sd/xfer/recipes/fping-probe.c /sd/xfer/recipes/fping-run.pl \
    /sd/xfer/recipes/fping.psf /sd/xfer/recipes/fping.configure \
    /sd/xfer/recipes/fping.unconfigure /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
"$PERL" -c /sd/xfer/recipes/fping-run.pl

# The archive is the one whose signature was checked (sha256 above).
eq "$(cksum < /sd/xfer/src/fping-${VER}.tar.gz | awk '{ print $1, $2 }')" "2045455444 240438" \
  "cksum and size of fping-${VER}.tar.gz"
# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc /sd/xfer/src/fping-${VER}.tar.gz > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure src/fping.c src/fping.h src/socket4.c doc/fping.8 COPYING; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0

# mancheck <page> <last section heading> <phrase>...: the page as HP's man
# would format it. No line on stderr, the last heading is there (nroff
# stops printing at what it cannot read), and each phrase is in the text.
mancheck() {
  page=$1
  last=$2
  shift 2
  cp /dev/null man.err
  tbl -TX "$page" 2>> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  if [ -s man.err ]; then
    head -n 20 man.err
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" man.txt > /dev/null || {
    echo "SMOKE FAIL: no heading '$last' in the formatted $page"
    exit 1
  }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' "$@" < man.txt
}

# Two cheap steps nobody has seen on this host come before the compile.
#
# 1. The manual page. doc/fping.8 is pod2man output: \(aq for the quote,
# \f(CW for six words. tools/man-hpux.pl writes what HP's nroff knows, and
# with -s fails on what it cannot fix. The phrases are one word or one
# unfilled line each, so that no line or page break can fall into one, with
# \- and a quoted format among them. The converted page is kept for the
# staging, so that nothing "make" does to doc/ matters.
echo "== manual page: $(date)"
"$PERL" /sd/xfer/tools/man-hpux.pl -s < "$SRC/doc/fping.8" > "$SRC/doc/fping.8.hpux" || {
  echo "tools/man-hpux.pl refused doc/fping.8"
  exit 1
}
mancheck "$SRC/doc/fping.8.hpux" "SEE ALSO" '$ fping -C 5 -q somehost' \
  'somehost : 91.7 37.0 29.2 - 36.8' '"%Y-%m-%dT%T%z"' 'ping(8)'

# 2. HP-UX 11 has no <sys/select.h>, which fping.c includes without asking;
# select() and fd_set are in these two (as recipes/iperf3 and net-snmp).
mkdir -p "$K/include/sys"
cat > "$K/include/sys/select.h" << 'EOF'
/* HP-UX 11.11 has no <sys/select.h>: select() and fd_set are in these. */
#include <sys/types.h>
#include <sys/time.h>
EOF
# recipes/fping/probe.c includes what fping includes and names every
# structure member and constant fping takes from the system headers, so a
# missing one stops the build here. It opens no socket. Its lines say what
# fping's #ifdef lines will see, how far the clock moves between two
# readings, and what getaddrinfo() makes of 127.0.0.1 with fping's hints and
# AI_NUMERICHOST (no name service). That call has to give 127.0.0.1 back:
# if it failed, the patched add_name() would go on to its second call, the
# one without the flag, and the smoke test is not to reach that one.
echo "== probe: $(date)"
"$CC" -O2 -I"$K/include" -o "$T/probe" /sd/xfer/recipes/fping-probe.c > probe.out 2>&1 || {
  cat probe.out
  echo "FAIL: recipes/fping/probe.c does not compile: fping would not either"
  exit 1
}
cat probe.out
rc=0
"$PERL" /sd/xfer/recipes/fping-run.pl 60 "$T" "$T/probe" > probe.txt 2> probe.err || rc=$?
cat probe.txt probe.err
if [ "$rc" != 0 ]; then
  echo "FAIL: the probe ended with status $rc"
  exit 1
fi
grep '^probe: done$' probe.txt > /dev/null || { echo "FAIL: the probe did not reach its last line"; exit 1; }

cd "$SRC"
# The 11.11 printf does not know the C99 length modifiers. The sources of
# the program have no such format (the scan of recipes/lynx).
"$PERL" -ne 'print "$ARGV:$.: $_" if /%[-+ #0-9.*]*([jtz][diouxX]|lc)/; close ARGV if eof' \
  src/main.c src/fping.c src/flags.c src/output.c src/stats.c src/seqmap.c \
  src/socket4.c src/optparse.c src/fping.h src/flags.h src/options.h \
  src/output.h src/stats.h src/seqmap.h src/optparse.h > "$T/c99fmt.txt"
cat "$T/c99fmt.txt"
eq "$(wc -l < "$T/c99fmt.txt" | tr -d ' ')" "0" "lines of the sources with a C99-only printf format"

# recipes/fping/hpux.patch, a context diff for HP's patch: seteuid() and
# setlinebuf(), no control buffer for recvmsg(), a numeric address asked for
# with AI_NUMERICHOST, --oiface off. Each hunk says why.
/usr/bin/patch -p0 < /sd/xfer/recipes/fping-hpux.patch
if ls src/*.rej > /dev/null 2>&1; then
  ls src/*.rej
  echo "FAIL: hunks of fping-hpux.patch were rejected"
  exit 1
fi
eq "$(grep -c '__hpux' src/fping.c || true)" "8" "lines with __hpux in the patched src/fping.c"
eq "$(grep -c '__hpux' src/fping.h || true)" "1" "lines with __hpux in the patched src/fping.h"
eq "$(grep -c 'define seteuid(e) setresuid' src/fping.c || true)" "1" "the seteuid() stand-in in src/fping.c"
eq "$(grep -c 'define setlinebuf(f) setvbuf' src/fping.c || true)" "1" "the setlinebuf() stand-in in src/fping.c"
eq "$(grep -c 'AI_NUMERICHOST' src/fping.c || true)" "6" "lines with AI_NUMERICHOST in the patched src/fping.c"

# - --disable-timestamp: no SO_TIMESTAMPNS, and configure is not to ask.
# - ac_cv_member_struct_msghdr_msg_control=yes: the answer only decides
#   whether config.h gets "_XOPEN_SOURCE 600" (see the head of this file).
# - gawk for config.status (README).
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2" CPPFLAGS="-I$K/include" AWK="$GAWK" \
  ./configure --prefix=/opt/fping --disable-ipv6 --disable-timestamp \
  --disable-dependency-tracking ac_cv_member_struct_msghdr_msg_control=yes

# For the log: what configure found of the things that differ on HP-UX.
# The lines of AC_USE_SYSTEM_EXTENSIONS are "# define", with a blank.
# _XOPEN_SOURCE 500 may be among them: autoconf defines it on 11.11 when
# <wchar.h> shows mbstate_t only with it. GCC's _HPUX_SOURCE keeps the
# rest of the headers open either way.
grep -E '^# *define (_HPUX_ALT_XOPEN_SOCKET_API|_XOPEN_SOURCE|_ALL_SOURCE|IPV4|IPV6|HAVE_MSG_DONTWAIT|HAVE_IP_RECVTOS|HAVE_SO_TIMESTAMPNS|USE_SIGACTION|HAVE_SYS_SELECT_H|FPING_SAFE_LIMITS|DEBUG|VERSION) ' config.h || true
grep -E '^(CC|CFLAGS|CPPFLAGS|WARN_CFLAGS|LIBS|LDFLAGS) = ' src/Makefile || true
eq "$(grep -c "^# *define VERSION \"${VER}\"" config.h || true)" "1" "VERSION \"${VER}\" in config.h"
eq "$(grep -c '^# *define IPV4 1' config.h || true)" "1" "IPV4 in config.h"
eq "$(grep -c '^# *define IPV6 ' config.h || true)" "0" "IPV6 in config.h"
eq "$(grep -c '^# *define HAVE_SO_TIMESTAMPNS ' config.h || true)" "0" "HAVE_SO_TIMESTAMPNS in config.h"
eq "$(grep -c '^# *define HAVE_SYS_SELECT_H 1' config.h || true)" "1" "the <sys/select.h> of $K in config.h"
eq "$(grep -c '^# *define _XOPEN_SOURCE 600' config.h || true)" "0" "_XOPEN_SOURCE 600 in config.h"
# With this one <sys/socket.h> sends the socket calls to the _xpg_ functions
# of the libc, which take the X/Open struct msghdr GCC compiles for
# (config.h.in: "X/Open compliant socket functions that do not require
# linking with -lxnet on HP-UX 11.11").
eq "$(grep -c '^# *define _HPUX_ALT_XOPEN_SOCKET_API 1' config.h || true)" "1" "_HPUX_ALT_XOPEN_SOCKET_API in config.h"
# configure adds -lnsl or -lsocket when gethostbyname() or connect() is not
# in the libc. Here both are; the program is to load libc and nothing else.
libs=$(grep '^LIBS = ' src/Makefile || true)
case "$libs" in
  *-l*) echo "FAIL: fping's configure added a library: $libs"; exit 1 ;;
esac

echo "== make: $(date)"
"$MAKE" -j1 > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
echo "== make done: $(date)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
# A function nobody declared is a function the libc may not have, or one
# whose 64-bit or pointer result is cut to an int.
grep 'implicit declaration' make.out > "$T/implicit.txt" || true
cat "$T/implicit.txt"
eq "$(wc -l < "$T/implicit.txt" | tr -d ' ')" "0" "implicit declarations in make.out"
[ -x src/fping ] || { echo "FAIL: make left no src/fping"; tail -n 40 make.out; exit 1; }

# "make install" is not run: the depot gets the program, the converted
# manual page and four files of text.
echo "== stage: $(date)"
umask 022
mkdir -p "$P/sbin" "$P/share/man/man8" "$P/share/doc/fping"
cp src/fping "$X"
chmod 755 "$X"
cp doc/fping.8.hpux "$P/share/man/man8/fping.8"
cp COPYING README.md CHANGELOG.md "$P/share/doc/fping/"
cat > "$P/share/doc/fping/README.hpux" << EOF
fping ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

/opt/fping/sbin/fping is linked as /usr/local/bin/fping, and fping(8) as
/usr/local/man/man8/fping.8. "fping -h" lists the options this build has.

For root only. fping sends its echo requests through a raw socket, which
HP-UX gives to root alone, and the depot sets no setuid bit on the program.
Any other user gets

    fping: can't create socket (must run as root?)

and exit status 4.

IPv4 only. The program was built with --disable-ipv6: -6 answers "IPv6 not
supported by this binary", and there is no fping6.

Time. HP-UX 11.11 has no CLOCK_MONOTONIC, so fping measures with
CLOCK_REALTIME, the clock that date(1) and ntpd set, and the kernel puts no
time on a received packet (no SO_TIMESTAMP): a round trip is the difference
of two readings of that clock, one before the request is sent and one after
the reply was read. When the clock is set while fping runs:
  - set back: the reply seems to come before its request, and fping
    reports 0 ms for it.
  - set forward: the step is added to the round trip. A reply that is then
    later than the timeout (-t; with -c, -C and -l the period -p, 2 s at
    most) is dropped and counted as lost.
  - the schedule (-p, -i, -t, -Q) runs on the same clock: pings wait out a
    step back and come at once after a step forward.

Names. A numeric address is never handed to the resolver. -n and -d ask it
for the name of an address; without them fping looks up only the targets
that are names.

--oiface is not in this build (it needs if_nametoindex(), which the 11.11
libc has not).

The source was changed for HP-UX 11.11 in two files (recipes/fping/hpux.patch
of the hpux-depots repository): seteuid() and setlinebuf(), which the libc
has not, are done with setresuid() and setvbuf(); recvmsg() gets no buffer
for ancillary data, of which this system sends none; a numeric address is
asked for with AI_NUMERICHOST. COPYING, README.md and CHANGELOG.md beside
this file are upstream's.
EOF
chmod 644 "$P/share/man/man8/fping.8" "$P/share/doc/fping/COPYING" \
  "$P/share/doc/fping/README.md" "$P/share/doc/fping/CHANGELOG.md" \
  "$P/share/doc/fping/README.hpux"
# No setuid and no setgid bit anywhere in the depot.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "files with a setuid or setgid bit"
eq "$(find "$STAGE" -type f -print | wc -l | tr -d ' ')" "6" "files in the stage"

# Smoke test. Every fping is started by recipes/fping/run.pl: from $T, HOME
# there, standard input from /dev/null, and an alarm that ends a run which
# does not end by itself. The only address is 127.0.0.1, which fping asks
# getaddrinfo() for with AI_NUMERICHOST; -n and -d are never given.
echo "== smoke test: $(date)"
cd "$T"
# fp <seconds> <arguments of fping>
fp() {
  lim=$1
  shift
  "$PERL" /sd/xfer/recipes/fping-run.pl "$lim" "$T" "$X" "$@"
}
# run <status> <what> <arguments of fping>: out.txt and err.txt, and the
# exit status has to be the given one.
run() {
  want=$1
  what=$2
  shift 2
  rc=0
  fp 30 "$@" > out.txt 2> err.txt || rc=$?
  if [ "$rc" != "$want" ]; then
    cat out.txt
    cat err.txt
    echo "SMOKE FAIL: $what: exit $rc, want $want"
    exit 1
  fi
}
# empty <file> <what>
empty() {
  if [ -s "$1" ]; then
    cat "$1"
    echo "SMOKE FAIL: $2 is not empty"
    exit 1
  fi
}

# The program loads the libc and the loader's library, nothing else: no
# libxnet, no librt, no library of the compiler.
/usr/ccs/bin/odump -sllibloadlist "$X"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" \
  "other libraries than libc.2 and libdld.2 in the load list of fping"

# 1. The version. fping names itself by argv[0].
run 0 "fping -v" -v
eq "$(cat out.txt)" "$X: Version ${VER}" "fping -v"
empty err.txt "stderr of fping -v"

# 9. Option errors. They end before a packet is sent.
# An option fping does not have: the parser's message, a pointer to -h, 1.
run 1 "fping -y" -y 127.0.0.1
empty out.txt "stdout of fping -y"
eq "$(sed -n 1p err.txt)" "$X: invalid option -- 'y'" "first line of fping -y"
eq "$(sed -n 2p err.txt)" "see 'fping -h' for usage information" "second line of fping -y"
# A count of zero: the usage text on stderr, 1.
run 1 "fping -c 0" -c 0 127.0.0.1
empty out.txt "stdout of fping -c 0"
eq "$(sed -n 1p err.txt)" "Usage: $X [options] [targets...]" "first line of the usage text after fping -c 0"
grep -e '--count=N' err.txt > /dev/null || { cat err.txt; echo "SMOKE FAIL: no --count=N in the usage text after fping -c 0"; exit 1; }
# -h: the same text on stdout, 0. No --oiface in it (hpux.patch).
run 0 "fping -h" -h
empty err.txt "stderr of fping -h"
eq "$(sed -n 1p out.txt)" "Usage: $X [options] [targets...]" "first line of fping -h"
grep -e '--size=BYTES' out.txt > /dev/null || { cat out.txt; echo "SMOKE FAIL: no --size=BYTES in fping -h"; exit 1; }
eq "$(grep -c 'oiface' out.txt || true)" "0" "lines about --oiface in fping -h"
# -6 in a build without IPv6.
run 1 "fping -6" -6 127.0.0.1
eq "$(cat err.txt)" "$X: IPv6 not supported by this binary" "fping -6"
# -a and -u together.
run 1 "fping -a -u" -a -u 127.0.0.1
eq "$(cat err.txt)" "$X: specify only one of a, u" "fping -a -u"

# 2. One target that answers: "is alive", status 0, nothing on stderr.
run 0 "fping 127.0.0.1" 127.0.0.1
cat out.txt
eq "$(cat out.txt)" "127.0.0.1 is alive" "fping 127.0.0.1"
empty err.txt "stderr of fping 127.0.0.1"

# 3. Count mode, quiet: one summary line on stderr, three sent, three
# received, no loss. The three times become T.
run 0 "fping -c 3 -q" -c 3 -q 127.0.0.1
cat err.txt
empty out.txt "stdout of fping -c 3 -q"
eq "$(sed -e 's|= [0-9][0-9.]*/[0-9][0-9.]*/[0-9][0-9.]*$|= T/T/T|' err.txt)" \
  "127.0.0.1 : xmt/rcv/%loss = 3/3/0%, min/avg/max = T/T/T" "summary of fping -c 3 -q, times as T"

# 4. -C 2: the two round-trip times of the target on one line.
run 0 "fping -C 2 -q" -C 2 -q 127.0.0.1
cat err.txt
empty out.txt "stdout of fping -C 2 -q"
eq "$(sed -e 's|^127\.0\.0\.1 : [0-9][0-9.]* [0-9][0-9.]*$|127.0.0.1 : T T|' err.txt)" \
  "127.0.0.1 : T T" "the two times of fping -C 2 -q, as T"

# 5. Targets from a file that holds 127.0.0.1 once. -a prints the address
# of a target that answers, -u prints nothing for it.
echo 127.0.0.1 > targets.txt
run 0 "fping -a -f" -a -f "$T/targets.txt"
eq "$(cat out.txt)" "127.0.0.1" "fping -a -f targets.txt"
empty err.txt "stderr of fping -a -f"
run 0 "fping -u -f" -u -f "$T/targets.txt"
empty out.txt "stdout of fping -u -f for a target that answers"
empty err.txt "stderr of fping -u -f"

# 6. -g with the same address as start and end generates one target, and so
# does 127.0.0.1/32 (a /32 keeps its one address). -s counts the targets.
run 0 "fping -a -s -g 127.0.0.1 127.0.0.1" -a -s -g 127.0.0.1 127.0.0.1
eq "$(cat out.txt)" "127.0.0.1" "fping -a -g 127.0.0.1 127.0.0.1"
eq "$(awk '$2 == "targets" { print $1 }' err.txt)" "1" "targets -g 127.0.0.1 127.0.0.1 generated"
run 0 "fping -a -s -g 127.0.0.1/32" -a -s -g 127.0.0.1/32
eq "$(cat out.txt)" "127.0.0.1" "fping -a -g 127.0.0.1/32"
eq "$(awk '$2 == "targets" { print $1 }' err.txt)" "1" "targets -g 127.0.0.1/32 generated"

# 7. -s: as many echo replies received as requests sent, one target, alive.
# Three pings at the default period of one second are two periods apart, so
# the elapsed time is at least two seconds.
run 0 "fping -c 3 -q -s" -c 3 -q -s 127.0.0.1
cat err.txt
sent=$(awk '/ICMP Echos sent/ { print $1 }' err.txt)
rcvd=$(awk '/ICMP Echo Replies received/ { print $1 }' err.txt)
eq "$sent" "3" "ICMP Echos sent in the statistics of fping -c 3 -s"
eq "$rcvd" "$sent" "ICMP Echo Replies received, against Echos sent"
eq "$(awk '$2 == "targets" { print $1 }' err.txt)" "1" "targets in the statistics"
eq "$(awk '$2 == "alive" { print $1 }' err.txt)" "1" "alive in the statistics"
eq "$(awk '$2 == "unreachable" { print $1 }' err.txt)" "0" "unreachable in the statistics"
el=$(awk '/elapsed real time/ { print $1 }' err.txt)
eq "$("$GAWK" -v e="$el" 'BEGIN { print (e + 0 >= 2.0) ? "yes" : "no" }')" "yes" \
  "elapsed time [$el] s of three pings one second apart is 2 s or more"

# 8. Size and timing.
# -b: fping prints the size of the ICMP message, the data and 8 bytes of
# header: 64 for the default of 56 bytes, 108 for -b 100.
run 0 "fping -c 1" -c 1 127.0.0.1
cat out.txt
eq "$(sed -e 's|bytes, [0-9][0-9.]* ms ([0-9][0-9.]* avg|bytes, T ms (T avg|' out.txt)" \
  "127.0.0.1 : [0], 64 bytes, T ms (T avg, 0% loss)" "the reply line of fping -c 1, times as T"
run 0 "fping -c 1 -b 100" -c 1 -b 100 127.0.0.1
cat out.txt
eq "$(sed -e 's|bytes, [0-9][0-9.]* ms ([0-9][0-9.]* avg|bytes, T ms (T avg|' out.txt)" \
  "127.0.0.1 : [0], 108 bytes, T ms (T avg, 0% loss)" "the reply line of fping -c 1 -b 100, times as T"
# More data than an IP packet holds is refused before anything is sent.
run 1 "fping -b 65508" -b 65508 127.0.0.1
empty out.txt "stdout of fping -b 65508"
eq "$(cat err.txt)" "$X: data size 65508 not valid, must not be larger than 65507" "fping -b 65508"
# -p 200: three pings 200 ms apart take 0.4 s or more, and less than the two
# seconds they take at the default period (7. above).
run 0 "fping -c 3 -p 200 -q -s" -c 3 -p 200 -q -s 127.0.0.1
cat err.txt
eq "$(grep -c 'xmt/rcv/%loss = 3/3/0%' err.txt || true)" "1" "summary lines with 3/3/0% of fping -c 3 -p 200"
el=$(awk '/elapsed real time/ { print $1 }' err.txt)
eq "$("$GAWK" -v e="$el" 'BEGIN { print (e + 0 >= 0.4 && e + 0 < 2.0) ? "yes" : "no" }')" "yes" \
  "elapsed time [$el] s of three pings 200 ms apart is between 0.4 and 2 s"
# A period below a microsecond is refused.
run 1 "fping -p 0.0001" -c 1 -p 0.0001 127.0.0.1
eq "$(cat err.txt)" "$X: -p must be >= 0.001" "fping -p 0.0001"
# -t: taken with a value; what it changes shows only for a target that does
# not answer, and the test has none.
run 0 "fping -t 2000 -c 1 -q" -t 2000 -c 1 -q 127.0.0.1
eq "$(sed -e 's|= [0-9][0-9.]*/[0-9][0-9.]*/[0-9][0-9.]*$|= T/T/T|' err.txt)" \
  "127.0.0.1 : xmt/rcv/%loss = 1/1/0%, min/avg/max = T/T/T" "summary of fping -t 2000 -c 1 -q, times as T"

# Not root: no raw socket, the message and status 4 of README.hpux. Nothing
# is sent. User bin has to reach the program, so a copy goes into $T (as
# recipes/mtr does it). su adds one line to /var/adm/sulog for this call,
# the system's own record that root became bin; it is the one thing this
# recipe leaves outside /build, /sd/out and its status file.
cp "$X" "$T/fping-nonroot"
chmod 755 "$T" "$T/fping-nonroot"
rc=0
"$PERL" /sd/xfer/recipes/fping-run.pl 30 "$T" su bin -c "'$T/fping-nonroot' 127.0.0.1" > out.txt 2> err.txt || rc=$?
cat out.txt err.txt
eq "$rc" "4" "exit status of fping for user bin"
grep "^$T/fping-nonroot: can't create socket (must run as root?)\$" err.txt > /dev/null || {
  echo "SMOKE FAIL: user bin did not get \"can't create socket (must run as root?)\""
  exit 1
}
empty out.txt "stdout of fping for user bin"

# The manual page as it is in the depot.
mancheck "$P/share/man/man8/fping.8" "SEE ALSO" '$ fping -C 5 -q somehost' \
  'somehost : 91.7 37.0 29.2 - 36.8' '"%Y-%m-%dT%T%z"' 'ping(8)'

for f in man.err man.txt probe probe.out probe.txt probe.err c99fmt.txt \
    implicit.txt out.txt err.txt targets.txt fping-nonroot; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
# Anything else in there is a file the test did not expect.
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# The program may not load a library from outside /usr/lib: not from the
# build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# fping is not linked with tools/hpuxc99.c: no C99-only format may be in it.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/fping.psf "$PSF"
for cs in fping.configure fping.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/fping-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/fping-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/fping-build.status
trap - EXIT

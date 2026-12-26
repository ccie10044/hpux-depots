#!/bin/sh
# Build tcpdump 4.99.7 with libpcap 1.11.1 inside. 11.11 ships neither; the
# depot links the program as /usr/local/bin/tcpdump.
#
# Written from the two sources and from the traps in README. Built on the
# host on 2026-12-25, on the second run: the first stopped at the link of
# tcpdump (see its configure step below).
#
# Sources:
#   https://www.tcpdump.org/release/libpcap-1.11.1.tar.xz
#     sha256 ac3b1ee6c6b3a52f77d530b4b54d08f8adcb9929c2c47ac5bfd3db70e73df6da
#   https://www.tcpdump.org/release/tcpdump-4.99.7.tar.xz
#     sha256 39675dfa06fb0e99be8da5d4a1784acbaab58ae0870231d956ff7870cb99eec1
#   Both checked on the workstation with gpg against the .sig files beside
#   them and https://www.tcpdump.org/release/signing-key-RSA-E089DEF1D9C15D0D.asc:
#   a good signature of key 1F166A5742ABB9E0249A8D30E089DEF1D9C15D0D. The
#   recipe compares the cksum.
#
# One depot. libpcap is built first, as an archive only, and tcpdump is
# linked with that archive: tcpdump's configure looks for
# ../libpcap-<version>/libpcap.a beside its own directory. The depot also
# carries libpcap.a, its headers and its manual pages under /opt/tcpdump, for
# a later recipe (share/doc/tcpdump/README.libpcap says how to link it). No
# pcap-config and no libpcap.pc: "make install" is not run for either
# package, the recipe copies what the depot gets.
#
# Capture is libpcap's DLPI module (pcap-dlpi.c, dlpisubs.c) with the
# interface list of fad-gifc.c (SIOCGIFCONF). What that code wants of HP-UX:
#   __hpux                 from the compiler. pcap-dlpi.c then opens
#                          /dev/dlpi and not /dev/<name> (HAVE_DEV_DLPI),
#                          asks for DL_PROMISC_PHYS only with promiscuous
#                          mode and for DL_PROMISC_SAP only without it, and
#                          never for DL_PROMISC_MULTI.
#   HAVE_SYS_DLPI_EXT_H    <sys/dlpi_ext.h>: DL_HP_PPA_REQ, DL_HP_PPA_ACK,
#                          DL_HP_PPA_ACK_SIZE, dl_hp_ppa_req_t,
#                          dl_hp_ppa_ack_t, dl_hp_ppa_info_t and HDW_DEAD (the
#                          table that turns "lan0" into a PPA), DL_HP_RAWDLS,
#                          DL_HP_RAWDATA_REQ and DL_HP_RAWDATA_REQ_SIZE (raw
#                          mode). configure tests the header by itself, with
#                          no <sys/dlpi.h> in front; the recipe gives the
#                          answer, the header is there.
#   HAVE_HPUX10_20_OR_LATER  from configure for every hpux but 9 and 10.0x:
#                          the bind after the promiscuous request, with a
#                          SAP from 22 up, and "lan0:1" read as lan0.
#   HAVE_DL_HP_PPA_INFO_T_DL_MODULE_ID_1  from configure when dl_hp_ppa_info_t
#                          has that member; without it the PPA is found by
#                          the major number of /dev/<name>. The recipe prints
#                          which one it is.
#   _REENTRANT, _XOPEN_SOURCE_EXTENDED  ftmacros.h of both packages, for the
#                          socket calls that take socklen_t.
#   Not on HP-UX: HAVE_SOLARIS, HAVE_SYS_BUFMOD_H, HAVE_DL_PASSIVE_REQ_T,
#   HAVE_LIBDLPI, HAVE_ZONE_H, DLIOCRAW.
# doc/README.hpux of libpcap says what HP's DLPI does differently; it goes
# into the depot.
#
# What the recipe does for 11.11:
# - recipes/tcpdump/libpcap.patch: dlpisubs.c includes <sys/sockio.h>, which
#   HP-UX has not, and calls strlcpy(), which the 11.11 libc has not;
#   pcap-dlpi.c uses struct ifreq without <net/if.h>.
# - Every printf call of both packages goes to tools/hpuxc99.c: the two
#   configure scripts run a program that prints with %zu and stop when the
#   answer is wrong. libpcap's Makefile takes no CPPFLAGS, so the header is
#   forced in through CFLAGS there.
# - Answers given to libpcap's configure, each of them what the host has:
#   no getifaddrs() (there is no <ifaddrs.h>), no SIOCGLIFCONF (its test
#   includes <sys/sockio.h>), no libdlpi (that is Solaris 11), no
#   ether_hostton() from the libc (libpcap then reads /etc/ethers itself) and
#   no getnetbyname_r()/getprotobyname_r(): the three-argument form HP
#   declares would be taken for AIX's and called with a structure nobody
#   cleared.
# - Answers given to tcpdump's configure: no ether_ntohost() from the libc
#   (its test runs a program and wants <netinet/ether.h>), no -lrpc, and no
#   -lnsl for getrpcbynumber() when the libc has none: the program is to load
#   libc and nothing else.
# - flex and bison of the depots, gawk for config.status.
# - tcpdump without OpenSSL (--without-crypto: no ESP decryption, no TCP-MD5
#   check), without libsmi and without a user to drop to. No setuid bit:
#   capture is for root.
#
# IPv6. Neither package has a switch for it: the filter compiler and the
# printers know IPv6 whatever the host does, and reading a file or a DLPI
# stream opens no IPv6 socket. So it stays in, unlike socat, iperf3, net-snmp
# and whois, which would have to open one (socket(AF_INET6) fails on this
# kernel). The smoke test reads one IPv6 packet from a file.
#
# The smoke test sends no packet. It reads two capture files that
# recipes/tcpdump/mkpcap.pl writes, lists the BPF code of five filters
# (the expected listings are those of libpcap's own testprogs/TESTrun), and
# lists the interfaces, which is one SIOCGIFCONF. A capture on lan0 runs only
# with TCPDUMP_LIVE=yes in the environment: one packet, not promiscuous, at
# most 20 seconds (recipes/tcpdump/live.pl).
#
# Not run: "make check" of tcpdump (tests/TESTrun, perl and diff over some
# 700 capture files) and testprogs/TESTrun of libpcap.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# BG is live.pl while the optional live capture runs. stopbg stops it by its
# process id (live.pl then stops its tcpdump the same way), waits for it to
# go and says so when it stays.
BG=
stopbg() {
  [ -n "$BG" ] || return 0
  kill "$BG" 2> /dev/null || true
  n=0
  while kill -0 "$BG" 2> /dev/null && [ $n -lt 15 ]; do
    sleep 1 || true
    n=$((n + 1))
  done
  if kill -0 "$BG" 2> /dev/null; then
    echo "process $BG of the live capture is still running" || true
  fi
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/tcpdump-build.status; stopbg || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=4.99.7
PCAPVER=1.11.1
SRC=/build/src/tcpdump-${VER}
PSRC=/build/src/libpcap-${PCAPVER}
STAGE=/build/pkg/tcpdump-${VER}
DEPOT=/build/depots/tcpdump-${VER}
PSF=/build/src/tcpdump.psf
P="$STAGE/opt/tcpdump"
T=/build/tmp/tcpdump-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
FLEX=/opt/flex/bin/flex
BISON=/opt/bison/bin/bison
XZ=/opt/xz/bin/xz
[ -x "$XZ" ] || XZ=/usr/local/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar

# A failed check says which one, and what the program printed.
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
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# flex and bison by their depots: libpcap's configure takes "bison" from
# PATH. Both carry the GNU m4 they start.
PATH="/usr/local/pa20_32/bin:/opt/flex/bin:/opt/bison/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# What the build takes from other depots and from the staging share, asked
# for before an hour of compiling.
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$FLEX" "$BISON" "$XZ" "$GTAR"; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in /sd/xfer/src/libpcap-${PCAPVER}.tar.xz /sd/xfer/src/tcpdump-${VER}.tar.xz \
    /sd/xfer/recipes/tcpdump-libpcap.patch /sd/xfer/recipes/tcpdump-mkpcap.pl \
    /sd/xfer/recipes/tcpdump-live.pl /sd/xfer/recipes/tcpdump.psf \
    /sd/xfer/recipes/tcpdump.configure /sd/xfer/recipes/tcpdump.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/man-hpux.pl \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
"$PERL" -c /sd/xfer/recipes/tcpdump-mkpcap.pl
"$PERL" -c /sd/xfer/recipes/tcpdump-live.pl

# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and both packages are compiled so that all their printf calls go
# there.
C99=/build/src/tcpdump-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"

# The archives are the ones whose signatures were checked (sha256 above).
eq "$(cksum < /sd/xfer/src/libpcap-${PCAPVER}.tar.xz | awk '{ print $1, $2 }')" "1220441716 751564" \
  "cksum and size of libpcap-${PCAPVER}.tar.xz"
eq "$(cksum < /sd/xfer/src/tcpdump-${VER}.tar.xz | awk '{ print $1, $2 }')" "4236541019 1428440" \
  "cksum and size of tcpdump-${VER}.tar.xz"
# A rerun starts from clean trees. The old ones are kept beside them; their
# names do not end in a version, so tcpdump's configure passes them over.
for d in "$PSRC" "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of xz (README).
for a in libpcap-${PCAPVER} tcpdump-${VER}; do
  "$XZ" -dc /sd/xfer/src/$a.tar.xz > "$T/src.tar"
  "$GTAR" -C /build/src -xf "$T/src.tar"
  rm -f "${T:?}/src.tar"
done
[ -f "$PSRC/pcap-dlpi.c" ] || { echo "the archive did not unpack to $PSRC: no pcap-dlpi.c"; exit 1; }
[ -f "$SRC/tcpdump.c" ] || { echo "the archive did not unpack to $SRC: no tcpdump.c"; exit 1; }
cd "$T"
ulimit -c 0

# One manual page through the pipeline HP's man uses: tbl, neqn and nroff
# must have nothing to say, and the words must be in what comes out.
mancheck() {
  cp /dev/null man.err
  tbl -TX "$1" 2>> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  [ ! -s man.err ] || cat man.err
  eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $1"
  grep "$2" man.txt > /dev/null || { echo "SMOKE FAIL: no '$2' in the formatted $1"; exit 1; }
}
# The manuals first: it takes a minute or two, and it is a step nobody has
# seen on this host (tcpdump.1 asks for the font CW in 14 places). The pages
# are read as the archives have them; the section numbers that configure
# writes in place of @MAN_FILE_FORMATS@ and @MAN_MISC_INFO@ change nothing
# for nroff. The words looked for are on lines too short to be spread out.
mancheck "$SRC/tcpdump.1.in" 'dump traffic on a network'
mancheck "$PSRC/pcap-filter.manmisc.in" 'packet filter syntax'
mancheck "$PSRC/pcap-savefile.manfile.in" 'libpcap savefile format'
mancheck "$PSRC/pcap-linktype.manmisc.in" 'link-layer'
mancheck "$PSRC/pcap-tstamp.manmisc.in" 'packet time stamps in libpcap'
for m in "$PSRC"/*.3pcap "$PSRC"/*.3pcap.in; do
  mancheck "$m" 'pcap'
done

# libpcap.
cd "$PSRC"
/usr/bin/patch -p0 < /sd/xfer/recipes/tcpdump-libpcap.patch
if ls ./*.rej > /dev/null 2>&1; then
  ls ./*.rej
  exit 1
fi
eq "$(grep -c '^#ifndef __hpux$' dlpisubs.c || true)" "1" "the #ifndef the patch puts around <sys/sockio.h> in dlpisubs.c"
eq "$(grep -c 'pcapint_strlcpy(errbuf, "", PCAP_ERRBUF_SIZE);' dlpisubs.c || true)" "2" "strlcpy calls the patch renamed in dlpisubs.c"
eq "$(grep -c '[^_a-z]strlcpy(' dlpisubs.c || true)" "0" "strlcpy calls left in dlpisubs.c"
eq "$(grep -c '^#include <net/if.h>$' pcap-dlpi.c || true)" "1" "<net/if.h> in pcap-dlpi.c"

echo "== libpcap configure: $(date)"
CC="$CC" CFLAGS="-O2 -include $C99/hpuxc99.h" LIBS="$C99/libhpuxc99.a" \
  LEX="$FLEX" AWK="$GAWK" \
  ./configure --prefix=/opt/tcpdump --with-pcap=dlpi --disable-shared \
  --disable-remote --without-dag --without-snf --disable-usb \
  --disable-netmap --disable-bluetooth --disable-dbus --disable-rdma \
  ac_cv_header_sys_dlpi_ext_h=yes ac_cv_lib_dlpi_dlpi_walk=no \
  ac_cv_func_getifaddrs=no ac_cv_lbl_have_siocglifconf=no \
  ac_cv_func_ether_hostton=no ac_cv_have_decl_getnetbyname_r=no \
  ac_cv_have_decl_getprotobyname_r=no
# What configure chose. The capture module has to be the DLPI one with the
# SIOCGIFCONF list, and the two HP-UX defines have to be there.
mods=$(grep '^PLATFORM_C_SRC' Makefile) || mods=
printf '%s\n' "$mods"
case "$mods" in
  *pcap-dlpi.c*dlpisubs.c*fad-gifc.c*) ;;
  *) echo "FAIL: libpcap's capture module is not pcap-dlpi.c dlpisubs.c fad-gifc.c"; exit 1 ;;
esac
for d in HAVE_SYS_DLPI_EXT_H HAVE_HPUX10_20_OR_LATER; do
  grep "^#define $d 1" config.h > /dev/null || { echo "FAIL: libpcap's config.h does not define $d"; exit 1; }
done
# For the log: how "lan0" becomes a PPA, the functions libpcap brings itself,
# and the file offsets.
grep -E '^#define (HAVE_DL_HP_PPA_INFO_T_DL_MODULE_ID_1|HAVE_DL_PASSIVE_REQ_T|HAVE_STRLCPY|HAVE_STRLCAT|HAVE_ASPRINTF|HAVE_VASPRINTF|HAVE_STRTOK_R|HAVE_STRERROR_R|HAVE_POSIX_STRERROR_R|HAVE_GNU_STRERROR_R|HAVE_SOCKLEN_T|_FILE_OFFSET_BITS|SIZEOF_TIME_T) ' config.h || true
grep -E '^(LEX|BISON_BYACC|LIBS|LIBOBJS|CCOPT|SHLIB_CCOPT) *=' Makefile || true

echo "== libpcap make: $(date)"
"$MAKE" -j1 libpcap.a > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
eq "$(grep -c 'implicit declaration' make.out || true)" "0" "functions libpcap uses without a declaration"
[ -f libpcap.a ]
for o in pcap-dlpi.o dlpisubs.o fad-gifc.o scanner.o grammar.o; do
  eq "$(ar t libpcap.a | grep -c "^$o\$")" "1" "$o in libpcap.a"
done

# libpcap alone, before tcpdump is compiled: a program that names the
# library and lists the BPF code of the filter "ip". It needs everything the
# archive leaves undefined, the scanner flex wrote, the parser bison wrote,
# and the per-thread buffers (GCC's emulated TLS). The listing is that of
# testprogs/TESTrun for Ethernet: the type at offset 12 is 0x800 or not.
cd "$T"
cat > pcap-probe.c << 'EOF'
#include <stdio.h>
#include <pcap.h>
int main(void)
{
	pcap_t *p;
	struct bpf_program prog;

	puts(pcap_lib_version());
	p = pcap_open_dead(DLT_EN10MB, 262144);
	if (p == NULL)
		return 2;
	if (pcap_compile(p, &prog, "ip", 1, PCAP_NETMASK_UNKNOWN) != 0) {
		puts(pcap_geterr(p));
		return 3;
	}
	bpf_dump(&prog, 1);
	return 0;
}
EOF
"$CC" -O2 -I"$PSRC" -o pcap-probe pcap-probe.c "$PSRC/libpcap.a" "$C99/libhpuxc99.a"
./pcap-probe > probe.out 2> probe.err || { rc=$?; cat probe.out probe.err; echo "SMOKE FAIL: the libpcap probe ended with status $rc"; exit 1; }
IP_BPF="(000) ldh      [12]|(001) jeq      #0x800           jt 2 jf 3|(002) ret      #262144|(003) ret      #0|"
eq "$(tr '\t' ' ' < probe.out | tr '\n' '|')" "libpcap version ${PCAPVER} (32-bit time_t)|$IP_BPF" "the libpcap probe"
eq "$(/usr/ccs/bin/odump -sllibloadlist pcap-probe | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list of the libpcap probe"

# tcpdump.
cd "$SRC"
# configure adds -lnsl when getrpcbynumber() is there and not in the libc.
# The names of RPC programs are not worth a second library.
cat > "$T/rpc-probe.c" << 'EOF'
struct rpcent;
extern struct rpcent *getrpcbynumber(int);
int main(void)
{
	return getrpcbynumber(100000) == 0;
}
EOF
RPC=
if "$CC" -o "$T/rpc-probe" "$T/rpc-probe.c" > "$T/rpc-probe.err" 2>&1; then
  echo "getrpcbynumber() is in the libc"
else
  echo "no getrpcbynumber() in the libc: tcpdump prints RPC program numbers"
  RPC="ac_cv_search_getrpcbynumber=no"
fi
echo "== tcpdump configure: $(date)"
# -Dstrtoll=strtoimax: the libc has no strtoll(), and tcpdump reads the file
#   size of -C with it. HP's <inttypes.h>, which tcpdump.c includes, makes
#   strtoimax() the libc's __strtoll() and declares that one.
# ac_cv_header_net_if_h=no: tcpdump takes <net/if.h> as the sign that the
#   libc has if_indextoname(), and this one has not. Only print-sll.c asks:
#   without it the line of a Linux "cooked v2" capture has no interface
#   name, which this host could not have looked up from the index anyway.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -Dstrtoll=strtoimax" \
  LIBS="$C99/libhpuxc99.a" AWK="$GAWK" \
  ./configure --prefix=/opt/tcpdump --without-crypto --without-smi \
  --without-cap-ng --without-sandbox-capsicum \
  ac_cv_func_ether_ntohost=no ac_cv_lib_rpc_main=no ac_cv_header_net_if_h=no $RPC
# The libpcap it found is the one built above, and nothing is linked by -l.
libs=$(grep '^LIBS *=' Makefile) || libs=
printf '%s\n' "$libs"
case "$libs" in
  *libpcap-${PCAPVER}/libpcap.a*) ;;
  *) echo "FAIL: tcpdump's configure did not take $PSRC/libpcap.a"; exit 1 ;;
esac
case "$libs" in
  *" -l"*) echo "FAIL: tcpdump's configure added a library"; exit 1 ;;
esac
grep '^INCLS *=' Makefile || true
eq "$(grep -c -E '^#define (HAVE_LIBCRYPTO|USE_LIBSMI|WITH_USER|WITH_CHROOT|HAVE_LIBCAP_NG) ' config.h || true)" "0" "OpenSSL, libsmi, a user to drop to or libcap-ng in config.h"
grep '^#define HAVE_PCAP_LIB_VERSION 1' config.h > /dev/null || { echo "FAIL: tcpdump's configure found no pcap_lib_version() in libpcap.a"; exit 1; }
# For the log: what tcpdump brings itself and what it found in libpcap.
grep -E '^#define (HAVE_GETOPT_LONG|HAVE_STRLCPY|HAVE_STRLCAT|HAVE_STRSEP|HAVE_STRDUP|HAVE_GETSERVENT|HAVE_GETRPCBYNUMBER|HAVE_OS_IPV6_SUPPORT|USE_ETHER_NTOHOST|HAVE_PCAP_SET_TSTAMP_PRECISION|HAVE_PCAP_FINDALLDEVS|HAVE_PCAP_DUMP_FTELL64|HAVE_FORK|HAVE_VFORK) ' config.h || true

echo "== tcpdump make: $(date)"
"$MAKE" -j1 > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
eq "$(grep -c 'implicit declaration' make.out || true)" "0" "functions tcpdump uses without a declaration"
[ -x tcpdump ]
echo "== staging: $(date)"

# The depot's files, copied one by one: "make install" would also write a
# second copy of the program as tcpdump.4.99.7, pcap-config and libpcap.pc.
umask 022
mkdir -p "$P/bin" "$P/lib" "$P/include/pcap" "$P/share/man/man1" \
  "$P/share/man/man3" "$P/share/man/man4" "$P/share/man/man5" \
  "$P/share/doc/tcpdump/libpcap"
cp tcpdump "$P/bin/tcpdump"
chmod 755 "$P/bin/tcpdump"
# tcpdump.1 for HP's nroff. One text line begins with a font change and a
# dot ("\fI.dmp\fP. ..."): HP's nroff takes that for a request and drops the
# line without a word; tools/man-hpux.pl puts \& in between. It changes
# nothing else in this page and nothing at all in libpcap's 62 (run on the
# workstation), so those are copied as they are. And "\(->", an arrow that
# HP's nroff may not have, becomes "->".
"$PERL" -pe 's/\\\(->/\\->/g' tcpdump.1 | "$PERL" /sd/xfer/tools/man-hpux.pl -s > "$P/share/man/man1/tcpdump.1"
eq "$(grep -c '^\\fI\\&\.dmp\\fP\. ' "$P/share/man/man1/tcpdump.1" || true)" "1" "the .dmp line of tcpdump.1 as man-hpux.pl writes it"
eq "$(grep -c 'rtsg \\-> csam' "$P/share/man/man1/tcpdump.1" || true)" "1" "the arrow in tcpdump.1 as ->"
cp LICENSE README.md CHANGES "$P/share/doc/tcpdump/"
cd "$PSRC"
cp libpcap.a "$P/lib/libpcap.a"
# A program linked with libpcap.a needs the printf functions the library was
# compiled for, so the archive that holds them goes beside it.
cp "$C99/libhpuxc99.a" "$P/lib/libhpuxc99.a"
cp pcap.h pcap-bpf.h pcap-namedb.h "$P/include/"
for h in bluetooth bpf can_socketcan compiler-tests dlt funcattrs ipnet \
    namedb nflog pcap-inttypes pcap sll socket usb vlan; do
  cp "pcap/$h.h" "$P/include/pcap/$h.h"
done
# HP-UX keeps file formats in section 4 and miscellany in section 5.
cp ./*.3pcap "$P/share/man/man3/"
cp pcap-savefile.manfile "$P/share/man/man4/pcap-savefile.4"
for m in pcap-filter pcap-linktype pcap-tstamp; do
  cp "$m.manmisc" "$P/share/man/man5/$m.5"
done
cp LICENSE README.md CHANGES doc/README.hpux "$P/share/doc/tcpdump/libpcap/"
cat > "$P/share/doc/tcpdump/README.libpcap" << EOF
libpcap ${PCAPVER} in the tcpdump depot

/opt/tcpdump/lib/libpcap.a is the library /opt/tcpdump/bin/tcpdump was
linked with: an archive only, with the DLPI capture module (pcap-dlpi.c,
dlpisubs.c, fad-gifc.c), without remote capture. There is no shared
library, no pcap-config and no libpcap.pc. A program is compiled with

    -I/opt/tcpdump/include

and linked with the two archives by their file names, in this order:

    /opt/tcpdump/lib/libpcap.a /opt/tcpdump/lib/libhpuxc99.a

libhpuxc99.a holds the printf functions the library was compiled for
(hpux_snprintf and the rest, tools/hpuxc99.c of the hpux-depots
repository): the printf of the 11.11 libc does not know %zu, and its
vsnprintf() returns -1 for a text that did not fit. A recipe that builds
its own libhpuxc99.a can name that one instead.

The source was changed in three places for HP-UX 11.11
(recipes/tcpdump/libpcap.patch of the repository). doc/README.hpux of
libpcap, in the libpcap directory beside this file, says what HP's DLPI
does differently.

The manual pages are under /opt/tcpdump/share/man. The depot links
tcpdump(1), pcap(3PCAP), pcap-savefile(4), pcap-filter(5),
pcap-linktype(5) and pcap-tstamp(5) into /usr/local/man; for the pages of
the single functions add /opt/tcpdump/share/man to MANPATH.
EOF
chmod 644 "$P"/lib/*.a "$P"/include/*.h "$P"/include/pcap/*.h \
  "$P"/share/man/man1/* "$P"/share/man/man3/* "$P"/share/man/man4/* \
  "$P"/share/man/man5/* "$P"/share/doc/tcpdump/libpcap/* \
  "$P/share/doc/tcpdump/LICENSE" "$P/share/doc/tcpdump/README.md" \
  "$P/share/doc/tcpdump/CHANGES" "$P/share/doc/tcpdump/README.libpcap"
eq "$(ls "$P/share/man/man3" | wc -l | tr -d ' ')" "58" "pcap pages in man3"
eq "$(ls "$P/include" "$P/include/pcap" | grep -c '\.h$')" "18" "header files of libpcap"
eq "$(cat "$P"/share/man/man1/* "$P"/share/man/man3/* "$P"/share/man/man4/* "$P"/share/man/man5/* | grep -c '@MAN_' || true)" "0" "section numbers configure left open in the manual pages"
# No setuid and no setgid bit anywhere in the depot.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "files with a setuid or setgid bit"

# Smoke test from the staged tree.
X="$P/bin/tcpdump"
cd "$T"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list"

# 1. Both versions. The last line is printed with %zu.
"$X" --version > ver.out 2> ver.err || { rc=$?; cat ver.out ver.err; echo "SMOKE FAIL: tcpdump --version ended with status $rc"; exit 1; }
cat > ver.want << EOF
tcpdump version ${VER}
libpcap version ${PCAPVER} (32-bit time_t)
32-bit build, 32-bit time_t
EOF
cmp ver.out ver.want || { echo "SMOKE FAIL: tcpdump --version:"; cat ver.out; exit 1; }

# 2. The filter compiler: the BPF code of five expressions, as "tcpdump -d"
# lists it for Ethernet with the optimizer on. The listings are the ones
# libpcap's testprogs/TESTrun expects of this release (ether_proto_ip,
# ether_proto_arp, ip6, icmp, tcp_dst_port). In a jump line a tab stands
# between "jt n" and "jf n"; it is compared as a blank. With no -i and no -r
# tcpdump opens nothing and says which link type it assumed.
dcheck() {
  want=$1
  shift
  "$X" -d "$@" > d.out 2> d.err || { rc=$?; cat d.out d.err; echo "SMOKE FAIL: tcpdump -d $* ended with status $rc"; exit 1; }
  eq "$(tr '\t' ' ' < d.out | tr '\n' '|')" "$want" "tcpdump -d $*"
  eq "$(cat d.err)" "Warning: assuming Ethernet" "what tcpdump -d $* wrote to standard error"
}
dcheck "$IP_BPF" ip
dcheck "(000) ldh      [12]|(001) jeq      #0x806           jt 2 jf 3|(002) ret      #262144|(003) ret      #0|" arp
dcheck "(000) ldh      [12]|(001) jeq      #0x86dd          jt 2 jf 3|(002) ret      #262144|(003) ret      #0|" ip6
dcheck "(000) ldh      [12]|(001) jeq      #0x800           jt 2 jf 5|(002) ldb      [23]|(003) jeq      #0x1             jt 4 jf 5|(004) ret      #262144|(005) ret      #0|" icmp
dcheck "(000) ldh      [12]|(001) jeq      #0x86dd          jt 2 jf 6|(002) ldb      [20]|(003) jeq      #0x6             jt 4 jf 15|(004) ldh      [56]|(005) jeq      #0x19            jt 14 jf 15|(006) jeq      #0x800           jt 7 jf 15|(007) ldb      [23]|(008) jeq      #0x6             jt 9 jf 15|(009) ldh      [20]|(010) jset     #0x1fff          jt 15 jf 11|(011) ldxb     4*([14]&0xf)|(012) ldh      [x + 16]|(013) jeq      #0x19            jt 14 jf 15|(014) ret      #262144|(015) ret      #0|" tcp dst port 25

# 3. Two capture files with the same five packets, one with every header
# field most significant byte first, one the other way round.
"$PERL" /sd/xfer/recipes/tcpdump-mkpcap.pl "$T"
eq "$(wc -c < be.pcap | tr -d ' ')" "362" "bytes in be.pcap"
eq "$(wc -c < le.pcap | tr -d ' ')" "362" "bytes in le.pcap"
cat > read.want << 'EOF'
1000000000.000001 IP 192.0.2.1 > 198.51.100.2: ICMP echo request, id 4660, seq 1, length 16
1000000001.250000 IP 192.0.2.1.40000 > 198.51.100.2.40001: UDP, length 4
1000000002.500000 IP 192.0.2.1.40002 > 203.0.113.3.40003: Flags [S], seq 1000, win 8192, length 0
1000000003.999999 ARP, Request who-has 192.0.2.2 tell 192.0.2.1, length 28
1000000004.000000 IP6 2001:db8::1.40000 > 2001:db8::2.40001: UDP, length 4
EOF
for f in be le; do
  "$X" -n -tt -r $f.pcap > read.out 2> read.err || { rc=$?; cat read.out read.err; echo "SMOKE FAIL: tcpdump -r $f.pcap ended with status $rc"; exit 1; }
  cmp read.out read.want || { echo "SMOKE FAIL: the packets of $f.pcap:"; cat read.out; exit 1; }
  eq "$(cat read.err)" "reading from file $f.pcap, link-type EN10MB (Ethernet), snapshot length 262144" "what tcpdump -r $f.pcap wrote to standard error"
done
# A filter on the read. The packets are told apart by the last digit of
# their seconds, 0 to 4, the tenth character of a line.
pick() {
  want=$1
  shift
  "$X" -n -tt -r be.pcap "$@" > pick.out 2> pick.err || { rc=$?; cat pick.out pick.err; echo "SMOKE FAIL: tcpdump -r be.pcap $* ended with status $rc"; exit 1; }
  eq "$(cut -c10 pick.out | tr '\n' ' ')" "$want" "the packets that pass '$*'"
}
pick "1 4 " udp
pick "0 " icmp
pick "3 " arp
pick "4 " ip6
pick "3 4 " not ip
pick "2 " tcp dst port 40003
pick "2 " host 203.0.113.3
pick "0 1 " ip and dst net 198.51.100.0/24
# The frames are 50, 46, 54, 42 and 66 bytes long.
pick "4 " greater 60
pick "3 " less 45
pick "0 1 " -c 2
# -vv has tcpdump add up the checksums that mkpcap.pl wrote.
"$X" -n -tt -vv -r be.pcap > vv.out 2> vv.err || { rc=$?; cat vv.out vv.err; echo "SMOKE FAIL: tcpdump -vv -r be.pcap ended with status $rc"; exit 1; }
eq "$(grep -c -E 'bad cksum|incorrect|wrong icmp cksum|bad udp cksum' vv.out || true)" "0" "checksums tcpdump -vv calls wrong"
eq "$(grep -c 'udp sum ok' vv.out || true)" "2" "UDP checksums tcpdump -vv calls right"
eq "$(grep -c 'cksum 0x556f (correct)' vv.out || true)" "1" "the TCP checksum tcpdump -vv calls right"
# -w. libpcap writes a capture file in the byte order of the host, and
# PA-RISC puts the most significant byte first: le.pcap read and written
# again is be.pcap, byte for byte.
"$X" -n -r le.pcap -w copy.pcap > w.out 2> w.err || { rc=$?; cat w.out w.err; echo "SMOKE FAIL: tcpdump -r le.pcap -w ended with status $rc"; exit 1; }
cmp copy.pcap be.pcap || { echo "SMOKE FAIL: le.pcap written again is not be.pcap"; exit 1; }
# Through a filter: the two UDP packets, 24 + (16 + 46) + (16 + 66) bytes.
"$X" -n -r be.pcap -w udp.pcap udp > w.out 2> w.err || { rc=$?; cat w.out w.err; echo "SMOKE FAIL: tcpdump -r be.pcap -w udp.pcap udp ended with status $rc"; exit 1; }
eq "$(wc -c < udp.pcap | tr -d ' ')" "168" "bytes in the file -w wrote through the filter udp"
"$X" -n -tt -r udp.pcap > read.out 2> read.err || { rc=$?; cat read.out read.err; echo "SMOKE FAIL: tcpdump -r udp.pcap ended with status $rc"; exit 1; }
eq "$(wc -l < read.out | tr -d ' ')" "2" "packets in the file -w wrote through the filter udp"
eq "$(cut -c10 read.out | tr '\n' ' ')" "1 4 " "which packets -w wrote through the filter udp"
# -C reads a count of megabytes as a 64-bit number, with the libc's
# __strtoll() (see the configure step). 9223372036854 megabytes are the most
# that fit into 63 bits of bytes; one more is refused by tcpdump's own
# overflow check, and a 32-bit reading would refuse both.
"$X" -n -r be.pcap -C 9223372036854 -w big.pcap > c.out 2> c.err || { rc=$?; cat c.out c.err; echo "SMOKE FAIL: tcpdump -C 9223372036854 -w ended with status $rc"; exit 1; }
cmp big.pcap be.pcap || { echo "SMOKE FAIL: be.pcap written again with -C is not be.pcap"; exit 1; }
rc=0
"$X" -n -r be.pcap -C 9223372036855 -w toobig.pcap > c.out 2> c.err || rc=$?
cat c.err
eq "$rc" "1" "exit status of tcpdump -C 9223372036855"
eq "$(grep -c 'file size 9223372036855 is too large' c.err || true)" "1" "lines of tcpdump -C 9223372036855 that call the size too large"
if [ -f toobig.pcap ]; then
  echo "SMOKE FAIL: tcpdump wrote a file after refusing the size of -C"
  exit 1
fi

# 4. The interfaces: an ioctl on a socket, no DLPI stream is opened.
"$X" -D > devs.out 2> devs.err || { rc=$?; cat devs.out devs.err; echo "SMOKE FAIL: tcpdump -D ended with status $rc"; exit 1; }
cat devs.out
eq "$(grep -c -E '^[0-9]+\.lan0( |$)' devs.out || true)" "1" "lan0 in the list of tcpdump -D"

# 5. A capture on lan0, only when TCPDUMP_LIVE=yes is in the environment.
# -p: no promiscuous mode. On HP-UX libpcap then asks DLPI for the frames of
# every SAP addressed to this host (DL_PROMISC_SAP) and binds one SAP.
# -c 1: it ends with the first frame. live.pl ends it after 20 seconds when
# none came, and the recipe stops live.pl by its process id on every way
# out. Nothing is sent.
if [ "${TCPDUMP_LIVE:-no}" = "yes" ]; then
  "$PERL" /sd/xfer/recipes/tcpdump-live.pl 20 live.out live.err "$X" -p -n -tt -c 1 -i lan0 > live.log 2>&1 &
  BG=$!
  rc=0
  wait $BG || rc=$?
  if kill -0 "$BG" 2> /dev/null; then
    echo "SMOKE FAIL: live.pl ($BG) is still running"
    exit 1
  fi
  BG=
  cat live.log live.err live.out
  LP=$(sed -n 's/^live.pl: started process \([0-9][0-9]*\)$/\1/p' live.log)
  [ -n "$LP" ] || { echo "SMOKE FAIL: live.pl did not say which process it started"; exit 1; }
  if kill -0 "$LP" 2> /dev/null; then
    echo "SMOKE FAIL: the tcpdump of the live capture ($LP) is still running"
    exit 1
  fi
  eq "$rc" "0" "exit status of the live capture (124: no frame in 20 seconds)"
  eq "$(grep -c -E '^[0-9]+\.[0-9][0-9][0-9][0-9][0-9][0-9] ' live.out || true)" "1" "frames the live capture printed"
  echo "live capture on lan0: one frame"
else
  echo "live capture on lan0: not run (TCPDUMP_LIVE=yes in the environment runs it)"
fi

# The pages the depot links into /usr/local/man, as they were staged. The
# .dmp line of tcpdump.1 has to be in what nroff printed.
mancheck "$P/share/man/man1/tcpdump.1" 'dump traffic on a network'
grep '\.dmp\.' man.txt > /dev/null || { echo "SMOKE FAIL: the .dmp line is not in the formatted tcpdump.1"; exit 1; }
mancheck "$P/share/man/man3/pcap.3pcap" 'Packet Capture library'
mancheck "$P/share/man/man4/pcap-savefile.4" 'libpcap savefile format'
mancheck "$P/share/man/man5/pcap-filter.5" 'packet filter syntax'
mancheck "$P/share/man/man5/pcap-linktype.5" 'link-layer'
mancheck "$P/share/man/man5/pcap-tstamp.5" 'packet time stamps in libpcap'

for f in man.err man.txt pcap-probe.c pcap-probe probe.out probe.err \
    rpc-probe.c rpc-probe rpc-probe.err ver.out ver.err ver.want d.out d.err \
    be.pcap le.pcap read.want read.out read.err pick.out pick.err vv.out \
    vv.err copy.pcap udp.pcap w.out w.err big.pcap c.out c.err devs.out \
    devs.err live.log live.out live.err; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
# Anything else in there is a file the test did not expect.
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
# No object of either package may call the libc printf family by its own
# name: every format has to go through hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$PSRC"
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
# libpcap is compiled for 64-bit file offsets: no pread or pwrite at one.
sh /sd/xfer/tools/depot-pread.sh "$P"

cp /sd/xfer/recipes/tcpdump.psf "$PSF"
for cs in tcpdump.configure tcpdump.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/tcpdump-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/tcpdump-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/tcpdump-build.status
trap - EXIT

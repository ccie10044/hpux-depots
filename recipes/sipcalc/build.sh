#!/bin/sh
# Build sipcalc 1.1.6, a subnet calculator: network, broadcast, masks in
# every notation, the Cisco wildcard, a network split into smaller ones,
# and for IPv6 the expanded and compressed forms, the prefix and the
# ip6.arpa name. It also reads the address of an interface: "sipcalc lan0".
#
# What 11.11 needed:
# - getopt_long() from tools/hpux-getopt.c. configure finds it there.
# - <strings.h> for bzero(). The source uses it without a declaration, and
#   GCC then assumes its own, with a warning at each call.
# - configure adds -lnsl when libnsl has inet_ntoa(), "for Solaris". The
#   libc has it here, and the answer is given to configure so that the
#   program loads no library but the libc.
# sipcalc exits 0 whatever it was given; an address it cannot read is
# reported in the output as "-[ERR : ...]". That is the program as released.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/sipcalc-build.status' EXIT
VER=1.1.6
SRC=/build/src/sipcalc-${VER}
STAGE=/build/pkg/sipcalc-${VER}
DEPOT=/build/depots/sipcalc-${VER}
PSF=/build/src/sipcalc.psf
P="$STAGE/opt/sipcalc"
T=/build/tmp/sipcalc-check.$$
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and the package is compiled so that all its printf calls go there.
C99=/build/stage/sipcalc-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
K=/build/stage/sipcalc-compat
sh /sd/xfer/tools/hpux-getopt.sh "$K" "$CC"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/sipcalc-${VER}.tar.gz
cd "$SRC"

CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-include $C99/hpuxc99.h -include strings.h -I$K/include" \
  LDFLAGS="-L$C99 -L$K" LIBS="-lhpuxgetopt -lhpuxc99" \
  ./configure --prefix=/opt/sipcalc ac_cv_lib_nsl_inet_ntoa=no
grep '^#define HAVE_GETOPT_LONG 1' config.h > /dev/null
grep '^#define HAVE_INET_NTOP 1' config.h > /dev/null
if grep '^#define HAVE_LIBNSL' config.h; then
  echo "configure still links libnsl"
  exit 1
fi
/opt/gmake/bin/make -j1 > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
# No call may be left to a function the compiler had no declaration for.
eq "$(grep -c 'implicit declaration' make.out)" "0" "functions used without a declaration"
/opt/gmake/bin/make install DESTDIR="$STAGE"
mkdir -p "$P/share/doc/sipcalc"
cp COPYING README ChangeLog AUTHORS NEWS "$P/share/doc/sipcalc/"
chmod 644 "$P"/share/doc/sipcalc/*

# Smoke test from the staged tree. The expected values were computed on
# another host with a second implementation (Python's ipaddress module).
X="$P/bin/sipcalc"
mkdir -p "$T"
cd "$T"
eq "$("$X" -v | head -1)" "sipcalc $VER" "-v"
eq "$("$X" --version | head -1)" "sipcalc $VER" "--version, a long option"
eq "$("$X" -h | grep -c -- '--v4split=MASK')" "1" "lines of -h that name --v4split"
eq "$("$X" --v4split=30 203.0.113.0/27 | grep -c '^Network')" "8" "networks of --v4split=30 in a /27, a long option with a value"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list"
# One address, every line of the answer. sipcalc separates the label from
# the value with tabs; they are made single spaces here.
"$X" 192.0.2.130/26 | tr -s '\t' ' ' > cidr.out
cat > cidr.want << 'EOF'
-[ipv4 : 192.0.2.130/26] - 0

[CIDR]
Host address - 192.0.2.130
Host address (decimal) - 3221226114
Host address (hex) - C0000282
Network address - 192.0.2.128
Network mask - 255.255.255.192
Network mask (bits) - 26
Network mask (hex) - FFFFFFC0
Broadcast address - 192.0.2.191
Cisco wildcard - 0.0.0.63
Addresses in network - 64
Network range - 192.0.2.128 - 192.0.2.191
Usable range - 192.0.2.129 - 192.0.2.190

-
EOF
if ! cmp cidr.out cidr.want; then
  echo "SMOKE FAIL: the answer for 192.0.2.130/26:"
  cat cidr.out
  exit 1
fi
# The mask as dotted quad and as hex is the same network.
want="Network address - 198.51.100.0|Network mask (bits) - 23|Broadcast address - 198.51.101.255|Addresses in network - 512|"
eq "$("$X" 198.51.100.77 255.255.254.0 | tr -s '\t' ' ' | grep -E '^(Network address|Network mask .bits|Broadcast|Addresses)' | tr '\n' '|')" "$want" "a dotted mask"
eq "$("$X" 198.51.100.77 0xfffffe00 | tr -s '\t' ' ' | grep -E '^(Network address|Network mask .bits|Broadcast|Addresses)' | tr '\n' '|')" "$want" "a hex mask"
eq "$("$X" 198.51.100.77/31 | tr -s '\t' ' ' | grep '^Network range')" "Network range - 198.51.100.76 - 198.51.100.77" "a /31"
# Classful, and the bits.
eq "$("$X" -c 172.16.5.9/20 | tr -s '\t' ' ' | grep -E '^(Host address .(dec|hex)|Network (address|class)|Broadcast)' | tr '\n' '|')" \
  "Host address (decimal) - 2886731017|Host address (hex) - AC100509|Network address - 172.16.0.0|Network class - B|Broadcast address - 172.16.255.255|" "-c, the classful answer"
eq "$("$X" -b 203.0.113.200/27 | tr -s '\t' ' ' | grep -E '^(Host|Broadcast) address')" \
  "Host address - 11001011.00000000.01110001.11001000
Broadcast address - 11001011.00000000.01110001.11011111" "-b, the bits"
# A /27 in /30s is eight networks; the three networks from an address on.
eq "$("$X" -s 30 203.0.113.0/27 | grep -c '^Network')" "8" "networks of -s 30 in a /27"
eq "$("$X" -s 30 203.0.113.0/27 | tr -s '\t ' ' ' | grep '^Network' | tail -n 1)" "Network - 203.0.113.28 - 203.0.113.31" "the last of them"
eq "$("$X" -n 3 203.0.113.200/27 | tr -s '\t ' ' ' | grep '^Network' | tr '\n' '|')" \
  "Network - 203.0.113.192 - 203.0.113.223 (current)|Network - 203.0.113.224 - 203.0.113.255|Network - 203.0.114.0 - 203.0.114.31|" "-n 3"
# IPv6: the forms of one address, its ip6.arpa name, a /32 in /34s.
"$X" 2001:db8:85a3::8a2e:370:7334/64 | tr -s '\t' ' ' > v6.out
eq "$(grep '^Expanded Address' v6.out)" "Expanded Address - 2001:0db8:85a3:0000:0000:8a2e:0370:7334" "the expanded IPv6 address"
eq "$(grep '^Compressed address' v6.out)" "Compressed address - 2001:db8:85a3::8a2e:370:7334" "the compressed IPv6 address"
eq "$(grep '^Subnet prefix' v6.out)" "Subnet prefix (masked) - 2001:db8:85a3:0:0:0:0:0/64" "the IPv6 prefix"
eq "$(grep -c 'ffff:ffff:ffff:ffff$' v6.out)" "1" "the last address of the /64"
eq "$("$X" -r 2001:db8:85a3::8a2e:370:7334/64 | grep 'ip6.arpa.$')" \
  "4.3.3.7.0.7.3.0.e.2.a.8.0.0.0.0.0.0.0.0.3.a.5.8.8.b.d.0.1.0.0.2.ip6.arpa." "-r, the ip6.arpa name"
eq "$("$X" -e 2001:db8:85a3::8a2e:370:7334/64 | tr -s '\t' ' ' | grep '^Compr')" "Compr. v4inv6 address - 2001:db8:85a3::8a2e:3.112.115.52" "-e, the address with an IPv4 tail"
eq "$("$X" -S 34 2001:db8::/32 | tr -s '\t' ' ' | grep '^Network' | cut -d' ' -f3 | tr '\n' '|')" \
  "2001:0db8:0000:0000:0000:0000:0000:0000|2001:0db8:4000:0000:0000:0000:0000:0000|2001:0db8:8000:0000:0000:0000:0000:0000|2001:0db8:c000:0000:0000:0000:0000:0000|" "-S 34, a /32 in four"
# Addresses on standard input, one a line; two as arguments.
eq "$(printf '192.0.2.130/26\n2001:db8::1/48\n' | "$X" - | tr -s '\t' ' ' | grep -E '^(-\[|Network address|Prefix length)' | tr '\n' '|')" \
  "-[ipv4 : 192.0.2.130/26] - 0|Network address - 192.0.2.128|-[ipv6 : 2001:db8::1/48] - 0|Prefix length - 48|" "addresses on standard input"
eq "$("$X" 192.0.2.1/24 198.51.100.1/25 | tr -s '\t' ' ' | grep '^Broadcast' | tr '\n' '|')" \
  "Broadcast address - 192.0.2.255|Broadcast address - 198.51.100.127|" "two addresses as arguments"
# An interface: the ioctl that reads its address and mask. lo0 is on every
# HP-UX host.
eq "$("$X" lo0 | tr -s '\t' ' ' | grep -E '^(-\[|Host address -|Network mask .bits)' | tr '\n' '|')" \
  "-[int-ipv4 : lo0] - 0|Host address - 127.0.0.1|Network mask (bits) - 8|" "the address of lo0"
# What it says to an address that is none.
eq "$("$X" 2001:db8::/129 | grep -c '^-\[ERR : Invalid address\]$')" "1" "a prefix of 129 bits"
eq "$("$X" 192.0.2.1/33 | grep -c '^-\[ERR : ')" "1" "a mask of 33 bits"

# The manual through the pipeline HP's man uses.
tbl -TX "$P/share/man/man1/sipcalc.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in sipcalc.1"
grep -i 'subnet' man.txt > /dev/null

for f in cidr.out cidr.want v6.out man.err man.txt; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Every printf call of the package goes to hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"

cp /sd/xfer/recipes/sipcalc.psf "$PSF"
for cs in sipcalc.configure sipcalc.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/sipcalc-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/sipcalc-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/sipcalc-build.status
trap - EXIT

#!/bin/sh
# Build the command line tools of net-snmp 5.9.5.2 and its trap receiver:
# snmpget, snmpgetnext, snmpwalk, snmpbulkwalk, snmpset, snmptable,
# snmptranslate, snmptrap (snmpinform is a link to it) and snmptrapd, with the
# 78 MIB files they take their names from.
#
# The agent is not built (--disable-agent): /usr/sbin/snmpd and snmpdm stay
# HP's, and nothing of this depot listens on a port until someone starts
# snmptrapd.
#
# The programs are linked statically with the libcrypto.a that recipes/openssl
# staged, so SNMPv3 has SHA-224 to SHA-512 authentication and AES-128, -192 and
# -256 privacy, and they load only libraries of /usr/lib (libc, libdld, libm,
# libelf, and for snmptrapd HP's libnm, which configure adds on HP-UX). That
# costs 6.8 MB a program. Nine of the nineteen programs the
# package builds are kept; left out are encode_keychange, snmpbulkget,
# snmpdelta, snmpdf, snmpping, snmpps, snmpstatus, snmptest, snmpusm and
# snmpvacm.
#
# What 11.11 needed:
# - A <sys/select.h>. 11.11 has none, and configure's test for the type of
#   fd_set::fds_bits includes it without asking: the answer was "unknown",
#   and snmplib/large_fd_set.c stopped at "unknown type name 'unknown'". With
#   a header of that name on the include path the answer is "long".
# - tools/hpuxc99.c for the C99 printf conversions.
# - make install is not used. Its install_pkgconfig step stops under HP sh
#   with "Syntax error at line 3 : `;' is not expected", and the depot keeps
#   nine programs of nineteen: the recipe copies the programs, the manuals
#   and the MIB files itself.
# Not built: the IPv6 transports (--disable-ipv6; they were not tried on
# 11.11), the perl and python modules, and the scripts.
# 11.11 has no monotonic clock, and the build says so in a warning: a step of
# the system clock during a request can stretch or cut its timeout.
#
# Paths: configuration in /opt/net-snmp/etc/snmp (snmp.conf, snmptrapd.conf;
# the depot installs neither), MIB files in /opt/net-snmp/share/snmp/mibs,
# persistent data (SNMPv3 engine boots, the users of snmptrapd) in
# /var/opt/net-snmp. The default protocol version is 3, as upstream has it:
# an SNMPv2c request needs "-v 2c".
#
# The smoke test stays on 127.0.0.1. The tools ask a stand-in agent
# (recipes/net-snmp/agent.pl, SNMPv2c), and snmptrap and snmpinform send to
# the staged snmptrapd, with SNMPv2c and with SNMPv3 authPriv.
# Every start of a tool can take a seed for OpenSSL from prngd, as curl does
# (README, prngd): about 25 starts here.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command. The agent and snmptrapd of the test are stopped.
BG=
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/net-snmp-build.status; [ -z "$BG" ] || kill $BG 2> /dev/null || true' EXIT
VER=5.9.5.2
SRC=/build/src/net-snmp-${VER}
STAGE=/build/pkg/net-snmp-${VER}
DEPOT=/build/depots/net-snmp-${VER}
PSF=/build/src/net-snmp.psf
P="$STAGE/opt/net-snmp"
T=/build/tmp/net-snmp-check.$$
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar
KEEP="snmpget snmpgetnext snmpwalk snmpbulkwalk snmpset snmptable snmptranslate snmptrap"

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
if [ ! -x /opt/perl/bin/perl ]; then
  echo "REFUSE: no /opt/perl/bin/perl. The smoke test's agent is a perl script."
  exit 1
fi
# The staged OpenSSL when there is one, else the installed one.
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
if [ ! -f "$SSL/lib/pa1.1/libcrypto.a" ] || [ ! -f "$SSL/include/openssl/evp.h" ]; then
  echo "REFUSE: no libcrypto.a and headers of recipes/openssl in /build/pkg/openssl-3.5.10 or /opt/openssl"
  exit 1
fi
# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and the package is compiled so that all its printf calls go there.
C99=/build/stage/net-snmp-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# The OpenSSL archives alone in a directory of links, so that ld cannot take
# a shared library of that name, and the <sys/select.h> 11.11 lacks.
K=/build/stage/net-snmp-compat
mkdir -p "$K/ssl/lib" "$K/include/sys"
for a in libcrypto.a libssl.a; do
  [ ! -h "$K/ssl/lib/$a" ] || rm -f "${K:?}/ssl/lib/$a"
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
[ ! -h "$K/ssl/include" ] || rm -f "${K:?}/ssl/include"
ln -s "$SSL/include" "$K/ssl/include"
cat > "$K/include/sys/select.h" << 'EOF'
/* HP-UX 11.11 has no <sys/select.h>: select() and fd_set are in these. */
#include <sys/types.h>
#include <sys/time.h>
EOF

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
"$GTAR" -C /build/src -xzf /sd/xfer/src/net-snmp-${VER}.tar.gz
cd "$SRC"

CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -I$K/include" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/net-snmp --with-defaults --disable-agent --disable-shared --disable-ipv6 \
  --disable-embedded-perl --without-perl-modules --without-python-modules --disable-scripts \
  --with-openssl="$K/ssl" --enable-blumenthal-aes --with-default-snmp-version=3 \
  --with-persistent-directory=/var/opt/net-snmp --with-logfile=/var/adm/snmptrapd.log \
  --with-sys-contact=root --with-sys-location=unknown > configure.out 2>&1 || { tail -n 30 configure.out; exit 1; }
H=include/net-snmp/net-snmp-config.h
grep '^#define NETSNMP_FD_MASK_TYPE long$' "$H" > /dev/null
grep '^#define NETSNMP_USE_OPENSSL 1$' "$H" > /dev/null
grep '^#define HAVE_AES 1$' "$H" > /dev/null
grep '^#define HAVE_EVP_SHA384 1$' "$H" > /dev/null
grep '^#define NETSNMP_DRAFT_BLUMENTHAL_AES_04 1$' "$H" > /dev/null
/opt/gmake/bin/make -j1 > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
eq "$(grep -c 'implicit declaration' make.out || true)" "0" "functions used without a declaration"

mkdir -p "$P/bin" "$P/sbin" "$P/etc/snmp" "$P/share/snmp/mibs" "$P/share/doc/net-snmp" \
  "$P/share/man/man1" "$P/share/man/man5" "$P/share/man/man8"
for p in $KEEP; do
  cp "apps/$p" "$P/bin/$p"
  chmod 755 "$P/bin/$p"
done
# snmpinform is snmptrap under another name: the program looks at the name
# it was started with.
ln -s snmptrap "$P/bin/snmpinform"
cp apps/snmptrapd "$P/sbin/snmptrapd"
chmod 755 "$P/sbin/snmptrapd"
cp mibs/*.txt "$P/share/snmp/mibs/"
chmod 644 "$P"/share/snmp/mibs/*.txt
eq "$(ls "$P/share/snmp/mibs" | wc -l | tr -d ' ')" "78" "MIB files"
for p in $KEEP snmpcmd; do
  cp "man/$p.1" "$P/share/man/man1/$p.1"
done
# man/snmpinform.1 is one line, ".so man1/snmptrap.1".
cp man/snmptrap.1 "$P/share/man/man1/snmpinform.1"
for m in snmp.conf snmp_config snmptrapd.conf variables; do
  cp "man/$m.5" "$P/share/man/man5/$m.5"
done
cp man/snmptrapd.8 "$P/share/man/man8/snmptrapd.8"
chmod 644 "$P"/share/man/man1/* "$P"/share/man/man5/* "$P"/share/man/man8/*
cp COPYING README NEWS README.snmpv3 "$P/share/doc/net-snmp/"
chmod 644 "$P"/share/doc/net-snmp/*
cat > "$P/etc/snmp/README" << 'EOF'
The net-snmp tools read snmp.conf from this directory, and snmptrapd reads
snmptrapd.conf (manuals snmp.conf(5), snmp_config(5), snmptrapd.conf(5)).
The depot installs neither file. A user's own settings go in
$HOME/.snmp/snmp.conf.
Persistent data (SNMPv3 engine boots, the users snmptrapd was given with
createUser) is written to /var/opt/net-snmp.
EOF
chmod 644 "$P/etc/snmp/README"

# Smoke test from the staged tree. Every tool is started with a home, a
# configuration path and a persistent directory in the scratch directory, and
# with the staged MIB files: /opt/net-snmp does not exist yet.
mkdir -p "$T/conf" "$T/persist"
cd "$T"
ulimit -c 0
snmp() {
  prog=$1
  shift
  HOME="$T" SNMPCONFPATH="$T/conf" SNMP_PERSISTENT_DIR="$T/persist" MIBDIRS="$P/share/snmp/mibs" "$P/bin/$prog" "$@"
}
eq "$(snmp snmpget -V 2>&1)" "NET-SNMP version: $VER" "snmpget -V"
for x in $KEEP; do
  eq "$(/usr/ccs/bin/odump -sllibloadlist "$P/bin/$x" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld|libm|libelf)\.2$')" "0" "other libraries in the load list of $x"
done
eq "$(/usr/ccs/bin/odump -sllibloadlist "$P/sbin/snmptrapd" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc\.2|libdld\.2|libm\.2|libelf\.2|libnm\.sl)$')" "0" "other libraries in the load list of snmptrapd"
# The SHA-2 and AES types come from OpenSSL.
snmp snmpget -H > help.out 2>&1 || true
eq "$(grep -c 'defAuthType  *MD5|SHA|SHA-512|SHA-384|SHA-256|SHA-224' help.out)" "1" "the authentication types in snmpget -H"
eq "$(grep -c 'defPrivType  *DES|AES|AES-128|AES-192|AES-256' help.out)" "1" "the privacy types in snmpget -H"
# The paths of the installed depot are in the programs. strings -a can print
# a chance byte in front of a string (README), so nothing is anchored on the
# left.
for s in '/opt/net-snmp/share/snmp/mibs$' '/opt/net-snmp/etc/snmp$' '/var/opt/net-snmp$'; do
  [ "$(strings -a "$P/bin/snmpget" | grep -c "$s")" -ge 1 ] ||
    { echo "SMOKE FAIL: the path $s is not in snmpget"; exit 1; }
done

# Names and numbers from the MIB files.
eq "$(snmp snmptranslate -On SNMPv2-MIB::sysDescr.0)" ".1.3.6.1.2.1.1.1.0" "snmptranslate of a name"
eq "$(snmp snmptranslate .1.3.6.1.2.1.2.2.1.8)" "IF-MIB::ifOperStatus" "snmptranslate of a number"
eq "$(snmp snmptranslate -Td IF-MIB::ifOperStatus | grep -c 'lowerLayerDown(7)')" "1" "the values of ifOperStatus in snmptranslate -Td"
rc=0
snmp snmptranslate NO-SUCH-MIB::nothing > /dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] || { echo "SMOKE FAIL: snmptranslate of a name no MIB file has exited 0"; exit 1; }

# The stand-in agent, on a port of 127.0.0.1 that the system picks.
/opt/perl/bin/perl /sd/xfer/recipes/net-snmp-agent.pl "$T/port" > agent.log 2>&1 &
A=$!
BG=$A
i=0
while [ ! -s port ] && [ $i -lt 20 ]; do
  sleep 1
  i=$((i + 1))
done
[ -s port ] || { echo "SMOKE FAIL: the agent wrote no port file:"; cat agent.log; exit 1; }
APORT=$(cat port)
O="-v 2c -c public -r 0 -t 5 127.0.0.1:$APORT"
eq "$(snmp snmpget $O SNMPv2-MIB::sysDescr.0)" "SNMPv2-MIB::sysDescr.0 = STRING: test agent" "snmpget"
eq "$(snmp snmpget -On $O .1.3.6.1.2.1.1.5.0 .1.3.6.1.2.1.31.1.1.1.6.1 | tr '\n' '|')" \
  ".1.3.6.1.2.1.1.5.0 = STRING: hpux.example|.1.3.6.1.2.1.31.1.1.1.6.1 = Counter64: 5000000000|" "two objects in one request, one a Counter64 above 2^32"
eq "$(snmp snmpgetnext $O SNMPv2-MIB::sysDescr.0)" "SNMPv2-MIB::sysUpTime.0 = Timeticks: (12345) 0:02:03.45" "snmpgetnext"
eq "$(snmp snmpwalk -On $O .1.3.6.1.2.1.1 | tr '\n' '|')" \
  ".1.3.6.1.2.1.1.1.0 = STRING: test agent|.1.3.6.1.2.1.1.3.0 = Timeticks: (12345) 0:02:03.45|.1.3.6.1.2.1.1.5.0 = STRING: hpux.example|" "snmpwalk of the system group"
# Ten objects, and the line that says the agent has no more.
eq "$(snmp snmpwalk $O .1.3 | wc -l | tr -d ' ')" "11" "lines of a walk of the whole agent"
eq "$(snmp snmpbulkwalk -Cr5 $O IF-MIB::ifTable | tr '\n' '|')" \
  "IF-MIB::ifIndex.1 = INTEGER: 1|IF-MIB::ifIndex.2 = INTEGER: 2|IF-MIB::ifDescr.1 = STRING: lo0|IF-MIB::ifDescr.2 = STRING: lan0|IF-MIB::ifOperStatus.1 = INTEGER: up(1)|IF-MIB::ifOperStatus.2 = INTEGER: down(2)|" "snmpbulkwalk of ifTable"
[ "$(grep -c '^GETBULK ' agent.log)" -ge 1 ] || { echo "SMOKE FAIL: snmpbulkwalk sent no GETBULK request"; exit 1; }
# The agent has three of the 22 columns: the others print as "?".
snmp snmptable -Cf '|' $O IF-MIB::ifTable > table.out
eq "$(sed -n 3,5p table.out | cut -d'|' -f1,2,8 | tr '\n' ' ')" "ifIndex|ifDescr|ifOperStatus 1|lo0|up 2|lan0|down " "snmptable of ifTable"
eq "$(snmp snmpset $O SNMPv2-MIB::sysName.0 s new.example)" "SNMPv2-MIB::sysName.0 = STRING: new.example" "snmpset"
eq "$(snmp snmpget -Oqv $O SNMPv2-MIB::sysName.0)" "new.example" "the value after snmpset"
eq "$(snmp snmpget -On $O .1.3.6.1.2.1.1.9.0)" ".1.3.6.1.2.1.1.9.0 = No Such Object available on this agent at this OID" "an object the agent does not have"
# The agent does not answer another community: one request, a timeout, exit 1.
rc=0
out=$(snmp snmpget -v 2c -c wrong -r 0 -t 2 "127.0.0.1:$APORT" SNMPv2-MIB::sysDescr.0 2>&1) || rc=$?
eq "$rc|$out" "1|Timeout: No Response from 127.0.0.1:$APORT." "snmpget with the wrong community"
eq "$(grep -c '^IGNORED GET version=1 community=wrong$' agent.log)" "1" "requests the agent did not answer"
kill $A
wait $A || true
BG=

# snmptrapd on a port of 127.0.0.1, with a community and two SNMPv3 users.
# -C: it reads this file and no other.
cat > conf/snmptrapd.conf << 'EOF'
authCommunity log public
createUser -e 0x8000000001020304 trapuser SHA "authpass1234" AES "privpass1234"
authUser log trapuser priv
createUser informuser SHA-256 "authpass5678" AES "privpass5678"
authUser log informuser priv
EOF
DPORT=$((24000 + $$ % 20000))
HOME="$T" SNMPCONFPATH="$T/conf" SNMP_PERSISTENT_DIR="$T/persist" MIBDIRS="$P/share/snmp/mibs" \
  "$P/sbin/snmptrapd" -f -Lo -C -c "$T/conf/snmptrapd.conf" -p "$T/trapd.pid" "udp:127.0.0.1:$DPORT" > trapd.out 2>&1 &
D=$!
BG=$D
i=0
while [ ! -s trapd.pid ] && [ $i -lt 60 ]; do
  sleep 1
  i=$((i + 1))
done
[ -s trapd.pid ] || { echo "SMOKE FAIL: snmptrapd wrote no pid file:"; cat trapd.out; exit 1; }
eq "$(cat trapd.pid)" "$D" "the pid file of snmptrapd"
sleep 1
N=1.3.6.1.4.1.8072.2.3.0.1
R=1.3.6.1.4.1.8072.2.3.2.1
snmp snmptrap -v 2c -c public "127.0.0.1:$DPORT" '' $N $R i 123456
# An inform is acknowledged: snmpinform exits 0 only when the answer came.
snmp snmpinform -v 2c -c public -r 0 -t 5 "127.0.0.1:$DPORT" '' $N $R i 234567
rc=0
out=$(snmp snmpinform -v 2c -c wrong -r 0 -t 2 "127.0.0.1:$DPORT" '' $N $R i 99 2>&1) || rc=$?
eq "$rc|$out" "1|snmpinform: Timeout" "snmpinform with a community snmptrapd was not given"
snmp snmptrap -v 3 -e 0x8000000001020304 -u trapuser -a SHA -A authpass1234 -x AES -X privpass1234 -l authPriv \
  "127.0.0.1:$DPORT" '' $N $R i 345678
snmp snmpinform -v 3 -u informuser -a SHA-256 -A authpass5678 -x AES -X privpass5678 -l authPriv -r 0 -t 5 \
  "127.0.0.1:$DPORT" '' $N $R i 456789
rc=0
out=$(snmp snmpinform -v 3 -u informuser -a SHA-256 -A wrongpass999 -x AES -X privpass5678 -l authPriv -r 0 -t 2 \
  "127.0.0.1:$DPORT" '' $N $R i 77 2>&1) || rc=$?
eq "$rc|$out" "1|snmpinform: Authentication failure (incorrect password, community or key)" "snmpinform with a wrong password"
sleep 1
kill $D
rc=0
wait $D || rc=$?
BG=
eq "$rc" "0" "exit status of snmptrapd after TERM"
for v in 123456 234567 345678 456789; do
  eq "$(grep -c "enterprises.8072.2.3.2.1 = INTEGER: $v" trapd.out)" "1" "the notification with the value $v in the log of snmptrapd"
done
eq "$(grep -c -E '= INTEGER: (99|77)([^0-9]|$)' trapd.out || true)" "0" "refused notifications in the log of snmptrapd"
eq "$(grep -c 'Authentication failed for informuser' trapd.out)" "1" "the failed authentication in the log of snmptrapd"

# The manuals through the pipeline HP's man uses.
for m in $KEEP snmpinform snmpcmd; do
  tbl -TX "$P/share/man/man1/$m.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $m.1"
  [ "$(wc -l < man.txt | tr -d ' ')" -ge 20 ] || { echo "SMOKE FAIL: $m.1 formats to fewer than 20 lines"; exit 1; }
done
for m in man5/snmp.conf.5 man5/snmp_config.5 man5/snmptrapd.conf.5 man5/variables.5 man8/snmptrapd.8; do
  tbl -TX "$P/share/man/$m" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $m"
  [ "$(wc -l < man.txt | tr -d ' ')" -ge 20 ] || { echo "SMOKE FAIL: $m formats to fewer than 20 lines"; exit 1; }
done

for f in help.out port agent.log table.out trapd.out trapd.pid man.err man.txt conf/snmptrapd.conf \
  persist/snmpapp.conf persist/snmptrapd.conf; do
  rm -f "${T:?}/$f"
done
rmdir "$T/conf" "$T/persist"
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

cp /sd/xfer/recipes/net-snmp.psf "$PSF"
for cs in net-snmp.configure net-snmp.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/net-snmp-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
# The link snmpinform -> snmptrap as the depot holds it.
/usr/sbin/swlist -d -l file -a type -s "$DEPOT" | grep 'snmpinform' || true
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/net-snmp-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/net-snmp-build.status
trap - EXIT

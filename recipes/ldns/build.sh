#!/bin/sh
# Build ldns 1.9.2 for its programs: drill, which asks a name server a
# question and prints the whole answer the way dig does, and seven tools for
# zone files and DNSSEC. 11.11 has nslookup and nothing else.
#
# The programs are linked with libldns.a and the libcrypto.a that
# recipes/openssl staged, and load only the libc. That costs 6.5 MB a
# program, so the depot carries eight of the 27 that ldns builds (KEEP,
# below) and neither the library nor its headers and 470 manual pages.
#
# What 11.11 needed:
# - strtoull(). The libc has none; it has __strtoull(), which the strtoumax()
#   of <inttypes.h> calls. The link stopped at "Unsatisfied symbols:
#   strtoull". The header every file is compiled with declares __strtoull()
#   itself: with <inttypes.h> in it configure's checks for functions fail
#   (README, Forced headers) and it asked for a replacement calloc().
# - keygen-random.patch. ldns-keygen opens /dev/random and stops when there
#   is none. OpenSSL seeds itself from prngd on this host, and the library's
#   own ldns_init_random() already returns at once in that case; the patch
#   lets ldns-keygen get that far.
# - The OpenSSL archives alone in a directory of links, so that ld cannot
#   take libcrypto.sl.
# Every start of drill takes a seed for OpenSSL from prngd, as curl does
# (README, Entropy). No trust anchor is in the depot: "drill -S" and
# "drill -T" need one given with -k, or in /opt/ldns/etc/root.key.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command. The name servers of the smoke test are stopped.
BG=
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ldns-build.status; [ -z "$BG" ] || kill $BG 2> /dev/null || true' EXIT
VER=1.9.2
SRC=/build/src/ldns-${VER}
STAGE=/build/pkg/ldns-${VER}
DEPOT=/build/depots/ldns-${VER}
PSF=/build/src/ldns.psf
P="$STAGE/opt/ldns"
# The programs the depot gets, of the 27 the build tree has.
KEEP="drill ldns-read-zone ldns-compare-zones ldns-keygen ldns-signzone ldns-verify-zone ldns-key2ds ldns-nsec3-hash"
T=/build/tmp/ldns-check.$$
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The 11.11 printf does not know the C99 length modifiers. tools/hpuxc99.c
# does, and the package is compiled so that all its printf calls go there.
C99=/build/stage/ldns-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"

# The staged OpenSSL when there is one, else the installed one.
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
if [ ! -f "$SSL/lib/pa1.1/libcrypto.a" ] || [ ! -f "$SSL/include/openssl/evp.h" ]; then
  echo "REFUSE: no libcrypto.a and headers of recipes/openssl in /build/pkg/openssl-3.5.10 or /opt/openssl"
  exit 1
fi
K=/build/stage/ldns-compat
mkdir -p "$K/ssl/lib"
for a in libcrypto.a libssl.a; do
  [ ! -h "$K/ssl/lib/$a" ] || rm -f "${K:?}/ssl/lib/$a"
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
[ ! -h "$K/ssl/include" ] || rm -f "${K:?}/ssl/include"
ln -s "$SSL/include" "$K/ssl/include"
cat > "$K/ldns-hpux.h" << 'EOF'
/* HP-UX 11.11 has no strtoull() or strtoll(). The libc has __strtoull() and
 * __strtoll(), which the strtoumax() and strtoimax() of <inttypes.h> call.
 * That header is not included here: it brings in <stdlib.h>, and configure's
 * checks for functions then fail. */
extern unsigned long long __strtoull(const char *, char **, int);
extern long long __strtoll(const char *, char **, int);
#define strtoull(s, e, b) __strtoull(s, e, b)
#define strtoll(s, e, b) __strtoll(s, e, b)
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/ldns-${VER}.tar.gz
cd "$SRC"

/usr/bin/patch -p0 < /sd/xfer/recipes/ldns-keygen-random.patch
[ ! -f examples/ldns-keygen.c.rej ]
grep 'is prngd running' examples/ldns-keygen.c > /dev/null

CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -include $K/ldns-hpux.h" \
  LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/ldns --disable-shared --with-drill --with-examples \
  --with-ssl="$K/ssl" --with-trust-anchor=/opt/ldns/etc/root.key \
  --without-pyldns --without-p5-dns-ldns --disable-gost
grep '^#define HAVE_SSL ' ldns/config.h > /dev/null
grep '^#define USE_ED25519 1' ldns/config.h > /dev/null
grep '^#define USE_ECDSA 1' ldns/config.h > /dev/null
# The functions configure replaces are the four the libc does not have. A
# fifth means a header got in the way of its checks.
eq "$(sed -n 's/^LIBOBJS[	 ]*=[	 ]*//p' Makefile | tr -s ' ' '\n' | grep -c .)" "4" "functions configure replaces"
/opt/gmake/bin/make -j1 > make.out 2>&1 || { tail -n 30 make.out; exit 1; }
eq "$(grep -c 'implicit declaration' make.out)" "0" "functions used without a declaration"

# "make install" is not run: it writes all 27 programs, 160 MB. With
# --disable-shared the programs in the build tree are the finished ones.
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/ldns" "$P/etc"
for p in $KEEP; do
  d=examples
  [ "$p" != drill ] || d=drill
  cp "$d/$p" "$P/bin/$p"
  chmod 755 "$P/bin/$p"
  cp "$d/$p.1" "$P/share/man/man1/$p.1"
  chmod 644 "$P/share/man/man1/$p.1"
done
cp LICENSE README Changelog "$P/share/doc/ldns/"
chmod 644 "$P"/share/doc/ldns/*
cat > "$P/etc/README" << 'EOF'
drill -S and drill -T follow DNSSEC signatures from the root down. They need
the root zone's key, a DNSKEY or DS record in a file: given with -k, or as
/opt/ldns/etc/root.key. The depot does not carry one, because the key
changes. IANA publishes it at https://data.iana.org/root-anchors/ and
"drill -D DNSKEY ." prints what the root servers answer today.
EOF
chmod 644 "$P/etc/README"

# Smoke test from the staged tree. The name servers are the two that ldns
# builds as examples, run from the build tree on 127.0.0.1; nothing leaves
# the host.
B="$P/bin"
mkdir -p "$T"
cd "$T"
ulimit -c 0
eq "$("$B/drill" -v | head -1)" "$B/drill version $VER (ldns version $VER)" "drill -v"
for p in $KEEP; do
  eq "$(/usr/ccs/bin/odump -sllibloadlist "$B/$p" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" "other libraries in the load list of $p"
done

cat > example.zone << 'EOF'
$ORIGIN example.test.
$TTL 3600
@	IN	SOA	ns1.example.test. hostmaster.example.test. 2026122401 7200 3600 1209600 3600
@	IN	NS	ns1.example.test.
@	IN	MX	10 mail.example.test.
ns1	IN	A	192.0.2.53
www	IN	A	192.0.2.80
www	IN	AAAA	2001:db8::80
mail	IN	A	192.0.2.25
alias	IN	CNAME	www.example.test.
text	IN	TXT	"hello from HP-UX 11.11"
_sip._tcp	IN	SRV	10 60 5060 www.example.test.
EOF
cat > zone.want << 'EOF'
example.test. 3600 IN SOA ns1.example.test. hostmaster.example.test. 2026122401 7200 3600 1209600 3600
example.test. 3600 IN NS ns1.example.test.
example.test. 3600 IN MX 10 mail.example.test.
ns1.example.test. 3600 IN A 192.0.2.53
www.example.test. 3600 IN A 192.0.2.80
www.example.test. 3600 IN AAAA 2001:db8::80
mail.example.test. 3600 IN A 192.0.2.25
alias.example.test. 3600 IN CNAME www.example.test.
text.example.test. 3600 IN TXT "hello from HP-UX 11.11"
_sip._tcp.example.test. 3600 IN SRV 10 60 5060 www.example.test.
EOF
"$B/ldns-read-zone" example.zone | tr -s '\t' ' ' > zone.out
if ! cmp zone.out zone.want; then
  echo "SMOKE FAIL: ldns-read-zone printed:"
  cat zone.out
  exit 1
fi

# Published answers. The NSEC3 hashes are the ones of RFC 5155, appendix A
# (SHA-1, 12 iterations, salt aabbccdd).
eq "$("$B/ldns-nsec3-hash" -t 12 -s aabbccdd example)" "0p9mhaveqvm6t7vbl5lop2u3t2rp3tom." "NSEC3 hash of example"
eq "$("$B/ldns-nsec3-hash" -t 12 -s aabbccdd a.example)" "35mthgpgcu1qg68fab165klnsnk3dpvl." "NSEC3 hash of a.example"
eq "$("$B/ldns-nsec3-hash" -t 12 -s aabbccdd ns1.example)" "2t7b4g4vsa5smi47k61mv5bv1a22bojr." "NSEC3 hash of ns1.example"
eq "$("$B/ldns-nsec3-hash" -t 12 -s aabbccdd '*.w.example')" "r53bq7cc2uvmubfu5ocmm6pers9tk9en." "NSEC3 hash of *.w.example"
# The root zone's key of 2017, and the key tag and SHA-256 digest that IANA
# published for it. Here it is a test vector, not a trust anchor.
cat > root.key << 'EOF'
. 172800 IN DNSKEY 257 3 8 AwEAAaz/tAm8yTn4Mfeh5eyI96WSVexTBAvkMgJzkKTOiW1vkIbzxeF3+/4RgWOq7HrxRixHlFlExOLAJr5emLvN7SWXgnLh4+B5xQlNVz8Og8kvArMtNROxVQuCaSnIDdD5LKyWbRd2n9WGe2R8PzgCmr3EgVLrjyBxWezF0jLHwVN8efS3rCj/EWgvIWgb9tarpVUDK/b58Da+sqqls3eNbuv7pr+eoZG+SrDK6nWeL3c6H5Apxz7LjVc1uTIdsIXxuOLYA4/ilBmSVIzuDWfdRUfhHdY6+cn8HFRm+2hM8AnXGXws9555KrUB5qihylGa8subX2Nn6UwNR1AkUTV74bU=
EOF
eq "$("$B/ldns-key2ds" -n -2 root.key | tr -s '\t' ' ')" ". 172800 IN DS 20326 8 2 e06d44b80b8f1d39a95c0b0d7c65d08458e880409bbc683457104237c7f8ec8d" "the DS record of the root key of 2017"

# drill against ldnsd, which answers from the zone file over UDP. The port
# is taken from the process number; a second one is tried when it is in use.
ask() {
  "$B/drill" -p "$PORT" @127.0.0.1 "$@" > q.out 2>&1 || return 1
  grep 'rcode: NOERROR' q.out > /dev/null || return 1
}
# The same, and the end of the test when there is no answer.
q() {
  if ! ask "$@"; then
    echo "SMOKE FAIL: drill $*: no answer with rcode NOERROR:"
    cat q.out
    exit 1
  fi
}
ok=
for PORT in $((20000 + $$ % 20000)) $((40000 + $$ % 20000)); do
  "$SRC/examples/ldnsd" 127.0.0.1 "$PORT" example.test. example.zone > ldnsd.out 2>&1 &
  BG=$!
  i=0
  while [ $i -lt 10 ]; do
    if ask www.example.test A; then
      ok=1
      break
    fi
    sleep 1
    i=$((i + 1))
  done
  [ -z "$ok" ] || break
  kill $BG 2> /dev/null || true
  BG=
done
eq "$ok" "1" "an answer from ldnsd on 127.0.0.1"
eq "$(grep '^;; flags' q.out | tr -s ' ')" ";; flags: qr aa ; QUERY: 1, ANSWER: 1, AUTHORITY: 0, ADDITIONAL: 0 " "the header of the answer"
eq "$(grep '^www' q.out | tr -s '\t' ' ')" "www.example.test. 3600 IN A 192.0.2.80" "the A record"
eq "$(grep -c '^;; SERVER: 127.0.0.1$' q.out)" "1" "the server line"
q www.example.test AAAA
eq "$(grep '^www' q.out | tr -s '\t' ' ')" "www.example.test. 3600 IN AAAA 2001:db8::80" "the AAAA record"
q example.test MX
eq "$(grep '^example' q.out | tr -s '\t' ' ')" "example.test. 3600 IN MX 10 mail.example.test." "the MX record"
q text.example.test TXT
eq "$(grep '^text' q.out | tr -s '\t' ' ')" 'text.example.test. 3600 IN TXT "hello from HP-UX 11.11"' "the TXT record"
q _sip._tcp.example.test SRV
eq "$(grep '^_sip' q.out | tr -s '\t' ' ')" "_sip._tcp.example.test. 3600 IN SRV 10 60 5060 www.example.test." "the SRV record"
kill $BG
wait $BG 2> /dev/null || true
BG=
# The server is gone: drill says so and exits 1.
rc=0
"$B/drill" -p "$PORT" @127.0.0.1 www.example.test A > q.out 2>&1 || rc=$?
eq "$rc|$(cat q.out)" "1|Error: error sending query: Could not send or receive, because of network error" "drill with no server on the port"

# The same question over UDP and over TCP, to ldns-testns.
cat > testns.data << 'EOF'
$ORIGIN example.test.
$TTL 3600
ENTRY_BEGIN
MATCH opcode qtype qname
ADJUST copy_id
REPLY QR AA NOERROR
SECTION QUESTION
tcp.example.test. IN A
SECTION ANSWER
tcp.example.test. IN A 192.0.2.99
ENTRY_END
EOF
ok=
for PORT in $((20001 + $$ % 20000)) $((40001 + $$ % 20000)); do
  "$SRC/examples/ldns-testns" -l 127.0.0.1 -p "$PORT" testns.data > testns.out 2>&1 &
  BG=$!
  i=0
  while [ $i -lt 10 ]; do
    if ask tcp.example.test A; then
      ok=1
      break
    fi
    sleep 1
    i=$((i + 1))
  done
  [ -z "$ok" ] || break
  kill $BG 2> /dev/null || true
  BG=
done
eq "$ok" "1" "an answer from ldns-testns over UDP"
eq "$(grep '^tcp' q.out | tr -s '\t' ' ')" "tcp.example.test. 3600 IN A 192.0.2.99" "the answer over UDP"
q -t tcp.example.test A
eq "$(grep '^tcp' q.out | tr -s '\t' ' ')" "tcp.example.test. 3600 IN A 192.0.2.99" "the answer over TCP"
kill $BG
wait $BG 2> /dev/null || true
BG=

# DNSSEC. Two keys are made (Ed25519 to sign the zone, ECDSA P-256 to sign
# the keys), the zone is signed with NSEC and with NSEC3, and both verify.
# The NSEC3 zone has one record more: _tcp.example.test is a name with no
# record of its own.
# Each start takes a seed from prngd.
Z=$("$B/ldns-keygen" -a ED25519 example.test)
KS=$("$B/ldns-keygen" -a ECDSAP256SHA256 -k example.test)
eq "$(echo "$Z" | sed 's/[0-9]*$//')" "Kexample.test.+015+" "the name of the Ed25519 key"
eq "$(echo "$KS" | sed 's/[0-9]*$//')" "Kexample.test.+013+" "the name of the ECDSA key"
for f in "$Z.key" "$Z.private" "$KS.key" "$KS.private" "$KS.ds"; do
  [ -s "$f" ]
done
eq "$(tr -s '\t' ' ' < "$KS.key" | cut -d' ' -f1-6)" "example.test. IN DNSKEY 257 3 13" "the ECDSA key record"
"$B/ldns-signzone" example.zone "$Z" "$KS"
eq "$("$B/ldns-read-zone" example.zone.signed | tr -s '\t' ' ' | cut -d' ' -f4 | sort | uniq -c | tr -s ' ' | tr '\n' '|')" \
  " 3 A| 1 AAAA| 1 CNAME| 2 DNSKEY| 1 MX| 1 NS| 7 NSEC| 18 RRSIG| 1 SOA| 1 SRV| 1 TXT|" "records in the signed zone, by type"
eq "$("$B/ldns-verify-zone" example.zone.signed)" "Zone is verified and complete" "ldns-verify-zone"
# One address changed in the signed zone: the signature over it is bogus.
sed 's/192\.0\.2\.80/192.0.2.81/' example.zone.signed > tampered.signed
rc=0
"$B/ldns-verify-zone" tampered.signed > verify.out 2>&1 || rc=$?
eq "$rc" "35" "exit status for a zone with a changed record"
eq "$(tr -s '\t' ' ' < verify.out | tr '\n' '|')" "Error: Bogus DNSSEC signature for www.example.test. A|There were errors in the zone|" "what ldns-verify-zone says about it"
"$B/ldns-signzone" -n -s abcd -t 5 -f nsec3.signed example.zone "$Z" "$KS"
eq "$("$B/ldns-read-zone" nsec3.signed | tr -s '\t' ' ' | cut -d' ' -f4 | grep -c '^NSEC3$')" "8" "NSEC3 records in the zone signed with -n"
eq "$("$B/ldns-verify-zone" nsec3.signed)" "Zone is verified and complete" "ldns-verify-zone of the NSEC3 zone"
# The DS record ldns-keygen wrote is the one ldns-key2ds computes. key2ds
# prints a TTL of 3600 and the file of keygen has none.
eq "$("$B/ldns-key2ds" -n -2 "$KS.key" | tr -s '\t' ' ' | sed 's/^example\.test\. 3600 IN /example.test. IN /')" "$(tr -s '\t' ' ' < "$KS.ds")" "the DS record of the new key"

sed 's/192\.0\.2\.25/192.0.2.26/' example.zone > changed.zone
eq "$("$B/ldns-compare-zones" -a example.zone changed.zone | tr -s '\t' ' ' | tr '\n' '|')" \
  "~-mail.example.test. 3600 IN A 192.0.2.25|~+mail.example.test. 3600 IN A 192.0.2.26| +0 -0 ~1|" "ldns-compare-zones"

# The manuals through the pipeline HP's man uses.
for p in $KEEP; do
  tbl -TX "$P/share/man/man1/$p.1" 2> man.err | neqn 2>> man.err | nroff -man 2>> man.err | col -bx > man.txt
  eq "$(wc -l < man.err | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $p.1"
  grep -E -i 'ldns|drill' man.txt > /dev/null
done

for f in example.zone zone.want zone.out root.key q.out ldnsd.out testns.data testns.out \
    "$Z.key" "$Z.private" "$KS.key" "$KS.private" "$KS.ds" example.zone.signed \
    tampered.signed verify.out nsec3.signed changed.zone man.err man.txt; do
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
# Every printf call of the package goes to hpuxc99.c, and no pread or pwrite
# with a 64-bit offset may be left in the depot.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
sh /sd/xfer/tools/depot-pread.sh "$P"

cp /sd/xfer/recipes/ldns.psf "$PSF"
for cs in ldns.configure ldns.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ldns-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/ldns-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ldns-build.status
trap - EXIT

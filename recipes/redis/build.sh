#!/usr/bin/sh
# Redis 8.12.2, a store of keys and values in memory that programs reach over the network,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1087 of docs/NEXT-100.md.
#
# Source: https://download.redis.io/releases/redis-8.12.2.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# OpenSSL 3.5 is linked in. The memory allocator is that of HP-UX. Multipliers of
# 64 bits become volatile, else GCC takes minutes for each of them. HP-UX has no
# flock(): as on Solaris, two nodes of a cluster that share one file of settings
# are not told. HP-UX has no /dev/urandom, and Redis would have made its passwords
# (ACL GENPASS) and ids from the clock: they come from prngd, and without it Redis
# does not start. The makefiles clean up with rm -rf; the recipe turns that into
# rm -f. Nothing is started at boot. The package's test suite needs Tcl and deletes
# directories, it is not run; a server on 127.0.0.1 is tried here.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/redis-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=8.12.2
TARSUM=4e8d8d5d9922eff2357a1c091bf1dc88438c3cded5dd1a826b38d0a8dd667c00
TARBALL=/sd/xfer/src/redis-8.12.2.tar.gz
SRC=/build/src/redis-8.12.2
STAGE=/build/pkg/redis-${VER}
DEPOT=/build/depots/redis-${VER}
PSF=/build/src/redis.psf
PREFIX=/opt/redis
P="$STAGE$PREFIX"
X="$P/bin/redis"
DOC="$P/share/doc/redis"
T=/build/tmp/redis-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/redis-hpuxlibc
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
  echo "ok: $3"
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted"
  exit 1
fi
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
umask 022
ulimit -c 0
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/redis.psf $R/redis.configure $R/redis.unconfigure $TOOLS/hpuxlibc.sh "$SSL/lib/pa1.1/libssl.a" /opt/gcc95/lib/libatomic.a $R/redis-seed.pl $R/redis-hpux-math.c $R/redis-hpux-math.h; do
  [ -f "$f" ] || { echo "REFUSE: no $f"; exit 1; }
done
# The archive is the one whose checksum was compared (sha256 above).
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL")
eq "$sum" "$TARSUM" "sha256 of the archive"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of gzip (README).
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
mkdir ssl sslroot
ln -s "$SSL/include" sslroot/include
ln -s ../ssl sslroot/lib
ln -s "$SSL/lib/pa1.1/libssl.a" ssl/libssl.a
ln -s "$SSL/lib/pa1.1/libcrypto.a" ssl/libcrypto.a
for f in src/Makefile src/modules/Makefile modules/Makefile deps/hiredis/Makefile deps/xxhash/Makefile; do
  sed -e 's/rm -rf /rm -f /' -e 's/\$(RM) -r /$(RM) /' $f > new.mk
  cat new.mk > $f
done
if grep -E 'rm -r|\(RM\) -r' src/Makefile src/modules/Makefile modules/Makefile deps/Makefile deps/*/Makefile deps/lua/src/Makefile | grep -v '^deps/jemalloc'; then echo "FAIL: a makefile that deletes trees"; exit 1; fi
for f in src/server.c src/cluster_legacy.c; do
  sed 's/^#if !defined(__sun)$/#if !defined(__sun) \&\& !defined(__hpux)/' $f > new.c
  eq "$(grep -c 'defined(__hpux)' new.c)" "1" "flock() left out of $f"
  cat new.c > $f
done
"$PERL" $R/redis-seed.pl src/util.c
sed 's/mkostemp(tmp_conffile, O_CLOEXEC)/mkstemp(tmp_conffile)/' src/config.c > new.c
eq "$(grep -c ' mkstemp(tmp_conffile)' new.c) $(grep -c mkostemp new.c || true)" "2 0" "mkostemp in src/config.c"
cat new.c > src/config.c
# random() has 31 bits here and RAND_MAX, 32767, is that of rand(): every node of a
# skip list was on the lowest level, and ZDIFFSTORE of 8000 members took 34 seconds.
sed 's/ZSKIPLIST_P\*RAND_MAX;/ZSKIPLIST_P*2147483647;/' src/t_zset.c > new.c
eq "$(grep -c 'ZSKIPLIST_P[*]2147483647;' new.c)" "1" "the levels of a skip list"
cat new.c > src/t_zset.c
slow() {
  f=$1
  shift
  cp $f new.c
  n=0
  : > new.h
  for k do
    n=$((n + 1))
    echo "static const volatile unsigned long long slow_$n = ${k}ULL;" >> new.h
    /opt/gsed/bin/sed -E "s/UINT64_C\($k\)|\b$k(ULL)?\b/slow_$n/g" new.c > new2.c
    cmp -s new.c new2.c && { echo "FAIL: no $k in $f"; exit 1; }
    mv new2.c new.c
  done
  cat new.h new.c > $f
}
slow src/zset_btree.c 6364136223846793005 0x9e3779b97f4a7c15 0x0101010101010101
slow src/memtest.c 2685821657736338717
sed 's/^#define \(MIX_PRIME_[1-6]\) \(0x[0-9A-F]*ULL\)$/static const volatile uint64_t \1 = \2;/' modules/vector-sets/mixer.h > new.h
eq "$(grep -c '^static const volatile uint64_t MIX_PRIME_[1-6] = 0x[0-9A-F]*ULL;$' new.h)" "6" "the multipliers of mixer.h"
cat new.h > modules/vector-sets/mixer.h
# HP-UX has no strerror_r(). Its strerror() is asked in one thread here.
sed 's/^\( *\)strerror_r(errorno, (char \*)(buf + len), sizeof(buf) - len);/\1snprintf(buf + len, sizeof(buf) - len, "%s", strerror(errorno));/' deps/hiredis/net.c > new.c
eq "$(grep -c 'snprintf(buf + len, sizeof(buf) - len, "%s", strerror(errorno));' new.c) $(grep -c strerror_r new.c || true)" "1 0" "strerror_r() in deps/hiredis/net.c"
cat new.c > deps/hiredis/net.c
sed 's/^\( *\)strerror_r(errno, c->errstr, sizeof(c->errstr));/\1snprintf(c->errstr, sizeof(c->errstr), "%s", strerror(errno));/' deps/hiredis/hiredis.c > new.c
eq "$(grep -c 'snprintf(c->errstr, sizeof(c->errstr), "%s", strerror(errno));' new.c) $(grep -c strerror_r new.c || true)" "1 0" "strerror_r() in deps/hiredis/hiredis.c"
cat new.c > deps/hiredis/hiredis.c
sed 's/^WARNINGS=-Wall -Wextra -Werror /WARNINGS=-Wall -Wextra /' deps/hiredis/Makefile > new.mk
eq "$(grep -c -e -Werror new.mk || true)" "0" "a warning does not stop hiredis"
cat new.mk > deps/hiredis/Makefile
slow src/mt19937-64.c 6364136223846793005 3935559000370003845 2862933555777941757
slow modules/vector-sets/hnsw.c 0xff51afd7ed558ccd 0xc4ceb9fe1a85ec53
sed 's/const uint64_t m = 0xc6a4a7935bd1e995;/const volatile uint64_t m = 0xc6a4a7935bd1e995;/' src/hyperloglog.c > new.c
eq "$(grep -c 'const volatile uint64_t m = 0x' new.c)" "1" "the multiplier of src/hyperloglog.c"
cat new.c > src/hyperloglog.c
sh $TOOLS/xxhash-slow.sh deps/xxhash/xxhash.h
# The version of a module's data type has 64 bits; read as a long it is 0 on a
# 32-bit machine that stores the high half first, and the server stops.
sed 's/long typemethods_version = ((long\*)typemethods_ptr)/uint64_t typemethods_version = ((uint64_t*)typemethods_ptr)/' src/module.c > new.c
eq "$(grep -c 'uint64_t typemethods_version = ((uint64_t\*)typemethods_ptr)\[0\];' new.c)" "1" "the version of a data type"
cat new.c > src/module.c
# HP's gettimeofday() does not fill in the time zone; tzset() sets timezone.
sed 's/^#if defined(__linux__) || defined(__sun)$/#if defined(__linux__) || defined(__sun) || defined(__hpux)/' src/util.c > new.c
eq "$(sed -n '/^long getTimeZone/,/^}/p' new.c | grep -c 'defined(__hpux)')" "1" "the time zone"
cat new.c > src/util.c
# GCC 9.5 for PA-RISC stores a constant 0 in an atomic variable of 64 bits as
# the status of the floating-point unit (tools/depot-fstd0.pl). The values go
# through an empty asm here, so that the compiler sees no constant.
"$PERL" -pi -e 's/atomic_store_explicit\(&var,value,/atomic_store_explicit(&var,opaque_value(value),/; print "#define opaque_value(v) ({ __auto_type v_ = (v); __asm__(\"\" : \"+r\" (v_)); v_; })\n" if /^#define redisAtomic _Atomic/' src/atomicvar.h
eq "$(grep -c 'opaque_value(value),' src/atomicvar.h) $(grep -c '^#define opaque_value' src/atomicvar.h)" "3 1" "atomic stores"
"$PERL" -pi -e 's/^(    index->(last_id|version) = )0;/$1zero64;/; print "static const volatile uint64_t zero64 = 0;\n" if /^HNSW \*hnsw_new\(/' modules/vector-sets/hnsw.c
eq "$(grep -c '= zero64;' modules/vector-sets/hnsw.c) $(grep -c 'uint64_t zero64 = 0;' modules/vector-sets/hnsw.c)" "2 1" "atomic stores of the sets of vectors"
"$PERL" -pi -e 's/^    server\.fsynced_reploff_pending = 0;/    atomicSet(server.fsynced_reploff_pending, 0);/' src/server.c
eq "$(grep -c '^    atomicSet(server.fsynced_reploff_pending, 0);' src/server.c)" "1" "an atomic store without the macro"
# The accept() of 11.11 says EAGAIN, which is not EWOULDBLOCK here.
for f in socket tls unix; do
  sed 's/if (errno != EWOULDBLOCK)/if (errno != EWOULDBLOCK \&\& errno != EAGAIN)/' src/$f.c > new.c
  eq "$(grep -c 'errno != EWOULDBLOCK && errno != EAGAIN)' new.c)" "1" "accept() in $f.c"
  cat new.c > src/$f.c
done
# hpux-math.c has what the libm of HP-UX lacks. The systems the makefile does
# not know get -ldl; dlopen() is in the libc here.
"$CC" -std=c99 -D_HPUX_SOURCE -O2 -Wall -fno-builtin -DTEST -o hpux-math-test $R/redis-hpux-math.c -lm
./hpux-math-test
"$CC" -std=c99 -D_HPUX_SOURCE -O2 -Wall -fno-builtin -c -o hpux-math.o $R/redis-hpux-math.c
sed "s|^FINAL_LIBS=-lm\$|FINAL_LIBS=-lm $SRC/hpux-math.o -L$L -lhpuxlibc -lpthread /opt/gcc95/lib/libatomic.a|; s|^\(.FINAL_LIBS+=\)-ldl -pthread -lrt\$|\1|" src/Makefile > new.mk
eq "$(grep -c '^FINAL_LIBS=-lm .*hpux-math.o -L.*libatomic.a$' new.mk)" "1" "the libraries of src/Makefile"
eq "$(grep -c -e "-ldl -pthread -lrt" new.mk || true)" "0" "no -ldl"
cat new.mk > src/Makefile
# Of Lua only the library: its two programs do not link here.
sed 's/^\(.*cd lua\/src && $(MAKE)\) all /\1 a /' deps/Makefile > new.mk
eq "$(grep -c 'cd lua/src && $(MAKE) a CFLAGS' new.mk)" "1" "Lua without its programs"
cat new.mk > deps/Makefile
# An error in deps stops the build where it happens, and not at the end.
sed 's/-(cd ..\/deps \&\& \$(MAKE) \$(DEPENDENCY_TARGETS)/(cd ..\/deps \&\& $(MAKE) $(DEPENDENCY_TARGETS)/' src/Makefile > new.mk
eq "$(grep -c '^.(cd ../deps && $(MAKE) $(DEPENDENCY_TARGETS)' new.mk)" "1" "errors in deps count"
cat new.mk > src/Makefile

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
cd src
: > make.out
run "$MAKE" V=1 MALLOC=libc OPT=-O2 WARN=-Wall DEBUG= DEBUG_FLAGS= CC="$CC" PKG_CONFIG=false PYTHON=/usr/bin/false BUILD_TLS=yes OPENSSL_PREFIX="$SRC/sslroot" LIBSSL_LIBS="$SRC/ssl/libssl.a" LIBCRYPTO_LIBS="$SRC/ssl/libcrypto.a -L$L -lhpuxlibc -lpthread /opt/gcc95/lib/libatomic.a" CFLAGS="$CPP -include $R/redis-hpux-math.h -I$SRC/sslroot/include -D_XOPEN_SOURCE_EXTENDED -D_REENTRANT -D_FILE_OFFSET_BITS=64 -D_LARGEFILE64_SOURCE -Dpread=pread64 -Dpwrite=pwrite64 -DUSE_ALIGNED_ACCESS -DFD_SETSIZE=16384 -DO_CLOEXEC=0 -DAF_LOCAL=AF_UNIX -DMAP_ANON=MAP_ANONYMOUS" redis-server redis-cli redis-benchmark
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$DOC"
cd "$SRC"
for f in redis-server redis-cli redis-benchmark; do cp src/$f "$P/bin/"; /usr/ccs/bin/strip "$P/bin/$f"; chmod 755 "$P/bin/$f"; done
for f in redis-sentinel redis-check-rdb redis-check-aof; do ln "$P/bin/redis-server" "$P/bin/$f"; done
cp LICENSE.txt "$DOC/"
chmod 644 "$DOC/LICENSE.txt"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
cp 00-RELEASENOTES "$DOC/"
chmod 644 "$DOC/00-RELEASENOTES"
cp redis.conf "$DOC/"
chmod 644 "$DOC/redis.conf"
cp sentinel.conf "$DOC/"
chmod 644 "$DOC/sentinel.conf"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$P/bin/redis-server" --version
W=$SRC/w
mkdir "$W"
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
cat > "$W/r.conf" << EOF
bind 127.0.0.1
port $port
dir $W
logfile $W/log
save 3600 1
appendonly no
io-threads 2
maxclients 100
enable-debug-command local
EOF
start() {
  "$PERL" -e '$p = fork; exec @ARGV if !$p; $SIG{ALRM} = $SIG{TERM} = sub { kill "KILL", $p }; alarm 200; 1 while waitpid($p, 0) == -1 && $!{EINTR}' "$P/bin/redis-server" "$W/r.conf" > "$W/out" 2>&1 &
  srv=$!
  n=0
  while [ "$(c ping 2> /dev/null)" != PONG ]; do
    n=$((n + 1))
    [ $n -lt 40 ] || { tail -n 20 "$W/log" "$W/out"; echo "SMOKE FAIL: no answer"; kill $srv; exit 1; }
    sleep 1
  done
}
c() { "$P/bin/redis-cli" -h 127.0.0.1 -p "$port" "$@"; }
start
c set a 'b c' > /dev/null
one=$(c acl genpass) two=$(c acl genpass)
[ ${#one} = 64 ] && [ ${#two} = 64 ] && [ "$one" != "$two" ] || { echo "SMOKE FAIL: acl genpass"; exit 1; }
echo "ok: two passwords of its own making"
eq "$(c get a) $(c incrby n 9007199254740993) $(c append a d)" "b c 9007199254740993 4" "text and a number of 54 bits"
eq "$(c incrbyfloat f 3.25) $(c rpush l 3 1 2) $(c sort l | tr '\n' ' ')" "3.25 3 1 2 3 " "a list, sorted"
eq "$(c zadd z 1.5 x 2 y inf w -inf v) $(c zrange z 0 -1 withscores | tr '\n' ' ')" "4 v -inf x 1.5 y 2 w inf " "an ordered set"
eq "$(c hset h k v k2 v2) $(c hgetall h | tr '\n' ' ')" "2 k v k2 v2 " "a hash"
eq "$(c xadd s 1-1 q w) $(c xlen s) $(c pfadd p 1 2 3 4) $(c pfcount p) $(c setbit b 100 1) $(c bitcount b)" "1-1 1 1 4 0 1" "a stream, a count of different values, bits"
eq "$(c geoadd g 13.361389 38.115556 P 15.087269 37.502669 C) $(c geodist g P C km)" "2 166.2742" "two places and their distance"
eq "$(c eval 'local t = {} for i = 1, 5 do t[i] = i * ARGV[1] end return cjson.encode(t) .. redis.call("get", KEYS[1])' 1 a 3)" "[3,6,9,12,15]b cd" "a program in Lua"
eq "$(c vadd v VALUES 3 1 2 3 e1) $(c vadd v VALUES 3 3 2 1 e2) $(c vsim v VALUES 3 1 2 3 count 1)" "1 1 e1" "a set of vectors"
c debug populate 20000 key 50 > /dev/null
one=$(c debug digest)
"$P/bin/redis-benchmark" -h 127.0.0.1 -p "$port" -n 5000 -c 20 -t ping,set,get,lpush -q | tr '\r' '\n' | grep 'requests per second'
c del key:__rand_int__ mylist > /dev/null
c eval "for i=1,8000 do redis.call('SADD','many','m'..i) end" 0 > /dev/null
t0=$("$PERL" -e 'print time')
eq "$(c zdiffstore more 2 many none)" "8000" "a skip list of 8000 members"
t1=$("$PERL" -e 'print time')
[ $((t1 - t0)) -le 8 ] || { echo "SMOKE FAIL: the skip list took $((t1 - t0)) seconds"; exit 1; }
c del many more > /dev/null
one=$(c debug digest)
c shutdown save > /dev/null 2>&1 || true
wait $srv || true
"$P/bin/redis-check-rdb" "$W/dump.rdb" | grep 'RDB looks OK'
start
two=$(c debug digest)
eq "$(c vcard v) $(c vsim v VALUES 3 1 2 3 count 2 | tr '\n' ' ')" "2 e1 e2 " "the set of vectors after a restart"
c shutdown nosave > /dev/null 2>&1 || true
wait $srv || true
eq "$two" "$one" "every key again after a restart"
cat > "$DOC/README.hpux" << 'EOF'
Redis 8.12.2, a store of keys and values in memory that programs reach over the network, for HP-UX 11.11, built with GCC 9.5.0
by recipes/redis/build.sh of the hpux-depots repository.

  redis-server /opt/redis/share/doc/redis/redis.conf
  redis-cli ping

The example listens on 127.0.0.1 only. Without a password anyone who reaches the
port can change everything: set requirepass before it listens elsewhere.
EOF
chmod 644 "$DOC/README.hpux"

cd /build/tmp
rmdir "$T" || { ls -la "$T"; echo "SMOKE FAIL: something is left in $T"; exit 1; }
echo "== smoke test passed: $(date)"

# The gates of every depot, and the depot.
rc=0
deps=$(sh $TOOLS/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
sh $TOOLS/depot-printf.sh -t "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/redis.psf" "$PSF"
for cs in redis.configure redis.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/redis-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/redis-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/redis-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/redis-build.status
trap - EXIT

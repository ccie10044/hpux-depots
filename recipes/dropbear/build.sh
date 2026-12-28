#!/usr/bin/sh
# Dropbear 2026.95, a small SSH server and client,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1082 of docs/NEXT-100.md.
#
# Source: https://matt.ucc.asn.au/dropbear/releases/dropbear-2026.95.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# Nothing is started at boot, no key is made and no file of OpenSSH is touched.
# Random numbers come from prngd (/var/run/egd-pool). zlib is linked in. The
# test runs the server on 127.0.0.1 for one login with a key of its own.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/dropbear-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2026.95
TARSUM=931b8ed5e8f5493951af656bf0e52164e7cc49a073f8942fabb580472680ad36
TARBALL=/sd/xfer/src/dropbear-2026.95.tar.bz2
SRC=/build/src/dropbear-2026.95
STAGE=/build/pkg/dropbear-${VER}
DEPOT=/build/depots/dropbear-${VER}
PSF=/build/src/dropbear.psf
PREFIX=/opt/dropbear
P="$STAGE$PREFIX"
X="$P/bin/dropbear"
DOC="$P/share/doc/dropbear"
T=/build/tmp/dropbear-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/dropbear-hpuxlibc
Z=/build/pkg/zlib-1.4/opt/zlib
[ -f "$Z/lib/libz.a" ] || Z=/opt/zlib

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/dropbear.psf $R/dropbear.configure $R/dropbear.unconfigure $TOOLS/hpuxlibc.sh "$Z/lib/libz.a"; do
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
# In two steps: a pipeline would hide a failure of the first (README).
/opt/bzip2/bin/bzip2 -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$Z/include -D_FILE_OFFSET_BITS=64 -Dsuseconds_t=long -DO_NOFOLLOW=0"
mkdir zl
ln -s "$Z/lib/libz.a" zl/libz.a
# HP's mv has no -v.
# The handler of SIGCHLD installs itself again before the child is waited for.
# HP-UX then sends the signal at once, and the server calls the handler for
# ever. sigaction keeps a handler installed, so that part goes.
"$PERL" -0pi -e 's/(errno != EINTR\) \{\n\t\t\tbreak;\n\t\t\}\n\t\}\n)\n\tsa_chld\.sa_handler = sesssigchild_handler;\n\tsa_chld\.sa_flags = SA_NOCLDSTOP;\n\tsigemptyset\(&sa_chld\.sa_mask\);\n\tsigaction\(SIGCHLD, &sa_chld, NULL\);\n/$1/; s/(sesssigchild_handler\(int UNUSED\(dummy\)\) \{\n)\tstruct sigaction sa_chld;\n\n/$1/' src/svr-chansession.c
eq "$(grep -c 'sigaction(SIGCHLD' src/svr-chansession.c)" "1" "SIGCHLD is installed in one place"
# signal() forgets the handler at each signal: only the first change of the size
# of the window was told to the server. bsd_signal() keeps it.
sed 's/^#include <signal.h>$/&~#define signal bsd_signal/' src/includes.h | tr '~' '\012' > new.h
eq "$(grep -c -x '#define signal bsd_signal' new.h)" "1" "signals stay handled"
cat new.h > src/includes.h
# scp is linked without the libraries of the others.
sed -e 's/mv -v /mv /' -e 's/^\(.*-o $@$(EXEEXT) $(SCPOBJS)\)$/\1 $(LIBS)/' Makefile.in > new.m
eq "$(grep -c '$(SCPOBJS) $(LIBS)$' new.m)" "1" "the rule of scp"
cat new.m > Makefile.in
# There is no O_NOFOLLOW. The other three places have O_EXCL, which refuses a
# link too; scp looks before it opens.
"$PERL" -0777 -pe 's/if \(\(ofd = open\(np, O_WRONLY\|O_CREAT\|O_NOFOLLOW, mode\)\) < 0\) \{/if ((lstat(np, &lstb) == 0 && S_ISLNK(lstb.st_mode) && (errno = ELOOP) != 0) ||\n\t\t    (ofd = open(np, O_WRONLY|O_CREAT, mode)) < 0) {/; s/(\nsink\(int argc, char \*\*argv, const char \*src\)\n\{\n)/$1\tstruct stat lstb;\n/' src/scp.c > new.c
eq "$(grep -c 'lstb' new.c)" "2" "scp does not follow a link"
cat new.c > src/scp.c
cat > localoptions.h << 'EOF'
#define DROPBEAR_USE_PRNGD 1
#define DROPBEAR_PRNGD_SOCKET "/var/run/egd-pool"
#define DSS_PRIV_FILENAME "/opt/dropbear/etc/dropbear_dss_host_key"
#define RSA_PRIV_FILENAME "/opt/dropbear/etc/dropbear_rsa_host_key"
#define ECDSA_PRIV_FILENAME "/opt/dropbear/etc/dropbear_ecdsa_host_key"
#define ED25519_PRIV_FILENAME "/opt/dropbear/etc/dropbear_ed25519_host_key"
#define DROPBEAR_PIDFILE "/var/run/dropbear.pid"
#define DROPBEAR_SVR_PASSWORD_AUTH 1
#define SFTPSERVER_PATH "/opt/openssh/libexec/sftp-server"
#define DROPBEAR_PATH_SSH_PROGRAM "/opt/dropbear/bin/dbclient"
EOF
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-harden --enable-bundled-libtom --disable-lastlog --disable-wtmp --disable-wtmpx --disable-utmp --disable-utmpx --disable-werror CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/zl" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 PROGRAMS="dropbear dbclient dropbearkey dropbearconvert scp" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
mkdir -p "$P/sbin" "$P/share/man/man8" "$P/etc"
rmdir "$P/etc"
cp dropbear "$P/sbin/"
cp dbclient dropbearkey dropbearconvert scp "$P/bin/"
chmod 755 "$P"/sbin/* "$P"/bin/*
for p in dbclient dropbearkey dropbearconvert; do for f in manpages/$p.1 $p.1; do [ ! -f $f ] || cp $f "$P/share/man/man1/"; done; done
for f in manpages/dropbear.8 dropbear.8; do [ ! -f $f ] || cp $f "$P/share/man/man8/"; done
chmod 644 "$P"/share/man/man[18]/*
cp LICENSE "$DOC/"
chmod 644 "$DOC/LICENSE"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
W=$SRC/w
mkdir "$W" "$W/home" "$W/home/.ssh"
# The server wants every directory above the keys closed to group and others;
# /build/src is open.
mkdir "$T/auth"
chmod 700 "$W" "$W/home" "$W/home/.ssh" "$T/auth"
"$P/bin/dropbearkey" -t ed25519 -f "$W/host" > "$W/host.txt" 2>&1
"$P/bin/dropbearkey" -t ed25519 -f "$W/id" > "$W/id.txt" 2>&1
"$P/bin/dropbearkey" -t ecdsa -s 256 -f "$W/ec" > "$W/ec.txt" 2>&1
grep '^ecdsa-sha2-nistp256 ' "$W/ec.txt" > /dev/null
grep '^ssh-ed25519 ' "$W/id.txt" > "$T/auth/authorized_keys"
chmod 600 "$T/auth/authorized_keys"
echo "ok: dropbearkey, ed25519 and ecdsa"
echo old > "$W/target"
ln -s "$W/target" "$W/link"
printf 'C0644 4 x\nnew\n\000' | "$P/bin/scp" -t "$W/link" > "$W/scp.out" 2>&1 || true
printf 'C0644 4 x\nnew\n\000' | "$P/bin/scp" -t "$W/plain" > /dev/null 2>&1 || true
eq "$(cat "$W/target") $(cat "$W/plain")" "old new" "scp writes a file and does not write through a link"
port=$("$PERL" -MIO::Socket::INET -e 'print IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 1)->sockport')
"$PERL" -e 'alarm 100; exec @ARGV' "$P/sbin/dropbear" -F -E -s -r "$W/host" -D "$T/auth" -P "$W/pid" -p 127.0.0.1:$port > "$W/srv" 2>&1 &
srv=$!
sleep 4
rc=0
got=$(HOME=$W/home "$PERL" -e 'alarm 60; exec @ARGV' "$P/bin/dbclient" -y -y -i "$W/id" -p $port root@127.0.0.1 'echo in; exit 7' 2> "$W/cli" < /dev/null) || rc=$?
kill $srv 2> /dev/null || true
wait $srv 2> /dev/null || true
rm -f "$T/auth/authorized_keys"
rmdir "$T/auth"
[ "$got $rc" = "in 7" ] || { cat "$W/srv" "$W/cli"; }
eq "$got $rc" "in 7" "a login with a key on 127.0.0.1, a command and its status"
cat > "$DOC/README.hpux" << 'EOF'
Dropbear 2026.95, a small SSH server and client, for HP-UX 11.11, built with GCC 9.5.0
by recipes/dropbear/build.sh of the hpux-depots repository.

  dropbearkey -t ed25519 -f /opt/dropbear/etc/dropbear_ed25519_host_key
  dropbear -p 2222              the server, on a port that sshd does not have
  dbclient user@host            the client

Its scp is /opt/dropbear/bin/scp and not linked into /usr/local/bin.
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

cp "$R/dropbear.psf" "$PSF"
for cs in dropbear.configure dropbear.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/dropbear-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/dropbear-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/dropbear-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/dropbear-build.status
trap - EXIT

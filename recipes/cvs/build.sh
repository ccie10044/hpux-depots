#!/usr/bin/sh
# CVS 1.12.13, the version control system of the older projects,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1061 of docs/NEXT-100.md.
#
# Source: https://ftpmirror.gnu.org/non-gnu/cvs/source/feature/1.12.13/cvs-1.12.13.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# Without Kerberos and without a text editor's name built in but vi. No server
# is started. Its own test (sanity.sh) deletes directory trees and is not run.
#
# Two fixes that no release has: a host that begins with a dash was an option
# for ssh (CVE-2017-12836), and the first word of a proxy's answer went into a
# buffer that is as long as the question (CVE-2012-0804).
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/cvs-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.12.13
TARSUM=78853613b9a6873a30e1cc2417f738c330e75f887afdaf7b3d0800cb19ca515e
TARBALL=/sd/xfer/src/cvs-1.12.13.tar.bz2
SRC=/build/src/cvs-1.12.13
STAGE=/build/pkg/cvs-${VER}
DEPOT=/build/depots/cvs-${VER}
PSF=/build/src/cvs.psf
PREFIX=/opt/cvs
P="$STAGE$PREFIX"
X="$P/bin/cvs"
DOC="$P/share/doc/cvs"
T=/build/tmp/cvs-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/cvs-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/cvs.psf $R/cvs.configure $R/cvs.unconfigure $TOOLS/hpuxlibc.sh; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -D_FILE_OFFSET_BITS=64"
"$PERL" -0pi -e 's/sscanf \(read_buf, "%s %d", write_buf, &codenum\);/codenum = 0;\n\tsscanf (read_buf, "%*s %d", &codenum);/' src/client.c
"$PERL" -0pi -e 's/(\n    if \(!cvs_server\)\n\tcvs_server = "cvs";\n)/$1    if (root->hostname[0] == 0x2d)\n\terror (1, 0, "%s: not the name of a host", root->hostname);\n/g' src/rsh-client.c
eq "$(grep -c '"%[*]s %d", &codenum' src/client.c) $(grep -c 'not the name of a host' src/rsh-client.c)" "1 2" "the two fixes"
echo "== configure: $(date)"
gl_cv_func_snprintf_retval_c99=no /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --infodir="$PREFIX/share/info" --without-gssapi --without-krb4 --disable-pam --disable-nls --with-editor=vi --with-tmpdir=/var/tmp --with-rsh=ssh --without-external-zlib CC="$CC" CFLAGS="-O2 -Wall $CPP" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L" LIBS="-lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp src/cvs "$P/bin/cvs"
chmod 755 "$P/bin/cvs"
cp doc/cvs.1 "$P/share/man/man1/cvs.1"
chmod 644 "$P/share/man/man1/cvs.1"
mkdir -p "$P/share/info"
cp doc/cvs.info* "$P/share/info/"
chmod 644 "$P"/share/info/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
W=$SRC/w
mkdir "$W" "$W/in" "$W/out"
CVSROOT=$W/root HOME=$W CVS_RSH=false
# cvs lets root commit nothing; for root it asks LOGNAME who is there.
LOGNAME=daemon
unset USER
export CVSROOT HOME CVS_RSH LOGNAME
"$X" init
printf 'one\ntwo\nthree\n' > "$W/in/f.txt"
cd "$W/in"
"$X" -Q import -m start mod vendor v0
cd "$W/out"
"$X" -Q checkout mod
cd "$W/out/mod"
eq "$(cat f.txt | tr '\n' ' ')" "one two three " "import and checkout"
printf 'one\n2\nthree\n' > f.txt
rc=0; "$X" -Q diff -u f.txt > "$W/diff" || rc=$?
eq "$rc $(grep '^[-+][a-z0-9]' "$W/diff" | tr '\n' ' ')" "1 -two +2 " "diff -u"
"$X" -Q commit -m second f.txt
eq "$("$X" -Q log -h f.txt | grep '^head:')" "head: 1.2" "commit"
"$X" -Q tag -b side
"$X" -Q update -r side
printf 'one\n2\nthree\nfour\n' > f.txt
"$X" -Q commit -m third f.txt
"$X" -Q update -A
"$X" -Q update -j side > "$W/merge" 2>&1
eq "$(tail -n 1 f.txt)" "four" "a branch, merged"
"$X" -Q annotate f.txt 2> /dev/null | grep '^1.2 .*: 2$' > /dev/null
eq "$("$X" -Q -d "$CVSROOT" checkout -p -D '1 hour' mod/f.txt 2> /dev/null | sed -n 2p)" "2" "a date"
cd "$SRC"
printf '#!/usr/bin/sh\necho "called $*" >&2\nexit 1\n' > "$W/rsh"
chmod 755 "$W/rsh"
CVS_RSH=$W/rsh "$X" -d ':ext:-oProxyCommand=x:/r' checkout mod > "$W/ext" 2>&1 || true
CVS_RSH=$W/rsh "$X" -d ':ext:host.example.invalid:/r' checkout mod >> "$W/ext" 2>&1 || true
eq "$(grep -c 'not the name of a host' "$W/ext") $(grep '^called' "$W/ext")" "1 called host.example.invalid cvs server" "a host that is an option is refused"
"$PERL" -MIO::Socket::INET -e 'alarm 60; my $s = IO::Socket::INET->new(LocalAddr => "127.0.0.1", LocalPort => 0, Listen => 2) or die; open P, ">", "$ARGV[0].new"; print P $s->sockport, "\n"; close P; rename "$ARGV[0].new", $ARGV[0]; my $c = $s->accept; my $l = <$c>; print $c "x" x 100000, " 500 no\r\n\r\n"; close $c' "$W/port" &
i=0
until [ -s "$W/port" ]; do i=$((i + 1)); [ $i -lt 20 ] || { echo "SMOKE FAIL: the proxy does not start"; exit 1; }; sleep 1; done
rc=0
CVS_PASSFILE=$W/pass "$X" -d ":pserver;proxy=127.0.0.1;proxyport=$(cat "$W/port"):anon@cvs.example.invalid:/r" checkout mod > "$W/proxy" 2>&1 || rc=$?
eq "$rc $(grep -c 'does not support http tunnelling' "$W/proxy")" "1 1" "a proxy that answers with 100,000 letters"
cat > "$DOC/README.hpux" << 'EOF'
CVS 1.12.13, the version control system of the older projects, for HP-UX 11.11, built with GCC 9.5.0
by recipes/cvs/build.sh of the hpux-depots repository.

  export CVSROOT=:ext:you@server:/path        over ssh
  cvs checkout module
  cvs update; cvs diff -u; cvs commit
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

cp "$R/cvs.psf" "$PSF"
for cs in cvs.configure cvs.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/cvs-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/cvs-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/cvs-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/cvs-build.status
trap - EXIT

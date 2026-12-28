#!/usr/bin/sh
# Moreutils 0.70, small tools that Unix might have had: sponge, ts, vidir, errno and others,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1044 of docs/NEXT-100.md.
#
# Source: https://deb.debian.org/debian/pool/main/m/moreutils/moreutils_0.70.orig.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# Left out: ifdata (HP-UX has no ioctl for the MTU) and chronic (it needs a Perl
# module that is not in our perl). The manual pages come as DocBook, and
# docbook-man.pl here makes roff of them. parallel is not linked into
# /usr/local/bin, where GNU parallel has the name.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/moreutils-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.70
TARSUM=a844c5e3360a73d12c0a5624750ecc1969d64afea2e84925328f137576e2eb55
TARBALL=/sd/xfer/src/moreutils_0.70.orig.tar.xz
SRC=/build/src/moreutils-0.70
STAGE=/build/pkg/moreutils-${VER}
DEPOT=/build/depots/moreutils-${VER}
PSF=/build/src/moreutils.psf
PREFIX=/opt/moreutils
P="$STAGE$PREFIX"
X="$P/bin/moreutils"
DOC="$P/share/doc/moreutils"
T=/build/tmp/moreutils-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/moreutils-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/moreutils.psf $R/moreutils.configure $R/moreutils.unconfigure $TOOLS/hpuxlibc.sh $R/moreutils-docbook-man.pl $R/moreutils-hpux.h /opt/perl/bin/pod2man; do
  [ -f "$f" ] || { echo "REFUSE: no $f"; exit 1; }
done
# The archive is the one whose checksum was compared (sha256 above).
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$TARBALL")
eq "$sum" "$TARSUM" "sha256 of the archive"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT"a b c err; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T"
# In two steps: a pipeline would hide a failure of the first (README).
/opt/xz/bin/xz -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
echo '#include <errno.h>' > dump.c
"$CC" -D_HPUX_SOURCE -E -dD dump.c > dump.txt
awk '/^#define E[A-Z0-9]* / { printf "{\"%s\",%s},\n", $2, $2 }' dump.txt > errnos.h
[ "$(wc -l < errnos.h)" -gt 90 ]
for p in ifne pee mispipe lckdo errno; do run "$CC" -O2 -Wall $CPP -o $p $p.c -L"$L" -lhpuxlibc; done
run "$CC" -O2 -Wall $CPP -DHAVE_SYS_PSTAT_H=1 -DHAVE_PSTAT_GETSTATIC=1 -DHAVE_PSTAT_GETDYNAMIC=1 -o sponge sponge.c -L"$L" -lhpuxlibc
run "$CC" -O2 -Wall $CPP -include $R/moreutils-hpux.h -o parallel parallel.c -L"$L" -lhpuxlibc
run "$CC" -O2 -Wall $CPP -o isutf8 is_utf8/main.c is_utf8/is_utf8.c -L"$L" -lhpuxlibc
for p in sponge isutf8 ifne pee mispipe lckdo errno parallel; do "$PERL" $R/moreutils-docbook-man.pl $p.docbook > $p.1; done
for p in vidir vipe ts combine zrun; do /opt/perl/bin/pod2man --center=" " --release=moreutils $p > $p.1; done
echo "== compiled: $(date)"

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp sponge "$P/bin/sponge"
chmod 755 "$P/bin/sponge"
cp isutf8 "$P/bin/isutf8"
chmod 755 "$P/bin/isutf8"
cp ifne "$P/bin/ifne"
chmod 755 "$P/bin/ifne"
cp pee "$P/bin/pee"
chmod 755 "$P/bin/pee"
cp mispipe "$P/bin/mispipe"
chmod 755 "$P/bin/mispipe"
cp lckdo "$P/bin/lckdo"
chmod 755 "$P/bin/lckdo"
cp errno "$P/bin/errno"
chmod 755 "$P/bin/errno"
cp parallel "$P/bin/parallel"
chmod 755 "$P/bin/parallel"
for p in vidir vipe ts combine zrun; do
  sed '1s,^#!/usr/bin/perl,#!/opt/perl/bin/perl,' $p > "$P/bin/$p"
  eq "$(sed -n 1p "$P/bin/$p" | cut -c1-19)" "#!/opt/perl/bin/per" "the first line of $p"
  chmod 755 "$P/bin/$p"
done
cp *.1 "$P/share/man/man1/"
rm -f "$P/share/man/man1/ifdata.1" "$P/share/man/man1/chronic.1"
chmod 644 "$P"/share/man/man1/*
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
B=$P/bin
printf 'b\na\n' > "$T/a"
sort "$T/a" | "$B/sponge" "$T/a"
eq "$(cat "$T/a" | tr '\n' ' ')" "a b " "sponge writes the file it was read from"
echo c | "$B/sponge" -a "$T/a"
eq "$(wc -l < "$T/a" | tr -d ' ')" "3" "sponge -a"
eq "$("$B/errno" ENOENT)" "ENOENT 2 No such file or directory" "errno"
eq "$("$B/errno" 238 | cut -d' ' -f1)" "ETIMEDOUT" "a number of HP-UX"
rc=0; printf '\303\244\n' | "$B/isutf8" || rc=$?
eq "$rc" "0" "isutf8: yes"
rc=0; printf '\344\n' | "$B/isutf8" > /dev/null || rc=$?
eq "$rc" "1" "isutf8: no"
eq "$(printf '' | "$B/ifne" echo x)$(echo y | "$B/ifne" cat)" "y" "ifne"
echo z | "$B/pee" "cat > $T/b" "cat > $T/c"
eq "$(cat "$T/b" "$T/c" | tr '\n' ' ')" "z z " "pee"
rc=0; "$B/mispipe" "exit 3" true || rc=$?
eq "$rc" "3" "mispipe"
rc=0; "$B/lckdo" "$T/c" sh -c 'exit 4' || rc=$?
eq "$rc" "4" "lckdo"
eq "$("$B/parallel" -j 2 echo -- 1 2 3 | sort | tr '\n' ' ')" "1 2 3 " "parallel"
eq "$("$B/parallel" -l 1000 echo -- 1)" "1" "parallel -l, which asks for the load"
eq "$(echo x | "$B/ts" '%Y' | sed 's/^20[0-9][0-9] x$/ok/')" "ok" "ts"
printf 'a\nb\n' > "$T/b"
eq "$("$B/combine" "$T/a" not "$T/b")" "c" "combine"
rm -f "${T:?}/a"
rm -f "${T:?}/b"
rm -f "${T:?}/c"
cat > "$DOC/README.hpux" << 'EOF'
moreutils 0.70, small tools that Unix might have had: sponge, ts, vidir, errno and others, for HP-UX 11.11, built with GCC 9.5.0
by recipes/moreutils/build.sh of the hpux-depots repository.

  sort file | sponge file       writes when everything has been read
  command | ts                  a time in front of each line
  vidir                         renames files in an editor
  errno 238; errno -s timed     names and texts of the errors

parallel is /opt/moreutils/bin/parallel; GNU parallel has the short name.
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
sh $TOOLS/depot-printf.sh "$P"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/moreutils.psf" "$PSF"
for cs in moreutils.configure moreutils.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/moreutils-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/moreutils-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/moreutils-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/moreutils-build.status
trap - EXIT

#!/bin/sh
# Build gzip 1.15. The gzip in /usr/contrib/bin is 1.3.5 from 2002.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gzip-build.status' EXIT
VER=1.15
SRC=/build/src/gzip-${VER}
STAGE=/build/pkg/gzip-${VER}
DEPOT=/build/depots/gzip-${VER}
PSF=/build/src/gzip.psf
P="$STAGE/opt/gzip"
T=/build/tmp/gzip-check.$$
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH. configure installs
# zless only when it finds less, which is the less depot here.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin:/opt/less/bin"
export PATH
# The 11.11 printf does not know the C99 length modifiers this package prints
# with: "%jd" comes out as "jd". tools/hpuxc99.c does, and the package is
# compiled so that all its printf calls go there.
C99=/build/stage/gzip-hpuxc99
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" -fno-tree-sra
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/gzip-${VER}.tar.gz
cd "$SRC"

# HP-UX mktemp is not the GNU command. It ignores the template, prints a name
# of its own under /tmp that follows from the login name and the process id,
# and creates nothing; with -d it fails. The scripts then wrote through that
# name, and a program compressed by gzexe exited 127. They take the path they
# have for a system without mktemp: a file made with noclobber set, or mkdir.
for f in gzexe.in zdiff.in zgrep.in znew.in; do
  sed 's|command -v mktemp >/dev/null 2>&1|false|' $f > $f.new
  mv $f.new $f
done
if grep 'command -v mktemp' gzexe.in zdiff.in zgrep.in znew.in; then
  echo "a script still asks for mktemp"
  exit 1
fi

CC="$CC" CFLAGS="$OPT" CPPFLAGS="-include $C99/hpuxc99.h" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/gzip
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# Smoke test from the staged tree, in both directions against the stock 1.3.5.
X="$P/bin/gzip"
OLD=/usr/contrib/bin/gzip
"$X" --version | head -1
mkdir -p "$T"
"$X" -9c /usr/bin/vi > "$T/new.gz"
"$X" -dc "$T/new.gz" | cmp - /usr/bin/vi
"$OLD" -dc "$T/new.gz" | cmp - /usr/bin/vi
# A pipeline gives only cmp's status. The stock gzip checks the CRC and the
# length after it has written the data, so its verdict on the new gzip's
# file is its own exit status, and the same for the new gzip on a stock file.
"$OLD" -t "$T/new.gz"
"$OLD" -c /usr/bin/vi > "$T/old.gz"
"$X" -t "$T/old.gz"
rm -f "$T/old.gz"
"$OLD" -c /usr/bin/vi | "$X" -dc | cmp - /usr/bin/vi
# gunzip and zcat are scripts that run the gzip found on PATH.
PATH="$P/bin:$PATH" "$P/bin/gunzip" -c "$T/new.gz" | cmp - /usr/bin/vi
PATH="$P/bin:$PATH" "$P/bin/zcat" "$T/new.gz" | cmp - /usr/bin/vi
# A program compressed by gzexe has to start: its stub makes a directory.
cp /usr/bin/ls "$T/ls"
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd "$T" && PATH="$P/bin:$PATH" "$P/bin/gzexe" ls > /dev/null 2>&1) || exit 1
got=$(PATH="$P/bin:$PATH" "$T/ls" -d /usr)
if [ "$got" != "/usr" ]; then
  echo "SMOKE FAIL: a gzexe program printed [$got]"
  exit 1
fi
rm -f "$T/ls" "$T/ls~"
# The other scripts, found by name as they find each other. zdiff of two
# compressed files and zgrep -f - go through a temporary file.
(
  PATH="$P/bin:$PATH"
  export PATH
  cd "$T"
  cp /etc/services s1
  cp /etc/services s3
  sed 's/tcp/TCP/' /etc/services > s2
  gzip s1 s2 s3
  zcmp s1.gz s3.gz
  if zcmp s1.gz s2.gz > /dev/null; then
    echo "SMOKE FAIL: zcmp finds two different files equal"
    exit 1
  fi
  zdiff s1.gz s3.gz
  if zdiff s1.gz s2.gz > /dev/null; then
    echo "SMOKE FAIL: zdiff finds two different files equal"
    exit 1
  fi
  [ "$(echo telnet | zgrep -c -f - s1.gz)" = "$(grep -c telnet /etc/services)" ]
  [ "$(zegrep -c 'telnet|ftp' s1.gz)" = "$(grep -E -c 'telnet|ftp' /etc/services)" ]
  zless s1.gz | cmp - /etc/services
  # znew turns a compress(1) file into a gzip one.
  cp /etc/services s4
  /usr/bin/compress -f s4
  znew s4.Z
  gzip -dc s4.gz | cmp - /etc/services
  rm -f s1.gz s2.gz s3.gz s4.gz
)
# No "|| exit 1" here: it would turn "set -e" off inside the parentheses.
[ $? = 0 ]
# gzip -l prints its sizes with %jd.
want=$(wc -c < /usr/bin/vi | tr -d ' ')
got=$("$X" -l "$T/new.gz" | awk 'NR == 2 { print $2 }')
if [ "$got" != "$want" ]; then
  echo "SMOKE FAIL: gzip -l: got [$got], want [$want]"
  exit 1
fi
rm -f "$T/new.gz"
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# And no object of the package may call the libc printf family by its own
# name: every format has to go through hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
# gzip carries gnulib's getprogname, which takes the name from the 32-bit
# pstat_getproc. No program of gzip links it, and this stops if one does.
sh /sd/xfer/tools/depot-pstat.sh "$P"

# Last, after the tests above have used the staged scripts by name: gunzip,
# zcat, zcmp, zegrep and zfgrep each start one other program of this package
# by name, and on 11.11 that name can find HP's own /usr/bin/zdiff or the
# gzip 1.3.5 set in /usr/contrib/bin. The packaged copies name their own.
# uncompress is a link to gunzip and stays one.
for st in gunzip:gzip zcat:gzip zcmp:zdiff zegrep:zgrep zfgrep:zgrep; do
  f="$P/bin/${st%%:*}"
  t=${st##*:}
  sed "s|^exec $t |exec /opt/gzip/bin/$t |" "$f" > "$f.new"
  grep "^exec /opt/gzip/bin/$t " "$f.new" > /dev/null
  cat "$f.new" > "$f"
  rm -f "$f.new"
done

cp /sd/xfer/recipes/gzip.psf "$PSF"
for cs in gzip.configure gzip.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gzip-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gzip-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gzip-build.status
trap - EXIT

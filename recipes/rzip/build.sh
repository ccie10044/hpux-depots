#!/usr/bin/sh
# Rzip 2.1, small archives of large files with repeats far apart,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1015 of docs/NEXT-100.md.
#
# Source: https://rzip.samba.org/ftp/rzip/rzip-2.1.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# One fix that no release has: a block in an archive may say that it holds more
# bytes packed than it is long, and rzip wrote them past the end of its memory
# (CVE-2017-8364). Such a block is refused, and an
# archive that is cut off is an error, where rzip went on for ever. bzip2 is linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/rzip-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.1
TARSUM=4bb96f4d58ccf16749ed3f836957ce97dbcff3e3ee5fd50266229a48f89815b7
TARBALL=/sd/xfer/src/rzip-2.1.tar.gz
SRC=/build/src/rzip-2.1
STAGE=/build/pkg/rzip-${VER}
DEPOT=/build/depots/rzip-${VER}
PSF=/build/src/rzip.psf
PREFIX=/opt/rzip
P="$STAGE$PREFIX"
X="$P/bin/rzip"
DOC="$P/share/doc/rzip"
T=/build/tmp/rzip-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/rzip-hpuxlibc
BZ=/opt/bzip2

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/rzip.psf $R/rzip.configure $R/rzip.unconfigure $TOOLS/hpuxlibc.sh "$BZ/lib/libbz2.a"; do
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
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$BZ/include"
cp stream.c stream.c.orig
sed 's/^	sinfo->s\[stream\]\.buf = malloc(u_len);$/	if (c_len > u_len) { err_msg("Bad block: %u bytes packed for %u\\n", c_len, u_len); sinfo->s[stream].buf = NULL; return -1; }&/' stream.c.orig > stream.c
eq "$(grep -c 'Bad block' stream.c)" "1" "the fix for CVE-2017-8364"
"$PERL" -0pi -e 's/\t\ttotal \+= (runzip_chunk\(fd_in, fd_out, fd_hist\));/\t\toff_t rd = $1;\n\t\ttotal += rd;\n\t\tif (total < expected_size && rd == 0)\n\t\t\tfatal("Input file truncated!\\n");/; s/\tread_stream\(ss, 1, buf, len\);/\tif (read_stream(ss, 1, buf, len) != len)\n\t\tfatal("Short read of a literal\\n");/' runzip.c
eq "$(grep -E -c 'Input file truncated|Short read' runzip.c)" "2" "a file that is cut off"
cat > conf-env.sh << 'EOF'
o=
for a do
  case $a in -*) o="$o $a" ;; *=*) n=${a%%=*}; eval "$n=\${a#*=}"; export $n ;; *) o="$o $a" ;; esac
done
exec /usr/bin/sh ./configure $o
EOF
echo "== configure: $(date)"
/usr/bin/sh conf-env.sh --prefix="$PREFIX"  CC="$CC" CFLAGS="-O2 -Wall" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$BZ/lib" LIBS="-lbz2 -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1 CFLAGS="-O2 -Wall $CPP -L$L -L$BZ/lib" > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp rzip "$P/bin/rzip"
chmod 755 "$P/bin/rzip"
cp rzip.1 "$P/share/man/man1/rzip.1"
chmod 644 "$P/share/man/man1/rzip.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
sh $TOOLS/man-stage.sh "$P"
# The debug symbols of libbz2.a name the directory it was built in.
for f in "$P"/bin/* "$P"/sbin/*; do
  [ -f "$f" ] && [ ! -h "$f" ] || continue
  case $(/usr/bin/file "$f") in *PA-RISC*executable*) /usr/ccs/bin/strip "$f" ;; esac
done

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cat "$CC" "$CC" > "$T/a"
cp "$T/a" "$T/b"
"$X" -k "$T/a"
size=$(wc -c < "$T/a.rz")
/opt/bzip2/bin/bzip2 -k "$T/a"
[ "$size" -lt "$(wc -c < "$T/a.bz2")" ] || { echo "SMOKE FAIL: no smaller than bzip2"; exit 1; }
echo "ok: a file with a repeat is smaller than with bzip2"
rm -f "${T:?}/a" "${T:?}/a.bz2"
"$X" -d -k "$T/a.rz"
cmp "$T/a" "$T/b"
echo "ok: and comes back"
for l in 0 1 9; do
  cp stream.c "$T/s"
  "$X" -$l "$T/s"
  [ ! -f "$T/s" ]
  "$X" -d "$T/s.rz"
  cmp stream.c "$T/s"
done
echo "ok: levels 0, 1 and 9"
"$PERL" -e 'local $/; open F, "<", $ARGV[0]; binmode F; $_ = <F>; substr($_, 51, 4) = "\xff\xff\xff\0"; open O, ">", $ARGV[1]; binmode O; print O $_; close O' "$T/a.rz" "$T/bad.rz"
rc=0
"$X" -d -k "$T/bad.rz" > "$T/out" 2>&1 || rc=$?
grep 'Bad block' "$T/out" || { cat "$T/out"; echo "SMOKE FAIL: status $rc for a block longer than its memory"; exit 1; }
echo "ok: a block longer than its memory is refused, status $rc"
"$PERL" -e 'local $/; open F, "<", $ARGV[0]; binmode F; $_ = <F>; open O, ">", $ARGV[1]; binmode O; print O substr($_, 0, length($_) / 2); close O' "$T/a.rz" "$T/cut.rz"
rc=0
"$PERL" -e 'alarm 60; exec @ARGV' "$X" -d -k "$T/cut.rz" > "$T/out" 2>&1 || rc=$?
[ $rc != 0 ] && [ $rc -lt 128 ] || { cat "$T/out"; echo "SMOKE FAIL: status $rc for half an archive"; exit 1; }
echo "ok: half an archive is refused, status $rc"
for f in a b a.rz s bad.rz bad cut.rz cut out; do rm -f "${T:?}/$f"; done
cat > "$DOC/README.hpux" << 'EOF'
rzip 2.1, small archives of large files with repeats far apart, for HP-UX 11.11, built with GCC 9.5.0
by recipes/rzip/build.sh of the hpux-depots repository.

  rzip file                     file.rz, and file is gone; -k keeps it
  rzip -d file.rz

It works on files and not in a pipe, and is meant for files of 100 MB and more
with the same data in them more than once. For anything else xz is better.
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

cp "$R/rzip.psf" "$PSF"
for cs in rzip.configure rzip.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/rzip-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/rzip-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/rzip-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/rzip-build.status
trap - EXIT

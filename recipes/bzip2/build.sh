#!/bin/sh
# Build bzip2 1.0.8. HP-UX 11.11 ships no bzip2, so .tar.bz2 sources could not be unpacked.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/bzip2-build.status' EXIT
VER=1.0.8
SRC=/build/src/bzip2-${VER}
STAGE=/build/pkg/bzip2-${VER}
DEPOT=/build/depots/bzip2-${VER}
PSF=/build/src/bzip2.psf
P="$STAGE/opt/bzip2"
T=/build/tmp/bzip2-check.$$
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/bzip2-${VER}.tar.gz
cd "$SRC"

# bzdiff asks mktemp for its temporary file. /usr/bin/mktemp on 11.11 ignores
# the template, prints /tmp/<login>a<pid> and creates nothing, so bzdiff wrote
# through a name anyone could predict. The patch makes a directory instead.
/usr/bin/patch -p0 bzdiff < /sd/xfer/recipes/bzip2-bzdiff-mktemp.patch
grep 'mkdir "$tmpd"' bzdiff > /dev/null

# No configure script. The default target builds the tools and runs the
# package's own compress and decompress test.
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The Makefile's own flags have -O2, so the flag goes with the
# compiler's name. The check compiles that copy with this compiler and flags.
sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2 -fno-tree-sra
"$MAKE" -j1 CC="$CC -fno-tree-sra"
"$MAKE" install PREFIX="$P"
# The Makefile links the helper scripts by absolute stage path. Make them relative.
for l in bzegrep:bzgrep bzfgrep:bzgrep bzless:bzmore bzcmp:bzdiff; do
  rm -f "$P/bin/${l%%:*}"
  ln -s "${l##*:}" "$P/bin/${l%%:*}"
done

# Smoke test from the staged tree.
X="$P/bin/bzip2"
"$X" --help 2>&1 | head -1
mkdir -p "$T"
"$X" -9c /usr/bin/vi > "$T/vi.bz2"
"$P/bin/bunzip2" -c "$T/vi.bz2" | cmp - /usr/bin/vi
"$P/bin/bzcat" "$T/vi.bz2" | cmp - /usr/bin/vi
# bzdiff and bzcmp on two compressed files, with the staged bzip2 on PATH. The
# temporary file sits in a directory of mode 700, and nothing is left behind.
# "spy" stands in for diff and lists that directory while it exists.
printf 'one\ntwo\n' > "$T/a"
printf 'one\n2\n' > "$T/b"
"$X" -c "$T/a" > "$T/a.bz2"
"$X" -c "$T/a" > "$T/a2.bz2"
"$X" -c "$T/b" > "$T/b.bz2"
mkdir "$T/tmp"
printf '#!/bin/sh\nls -ld "$TMPDIR"/bzdiff.* > "$SPYOUT" 2>&1\nexec /usr/bin/diff "$@"\n' > "$T/spy"
chmod 755 "$T/spy"
PATH="$P/bin:$PATH" TMPDIR="$T/tmp" "$P/bin/bzdiff" "$T/a.bz2" "$T/a2.bz2"
PATH="$P/bin:$PATH" TMPDIR="$T/tmp" "$P/bin/bzcmp" "$T/a.bz2" "$T/a2.bz2"
rc=0
PATH="$P/bin:$PATH" TMPDIR="$T/tmp" SPYOUT="$T/seen" DIFF="$T/spy" \
  "$P/bin/bzdiff" "$T/a.bz2" "$T/b.bz2" > "$T/out" || rc=$?
[ "$rc" = 1 ]
grep '^< two$' "$T/out" > /dev/null
grep '^drwx------' "$T/seen" > /dev/null
[ -z "$(ls "$T/tmp")" ]
rm -f "$T/vi.bz2" "$T/a" "$T/b" "$T/a.bz2" "$T/a2.bz2" "$T/b.bz2" "$T/spy" "$T/out" "$T/seen"
rmdir "$T/tmp" "$T"

cp /sd/xfer/recipes/bzip2.psf "$PSF"
for cs in bzip2.configure bzip2.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/bzip2-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/bzip2-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/bzip2-build.status
trap - EXIT

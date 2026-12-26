#!/bin/sh
# Build rsync 3.5.2. HP-UX 11.11 has no rsync.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/rsync-build.status' EXIT
VER=3.5.2
SRC=/build/src/rsync-${VER}
STAGE=/build/pkg/rsync-${VER}
DEPOT=/build/depots/rsync-${VER}
PSF=/build/src/rsync.psf
P="$STAGE/opt/rsync"
T=/build/tmp/rsync-check.$$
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
"$GTAR" -C /build/src -xzf /sd/xfer/src/rsync-${VER}.tar.gz
cd "$SRC"

# 11.11 has no openat() family. rsync has a fallback for that, and the fallback
# still names two of the missing constants: O_NOFOLLOW in sender.c and util1.c,
# and AT_REMOVEDIR in delete.c, on a branch that never runs without openat().
# Define each as no flag in those files only: everywhere else rsync tests for
# O_NOFOLLOW to choose its lstat-based check, and that test has to stay false.
for fm in sender.c:O_NOFOLLOW util1.c:O_NOFOLLOW delete.c:AT_REMOVEDIR; do
  f=${fm%%:*}
  m=${fm##*:}
  awk -v m="$m" '{ print }
  $0 == "#include \"rsync.h\"" { print "#ifndef " m; print "#define " m " 0"; print "#endif" }' \
    $f > $f.new
  mv $f.new $f
  grep "^#define $m 0" $f > /dev/null
done

# 11.11 libc has no strtoll(). The same function is there as __strtoll(),
# declared in <inttypes.h>, and the bundled popt is the one caller.
awk '{ print }
$0 == "#include \"system.h\"" { print "#include <inttypes.h>"; print "#define strtoll __strtoll" }' \
  popt/popt.c > popt/popt.c.new
mv popt/popt.c.new popt/popt.c
grep '^#define strtoll __strtoll' popt/popt.c > /dev/null

# The 11.11 libc iconv() ends the program with a memory fault when its input
# pointer is null, and rsync.c resets its converter that way for --iconv:
# iconv(ic, NULL, 0, NULL, 0). tools/hpuxc99-iconv.c passes that call on in
# the form that works. Only the iconv calls are renamed, not the printf ones.
C99=/build/stage/rsync-hpuxc99
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" -fno-tree-sra

# Bundled zlib and popt, and no optional compressors or OpenSSL, so the
# depot depends on nothing but the base system.
CC="$CC" CFLAGS="$OPT" CPPFLAGS="-Diconv=hpux_iconv" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/rsync \
  --disable-openssl --disable-xxhash --disable-zstd --disable-lz4 --disable-idn \
  --disable-md2man --with-included-popt --with-included-zlib \
  --disable-acl-support --disable-xattr-support
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# The manual pages, for HP's man: filtered in place, and each printed once
# the way HP's man does it. rsync.1 has a line of text that starts with
# \fB.del-*\fP, which HP's nroff reads as ".de": the last third of the page
# went into a macro.
sh /sd/xfer/tools/man-stage.sh "$P"

# Smoke test from the staged tree: copy a small tree, then confirm a second
# pass finds nothing to send.
X="$P/bin/rsync"
"$X" --version | head -1
mkdir -p "$T/src/sub" "$T/dst"
cp /usr/bin/vi "$T/src/vi"
cp /etc/services "$T/src/sub/services"
"$X" -a --checksum "$T/src/" "$T/dst/"
cmp "$T/src/vi" "$T/dst/vi"
cmp "$T/src/sub/services" "$T/dst/sub/services"
# Assigned first: a substitution inside an argument does not pass rsync's
# exit status on, and nothing printed is the answer wanted here.
out=$("$X" -a --checksum --itemize-changes "$T/src/" "$T/dst/")
test -z "$out"
# --iconv, through a "remote shell" that runs the command here. A name with
# an e-acute in ISO 8859-1 has to arrive as it was sent. The first build of
# this depot ended with a memory fault here.
cat > "$T/rsh.sh" << 'EOF'
#!/usr/bin/sh
shift
exec "$@"
EOF
chmod 755 "$T/rsh.sh"
N=`/opt/perl/bin/perl -e 'print "caf\xe9.txt"'`
echo accent > "$T/src/$N"
"$X" -a -e "$T/rsh.sh" --rsync-path="$X" --iconv=iso88591 "$T/src/" "localhost:$T/dst/"
cmp "$T/src/$N" "$T/dst/$N"
sh /sd/xfer/tools/depot-iconv.sh "$P"
rm -f "$T/src/$N" "$T/dst/$N" "$T/rsh.sh"
rm -f "$T/src/vi" "$T/src/sub/services" "$T/dst/vi" "$T/dst/sub/services"
rmdir "$T/src/sub" "$T/src" "$T/dst/sub" "$T/dst" "$T"

cp /sd/xfer/recipes/rsync.psf "$PSF"
for cs in rsync.configure rsync.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/rsync-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/rsync-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/rsync-build.status
trap - EXIT

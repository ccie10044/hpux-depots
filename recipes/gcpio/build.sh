#!/bin/sh
# Build GNU cpio 2.15. HP's cpio stays cpio. This one is gcpio: the newc and
# crc formats that Linux initramfs images and RPM payloads use, the two tar
# formats, names ended by NUL (-0), and --no-absolute-filenames.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/gcpio-build.status' EXIT
VER=2.15
SRC=/build/src/cpio-${VER}
STAGE=/build/pkg/gcpio-${VER}
DEPOT=/build/depots/gcpio-${VER}
PSF=/build/src/gcpio.psf
P="$STAGE/opt/gcpio"
T=/build/tmp/gcpio-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The 11.11 printf does not know the C99 length modifiers this package prints
# with: "%jd" comes out as "jd". tools/hpuxc99.c does, and the package is
# compiled so that all its printf calls go there.
C99=/build/stage/gcpio-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/cpio-${VER}.tar.gz
cd "$SRC"

# cpio 2.15 began to restore the times of symbolic links. 11.11 has no
# lutimes and no utimensat, so they cannot be set, and every link in an
# archive read with -m ended "Cannot utime: Function is not available" and an
# exit status of 2. The link itself was right. Copy-pass with -m sets a
# link's times through the same call.
/usr/bin/patch -p0 < /sd/xfer/recipes/gcpio-symlink-time.patch
[ ! -f src/util.c.rej ]
grep "HP-UX 11.11 has no lutimes" src/util.c > /dev/null

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# configure refuses to run as root without FORCE_UNSAFE_CONFIGURE.
# _LARGEFILE_SOURCE: HP's stdio.h declares ftello and fseeko only under it.
# time_t is 32 bits on 11.11, so no year 2038.
# gl_cv_func_snprintf_retval_c99=no is the truth about the libc snprintf, which
# returns -1 when the output does not fit. configure's test cannot see it
# through hpuxc99.h and GCC 9.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
FORCE_UNSAFE_CONFIGURE=1 CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/gcpio --disable-nls --disable-year2038 \
  gl_cv_func_snprintf_retval_c99=no
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree: a small tree with a hard link, a symbolic
# link, a FIFO, a name with spaces, modes, an owner and an old time goes
# through every archive format, through copy-pass, and to HP's cpio and back.
X="$P/bin/cpio"
PERL=/opt/perl/bin/perl
mkdir -p "$T/in/sub dir" "$T/out" "$T/pass" "$T/hp" "$T/abs"
eq "$("$X" --version | head -1)" "cpio (GNU cpio) $VER" "--version"
cd "$T/in"
echo alpha > a
echo beta > "sub dir/b c"
"$PERL" -e 'print "0123456789abcdef" x 20000' > big
ln a hard
ln -s a soft
mkfifo pipe
chmod 640 a
chmod 750 "sub dir"
chown bin:bin big
touch -t 202001020304.05 a "sub dir/b c"
# The names go in with NUL after each (-0), as find -print0 would write them.
find . -depth -print | tr '\n' '\0' > "$T/list0"
"$X" -0 -o -H newc < "$T/list0" > "$T/x.newc" 2> "$T/err"
eq "$(sed 's/^[0-9][0-9]* blocks$/N blocks/' "$T/err" | tr '\n' '|')" "N blocks|" "messages of copy-out"
eq "$("$X" -t < "$T/x.newc" 2> /dev/null | sort | tr '\n' '|')" ".|a|big|hard|pipe|soft|sub dir|sub dir/b c|" "the names in the archive"
eq "$("$X" -t 'sub*' < "$T/x.newc" 2> /dev/null | sort | tr '\n' '|')" "sub dir|sub dir/b c|" "the names a pattern takes"
eq "$("$X" -i --to-stdout 'sub dir/b c' < "$T/x.newc" 2> /dev/null)" "beta" "one member to the standard output"
# Copy-in with -m: nothing but the block count is printed. Without
# gcpio-symlink-time.patch this ended "soft: Cannot utime: Function is not
# available" with exit status 2.
cd "$T/out"
rc=0
"$X" -idm < "$T/x.newc" 2> "$T/err" || rc=$?
eq "$rc|$(sed 's/^[0-9][0-9]* blocks$/N blocks/' "$T/err" | tr '\n' '|')" "0|N blocks|" "copy-in with -m"
# What came back, against what went in.
cat > "$T/same.pl" << 'PLEOF'
# same.pl <dir a> <dir b>: the two trees hold the same files.
my ($A, $B) = @ARGV;
my @bad;
for my $n ("a", "hard", "big", "sub dir", "sub dir/b c", "pipe") {
	my @a = stat("$A/$n");
	my @b = stat("$B/$n");
	push @bad, "$n: missing" unless @a && @b;
	next unless @a && @b;
	push @bad, sprintf("%s: mode %o, not %o", $n, $b[2], $a[2]) if $a[2] != $b[2];
	push @bad, "$n: owner $b[4]:$b[5], not $a[4]:$a[5]" if $a[4] != $b[4] || $a[5] != $b[5];
	push @bad, "$n: size $b[7], not $a[7]" if -f "$A/$n" && $a[7] != $b[7];
	push @bad, "$n: time $b[9], not $a[9]" if $n ne "sub dir" && $n ne "pipe" && $a[9] != $b[9];
}
my @h1 = stat("$B/a");
my @h2 = stat("$B/hard");
push @bad, "a and hard are not one file" unless @h1 && @h2 && $h1[1] == $h2[1] && $h1[3] == 2;
push @bad, "soft is not a link to a" unless (readlink("$B/soft") // "") eq "a";
push @bad, "pipe is not a FIFO" unless -p "$B/pipe";
push @bad, "big belongs to " . (getpwuid((stat("$B/big"))[4]))[0] unless (getpwuid((stat("$B/big"))[4]))[0] eq "bin";
print "$_\n" for @bad;
exit(@bad ? 1 : 0);
PLEOF
"$PERL" "$T/same.pl" "$T/in" "$T/out"
cmp "$T/in/big" big
eq "$(cat a; cat 'sub dir/b c')" "alpha
beta" "the text of two files after copy-in"
eq "$("$PERL" -e 'print ((stat("a"))[9] == (stat($ARGV[0]))[9] ? "same" : "differ")' "$T/in/a")" "same" "the time of a file after copy-in -m"
# Every format the program writes: eight names in, eight names listed. The
# old tar format has no FIFO, and cpio says which name it left out.
cd "$T/in"
for h in bin odc newc crc tar ustar hpbin hpodc; do
  rc=0
  "$X" -0 -o -H $h < "$T/list0" > "$T/x.$h" 2> "$T/err" || rc=$?
  want=8
  if [ $h = tar ]; then
    want=7
    eq "$(head -1 "$T/err")" "cpio: ./pipe not dumped: not a regular file" "the FIFO and the old tar format"
  fi
  eq "$rc|$("$X" -t < "$T/x.$h" 2> /dev/null | wc -l | tr -d ' ')" "0|$want" "names in a $h archive"
done
# The crc format: a sound archive verifies, and one changed byte is found.
# cpio 2.15 reports it and still exits with 0; it does the same on Linux.
"$X" -i --only-verify-crc < "$T/x.crc" 2> "$T/err"
"$PERL" -e '
	local $/; open(my $f, "<", $ARGV[0]) or die; binmode($f); my $d = <$f>; close($f);
	my $i = index($d, "0123456789abcdef" x 4) + 1000;
	substr($d, $i, 1) = "Z";
	open(my $o, ">", $ARGV[1]) or die; binmode($o); print $o $d; close($o);' "$T/x.crc" "$T/x.bad"
rc=0
"$X" -i --only-verify-crc < "$T/x.bad" 2> "$T/err" || rc=$?
eq "$rc|$(grep -c '^cpio: big: checksum error (0x[0-9a-f]*, should be 0x[0-9a-f]*)$' "$T/err")" "0|1" "a changed byte in a crc archive"
eq "$("$X" -i --only-verify-crc < "$T/x.crc" 2>&1 | grep -c 'checksum error' || true)" "0" "checksum errors in the sound archive"
# Copy-pass.
rc=0
find . -depth -print | "$X" -pdm "$T/pass" 2> "$T/err" || rc=$?
eq "$rc|$(sed 's/^[0-9][0-9]* blocks$/N blocks/' "$T/err" | tr '\n' '|')" "0|N blocks|" "copy-pass with -m"
"$PERL" "$T/same.pl" "$T/in" "$T/pass"
cmp big "$T/pass/big"
# To HP's cpio and back. HP's reads the POSIX format GNU cpio writes, and
# GNU cpio reads what HP's writes with -c and without.
cd "$T/hp"
/usr/bin/cpio -icdm < "$T/x.odc" > /dev/null 2> "$T/err"
"$PERL" "$T/same.pl" "$T/in" "$T/hp"
cmp "$T/in/big" big
cd "$T/in"
find . -depth -print | /usr/bin/cpio -oc > "$T/hp.c" 2> /dev/null
find . -depth -print | /usr/bin/cpio -o > "$T/hp.bin" 2> /dev/null
for f in hp.c hp.bin; do
  eq "$("$X" -t < "$T/$f" 2> /dev/null | sort | tr '\n' '|')" ".|a|big|hard|pipe|soft|sub dir|sub dir/b c|" "the names in HP's archive $f"
  "$X" -i --to-stdout big < "$T/$f" 2> /dev/null | cmp - big
done
# An absolute name is taken as it is only when asked for.
echo "$T/in/a" | "$X" -o > "$T/x.abs" 2> /dev/null
cd "$T/abs"
"$X" -id --no-absolute-filenames < "$T/x.abs" 2> /dev/null
eq "$(cat "./$T/in/a")" "alpha" "an absolute name under --no-absolute-filenames"
# Two failures. Each message begins with the program's name. (An archive that
# ends early is not tried here: cpio then asks the terminal for the next
# volume, and a build has no one to answer.)
rc=0
out=$("$X" -t -F "$T/no-such-archive" < /dev/null 2>&1) || rc=$?
eq "$rc|$out" "2|cpio: Cannot open $T/no-such-archive: No such file or directory" "an archive that is not there"
rc=0
out=$(echo "$T/no-such-file" | "$X" -o 2>&1 > /dev/null) || rc=$?
eq "$rc|$(echo "$out" | head -1)" "2|cpio: $T/no-such-file: Cannot stat: No such file or directory" "a name that is not there"
cd /build/tmp
# The manuals through HP's man pipeline.
for m in man1/cpio.1 man8/rmt.8; do
  tbl -TX "$P/share/man/$m" 2> "$T/err" | neqn 2>> "$T/err" | nroff -man 2>> "$T/err" | col -bx > "$T/man.txt"
  eq "$(wc -l < "$T/err" | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in $m"
done
[ -x "$P/libexec/rmt" ]
echo "NOTE: the times of a symbolic link are not restored on 11.11; cpio leaves them as the link was made"

# The scratch tree, name by name.
for d in in out pass hp; do
  for f in a hard soft pipe big "sub dir/b c"; do
    rm -f "${T:?}/$d/$f"
  done
  rmdir "$T/$d/sub dir" "$T/$d"
done
rm -f "${T:?}/abs$T/in/a"
rmdir "$T/abs$T/in" "$T/abs$T" "$T/abs/build/tmp" "$T/abs/build" "$T/abs"
for f in list0 err same.pl x.bin x.odc x.newc x.crc x.tar x.ustar x.hpbin x.hpodc \
  x.bad hp.c hp.bin x.abs man.txt; do
  rm -f "${T:?}/$f"
done
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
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
# Nor may a program take its name from the 32-bit pstat_getproc.
sh /sd/xfer/tools/depot-pstat.sh "$P"
# Nor may one call the libc iconv with nothing in front of it.
sh /sd/xfer/tools/depot-iconv.sh "$P"
# Nor may one match file names with the libc fnmatch (tools/depot-fnmatch.sh).
sh /sd/xfer/tools/depot-fnmatch.sh "$P"

cp /sd/xfer/recipes/gcpio.psf "$PSF"
for cs in gcpio.configure gcpio.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gcpio-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gcpio-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gcpio-build.status
trap - EXIT

#!/bin/sh
# Build GNU grep 3.12. HP grep has no -A, -B, -o or -r.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/ggrep-build.status' EXIT
VER=3.12
SRC=/build/src/grep-${VER}
STAGE=/build/pkg/ggrep-${VER}
DEPOT=/build/depots/ggrep-${VER}
PSF=/build/src/ggrep.psf
P="$STAGE/opt/ggrep"
T=/build/tmp/ggrep-check.$$
# GCC 9.5.0 from recipes/gcc95. gcc 4.6.1 miscompiles the GNU regex code at
# -O2 on this target: a pattern with a group fails with "Unmatched ( or \(".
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
C99=/build/stage/ggrep-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/grep-${VER}.tar.gz
cd "$SRC"

# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t over the 32-bit libc
# functions (recipes/gpatch). time_t is 32 bits on 11.11, so no year 2038.
# gl_cv_func_snprintf_retval_c99=no is the truth about the libc snprintf, which
# returns -1 when the output does not fit. configure's test cannot see it
# through hpuxc99.h and GCC 9. Here only gnulib's own tests compile the file
# that needs to know, vasnprintf.c.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
# gl_cv_func_fnmatch_posix=no: configure tries the libc fnmatch in the C
# locale, where it is right. With LC_COLLATE in another locale (12 of the 13
# tried) a "?" at the end of a pattern also matches no character, so
# --include='a?' took the file "a". With "no", grep gets gnulib's fnmatch.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99" \
  ./configure --prefix=/opt/ggrep --disable-nls --disable-perl-regexp --disable-year2038 \
  gl_cv_func_snprintf_retval_c99=no gl_cv_func_fnmatch_posix=no
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree.
X="$P/bin/grep"
"$X" --version | head -1
mkdir -p "$T/d/sub"
printf 'alpha\nbeta\ngamma\ndelta\nepsilon\n' > "$T/d/greek.txt"
printf 'one\ntwo\nthree\n' > "$T/d/sub/num.txt"
printf 'two\ndelta\n' > "$T/pat"
eq "$("$X" -A1 -B1 gamma "$T/d/greek.txt" | tr '\n' ' ')" "beta gamma delta " "context lines"
eq "$("$X" -c a "$T/d/greek.txt")" "4" "count"
eq "$("$X" -E '^(alpha|epsilon)$' "$T/d/greek.txt" | tr '\n' ' ')" "alpha epsilon " "extended regexp"
eq "$("$X" -o 'mm*a' "$T/d/greek.txt")" "mma" "only matching"
eq "$("$X" -i -w BETA "$T/d/greek.txt")" "beta" "ignore case, whole word"
eq "$("$X" -rl three "$T/d")" "$T/d/sub/num.txt" "recursive"
eq "$("$X" -h -F -f "$T/pat" "$T/d/greek.txt" "$T/d/sub/num.txt" | tr '\n' ' ')" "delta two " "fixed strings from a file"
eq "$(printf 'abab\nabba\n' | "$X" '\(ab\)\1')" "abab" "back-reference"
# A 20,003-byte line.
awk 'BEGIN { for (i = 0; i < 2000; i++) printf "0123456789"; print "END" }' > "$T/long"
eq "$("$X" -c 'END$' "$T/long")" "1" "long line"
eq "$("$X" -o '89END$' "$T/long")" "89END" "long line, only matching"
rc=0
"$X" -q nomatch "$T/d/greek.txt" || rc=$?
eq "$rc" "1" "exit status with no match"
# egrep and fgrep are scripts that end in "exec grep". With the staged grep
# first on PATH they give GNU answers.
eq "$(PATH="$P/bin:$PATH" "$P/bin/egrep" -o 'lph|et' "$T/d/greek.txt" 2>/dev/null | tr '\n' ' ')" "lph et " "egrep script"
eq "$(printf 'a.b\naxb\n' | PATH="$P/bin:$PATH" "$P/bin/fgrep" -o 'a.b' 2>/dev/null)" "a.b" "fgrep script"
# A "?" must match one character in a locale other than C too.
mkdir "$T/q"
echo hit > "$T/q/a"
echo hit > "$T/q/ab"
eq "$(LC_ALL=en_US.iso88591 "$X" -r -l --include='a?' hit "$T/q" | tr '\n' ' ')" "$T/q/ab " "--include='a?' in en_US.iso88591"
rm -f "$T/d/greek.txt" "$T/d/sub/num.txt" "$T/pat" "$T/long" "$T/q/a" "$T/q/ab"
rmdir "$T/d/sub" "$T/d" "$T/q" "$T"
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
# Nor may a program take its name from the 32-bit pstat_getproc.
sh /sd/xfer/tools/depot-pstat.sh "$P"
# Nor may one match file names with the libc fnmatch (tools/depot-fnmatch.sh).
sh /sd/xfer/tools/depot-fnmatch.sh "$P"

# Last, after the tests above have run the staged scripts: on 11.11 the "grep"
# that egrep and fgrep start is HP's /usr/bin/grep, which stops at -o, -A or
# -r. The packaged copies name their own grep.
for st in egrep:E fgrep:F; do
  f="$P/bin/${st%%:*}"
  o=${st##*:}
  sed "s|^exec grep -$o |exec /opt/ggrep/bin/grep -$o |" "$f" > "$f.new"
  grep "^exec /opt/ggrep/bin/grep -$o " "$f.new" > /dev/null
  cat "$f.new" > "$f"
  rm -f "$f.new"
done

cp /sd/xfer/recipes/ggrep.psf "$PSF"
for cs in ggrep.configure ggrep.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/ggrep-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/ggrep-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/ggrep-build.status
trap - EXIT

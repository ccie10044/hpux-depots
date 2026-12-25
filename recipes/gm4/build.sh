#!/bin/sh
# Build GNU m4 1.4.21. HP's m4 stays m4. This one is gm4, and it is the m4
# that autoconf asks for.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/gm4-build.status' EXIT
VER=1.4.21
SRC=/build/src/m4-${VER}
STAGE=/build/pkg/gm4-${VER}
DEPOT=/build/depots/gm4-${VER}
PSF=/build/src/gm4.psf
P="$STAGE/opt/gm4"
T=/build/tmp/gm4-check.$$
# GCC 9.5.0 from recipes/gcc95. gcc 4.6.1 miscompiles the GNU regex code at
# -O2 on this target, and m4 has it for regexp() and patsubst().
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
# compiled so that all its printf calls go there. The same header puts
# tools/hpuxc99-iconv.c in front of the libc iconv: "m4 --version" converts
# an author's name with it outside a UTF-8 locale, and gnulib resets the
# converter with the call that ends a program here (tools/depot-iconv.sh).
C99=/build/stage/gm4-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/m4-${VER}.tar.gz
cd "$SRC"

# format() hands every integer to printf as "%*.*d" with a precision of -1
# when the macro gave none. C takes a negative precision as no precision. The
# 11.11 printf does too, except that it then ignores the 0 flag, as it must
# for a precision that was given: format(`%05d', 42) came out as "   42". The
# patch leaves the ".*" out of the format when there is no precision.
/usr/bin/patch -p0 < /sd/xfer/recipes/gm4-format-negprec.patch
[ "$(grep -c 'memmove (dot, dot + 2, strlen (dot + 2) + 1);' src/format.c)" = 2 ]
[ ! -f src/format.c.rej ]

# HP's stdio.h declares ftello and fseeko only under _LARGEFILE_SOURCE. Without
# it gnulib declares them itself with a 64-bit off_t over the 32-bit libc
# functions (recipes/gpatch). time_t is 32 bits on 11.11, so no year 2038.
# gl_cv_func_snprintf_retval_c99=no is the truth about the libc snprintf, which
# returns -1 when the output does not fit. configure's test cannot see it
# through hpuxc99.h and GCC 9.
# _PSTAT64: gnulib takes the program's name for its error messages from
# pstat_getproc, and the 32-bit call fails now and then on the 64-bit kernel
# (tools/depot-pstat.sh). The message then begins "?: ".
# --with-syscmd-shell: syscmd() and esyscmd() run a POSIX shell, and on 11.11
# that is /usr/bin/sh. /bin is a link to /usr/bin here, so configure's own
# search would find the same file; the option keeps the answer out of PATH.
# libatomic.a, by its file name: gnulib's lib/glthread/spin.c takes the
# __atomic builtins for any GCC from 4.7 on, without a link test. PA-RISC has
# no compare-and-swap instruction, so GCC makes the builtin a call to
# __atomic_compare_exchange_4, and the link of m4 ended with that symbol
# unsatisfied. -latomic would take libatomic.sl from the compiler's own
# directory, which the depot must not need.
ATOMIC=/opt/gcc95/lib/libatomic.a
[ -f "$ATOMIC" ]
CC="$CC" CFLAGS="-O2" CPPFLAGS="-include $C99/hpuxc99.h -D_LARGEFILE_SOURCE -D_PSTAT64" LDFLAGS="-L$C99" LIBS="-lhpuxc99 $ATOMIC" \
  ./configure --prefix=/opt/gm4 --disable-nls --disable-year2038 \
  --with-syscmd-shell=/usr/bin/sh \
  gl_cv_func_snprintf_retval_c99=no
grep '^#define SYSCMD_SHELL "/usr/bin/sh"$' lib/config.h > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. m4 quotes with a backquote and an
# apostrophe, so every input is a file written from a quoted here-document.
X="$P/bin/m4"
mkdir -p "$T/inc"
eq "$("$X" --version | head -1)" "m4 (GNU M4) $VER" "--version"
# The author's name goes through iconv in the first two of these.
for l in C en_US.iso88591 en_US.utf8; do
  rc=0
  LC_ALL=$l "$X" --version > "$T/v.out" 2>&1 || rc=$?
  eq "$rc" "0" "--version under LC_ALL=$l, exit status"
  eq "$(grep -c 'Seindal' "$T/v.out")" "1" "--version under LC_ALL=$l, the author's line"
done
cat > "$T/a.m4" << 'EOF'
define(`greet', `hello $1')dnl
greet(`world')
eval(2**10) eval(7/2) eval(-7%3) eval(0x1f) eval(1<<20)
format(`%05d|%s|%.2f|%x', 42, `ab', 3.14159, 255)
format(`%05d|%+05d|%-5d|%5.3d|%05x|%05ld|%0*d|%0*.*d|%.0d', 42, 42, 42, 42, 255, 42, 5, 42, 5, -1, 42, 42)
len(`abcdef') index(`abcdef', `cd') substr(`abcdef', 2, 3) translit(`hello', `el', `ip')
regexp(`hello world', `w\(o\)r', `<\1>') patsubst(`abcabc', `b\(c\)', `[\1]')
ifdef(`__gnu__', `gnu', `not gnu')
define(`count', `ifelse($1, 0, `done', `count(decr($1))')')count(1000)
incr(2147483646) eval(2147483647 + 1)
EOF
cat > "$T/a.want" << 'EOF'
hello world
1024 3 -1 31 1048576
00042|ab|3.14|ff
00042|+0042|42   |  042|000ff|00042|00042|00042|42
6 2 cde hippo
<o> a[c]a[c]
gnu
done
2147483647 -2147483648
EOF
rc=0
"$X" "$T/a.m4" > "$T/a.out" 2> "$T/a.err" || rc=$?
if [ "$rc" != 0 ] || [ -s "$T/a.err" ] || ! cmp -s "$T/a.out" "$T/a.want"; then
  echo "SMOKE FAIL: builtins (exit $rc); want on the left, got on the right"
  diff "$T/a.want" "$T/a.out" || true
  cat "$T/a.err"
  exit 1
fi
# The shell behind syscmd() and esyscmd(), and the status it hands back.
cat > "$T/b.m4" << 'EOF'
esyscmd(`echo from-the-shell')dnl
syscmd(`exit 3')sysval
syscmd(`kill -9 $$')sysval
EOF
eq "$("$X" "$T/b.m4" 2> /dev/null | tr '\n' ' ')" "from-the-shell 3 2304 " "esyscmd, syscmd and sysval"
# -I, -D and include().
cat > "$T/inc/i.m4" << 'EOF'
define(`inc_ok', `included')dnl
EOF
cat > "$T/c.m4" << 'EOF'
include(`i.m4')inc_ok name
EOF
eq "$("$X" -I "$T/inc" -Dname=value "$T/c.m4")" "included value" "-I and -D"
# A frozen state file, written and read back. autoconf keeps its macros in one.
"$X" -F "$T/f.m4f" "$T/inc/i.m4"
eq "$(echo inc_ok | "$X" -R "$T/f.m4f")" "included" "frozen state file"
# mkstemp() has to make the file it names.
cat > "$T/d.m4" << EOF
mkstemp(\`$T/tmpXXXXXX')
EOF
f=$("$X" "$T/d.m4")
case "$f" in
  "$T"/tmp??????) ;;
  *) echo "SMOKE FAIL: mkstemp printed [$f]"; exit 1 ;;
esac
if [ ! -f "$f" ]; then
  echo "SMOKE FAIL: mkstemp made no file $f"
  exit 1
fi
rm -f "$f"
# A message starts with the program's name: the name it was started by, or
# the short one the kernel keeps. Never "?" (tools/depot-pstat.sh).
rc=0
"$X" "$T/no-such-file" > "$T/e.out" 2>&1 || rc=$?
eq "$rc" "1" "exit status for a missing input file"
case "$(head -1 "$T/e.out")" in
  "m4: "*|"$X: "*) ;;
  *) echo "SMOKE FAIL: a message begins [$(head -1 "$T/e.out")]"; exit 1 ;;
esac
rm -f "$T/v.out" "$T/a.m4" "$T/a.want" "$T/a.out" "$T/a.err" "$T/b.m4" "$T/inc/i.m4" "$T/c.m4"
rm -f "$T/f.m4f" "$T/d.m4" "$T/e.out"
rmdir "$T/inc"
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
# Nor may a program take its name from the 32-bit pstat_getproc.
sh /sd/xfer/tools/depot-pstat.sh "$P"
# Nor may one call the libc iconv with nothing in front of it.
sh /sd/xfer/tools/depot-iconv.sh "$P"

cp /sd/xfer/recipes/gm4.psf "$PSF"
for cs in gm4.configure gm4.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gm4-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gm4-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gm4-build.status
trap - EXIT

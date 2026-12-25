#!/bin/sh
# Build mksh R59c, the MirBSD Korn shell. HP's sh and ksh are not touched, and
# the depot does not add mksh to /etc/shells.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/mksh-build.status' EXIT
VER=R59c
SRC=/build/src/mksh-${VER}
STAGE=/build/pkg/mksh-${VER}
DEPOT=/build/depots/mksh-${VER}
PSF=/build/src/mksh.psf
P="$STAGE/opt/mksh"
T=/build/tmp/mksh-check.$$
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar
# mandoc turns the manual, which is written with the mdoc macros, into the
# man(7) form that HP's nroff can format. It comes from the tree the mandoc
# recipe staged, or from the installed depot.
MANDOC=/build/pkg/mandoc-1.14.6/opt/mandoc/bin/mandoc
[ -x "$MANDOC" ] || MANDOC=/opt/mandoc/bin/mandoc
if [ ! -x "$MANDOC" ]; then
  echo "REFUSE: no mandoc. Build the mandoc recipe first."
  exit 1
fi

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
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
# The archive unpacks as "mksh", so it gets a directory of its own.
mkdir "$SRC"
"$GTAR" -C "$SRC" -xzf /sd/xfer/src/mksh-${VER}.tgz
cd "$SRC/mksh"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# Build.sh tests the compiler and the system itself and then compiles; mksh
# has no configure and no Makefile. -r: do not format the manual with nroff.
CC="$CC" CFLAGS="-O2" sh ./Build.sh -r > "$SRC/build.out" 2>&1 || {
  tail -n 30 "$SRC/build.out"
  exit 1
}
tail -n 3 "$SRC/build.out"
# Redirections have to work on files over 2 GB. Build.sh finds the switch.
grep '^==> \.\.\. with -D_FILE_OFFSET_BITS=64\.\.\. yes$' "$SRC/build.out" > /dev/null

# Build.sh installs nothing; it prints the commands. The files are put into
# the stage here.
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/mksh"
cp mksh "$P/bin/mksh"
chmod 555 "$P/bin/mksh"
cp dot.mkshrc mksh.faq "$P/share/doc/mksh/"
# The licence is the comment at the head of sh.h. It asks that the terms and
# the copyright notices go with every copy.
perl -ne 'if (/^\/\*-$/) { $on = 1; next } last if $on && /^ \*\/$/; if ($on) { s/^ \* ?//; print }' sh.h \
  > "$P/share/doc/mksh/LICENCE"
grep 'Provided that these terms and disclaimer and all copyright notices' "$P/share/doc/mksh/LICENCE" > /dev/null
grep 'mirabilos' "$P/share/doc/mksh/LICENCE" > /dev/null
# mandoc writes special characters that HP's nroff prints as nothing, among
# them the ones for ^ < > ' and "; tools/man-hpux.pl puts the ASCII signs
# there, and fails for a character it has no sign for.
"$MANDOC" -Tman mksh.1 > mksh.1.raw
perl /sd/xfer/tools/man-hpux.pl -s < mksh.1.raw > "$P/share/man/man1/mksh.1"
grep '^\.TH "MKSH" "1" ' "$P/share/man/man1/mksh.1" > /dev/null
chmod 644 "$P/share/man/man1/mksh.1" "$P/share/doc/mksh/LICENCE" "$P/share/doc/mksh/dot.mkshrc" "$P/share/doc/mksh/mksh.faq"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. Every file of it has a name with a dot in
# it, so that no path built from $T can be a directory of the system.
M="$P/bin/mksh"
mkdir -p "$T"
cd "$T"
eq "$("$M" -c 'print -r -- "$KSH_VERSION"')" "@(#)MIRBSD KSH R59 2020/10/31" "KSH_VERSION"
# The manual, as HP's nroff formats it.
nroff -man "$P/share/man/man1/mksh.1" 2> man.err | col -bx > man.txt
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines nroff -man complained about"
grep 'mksh, sh - MirBSD Korn shell' man.txt > /dev/null
[ "$(wc -l < man.txt)" -gt 5000 ]
# The signs a shell manual cannot do without: a caret, angle brackets and
# the three kinds of quote, each on a line of the page.
grep '= += -= \*= /= %= <<= >>= ^<= ^>= &= ^= |=' man.txt > /dev/null
grep 'standard input is "interactive" if this option is used' man.txt > /dev/null
grep "starts with \`-' or if this option is" man.txt > /dev/null
# The licence comment at the head of the manual came through the conversion.
grep '^\.\\" Provided that these terms and disclaimer and all copyright notices$' "$P/share/man/man1/mksh.1" > /dev/null
grep 'mirabilos <m@mirbsd.org>$' "$P/share/man/man1/mksh.1" > /dev/null

# The language: what a script gets, line for line.
cat > lang.sh << 'EOF'
print -- $((2147483647 + 1))
typeset -i16 h=255; print $h
print $((16#ff + 8#17))
set -A a one two three; print ${#a[*]} ${a[1]}
s=hello.world; print ${s%.*} ${s#*.} ${s//o/0} ${#s} ${s:6:5}
[[ foo.c == *.c ]] && print glob
[[ abc < abd ]] && print less
x=$(print -r -- a b c | wc -w); print $((x))
function f { typeset v=$1; print "f:$v"; return 3; }
f arg; print $?
case x in (x) print case ;; esac
integer n=0; while ((n < 3)); do ((n++)); done; print $n
print -r -- $'a\tb' | tr '\t' '+'
set -o pipefail; false | true; print $?
set +o pipefail; false | true; print $?
print -u2 err 2>&1
cat <<-EOT
	here $n
	EOT
typeset -u up=abc; print $up
typeset -Z5 z=42; print $z
x=$'\303\244\303\266'
set -U; print ${#x}
set +U; print ${#x}
whence -v print
kill -l 15
cat |&
print -p through the co-process
exec 3>&p; exec 3>&-
read -p line; print "$line"
trap 'print bye' EXIT
EOF
cat > lang.want << 'EOF'
-2147483648
16#ff
270
3 two
hello world hell0.w0rld 11 world
glob
less
3
f:arg
3
case
3
a+b
1
0
err
here 3
ABC
00042
2
4
print is a shell builtin
TERM
through the co-process
bye
EOF
rc=0
"$M" lang.sh > lang.out 2> lang.err || rc=$?
if [ "$rc" != 0 ] || ! cmp lang.out lang.want > /dev/null || [ -s lang.err ]; then
  echo "SMOKE FAIL: mksh lang.sh (exit $rc); want on the left, got on the right"
  diff lang.want lang.out || true
  cat lang.err
  exit 1
fi
rc=0
"$M" -c 'exit 7' || rc=$?
eq "$rc" "7" "exit status"
# A syntax error is one, and says where.
rc=0
"$M" -c 'if true; then' 2> syn.err || rc=$?
eq "$rc" "1" "exit status of a syntax error"
grep 'syntax error' syn.err > /dev/null
# The sample start-up file of the archive is read without a complaint.
"$M" -n "$P/share/doc/mksh/dot.mkshrc"
eq "$("$M" -c 'case $RANDOM in (+([0-9])) print number ;; esac')" "number" "RANDOM"
"$M" -c 'ulimit -a' > ulimit.out
grep -c . ulimit.out > /dev/null

# A file over 4 GB: one byte behind a hole of 5 GB. The shell has to see that
# it is not empty and append to it.
perl -e 'open(my $f, ">", $ARGV[0]) or die; seek($f, 5368709120, 0) or die; print $f "x"; close($f) or die;' "$T/sparse.dat"
eq "$("$M" -c '[[ -s sparse.dat ]] && print big')" "big" "test -s on a file over 4 GB"
"$M" -c 'print more >> sparse.dat'
eq "$(ls -l sparse.dat | awk '{ print $5 }')" "5368709126" "size after an append to a file over 4 GB"
rm -f "${T:?}/sparse.dat"

cd "$SRC"
for f in man.err man.txt lang.sh lang.want lang.out lang.err syn.err ulimit.out; do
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
# mksh formats with its own shf_vfprintf(). This reports a libc format that
# 11.11 does not have, should one be there.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/mksh.psf "$PSF"
for cs in mksh.configure mksh.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/mksh-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/mksh-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/mksh-build.status
trap - EXIT

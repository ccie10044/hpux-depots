#!/bin/sh
# Build zsh 5.9.3 against /opt/ncurses. Run as root on ama-hpux00.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/zsh-build.status' EXIT
VER=5.9.3
SRC=/build/src/zsh-${VER}
STAGE=/build/pkg/zsh-${VER}
DEPOT=/build/depots/zsh-${VER}
PSF=/build/src/zsh.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
NC=/opt/ncurses
# gzip/gunzip live in /usr/contrib/bin; SSH PATH does not include it.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# The source comes as .tar.xz only; xz is the one from the xz depot.
/usr/local/bin/xz -dc /sd/xfer/src/zsh-${VER}.tar.xz | "$GTAR" -C /build/src -xf -
cd "$SRC"
# A \u escape ended with "cannot do charset conversion (iconv failed)" in
# every locale. zsh asks iconv for a converter from UCS-4BE, which the 11.11
# iconv does not have, and it knows a UTF-8 locale by the codeset name UTF-8,
# which HP-UX spells utf8. The patch gives iconv UTF-8 and takes both names.
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd Src && /usr/bin/patch -p0 utils.c < /sd/xfer/recipes/zsh-utf8-escape.patch) || exit 1
grep 'iconv_open(codesetstr, "UTF-8")' Src/utils.c > /dev/null
# Four things about a pty are different on 11.11, and zsh's pty module
# (zsh/zpty) gets a change for each. When the slave closes, the master gets
# one read of 0 bytes and the next read waits for ever; zsh read twice, and
# "zpty -r" on a command that had ended without output did not come back.
# There is no TIOCSCTTY, so the command had no controlling terminal: no
# /dev/tty, and no job control in a shell under the pty. F_SETFL refuses
# O_NDELAY together with O_NONBLOCK, so "zpty -b" left the pty blocking. And
# a new pty has the settings of a terminal that nothing has set up: the
# eighth bit of every input byte is cleared, '#' erases a character, '@'
# erases the line, the interrupt key is DEL and there is no suspend key. A
# line with '#' or '@' in it, or with a character outside ASCII, did not
# reach the command as it was written. The patch also ends a buffer that
# "zpty -r" handed back unwritten when the command had finished.
(cd Src/Modules && /usr/bin/patch -p0 zpty.c < /sd/xfer/recipes/zsh-zpty-hpux.patch) || exit 1
grep '|| r == 0' Src/Modules/zpty.c > /dev/null
grep 'defined(TIOCSCTTY)' Src/Modules/zpty.c > /dev/null
grep '^# define NONBLOCK O_NONBLOCK' Src/Modules/zpty.c > /dev/null
grep 'c_iflag &= ~ISTRIP' Src/Modules/zpty.c > /dev/null
# configure finds no working mmap on 11.11 (it wants a mapping at a fixed
# address), so the mapfile module reads a file with readoutput(), a function
# of the shell. zsh 5.9 exported that function and 5.9.1 made it static: the
# module no longer links. The patch exports it again.
(cd Src && /usr/bin/patch -p0 exec.c < /sd/xfer/recipes/zsh-mapfile-readoutput.patch) || exit 1
[ "$(grep -c '^mod_export LinkList$' Src/exec.c)" = 1 ]
# The 11.11 libc iconv() ends the program with a memory fault when its input
# pointer is null. zsh 5.9 makes no such call. It gets tools/hpuxc99-iconv.c
# all the same, so that depot-iconv.sh can say so for the next version too.
C99=/build/stage/zsh-hpuxc99
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" -fno-tree-sra

SHLIB_PATH="${NC}/lib${SHLIB_PATH:+:$SHLIB_PATH}"
export SHLIB_PATH
# HP's gamma() is lgamma(): gamma(5) in zsh/mathfunc was 3.178, the logarithm
# of 24. zsh has a second way, exp(lgamma(x)) with the sign from signgam, and
# takes it when configure finds signgam. configure looks for a function of
# that name. signgam is a variable in libm, so the answer is given here.
CC="$CC" CFLAGS="$OPT" \
  CPPFLAGS="-I${NC}/include -Diconv=hpux_iconv" \
  LDFLAGS="-L${NC}/lib -Wl,+b,${NC}/lib -L$C99" \
  LIBS="-lhpuxc99" \
  ac_cv_func_signgam=yes \
  ./configure --prefix=/opt/zsh \
    --enable-multibyte \
    --with-term-lib="ncursesw ncurses" \
    --disable-gdbm \
    --with-tcsetpgrp
grep '^#define HAVE_SIGNGAM 1' config.h > /dev/null
# configure's test builds of a loadable module fail here: it runs HP's ld
# with -shared and with the -Wl,+b option from LDFLAGS, and ld takes neither.
# It then builds a zsh that cannot load a module from a file and leaves every
# module that is normally a file of its own out of the build: 24 of the 39.
# These 18 are linked into the shell. "load" is each module's own default,
# but for deltochar: a linked-in module is given its dependency only with
# load=yes, and without it "zmodload zsh/deltochar" in a shell that has not
# loaded zle ends with a memory fault. Nothing of deltochar loads by itself.
# Still not built: attr and cap (no such system interface here), db/gdbm and
# pcre (no such library here), example, and newuser, which starts a setup
# dialog for a user who has no startup files.
for m in clone curses files mapfile mathfunc nearcolor regex net/socket \
    stat system net/tcp zftp zprof zpty zselect deltochar param/private watch; do
  case $m in param/private|watch|deltochar) load=yes ;; *) load=no ;; esac
  grep "^name=zsh/$m modfile=[^ ]* link=no auto=yes load=no" config.modules > /dev/null
  sed "s|^\(name=zsh/$m modfile=[^ ]* \)link=no auto=yes load=no|\1link=static auto=no load=$load|" \
    config.modules > config.modules.new
  mv config.modules.new config.modules
done
[ "$(grep -c ' link=static ' config.modules)" = 33 ]
grep '^S\["CFLAGS"\]=.*-fno-tree-sra' config.status > /dev/null
"$MAKE" prep
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/zsh/bin/zsh"
"$STAGE/opt/zsh/bin/zsh" --version

# The escape, from the staged program. Each test is a script of its own:
# HP's sh ends a quoted string at a quote inside backquotes.
Z="$STAGE/opt/zsh/bin/zsh"
T=/build/tmp/zsh-check.$$
mkdir -p "$T"
cat > "$T/a.zsh" << 'EOF'
print '<\u0041>'
printf '%s\n' $'<\u0042>'
EOF
cat > "$T/e.zsh" << 'EOF'
print -n '\u00e9' | od -b | sed -n 1p
EOF
out=$(LC_ALL=C "$Z" -f "$T/a.zsh")
echo "u0041 and u0042 in C:" $out
[ "$out" = "<A>
<B>" ]
out=$(LC_ALL=en_US.iso88591 "$Z" -f "$T/e.zsh")
echo "u00e9 in en_US.iso88591: $out"
echo "$out" | grep '^0000000 351 *$' > /dev/null
out=$(LC_ALL=en_US.utf8 "$Z" -f "$T/e.zsh")
echo "u00e9 in en_US.utf8: $out"
echo "$out" | grep '^0000000 303 251 *$' > /dev/null
sh /sd/xfer/tools/depot-iconv.sh "$STAGE/opt/zsh"
# zsh 5.9 left the array of a tied pair half unset after "unset": the next
# use read memory that was never an array, and the shell ended with a memory
# fault, in its own test D04parameter too. 5.9.1 has the fix. The three
# anonymous functions leave used memory where that read lands.
cat > "$T/t.zsh" << 'EOF'
f() {
  local STRING=a:b
  typeset -T STRING string
  unset string
  STRING=x:y:z
  print "$STRING $+string $#string"
}
for i in 1 2 3; do () { local -a junk; junk=(${(kv)options}); true }; done
f
EOF
out=$("$Z" -f "$T/t.zsh")
echo "tied pair after unset of the array: $out"
[ "$out" = "x:y:z 0 0" ]
# Each linked-in module loads in a shell of its own, and four of them work.
# gamma(5) is 24.
for m in clone curses files mapfile mathfunc nearcolor regex net/socket \
    stat system net/tcp zftp zprof zpty zselect deltochar param/private watch; do
  "$Z" -f -c "zmodload zsh/$m"
done
cat > "$T/m.zsh" << 'EOF'
zmodload zsh/mathfunc zsh/stat zsh/zpty zsh/mapfile
zstat -H h /etc/passwd
zpty p 'echo pty-ok'
zpty -r p line
zpty -d p
print "$(( int(sqrt(16)) )) $(( int(gamma(5) + 0.5) )) $(( h[size] > 0 )) ${line%%[^a-z-]*} ${mapfile[$0]%%$'\n'*}"
EOF
out=$("$Z" -f "$T/m.zsh")
echo "mathfunc, stat, zpty and mapfile: $out"
[ "$out" = "4 24 1 pty-ok zmodload zsh/mathfunc zsh/stat zsh/zpty zsh/mapfile" ]
# The four changes to the pty module: the end of a command that printed
# nothing is seen (status 2), the command has a controlling terminal, a
# read from a non-blocking pty with nothing to read comes back at once
# (status 1), and a line with a character outside ASCII, an '@' and a '#'
# arrives whole on a pty that has control-C, DEL, control-U and control-Z
# for its four keys. The first of these waited for ever before the change,
# so the check runs beside a clock.
cat > "$T/p.zsh" << 'EOF'
zmodload zsh/zpty
zpty a 'exit 0'
zpty -r a
print "end seen: $?"
zpty -d a
zpty b ': < /dev/tty && echo has-tty'
zpty -r b line
print "tty: ${line%%[^a-z-]*}"
zpty -d b
zpty -b c 'sleep 3'
zpty -r c line
print "nothing to read: $?"
zpty -d c
s=$'caf\xc3\xa9 user@host a#b'
zpty d 'echo ready; IFS= read -r line; [[ $line == $s ]] && echo whole-line'
zpty -r d line
zpty -w d $s
zpty -r d line
print "line: ${line%%[^a-z-]*}"
zpty -d d
zpty e 'stty -a | tr ";" "\n" | grep -c -E "(intr = \^C|erase = DEL|kill = \^U|susp = \^Z)"'
zpty -r e line
print "keys: ${line%%[^0-9]*}"
zpty -d e
EOF
"$Z" -f "$T/p.zsh" > "$T/p.out" 2>&1 &
zp=$!
n=0
while kill -0 $zp 2> /dev/null && [ $n -lt 60 ]; do sleep 1; n=$((n+1)); done
if kill -0 $zp 2> /dev/null; then
  kill $zp
  echo "zpty: the check did not end in 60 s"
  exit 1
fi
out=$(cat "$T/p.out")
echo "zpty:" $out
[ "$out" = "end seen: 2
tty: has-tty
nothing to read: 1
line: whole-line
keys: 4" ]
rm -f "$T/a.zsh" "$T/e.zsh" "$T/t.zsh" "$T/m.zsh" "$T/p.zsh" "$T/p.out"
rmdir "$T"

cp /sd/xfer/recipes/zsh.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in zsh.configure zsh.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/zsh-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/zsh-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/zsh-build.status
trap - EXIT

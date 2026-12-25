#!/bin/sh
# Build Vim 9.2.1584 for the console: huge features, ncurses linked in, no X, no interpreters. HP's vi stays vi.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/vim-build.status' EXIT
VER=9.2.1584
# The runtime directory carries the major and minor number only.
RT=vim92
SRC=/build/src/vim-${VER}
STAGE=/build/pkg/vim-${VER}
DEPOT=/build/depots/vim-${VER}
PSF=/build/src/vim.psf
P="$STAGE/opt/vim"
T=/build/tmp/vim-check.$$
# GCC 9.5.0 from recipes/gcc95. Vim needs C99, and it has two regular
# expression engines of its own; gcc 4.6.1 miscompiles the GNU one at -O2.
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# ncurses 6.6 is compiled with -fno-tree-sra and the installed 6.5 was not
# (README, the word load through a byte pointer). Until 6.6 is installed, its
# staged tree is the one to link. Both read /opt/ncurses/share/terminfo.
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
STATIC=/build/stage/vim-static-libs

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/vim-${VER}.tar.gz
cd "$SRC"

# A job that Vim starts on a pty (:terminal, job_start() with "pty") had no
# controlling terminal and a terminal nothing had set up: 11.11 has no
# TIOCSCTTY, and Vim opens the slave with O_NOCTTY before it forks. The patch
# opens the slave once more in the child, after setsid(), clears ISTRIP and
# sets the four keys (README, Pseudo-terminals). Checked below.
# HP's sh does not stop a "set -e" script at a failed ( ... ), hence the
# "|| exit 1".
(cd src && /usr/bin/patch -p0 os_unix.c < /sd/xfer/recipes/vim-job-pty-hpux.patch) || exit 1
grep 'hpux_tio.c_iflag &= ~ISTRIP' src/os_unix.c > /dev/null
# vimtutor asks mktemp for its copy of the lesson, and HP's mktemp prints a
# name anyone can predict and creates nothing (tools/depot-mktemp.sh). It
# also looks for "vim" and then "vi" on PATH, and "vi" is HP's. The patch
# takes the directory the script makes for itself and names /opt/vim/bin/vim.
(cd src && /usr/bin/patch -p0 vimtutor < /sd/xfer/recipes/vim-vimtutor-hpux.patch) || exit 1
grep '^seq="/opt/vim/bin/vim"$' src/vimtutor > /dev/null
grep '^TUTORCOPY=none$' src/vimtutor > /dev/null

# "make install" copies runtime/macros and runtime/tools and then deletes,
# recursively, every *.info (an Amiga icon) and every CVS or AAPDIR directory
# it finds in the copies. Eleven *.info files are in the archive. Moved out of
# the two trees, they are not copied, and that delete has nothing to run on.
mkdir "$SRC/amiga-info"
n=0
for f in $(find runtime/macros runtime/tools \( -name CVS -o -name AAPDIR -o -name '*.info' \) -print); do
  n=$((n + 1))
  mv "$f" "$SRC/amiga-info/$n-$(basename "$f")"
done
left=$(find runtime/macros runtime/tools \( -name CVS -o -name AAPDIR -o -name '*.info' \) -print)
if [ -n "$left" ]; then
  echo "still in the runtime tree: $left"
  exit 1
fi

# ncurses goes into the program: a directory that holds the archive and not
# libncursesw.sl is what makes ld take the archive for -lncursesw.
[ -f "$NC/lib/libncursesw.a" ]
echo "ncurses from $NC"
mkdir -p "$STATIC"
rm -f "$STATIC/libncursesw.a"
ln -s "$NC/lib/libncursesw.a" "$STATIC/libncursesw.a"

mkdir -p "$T"
# channel.c uses socklen_t (line 691) and declares a struct sockaddr_storage
# (line 4465), and configure has no test for either. If <sys/socket.h> here
# lacks one, an int or a sockaddr_in stands in: Vim reads only the address
# family out of the structure, and with IPv6 off (below) it listens on AF_INET
# and AF_UNIX sockets only.
cat > "$T/ss.c" << 'EOF'
#include <sys/types.h>
#include <sys/socket.h>
struct sockaddr_storage ss;
int f(void) { return ss.ss_family; }
EOF
cat > "$T/sl.c" << 'EOF'
#include <sys/types.h>
#include <sys/socket.h>
socklen_t sl;
EOF
SOCKDEF=
if "$CC" -c -o "$T/ss.o" "$T/ss.c"; then
  echo "struct sockaddr_storage: in <sys/socket.h>"
else
  echo "struct sockaddr_storage: not in <sys/socket.h>, a sockaddr_in stands in"
  SOCKDEF="-Dsockaddr_storage=sockaddr_in -Dss_family=sin_family"
fi
if "$CC" -c -o "$T/sl.o" "$T/sl.c"; then
  echo "socklen_t: in <sys/socket.h>"
else
  echo "socklen_t: not in <sys/socket.h>, an int stands in"
  SOCKDEF="$SOCKDEF -Dsocklen_t=int"
fi
rm -f "$T/ss.c" "$T/ss.o" "$T/sl.c" "$T/sl.o"

cd "$SRC/src"
# --with-features=huge is the default; it is what gives :terminal.
# --without-local-dir: nothing from /usr/local/include or /usr/local/lib.
# --disable-nls: no libintl here, and the messages stay English.
# vim_cv_ipv6_networking=no: socket() refuses AF_INET6 on this kernel, so the
#   channel code resolves names with gethostbyname and not with getaddrinfo.
# vim_cv_terminfo=yes vim_cv_tgetent=zero: both are facts about ncurses.
#   configure finds them by running a program, and the second answer depends
#   on whether /opt/ncurses/share/terminfo is there on the day of the build.
# ac_cv_header_iconv_h=no: Vim without iconv. Vim asks for "utf-8" and
#   "latin1", the 11.11 iconv_open knows "utf8" and "iso88591" (recipes/zsh),
#   so no converter would open; and after the first one that did, Vim makes
#   the call with a null input pointer that ends a program here
#   (tools/depot-iconv.sh). Vim converts between UTF-8, Latin-1 and the UCS
#   forms with code of its own.
CC="$CC" CFLAGS="-O2" CPPFLAGS="-I$NC/include $SOCKDEF" LDFLAGS="-L$STATIC" \
  ./configure --prefix=/opt/vim --with-features=huge \
  --enable-gui=no --without-x --without-wayland \
  --enable-multibyte --enable-terminal \
  --disable-nls --disable-netbeans --disable-xsmp \
  --disable-gpm --disable-sysmouse --disable-acl \
  --disable-selinux --disable-smack --disable-xattr \
  --disable-canberra --disable-libsodium \
  --without-local-dir --with-tlib=ncursesw \
  vim_cv_ipv6_networking=no vim_cv_terminfo=yes vim_cv_tgetent=zero \
  ac_cv_header_iconv_h=no
# What configure found, for whoever reads the log of a first build.
grep -E '^(CC|CFLAGS|CPPFLAGS|LDFLAGS|LIBS|LINK_AS_NEEDED)[[:space:]]*=' auto/config.mk || true
grep -E '^#define (PTYRANGE|HAVE_(SVR4_PTYS|SETENV|UNSETENV|PUTENV|SELECT|POLL_H|SYS_SELECT_H|SIGALTSTACK|SIGSTACK|ST_BLKSIZE|NANOSLEEP|USLEEP|DLOPEN|SHL_LOAD|ISNAN|ISINF|STDINT_H|DIRFD|FLOCK|MKDTEMP|TERMIOS_H|STROPTS_H|SYS_PTEM_H|ICONV|TIMER_CREATE|CLOCK_GETTIME))' auto/config.h || true
grep '^#define FEAT_TERMINAL 1' auto/config.h > /dev/null
grep '^#define FEAT_JOB_CHANNEL 1' auto/config.h > /dev/null
grep '^LIBS.*-lncursesw' auto/config.mk > /dev/null
if grep '^#define HAVE_ICONV_H' auto/config.h; then
  echo "configure took iconv.h"
  exit 1
fi
# configure tries -liconv before libc, whatever it was told about the header.
if grep '^LIBS.*-liconv' auto/config.mk; then
  echo "configure found a libiconv"
  exit 1
fi
"$MAKE" -j1
# The lines "configure" could not print: which libraries link.sh dropped.
[ ! -f auto/link.sed ] || cat auto/link.sed
# installvim and installtools are "install" without its last step, which
# puts gvim icons and two .desktop files under share/.
# STRIP=true: the gates below read the symbol table.
"$MAKE" installvim installtools DESTDIR="$STAGE" STRIP=true

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree, with no terminal: every run is silent Ex
# mode with its input from /dev/null.
X="$P/bin"
for f in bin/vim bin/xxd bin/vimtutor share/man/man1/vim.1 share/man/man1/vimdiff.1 \
    share/man/man1/vimtutor.1 share/man/man1/xxd.1 share/vim/$RT/defaults.vim \
    share/vim/$RT/doc/tags share/vim/$RT/syntax/syntax.vim; do
  if [ ! -f "$P/$f" ]; then
    echo "SMOKE FAIL: no $f in the stage"
    exit 1
  fi
done
[ -h "$X/vimdiff" ]
cd "$T"
"$X/vim" --version < /dev/null > "$T/version.out"
sed -n 1,2p "$T/version.out"
eq "$(sed -n 1p "$T/version.out" | cut -c1-21)" "VIM - Vi IMproved 9.2" ":version, first line"
grep "^Included patches: .*${VER##*.}\$" "$T/version.out" > /dev/null
# The runtime the program looks for when nothing tells it.
grep 'fall-back for $VIM: "/opt/vim/share/vim"' "$T/version.out" > /dev/null
feat=" $(tr -s ' ' '\n' < "$T/version.out" | grep '^[-+][a-zA-Z0-9_/]*$' | tr '\n' ' ')"
for w in +multi_byte +terminal +job +channel +terminfo +syntax +eval +float \
    -iconv -gettext -X11 -xterm_clipboard -mouse_gpm -sodium -xattr \
    -netbeans_intg -perl -python3 -ruby -lua -tcl; do
  case "$feat" in
    *" $w "*) ;;
    *) echo "SMOKE FAIL: :version does not list $w"; exit 1 ;;
  esac
done
# :version says +acl in every Unix build: os_unix.h defines HAVE_ACL whether or
# not configure found one of the three kinds. --disable-acl is checked in
# config.h, where none of the kinds may be defined.
eq "$(grep -c -E '^#define HAVE_(POSIX|SOLARIS|SOLARIS_ZFS|AIX)_ACL' "$SRC/src/auto/config.h" || true)" "0" "ACL kinds in config.h"

# Edit a file, substitute with each of the two engines, write, compare. This
# run has a swap file, as an editor on a terminal has.
printf 'alpha 12\nbeta 345\ngamma\n' > "$T/in.txt"
printf '12 alpha\n345 beta\n<gamma>\n' > "$T/want.txt"
rc=0
"$X/vim" -u NONE -i NONE -N -es \
  -c 'set regexpengine=1' -c '%s/\v^(\a+) (\d+)$/\2 \1/' \
  -c 'set regexpengine=2' -c '%s/^g[a-m]\{4}$/<&>/' \
  -c 'wq' "$T/in.txt" < /dev/null || rc=$?
eq "$rc" "0" "vim -es exit status after two substitutes"
cmp "$T/in.txt" "$T/want.txt"

# /opt/vim is not there before swinstall. VIMRUNTIME names the staged runtime.
VIMRUNTIME="$P/share/vim/$RT"
export VIMRUNTIME
cat > "$T/t.vim" << 'EOF'
let g:r = []
func Add(name, val)
  call add(g:r, a:name . '=' . a:val)
endfunc
try
  set encoding=utf-8 shell=/usr/bin/sh
  for f in ['multi_byte', 'terminal', 'job', 'channel', 'terminfo', 'syntax', 'float', 'iconv', 'gui_running']
    call Add('has_' . f, has(f))
  endfor
  for e in [1, 2]
    let &regexpengine = e
    call Add('re' . e . '_group', substitute('foo123bar', '\v(\a+)(\d+)(\a+)', '\3\2\1', ''))
    call Add('re' . e . '_bracket', matchstr('xyz-42', '[0-9]\+$'))
    call Add('re' . e . '_anchor', 'abc' =~# '^a.c$')
    call Add('re' . e . '_alt', substitute('cat dog', '\(cat\|dog\)', '<\1>', 'g'))
    call Add('re' . e . '_count', substitute('a1b22c', '\d\{2,}', '#', ''))
    call Add('re' . e . '_mb', substitute("a\u00e9b", '\%u00e9', 'E', ''))
    call Add('re' . e . '_nomatch', 'abc' =~# '^b')
  endfor
  set regexpengine=0
  call Add('mb_chars', strchars("a\u00e9\u4e2d"))
  call Add('mb_bytes', strlen("a\u00e9\u4e2d"))
  call Add('mb_width', strdisplaywidth("\u4e2d"))
  call Add('mb_upper', char2nr(toupper("\u00e9")))
  call Add('mb_latin1', strlen(iconv("\u00e9", 'utf-8', 'latin1')))
  call Add('float_fmt', printf('%.3f', 3.14159))
  call Add('float_e', printf('%.2e', 12345.678))
  call Add('float_str', string(0.5 + 0.25))
  call Add('float_sqrt', printf('%.4f', sqrt(2.0)))
  call Add('float2nr', float2nr(1.0e9 + 0.5))
  call Add('str2float', string(str2float('1.5e3')))
  call Add('float_nan', isnan(0.0 / 0.0))
  call Add('float_inf', string(abs(-1.0 / 0.0)))
  call Add('nr64', 9223372036854775807)
  call Add('nr64_mul', 3000000000 * 3)
  call Add('nr64_div', (9000000000 / 7) . ' ' . (9000000000 % 7))
  call Add('nr64_fmt', printf('%d %x', 4294967296, 4294967296))
  call Add('system', substitute(system('echo shell-ok'), '\n', '', 'g'))
  let $VIMSMOKE = 'set'
  call Add('setenv', substitute(system('echo $VIMSMOKE'), '\n', '', 'g'))
  call Add('tempdir', filewritable(fnamemodify(tempname(), ':h')))
  call Add('xdiff', substitute(diff(['abc', 'def'], ['abc', 'xef']), '\n', '|', 'g'))
  filetype on
  syntax on
  edit t.c
  call Add('filetype', &filetype)
  call Add('syntax', get(b:, 'current_syntax', 'none'))
  help
  call Add('help', expand('%:t'))
  help :substitute
  call Add('helptag', expand('%:t'))
catch
  call add(g:r, 'EXCEPTION ' . v:exception . ' at ' . v:throwpoint)
endtry
call writefile(g:r, 'r.out')
qa!
EOF
cat > "$T/r.want" << 'EOF'
has_multi_byte=1
has_terminal=1
has_job=1
has_channel=1
has_terminfo=1
has_syntax=1
has_float=1
has_iconv=0
has_gui_running=0
re1_group=bar123foo
re1_bracket=42
re1_anchor=1
re1_alt=<cat> <dog>
re1_count=a1b#c
re1_mb=aEb
re1_nomatch=0
re2_group=bar123foo
re2_bracket=42
re2_anchor=1
re2_alt=<cat> <dog>
re2_count=a1b#c
re2_mb=aEb
re2_nomatch=0
mb_chars=3
mb_bytes=6
mb_width=2
mb_upper=201
mb_latin1=1
float_fmt=3.142
float_e=1.23e+04
float_str=0.75
float_sqrt=1.4142
float2nr=1000000000
str2float=1500.0
float_nan=1
float_inf=inf
nr64=9223372036854775807
nr64_mul=9000000000
nr64_div=1285714285 5
nr64_fmt=4294967296 100000000
system=shell-ok
setenv=set
tempdir=2
xdiff=@@ -2 +2 @@|-def|+xef|
filetype=c
syntax=c
help=help.txt
helptag=change.txt
EOF
rc=0
"$X/vim" -u NONE -i NONE -N -n -es -S "$T/t.vim" < /dev/null || rc=$?
if ! cmp -s "$T/r.out" "$T/r.want"; then
  echo "SMOKE FAIL: vim -es -S t.vim (exit $rc); want on the left, got on the right"
  diff "$T/r.want" "$T/r.out" || true
  exit 1
fi
eq "$rc" "0" "vim -es -S t.vim exit status"

# A job on a pty has a controlling terminal, and the four keys are set (the
# patch above). The job reads nothing. Vim takes what it prints in a callback,
# between sleeps: a ch_read() that waits spins without end on a pty once the
# job is gone (seen with Vim 8.2 on Linux; channel_read_block() in 9.2 is the
# same code).
cat > "$T/pty.vim" << 'EOF'
let g:out = ''
func Out(ch, msg)
  let g:out .= a:msg
endfunc
try
  let j = job_start(['/usr/bin/sh', '-c', ': < /dev/tty && echo has-tty; stty -a | tr ";" "\n" | grep -c -E "(intr = \^C|erase = DEL|kill = \^U|susp = \^Z)"'], {'pty': 1, 'out_mode': 'raw', 'out_cb': 'Out'})
  let n = 0
  let after = 0
  while n < 300 && after < 5
    sleep 100m
    if job_status(j) !=# 'run'
      let after += 1
    endif
    let n += 1
  endwhile
catch
  let g:out .= "\nEXCEPTION " . v:exception . ' at ' . v:throwpoint
endtry
call writefile(split(substitute(g:out, "\r", '', 'g'), "\n"), 'pty.out')
qa!
EOF
"$X/vim" -u NONE -i NONE -N -n -es -S "$T/pty.vim" < /dev/null > "$T/pty.log" 2>&1 &
vp=$!
n=0
while kill -0 $vp 2> /dev/null && [ $n -lt 60 ]; do
  sleep 1
  n=$((n + 1))
done
if kill -0 $vp 2> /dev/null; then
  kill $vp
  echo "SMOKE FAIL: the pty job check did not end in 60 s"
  exit 1
fi
[ -f "$T/pty.out" ] || { echo "SMOKE FAIL: the pty job check wrote nothing"; cat "$T/pty.log"; exit 1; }
eq "$(tr '\n' ' ' < "$T/pty.out")" "has-tty 4 " "pty job: controlling terminal and keys"

# xxd, both ways.
"$X/xxd" "$T/want.txt" > "$T/hex"
eq "$(sed -n 1p "$T/hex" | cut -c1-9)" "00000000:" "xxd offset"
"$X/xxd" -r "$T/hex" > "$T/back"
cmp "$T/want.txt" "$T/back"
eq "$(printf 'AB\n' | "$X/xxd" -p)" "41420a" "xxd -p"
eq "$(printf '41420a\n' | "$X/xxd" -r -p)" "AB" "xxd -r -p"
unset VIMRUNTIME
cd "$SRC"
rm -f "$T/version.out" "$T/in.txt" "$T/want.txt" "$T/t.vim" "$T/r.want" "$T/r.out"
rm -f "$T/pty.vim" "$T/pty.log" "$T/pty.out" "$T/hex" "$T/back"
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, not from /opt/ncurses, and not from the compiler's directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Vim formats with code of its own (vim_snprintf) and is not linked with
# hpuxc99.c. This reports a program that holds a C99-only format and calls
# the libc printf family.
sh /sd/xfer/tools/depot-printf.sh "$P"
# Built without iconv: no program may import the libc one.
sh /sd/xfer/tools/depot-iconv.sh "$P"
sh /sd/xfer/tools/depot-fnmatch.sh "$P"
# vimtutor is the one script: no HP mktemp, and no sibling by its bare name.
sh /sd/xfer/tools/depot-mktemp.sh "$P"
sh /sd/xfer/tools/depot-names.sh "$P"
# /opt has less room than this. See the README row before swinstall.
du -sk "$P"

cp /sd/xfer/recipes/vim.psf "$PSF"
for cs in vim.configure vim.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/vim-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/vim-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/vim-build.status
trap - EXIT

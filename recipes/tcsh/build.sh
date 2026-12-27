#!/usr/bin/sh
# tcsh 6.24.16 for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0: the C shell with
# command line editing, completion and history search. Runs as root on
# ama-hpux00.
#
# Source: https://astron.com/pub/tcsh/tcsh-6.24.16.tar.gz
# Upstream publishes no checksum. The files are the same as those of the tag
# TCSH6_24_16 of https://github.com/tcsh-org/tcsh (compared with diff -r).
#
# ncurses is linked in, for the terminal types HP-UX does not know. Messages
# are English only (--disable-nls-catalogs); NLS itself stays on, because UTF-8
# in the command line depends on it. The package's own suite is not run: its
# driver removes directory trees. This does not touch /usr/bin/csh.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/tcsh-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=6.24.16
TARSUM=4208cf4630fb64d91d81987f854f9570a5a0e8a001a92827def37d0ed8f37364
TARBALL=/sd/xfer/src/tcsh-6.24.16.tar.gz
SRC=/build/src/tcsh-6.24.16
STAGE=/build/pkg/tcsh-${VER}
DEPOT=/build/depots/tcsh-${VER}
PSF=/build/src/tcsh.psf
PREFIX=/opt/tcsh
P="$STAGE$PREFIX"
X="$P/bin/tcsh"
DOC="$P/share/doc/tcsh"
T=/build/tmp/tcsh-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
C99=/build/src/tcsh-hpuxc99
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/tcsh.psf $R/tcsh.configure $R/tcsh.unconfigure $TOOLS/hpuxc99.sh "$NC/lib/libncursesw.a" "$TM" $R/tcsh-tty.sh; do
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

# The C99 printf for this libc (tools/hpuxc99.c), built by its own script.
[ ! -d "$C99" ] || mv "$C99" "$C99.old.$$"
sh $TOOLS/hpuxc99.sh "$C99" "$CC"
cd "$SRC"
echo "== configure: $(date)"
# The libc has no strcasestr(); tcsh looks for the names of character sets with
# it, which are ASCII.
cat > "$SRC/strcasestr.h" << 'EOF'
static __inline__ int lower_ascii(int c)
{
	return c >= 'A' && c <= 'Z' ? c + 32 : c;
}
static __inline__ char *strcasestr(const char *s, const char *want)
{
	for (;; s++) {
		int i = 0;
		while (want[i] && lower_ascii(s[i]) == lower_ascii(want[i]))
			i++;
		if (!want[i])
			return (char *) s;
		if (!*s)
			return 0;
	}
}
EOF
/usr/bin/sh ./configure --prefix="$PREFIX" --disable-nls-catalogs --without-libiconv-prefix \
  CC="$CC" CFLAGS="-O2 -Wall" CPPFLAGS="-include $C99/hpuxc99.h -include $SRC/strcasestr.h" LDFLAGS="-L$C99" \
  LIBS="$NC/lib/libncursesw.a -lhpuxc99" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
grep -E 'MBRTOWC|WCWIDTH|define NLS|SIZEOF_WCHAR_T|SBRK|ICONV' config.h
grep '^LIBES' Makefile

echo "== make: $(date)"
"$MAKE" -j1 tcsh > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

# gethost is a program of the build with a main() of its own, compiled without
# the shim. It is not in the depot, so the gate on the objects below leaves it out.
mv gethost.o gethost.o.build-only

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp tcsh "$X"
chmod 755 "$X"
cp tcsh.man "$P/share/man/man1/tcsh.1"
cp Copyright "$DOC/Copyright"
cp complete.tcsh "$DOC/complete.tcsh"
chmod 644 "$P/share/man/man1/tcsh.1" "$DOC/Copyright" "$DOC/complete.tcsh"
sh $TOOLS/man-stage.sh "$P"

echo "== smoke test: $(date)"
"$X" --version
eq "$("$X" --version | awk '{ print $1, $2 }')" "tcsh $VER" "--version"
cd "$T"
cat > a.csh << 'EOF'
set list = (one two three)
@ n = 0
foreach w ($list)
  @ n = $n + $%w
end
echo "$#list words, $n letters"
switch ($list[2])
case t*:
  echo "t-word"
  breaksw
default:
  echo "other"
endsw
if (-e /usr/bin/ls && ! -e /nowhere) echo files
set f = /etc/rc.config.d/netconf.old
echo $f:h $f:t $f:r $f:e
echo `echo b a c | tr ' ' '\012' | sort`
alias pair 'echo \!:2 \!:1'
pair x y
/usr/bin/false
echo status $status
(echo to-stderr > /dev/tty.nowhere) >& /dev/null
echo {a,b}{1,2}
@ big = 2147483648 * 4
echo $big
setenv TCSH_CHECK here
/usr/bin/env | grep TCSH_CHECK
echo "x;y" | awk -F';' '{ print $2 }'
exit 3
EOF
rc=0
"$X" -f a.csh > out 2>&1 || rc=$?
eq "$rc" "3" "exit status of a script"
eq "$(tr '\n' '|' < out)" "3 words, 11 letters|t-word|files|/etc/rc.config.d netconf.old /etc/rc.config.d/netconf old|a b c|y x|status 1|a1 a2 b1 b2|8589934592|TCSH_CHECK=here|y|" "a script"
eq "$(LC_ALL=en_US.utf8 "$X" -f -c "$(printf 'set w = "caf\303\251"; echo $%%w $w')")" "$(printf '4 caf\303\251')" "UTF-8: four characters"
# A script of HP's csh, and the same through this one.
printf 'set a = (3 1 2)\nwhile ($#a)\n  echo -n $a[1]\n  shift a\nend\necho ""\n' > b.csh
eq "$("$X" -f b.csh)" "$(/usr/bin/csh -f b.csh)" "the same as HP's csh"
rm -f "${T:?}/a.csh" "${T:?}/b.csh" "${T:?}/out"
sh $R/tcsh-tty.sh "$X" "$TM" "$T"
cat > "$DOC/README.hpux" << EOF
tcsh $VER for HP-UX 11.11, built with GCC 9.5.0 by recipes/tcsh/build.sh of the
hpux-depots repository.

HP's /usr/bin/csh is not changed. tcsh reads ~/.tcshrc, or ~/.cshrc when there
is none, and /etc/csh.cshrc and /etc/csh.login before them.

To make it a login shell, add /opt/tcsh/bin/tcsh to /etc/shells first; the
depot does not do that. Keep root's shell: /sbin/sh works when /opt is not
mounted.

ncurses is linked in; the terminal descriptions are read from
/opt/ncurses/share/terminfo. Without the ncurses depot tcsh takes the terminal
for one that cannot move its cursor. UTF-8 needs a utf8 locale, for example
setenv LC_ALL en_US.utf8. complete.tcsh beside this file is a collection of
completions: source it from ~/.tcshrc. The messages are in English.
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
sh $TOOLS/depot-printf.sh -t "$SRC"
sh $TOOLS/depot-pstat.sh "$P"
sh $TOOLS/depot-names.sh "$P"
sh $TOOLS/depot-fnmatch.sh "$P"
sh $TOOLS/depot-iconv.sh "$P"
sh $TOOLS/depot-pread.sh "$P"
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/tcsh.psf" "$PSF"
for cs in tcsh.configure tcsh.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/tcsh-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/tcsh-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/tcsh-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/tcsh-build.status
trap - EXIT

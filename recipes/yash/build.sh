#!/usr/bin/sh
# Yash 2.62, a POSIX shell with line editing and completion,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1072 of docs/NEXT-100.md.
#
# Source: https://github.com/magicant/yash/releases/download/2.62/yash-2.62.tar.xz
# The sha256 below is the one Homebrew's formula has.
#
# Its test files run one at a time with -r, which leaves their directories; no
# test deletes one recursively. The files that need a signal this system has not
# are skipped by the package itself. ncurses is linked in.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/yash-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=2.62
TARSUM=e420fadc622f4b3f49aaf1df76acde62e4e0a61d488f3b922124e6131d03bffb
TARBALL=/sd/xfer/src/yash-2.62.tar.xz
SRC=/build/src/yash-2.62
STAGE=/build/pkg/yash-${VER}
DEPOT=/build/depots/yash-${VER}
PSF=/build/src/yash.psf
PREFIX=/opt/yash
P="$STAGE$PREFIX"
X="$P/bin/yash"
DOC="$P/share/doc/yash"
T=/build/tmp/yash-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/yash-hpuxlibc
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/yash.psf $R/yash.configure $R/yash.unconfigure $TOOLS/hpuxlibc.sh $R/yash-lc.pl $R/yash-pty.pl $TOOLS/limit.pl /opt/bash/bin/bash "$NC/lib/libncursesw.a" /opt/diffutils/bin/diff /opt/ggrep/bin/grep /opt/gsed/bin/sed; do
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
# In two steps: a pipeline would hide a failure of the first (README).
/opt/xz/bin/xz -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
# GCC 9.5 thinks for minutes about a 64-bit product with a constant it can see.
for f in util.c path.c; do
  sed 's/\* 0x7CAE426B83F591DU/* *(const volatile unsigned long long *) \&(const unsigned long long) { 0x7CAE426B83F591DU }/' $f > new.c
  eq "$(grep -c 'volatile unsigned long long' new.c)" "1" "the constant in $f"
  cat new.c > $f
done
# %lc of the libc writes too many bytes in a multibyte locale.
eq "$("$PERL" $R/yash-lc.pl $(grep -l '%lc' *.c builtins/*.c lineedit/*.c))" "29 11" "characters in messages"
# SIGDIL has a number and a name here, but sigaction() refuses it.
sed 's/^#ifdef SIGDIL$/#if 0/' siglist.h > new.c
eq "$(grep -c '^#if 0$' new.c)" "1" "no SIGDIL"
cat new.c > siglist.h
# yash has [ only where the system has a program of that name, and HP-UX has none.
sed '/^    DEFBUILTIN("\[", /s/BI_SUBSTITUTIVE/BI_MANDATORY/' builtin.c > new.c
eq "$(grep -c '^    DEFBUILTIN("\[", test_builtin, BI_MANDATORY' new.c)" "1" "[ is there"
cat new.c > builtin.c
# The wprintf() of HP-UX has no %jd and no %zu: $$ was "jd" and ${#x} was "zu".
"$PERL" -pi -e 's/(L"(?:[^"\\]|\\.)*")/my $x = $1; $x =~ s{%([0-9]*)j}{%$1ll}g; $x =~ s{%([0-9]*)z}{%$1l}g; $x/ge' *.c lineedit/*.c builtins/*.c
eq "$(cat *.c lineedit/*.c | grep -c -E 'L".*%(lu|lld|llX)') $(cat *.c lineedit/*.c builtins/*.c | grep -c -E 'L"[^"]*%[0-9.*]*[jz]' || true)" "22 0" "the numbers in wide text"
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2 -Wall" CPPFLAGS="$CPP -I$NC/include -I$NC/include/ncursesw" LDFLAGS="-L$L -L$SRC/nc" LDLIBS="-lncursesw -lhpuxlibc -lm" /usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --disable-nls --with-term-lib=ncurses > configure.out 2>&1 || { tail -n 30 configure.out; exit 1; }

echo "== make: $(date)"
"$MAKE" -j1  > make.out 2>&1 || {
  grep -E 'error:|undefined|Unsatisfied|FATAL' make.out | head -n 40
  tail -n 20 make.out
  echo "FAIL: make"
  exit 1
}
echo "== make done: $(date)"
sed -n 's/.*\[\(-W[^]]*\)\]$/\1/p' make.out | sort | uniq -c
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
# The shell of HP-UX refuses the loop over no directories in doc/ja/Makefile.
"$MAKE" install SHELL=/opt/bash/bin/bash DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
# The nroff of HP-UX cannot set the Japanese manual page.
rm -f "$P/share/man/ja/man1/yash.1"
rmdir "$P/share/man/ja/man1" "$P/share/man/ja"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
cd tests
"$PERL" $R/yash-pty.pl < ptwrap.c > new.c
cat new.c > ptwrap.c
"$MAKE" checkfg resetsig > ../tools.out 2>&1 || { cat ../tools.out; exit 1; }
"$CC" -O2 $CPP -o ptwrap ptwrap.c -L"$L" -lhpuxlibc
n=0 bad=0
LANG=C
export LANG
sed 's/ps -o ppid= \$\$/ps -o ppid= -p $$/' ppid-p.tst > new.t
eq "$(grep -c 'ppid= -p' new.t)" "1" "ps -p in ppid-p.tst"
cat new.t > ppid-p.tst
# ps -o needs UNIX95 here, and the home of root is /: the tilde tests get bin.
# Each file leaves its directory tmp.<process number>, and a number comes twice.
mkdir ../tbin ../used
./ptwrap ./checkfg
echo "ok: a terminal for the tests of job control"
printf '#!/usr/bin/sh\necho bin\n' > ../tbin/logname
chmod 755 ../tbin/logname
for t in *-p.tst *-y.tst; do
  more= env=/usr/bin/env tty=
  if grep %REQUIRETTY% $t > /dev/null; then tty=./ptwrap; fi
  case $t in ppid-p.tst) env='/usr/bin/env UNIX95=1' ;; tilde-*) more=$SRC/tbin: ;; esac
  n=$((n + 1))
  rc=0
  PATH=$more/opt/diffutils/bin:/opt/ggrep/bin:/opt/gsed/bin:$PATH $env "$PERL" $TOOLS/limit.pl 400 $tty ./resetsig "$X" ./run-test.sh -r "$X" $t > ../one.out 2>&1 < /dev/null || rc=$?
  mkdir ../used/$n
  mv tmp.* ../used/$n/
  if [ "$rc" != 0 ] || grep '^%%% ERROR' ${t%.tst}.trs > /dev/null; then
    bad=$((bad + 1))
    echo "differs: $t: status $rc, $(grep -c '^%%% ERROR' ${t%.tst}.trs) failed"
    grep '^%%% ERROR' ${t%.tst}.trs | head -n 3
  fi
done
ok=$(cat *.trs | grep -c '^%%% OK')
sk=$(cat *.trs | grep -c '^%%% SKIPPED')
cd ..
eq "$bad" "0" "$n test files of the package, $ok checks, $sk skipped"
eq "$("$X" -c 'x=abc; [ "$$" -gt 1 ] && [ "$PPID" -gt 1 ] && echo ${#x} "$(printf %d 12345678901)"' 2>&1)" "3 12345678901" "numbers"
for l in C en_US.iso88591 en_US.utf8; do
  eq "$(LC_ALL=$l "$X" -c 'echo $((1 # 2))' 2>&1 | sed 's/.*arithmetic: //')" '`#'"' is not a valid number or operator" "a character in a message, $l"
done
eq "$("$X" -c 'a=(1 2 "3 4"); echo ${a[#]} "${a[3]}" $((2 * 4))' 2>&1 | tr '\n' ' ')" "3 3 4 8 " "arrays"
cat > "$DOC/README.hpux" << 'EOF'
yash 2.62, a POSIX shell with line editing and completion, for HP-UX 11.11, built with GCC 9.5.0
by recipes/yash/build.sh of the hpux-depots repository.

  yash                          an interactive shell
  /opt/yash/bin/yash as a login shell needs a line in /etc/shells.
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
"$PERL" $TOOLS/depot-fstd0.pl "$P"

cp "$R/yash.psf" "$PSF"
for cs in yash.configure yash.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/yash-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/yash-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/yash-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/yash-build.status
trap - EXIT

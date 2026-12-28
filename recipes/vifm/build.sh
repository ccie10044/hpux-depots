#!/usr/bin/sh
# Vifm 0.14.5, a file manager with two panes and the keys of vi,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1099 of docs/NEXT-100.md.
#
# Source: https://github.com/vifm/vifm/releases/download/v0.14.5/vifm-0.14.5.tar.bz2
# The sha256 below is the one Homebrew's formula has.
#
# ncurses is linked in. Its own tests delete directories and are not run; the
# test here opens it in a tmux pane, walks and leaves. configure insists on wcstof(), which no source file calls, and
# it asks for the thread functions by names that are macros here.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/vifm-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=0.14.5
TARSUM=5de33fd6637ce91cdce162358ec393f6fe5e9734deb1833ea16776d619960422
TARBALL=/sd/xfer/src/vifm-0.14.5.tar.bz2
SRC=/build/src/vifm-0.14.5
STAGE=/build/pkg/vifm-${VER}
DEPOT=/build/depots/vifm-${VER}
PSF=/build/src/vifm.psf
PREFIX=/opt/vifm
P="$STAGE$PREFIX"
X="$P/bin/vifm"
DOC="$P/share/doc/vifm"
T=/build/tmp/vifm-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/vifm-hpuxlibc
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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/vifm.psf $R/vifm.configure $R/vifm.unconfigure $TOOLS/hpuxlibc.sh "$NC/lib/libncursesw.a" "$TM" /opt/mandoc/bin/mandoc /opt/gsed/bin/sed; do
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
/opt/bzip2/bin/bzip2 -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
cd "$SRC"

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include -I$NC/include -I$NC/include/ncursesw -D_REENTRANT -D_FILE_OFFSET_BITS=64"
mkdir nc
ln -s "$NC/lib/libncursesw.a" nc/libncurses.a
ln -s "$NC/lib/libncursesw.a" nc/libncursesw.a
ln -s "$NC/lib/libpanelw.a" nc/libpanel.a
ln -s libncursesw.a nc/libtinfow.a
ln -s libncursesw.a nc/libtinfo.a
# There are no spin locks here: a mutex does what they do.
{ sed '/^#ifdef __APPLE__$/,$d' src/compat/pthread.h
  cat << 'EOF'
#define pthread_spinlock_t pthread_mutex_t
#define pthread_spin_init(lock, shared) pthread_mutex_init(lock, NULL)
#define pthread_spin_destroy(lock) pthread_mutex_destroy(lock)
#define pthread_spin_lock(lock) pthread_mutex_lock(lock)
#define pthread_spin_unlock(lock) pthread_mutex_unlock(lock)
#endif
EOF
} > new.h
grep '^#include <pthread.h>' new.h > /dev/null
cat new.h > src/compat/pthread.h
sh $TOOLS/xxhash-slow.sh src/utils/xxhash.h
echo "== configure: $(date)"
/usr/bin/sh ./configure --prefix="$PREFIX" --mandir="$PREFIX/share/man" --without-gtk --without-glib --without-libmagic --without-X11 --without-dyn-X11 --disable-desktop-files --disable-build-timestamp ac_cv_prog_MANGEN_PROG=/opt/mandoc/bin/mandoc ac_cv_prog_SED_PROG=/opt/gsed/bin/sed "ac_cv_prog_COL_PROG=col -x" ac_cv_func_wcstof=yes PTHREAD_LIBS=-lpthread ac_cv_func_pthread_create=yes ac_cv_func_pthread_detach=yes ac_cv_func_pthread_getspecific=yes ac_cv_func_pthread_key_create=yes ac_cv_func_pthread_mutex_lock=yes ac_cv_func_pthread_mutex_unlock=yes ac_cv_func_pthread_self=yes ac_cv_func_pthread_setspecific=yes CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="$CPP" LDFLAGS="-L$L -L$SRC/nc" LIBS="-lpthread -lhpuxlibc" > configure.out 2>&1 ||
  { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }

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
"$MAKE" install DESTDIR="$STAGE" > install.out 2>&1 || { tail -n 20 install.out; exit 1; }
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp FAQ "$DOC/"
chmod 644 "$DOC/FAQ"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
"$X" --version | sed -n 1,3p
eq "$(grep -c '^NAME$' "$P/share/vifm/vifm-help.txt") $([ "$(wc -l < "$P/share/vifm/vifm-help.txt")" -gt 7000 ] && echo long)" "1 long" "the help text"
W=$SRC/w
mkdir "$W" "$W/home" "$W/dir" "$W/dir/sub"
for f in alpha beta gamma; do echo "$f" > "$W/dir/$f"; done
SO=$W/s
t() { "$TM" -f /dev/null -S "$SO" "$@"; }
t new-session -d -s v -x 100 -y 30 "HOME=$W/home TERM=xterm TERMINFO=/opt/ncurses/share/terminfo VIFM=$W/home VIMRUNTIME= $X --no-configs $W/dir $W/dir 2> $W/err"
sleep 4
t capture-pane -p -t v > "$W/1"
t send-keys -t v j j y y ':' 'touch made' Enter
sleep 2
t capture-pane -p -t v > "$W/2"
t send-keys -t v ':' 'q!' Enter
sleep 2
t kill-server 2> /dev/null || true
for n in alpha beta gamma sub; do grep $n "$W/1" > /dev/null || { cat "$W/1" "$W/err"; echo "SMOKE FAIL: no $n on the screen"; exit 1; }; done
echo "ok: a directory on the screen"
[ -f "$W/dir/made" ] || { cat "$W/2" "$W/err"; echo "SMOKE FAIL: :touch"; exit 1; }
echo "ok: :touch makes a file"
# HP says 14 for the length of a file name (cured in tools/hpuxlibc.sh).
mkdir "$W/long"
echo x > "$W/long/a-file-with-a-long-name.txt"
t new-session -d -s v -x 100 -y 30 "HOME=$W/home TERM=xterm TERMINFO=/opt/ncurses/share/terminfo VIFM=$W/home VIMRUNTIME= $X --no-configs $W/long $W/long 2> $W/err"
sleep 4
t send-keys -t v G
t send-keys -t v ':' 'clone' Enter
sleep 3
t send-keys -t v ':' 'q!' Enter
sleep 2
t kill-server 2> /dev/null || true
eq "$(ls "$W/long" | tr '\n' ' ')" "a-file-with-a-long-name(1).txt a-file-with-a-long-name.txt " ":clone of a file with a long name"
cat > "$DOC/README.hpux" << 'EOF'
vifm 0.14.5, a file manager with two panes and the keys of vi, for HP-UX 11.11, built with GCC 9.5.0
by recipes/vifm/build.sh of the hpux-depots repository.

  vifm                          ? or :help; q leaves; dd deletes into its
                                own rubbish bin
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

cp "$R/vifm.psf" "$PSF"
for cs in vifm.configure vifm.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/vifm-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/vifm-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/vifm-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/vifm-build.status
trap - EXIT

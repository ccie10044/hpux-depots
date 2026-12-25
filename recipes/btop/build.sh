#!/bin/sh
# Build btop 1.4.8 with GCC 15 and the HP-UX collector in recipes/btop/hpux.
# Upstream has no HP-UX port, and its Makefile needs a GNU userland, so this
# compiles the sources directly.  libstdc++ and libgcc are linked statically:
# the depot needs nothing but the base system.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/btop-build.status' EXIT
VER=1.4.8
SRC=/build/src/btop-${VER}
STAGE=/build/pkg/btop-${VER}
DEPOT=/build/depots/btop-${VER}
PSF=/build/src/btop.psf
P="$STAGE/opt/btop"
T=/build/tmp/btop-check.$$
OVERLAY=/sd/xfer/recipes/btop-hpux
GTAR=/build/tools/gtar
TMUXBIN=/usr/local/bin/tmux

# The compiler has to be a GCC 15 whose libgcc defines the atomic functions,
# which recipes/gcc15/resume.sh adds.  Take the installed one, or the staged
# one that recipe leaves in /build/pkg.
CXX=
for d in /opt/gcc15 /build/pkg/gcc15-15.3.0/opt/gcc15; do
  if [ -x "$d/bin/g++" ] && /usr/ccs/bin/nm \
      "$d/lib/gcc/hppa2.0w-hp-hpux11.11/15.3.0/libgcc.a" 2>/dev/null \
      | grep '^__sync_fetch_and_add_4 *|' | grep -v undef > /dev/null; then
    CXX="$d/bin/g++"
    break
  fi
done
if [ -z "$CXX" ]; then
  echo "REFUSE: no GCC 15 with __sync_fetch_and_add_4 in libgcc.a; run recipes/gcc15 first" >&2
  echo BUILD_REFUSE_CXX > /var/tmp/btop-build.status
  trap - EXIT
  exit 2
fi
echo "=== compiler: $CXX ==="

mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp "$T"
PATH="/usr/local/pa20_32/bin:/usr/local/bin:/usr/contrib/bin:/usr/ccs/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
TMPDIR=/build/tmp
export TMPDIR

# A rerun keeps the previous trees instead of deleting them.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/btop-${VER}.tar.gz
cd "$SRC"

# The port: a collector, a header that is included in front of every source,
# two headers 11.11 does not have, and two additions to btop.cpp.
mkdir -p src/hpux/compat/sys obj bin
cp "$OVERLAY/btop_collect.cpp" "$OVERLAY/hpux_compat.hpp" src/hpux/
cp "$OVERLAY/compat/ifaddrs.h" src/hpux/compat/
cp "$OVERLAY/compat/sys/select.h" src/hpux/compat/sys/
awk -f "$OVERLAY/btop-main.awk" src/btop.cpp > src/btop.cpp.new
mv src/btop.cpp.new src/btop.cpp
test "$(grep -c '__hpux' src/btop.cpp)" = 2

sed -e 's|@GIT_COMMIT@||' -e 's|@COMPILER@|g++|' \
  -e "s|@COMPILER_VERSION@|$("$CXX" -dumpfullversion)|" \
  -e 's|@CONFIGURE_COMMAND@|hpux-depots recipes/btop/build.sh|' \
  src/config.h.in > obj/config.h

# _PSTAT64: a 32-bit program reading the tables of a 64-bit kernel.
CXXFLAGS="-std=c++23 -O2 -pthread -DFMT_HEADER_ONLY -D_GLIBCXX_ASSERTIONS -D_FILE_OFFSET_BITS=64 -D_PSTAT64"
INC="-isystem include -Isrc/hpux/compat -Isrc -Iobj -include src/hpux/hpux_compat.hpp"
OBJS=
for f in src/*.cpp src/hpux/*.cpp; do
  o=obj/$(basename "$f" .cpp).o
  echo "=== $f: $(date) ==="
  # shellcheck disable=SC2086
  "$CXX" $CXXFLAGS $INC -c "$f" -o "$o"
  OBJS="$OBJS $o"
done

# libnm has the interface counters.  +b keeps the compiler's own library
# directories out of the program's search path.
echo "=== link: $(date) ==="
# shellcheck disable=SC2086
"$CXX" -pthread -static-libstdc++ -static-libgcc -Wl,+b,/usr/lib -o bin/btop $OBJS -lnm

mkdir -p "$P/bin" "$P/share/btop" "$P/share/doc/btop"
cp bin/btop "$P/bin/btop"
/usr/ccs/bin/strip "$P/bin/btop"
chmod 755 "$P/bin/btop"
cp -R themes "$P/share/btop/themes"
cp README.md LICENSE "$P/share/doc/btop/"

echo "=== smoke test from the staged tree: $(date) ==="
X="$P/bin/btop"
# Nothing from GCC or from /build may be left in what the program loads.
/usr/bin/chatr "$X" > "$T/chatr.txt" 2>&1
cat "$T/chatr.txt"
if sed 1d "$T/chatr.txt" | grep -E 'libstdc|libgcc|/build/|/opt/' > /dev/null; then
  echo "btop still names a library outside /usr/lib" >&2
  exit 1
fi
"$X" --version | grep "${VER}"

# A real run on a detached tmux pane, with no LANG set so that the C.utf8
# fallback is used.  The screen has to show the four boxes and btop itself in
# the process list, and q has to end it with exit status 0, nothing on
# stderr, and its configuration file written.
mkdir -p "$T/config" "$T/state"
cat > "$T/run.sh" << EOF
#!/usr/bin/sh
unset LANG LC_ALL LC_CTYPE
HOME=$T
XDG_CONFIG_HOME=$T/config
XDG_STATE_HOME=$T/state
export HOME XDG_CONFIG_HOME XDG_STATE_HOME
$X --low-color 2> $T/stderr.txt
echo \$? > $T/rc
EOF
(
  unset TMUX || true
  "$TMUXBIN" -L btop-check new-session -d -s check -x 132 -y 43 "sh $T/run.sh"
)
# HP's sh does not stop a "set -e" script when a ( ... ) ends with a failure.
[ $? = 0 ]
sleep 30
"$TMUXBIN" -L btop-check capture-pane -p -t check > "$T/screen.txt"
"$TMUXBIN" -L btop-check send-keys -t check q
i=0
while [ ! -f "$T/rc" ] && [ $i -lt 30 ]; do
  sleep 1
  i=$((i + 1))
done
"$TMUXBIN" -L btop-check kill-server 2> /dev/null || true
cat "$T/screen.txt"
cat "$T/stderr.txt"
test "$(cat "$T/rc")" = 0
test ! -s "$T/stderr.txt"
test -s "$T/config/btop/btop.conf"
for word in cpu mem net proc btop; do
  grep "$word" "$T/screen.txt" > /dev/null
done
cp "$T/screen.txt" /build/log/btop-screen.txt

cp /sd/xfer/recipes/btop.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in btop.configure btop.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/btop-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/btop-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/btop-build.status
trap - EXIT

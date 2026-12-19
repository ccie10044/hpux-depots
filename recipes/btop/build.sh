#!/bin/sh
# Build btop 1.4.8. Run as root on ama-hpux00 AFTER GCC 15 is installed
# and after src/hpux/btop_collect.cpp exists (upstream has no HP-UX port).
# Refuses to start while swapinfo memory is 1125 MB or CXX lacks c++23.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/btop-build.status' EXIT
VER=1.4.8
SRC=/build/src/btop-${VER}
STAGE=/build/pkg/btop-${VER}
DEPOT=/build/depots/btop-${VER}
PSF=/build/src/btop.psf
# Prefer a future GCC 15 under /opt/gcc15; fall back only if it exists.
CXX=${CXX:-/opt/gcc15/bin/g++}
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

MEM_MB=$(/usr/sbin/swapinfo -tam 2>/dev/null | awk '/^memory/ {print $2; exit}')
if [ -z "$MEM_MB" ] || [ "$MEM_MB" -le 1125 ]; then
  echo "REFUSE: memory ${MEM_MB:-unknown} MB — need more than 1125 MB before btop/GCC builds" >&2
  echo BUILD_REFUSE_RAM > /var/tmp/btop-build.status
  trap - EXIT
  exit 2
fi
if [ ! -x "$CXX" ]; then
  echo "REFUSE: CXX not found at $CXX (need GCC 15+ with -std=c++23)" >&2
  echo BUILD_REFUSE_CXX > /var/tmp/btop-build.status
  trap - EXIT
  exit 2
fi
if ! echo 'int main(){return 0;}' | "$CXX" -std=c++23 -x c++ - -o /tmp/btop-cxx23-probe 2>/dev/null; then
  echo "REFUSE: $CXX does not accept -std=c++23" >&2
  echo BUILD_REFUSE_CXX23 > /var/tmp/btop-build.status
  trap - EXIT
  exit 2
fi
rm -f /tmp/btop-cxx23-probe

mkdir -p /build/src /build/pkg /build/depots /build/log
rm -rf "$SRC" "$STAGE"
"$GTAR" -C /build/src -xzf /sd/xfer/src/btop-${VER}.tar.gz
cd "$SRC"

# Upstream has no HP-UX collect; expect a local patch/overlay on NFS.
if [ -d /sd/xfer/recipes/btop-hpux ]; then
  mkdir -p src/hpux
  cp -R /sd/xfer/recipes/btop-hpux/. src/hpux/
fi
if [ ! -f src/hpux/btop_collect.cpp ]; then
  echo "REFUSE: missing src/hpux/btop_collect.cpp — see recipes/btop/NOTES.md" >&2
  echo BUILD_REFUSE_PLATFORM > /var/tmp/btop-build.status
  trap - EXIT
  exit 2
fi
# Teach the Makefile about HP-UX if the overlay did not already.
if ! grep -q 'PLATFORM_DIR := hpux' Makefile; then
  /usr/bin/ed -s Makefile <<'ED'
/else ifeq ($(PLATFORM_LC),netbsd)/a
else ifeq ($(PLATFORM_LC),hp-ux)
	PLATFORM_DIR := hpux
	OVERRIDE_SUFFIX := .hppa
.
w
q
ED
fi

PATH="$(dirname "$CXX"):/opt/gmake/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
"$MAKE" CXX="$CXX" PREFIX=/opt/btop QUIET=true -j1
"$MAKE" PREFIX=/opt/btop DESTDIR="$STAGE" install
test -x "$STAGE/opt/btop/bin/btop"
"$STAGE/opt/btop/bin/btop" --version || "$STAGE/opt/btop/bin/btop" -v

cp /sd/xfer/recipes/btop.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in btop.configure btop.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
rm -rf "$DEPOT"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/btop-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/btop-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/btop-build.status
trap - EXIT

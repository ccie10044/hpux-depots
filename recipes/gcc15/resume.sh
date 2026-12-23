#!/usr/bin/sh
# Resume GCC 15.3.0 in the existing object tree after the compiler crashed on -g.
# Does not wipe the source or object tree.  Run it with tools/tmux-build.sh.
set -e
trap 'rc=$?; echo "BUILD_FAIL:$rc" > /var/tmp/gcc15-build.status; exit $rc' EXIT

SRC=/build/src/gcc-15.3.0
OBJ=/build/src/gcc-15.3.0-obj
STAGE=/build/pkg/gcc15-15.3.0
DEPOT=/build/depots/gcc15-15.3.0
PSF=/build/recipe-agent/gcc15/gcc15.psf
PREFIX=/opt/gcc15
MAKE=/opt/gmake/bin/make
PA="$SRC/gcc/config/pa/pa.cc"

echo "BUILDING" > /var/tmp/gcc15-build.status
echo "=== GCC 15.3.0 resume started: $(date) ==="

test -f "$OBJ/Makefile"
test -x "$OBJ/gcc/xgcc"

# The 32-bit target is SOM, which has no named sections to hold DWARF, and
# STABS left GCC in 13.  With -g the compiler died in default_no_named_section,
# and libgcc always compiles with -g.  Accept -g and emit no debug information.
if ! grep 'TARGET_SOM && write_symbols != NO_DEBUG' "$PA" > /dev/null; then
  cp -p "$PA" "$PA.pre-som-no-debug"
  awk '
  index($0, "if (! TARGET_GAS && write_symbols != NO_DEBUG)") {
    print "  /* SOM has no named sections for DWARF, and STABS left GCC in 13."
    print "     Accept -g and emit no debug information.  */"
    print "  if (TARGET_SOM && write_symbols != NO_DEBUG)"
    print "    write_symbols = NO_DEBUG;"
    print ""
  }
  { print }' "$PA.pre-som-no-debug" > "$PA"
fi
grep 'TARGET_SOM && write_symbols != NO_DEBUG' "$PA" > /dev/null

PATH="/opt/gcc95/bin:/usr/local/pa20_32/bin:/opt/gmake/bin:/opt/perl/bin:/usr/local/bin:/usr/contrib/bin:/usr/ccs/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
TMPDIR=/build/tmp
export TMPDIR
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++
export CC CXX

cd "$OBJ"
echo "=== Rebuilding the compiler with the SOM -g fix: $(date) ==="
"$MAKE" -j1 CFLAGS="-g -O1" CXXFLAGS="-g -O1" BOOT_CFLAGS="-g -O1" all-gcc

echo "=== The new compiler takes -g: $(date) ==="
echo 'int main(void){return 0;}' > "$TMPDIR/gcc15-g.c"
./gcc/xgcc -B./gcc/ -g -O2 -c "$TMPDIR/gcc15-g.c" -o "$TMPDIR/gcc15-g.o"
rm -f "$TMPDIR/gcc15-g.c" "$TMPDIR/gcc15-g.o"

echo "=== Resuming make -j1 at -O1: $(date) ==="
"$MAKE" -j1 CFLAGS="-g -O1" CXXFLAGS="-g -O1" BOOT_CFLAGS="-g -O1"

echo "=== Installing staged gcc-15.3.0: $(date) ==="
"$MAKE" install DESTDIR="$STAGE"
"$STAGE$PREFIX/bin/gcc" --version
"$STAGE$PREFIX/bin/g++" --version

echo "=== Packaging depot ${DEPOT}: $(date) ==="
/usr/sbin/swpackage -s "$PSF" -x target_type=directory @ "$DEPOT"

echo "BUILD_OK" > /var/tmp/gcc15-build.status
echo "=== GCC 15.3.0 resume finished: $(date) ==="
trap - EXIT

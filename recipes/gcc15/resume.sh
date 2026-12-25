#!/usr/bin/sh
# Resume GCC 15.3.0 in the existing object tree after the compiler crashed on -g.
# Does not wipe the source or object tree.  Run it with tools/tmux-build.sh.
set -e
trap 'rc=$?; echo "BUILD_FAIL:$rc" > /var/tmp/gcc15-build.status; exit $rc' EXIT

SRC=/build/src/gcc-15.3.0
OBJ=/build/src/gcc-15.3.0-obj
STAGE=/build/pkg/gcc15-15.3.0
DEPOT=/build/depots/gcc15-15.3.0
PSF=/build/src/gcc15.psf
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

# GCC 15 hands library-call symbols to the target at the end of the file, and
# only the ones that were referenced.  The SOM macro in som.h emits .IMPORT
# only for a symbol that was not referenced, so none came out: __divdi3 and
# the C++ personality routine had no type, and the HP linker stopped at
# "Invalid symbol type for plabel" in libstdc++.  Emit the import in a hook.
if ! grep 'pa_som_external_libcall' "$PA" > /dev/null; then
  cp -p "$PA" "$PA.pre-som-libcall"
  cat > /build/tmp/gcc15-som-libcall.c << 'EOF'
#if TARGET_SOM
/* The middle end calls this at the end of the file, and only for library
   symbols that were referenced.  ASM_OUTPUT_EXTERNAL_LIBCALL in som.h skips
   exactly those, so emit the import here.  */
static void
pa_som_external_libcall (rtx fun)
{
  if (!function_label_operand (fun, VOIDmode))
    pa_encode_label (fun);
  fputs ("\t.IMPORT ", asm_out_file);
  assemble_name_raw (asm_out_file, XSTR (fun, 0));
  fputs (",CODE\n", asm_out_file);
}
#undef TARGET_ASM_EXTERNAL_LIBCALL
#define TARGET_ASM_EXTERNAL_LIBCALL pa_som_external_libcall
#endif

EOF
  awk -v ins=/build/tmp/gcc15-som-libcall.c '
  index($0, "struct gcc_target targetm = TARGET_INITIALIZER;") == 1 {
    while ((getline line < ins) > 0) print line
  }
  { print }' "$PA.pre-som-libcall" > "$PA"
  rm -f /build/tmp/gcc15-som-libcall.c
  # Target libraries compiled before this fix carry the untyped symbols.
  if [ -d "$OBJ/hppa2.0w-hp-hpux11.11" ]; then
    mv "$OBJ/hppa2.0w-hp-hpux11.11" "$OBJ/hppa2.0w-hp-hpux11.11.pre-som-libcall"
  fi
fi
grep 'pa_som_external_libcall' "$PA" > /dev/null

# On PA-RISC an atomic operation is a call to __sync_fetch_and_add_4 and its
# relatives, and libstdc++ makes that call for every reference count once
# threads are running.  The 32-bit HP-UX fragment never listed the file that
# defines them, so a threaded C++ program had no definition to link.  Build
# them into libgcc.a, and into libgcc_s, which is all a shared library links.
#
# The 8-byte store in that file does not assemble for a 32-bit target: the
# first line of its asm lost a brace, and it stores through the stack slot of
# the pointer instead of through the pointer.  GCC master has the fix and the
# 14 and 15 branches do not, so take the five lines from master.
SYNC="$SRC/libgcc/config/pa/sync-libfuncs.c"
if grep '"stws|stw} %2,-16(%%sp)' "$SYNC" > /dev/null; then
  cp -p "$SYNC" "$SYNC.pre-store8"
  awk '
  index($0, "asm volatile (\"stws|stw} %2,-16(%%sp)") {
    print "  asm volatile (\"{stws|stw} %1,-16(%%sp)\\n\\t\""
    print "\t\t\"{stws|stw} %R1,-12(%%sp)\\n\\t\""
    print "\t\t\"{fldds|fldd} -16(%%sp),%0\\n\\t\""
    print "\t\t: \"=f\" (tmp) : \"r\" (value): \"memory\");"
    print "  *(volatile double *)ptr = tmp;"
    skip = 4
    next
  }
  skip > 0 { skip--; next }
  { print }' "$SYNC.pre-store8" > "$SYNC"
fi
grep '(volatile double \*)ptr = tmp;' "$SYNC" > /dev/null

THPUX="$SRC/libgcc/config/pa/t-hpux"
if ! grep 'sync-libfuncs.c' "$THPUX" > /dev/null; then
  cp -p "$THPUX" "$THPUX.pre-sync"
  sed 's|^LIB2ADD = .*quadlib\.c$|& $(srcdir)/config/pa/sync-libfuncs.c|' \
    "$THPUX.pre-sync" > "$THPUX"
fi
grep '^LIB2ADD = .*quadlib\.c \$(srcdir)/config/pa/sync-libfuncs\.c$' "$THPUX" > /dev/null

PATH="/opt/gcc95/bin:/usr/local/pa20_32/bin:/opt/gmake/bin:/opt/perl/bin:/usr/local/bin:/usr/contrib/bin:/usr/ccs/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
TMPDIR=/build/tmp
export TMPDIR
CC=/opt/gcc95/bin/gcc
CXX=/opt/gcc95/bin/g++
export CC CXX

cd "$OBJ"
echo "=== Rebuilding the compiler with the SOM fixes: $(date) ==="
"$MAKE" -j1 CFLAGS="-g -O1" CXXFLAGS="-g -O1" BOOT_CFLAGS="-g -O1" all-gcc

echo "=== The new compiler takes -g: $(date) ==="
echo 'int main(void){return 0;}' > "$TMPDIR/gcc15-g.c"
./gcc/xgcc -B./gcc/ -g -O2 -c "$TMPDIR/gcc15-g.c" -o "$TMPDIR/gcc15-g.o"
rm -f "$TMPDIR/gcc15-g.c" "$TMPDIR/gcc15-g.o"

echo "=== The new compiler imports library calls as CODE: $(date) ==="
echo 'long long q(long long a, long long b) { return a / b; }' > "$TMPDIR/gcc15-d.c"
./gcc/xgcc -B./gcc/ -O2 -S "$TMPDIR/gcc15-d.c" -o "$TMPDIR/gcc15-d.s"
grep 'IMPORT __divdi3,CODE' "$TMPDIR/gcc15-d.s" > /dev/null
rm -f "$TMPDIR/gcc15-d.c" "$TMPDIR/gcc15-d.s"

echo "=== Resuming make -j1 at -O1: $(date) ==="
"$MAKE" -j1 CFLAGS="-g -O1" CXXFLAGS="-g -O1" BOOT_CFLAGS="-g -O1"

echo "=== Installing staged gcc-15.3.0: $(date) ==="
"$MAKE" install DESTDIR="$STAGE"

# The compiler was built with -g, and cc1 alone is 700 MB.  Strip the programs
# with the HP strip.  Libraries are left alone: the archives need their symbols.
echo "=== Stripping staged programs: $(date) ==="
find "$STAGE$PREFIX/bin" "$STAGE$PREFIX/libexec" -type f | while read f; do
  if file "$f" | grep 'executable' | grep 'not stripped' > /dev/null; then
    /usr/ccs/bin/strip "$f"
  fi
done
"$STAGE$PREFIX/bin/gcc" --version
"$STAGE$PREFIX/bin/g++" --version

echo "=== The stripped, staged compiler builds and runs C++23: $(date) ==="
cat > "$TMPDIR/gcc15-t.cc" << 'EOF'
#include <expected>
#include <iostream>
#include <stdexcept>
static std::expected<int, const char *> half(int v) {
  if (v % 2) return std::unexpected("odd");
  return v / 2;
}
int main() {
  try { throw std::runtime_error("caught"); }
  catch (const std::exception &e) {
    std::cout << e.what() << ' ' << *half(84) << ' ' << half(3).error() << '\n';
    return 0;
  }
  return 1;
}
EOF
"$STAGE$PREFIX/bin/g++" -std=c++23 -O2 -g -o "$TMPDIR/gcc15-t" "$TMPDIR/gcc15-t.cc"
out=$("$TMPDIR/gcc15-t")
test "$out" = "caught 42 odd"
rm -f "$TMPDIR/gcc15-t.cc" "$TMPDIR/gcc15-t"

echo "=== Both libgcc libraries define the atomic functions: $(date) ==="
for lib in "$STAGE$PREFIX/lib/libgcc_s.4" \
    "$STAGE$PREFIX/lib/gcc/hppa2.0w-hp-hpux11.11/15.3.0/libgcc.a"; do
  /usr/ccs/bin/nm "$lib" | grep '^__sync_fetch_and_add_4 *|' | grep -v undef \
    | grep extern > /dev/null
done

echo "=== A threaded C++ program links shared and static, and runs: $(date) ==="
cat > "$TMPDIR/gcc15-a.cc" << 'EOF'
#include <atomic>
#include <iostream>
#include <memory>
#include <thread>
#include <vector>
int main() {
  std::atomic<int> n{0};
  std::atomic<bool> go{false};
  auto p = std::make_shared<int>(7);
  std::vector<std::thread> pool;
  for (int t = 0; t < 4; t++)
    pool.emplace_back([&n, &go, p] {
      while (!go) std::this_thread::yield();
      for (int i = 0; i < 100000; i++) { auto q = p; n += *q / 7; }
    });
  go = true;
  for (auto &t : pool) t.join();
  std::cout << n.load() << ' ' << *p << ' ' << p.use_count() << '\n';
  return 0;
}
EOF
"$STAGE$PREFIX/bin/g++" -std=c++23 -O2 -pthread -o "$TMPDIR/gcc15-a" "$TMPDIR/gcc15-a.cc"
out=$("$TMPDIR/gcc15-a")
test "$out" = "400000 7 1"
"$STAGE$PREFIX/bin/g++" -std=c++23 -O2 -pthread -static-libstdc++ -static-libgcc \
  -o "$TMPDIR/gcc15-a" "$TMPDIR/gcc15-a.cc"
out=$("$TMPDIR/gcc15-a")
test "$out" = "400000 7 1"
rm -f "$TMPDIR/gcc15-a.cc" "$TMPDIR/gcc15-a"

echo "=== Packaging depot ${DEPOT}: $(date) ==="
# Keep the depot from the previous run instead of packaging over it.
for d in "$DEPOT" /build/depots/gcc15-15.3.0-hppa-11.11.depot; do
  [ ! -e "$d" ] || mv "$d" "$d.old.$$"
done
cp /sd/xfer/recipes/gcc15.psf "$PSF"
for cs in gcc15.configure gcc15.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gcc15-15.3.0-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gcc15-15.3.0-hppa-11.11.depot /sd/out/

echo "BUILD_OK" > /var/tmp/gcc15-build.status
echo "=== GCC 15.3.0 resume finished: $(date) ==="
trap - EXIT

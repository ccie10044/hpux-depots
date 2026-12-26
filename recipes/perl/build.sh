#!/bin/sh
# Build Perl 5.44.0 with the 32-bit Porting Centre gcc and package an SD depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/perl-build.status' EXIT
VER=5.44.0
SRC=/build/src/perl-${VER}
STAGE=/build/pkg/perl-${VER}
DEPOT=/build/depots/perl-${VER}
PSF=/build/src/perl.psf
CC=/usr/local/pa20_32/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/perl-${VER}.tar.gz
cd "$SRC"
# gcc 4.6.1 -O2 miscompiles the package-GV store in S_maybe_multideref.
# The aux slot is NULL and pp_multideref faults on $hash{key}. This
# function is the peephole pass; -O0 here leaves the rest of perl at -O2.
/usr/bin/awk '
/^static void$/ {
  line = $0
  if (getline nxt <= 0) {
    print line
    next
  }
  if (nxt ~ /S_maybe_multideref/ && !done) {
    print "/* gcc 4.6.1 -O2 on PA-RISC miscompiles the package-GV store"
    print " * in this function, so pp_multideref faults on a hash element. */"
    print "static void __attribute__((optimize(\"O0\")))"
    print nxt
    done = 1
    next
  }
  print line
  print nxt
  next
}
{ print }
' peep.c > peep.c.new && mv peep.c.new peep.c
# 11.11 has no unsetenv(), and perl then deletes an environment variable with
# putenv("NAME="): the variable stays, with an empty value, and a variable
# that never existed appears. A child started after "delete $ENV{NAME}", or
# after the end of a "local $ENV{NAME}", still found NAME set. perl's own
# test driver deletes PERL_UNICODE that way, and every test then ran as if
# under -C. The patch takes the entry out of environ.
/usr/bin/patch -p0 util.c < /sd/xfer/recipes/perl-env-delete.patch
grep 'in the environment with an empty value' util.c > /dev/null
# A module is linked by ld -b, without libgcc, and a 64-bit division in it is
# a call to a libgcc function such as __moddi3 or __divdi3. The perl program
# exports the libgcc functions it uses itself, and those two were not among
# them: the zlib module did not load when "make test" asked for every symbol
# at load time, a call of adler32_combine() ended the program, and so did
# opening a file with the :mmap layer. Every arithmetic function of libgcc is
# linked into the program here, so a module finds whichever one it needs.
# Each function is a linker option of its own. As one option of 1,204
# characters the list failed lib/perlbug.t: perlbug prints ccdlflags in its
# report and folds lines at spaces, and the test wants every line under
# 1,000 characters.
LIBGCC=$("$CC" -print-libgcc-file-name)
U=
for s in $(/usr/bin/nm "$LIBGCC" | grep '|extern|' |
    grep -E '\|(code|entry) ' | cut -d'|' -f1 | tr -d ' ' | sort -u |
    grep -E '^_[_A-Za-z0-9]*$' |
    grep -v -E '^(_Unwind_|__(de)?register_frame|__frame_state_for|__gcc_personality|__emutls|__gthread|__gnat|__do_global_|__main)'); do
  U="$U -Wl,-u,$s"
done
n=$(echo "$U" | tr ' ' '\n' | grep -c '^-Wl,-u,_')
echo "libgcc functions linked into the program: $n"
n=$(echo "$U" | tr ' ' '\n' | grep -c -E '^-Wl,-u,__(moddi3|divdi3|udivdi3|umoddi3)$')
[ "$n" = 4 ]
# gcc 4.6.1 above -O0 turns a memcpy() from a byte pointer into a word load,
# which is a bus error on PA-RISC when the pointer is odd. -fno-tree-sra
# stops it. The check compiles that copy with this compiler and these flags.
OPT="-O2 -fno-tree-sra"
sh /sd/xfer/tools/cc-unaligned.sh "$CC" $OPT
./Configure -des \
  -Dprefix=/opt/perl \
  -Dcc="$CC" \
  -Doptimize="$OPT" \
  -Dusemymalloc=n \
  -Uusenm \
  -Dusedl \
  -Dccdlflags="-Wl,-E -Wl,-B,deferred$U" \
  -Dpager=/usr/bin/more \
  -Dmake="$MAKE"
# Configure cuts the directory off every program it has found, make among
# them, and MakeMaker then writes "MAKE = make" into each module's Makefile.
# Encode starts a make in each of its directories by that name. Here that is
# HP's make, and it stops at the MAKEFLAGS GNU make hands down: "Make: Unknown
# flag argument". The published build has the full path, and so has this one.
sed "s|^make='make'\$|make='$MAKE'|" config.sh > config.sh.new
touch -r config.sh config.sh.new
mv config.sh.new config.sh
# A -D on the command line replaces what the hints for HP-UX set, and the
# hints set -Wl,-E -Wl,-B,deferred. A perl linked without -E exports nothing
# and loads no module: "Can't find 'boot_Cwd' symbol in lib/auto/Cwd/Cwd.sl".
# So the two flags are written out above, in front of the libgcc list.
(
  . ./config.sh
  case "$ccdlflags" in
    "-Wl,-E -Wl,-B,deferred -Wl,-u,"*" -Wl,-u,__moddi3 "*) ;;
    "-Wl,-E -Wl,-B,deferred -Wl,-u,"*" -Wl,-u,__moddi3") ;;
    *) echo "ccdlflags: $ccdlflags"; exit 1 ;;
  esac
  case "$optimize" in
    *-fno-tree-sra*) ;;
    *) echo "optimize: $optimize"; exit 1 ;;
  esac
  # Two settings that follow what is installed on the day of the build. The
  # published build has these values. Without -Dpager, perldoc would need
  # the less depot.
  case "$make" in
    /opt/gmake/bin/make) ;;
    *) echo "make: $make"; exit 1 ;;
  esac
  case "$pager" in
    /usr/bin/more) ;;
    *) echo "pager: $pager"; exit 1 ;;
  esac
)
# HP's sh does not stop a "set -e" script when a ( ... ) ends with a failure.
[ $? = 0 ]
"$MAKE" -j1
# Every module that has a shared library loads with all of its symbols bound
# at load time, which is how "make test" of any module loads it.
bad=0
for f in $(cd lib/auto && find . -name '*.sl' | sed 's|^\./||' | sort); do
  m=$(dirname "$f" | sed 's|/|::|g')
  out=$(PERL_DL_NONLAZY=1 ./perl -Ilib -e "require $m; print qq(ok\n)" 2>&1 | sed -n 1p)
  case "$out" in
    ok) ;;
    */usr/lib/dld.sl:*) echo "$m: $out"; bad=1 ;;
    "") echo "$m: perl printed nothing"; bad=1 ;;
    *) echo "note: $m: $out" ;;
  esac
done
[ $bad = 0 ]
out=$(./perl -Ilib -MCompress::Raw::Zlib -e 'printf "%08x %08x", Compress::Raw::Zlib::adler32_combine(Compress::Raw::Zlib::adler32("hello"), Compress::Raw::Zlib::adler32("world"), 5), Compress::Raw::Zlib::adler32("helloworld")')
echo "adler32_combine and adler32 of the whole: $out"
[ "$out" = "1736043d 1736043d" ]
out=$(./perl -Ilib -e 'open my $f, "<:mmap", "/etc/group" or die "open: $!\n"; my $l = <$f>; print length($l) ? "read" : "empty"')
echo ":mmap layer: $out"
[ "$out" = read ]
# KEPT shows that env ran: without it, a perl that died in the delete would
# print nothing, which reads the same as both variables gone.
out=$(WASSET=1 KEPT=1 ./perl -Ilib -e 'delete $ENV{WASSET}; delete $ENV{NEVERSET}; exec "/usr/bin/env"' | grep -E '^(WASSET|NEVERSET|KEPT)=' || true)  # perl-delenv: ok (this is the test of the patch)
echo "of WASSET, NEVERSET and KEPT a child still has: $out"
[ "$out" = "KEPT=1" ]
"$MAKE" install DESTDIR="$STAGE"
test -x "$STAGE/opt/perl/bin/perl"
"$STAGE/opt/perl/bin/perl" -v

cp /sd/xfer/recipes/perl.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in perl.configure perl.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/perl-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/perl-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/perl-build.status
trap - EXIT

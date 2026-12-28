#!/usr/bin/sh
# KornShell 93u+m 1.0.10, the Korn shell with its later fixes,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Number 1073 of docs/NEXT-100.md.
#
# Source: https://github.com/ksh93/ksh/archive/refs/tags/v1.0.10.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# The program is called ksh93; /usr/bin/ksh of HP stays as it is. Its own tests
# delete directories and are not run; checks of my own are.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/ksh93-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.0.10
TARSUM=9f4c7a9531cec6941d6a9fd7fb70a4aeda24ea32800f578fd4099083f98b4e8a
TARBALL=/sd/xfer/src/ksh93-v1.0.10.tar.gz
SRC=/build/src/ksh-1.0.10
STAGE=/build/pkg/ksh93-${VER}
DEPOT=/build/depots/ksh93-${VER}
PSF=/build/src/ksh93.psf
PREFIX=/opt/ksh93
P="$STAGE$PREFIX"
X="$P/bin/ksh93"
DOC="$P/share/doc/ksh93"
T=/build/tmp/ksh93-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar
L=/build/src/ksh93-hpuxlibc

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/ksh93.psf $R/ksh93.configure $R/ksh93.unconfigure $TOOLS/hpuxlibc.sh $R/ksh93-iconv-twice.c $TOOLS/hpuxc99-iconv.c; do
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

# What this libc lacks (tools/hpuxlibc.sh), the C99 printf among it.
[ ! -d "$L" ] || mv "$L" "$L.old.$$"
sh $TOOLS/hpuxlibc.sh "$L" "$CC"
cd "$SRC"
CPP="-D_HPUX_SOURCE -include $L/hpuxc99.h -I$L/include"

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
# The probe that asks whether -lm is needed calls long double functions, which
# this libm lacks. libast has its own; ldexp() and frexp() answer the question.
sed 's/for N in 1 2 3 4 5 6 7 8$/for N in 2 4/' src/lib/libast/Mamfile > new.mam
eq "$(grep -c 'for N in 2 4$' new.mam)" "1" "the probe for -lm"
cat new.mam > src/lib/libast/Mamfile
# The build tool is replaced while it runs. HP-UX does not remove a running
# program, but it can get another name.
sed 's|exec - (set +f; exec .*INSTALLROOT}/bin/%{@}[.].*$|exec - mv %{INSTALLROOT}/bin/%{@} %{INSTALLROOT}/bin/%{@}.first|' src/lib/libast/Mamfile > new.mam
eq "$(grep -c 'exec - mv %{INSTALLROOT}/bin/%{@} ' new.mam)" "1" "a new mamake beside the running one"
cat new.mam > src/lib/libast/Mamfile
# What the two remove are files; no directory is to go.
for f in bin/package src/lib/libast/Mamfile; do
  sed 's/rm -rf /rm -f /' $f > new.mam
  eq "$(grep -c 'rm -[a-z]*r' new.mam || true)" "0" "no directory removed by $f"
  cat new.mam > $f
done
# The header names a replacement for powl() where the libm has no powl(). It
# gets one that calculates with pow(), as the shell does for its other functions.
awk '{ print }
/^long double _ast_powl\(long double x, long double y\)$/ { f = 1 }
f && /^}$/ { print "# else"; print "long double _ast_powl(long double x, long double y)"; print "{"; print "\treturn x == 1.0L ? 1.0L : (long double)(*_ast_ppow)((double)x, (double)y);"; print "}"; f = 0 }' src/lib/libast/comp/omitted.c > new.c
eq "$(grep -c '^long double _ast_powl' new.c)" "2" "a pow() for long double"
cat new.c > src/lib/libast/comp/omitted.c
# A converter that is used again is first reset with a null pointer, which ends
# the program in the libc's iconv(). This one passes it on in a form that works.
"$CC" -O2 -Wall -c $TOOLS/hpuxc99-iconv.c -o hpuxc99-iconv.o
"$PERL" -pi -e 's/\biconv\(cc->cvt, NULL/hpux_iconv(cc->cvt, NULL/; s/\(_ast_iconv_f\)iconv;/(_ast_iconv_f)hpux_iconv;/; print "extern size_t hpux_iconv();\n" if /^#define RETURN/' src/lib/libast/comp/iconv.c
eq "$(grep -c 'hpux_iconv' src/lib/libast/comp/iconv.c)" "3" "an iconv() that can be reset"
# GCC would answer the probes for these two itself, and the libm lacks them.
CCFLAGS="-O2 -D_HPUX_SOURCE -fno-builtin-frexpl -fno-builtin-ldexpl" LDFLAGS="$SRC/hpuxc99-iconv.o" SHELL=/usr/bin/ksh CC="$CC" run /usr/bin/ksh ./bin/package make
KS=$(ls "$SRC"/arch/*/bin/ksh)
[ -x "$KS" ] || { tail -n 40 make.out; echo "FAIL: no $KS"; exit 1; }
echo "== compiled: $(date)"
sh $TOOLS/make-implicit.sh make.out

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
cp "$KS" "$P/bin/ksh93"
chmod 755 "$P/bin/ksh93"
cp src/cmd/ksh93/sh.1 "$P/share/man/man1/ksh93.1"
chmod 644 "$P/share/man/man1/ksh93.1"
cp COPYRIGHT "$DOC/"
chmod 644 "$DOC/COPYRIGHT"
cp LICENSE.md "$DOC/"
chmod 644 "$DOC/LICENSE.md"
cp NEWS "$DOC/"
chmod 644 "$DOC/NEWS"
cp README.md "$DOC/"
chmod 644 "$DOC/README.md"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
X=$P/bin/ksh93
A=${KS%/bin/ksh}
"$CC" -D_HPUX_SOURCE -I"$A/include/ast" -o iconv-twice $R/ksh93-iconv-twice.c hpuxc99-iconv.o "$A/lib/libast.a" -lm
eq "$(./iconv-twice)" "1:0 2:0 " "a converter used twice"
cat > t.ksh << 'EOF'
print -- "${.sh.version}"
typeset -A m; m[a]=1; m[b]=2; print -- "${!m[@]}" "${#m[@]}"
print -- $((2.5 * 2)) $(( sqrt(16) )) ${x:-def} ${.sh.name:-}
s=hello; print -- "${s:1:3}" "${s/l/L}" "${s//l/L}"
compound c=(x=1 typeset -a y=(1 2 3)); print -- ${c.x} ${c.y[2]}
printf '%(%Y)T\n' '1970-01-02 UTC'
function f { typeset i; for ((i = 0; i < 3; i++)); do print -n "$i "; done; print; }; f
print one two | read a b; print -- "$b $a"
[[ abc123 =~ ^[a-z]+([0-9]+)$ ]] && print -- "${.sh.match[1]}"
cat <<< "here $s"
EOF
"$X" t.ksh > t.out 2>&1 || { cat t.out; exit 1; }
sed -n 1p t.out
eq "$(sed 1d t.out | tr '\n' '|')" "a b 2|5 4 def|ell heLlo heLLo|1 3|1970|0 1 2 |two one|123|here hello|" "arrays, numbers, strings, a pipe into read"
"$X" -c 'sleep 0.2 & wait $!; trap "print bye" EXIT; exit 3' > t.out || rc=$?
eq "$(cat t.out) ${rc:-0}" "bye 3" "a trap and a status"
cat > "$DOC/README.hpux" << 'EOF'
KornShell 93u+m 1.0.10, the Korn shell with its later fixes, for HP-UX 11.11, built with GCC 9.5.0
by recipes/ksh93/build.sh of the hpux-depots repository.

  ksh93 script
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

cp "$R/ksh93.psf" "$PSF"
for cs in ksh93.configure ksh93.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/ksh93-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/ksh93-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/ksh93-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/ksh93-build.status
trap - EXIT

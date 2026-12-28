#!/usr/bin/sh
# Colordiff 1.0.22, shows the output of diff in colours,
# for HP-UX 11.11 (PA-RISC, 32-bit), GCC 9.5.0. Runs as root on ama-hpux00.
# Not one of the hundred in docs/NEXT-100.md.
#
# Source: https://www.colordiff.org/colordiff-1.0.22.tar.gz
# The sha256 below is the one Homebrew's formula has.
#
# Scripts for Perl and sh. They start GNU diff, perl, less and gzip by their full
# names. The file of settings is /opt/colordiff/etc/colordiffrc.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/colordiff-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=1.0.22
TARSUM=f96f73c54521c53f14dc164d5a3920c9ca21a0e5f8e9613f43812a98af3e22af
TARBALL=/sd/xfer/src/colordiff-1.0.22.tar.gz
SRC=/build/src/colordiff-1.0.22
STAGE=/build/pkg/colordiff-${VER}
DEPOT=/build/depots/colordiff-${VER}
PSF=/build/src/colordiff.psf
PREFIX=/opt/colordiff
P="$STAGE$PREFIX"
X="$P/bin/colordiff"
DOC="$P/share/doc/colordiff"
T=/build/tmp/colordiff-smoke-check.$$
R=/sd/xfer/recipes
TOOLS=/sd/xfer/tools
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GTAR=/build/tools/gtar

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
for f in "$TARBALL" "$CC" "$MAKE" "$PERL" "$GTAR" $R/colordiff.psf $R/colordiff.configure $R/colordiff.unconfigure /opt/perl/bin/perl /opt/diffutils/bin/diff; do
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
cd "$SRC"
CPP=""

echo "== compile: $(date)"
: > make.out
# run <command>...: shown only if it fails.
run() {
  echo "$*" >> make.out
  "$@" >> make.out 2>&1 || { grep -E 'error:|undefined|Unsatisfied' make.out | head -n 40; tail -n 10 make.out; echo "FAIL: $*" | cut -c1-300; exit 1; }
}
: > make.out
echo "== compiled: $(date)"

mkdir -p "$P/bin" "$P/share/man/man1" "$DOC"
mkdir -p "$P/etc"
sed -e '1s|.*|#!/opt/perl/bin/perl|' -e 's|/etc/colordiffrc|/opt/colordiff/etc/colordiffrc|g' -e 's|^my \$diff_cmd     = "diff";|my $diff_cmd     = "/opt/diffutils/bin/diff";|' colordiff.pl > "$P/bin/colordiff"
eq "$(grep -c '= "/opt/diffutils/bin/diff";$' "$P/bin/colordiff")" "1" "the diff it starts"
sed -e '1s|.*|#!/usr/bin/sh|' -e 's/| perl /| \/opt\/perl\/bin\/perl /g' -e 's/| colordiff /| \/opt\/colordiff\/bin\/colordiff /' cdiff.sh > "$P/bin/cdiff"
eq "$(grep -c '/opt/perl/bin/perl' "$P/bin/cdiff") $(grep -c '/opt/colordiff/bin/colordiff' "$P/bin/cdiff")" "2 1" "the programs cdiff starts"
chmod 755 "$P/bin/colordiff" "$P/bin/cdiff"
for f in colordiffrc colordiffrc-lightbg colordiffrc-gitdiff; do
  sed 's|^diff_cmd=diff$|diff_cmd=/opt/diffutils/bin/diff|' $f > "$P/etc/$f"
  eq "$(grep -c '^diff_cmd=/opt/diffutils/bin/diff$' "$P/etc/$f")" "1" "the diff of $f"
done
chmod 644 "$P"/etc/*
cp colordiff.1 "$P/share/man/man1/colordiff.1"
chmod 644 "$P/share/man/man1/colordiff.1"
cp cdiff.1 "$P/share/man/man1/cdiff.1"
chmod 644 "$P/share/man/man1/cdiff.1"
cp COPYING "$DOC/"
chmod 644 "$DOC/COPYING"
cp README "$DOC/"
chmod 644 "$DOC/README"
cp CHANGES "$DOC/"
chmod 644 "$DOC/CHANGES"
sh $TOOLS/man-stage.sh "$P"

# No test waits for a key.
exec < /dev/null
echo "== smoke test: $(date)"
/usr/bin/sh -n "$P/bin/cdiff"
printf 'one\ntwo\n' > w1
printf 'one\n2\n' > w2
export HOME=$SRC
cp "$P/etc/colordiffrc" .colordiffrc
rc=0
"$P/bin/colordiff" --color=yes --color-patches=yes -u w1 w2 > w.out || rc=$?
eq "$rc $("$PERL" -ne '$r++ if /^\e\[[0-9;]*m-two/; $g++ if /^\e\[[0-9;]*m\+2/; END { print "$r $g" }' w.out)" "1 1 1" "a red line, a green line and the status of diff"
eq "$("$P/bin/colordiff" --color=no w1 w2 | tr '\n' '|')" "2c2|< two|---|> 2|" "without colour"
cat > "$DOC/README.hpux" << 'EOF'
colordiff 1.0.22, shows the output of diff in colours, for HP-UX 11.11, built with GCC 9.5.0
by recipes/colordiff/build.sh of the hpux-depots repository.

  colordiff -u old new
  diff -u old new | colordiff | less -R
  cdiff x.patch.gz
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
# Scripts only: depot-pread.sh has no program to look at.
"$PERL" $TOOLS/depot-buildpaths.pl -v "$P"

cp "$R/colordiff.psf" "$PSF"
for cs in colordiff.configure colordiff.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/colordiff-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/colordiff-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/colordiff-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/colordiff-build.status
trap - EXIT

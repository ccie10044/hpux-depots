#!/bin/sh
# Build pkgconf 3.0.12: pkgconf, which is also installed as pkg-config, and
# bomtool, spdxtool and pccritic. 11.11 has no pkg-config of its own.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
#
# The depot holds the four programs, pkg.m4 and the manuals. libpkgconf.a
# and its headers are left out: the library calls the C99 printf of
# tools/hpuxc99.c and the strnlen() below, which a program linked against
# it would not have.
#
# The manuals are mdoc, which HP's nroff cannot read. They are converted with
# the staged mandoc and tools/man-hpux.pl, so the mandoc recipe runs first.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/pkgconf-build.status' EXIT
VER=3.0.12
SRC=/build/src/pkgconf-${VER}
STAGE=/build/pkg/pkgconf-${VER}
DEPOT=/build/depots/pkgconf-${VER}
PSF=/build/src/pkgconf.psf
P="$STAGE/opt/pkgconf"
T=/build/tmp/pkgconf-check.$$
C99=/build/stage/pkgconf-hpuxc99
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
XZ=/usr/local/bin/xz
MANDOC=/build/pkg/mandoc-1.14.6/opt/mandoc/bin/mandoc
[ -x "$MANDOC" ] || MANDOC=/opt/mandoc/bin/mandoc
if [ ! -x "$MANDOC" ]; then
  echo "REFUSE: no mandoc. Build the mandoc recipe first."
  exit 1
fi

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# pkgconf reads these; the build and its tests start without them.
unset PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR PKG_CONFIG_TOP_BUILD_DIR || true

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# The archive is an .xz; it is unpacked in two steps, so that a failed xz
# stops the build here and not as a short tar file.
"$XZ" -dc /sd/xfer/src/pkgconf-${VER}.tar.xz > /build/src/pkgconf-${VER}.tar
"$GTAR" -C /build/src -xf /build/src/pkgconf-${VER}.tar
rm -f /build/src/pkgconf-${VER}.tar
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# pkgconf sizes its buffers with vsnprintf(NULL, 0, ...) and prints size_t
# with %zu. The 11.11 printf family does neither; tools/hpuxc99.c does.
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# What the libc lacks beyond that:
# strtoll()   <inttypes.h> has strtoimax(), which is __strtoll(). bomtool and
#             spdxtool read SOURCE_DATE_EPOCH with it.
# strnlen()   called by libpkgconf.
# mkdtemp(), setenv(), unsetenv()
#             called only by the package's test runner.
# The header that every file is compiled with must not bring in <string.h>:
# configure asks the compiler about an undeclared strchr(). So the functions
# are in a library of their own.
cat > "$C99/pkgconf-hpux.h" << 'EOF'
#include <stddef.h>
#include <inttypes.h>
#define strtoll(s, e, b) strtoimax(s, e, b)
size_t hpux_strnlen(const char *, size_t);
#define strnlen hpux_strnlen
char *hpux_mkdtemp(char *);
#define mkdtemp hpux_mkdtemp
int hpux_setenv(const char *, const char *, int);
#define setenv hpux_setenv
int hpux_unsetenv(const char *);
#define unsetenv hpux_unsetenv
EOF
cat > "$C99/pkgconf-hpux.c" << 'EOF'
#include <sys/types.h>
#include <sys/stat.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

size_t hpux_strnlen(const char *s, size_t max)
{
	size_t n;

	for (n = 0; n < max && s[n] != '\0'; n++)
		;
	return n;
}

/* The test runner makes a directory in the build tree with this for each
   test that needs one, and removes that directory with everything in it
   afterwards. So the answer is the template only when mkdir() has just made
   the directory: a template that does not end in XXXXXX, a name that exists,
   or any other failure gives NULL. */
char *hpux_mkdtemp(char *tmpl)
{
	static const char set[] = "abcdefghijklmnopqrstuvwxyz0123456789";
	static unsigned long count;
	size_t len = strlen(tmpl);
	unsigned long a, b;
	char *x;
	int try, i;

	if (len < 6 || strcmp(tmpl + len - 6, "XXXXXX") != 0) {
		errno = EINVAL;
		return NULL;
	}
	x = tmpl + len - 6;
	for (try = 0; try < 100; try++) {
		a = (unsigned long)getpid() + count;
		b = (unsigned long)time(NULL) + 31 * count;
		count++;
		for (i = 0; i < 3; i++) {
			x[i] = set[a % 36];
			a /= 36;
			x[3 + i] = set[b % 36];
			b /= 36;
		}
		if (mkdir(tmpl, 0700) == 0)
			return tmpl;
		if (errno != EEXIST)
			return NULL;
	}
	errno = EEXIST;
	return NULL;
}

int hpux_setenv(const char *name, const char *value, int overwrite)
{
	char *s;

	if (!overwrite && getenv(name) != NULL)
		return 0;
	s = malloc(strlen(name) + strlen(value) + 2);
	if (s == NULL)
		return -1;
	strcpy(s, name);
	strcat(s, "=");
	strcat(s, value);
	return putenv(s);
}

extern char **environ;

int hpux_unsetenv(const char *name)
{
	size_t len;
	char **from, **to;

	if (name == NULL || *name == '\0' || strchr(name, '=') != NULL) {
		errno = EINVAL;
		return -1;
	}
	if (environ == NULL)
		return 0;
	len = strlen(name);
	for (from = to = environ; *from != NULL; from++)
		if (strncmp(*from, name, len) != 0 || (*from)[len] != '=')
			*to++ = *from;
	*to = NULL;
	return 0;
}
EOF
"$CC" -O2 -Wall -c -o "$C99/pkgconf-hpux.o" "$C99/pkgconf-hpux.c"
ar rc "$C99/libpkgconfhpux.a" "$C99/pkgconf-hpux.o"

# -D_HPUX_SOURCE: configure adds -std=c99 and the X/Open macros of other
# systems. With those HP's headers declare neither strdup() nor
# strcasecmp(), and <sys/stat.h> has no S_ISLNK: the first build took the
# pointers strdup() returns for int, and its link stopped at "Unsatisfied
# symbols: S_ISLNK".
# --with-pkg-config-dir: where a .pc file is looked for when PKG_CONFIG_PATH
# does not name its directory. The depots keep theirs in
# /opt/<name>/lib/pkgconfig.
# --with-system-libdir, --with-system-includedir: the compiler searches these
# anyway, so pkgconf leaves -L/usr/lib and -I/usr/include out of its answers.
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-D_HPUX_SOURCE -include $C99/hpuxc99.h -include $C99/pkgconf-hpux.h" \
  LDFLAGS="-L$C99" LIBS="-lpkgconfhpux -lhpuxc99" \
  ./configure --prefix=/opt/pkgconf --disable-shared --enable-static \
  --with-pkg-config-dir=/usr/local/lib/pkgconfig:/usr/local/share/pkgconfig \
  --with-system-libdir=/usr/lib --with-system-includedir=/usr/include
"$MAKE" -j1
# The library is installed with the programs, as their prerequisite. It does
# not go into the depot (see the top of this file).
"$MAKE" install-binPROGRAMS install-m4dataDATA install-man install-dist_docDATA DESTDIR="$STAGE"
rm -f "${P:?}/lib/libpkgconf.a" "${P:?}/lib/libpkgconf.la"
rmdir "$P/lib"
for f in pkgconf bomtool spdxtool pccritic; do
  [ -x "$P/bin/$f" ]
done
ln -s pkgconf "$P/bin/pkg-config"

# The manuals, from mdoc to the man macros HP's nroff has. Then they are
# filtered for that nroff, and each is printed once the way HP's man does it.
for f in "$P"/share/man/man?/*; do
  "$MANDOC" -Tman "$f" > "$f.man7"
  grep '^\.TH ' "$f.man7" > /dev/null
  mv "$f.man7" "$f"
done
sh /sd/xfer/tools/man-stage.sh "$P"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree.
X="$P/bin/pkgconf"
mkdir -p "$T/pc"
cd "$T"
eq "$(cd "$STAGE" && find opt -type f -o -type l | sort | tr '\n' ' ')" \
  "opt/pkgconf/bin/bomtool opt/pkgconf/bin/pccritic opt/pkgconf/bin/pkg-config opt/pkgconf/bin/pkgconf opt/pkgconf/bin/spdxtool opt/pkgconf/share/aclocal/pkg.m4 opt/pkgconf/share/doc/pkgconf/AUTHORS opt/pkgconf/share/doc/pkgconf/CONTRIBUTING.md opt/pkgconf/share/doc/pkgconf/COPYING opt/pkgconf/share/doc/pkgconf/DCO opt/pkgconf/share/doc/pkgconf/README.md opt/pkgconf/share/man/man1/bomtool.1 opt/pkgconf/share/man/man1/pccritic.1 opt/pkgconf/share/man/man1/pkgconf.1 opt/pkgconf/share/man/man1/spdxtool.1 opt/pkgconf/share/man/man5/pc.5 opt/pkgconf/share/man/man5/pkgconf-personality.5 opt/pkgconf/share/man/man7/pkg.m4.7 " \
  "the files of the depot"
eq "$("$X" --version)" "$VER" "pkgconf --version"
eq "$("$P/bin/pkg-config" --version)" "$VER" "pkg-config --version"
"$X" --atleast-pkgconfig-version 0.29
rc=0
"$X" --atleast-pkgconfig-version 9.9 || rc=$?
eq "$rc" "1" "exit status of --atleast-pkgconfig-version 9.9"
eq "$("$X" --variable pc_path pkg-config)" "/usr/local/lib/pkgconfig:/usr/local/share/pkgconfig" "the default search path"
"$X" --dump-personality > personality.out
grep '^SystemIncludePaths: /usr/include$' personality.out > /dev/null
grep '^SystemLibraryPaths: /usr/lib$' personality.out > /dev/null

# Three packages: alpha requires beta, and gamma for a static link.
cat > pc/alpha.pc << 'EOF'
prefix=/opt/alpha
libdir=${prefix}/lib
includedir=${prefix}/include

Name: alpha
Description: first library of the smoke test
Version: 2.5.1
Requires: beta >= 1.2
Requires.private: gamma
Libs: -L${libdir} -lalpha
Libs.private: -lm
Cflags: -I${includedir} -DALPHA
EOF
cat > pc/beta.pc << 'EOF'
Name: beta
Description: second library
Version: 1.3
Libs: -L/usr/lib -lbeta
Cflags: -I/usr/include -I/opt/beta/include
EOF
cat > pc/gamma.pc << 'EOF'
Name: gamma
Description: third library
Version: 0.9
License: ISC
Libs: -L/opt/gamma/lib -lgamma
Cflags: -I/opt/gamma/include
EOF
# Without PKG_CONFIG_PATH the three are not found.
rc=0
"$X" --exists alpha || rc=$?
eq "$rc" "1" "exit status of --exists alpha without PKG_CONFIG_PATH"
PKG_CONFIG_PATH=$T/pc
export PKG_CONFIG_PATH
eq "$("$X" --modversion alpha)" "2.5.1" "--modversion alpha"
eq "$("$X" --cflags alpha)" "-I/opt/alpha/include -DALPHA -I/opt/beta/include -I/opt/gamma/include" "--cflags alpha"
eq "$("$X" --libs alpha)" "-L/opt/alpha/lib -lalpha -lbeta" "--libs alpha"
eq "$("$X" --static --libs alpha)" "-L/opt/alpha/lib -lalpha -lm -lbeta -L/opt/gamma/lib -lgamma" "--static --libs alpha"
eq "$("$X" --cflags --keep-system-cflags beta)" "-I/usr/include -I/opt/beta/include" "--cflags --keep-system-cflags beta"
eq "$("$X" --libs --keep-system-libs beta)" "-L/usr/lib -lbeta" "--libs --keep-system-libs beta"
eq "$("$X" --print-requires alpha)" "beta >= 1.2" "--print-requires alpha"
eq "$("$X" --print-requires-private alpha)" "gamma" "--print-requires-private alpha"
eq "$("$X" --print-provides alpha)" "alpha = 2.5.1" "--print-provides alpha"
eq "$("$X" --variable libdir alpha)" "/opt/alpha/lib" "--variable libdir alpha"
eq "$("$X" --define-variable=prefix=/x --libs-only-L alpha)" "-L/x/lib" "--define-variable=prefix=/x --libs-only-L alpha"
eq "$("$X" --libs-only-l alpha beta)" "-lalpha -lbeta" "--libs-only-l alpha beta"
eq "$("$X" --cflags-only-I alpha)" "-I/opt/alpha/include -I/opt/beta/include -I/opt/gamma/include" "--cflags-only-I alpha"
eq "$("$X" --list-package-names | sort | tr '\n' ' ')" "alpha beta gamma pkg-config pkgconf " "--list-package-names"
"$X" --exists alpha
"$X" --atleast-version 2.5 alpha
"$X" --validate alpha
rc=0
"$X" --max-version 2.5 alpha || rc=$?
eq "$rc" "1" "exit status of --max-version 2.5 alpha"
rc=0
"$X" --print-errors --exists 'alpha >= 3' > older.out 2>&1 || rc=$?
eq "$rc" "1" "exit status of --exists 'alpha >= 3'"
grep "^Package 'alpha' has version '2.5.1', required version is '>= 3'\$" older.out > /dev/null
rc=0
"$X" --print-errors --cflags nosuch > nosuch.out 2>&1 || rc=$?
eq "$rc" "1" "exit status of --cflags nosuch"
grep '^Package nosuch was not found in the pkg-config search path\.$' nosuch.out > /dev/null
rc=0
"$X" --bogus > bogus.out 2>&1 || rc=$?
eq "$rc" "1" "exit status of --bogus"
eq "$(head -n 1 bogus.out)" "pkgconf: unknown option -- bogus" "the message for --bogus"

# bomtool and spdxtool date their output from SOURCE_DATE_EPOCH, which they
# read with strtoll().
SOURCE_DATE_EPOCH=1700000000
export SOURCE_DATE_EPOCH
"$P/bin/bomtool" alpha > bom.out
grep '^SPDXVersion: SPDX-2\.2$' bom.out > /dev/null
grep '^Created: 2023-11-14T22:13:20Z$' bom.out > /dev/null
eq "$(grep '^PackageName: ' bom.out | tr '\n' ' ')" "PackageName: alpha@2.5.1 PackageName: beta@1.3 PackageName: gamma@0.9 " "the packages of bomtool alpha"
grep '^PackageLicenseDeclared: ISC$' bom.out > /dev/null
# spdxtool writes JSON; perl's JSON::PP reads it back.
"$P/bin/spdxtool" alpha > spdx.json
cat > spdx.pl << 'EOF'
use JSON::PP;
my $d = decode_json(join '', <STDIN>);
my @g = @{$d->{'@graph'}};
print join(',', sort map { $_->{name} // () } grep { ($_->{type} // '') =~ /Package/ } @g), "\n";
EOF
eq "$(perl spdx.pl < spdx.json)" "alpha,beta,gamma" "the packages in the JSON of spdxtool alpha"
eq "$(grep -c '2023-11-14T22:13:20Z' spdx.json)" "1" "lines of spdxtool alpha with the date"
"$P/bin/pccritic" alpha > critic.out
grep '^  score: 90/100  grade: A  (0 critical, 0 major, 2 minor, 2 info)$' critic.out > /dev/null
rc=0
"$P/bin/pccritic" nosuch > critic2.out 2>&1 || rc=$?
eq "$rc" "1" "exit status of pccritic nosuch"
eq "$(cat critic2.out)" "pccritic: could not load 'nosuch'" "the message of pccritic nosuch"
unset PKG_CONFIG_PATH SOURCE_DATE_EPOCH

# The macros configure scripts use.
eq "$(grep -c '^AC_DEFUN(\[PKG_CHECK_MODULES\],$' "$P/share/aclocal/pkg.m4")" "1" "definitions of PKG_CHECK_MODULES in pkg.m4"

# The manuals through HP's nroff: no complaint, and the text is there.
: > man.err
for f in "$P"/share/man/man?/*; do
  b=$(basename "$f")
  nroff -man "$f" 2>> man.err | col -bx > "$b.txt"
  n=$(wc -l < "$b.txt")
  if [ "$n" -lt 60 ]; then
    echo "SMOKE FAIL: nroff -man made $n lines of $b"
    exit 1
  fi
done
eq "$(wc -l < man.err | tr -d ' ')" "0" "lines HP nroff -man complained about in the manuals"
grep 'pkgconf - a system for configuring build dependency information' pkgconf.1.txt > /dev/null
grep 'PKG_CONFIG_PATH only, ignoring PKG_CONFIG_LIBDIR' pkgconf.1.txt > /dev/null
# pc.5 writes this apostrophe as \[u2019]; nroff drops what it does not know.
grep "It's possible to assign multiple license tags" pc.5.txt > /dev/null

for f in pkgconf.1.txt bomtool.1.txt spdxtool.1.txt pccritic.1.txt pc.5.txt pkgconf-personality.5.txt \
    pkg.m4.7.txt man.err personality.out older.out nosuch.out bogus.out bom.out spdx.json spdx.pl \
    critic.out critic2.out; do
  rm -f "${T:?}/$f"
done
rm -f "${T:?}/pc/alpha.pc" "${T:?}/pc/beta.pc" "${T:?}/pc/gamma.pc"
rmdir "$T/pc"
cd /build/tmp
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Every printf call of the package goes to hpuxc99.c.
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"

cp /sd/xfer/recipes/pkgconf.psf "$PSF"
for cs in pkgconf.configure pkgconf.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/pkgconf-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/pkgconf-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/pkgconf-build.status
trap - EXIT

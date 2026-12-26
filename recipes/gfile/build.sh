#!/bin/sh
# Build file 5.48, the file type guesser, with its magic database.
# HP's file stays file. This one is gfile.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/gfile-build.status' EXIT
VER=5.48
SRC=/build/src/file-${VER}
STAGE=/build/pkg/gfile-${VER}
DEPOT=/build/depots/gfile-${VER}
PSF=/build/src/gfile.psf
P="$STAGE/opt/gfile"
T=/build/tmp/gfile-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp /build/stage
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH, and so does the
# check of "file -z" below.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# file prints sizes and offsets with "%zu" and "%jd" (50 such formats in
# src/), which the 11.11 printf writes as "zu" and "jd". tools/hpuxc99.c
# knows them, and the package is compiled so that all its printf calls go
# there; its own vasprintf(), asprintf() and dprintf() end in those calls.
C99=/build/stage/gfile-hpuxc99
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
# Two functions the 11.11 libc does not have:
# strtoull()  HP's <inttypes.h> has strtoumax(), which is __strtoull() in a
#             32-bit program. Without this the link of file stopped at
#             "Unsatisfied symbols: strtoull".
# setenv()    only the package's test program calls it, to set TZ.
# The header that every file is compiled with must not bring in <string.h>:
# configure asks the compiler about an undeclared strchr(), and with the
# declaration in sight it ends with "cannot make gcc report undeclared
# builtins". So setenv() is a function in a library of its own.
cat > "$C99/file-hpux.h" << 'EOF'
#include <inttypes.h>
#define strtoull(s, e, b) strtoumax(s, e, b)
int hpux_setenv(const char *, const char *, int);
#define setenv hpux_setenv
EOF
cat > "$C99/file-hpux.c" << 'EOF'
#include <stdlib.h>
#include <string.h>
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
EOF
"$CC" -O2 -c -o "$C99/file-hpux.o" "$C99/file-hpux.c"
rm -f "$C99/libfilehpux.a"
ar rc "$C99/libfilehpux.a" "$C99/file-hpux.o"

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/file-${VER}.tar.gz
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# --disable-shared: the file program holds libmagic; the depot also has
#   libmagic.a and magic.h.
# The compression libraries are left out, so the depot loads nothing from
# outside /usr/lib. "file -z" then starts gzip, bzip2 or xz from PATH to look
# inside a compressed file.
# file brings its own getopt_long(), getline(), strlcpy(), strcasestr() and
# the other functions the libc lacks; configure finds what is missing.
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-include $C99/hpuxc99.h -include $C99/file-hpux.h -D_LARGEFILE_SOURCE" \
  LDFLAGS="-L$C99" LIBS="-lfilehpux -lhpuxc99" \
  ./configure --prefix=/opt/gfile --disable-shared --enable-static \
  --disable-zlib --disable-bzlib --disable-xzlib --disable-zstdlib --disable-lzlib \
  --disable-lrziplib --disable-libseccomp
"$MAKE" -j1
# The package's own tests: 83 files, each with the answer file must give.
"$MAKE" -j1 check > "$SRC/check.log" 2>&1 || { tail -n 30 "$SRC/check.log"; exit 1; }
n=$(grep -c '^Running test: ' "$SRC/check.log")
echo "make check: $n test files, all with the expected answer"
[ "$n" -ge 83 ]
"$MAKE" install DESTDIR="$STAGE"
[ -f "$P/share/misc/magic.mgc" ]

# The manual pages, for HP's man: from the mdoc macros its nroff does not have
# to the man macros, and printed once the way HP's man does it.
sh /sd/xfer/tools/man-stage.sh "$P"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree. The program looks for its database under
# /opt/gfile, where nothing is installed yet, so MAGIC names the staged one.
X="$P/bin/file"
MAGIC="$P/share/misc/magic.mgc"
export MAGIC
mkdir -p "$T/d"
cd "$T"
eq "$("$X" --version | tr '\n' ' ')" "file-$VER magic file from $MAGIC " "--version"
# Without MAGIC it is the installed path.
eq "$(unset MAGIC; "$X" --version | tr '\n' ' ')" "file-$VER magic file from /opt/gfile/share/misc/magic " "--version without MAGIC"
echo 'plain words' > text.txt
printf '#!/usr/bin/sh\necho hi\n' > script.sh
printf '{"a": [1, 2, {"b": null}]}\n' > data.json
printf 'caf\303\251 na\303\257ve\n' > utf8.txt
printf 'caf\351\n' > latin1.txt
: > empty
ln -s text.txt link
gzip -c text.txt > text.gz
"$GTAR" -cf a.tar text.txt script.sh
perl -e 'binmode STDOUT; print "\x89PNG\r\n\x1a\n", pack("N", 13), "IHDR", pack("NNCCCCC", 640, 480, 8, 2, 0, 0, 0), pack("N", 0)' > image.png
perl -e 'binmode STDOUT; print "GIF89a", pack("vv", 320, 200), "\x80\x00\x00"' > image.gif
perl -e 'binmode STDOUT; print "%PDF-1.4\n%\xe2\xe3\xcf\xd3\n"' > doc.pdf
perl -e 'binmode STDOUT; print "\x7fELF\x02\x01\x01\x00", "\x00" x 8, pack("vvV", 2, 62, 1), "\x00" x 40' > elf64
# ask <file> <answer>
ask() {
  eq "$("$X" "$1")" "$1: $2" "file $1"
}
ask text.txt "ASCII text"
ask script.sh "a /usr/bin/sh script, ASCII text executable"
ask data.json "JSON text data"
ask utf8.txt "Unicode text, UTF-8 text"
ask latin1.txt "ISO-8859 text"
ask empty "empty"
ask link "symbolic link to text.txt"
ask d "directory"
ask a.tar "POSIX tar archive (GNU)"
ask image.png "PNG image data, 640 x 480, 8-bit/color RGB, non-interlaced"
ask image.gif "GIF image data, version 89a, 320 x 200"
ask doc.pdf "PDF document, version 1.4"
ask elf64 "ELF 64-bit LSB executable, x86-64, version 1 (SYSV)"
# The date in the answer for a gzip file is the day of the build.
eq "$("$X" text.gz | sed 's/, last modified: [^,]*,/,/')" 'text.gz: gzip compressed data, was "text.txt", from Unix, original size modulo 2^32 12' "file text.gz"
# What this system is made of: SOM programs and libraries, the ELF kernel,
# a compressed manual page, an SD-UX depot.
ask "$X" "PA-RISC1.1 shared executable dynamically linked - not stripped"
ask /usr/bin/sh "PA-RISC1.1 shared executable dynamically linked"
ask /usr/lib/libc.2 "PA-RISC2.0 shared library - not stripped"
ask /usr/lib/libc.a "current ar archive - PA-RISC1.1 relocatable library"
ask /stand/vmunix "ELF 64-bit MSB executable, PA-RISC, 2.0 (LP64) version 1 (HP-UX), statically linked, not stripped"
ask /usr/share/man/man1.Z/ls.1 "compress'd data 16 bits"
# Options: brief, MIME, follow a link, look inside, standard input.
eq "$("$X" -b text.txt)" "ASCII text" "-b"
eq "$("$X" -i text.txt)" "text.txt: text/plain; charset=us-ascii" "-i, plain text"
eq "$("$X" -i utf8.txt)" "utf8.txt: text/plain; charset=utf-8" "-i, UTF-8 text"
eq "$("$X" -i image.png)" "image.png: image/png; charset=binary" "-i, an image"
eq "$("$X" --mime-type -b data.json)" "application/json" "--mime-type -b"
eq "$("$X" -L link)" "link: ASCII text" "-L"
eq "$("$X" -z text.gz | cut -c1-44)" "text.gz: ASCII text (gzip compressed data, w" "-z starts gzip"
eq "$(echo 'plain words' | "$X" -)" "/dev/stdin: ASCII text" "standard input"
# A file that is not there: said, with status 0; with -E it is an error.
eq "$("$X" no-such-file)" "no-such-file: cannot open \`no-such-file' (No such file or directory)" "a file that is not there"
rc=0
"$X" -E no-such-file > e.out 2>&1 || rc=$?
eq "$rc" "1" "exit status with -E for a file that is not there"
# No database: an error, not a guess.
rc=0
"$X" -m /no/such/magic text.txt > m.out 2>&1 || rc=$?
eq "$rc" "1" "exit status without a magic database"
eq "$(cat m.out)" "file: could not find any valid magic files! (No such file or directory)" "the message without a magic database"
# The library, linked into a program.
cat > t.c << 'EOF'
#include <stdio.h>
#include <magic.h>
int main(int argc, char **argv)
{
	magic_t m = magic_open(MAGIC_MIME_TYPE);
	const char *r;
	if (m == NULL || magic_load(m, argv[1]) != 0)
		return 2;
	r = magic_file(m, argv[2]);
	if (r == NULL)
		return 3;
	printf("%s version %d\n", r, magic_version());
	magic_close(m);
	return 0;
}
EOF
# -lm: HP's isgreater() and isless() are functions of libm.
"$CC" -O2 -I"$P/include" -o t t.c "$P/lib/libmagic.a" -L"$C99" -lhpuxc99 -lm
eq "$(./t "$MAGIC" image.gif)" "image/gif version 548" "a program linked with libmagic.a"

cd "$SRC"
for f in text.txt script.sh data.json utf8.txt latin1.txt empty link text.gz a.tar image.png image.gif doc.pdf elf64 e.out m.out t.c t; do
  rm -f "${T:?}/$f"
done
rmdir "$T/d" "$T"
unset MAGIC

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

cp /sd/xfer/recipes/gfile.psf "$PSF"
for cs in gfile.configure gfile.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gfile-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gfile-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gfile-build.status
trap - EXIT

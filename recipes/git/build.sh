#!/bin/sh
# Build git 2.98.0 for HP-UX 11.11 PA-RISC under /opt/git. HTTP and HTTPS come
# from the static libcurl, OpenSSL and zlib archives of those three depots, so
# no program of this depot loads a library outside /usr/lib.
# Build curl, openssl and zlib first: the archives are taken from the trees
# those builds staged, and from /opt only when there is no such tree.
# At run time: https:// needs a CA file named by http.sslCAInfo or
# GIT_SSL_CAINFO (recipes/curl gives curl's configure no CA bundle) and a
# seed from prngd; ssh:// needs an ssh program on PATH; the pager is
# /usr/local/bin/less, from the less depot.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/git-build.status' EXIT

VER=2.98.0
SRC=/build/src/git-${VER}
STAGE=/build/pkg/git-${VER}
DEPOT=/build/depots/git-${VER}
PSF=/build/src/git.psf
P="$STAGE/opt/git"
T=/build/tmp/git-check.$$
G=/build/tmp/git-gate.$$
PR=/build/tmp/git-probe.$$
B=/build/tmp/git-gnu-first
STATIC=/build/stage/git-static-libs
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# libcurl.a, libssl.a, libcrypto.a and libz.a are copied into three programs
# of this depot. The trees that the curl, openssl and zlib recipes staged are
# compiled with -fno-tree-sra (README, the word load through a byte pointer);
# what was installed before 2026-12-24 is not. The staged tree is taken when
# there is one. The headers of both are the same files.
CURL=/build/pkg/curl-8.24.0/opt/curl
[ -f "$CURL/lib/libcurl.a" ] || CURL=/opt/curl
SSLLIB=/build/pkg/openssl-3.5.10/opt/openssl/lib/pa1.1
[ -f "$SSLLIB/libssl.a" ] || SSLLIB=/opt/openssl/lib/pa1.1
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi

mkdir -p /build/src /build/pkg /build/stage /build/depots /build/log /build/tmp

# What the build takes from the staging share and from other depots. A missing
# one stops the build here, and not hours later at the link of
# git-remote-http.
for f in /sd/xfer/src/git-${VER}.tar.xz /sd/xfer/src/git-manpages-${VER}.tar.xz \
    /sd/xfer/recipes/git-csprng-hpux.patch /sd/xfer/recipes/git-install.sh \
    /sd/xfer/recipes/git.psf /sd/xfer/recipes/git.configure \
    /sd/xfer/recipes/git.unconfigure /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-pstat.sh /sd/xfer/tools/depot-iconv.sh \
    /sd/xfer/tools/depot-fnmatch.sh /sd/xfer/tools/depot-mktemp.sh \
    /sd/xfer/tools/depot-printf.sh /sd/xfer/tools/depot-pread.sh \
    /usr/local/bin/xz "$GTAR" "$CC" "$MAKE" \
    "$CURL/bin/curl-config" "$CURL/include/curl/curl.h" "$CURL/lib/libcurl.a" \
    "$SSLLIB/libssl.a" "$SSLLIB/libcrypto.a" \
    "$ZLIB/include/zlib.h" "$ZLIB/lib/libz.a"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing. git needs its two archives, the git-* recipe files and the depot-* tools staged, and the curl, openssl and zlib depots built or installed with their static archives (libcurl.a, libssl.a, libcrypto.a, libz.a)." >&2
    exit 1
  fi
done
echo "libcurl from $CURL, OpenSSL from $SSLLIB, zlib from $ZLIB"
# recipes/curl gives the flag to configure as an argument, so curl-config
# knows it. A libcurl.a from before that would go into git-remote-http as it
# is.
if ! "$CURL/bin/curl-config" --configure | grep -e '-fno-tree-sra' > /dev/null; then
  echo "REFUSE: $CURL/lib/libcurl.a was not compiled with -fno-tree-sra (curl-config --configure does not name it). Run build-curl.sh first." >&2
  exit 1
fi

# GNU awk and GNU sed go first in PATH for this build when there is one: the
# installed depot, or else the tree its build staged under /build/pkg. git
# makes five source files with sed and awk scripts (command-list.h,
# config-list.h, hook-list.h and two for the unit tests). The awk one prints a
# string of about 20,000 bytes, and HP awk stops at input lines of 3,000;
# whether it holds such a string was not tried. With neither, HP's programs
# are used, and the counts below say whether they were enough.
mkdir -p "$B"
rm -f "$B/awk" "$B/sed"
# A tree named *.old.* is one that a rerun moved aside; it sorts first.
for c in /opt/gawk/bin/gawk /build/pkg/gawk-*/opt/gawk/bin/gawk; do
  case "$c" in *.old.*) continue ;; esac
  if [ -x "$c" ]; then
    ln -s "$c" "$B/awk"
    break
  fi
done
for c in /opt/gsed/bin/sed /build/pkg/gsed-*/opt/gsed/bin/sed; do
  case "$c" in *.old.*) continue ;; esac
  if [ -x "$c" ]; then
    ln -s "$c" "$B/sed"
    break
  fi
done
PATH="$B:/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
ls -l "$B"

# git includes <inttypes.h> and never <stdint.h> (compat/posix.h:165), and
# has no stand-in for the C99 names it takes from there: SIZE_MAX is in every
# file (git-compat-util.h:924) and in an #if (git-zlib.c:172). The 11.11
# <inttypes.h> has no SIZE_MAX (recipes/python3/build.sh met that). GCC 9.5
# has a <stdint.h> of its own, which findutils' configure found on this host.
# Each name git uses is tried here; one that is missing comes from that
# header, or else from the compiler's own __NAME__ macro. A missing printf
# macro gets the letters of a 32-bit program, where intmax_t is long long.
has() {
  {
    echo "#include <inttypes.h>"
    echo "#ifndef $2"
    echo "#error $2 is not defined"
    echo "#endif"
    echo "${3:-unsigned long long probe =} $2;"
  } > "$PR/p.c"
  "$CC" $1 -c -o "$PR/p.o" "$PR/p.c" > /dev/null 2>&1
}
mkdir -p "$PR"
C99DEF=
C99FMT=
miss=
for n in SIZE_MAX PTRDIFF_MAX UINT8_MAX UINT16_MAX UINT32_MAX UINT64_MAX \
    INT32_MAX INTMAX_MAX UINTMAX_MAX; do
  has "" $n || miss="$miss $n"
done
if [ -n "$miss" ]; then
  echo "<inttypes.h> does not define:$miss"
  if has "-include stdint.h" SIZE_MAX; then
    C99DEF="-include stdint.h"
  fi
  for n in $miss; do
    has "$C99DEF" $n || C99DEF="$C99DEF -D$n=__${n}__"
  done
  for n in $miss; do
    if ! has "$C99DEF" $n; then
      echo "REFUSE: $CC gives no value for $n, tried with [$C99DEF]. git cannot be compiled without it." >&2
      exit 1
    fi
  done
fi
for n in PRIuMAX PRIdMAX PRIxMAX PRIoMAX PRIu32 PRIx32 PRIu64 PRIx64 PRId64 \
    SCNuMAX; do
  has "$C99DEF" $n "const char *probe =" && continue
  case $n in
  *32) l= ;;
  *) l=ll ;;
  esac
  C99FMT="$C99FMT -D$n='\"$l$(echo $n | cut -c4)\"'"
done
rm -f "$PR/p.c" "$PR/p.o"
echo "C99 names added on the compiler's command line: [$C99DEF$C99FMT]"

# HP ld takes a shared library before an archive of the same name in one
# directory, and /opt/openssl and /opt/zlib hold both. This directory holds
# only the archives.
mkdir -p "$STATIC"
for a in "$SSLLIB/libssl.a" "$SSLLIB/libcrypto.a" "$ZLIB/lib/libz.a"; do
  b=$(basename "$a")
  rm -f "$STATIC/$b"
  ln -s "$a" "$STATIC/$b"
done

# What a program has to be linked with when libcurl is inside it, as curl's
# own curl-config lists it: libcurl.a by its full name, then -lssl -lcrypto
# -lz and whatever else curl's configure found. The -L words are left out,
# because they name the directories that hold the shared libraries. curl-config
# names the archive where the depot will install it; the one to link is in
# $CURL.
CURLLIBS=
for w in $("$CURL/bin/curl-config" --static-libs); do
  case "$w" in
  -L*|-Wl,+b*) ;;
  /opt/curl/lib/libcurl.a) CURLLIBS="$CURLLIBS $CURL/lib/libcurl.a" ;;
  *) CURLLIBS="$CURLLIBS $w" ;;
  esac
done
case "$CURLLIBS" in
*"$CURL/lib/libcurl.a"*) ;;
*)
  echo "REFUSE: curl-config --static-libs does not name $CURL/lib/libcurl.a; it printed [$CURLLIBS]" >&2
  exit 1
  ;;
esac
echo "libcurl link words:$CURLLIBS"
# The same words link a three-line program now, in the order git's Makefile
# gives them. A word that is wrong shows here, and not hours later at the
# link of git-remote-http. curl_version() asks OpenSSL for no random bytes.
cat > "$PR/c.c" << 'EOF'
#include <stdio.h>
#include <curl/curl.h>
int main(void) { printf("%s\n", curl_version()); return 0; }
EOF
"$CC" -O2 -I"$CURL/include" -o "$PR/c" "$PR/c.c" -L"$STATIC" $CURLLIBS -lz || {
  echo "REFUSE: a program that calls libcurl does not link with [-L$STATIC$CURLLIBS -lz]" >&2
  exit 1
}
v=$("$PR/c" || true)
echo "linked into that program: $v"
case "$v" in
libcurl/*) ;;
*)
  echo "REFUSE: the program linked with libcurl.a did not print curl's version" >&2
  exit 1
  ;;
esac
rm -f "$PR/c.c" "$PR/c"
rmdir "$PR"

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done

# The source comes as .tar.xz; xz is the one from the xz depot.
/usr/local/bin/xz -dc /sd/xfer/src/git-${VER}.tar.xz | "$GTAR" -C /build/src -xf -
cd "$SRC"

# 11.11 has no /dev/urandom. git names every temporary file with bytes from
# csprng_bytes(), which reads that device: without the patch "git add" cannot
# write one object ("unable to get random bytes for temporary file"). The
# patch falls back to the time of day, the process ID and a counter, only
# when the device cannot be opened.
/usr/bin/patch -p0 wrapper.c < /sd/xfer/recipes/git-csprng-hpux.patch
grep "hpux_weak_bytes" wrapper.c > /dev/null

# git has no configure step that is needed: config.mak.uname has an HP-UX
# section (NO_IPV6, NO_SETENV, NO_MKDTEMP, SNPRINTF_RETURNS_BOGUS,
# GIT_TEST_CMP = cmp and more), and config.mak adds what 11.11 and this host
# need. The test suite's Makefile reads the same file.
#   CC, CFLAGS      gcc 4.6.1 miscompiles the bundled GNU regex at -O2.
#   INSTALL         git wants a BSD install; HP's /usr/bin/install is another
#                   program. git-install.sh does the three forms git uses.
#   NO_RUST         2.98 compiles its Rust sources unless this is set; there
#                   is no Rust for PA-RISC.
#   NO_REGEX        the libc regexec() has no REG_STARTEND.
#   NO_ICONV        the libc iconv knows UTF-8 only as "utf8" and faults on a
#                   null input pointer.
#   NO_OPENSSL      SHA-1 and SHA-256 are git's own code. OpenSSL is only
#                   inside the three programs that hold libcurl.
#   NO_PTHREADS     git never sets a thread's stack size, and recv_sideband()
#                   alone puts a 65 KB buffer on it. The default stack of a
#                   32-bit thread is taken to be 64 KB; that was not looked up
#                   on the host. One CPU: nothing is lost.
#   NO_PERL, NO_PYTHON, NO_TCLTK, NO_GETTEXT, NO_EXPAT
#                   no run-time dependency on another depot. PERL_PATH and
#                   TEST_SHELL_PATH are for the test suite only.
#   NO_GITWEB       with NO_PERL gitweb is not installed, but "make all" still
#                   writes gitweb.cgi with a sed script unless this is set.
#   HAVE_DEV_TTY    prompts read /dev/tty and not getpass().
#   INSTALL_SYMLINKS  the built-ins, about 145 names, become symbolic links to
#                   bin/git. Hard links were not tried with swpackage; as
#                   copies they would be most of a gigabyte.
#   DEFAULT_PAGER   by full name, so that a PATH without /usr/local/bin does
#                   not end "git log" with "unable to execute pager".
#   The next two were not looked up on the host. Each puts a few lines of
#   git's own code in the place of a libc call and is right on any system.
#   NEED_ACCESS_ROOT_HANDLER  access(X_OK) may say yes to root for a file with
#                   no execute bit, as on AIX; git would then try to run a
#                   hook that is not executable. The smoke test has that case.
#   NO_LIBGEN_H     basename() and dirname() come from compat/basename.c, not
#                   from libc or, where libc has none, libgen.
#   NO_PREAD        git is compiled with 64-bit file offsets, and on 11.11
#                   pread() stays the 32-bit call whatever off_t is
#                   (tools/depot-pread.sh): it read the end of a pack from
#                   offset 0, and every pack git had just written was a
#                   "packfile ... does not match index". compat/pread.c is
#                   lseek() and read().
#   -D_REENTRANT    declares localtime_r and gmtime_r.
#   -D_LARGEFILE_SOURCE  declares ftello.
#   -Dstrtoull=strtoumax  libc has no strtoull; inttypes.h maps strtoumax to
#                   the function it does have.
#   CURL_LDFLAGS    set, so that git does not ask curl-config --libs, which
#                   names the shared libcurl. CURLDIR and ZLIB_PATH are not
#                   used: both add -Wl,-rpath, which HP ld does not know.
#   -Dfflush=hpux_fflush  git calls fflush(NULL) before it starts a program, and
#                   that of the 11.11 libc drops what was read from a pipe:
#                   with a clean filter, "git update-index --stdin" and "git
#                   hash-object --stdin-paths" did the first name of the list
#                   and left out the others without a word.
"$CC" -std=gnu99 -O2 -c /sd/xfer/tools/hpux-fflush.c -o hpux-fflush.o
cat > config.mak << EOF
CC = $CC
CFLAGS = -O2
prefix = /opt/git
SHELL_PATH = /usr/bin/sh
TEST_SHELL_PATH = /opt/bash/bin/bash
PERL_PATH = /opt/perl/bin/perl
TAR = $GTAR
INSTALL = /usr/bin/sh /sd/xfer/recipes/git-install.sh
DEFAULT_PAGER = /usr/local/bin/less
NO_RUST = YesPlease
NO_REGEX = NeedsStartEnd
NO_ICONV = YesPlease
NO_OPENSSL = YesPlease
NO_PTHREADS = YesPlease
NO_PERL = YesPlease
NO_PYTHON = YesPlease
NO_TCLTK = YesPlease
NO_GETTEXT = YesPlease
NO_EXPAT = YesPlease
NO_GITWEB = YesPlease
HAVE_DEV_TTY = YesPlease
FREAD_READS_DIRECTORIES = UnfortunatelyYes
NEED_ACCESS_ROOT_HANDLER = UnfortunatelyYes
NO_LIBGEN_H = YesPlease
NO_PREAD = YesPlease
INSTALL_SYMLINKS = YesPlease
BASIC_CFLAGS += -D_REENTRANT -D_LARGEFILE_SOURCE -Dstrtoull=strtoumax
BASIC_CFLAGS += $C99DEF$C99FMT
BASIC_CFLAGS += -I$ZLIB/include -I$CURL/include
BASIC_CFLAGS += -Dfflush=hpux_fflush
EXTLIBS += $SRC/hpux-fflush.o
LDFLAGS = -L$STATIC
CURL_CONFIG = $CURL/bin/curl-config
CURL_LDFLAGS =$CURLLIBS
EOF
cat config.mak

# The generated lists first. A short one shows hours later as a compile
# error, or not at all: a hook or a command that git does not know.
gen() {
  n=$(grep -c "$2" "$1" || true)
  if [ "$n" != "$3" ]; then
    echo "GENERATED FAIL: $1 has $n entries, want $3. A sed or awk script of the source tree made it; install the gawk and gsed depots and run this again." >&2
    exit 1
  fi
}
"$MAKE" -j1 V=1 generated-hdrs
gen command-list.h '^[[:space:]]*{ "' 195
gen config-list.h '^[[:space:]]*"' 762
gen hook-list.h '^[[:space:]]*"' 29
grep '"git-add", N_("Add file contents to the index")' command-list.h > /dev/null
grep '"core.editor",' config-list.h > /dev/null
grep '"pre-commit",' hook-list.h > /dev/null
decls=$(grep -c '^extern void test_' t/unit-tests/clar-decls.h || true)
gen t/unit-tests/clar-decls.h '^extern void test_' 288
gen t/unit-tests/clar.suite '&test_' "$decls"
gen t/unit-tests/clar.suite '^static const size_t _clar_suite_count = 29;$' 1

"$MAKE" -j1 V=1
"$MAKE" -j1 V=1 install DESTDIR="$STAGE"

# The manual pages come ready made from upstream; building them needs
# asciidoc and xmlto.
mkdir -p "$P/share/man"
/usr/local/bin/xz -dc /sd/xfer/src/git-manpages-${VER}.tar.xz |
  "$GTAR" -C "$P/share/man" --no-same-owner -xf -
test -f "$P/share/man/man1/git.1"

# Smoke test from the staged tree. /opt/git is not there yet, or holds an
# older depot, so the programs and the templates are taken from the stage and
# the system and user configuration are switched off.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
GIT="$P/bin/git"
GIT_EXEC_PATH="$P/libexec/git-core"
GIT_TEMPLATE_DIR="$P/share/git-core/templates"
GIT_CONFIG_NOSYSTEM=1
GIT_CONFIG_GLOBAL=/dev/null
GIT_PAGER=cat
GIT_TERMINAL_PROMPT=0
GIT_AUTHOR_NAME="Smoke Test"
GIT_AUTHOR_EMAIL=smoke@example.invalid
GIT_COMMITTER_NAME="Smoke Test"
GIT_COMMITTER_EMAIL=smoke@example.invalid
export GIT_EXEC_PATH GIT_TEMPLATE_DIR GIT_CONFIG_NOSYSTEM GIT_CONFIG_GLOBAL
export GIT_PAGER GIT_TERMINAL_PROMPT
export GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
test -x "$GIT"
file "$GIT" | grep 'PA-RISC' > /dev/null
mkdir -p "$T"
cd "$T"
"$GIT" version --build-options
v=$("$GIT" version)
eq "$v" "git version $VER" "git version"

# init, and the configuration file written and read back. No maintenance in
# the background: the next command would find it still running.
"$GIT" init -q -b trunk a
cd "$T/a"
"$GIT" config maintenance.auto false
v=$("$GIT" config maintenance.auto)
eq "$v" false "config written and read back"

# The two hash functions against values every other git computes. fsck below
# would pass a hash that is wrong the same way each time; a repository made
# with it could be read by no other machine. "hello" is the blob in
# git-cat-file(1); git.1 of the manual page archive is 69,129 bytes, so its
# name takes more than a thousand blocks of either function.
v=$(printf 'hello\n' | "$GIT" hash-object --stdin)
eq "$v" ce013625030ba8dba906f756967f9e9ca394464a "SHA-1 name of the blob hello"
v=$("$GIT" hash-object --no-filters "$P/share/man/man1/git.1")
eq "$v" f047836efe44b7889130385f67d1f947f0b006ce "SHA-1 name of git.1"
"$GIT" init -q --object-format=sha256 "$T/s"
v=$("$GIT" -C "$T/s" hash-object --no-filters "$P/share/man/man1/git.1")
eq "$v" a8166ec9e9a3e6755874069f493f9ee90f04f25e4be75fe0e1a5d046704e8998 "SHA-256 name of git.1"

# add and commit. Each object and the index go through a temporary file, whose
# name comes from the patched csprng_bytes().
echo "line one" > f.txt
awk 'BEGIN { for (i = 0; i < 4000; i++) print "line " i " of a file that is long enough to be read in more than one piece" }' > big.txt
"$GIT" add f.txt big.txt
"$GIT" commit -q -m "first"

# branch and merge: one commit on each side, then the merge commit.
"$GIT" branch side
echo "trunk line" >> f.txt
"$GIT" commit -q -a -m "trunk change"
"$GIT" checkout -q side
echo "side file" > g.txt
"$GIT" add g.txt
"$GIT" commit -q -m "side change"
"$GIT" checkout -q trunk
"$GIT" merge -q --no-edit -m "merge side" side
n=$("$GIT" log --oneline | wc -l | tr -d ' ')
eq "$n" 4 "commits after the merge"
n=$("$GIT" rev-list --parents -n 1 HEAD | wc -w | tr -d ' ')
eq "$n" 3 "the merge commit and its two parents"

# diff: between commits, as text, and of the work tree.
v=$("$GIT" diff --name-only HEAD~1 HEAD)
eq "$v" g.txt "diff against the first parent"
"$GIT" diff HEAD~2 HEAD -- f.txt | grep '^+trunk line$' > /dev/null ||
  { echo "SMOKE FAIL: diff text of f.txt"; exit 1; }
echo "work tree line" >> f.txt
v=$("$GIT" diff --numstat | tr '\011' ' ')
eq "$v" "1 0 f.txt" "diff of the work tree"
"$GIT" checkout -q -- f.txt
v=$("$GIT" status --porcelain)
eq "$v" "" "work tree clean after checkout"

# The bundled GNU regex, built by GCC 9.5: a grouped pattern and an anchor.
v=$("$GIT" grep -c -E 'line (1|2)00 of' -- big.txt)
eq "$v" "big.txt:2" "grep with a grouped pattern"
n=$("$GIT" log --oneline --grep='^side' | wc -l | tr -d ' ')
eq "$n" 1 "log --grep"
n=$("$GIT" archive --format=tar HEAD | "$GTAR" -tf - | wc -l | tr -d ' ')
eq "$n" 3 "files in the archive"

# gc puts every object in one pack, read through mmap from here on.
"$GIT" gc -q
"$GIT" fsck --full
n=$("$GIT" count-objects -v | awk '$1 == "in-pack:" { print $2 }')
[ "$n" -ge 12 ] ||
  { echo "SMOKE FAIL: [$n] objects in the pack after gc, want 12 or more"; exit 1; }
"$GIT" cat-file blob HEAD:big.txt | cmp - big.txt
n=$("$GIT" log --oneline | wc -l | tr -d ' ')
eq "$n" 4 "commits read from the pack"

# Two clones: b with hard links, c through git-upload-pack and index-pack,
# where the progress channel is a second process because there are no threads.
cd "$T"
"$GIT" clone -q a b
"$GIT" clone -q --no-local a c
for r in b c; do
  n=$("$GIT" -C "$T/$r" log --oneline | wc -l | tr -d ' ')
  eq "$n" 4 "commits in clone $r"
  "$GIT" -C "$T/$r" fsck --full
  cmp "$T/a/big.txt" "$T/$r/big.txt"
done

# Hooks, in clone b. One without an execute bit is passed over: for root that
# is NEED_ACCESS_ROOT_HANDLER at work. One with the bit is run, and its exit
# status 1 stops the commit.
cd "$T/b"
"$GIT" config maintenance.auto false
mkdir -p .git/hooks
printf '#!/usr/bin/sh\nexit 1\n' > .git/hooks/pre-commit
chmod 644 .git/hooks/pre-commit
echo "hook line" >> f.txt
"$GIT" -c advice.ignoredHook=false commit -q -a -m "the hook has no execute bit" ||
  { echo "SMOKE FAIL: a pre-commit hook without an execute bit stopped the commit"; exit 1; }
chmod 755 .git/hooks/pre-commit
echo "second hook line" >> f.txt
if "$GIT" commit -q -a -m "the hook says no" > "$T/hook.out" 2>&1; then
  cat "$T/hook.out"
  echo "SMOKE FAIL: a pre-commit hook that exits 1 did not stop the commit"
  exit 1
fi
n=$("$GIT" log --oneline | wc -l | tr -d ' ')
eq "$n" 5 "commits in clone b after the two hook cases"

# A filter is a program started while the list of names is read from a pipe.
"$GIT" init -q "$T/f"
cd "$T/f"
"$GIT" config filter.up.clean 'tr a-z A-Z'
echo '*.txt filter=up' > .gitattributes
for i in 1 2 3 4 5; do echo "file $i" > $i.txt; done
n=$(ls *.txt | "$GIT" hash-object --stdin-paths | wc -l | tr -d ' ')
eq "$n" 5 "hash-object --stdin-paths with a filter"
ls *.txt | "$GIT" update-index --add --stdin
v=$(echo $("$GIT" ls-files))
eq "$v" "1.txt 2.txt 3.txt 4.txt 5.txt" "update-index --stdin with a filter"
v=$("$GIT" cat-file blob :5.txt)
eq "$v" "FILE 5" "a filtered file"
cd "$T"

# The built-ins are links, not 145 copies of a program of several megabytes.
[ -h "$P/libexec/git-core/git-add" ] && [ -h "$P/libexec/git-core/git-remote-https" ] &&
  [ -h "$P/bin/git-upload-pack" ] && [ ! -h "$P/bin/git" ] ||
  { echo "SMOKE FAIL: the built-ins are not symbolic links to bin/git"; exit 1; }
kb=$(du -sk "$P" | awk '{ print $1 }')
echo "staged size: $kb KB"
[ "$kb" -lt 150000 ] ||
  { echo "SMOKE FAIL: the stage is $kb KB; links have become copies"; exit 1; }
# swinstall puts that under /opt/git. /opt/gcc95 and /opt/gcc15 are links into
# /build/opt because /opt was short of room; this is what it has now.
bdf /opt || true

# git-remote-http holds libcurl and OpenSSL. Nothing listens on port 1 of the
# loopback address, so the call has to fail, and with curl's message: that
# shows the program started and reached the connection. It is one call and no
# TLS. curl_global_init() still takes one seed for OpenSSL from prngd, as
# every start of the curl program does.
if "$GIT" -c http.proxy= ls-remote http://127.0.0.1:1/x.git > "$T/http.out" 2>&1; then
  cat "$T/http.out"
  echo "SMOKE FAIL: ls-remote from a closed port did not fail"
  exit 1
fi
cat "$T/http.out"
grep "unable to access" "$T/http.out" > /dev/null || {
  echo "SMOKE FAIL: git-remote-http did not reach the connection. \"curl_global_init failed\" means OpenSSL got no seed from prngd; /sd/xfer/tools/egd-level.pl prints its count."
  exit 1
}
# The four repositories stay in $T. This script removes no directory tree.

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from /opt/curl, /opt/openssl or /opt/zlib. The tools
# look at <prefix>/bin, so libexec/git-core is given to them as a second
# prefix through a link.
mkdir -p "$G"
[ -h "$G/bin" ] || ln -s "$P/libexec/git-core" "$G/bin"
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P" "$G") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# git itself may not take a name from the 32-bit pstat_getproc, call the libc
# iconv or match with the libc fnmatch. bin/git holds all of git's own code.
sh /sd/xfer/tools/depot-pstat.sh "$P"
sh /sd/xfer/tools/depot-iconv.sh "$P"
sh /sd/xfer/tools/depot-fnmatch.sh "$P"
# No program of the depot, libexec/git-core included, may call the 32-bit
# pread or pwrite with 64-bit offsets.
sh /sd/xfer/tools/depot-pread.sh "$P"
# The same three for libexec/git-core, as a report: git-remote-http,
# git-http-fetch and git-imap-send also hold libcurl and OpenSSL, and
# libcurl's lib/curl_fnmatch.c calls the libc fnmatch for FTP wildcards, which
# git never asks for. git-mergetool calls "mktemp -d" only under
# mergetool.writeToTemp, and stops with a message when it fails.
sh /sd/xfer/tools/depot-pstat.sh "$G" || true
sh /sd/xfer/tools/depot-iconv.sh "$G" || true
sh /sd/xfer/tools/depot-fnmatch.sh "$G" || true
sh /sd/xfer/tools/depot-mktemp.sh "$G" || true
# printf formats of C99 that the libc cannot print, also as a report. git's
# own sources hold none (they use PRIuMAX, which is "llu" here), and git's
# snprintf goes through compat/snprintf.c. In a program of this size three
# bytes of code can read as "%zx": look at the strings before believing a
# line for bin/git. The three programs with libcurl and OpenSSL are listed,
# and both format those conversions themselves.
sh /sd/xfer/tools/depot-printf.sh "$P" "$G" || true
rm -f "$G/bin"
rmdir "$G"
# The manual pages, for HP's man: filtered in place, and each printed once
# the way HP's man does it. This comes after the smoke test, which takes
# git.1 as the release has it for its object names.
sh /sd/xfer/tools/man-stage.sh "$P"

cp /sd/xfer/recipes/git.psf "$PSF"
# Hybrid depot standard: SD configure/unconfigure symlink scripts beside the PSF.
for cs in git.configure git.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/git-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/git-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/git-build.status
trap - EXIT

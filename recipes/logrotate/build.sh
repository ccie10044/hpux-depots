#!/bin/sh
# Build logrotate 3.22.0 with popt 1.19 inside: rotates, compresses and
# removes log files. HP-UX 11.11 ships no log rotation tool. The depot
# offers one and changes nothing on the system: it installs under
# /opt/logrotate, creates no file under /etc or /var and adds no cron
# entry. Nothing is rotated until the owner writes a configuration and a
# cron line (README.hpux says how).
#
# A draft, written from the sources and from the traps in README. It has
# not run on the build host. Every expected answer of the smoke test below
# was read from the source and is quoted with its line; the cases, without
# the one that holds the state lock, were also run on the workstation
# against Ubuntu's own logrotate 3.22.0 as an ordinary user. What HP-UX and
# hpux.patch change is not covered by that.
#
# Sources:
#   https://github.com/logrotate/logrotate/releases/download/3.22.0/logrotate-3.22.0.tar.xz
#     sha256 42b4080ee99c9fb6a7d12d8e787637d057a635194e25971997eebbe8d5e57618
#     3.22.0 (2024-06-01) is the newest release. The release publishes
#     logrotate-3.22.0.tar.xz.asc. gpg --verify gave "Good signature" from
#     the RSA key 8ECCDF12100AD84DA2EE7EBFC78CE737A3C3E28E (Christian
#     Goettsche, who tagged the release). The key was taken from Debian's
#     debian/upstream/signing-key.asc for logrotate; upstream's README.md
#     names another key (992A96E075056E79CD8214F9873DB37572A37B36, Kamil
#     Dudka), so what ties the key to upstream is Debian's packaging, not
#     upstream's own word. GitHub lists no digest for the asset.
#   http://ftp.rpm.org/popt/releases/popt-1.x/popt-1.19.tar.gz
#     sha256 c25a4838fc8e4c1c8aacb8bd620edb3084a3d63bf8987fdad3ca2758c63240f9
#     1.19 is the newest release. No signature is published. The sha256 is
#     the SHA256SUM in the notes of the release popt-1.19-release on
#     github.com/rpm-software-management/popt, and the same file came from
#     ftp.osuosl.org.
#
# What the two sources want of the host, and what they get:
# - popt. The host has no libpopt. popt's configure and libtool are not
#   run: the five files of src/ are compiled here with a config.h of five
#   lines, into a static archive that only logrotate's link sees. Its one
#   missing function is strtoll() (popt.patch: strtoimax() of <inttypes.h>).
#   popt reads alias files from POPT_SYSCONFDIR/popt, POPT_SYSCONFDIR/popt.d
#   and $HOME/.popt; POPT_SYSCONFDIR is /opt/logrotate/etc here, a directory
#   the depot does not create.
# - printf. logrotate prints %zu and %jd (config.c:1923, logrotate.c:2374,
#   2386, 2403, 2406) and its asprintf() asks vsnprintf(NULL, 0) for the
#   length; popt's POPT_fprintf() does the same. The 11.11 libc has neither.
#   Both packages are compiled with tools/hpuxc99.h and linked with
#   libhpuxc99.a; tools/depot-printf.sh -t looks at every object at the end.
# - flock() on the state file: missing. A lock of fcntl() on the state file
#   itself would be dropped by the first close() of that file, which
#   readState() does at once. hpux.patch takes a write lock with fcntl() on
#   "<state file>.lock", a file of its own, and keeps upstream's messages
#   and exit status 3. The smoke test holds that lock from a second process.
# - O_NOFOLLOW, O_DIRECTORY, O_CLOEXEC: not in <fcntl.h>. Not defined to 0.
#   Where upstream opens an existing file with O_NOFOLLOW, hpux.patch calls
#   hpux_open_nolink(): lstat(), refuse a symbolic link, open(), fstat(),
#   refuse when device and inode differ. Where it creates a file it already
#   passes O_CREAT | O_EXCL, which does not follow a link. What that loses
#   against the flag is in README.hpux. O_CLOEXEC becomes a second fcntl().
# - openat(), fstatat(), unlinkat(), fchmodat(), mkostemp(), getline(),
#   timegm(): 3.22.0 calls none of them.
# - asprintf(), strndup(), reallocarray(), secure_getenv(): logrotate's own
#   fallbacks (config.c); secure_getenv() becomes getenv(), which only
#   matters for a setuid program, and this one has no such bit.
# - strtoull() (the "size" directive): strtoumax() of <inttypes.h>.
# - strptime(): the libc has a weak one, and compGlobResult() does not look
#   at its result, so with a "dateformat" the oldest log could not be told
#   from the newest. hpux-time.c, the file of recipes/jq, is compiled in; it
#   reads every conversion logrotate lets through (%Y %m %d %H %M %S %V %s
#   %z). The smoke test removes the oldest of two logs named -%d%m%Y.
# - seteuid(), setegid() for the "su" directive: setresuid(-1, e, -1) and
#   setresgid(-1, e, -1). The probe makes the switch and back in a child;
#   the smoke test does not use "su".
# - vsyslog() for "-l syslog": formatted with the shim's vsnprintf() into
#   1024 bytes and handed to syslog("%s"), whatever configure finds.
# - isblank(), iswblank(), ENOTSUP: macros in hpux.patch when the headers
#   have none.
# - mmap() of the configuration file after a read lock on it: kept. If the
#   kernel refuses to map a file that holds a lock, hpux.patch gives the
#   lock back and maps again. madvise() is left out (a hint only).
# - fnmatch() and glob(): the libc's are wrong when LC_COLLATE is a locale
#   other than C, POSIX or univ.utf8 (README). hpux.patch sets LC_COLLATE to
#   C after setlocale(LC_ALL, ""). The smoke test runs one pattern with "?"
#   under en_US.iso88591.
# - _FILE_OFFSET_BITS=64 comes from AC_SYS_LARGEFILE; logrotate calls no
#   pread() or pwrite() (tools/depot-pread.sh at the end). A "size 5G" is
#   read and printed in the smoke test.
# - No 64-bit multiplication by a constant over 32 bits in either source or
#   in hpux-time.c (tools/src-mul64.sh lists none).
# - No SELinux, no ACL, no OpenSSL.
#
# Compiled-in defaults (configure options below):
#   state file    /var/opt/logrotate/logrotate.status. /var/opt/<product> is
#                 where HP-UX keeps the changing files of an /opt product.
#                 The depot does not create the directory.
#   compress      /usr/contrib/bin/gzip, extension .gz: the gzip HP ships,
#                 and upstream's own default for *-hpux*.
#   uncompress    /usr/contrib/bin/gunzip, upstream's default for *-hpux*.
#                 logrotate runs it only to mail a compressed log.
#   mail          /usr/bin/mailx, run as "mailx -s <subject> <address>" with
#                 the log on standard input (logrotate.c:1027).
#   configuration none: 3.22.0 has no built-in path, a configuration file
#                 is an argument. README.hpux proposes
#                 /etc/opt/logrotate/logrotate.conf.
#
# The smoke test is fenced: every logrotate gets -s <scratch>/state and the
# one configuration file <scratch>/lr.conf, which recipes/logrotate/fence.pl
# reads before each run (paths under the scratch directory only, no include,
# no olddir, no mail). Each run has a time limit (recipes/logrotate/run.pl).
#
# Not run: logrotate's own tests (test/test-*.sh, 110 scripts). They need
# GNU readlink -f, stat -c, date -d and touch -d.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/logrotate-build.status' EXIT
trap 'exit 143' HUP INT TERM
VER=3.22.0
POPTVER=1.19
SRC=/build/src/logrotate-${VER}
PSRC=/build/src/popt-${POPTVER}
STAGE=/build/pkg/logrotate-${VER}
DEPOT=/build/depots/logrotate-${VER}
PSF=/build/src/logrotate.psf
P="$STAGE/opt/logrotate"
X="$P/sbin/logrotate"
DOC="$P/share/doc/logrotate"
# libpopt.a and popt.h for logrotate's configure, and nothing else.
K=/build/src/logrotate-compat
C99=/build/src/logrotate-hpuxc99
T=/build/tmp/logrotate-check.$$
L="$T/logs"
STATEFILE=/var/opt/logrotate/logrotate.status
MAILCMD=/usr/bin/mailx
GZ=/usr/contrib/bin/gzip
GUNZ=/usr/contrib/bin/gunzip
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
XZ=/opt/xz/bin/xz
[ -x "$XZ" ] || XZ=/usr/local/bin/xz
GTAR=/opt/gtar/bin/tar
[ -x "$GTAR" ] || GTAR=/build/tools/gtar
RUN=/sd/xfer/recipes/logrotate-run.pl
FENCE=/sd/xfer/recipes/logrotate-fence.pl
# The locale of the next logrotate (run.pl); C but for one case.
LOC=C

eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks in
# /wrk/pa20_32-4.6.1/lib. The other recipes make that link when it is
# missing; this one writes nothing outside /build and says so instead.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
# The depot goes to /sd/out at the end. The other recipes mount it when it
# is not mounted; mount writes /etc/mnttab, so this one asks first and stops.
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
# logrotate checks the owner of its configuration and of the log directory
# only for root, and the answers below are the ones root gets.
if [ "$(/usr/bin/id -u)" != 0 ]; then
  echo "REFUSE: not root: the smoke test expects what logrotate does for root"
  exit 1
fi
# popt reads option aliases from two compiled-in places before logrotate
# parses an option (logrotate.c calls poptReadDefaultConfig(), and
# poptconfig.c opens POPT_SYSCONFDIR "/popt" and every file of
# POPT_SYSCONFDIR "/popt.d", here /opt/logrotate/etc). The depot creates
# neither. If somebody made one on this host, an alias or exec line in it
# would change what -f, -d and -s mean in every run below.
if [ -f /opt/logrotate/etc/popt ] || [ -d /opt/logrotate/etc/popt.d ]; then
  echo "REFUSE: /opt/logrotate/etc/popt or popt.d exists; popt reads option aliases from them in every run of the smoke test"
  exit 1
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# The compiler's temporary files stay under /build as well.
TMPDIR=/build/tmp
export TMPDIR
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# ls sorts the names the smoke test compares.
LC_ALL=C
export LC_ALL
umask 022

# What the build, the smoke test and the packaging take from other depots,
# from the system and from the staging share, asked for before the compile.
# /bin/sh is what logrotate starts a script with (logrotate.c:543).
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$XZ" "$GTAR" "$GZ" /usr/bin/patch \
    /usr/ccs/bin/nm /usr/ccs/bin/odump /bin/sh /usr/bin/sh \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for c in tbl neqn nroff col cksum awk sed tr wc ls find date cmp head ar; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no $c in $PATH"
    exit 1
  fi
done
for f in /sd/xfer/src/logrotate-${VER}.tar.xz /sd/xfer/src/popt-${POPTVER}.tar.gz \
    /sd/xfer/recipes/logrotate-hpux.patch /sd/xfer/recipes/logrotate-popt.patch \
    /sd/xfer/recipes/logrotate-hpux-time.c /sd/xfer/recipes/logrotate-probe.c \
    /sd/xfer/recipes/logrotate-lockhold.c "$RUN" "$FENCE" \
    /sd/xfer/recipes/logrotate.psf /sd/xfer/recipes/logrotate.configure \
    /sd/xfer/recipes/logrotate.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c /sd/xfer/tools/hpuxc99.h \
    /sd/xfer/tools/hpuxc99-iconv.c /sd/xfer/tools/hpuxc99-test.c \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/depot-deps.sh \
    /sd/xfer/tools/depot-printf.sh /sd/xfer/tools/depot-pread.sh; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is not staged"
    exit 1
  fi
done
"$PERL" -c "$RUN"
"$PERL" -c "$FENCE"

# The archives are the ones that were checked (sha256 above).
eq "$(cksum < /sd/xfer/src/logrotate-${VER}.tar.xz | awk '{ print $1, $2 }')" "3664874135 172108" \
  "cksum and size of logrotate-${VER}.tar.xz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  /sd/xfer/src/logrotate-${VER}.tar.xz 2> /dev/null) || sum=
eq "$sum" "42b4080ee99c9fb6a7d12d8e787637d057a635194e25971997eebbe8d5e57618" \
  "sha256 of logrotate-${VER}.tar.xz"
eq "$(cksum < /sd/xfer/src/popt-${POPTVER}.tar.gz | awk '{ print $1, $2 }')" "2717605226 596676" \
  "cksum and size of popt-${POPTVER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  /sd/xfer/src/popt-${POPTVER}.tar.gz 2> /dev/null) || sum=
eq "$sum" "c25a4838fc8e4c1c8aacb8bd620edb3084a3d63bf8987fdad3ca2758c63240f9" \
  "sha256 of popt-${POPTVER}.tar.gz"
# For the log: the three programs the defaults name. Only gzip is needed by
# the build; the other two are the owner's to check (README.hpux).
ls -l "$GZ" "$GUNZ" "$MAILCMD" || echo "(one of the three default programs is not on this host, see the line above)"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$PSRC" "$SRC" "$STAGE" "$DEPOT" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$T"
chmod 755 "$T"
# In two steps: a pipeline would hide a failure of xz or gzip (README).
"$XZ" -dc /sd/xfer/src/logrotate-${VER}.tar.xz > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
"$GZ" -dc /sd/xfer/src/popt-${POPTVER}.tar.gz > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure config.c log.c log.h logrotate.c logrotate.h queue.h \
    logrotate.8.in COPYING ChangeLog.md README.md examples/logrotate.conf \
    examples/logrotate.cron examples/btmp examples/wtmp; do
  [ -f "$SRC/$f" ] || { echo "the archive did not unpack to $SRC: no $f"; exit 1; }
done
for f in src/popt.c src/poptparse.c src/poptconfig.c src/popthelp.c \
    src/poptint.c src/lookup3.c src/popt.h src/poptint.h src/system.h COPYING; do
  [ -f "$PSRC/$f" ] || { echo "the archive did not unpack to $PSRC: no $f"; exit 1; }
done
cd "$T"
ulimit -c 0

# The printf functions both packages are compiled for (the head of this
# file). The script builds libhpuxc99.a and runs its own test.
echo "== tools/hpuxc99.sh: $(date)"
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC"
cd "$T"

# manconv <page> <result>: the page as the depot gets it. "\:" is groff's
# "a line may break here"; HP's nroff does not know it, and the page has it
# once, inside a mail address. tools/man-hpux.pl writes what HP's nroff
# knows, and with -s fails on what it cannot fix.
manconv() {
  "$PERL" -pe 's/\\://g' "$1" > "$T/man.tmp"
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/man.tmp" > "$2" || {
    echo "FAIL: tools/man-hpux.pl refused $1"
    exit 1
  }
  eq "$(grep -c '\\:' "$2" || true)" "0" "lines with \\: left in $2"
}
# mancheck <page> <last section heading> <phrase>...: the page as HP's man
# would format it. No line on stderr, the last heading is there (nroff
# stops printing at what it cannot read), and each phrase is in the text.
mancheck() {
  page=$1
  last=$2
  shift 2
  cp /dev/null "$T/man.err"
  tbl -TX "$page" 2>> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
  if [ -s "$T/man.err" ]; then
    head -n 20 "$T/man.err"
    echo "SMOKE FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" "$T/man.txt" > /dev/null || {
    echo "SMOKE FAIL: no heading '$last' in the formatted $page"
    exit 1
  }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "SMOKE FAIL: the formatted manual page does not say [$w]\n" }' "$@" < "$T/man.txt"
}
# The phrases: three lines of the unfilled example (lines 141, 152 and 169
# of logrotate.8.in), the mail address that had the "\:", the state file of
# the FILES table (a tbl cell), the backslash of "\e" (line 202) and the
# last line of the page. Each is one word or one unfilled line, so no line
# or page break can fall into one.
manphrases() {
  mancheck "$1" "AUTHORS" '# sample logrotate configuration file' \
    '"/var/log/httpd/access.log" /var/log/httpd/error.log {' \
    'kill -HUP $(cat /var/run/inn.pid)' 'recipient@example.org' \
    "$STATEFILE" '\' '<https://github.com/logrotate/logrotate>'
}

# Three cheap steps nobody has seen on this host come before the compile.
#
# 1. The manual page. logrotate.8.in has a macro of its own (.de tq, used
# 15 times), one tbl table and one .nf block. config.status fills in three
# names later; here sed does, so that HP's nroff sees the page now.
echo "== manual page: $(date)"
sed -e "s|@VERSION@|$VER|g" -e "s|@STATE_FILE_PATH@|$STATEFILE|g" \
  -e "s|@DEFAULT_MAIL_COMMAND@|$MAILCMD|g" "$SRC/logrotate.8.in" > "$T/man.raw"
manconv "$T/man.raw" "$T/man.8"
manphrases "$T/man.8"

# 2. recipes/logrotate/probe.c includes what the three files of logrotate
# and popt include, is compiled with the flags of the build, and asks the
# libc what the patched source relies on: the shim's %jd and %zu, the
# length from vsnprintf(NULL, 0), strtoumax(), localtime_r(), the
# strptime() of hpux-time.c, dirname() and basename(), setresuid() and
# setresgid() there and back in a child, O_CREAT | O_EXCL on a dangling
# link, a second process refused an fcntl() lock, mmap() of a file with a
# read lock, fchmod() with a whole st_mode, glob(), fnmatch(), fchdir().
# Its "defined / not defined" lines say which #ifdef branches the source
# takes. One "NO" ends it with status 1.
echo "== probe: $(date)"
"$CC" -O2 -include "$C99/hpuxc99.h" -D_REENTRANT -D_FILE_OFFSET_BITS=64 \
  -Werror=implicit-function-declaration -o "$T/probe" \
  /sd/xfer/recipes/logrotate-probe.c "$C99/libhpuxc99.a" > "$T/probe.out" 2>&1 || {
  cat "$T/probe.out"
  echo "FAIL: recipes/logrotate/probe.c does not compile: a header or a declaration logrotate or popt needs is missing"
  exit 1
}
cat "$T/probe.out"
rc=0
"$PERL" "$RUN" 120 "$T" "$T/probe" > "$T/probe.txt" 2>&1 || rc=$?
cat "$T/probe.txt"
cp "$T/probe.txt" /build/log/logrotate-probe.txt
if [ "$rc" != 0 ]; then
  echo "FAIL: the probe ended with status $rc"
  exit 1
fi
grep '^probe: done$' "$T/probe.txt" > /dev/null || { echo "FAIL: the probe did not reach its last line"; exit 1; }

# 3. The helper of the lock case of the smoke test.
"$CC" -O2 -D_FILE_OFFSET_BITS=64 -Wall -o "$T/lockhold" \
  /sd/xfer/recipes/logrotate-lockhold.c > "$T/lockhold.out" 2>&1 || {
  cat "$T/lockhold.out"
  echo "FAIL: recipes/logrotate/lockhold.c does not compile"
  exit 1
}
cat "$T/lockhold.out"

# popt. recipes/logrotate/popt.patch, a context diff for HP's patch:
# strtoll(). Then the five files, as src/Makefile.am compiles them
# (-I. -DPOPT_SYSCONFDIR), with this config.h in place of configure's:
#   HAVE_STRERROR   or popt.c defines a strerror() of its own
#   HAVE_SRANDOM    random() for POPT_ARGFLAG_RANDOM (the libc has it)
#   HAVE_GLOB_H, HAVE_FNMATCH_H   the popt.d directory and its patterns
# Not set, on purpose: HAVE_STPCPY (system.h has the function),
# HAVE_VASPRINTF (poptint.c then loops over vsnprintf(), the shim's),
# HAVE_SECURE_GETENV, HAVE_ICONV, HAVE_LANGINFO_H and ENABLE_NLS (messages
# stay as they are in the source), HAVE_MBSRTOWCS, HAVE_MCHECK_H,
# HAVE_STDALIGN_H (GCC's __alignof__), HAVE_GLOB_PATTERN_P.
echo "== popt: $(date)"
cd "$PSRC"
/usr/bin/patch -p0 < /sd/xfer/recipes/logrotate-popt.patch
if ls src/*.rej > /dev/null 2>&1; then
  ls src/*.rej
  echo "FAIL: the hunk of logrotate-popt.patch was rejected"
  exit 1
fi
eq "$(grep -c 'define strtoll(s, e, b) strtoimax' src/popt.c || true)" "1" "the strtoll() stand-in in src/popt.c"
cat > "$PSRC/src/config.h" << 'EOF'
/* Written by recipes/logrotate/build.sh for HP-UX 11.11, in place of the
 * config.h of popt's configure, which is not run. */
#define HAVE_FNMATCH_H 1
#define HAVE_GLOB_H 1
#define HAVE_SRANDOM 1
#define HAVE_STRERROR 1
#define PACKAGE "popt"
EOF
cd "$PSRC/src"
cp /dev/null "$T/popt.out"
for f in popt poptparse poptconfig popthelp poptint; do
  "$CC" -O2 -Wall -include "$C99/hpuxc99.h" -D_REENTRANT -DHAVE_CONFIG_H -I. \
    -DPOPT_SYSCONFDIR='"/opt/logrotate/etc"' -c "$f.c" >> "$T/popt.out" 2>&1 || {
    cat "$T/popt.out"
    echo "FAIL: popt: $f.c does not compile"
    exit 1
  }
done
cat "$T/popt.out"
grep 'implicit declaration' "$T/popt.out" > "$T/implicit.txt" || true
cat "$T/implicit.txt"
eq "$(wc -l < "$T/implicit.txt" | tr -d ' ')" "0" "implicit declarations in the compile of popt"
ar rc libpopt.a popt.o poptparse.o poptconfig.o popthelp.o poptint.o
mkdir -p "$K/lib" "$K/include"
cp libpopt.a "$K/lib/libpopt.a"
cp popt.h "$K/include/popt.h"

cd "$SRC"
# The C99-only formats of logrotate, for the log: the five lines the head
# of this file names. They are why the shim is forced in.
"$PERL" -ne 'print "$ARGV:$.: $_" if /%[-+ #0-9.*]*([jtz][diouxX]|lc)/; close ARGV if eof' \
  config.c log.c logrotate.c log.h logrotate.h > "$T/c99fmt.txt"
cat "$T/c99fmt.txt"
eq "$(wc -l < "$T/c99fmt.txt" | tr -d ' ')" "5" "lines of logrotate's sources with a C99-only printf format"

# recipes/logrotate/hpux.patch, a context diff for HP's patch. Each hunk
# says which trap it answers. hpux-time.c is the file logrotate.c includes
# for strptime().
cp /sd/xfer/recipes/logrotate-hpux-time.c "$SRC/hpux-time.c"
/usr/bin/patch -p0 < /sd/xfer/recipes/logrotate-hpux.patch
if ls ./*.rej > /dev/null 2>&1; then
  ls ./*.rej
  echo "FAIL: hunks of logrotate-hpux.patch were rejected"
  exit 1
fi
eq "$(grep -c '__hpux' config.c || true)" "5" "lines with __hpux in the patched config.c"
eq "$(grep -c '__hpux' log.c || true)" "4" "lines with __hpux in the patched log.c"
eq "$(grep -c '__hpux' logrotate.c || true)" "8" "lines with __hpux in the patched logrotate.c"
eq "$(grep -c '__hpux' logrotate.h || true)" "1" "lines with __hpux in the patched logrotate.h"
eq "$(grep -c 'hpux_open_nolink(' logrotate.c || true)" "4" "lines with hpux_open_nolink( in the patched logrotate.c"
eq "$(grep -c 'hpux_lock_state(' logrotate.c || true)" "3" "lines with hpux_lock_state( in the patched logrotate.c"
eq "$(grep -c 'hpux_open_nolink(' config.c || true)" "2" "lines with hpux_open_nolink( in the patched config.c"
eq "$(grep -c 'setlocale(LC_COLLATE, "C")' logrotate.c || true)" "1" "the LC_COLLATE line in the patched logrotate.c"
eq "$(grep -c 'include "hpux-time.c"' logrotate.c || true)" "1" "the include of hpux-time.c in logrotate.c"

# - The defaults of the head of this file, given by name, so that they do
#   not depend on what config.guess calls this host.
# - ac_cv_func_madvise=no: the two calls are hints for the kernel.
# - LDFLAGS and -I point at the one archive and the one header of popt.
# - gawk for config.status (README).
echo "== configure: $(date)"
rc=0
CC="$CC" CFLAGS="-O2" \
  CPPFLAGS="-include $C99/hpuxc99.h -D_REENTRANT -I$K/include" \
  LDFLAGS="-L$K/lib" LIBS="$C99/libhpuxc99.a" AWK="$GAWK" \
  ./configure --prefix=/opt/logrotate --with-selinux=no --with-acl=no \
  --with-state-file-path="$STATEFILE" --with-default-mail-command="$MAILCMD" \
  --with-compress-command="$GZ" --with-uncompress-command="$GUNZ" \
  --with-compress-extension=.gz --disable-dependency-tracking \
  ac_cv_func_madvise=no || rc=$?
if [ "$rc" != 0 ]; then
  # The one test that needs something of this recipe: libpopt.a. What the
  # compiler and ld said about it is in config.log.
  [ ! -f config.log ] || sed -n '/checking for poptParseArgvString/,/result:/p' config.log | head -n 60
  echo "FAIL: configure ended with status $rc"
  exit 1
fi

# For the log: what configure found. The lines of AC_USE_SYSTEM_EXTENSIONS
# are "# define", with a blank. _XOPEN_SOURCE 500 may be among them:
# autoconf defines it on 11.11 when <wchar.h> shows mbstate_t only with it.
# GCC's _HPUX_SOURCE keeps the rest of the headers open either way.
grep -E '^# *define (_HPUX_ALT_XOPEN_SOCKET_API|_XOPEN_SOURCE|_ALL_SOURCE|_FILE_OFFSET_BITS|_LARGE_FILES|STATEFILE|DEFAULT_MAIL_COMMAND|COMPRESS_COMMAND|UNCOMPRESS_COMMAND|COMPRESS_EXT|ROOT_UID|VERSION|HAVE_[A-Z0-9_]*) ' config.h || true
grep -E '^(CC|CFLAGS|CPPFLAGS|AM_CFLAGS|LIBS|LDFLAGS|host) = ' Makefile || true
eq "$(grep -c "^# *define VERSION \"${VER}\"" config.h || true)" "1" "VERSION \"${VER}\" in config.h"
eq "$(grep -c "^# *define STATEFILE \"$STATEFILE\"" config.h || true)" "1" "STATEFILE in config.h"
eq "$(grep -c "^# *define DEFAULT_MAIL_COMMAND \"$MAILCMD\"" config.h || true)" "1" "DEFAULT_MAIL_COMMAND in config.h"
eq "$(grep -c "^# *define COMPRESS_COMMAND \"$GZ\"" config.h || true)" "1" "COMPRESS_COMMAND in config.h"
eq "$(grep -c "^# *define UNCOMPRESS_COMMAND \"$GUNZ\"" config.h || true)" "1" "UNCOMPRESS_COMMAND in config.h"
eq "$(grep -c '^# *define COMPRESS_EXT "\.gz"' config.h || true)" "1" "COMPRESS_EXT in config.h"
eq "$(grep -c '^# *define _FILE_OFFSET_BITS 64' config.h || true)" "1" "_FILE_OFFSET_BITS 64 in config.h"
eq "$(grep -c '^# *define HAVE_LIBPOPT 1' config.h || true)" "1" "HAVE_LIBPOPT in config.h"
eq "$(grep -c '^# *define HAVE_LIBGEN_H 1' config.h || true)" "1" "HAVE_LIBGEN_H in config.h"
# What the 11.11 libc has not, or what this build leaves out. One of these
# in config.h would send the source down a branch nobody has read for this
# host (futimens() and utimensat() need st_atim, which struct stat has not).
for m in HAVE_ASPRINTF HAVE_STRNDUP HAVE_REALLOCARRAY HAVE_SECURE_GETENV \
    HAVE_FUTIMENS HAVE_UTIMENSAT HAVE_MADVISE HAVE_LIBSELINUX HAVE_LIBACL \
    HAVE_STRUCT_STAT_ST_ATIM HAVE_STRUCT_STAT_ST_MTIM; do
  eq "$(grep -c "^# *define $m " config.h || true)" "0" "$m in config.h"
done
# configure adds -lpopt by itself. Nothing else may be added: the program
# is to load libc and no other library.
libs=$(grep '^LIBS = ' Makefile || true)
echo "$libs" | tr ' ' '\n' > "$T/libs.txt"
eq "$(grep -c '^-lpopt$' "$T/libs.txt" || true)" "1" "-lpopt in the LIBS of the Makefile ($libs)"
eq "$(grep -c '^-l' "$T/libs.txt" || true)" "1" "-l words in the LIBS of the Makefile ($libs)"

# Only the program: the default goal would also go into test/. V=1 because
# the Makefile hides the compile lines otherwise.
echo "== make: $(date)"
"$MAKE" -j1 V=1 logrotate > make.out 2>&1 || { tail -n 40 make.out; exit 1; }
echo "== make done: $(date)"
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
# A function nobody declared is a function the libc may not have, or one
# whose 64-bit or pointer result is cut to an int.
grep 'implicit declaration' make.out > "$T/implicit.txt" || true
cat "$T/implicit.txt"
eq "$(wc -l < "$T/implicit.txt" | tr -d ' ')" "0" "implicit declarations in make.out"
[ -x logrotate ] || { echo "FAIL: make left no logrotate"; tail -n 40 make.out; exit 1; }
# The page config.status wrote, with this build's three names in it.
[ -f logrotate.8 ] || { echo "FAIL: config.status wrote no logrotate.8"; exit 1; }
eq "$(grep -c '@[A-Z_]*@' logrotate.8 || true)" "0" "lines of logrotate.8 with a name config.status did not fill in"
eq "$(grep -c "^\\.TH LOGROTATE 8 \"${VER}\"" logrotate.8 || true)" "1" "the .TH line of logrotate.8 with ${VER}"
# Lines 80 and 771 of logrotate.8.in name the state file, line 115 the mail
# command.
eq "$(grep -c "$STATEFILE" logrotate.8 || true)" "2" "lines of logrotate.8 with $STATEFILE"
eq "$(grep -c "$MAILCMD" logrotate.8 || true)" "1" "lines of logrotate.8 with $MAILCMD"
manconv "$SRC/logrotate.8" "$SRC/logrotate.8.hpux"

# "make install" is not run: the depot gets the program, the converted
# manual page under two names and the files of text.
# logrotate.conf.5 is ".so man8/logrotate.8" upstream; whether HP's man
# follows that through the link in /usr/local/man is not known, so the
# depot carries the page itself under both names.
# examples/logrotate.service and logrotate.timer are systemd units and stay
# out; the four other examples are upstream's, written for Linux.
echo "== stage: $(date)"
mkdir -p "$P/sbin" "$P/share/man/man8" "$P/share/man/man5" "$DOC/examples"
cp logrotate "$X"
chmod 755 "$X"
cp logrotate.8.hpux "$P/share/man/man8/logrotate.8"
cp logrotate.8.hpux "$P/share/man/man5/logrotate.conf.5"
cp COPYING ChangeLog.md README.md "$DOC/"
cp "$PSRC/COPYING" "$DOC/COPYING.popt"
cp examples/logrotate.conf examples/logrotate.cron examples/btmp examples/wtmp "$DOC/examples/"
cat > "$DOC/README.hpux" << EOF
logrotate ${VER} for HP-UX 11.11 (PA-RISC, 32-bit), with popt ${POPTVER} inside

/opt/logrotate/sbin/logrotate is linked as /usr/local/bin/logrotate, and
logrotate(8) and logrotate.conf(5) into /usr/local/man.

What the depot does not do
--------------------------
It installs files under /opt/logrotate and the three links above, and
nothing else: no file under /etc or /var, no cron entry, no setuid bit.
logrotate has no built-in configuration file; it rotates nothing until
root writes one and starts the program, by hand or from cron.

To use it
---------
1. The state file. logrotate keeps the date of each log's last rotation in

       ${STATEFILE}

   (compiled in; -s <file> names another). The depot does not create the
   directory:

       mkdir /var/opt/logrotate
       chmod 755 /var/opt/logrotate

   Without it logrotate says "error creating stub state file" and ends
   with status 3. logrotate creates the state file itself, mode 0640, and
   beside it a lock file, ${STATEFILE}.lock (see below).

2. A configuration file, for example /etc/opt/logrotate/logrotate.conf
   (any path will do, it is an argument). For root it has to belong to
   root and may not be writable by group or others. An example:

       # rotate once a week, keep eight old logs, compressed
       weekly
       rotate 8
       compress

       /var/opt/myapp/log/myapp.log {
           missingok
           notifempty
           copytruncate
       }

   "logrotate -d <file>" reads a configuration, says what it would do and
   changes nothing. logrotate.conf(5) has every directive. A daemon that
   keeps its log open needs "copytruncate" or a "postrotate" script that
   makes it open the log again.

3. A cron line for root (crontab -e), for example every night at 02:10:

       10 2 * * * /opt/logrotate/sbin/logrotate /etc/opt/logrotate/logrotate.conf

   cron mails what logrotate prints; without -v that is errors and
   warnings only.
   The exit status is 0, or 1 after an error, 2 for a bad option, 3 when
   the state file is locked or cannot be created.

Compiled-in defaults ("logrotate --version" prints them)
---------------------------------------------------------
  state file    ${STATEFILE}
  compress      ${GZ}, extension .gz. logrotate starts it without
                options, the log on standard input ("compresscmd" and
                "compressoptions" change that).
  uncompress    ${GUNZ}. Used for one thing: to mail a
                compressed log ("mail" directive). Check that this host
                has the program before using "mail" with "compress".
  mail          ${MAILCMD}, started as "mailx -s <subject> <address>"
                with the log on standard input (-m names another
                program). The build did not send mail.

What is different on HP-UX 11.11
--------------------------------
The source was changed in four files (recipes/logrotate/hpux.patch and
popt.patch of the hpux-depots repository).

Symbolic links. Upstream opens every log and every directory with
O_NOFOLLOW, so that the kernel refuses a symbolic link in the last part of
the name. HP-UX 11.11 has no such flag. This build looks at the name with
lstat(), refuses a symbolic link, opens the file and then compares device
and inode of what it got with what lstat() saw; a new file is created with
O_CREAT and O_EXCL, which does not follow a link either. What is lost: the
check and the open are two steps. Somebody who can write in the log
directory can swap the name between them; the comparison catches a file
that is another one afterwards, but the swapped-in file has been opened by
then. So, more than on other systems: rotate only in directories that no
other user can write, or give the "su" directive with that user. logrotate
refuses for root a log directory that is writable by others or by a group
other than root, unless "su" is given.

The state lock. Upstream locks the state file with flock(), which 11.11
has not. This build takes a write lock with fcntl() on a file of its own,
"<state file>.lock" (mode 0600, created at the first run, never removed).
A second logrotate with the same state file ends with "state file ... is
already locked" and status 3, as upstream's does; --wait-for-state-lock
waits for that lock and --skip-state-lock does not take it. The lock is
not taken either when the state file is readable by others (upstream's
rule), and never with -d.

Date extensions. The build tested "dateext" with "dateformat -%d%m%Y".
Old logs with a "dateformat" are put in order by a strptime() that was
added for this build, because the one of the 11.11 libc is not enough; it
reads %Y, %m, %d, %H, %M, %S, %V, %s and %z. %s and %V were not tried on
this system: look at one rotation with -d before relying on them. Do not
use %z: the strftime() of 11.11 writes the name of the time zone there,
not +hhmm, and logrotate would not find its old logs again.

File name patterns. fnmatch() of the 11.11 libc goes wrong when LC_COLLATE
is a locale other than C or POSIX (a "?" at the end of a pattern also
matches nothing), and glob() may share that. logrotate takes the rest of
the locale from the environment and keeps LC_COLLATE in C; the files of an
"include" directory are therefore read in byte order.

Other limits: no ACLs and no SELinux; "-l syslog" cuts a message at 1023
bytes; time_t has 32 bits, so dates end in January 2038; if the kernel
refuses to map a configuration file that holds a read lock, logrotate
reads it without that lock; popt reads option aliases from
/opt/logrotate/etc/popt, /opt/logrotate/etc/popt.d and \$HOME/.popt, none
of which the depot creates.

Not tested by the build: "mail", "su", "olddir", "include", "shred" and
logrotate's own test suite (it needs GNU readlink, stat and date).

The files beside this one: COPYING (GPL 2), README.md and ChangeLog.md are
logrotate's, COPYING.popt is popt's licence, examples/ holds upstream's
examples, which are written for Linux (their paths and their cron script
do not fit HP-UX as they are).
EOF
chmod 644 "$P/share/man/man8/logrotate.8" "$P/share/man/man5/logrotate.conf.5" \
  "$DOC/COPYING" "$DOC/COPYING.popt" "$DOC/ChangeLog.md" "$DOC/README.md" \
  "$DOC/README.hpux" "$DOC/examples/logrotate.conf" "$DOC/examples/logrotate.cron" \
  "$DOC/examples/btmp" "$DOC/examples/wtmp"
# No setuid and no setgid bit anywhere in the depot.
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "files with a setuid or setgid bit"
eq "$(find "$STAGE" -type f -print | wc -l | tr -d ' ')" "12" "files in the stage"
eq "$(ls -l "$X" | awk '{ print $1 }')" "-rwxr-xr-x" "mode of the staged program"
# The program may not load a library from outside /usr/lib: popt and the
# printf functions are inside it.
/usr/ccs/bin/odump -sllibloadlist "$X"
eq "$(/usr/ccs/bin/odump -sllibloadlist "$X" | grep -E '^ +[1-9][0-9]* ' | grep -v -c -E '/usr/lib/(libc|libdld)\.2$')" "0" \
  "libraries of the program other than /usr/lib/libc.2 and /usr/lib/libdld.2"

# Smoke test. Every logrotate is started by lr (below): recipes/logrotate/
# fence.pl reads the configuration first, then run.pl starts the staged
# program from $T, HOME and TMPDIR there, locale C, standard input from
# /dev/null, under an alarm, with -s $T/state and the configuration
# $T/lr.conf. Logs are in $L, a directory of mode 755 that root owns (for
# root, logrotate.c:1407 refuses a log directory others can write).
# Nothing here names /etc, /var or the compiled-in state file.
echo "== smoke test: $(date)"
cd "$T"
mkdir "$L"
chmod 755 "$L"
# fail <what>: the configuration, what logrotate printed, the directory.
fail() {
  echo "SMOKE FAIL: $1"
  for f in lr.conf run.out run.err state; do
    echo "--- $T/$f"
    [ ! -f "$T/$f" ] || cat "$T/$f"
  done
  echo "--- $L"
  ls -la "$L" "$T"
  exit 1
}
# want <got> <expected> <what>
want() {
  [ "$1" = "$2" ] || fail "$3: got [$1], want [$2]"
}
# has <file> <text>: the text is in the file, character for character.
has() {
  "$PERL" -e 'my ($f, $w) = @ARGV; local $/; open my $h, "<", $f or die "$f: $!\n"; my $t = <$h>; $t = "" if !defined $t; exit(index($t, $w) >= 0 ? 0 : 1)' "$1" "$2"
}
# conf: the configuration of the next run, from standard input.
conf() {
  cat > "$T/lr.conf"
  chmod 644 "$T/lr.conf"
}
# fence: nothing in the configuration names a path outside $T.
fence() {
  "$PERL" "$FENCE" "$T" "$T/lr.conf" || {
    echo "SMOKE FAIL: fence.pl refused $T/lr.conf; logrotate was not started"
    cat "$T/lr.conf"
    exit 1
  }
}
# lr <arguments of logrotate>: status in rc, output in run.out and run.err.
lr() {
  fence
  rc=0
  "$PERL" "$RUN" "120,$LOC" "$T" "$X" -s "$T/state" "$@" "$T/lr.conf" > "$T/run.out" 2> "$T/run.err" || rc=$?
}
# quiet <what>: status 0 and not a line on standard error.
quiet() {
  want "$rc" "0" "exit status of $1"
  [ ! -s "$T/run.err" ] || fail "$1 wrote to standard error"
}
# text <letter> <lines> <file>: that many lines of 49 letters, 50 bytes each.
text() {
  "$PERL" -e 'print $ARGV[0] x 49, "\n" for 1 .. $ARGV[1]' "$1" "$2" > "$3"
}
# ck <file>: checksum and size.
ck() {
  cksum < "$1" | awk '{ print $1, $2 }'
}
# names: what is in the log directory, on one line.
names() {
  echo $(ls "$L")
}
mode() {
  ls -l "$1" | awk '{ print $1 }'
}
bytes() {
  wc -c < "$1" | tr -d ' '
}
inode() {
  ls -i "$1" | awk '{ print $1 }'
}
# today: the date as logrotate writes it into the state file, %d-%d-%d.
today() {
  date '+%Y %m %d' | awk '{ printf "%d-%d-%d", $1, $2, $3 }'
}
# clean <name>...: remove these files of the log directory, by name, and
# see that nothing else is left in it.
clean() {
  for f in "$@"; do
    rm -f "${L:?}/$f"
  done
  want "$(names)" "" "names left in the log directory after a case"
}
text a 4 "$T/c1"
text b 5 "$T/c2"
text c 6 "$T/c3"
eq "$(bytes "$T/c1")" "200" "size of the first test log"

# 1. --version: the nine lines of logrotate.c:3220-3235 with this build's
# defaults, status 0 (exit(0) at 3238), and no state file. Runs of blanks
# are squeezed on both sides.
conf << EOF
$L/app.log {
    rotate 2
}
EOF
lr --version
quiet "logrotate --version"
cat "$T/run.out"
cat > "$T/want.txt" << EOF
logrotate $VER

 Default mail command: $MAILCMD
 Default compress command: $GZ
 Default uncompress command: $GUNZ
 Default compress extension: .gz
 Default state file path: $STATEFILE
 ACL support: no
 SELinux support: no
EOF
tr -s ' ' < "$T/run.out" > "$T/got.txt"
cmp "$T/got.txt" "$T/want.txt" || fail "logrotate --version did not print the nine lines of logrotate.c:3220 with this build's defaults"
[ ! -f "$T/state" ] || fail "logrotate --version made a state file"
# --help is popt's (POPT_AUTOHELP): the first line is "Usage:", the name of
# the program and the text of logrotate.c:3192; status 0.
lr --help
quiet "logrotate --help"
has "$T/run.out" "Usage: logrotate [OPTION...] <configfile>" || fail "logrotate --help has no line 'Usage: logrotate [OPTION...] <configfile>'"
has "$T/run.out" "--wait-for-state-lock" || fail "logrotate --help does not list --wait-for-state-lock"
has "$T/run.out" "Force file rotation" || fail "logrotate --help does not say 'Force file rotation'"
# An option nobody defined: "logrotate: bad argument" and status 2
# (logrotate.c:3245-3249).
lr --no-such-option
want "$rc" "2" "exit status of logrotate --no-such-option"
has "$T/run.err" "logrotate: bad argument --no-such-option" || fail "logrotate --no-such-option did not say 'bad argument --no-such-option'"

# 3. -d with one log that is due (200 bytes, "size 100"): logrotate says
# what it would do and does nothing. The listing with sizes and times, the
# inode and the checksum are the same afterwards, and there is no state
# file and no lock file (lockState() and writeState() are skipped for -d,
# logrotate.c:3286 and 3298). The messages: 3198; 2386, 2398 and 2423 on
# one line (the number is a %jd); 2206; 2255.
cp "$T/c1" "$L/app.log"
conf << EOF
$L/app.log {
    size 100
    rotate 2
    create 0640
}
EOF
before="$(ls -l "$L") $(inode "$L/app.log") $(ck "$L/app.log")"
lr -d
want "$rc" "0" "exit status of logrotate -d"
want "$(ls -l "$L") $(inode "$L/app.log") $(ck "$L/app.log")" "$before" "listing, inode and checksum of the log after logrotate -d"
has "$T/run.err" "logrotate in debug mode does nothing" || fail "logrotate -d did not print its warning"
has "$T/run.err" " 100 bytes empty log files are rotated, (2 rotations), old logs are removed" || fail "logrotate -d did not print '100 bytes empty log files are rotated, (2 rotations), old logs are removed'"
has "$T/run.err" "renaming $L/app.log to $L/app.log.1" || fail "logrotate -d did not say it would rename the log"
has "$T/run.err" "creating new $L/app.log mode = 0640 uid = 0" || fail "logrotate -d did not say it would create the log with mode 0640"
[ ! -f "$T/state" ] && [ ! -f "$T/state.lock" ] || fail "logrotate -d left a state file or a lock file"
# The same log under "size 5G": the number is read by strtoumax(), kept in
# a 64-bit off_t and printed with %jd (config.c:1396-1417).
conf << EOF
$L/app.log {
    size 5G
    rotate 2
}
EOF
lr -d
want "$rc" "0" "exit status of logrotate -d with size 5G"
has "$T/run.err" " 5368709120 bytes empty log files are rotated, (2 rotations)" || fail "logrotate -d did not print '5368709120 bytes empty log files are rotated, (2 rotations)' for size 5G"
has "$T/run.err" "log does not need rotating (log size is below the 'size' threshold)" || fail "logrotate -d did not find the log below 5G"

# 4. -f with "rotate 2" and "create 0640": app.log becomes app.log.1 with
# its content, a new empty app.log has the mode asked for
# (logrotate.c:2206-2262). The second and the third forced run make
# app.log.2 and never app.log.3 (the loop at 2060, removeLogFile at 2349).
conf << EOF
$L/app.log {
    rotate 2
    create 0640
}
EOF
d1=$(today)
lr -f
d2=$(today)
quiet "the first forced run"
want "$(names)" "app.log app.log.1" "names in the log directory after the first forced run"
want "$(ck "$L/app.log.1")" "$(ck "$T/c1")" "checksum and size of app.log.1 after the first forced run"
want "$(bytes "$L/app.log")" "0" "size of the new app.log"
want "$(mode "$L/app.log")" "-rw-r-----" "mode of the new app.log (create 0640)"
# 11. The state file: the first line of logrotate.c:2764, then the log in
# quotes and its date as %d-%d-%d-%d:%d:%d (2813). Mode 0640, the stub of
# lockState(). Beside it the lock file of hpux.patch, mode 0600.
want "$(head -n 1 "$T/state")" "logrotate state -- version 2" "first line of the state file"
has "$T/state" "\"$L/app.log\" $d1-" || has "$T/state" "\"$L/app.log\" $d2-" || fail "the state file has no line '\"$L/app.log\" $d1-...'"
want "$(mode "$T/state")" "-rw-r-----" "mode of the state file"
want "$(mode "$T/state.lock")" "-rw-------" "mode of the lock file beside the state file"
want "$(bytes "$T/state.lock")" "0" "size of the lock file"
cat "$T/c2" >> "$L/app.log"
lr -f
quiet "the second forced run"
want "$(names)" "app.log app.log.1 app.log.2" "names in the log directory after the second forced run"
want "$(ck "$L/app.log.1")" "$(ck "$T/c2")" "checksum and size of app.log.1 after the second forced run"
want "$(ck "$L/app.log.2")" "$(ck "$T/c1")" "checksum and size of app.log.2 after the second forced run"
cat "$T/c3" >> "$L/app.log"
lr -f
quiet "the third forced run"
want "$(names)" "app.log app.log.1 app.log.2" "names in the log directory after the third forced run (no app.log.3)"
want "$(ck "$L/app.log.1")" "$(ck "$T/c3")" "checksum and size of app.log.1 after the third forced run"
want "$(ck "$L/app.log.2")" "$(ck "$T/c2")" "checksum and size of app.log.2 after the third forced run"
want "$(mode "$L/app.log")" "-rw-r-----" "mode of app.log after the third forced run"
clean app.log app.log.1 app.log.2

# 5. "compress" without "delaycompress": the rotated log goes through
# /usr/contrib/bin/gzip at once and only app.log.1.gz is left; no "create",
# so there is no new app.log. gzip -dc gives the old content. The time of
# the log is put on the compressed file (setAtimeMtime(), logrotate.c:1005
# and 828: utime()). A second run moves it to app.log.2.gz.
cp "$T/c1" "$L/app.log"
"$PERL" -e 'utime 1577934245, 1577934245, $ARGV[0] or die "utime: $!\n"' "$L/app.log"
conf << EOF
$L/app.log {
    rotate 2
    compress
    nodelaycompress
}
EOF
lr -f
quiet "the forced run with compress"
want "$(names)" "app.log.1.gz" "names in the log directory after the run with compress"
"$GZ" -dc "$L/app.log.1.gz" > "$T/gz.out" || fail "gzip -dc of app.log.1.gz failed"
want "$(ck "$T/gz.out")" "$(ck "$T/c1")" "checksum and size of what gzip -dc makes of app.log.1.gz"
want "$("$PERL" -e 'print((stat $ARGV[0])[9])' "$L/app.log.1.gz")" "1577934245" "time of last change of app.log.1.gz, the one of the log"
cp "$T/c2" "$L/app.log"
lr -f
quiet "the second forced run with compress"
want "$(names)" "app.log.1.gz app.log.2.gz" "names in the log directory after the second run with compress"
"$GZ" -dc "$L/app.log.2.gz" > "$T/gz.out" || fail "gzip -dc of app.log.2.gz failed"
want "$(ck "$T/gz.out")" "$(ck "$T/c1")" "checksum and size of what gzip -dc makes of app.log.2.gz"
"$GZ" -dc "$L/app.log.1.gz" > "$T/gz.out" || fail "gzip -dc of the second app.log.1.gz failed"
want "$(ck "$T/gz.out")" "$(ck "$T/c2")" "checksum and size of what gzip -dc makes of the second app.log.1.gz"
clean app.log.1.gz app.log.2.gz

# 6. "copytruncate": the log is copied and then cut to nothing
# (copyTruncate(), logrotate.c:1307-1337). It is the same file afterwards,
# by inode number, and empty; the copy has the content and the mode of the
# log (createOutputFile() with the log's st_mode).
cp "$T/c1" "$L/app.log"
ino=$(inode "$L/app.log")
conf << EOF
$L/app.log {
    rotate 2
    copytruncate
}
EOF
lr -f
quiet "the forced run with copytruncate"
want "$(names)" "app.log app.log.1" "names in the log directory after the run with copytruncate"
want "$(inode "$L/app.log")" "$ino" "inode number of app.log after copytruncate"
want "$(bytes "$L/app.log")" "0" "size of app.log after copytruncate"
want "$(ck "$L/app.log.1")" "$(ck "$T/c1")" "checksum and size of the copy app.log.1"
want "$(mode "$L/app.log.1")" "-rw-r--r--" "mode of the copy app.log.1"
clean app.log app.log.1

# 7. "size", without -f: a log of 200 bytes stays under "size 1k" and is
# rotated under "size 100" (logrotate.c:1468, st_size >= threshold).
cp "$T/c1" "$L/app.log"
conf << EOF
$L/app.log {
    rotate 2
    size 1k
}
EOF
lr
quiet "the run with size 1k"
want "$(names)" "app.log" "names in the log directory after the run with size 1k"
want "$(ck "$L/app.log")" "$(ck "$T/c1")" "checksum and size of app.log after the run with size 1k"
conf << EOF
$L/app.log {
    rotate 2
    size 100
}
EOF
lr
quiet "the run with size 100"
want "$(names)" "app.log.1" "names in the log directory after the run with size 100"
want "$(ck "$L/app.log.1")" "$(ck "$T/c1")" "checksum and size of app.log.1 after the run with size 100"
clean app.log.1

# 8. A log that is not there: nothing and status 0 with "missingok",
# "stat of ... failed" and status 1 without (logrotate.c:1419-1427).
conf << EOF
$L/absent.log {
    rotate 2
    missingok
}
EOF
lr -f
quiet "the run with missingok and no log"
want "$(names)" "" "names in the log directory after the run with missingok"
conf << EOF
$L/absent.log {
    rotate 2
    nomissingok
}
EOF
lr -f
want "$rc" "1" "exit status of the run with nomissingok and no log"
has "$T/run.err" "error: stat of $L/absent.log failed: " || fail "the run with nomissingok did not say 'error: stat of $L/absent.log failed'"
want "$(names)" "" "names in the log directory after the run with nomissingok"
# An empty log: left alone under "notifempty", -f or not
# (logrotate.c:1575), and rotated under "ifempty".
cp /dev/null "$L/app.log"
conf << EOF
$L/app.log {
    rotate 2
    notifempty
}
EOF
lr -f
quiet "the forced run with notifempty and an empty log"
want "$(names)" "app.log" "names in the log directory after the run with notifempty"
conf << EOF
$L/app.log {
    rotate 2
    ifempty
}
EOF
lr -f
quiet "the forced run with ifempty and an empty log"
want "$(names)" "app.log.1" "names in the log directory after the run with ifempty"
want "$(bytes "$L/app.log.1")" "0" "size of app.log.1 after the run with ifempty"
clean app.log.1

# 9. "postrotate": /bin/sh -c gets the script with the log and the rotated
# log as \$1 and \$2 (logrotate.c:543, 2582-2588). The script is one line:
# a script file of the scratch directory, which writes one marker file
# there. It does not run when no log was rotated (2578).
cat > "$T/hook.sh" << EOF
#!/usr/bin/sh
echo "hook \$1 \$2" > $T/marker
EOF
chmod 755 "$T/hook.sh"
cp "$T/c1" "$L/app.log"
conf << EOF
$L/app.log {
    rotate 2
    size 100
    postrotate
        $T/hook.sh "\$1" "\$2"
    endscript
}
EOF
lr
quiet "the run with postrotate"
want "$(names)" "app.log.1" "names in the log directory after the run with postrotate"
[ -f "$T/marker" ] || fail "the postrotate script left no marker file"
want "$(cat "$T/marker")" "hook $L/app.log $L/app.log.1" "the marker file of the postrotate script"
rm -f "${T:?}/marker"
cp "$T/c1" "$L/app.log"
conf << EOF
$L/app.log {
    rotate 2
    size 1k
    postrotate
        $T/hook.sh "\$1" "\$2"
    endscript
}
EOF
lr
quiet "the run with postrotate and a log under its size"
want "$(names)" "app.log app.log.1" "names in the log directory after the run with nothing to rotate"
[ ! -f "$T/marker" ] || fail "the postrotate script ran though no log was rotated"
clean app.log app.log.1

# 10. "dateext" with "dateformat -%d%m%Y": the log gets today's date, as
# date(1) writes it (strftime() at logrotate.c:1882). Two old logs are
# there, 1 February 2020 and 2 January 2020; with "rotate 2" the oldest one
# goes (1967-1993). By name the February one sorts first, by date the
# January one is older: the January one has to be gone, which takes the
# strptime() of hpux-time.c (compGlobResult(), logrotate.c:118).
cp "$T/c1" "$L/app.log"
cp "$T/c2" "$L/app.log-01022020"
cp "$T/c3" "$L/app.log-02012020"
conf << EOF
$L/app.log {
    rotate 2
    dateext
    dateformat -%d%m%Y
}
EOF
t1=$(date +%d%m%Y)
lr -f
t2=$(date +%d%m%Y)
quiet "the forced run with dateext"
now=$t1
[ -f "$L/app.log-$now" ] || now=$t2
[ -f "$L/app.log-$now" ] || fail "no app.log-$t1 after the run with dateext"
want "$(ck "$L/app.log-$now")" "$(ck "$T/c1")" "checksum and size of app.log-$now"
[ -f "$L/app.log-01022020" ] || fail "the log of 1 February 2020 is gone: the old logs were put in order by name, not by date"
[ ! -f "$L/app.log-02012020" ] || fail "the log of 2 January 2020, the oldest, is still there"
want "$(ls "$L" | wc -l | tr -d ' ')" "2" "files in the log directory after the run with dateext"
clean "app.log-$now" app.log-01022020

# A pattern under a locale other than C. With LC_COLLATE of en_US.iso88591
# the libc's matcher lets a "?" at the end match nothing (README), and
# "app.lo?" would take app.lo as well; hpux.patch keeps LC_COLLATE in C.
# Only app.log may be rotated. Where the host does not have the locale the
# case runs in C and shows nothing new; the line below says which.
echo "locale en_US.iso88591 on this host (0: the next case ran in C): $(locale -a 2> /dev/null | grep -c '^en_US\.iso88591$' || true)"
cp "$T/c1" "$L/app.lo"
cp "$T/c2" "$L/app.log"
conf << EOF
$L/app.lo? {
    rotate 2
}
EOF
LOC=en_US.iso88591
lr -f
LOC=C
quiet "the forced run with the pattern app.lo? under en_US.iso88591"
want "$(names)" "app.lo app.log.1" "names in the log directory after the run with the pattern app.lo?"
want "$(ck "$L/app.lo")" "$(ck "$T/c1")" "checksum and size of app.lo, which the pattern does not match"
want "$(ck "$L/app.log.1")" "$(ck "$T/c2")" "checksum and size of app.log.1 after the run with the pattern"
clean app.lo app.log.1

# 12. A configuration with a mistake: "bad rotation count" (config.c:1481),
# "found error in ..., skipping" (2185), status 1 (logrotate.c:3278, 3301),
# and the log as it was.
cp "$T/c1" "$L/app.log"
conf << EOF
$L/app.log {
    rotate abc
    create 0640
}
EOF
before="$(ls -l "$L") $(inode "$L/app.log") $(ck "$L/app.log")"
lr -f
want "$rc" "1" "exit status of the run with 'rotate abc'"
has "$T/run.err" "bad rotation count 'abc'" || fail "the run with 'rotate abc' did not say \"bad rotation count 'abc'\""
has "$T/run.err" "error: found error in $L/app.log" || fail "the run with 'rotate abc' did not say 'found error in $L/app.log'"
want "$(ls -l "$L") $(inode "$L/app.log") $(ck "$L/app.log")" "$before" "listing, inode and checksum of the log after the run with 'rotate abc'"

# The state lock. lockhold takes the fcntl() lock on $T/state.lock, as
# hpux.patch does, and runs logrotate as its child: "state file ... is
# already locked" and status 3 (logrotate.c:3286), nothing rotated. The
# state file is not readable by others (checked above), or logrotate would
# skip the lock. Right after, with the lock free, the same run rotates.
conf << EOF
$L/app.log {
    rotate 2
}
EOF
fence
rc=0
"$PERL" "$RUN" 150 "$T" "$T/lockhold" "$T/state.lock" "$PERL" "$RUN" 60 "$T" "$X" -s "$T/state" -f "$T/lr.conf" > "$T/run.out" 2> "$T/run.err" || rc=$?
want "$rc" "3" "exit status of logrotate while another process holds the lock on $T/state.lock"
has "$T/run.err" "error: state file $T/state is already locked" || fail "logrotate did not say 'state file $T/state is already locked'"
want "$(names)" "app.log" "names in the log directory after the run that met the lock"
want "$(ck "$L/app.log")" "$(ck "$T/c1")" "checksum and size of app.log after the run that met the lock"
lr -f
quiet "the forced run after the lock was given back"
want "$(names)" "app.log.1" "names in the log directory after the run with the lock free"
clean app.log.1
[ ! -f "$T/state.tmp" ] || fail "a run left $T/state.tmp behind"
cat "$T/state"

# 2. The manual pages as they are in the depot.
manphrases "$P/share/man/man8/logrotate.8"
manphrases "$P/share/man/man5/logrotate.conf.5"
cmp "$P/share/man/man8/logrotate.8" "$P/share/man/man5/logrotate.conf.5" || {
  echo "SMOKE FAIL: the two staged manual pages differ"
  exit 1
}

rmdir "$L" || { echo "SMOKE FAIL: the smoke test left files in $L:"; ls -la "$L"; exit 1; }
for f in man.tmp man.raw man.8 man.err man.txt probe probe.out probe.txt \
    probe-file probe-link lockhold lockhold.out popt.out implicit.txt \
    c99fmt.txt libs.txt lr.conf run.out run.err got.txt want.txt gz.out \
    hook.sh c1 c2 c3 state state.lock; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
# Anything else in there is a file the test did not expect.
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# The gates. No program of the depot loads a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Every object of popt and of logrotate was compiled with tools/hpuxc99.h:
# none may call a printf of the libc by name.
sh /sd/xfer/tools/depot-printf.sh -t "$PSRC"
sh /sd/xfer/tools/depot-printf.sh -t "$SRC"
# pread() and pwrite() stay 32-bit under _FILE_OFFSET_BITS=64 (README).
sh /sd/xfer/tools/depot-pread.sh "$P"

cp /sd/xfer/recipes/logrotate.psf "$PSF"
for cs in logrotate.configure logrotate.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/logrotate-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/logrotate-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/logrotate-build.status
trap - EXIT

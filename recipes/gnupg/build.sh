#!/usr/bin/sh
# Build GnuPG 1.4.23 (the classic branch) for HP-UX 11.11 PA-RISC, 32-bit,
# and stage it under /opt/gnupg: gpg and gpgv, the manual pages gpg.1 and
# gpgv.1, COPYING, README and NEWS of the release and a README.hpux. One
# program each, linked with nothing outside /usr/lib.
#
# Written on 2026-12-25 from the sources on the workstation; its first run
# on the build host (queue job 261) built the depot, with all 34 checks of
# the smoke test passing. Every check below that compares a text was
# written from the source text it names.
#
# Source: https://gnupg.org/ftp/gcrypt/gnupg/gnupg-1.4.23.tar.bz2
#   sha256 c9462f17e651b6507848c08c430c791287cd75491f8b5a8b50c6ed46b12678ba
#   sha1   13747486ed5ff707f796f34f50f4c3085c3a6875
#   Checked three ways on 2026-12-25. The file in ~/hpux-xfer/src is the
#   same, byte for byte, as a new download. Both checksums are the ones
#   https://gnupg.org/download/integrity_check.html lists for it. The
#   detached signature gnupg-1.4.23.tar.bz2.sig from the same directory is
#   good, made 2018-06-11 by key D8692123C4065DEA5E0F3AB5249B39D24F25E3B6
#   (Werner Koch, dist sig). That key expired on 2019-12-31 and is no
#   longer in gnupg.org's signature_key.asc; it was taken from the Debian
#   source package gnupg1 1.4.23-1.1 (debian/upstream/signing-key.asc), a
#   path that does not pass through gnupg.org. The key was not checked
#   through signatures on it.
#
# Why 1.4 and not 2.x (the owner's choice, see README.hpux below): 2.x is
# gpg, gpg-agent, dirmngr and a pinentry on top of libgpg-error, libgcrypt,
# libassuan, libksba and npth. 1.4 is one program with its own arithmetic.
#
# What is built, and why:
# - Random bytes: --enable-static-rnd=egd --with-egd-socket=/var/run/egd-pool
#   --disable-dev-random. 11.11 has no /dev/random; prngd listens on that
#   socket. rndunix (the gatherer that starts system programs from a list
#   of some sixty and hashes what they print) is not compiled. Without the
#   socket gpg ends with "can't connect to" the socket name as soon as it
#   needs a random byte.
# - Arithmetic in C: --disable-asm and -DNO_ASM. --disable-asm alone does
#   not link on PA-RISC with GCC: mpi/longlong.h (line 96) keys its
#   processor sections on "__GNUC__ && !NO_ASM", its __hppa section turns
#   udiv_qrnnd into a call of __udiv_qrnnd, and that function is in
#   mpi/hppa1.1/udiv-qrnnd.S, which --disable-asm leaves out. Nothing in
#   the archive defines NO_ASM; the recipe does, and checks what the
#   preprocessor makes of mpi/mpih-div.c before the compile. Whether the
#   assembler of the gcc 4.6.1 toolchain takes the pa7100 files is not
#   known and not tried.
# - No program is started and no network is used: --disable-exec (NO_EXEC:
#   g10/exec.c is four stubs, so no keyserver helper, no photo viewer),
#   --disable-dns-srv --disable-dns-cert (no resolver call; PKA rides on
#   the CERT code), --disable-card-support, --disable-agent-support. The
#   directories keyserver/, tools/ and checks/ are not built. A check
#   below asks nm that the program holds no fork, no exec, no resolver and
#   no host lookup.
# - No NLS, no readline (--without-readline: gpg is used in batch here,
#   and readline brings the termcap question with it), no iconv
#   (--disable-gnupg-iconv, am_cv_func_iconv=no): without NLS gpg never
#   calls setlocale(), nl_langinfo(CODESET) then names the C locale's
#   character set, and with iconv a name HP's iconv does not know costs a
#   "conversion ... not available" line at every start. Without it the
#   built-in tables remain: iso-8859-1 (the default), iso-8859-2, koi8-r
#   and utf-8.
# - zlib from /opt/zlib through a directory that holds libz.a only (ld
#   prefers libz.sl); configure falls back to the zlib of the archive
#   without a word when it does not find one, so ZLIBS is checked. bzip2
#   the same way when /opt/bzip2 has libbz2.a and bzlib.h, and without it
#   --disable-bzip2; the list of gpg --version is compared with what was
#   found.
# - The regular expressions of trust signatures use the libc regcomp, as
#   configure decides after a run test; the probe makes the same test and
#   one with an expression of the kind trustdb.c compiles.
# - No setuid bit. gpg locks its memory for secrets with mlock(), which
#   only root may do on HP-UX; another user gets "WARNING: using insecure
#   memory!" at every start until no-secmem-warning is in gpg.conf. The
#   smoke test runs as root with that option in its gpg.conf, and makes
#   one run without it, see there.
# - printf: no tools/hpuxc99.h. GnuPG brings its own vasprintf
#   (util/estream-printf.c) and replacement functions, and its sources
#   hold one C99-only format, in a comment (checked below).
# - tools/src-mul64.sh on the .c files of util, mpi, cipher and g10 found
#   no multiplication by a 64-bit constant (the minute-per-multiply of
#   GCC 9.5), 2026-12-25 on the workstation.
# - FILENAME_MAX, NAME_MAX, _POSIX_NAME_MAX, MAXNAMLEN: no file of the
#   archive uses any of them (grep over the whole tree, 2026-12-25).
# - Only util, mpi, cipher and g10 are made, and the programs are copied
#   by hand; "make install" is not run. The manual pages are not in the
#   archive: doc/yat2m.c makes them from the texinfo files, here before
#   configure, with the command line of doc/Makefile.am.
# - No options.skel: gpg copies /opt/gnupg/share/gnupg/options.skel into a
#   new ~/.gnupg, and the one of the archive names a keyserver. Without
#   the file a first run prints one "can't open" line and goes on.
#
# The package's "make check" (checks/) is not run: it generates keys and
# starts gpg some hundreds of times, and the random bytes for that come
# from prngd, which the logins of this host share.
#
# Random bytes in the smoke test. No key is generated. TWO gpg runs may
# draw random bytes, of the four the owner allows:
#   R1  gpg --gen-random --armor 0 16
#       The first run that needs the pool in a home directory without a
#       random_seed file: cipher/random.c fills its pool of 600 bytes from
#       prngd in five requests of 120 (level 1, EGD command 1, which does
#       not wait). That is at most 4,800 bits off prngd's count; one ssh
#       login takes 2,048. The run is made only when prngd counts 8,192
#       or more. At its end gpg writes random_seed.
#   R2  gpg --symmetric --cipher-algo AES256
#       Salt and prefix are taken from the pool, which this time comes
#       from random_seed. By random.c (read_seed_file, read_pool) a level
#       1 request with a seed file asks prngd for nothing; it is counted
#       all the same.
# Every other run is a digest, a verification, an import, a listing, a
# decryption or an armor conversion, and none of those reaches
# cipher/random.c; the test checks that no random_seed exists before R1.
#
# The test material in this directory was made once on the workstation
# with gpg 2.4.8 in a scratch home directory (--batch, no keyserver), the
# clock set with --faked-system-time so that the build host's clock is
# later whenever it is right:
#   key   RSA 2048, sign and certify, no passphrase, user id
#         "hpux-depots test key <test@example.invalid>", made
#         2026-01-01 00:00:00 UTC (--rfc4880 --cert-digest-algo SHA256,
#         a parameter file with %no-protection)
#   testkey-pub.asc   --armor --export            (public key only)
#   message.sig.asc   --digest-algo SHA256 --armor --detach-sign message.txt
#   clear.txt.asc     --digest-algo SHA256 --clearsign clear.txt
#   secret.txt.asc    --symmetric --cipher-algo AES256 --s2k-mode 3
#                     --s2k-digest-algo SHA256 --s2k-count 65536
#                     --compress-algo ZLIB --armor, passphrase "test"
#   The signatures are of 2026-01-01 00:01:00 UTC. The secret key was not
#   kept anywhere in this repository.
#
# Run as root on ama-hpux00. Does not install into /opt; the depot does.
set -e
# The one background process of the recipe is the tmux server of the
# screen check (function pane, below). TP is its process id while it runs
# and PH the home directory it runs with, which exists only while it runs.
# On every way out the server is told to end, by its socket; then it is
# looked for by its process id, sent TERM by that id if it is still
# there, and looked for again.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
TP=
PH=
stopall() {
  if [ -n "$PH" ] && [ -d "$PH" ]; then
    "$PERL" "$R/gnupg-run.pl" 30 "$T" "$PH" "$TM" -S "$T/tmux.sock" kill-server > /dev/null 2>&1 || true
  fi
  if [ -n "$TP" ]; then
    n=0
    while kill -0 "$TP" 2> /dev/null && [ $n -lt 10 ]; do
      sleep 1 || true
      n=$((n + 1))
    done
    if kill -0 "$TP" 2> /dev/null; then
      kill "$TP" 2> /dev/null || true
      sleep 2 || true
      if kill -0 "$TP" 2> /dev/null; then
        echo "STILL RUNNING: the tmux server of the screen check, process $TP, after kill-server and TERM" || true
      else
        echo "the tmux server of the screen check, process $TP, did not end at kill-server and ended at TERM" || true
      fi
    fi
  fi
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/gnupg-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM
VER=1.4.23
TARSUM=c9462f17e651b6507848c08c430c791287cd75491f8b5a8b50c6ed46b12678ba
TARBALL=/sd/xfer/src/gnupg-${VER}.tar.bz2
SRC=/build/src/gnupg-${VER}
STAGE=/build/pkg/gnupg-${VER}
DEPOT=/build/depots/gnupg-${VER}
PSF=/build/src/gnupg.psf
P="$STAGE/opt/gnupg"
# The scratch directory, the home directory of every program the recipe
# starts as a test, the home directory of the tmux server and the shell in
# its pane, and the directory yat2m writes into. All four names are longer
# than 14 characters.
T=/build/tmp/gnupg-check.$$
H="$T/gnupghome-for-the-smoke-test"
PHOME="$T/home-of-the-shell-in-the-pane"
M="$T/manual-pages-from-yat2m"
# Links to the static archives.
K=/build/src/gnupg-compat
R=/sd/xfer/recipes
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
BZIP2=/opt/bzip2/bin/bzip2
[ -x "$BZIP2" ] || BZIP2=/build/pkg/bzip2-1.0.8/opt/bzip2/bin/bzip2
# The staged trees first, as the other recipes take them.
ZLIB=/build/pkg/zlib-1.4/opt/zlib
[ -f "$ZLIB/lib/libz.a" ] || ZLIB=/opt/zlib
BZ=/build/pkg/bzip2-1.0.8/opt/bzip2
[ -f "$BZ/lib/libbz2.a" ] || BZ=/opt/bzip2
# The test key.
FPR=E63ECFF24D31FCFBC085F4B582FB299338C55541
KEYID=82FB299338C55541
WHO="hpux-depots test key <test@example.invalid>"
BQ='`'
SQ="'"

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks in
# /wrk/pa20_32-4.6.1/lib. The other recipes make that link when it is
# missing; this one makes no link and only asks for it.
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
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# The compiler's temporary files go here and not to /var/tmp.
TMPDIR=/build/tmp
export TMPDIR
LC_ALL=C
export LC_ALL
umask 022
# HP's sh exports COLUMNS and LINES. "|| true": unset of a variable that is
# not set has status 1 there.
unset COLUMNS LINES || true

# Everything the build, the smoke test and the packaging need, asked for
# before the compile.
for f in "$TARBALL" "$R/gnupg.psf" "$R/gnupg.configure" "$R/gnupg.unconfigure" \
    "$R/gnupg-run.pl" "$R/gnupg-probe.c" \
    "$R/gnupg-message.txt" "$R/gnupg-message.sig.asc" \
    "$R/gnupg-clear.txt" "$R/gnupg-clear.txt.asc" \
    "$R/gnupg-secret.txt" "$R/gnupg-secret.txt.asc" "$R/gnupg-testkey-pub.asc" \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-pread.sh \
    /sd/xfer/tools/depot-iconv.sh /sd/xfer/tools/depot-printf.sh \
    "$ZLIB/lib/libz.a" "$ZLIB/include/zlib.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: $f is missing. gnupg needs its archive in /sd/xfer/src, the files of recipes/gnupg staged flat as /sd/xfer/recipes/gnupg-<file> (gnupg.psf, gnupg.configure and gnupg.unconfigure under their own names), the tools in /sd/xfer/tools, and the zlib depot built or installed with libz.a."
    exit 1
  fi
done
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$BZIP2" "$TM" /usr/ccs/bin/nm /usr/ccs/bin/odump \
    /usr/bin/sh /usr/bin/env /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no $f"
    exit 1
  fi
done
for f in tbl neqn nroff col cksum awk; do
  if ! type "$f" > /dev/null 2>&1; then
    echo "REFUSE: no $f on PATH ($PATH)"
    exit 1
  fi
done
"$PERL" -c "$R/gnupg-run.pl" || { echo "REFUSE: $PERL -c does not take $R/gnupg-run.pl"; exit 1; }
# The gpg of this build has one source of random bytes, and two runs of the
# smoke test need it.
if ! "$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' /var/run/egd-pool; then
  echo "REFUSE: /var/run/egd-pool is not a socket: prngd is not running. This gpg takes its random bytes from there and from nowhere else."
  exit 1
fi

# A failed check says which one, and what was found.
eq() {
  if [ "$1" != "$2" ]; then
    echo "FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# has <file> <expression> <what>: a line of the file matches. hasnot: none.
has() {
  if ! grep -e "$2" "$1" > /dev/null; then
    echo "FAIL: $3: no line with [$2] in $1:"
    cat "$1"
    exit 1
  fi
}
hasnot() {
  if grep -e "$2" "$1" > /dev/null; then
    echo "FAIL: $3: a line with [$2] in $1:"
    cat "$1"
    exit 1
  fi
}
# hasline <file> <text> <what>: one line of the file is that text. Runs of
# blanks count as one blank and blanks at the end of a line do not count.
hasline() {
  "$PERL" -e 'my ($f, $t) = @ARGV; $t =~ s/\s+/ /g; $t =~ s/ $//;
    open my $h, "<", $f or die "$f: $!\n";
    while (<$h>) { s/\s+/ /g; s/ $//; exit 0 if $_ eq $t }
    exit 1' "$1" "$2" ||
    { echo "FAIL: $3: no line [$2] in $1:"; cat "$1"; exit 1; }
}
sha256() {
  "$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' "$1"
}

# The archive is the one whose signature was checked: cksum and size, and
# the sha256 by the Digest::SHA of the installed perl.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "2003084263 3749353" "cksum and size of $TARBALL"
sum=$(sha256 "$TARBALL") || { echo "FAIL: $PERL did not compute the sha256 of $TARBALL (Digest::SHA)"; exit 1; }
eq "$sum" "$TARSUM" "sha256 of $TARBALL"
# The test material is the material that was made and checked on the
# workstation.
mat() {
  eq "$(cksum < "$R/gnupg-$1" | awk '{ print $1, $2 }')" "$2 $3" "cksum and size of $R/gnupg-$1"
  sum=$(sha256 "$R/gnupg-$1") || { echo "FAIL: $PERL did not compute the sha256 of $R/gnupg-$1"; exit 1; }
  eq "$sum" "$4" "sha256 of $R/gnupg-$1"
}
mat message.txt 2382472371 44 c03905fcdab297513a620ec81ed46ca44ddb62d41cbbd83eb4a5a3592be26a69
mat message.sig.asc 3903587926 488 1603bd71f4b5f3bd4daaa8773e6cafd17c1ccc21cd4668f38750e2c687fde118
mat clear.txt 3810676969 125 b60f848bb4f283517bfeb0013b20cd98d8495c908492dab659475a5829514c6e
mat clear.txt.asc 759382003 666 2924111a9ddb898f5eafd99a9b8199f554d86d98cbe68a37c333c5d2bd290f94
mat secret.txt 2760238857 71 14e2c1d9697e0871d2103cc584bb665c76da91da11dd81eebc1c8195cedb3c16
mat secret.txt.asc 575766282 273 0243fa3b3f01c6a4c2e8e1caa1811ce9c7ebdae72a529b2aa803799d6061fdf9
mat testkey-pub.asc 1130954740 961 22b6e9221ebbff2c61f412c35e04ec6e6ba21a3c8b82804c6723e50ff540971c

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
mkdir -p "$T" "$H" "$M"
chmod 700 "$H"
cd "$T"
# No core file from a program that fails.
ulimit -c 0

# Unpack in two steps: a pipeline would hide the status of bzip2.
"$BZIP2" -dc "$TARBALL" > "$T/src.tar" || { echo "FAIL: $BZIP2 -dc $TARBALL"; exit 1; }
"$GTAR" -C /build/src -xf "$T/src.tar" || { echo "FAIL: $GTAR -xf of the archive"; exit 1; }
rm -f "${T:?}/src.tar"
for f in configure COPYING README NEWS doc/yat2m.c doc/gpg.texi doc/gpgv.texi \
    mpi/longlong.h mpi/generic/mpih-add1.c mpi/mpih-div.c cipher/rndegd.c g10/gpg.c; do
  if [ ! -f "$SRC/$f" ]; then
    echo "FAIL: the archive did not unpack to $SRC/$f"
    exit 1
  fi
done

# The directories given to ld. With -L/opt/zlib/lib it would take libz.sl,
# and the program would not start on a host without that depot.
mkdir -p "$K/z/lib"
[ ! -h "$K/z/lib/libz.a" ] || rm -f "${K:?}/z/lib/libz.a"
ln -s "$ZLIB/lib/libz.a" "$K/z/lib/libz.a"
[ ! -h "$K/z/include" ] || rm -f "${K:?}/z/include"
ln -s "$ZLIB/include" "$K/z/include"
eq "$(ls "$K/z/lib" | tr '\n' ' ')" "libz.a " "what the directory given to ld for -lz holds"
if [ -f "$BZ/lib/libbz2.a" ] && [ -f "$BZ/include/bzlib.h" ]; then
  mkdir -p "$K/bz/lib"
  [ ! -h "$K/bz/lib/libbz2.a" ] || rm -f "${K:?}/bz/lib/libbz2.a"
  ln -s "$BZ/lib/libbz2.a" "$K/bz/lib/libbz2.a"
  [ ! -h "$K/bz/include" ] || rm -f "${K:?}/bz/include"
  ln -s "$BZ/include" "$K/bz/include"
  eq "$(ls "$K/bz/lib" | tr '\n' ' ')" "libbz2.a " "what the directory given to ld for -lbz2 holds"
  HAVEBZ=yes
  WITHBZ="--with-bzip2=$K/bz"
  WANTZLIBS="-lz -lbz2"
  WANTCOMP="Compression: Uncompressed, ZIP, ZLIB, BZIP2"
else
  HAVEBZ=no
  WITHBZ="--disable-bzip2"
  WANTZLIBS="-lz"
  WANTCOMP="Compression: Uncompressed, ZIP, ZLIB"
fi
echo "archives: $ZLIB/lib/libz.a; bzip2: $HAVEBZ ($BZ)"

# The probe: what the compiler, the headers, the libc and this host give
# the things gpg takes from them, with the flags of the build. It ends
# with status 1 and a line "probe: FAIL: ..." when the build cannot work.
# It draws no random bytes: its one request to prngd is the count.
"$CC" -O2 -DNO_ASM -I"$K/z/include" -o "$T/probe" "$R/gnupg-probe.c" -L"$K/z/lib" -lz > probe.out 2>&1 ||
  { cat probe.out; echo "FAIL: the probe program did not compile"; exit 1; }
cat probe.out
rc=0
"$PERL" "$R/gnupg-run.pl" 60 "$T" "$H" "$T/probe" > probe.txt 2>&1 || rc=$?
cat probe.txt
eq "$rc" "0" "exit status of the probe program"
has probe.txt '^probe: done$' "the last line of the probe"
has probe.txt '^probe: byte order big-endian$' "the byte order"
# include/types.h builds u16, u32 and u64 from these, and AC_SYS_LARGEFILE
# gives a 64-bit off_t.
has probe.txt '^probe: sizes short 2 int 4 long 4 long-long 8 pointer 4 off_t 8 ' "the sizes of the types"
has probe.txt '^probe: /var/run/egd-pool answers the count request$' "prngd"
MLOCK=no
if grep '^probe: mlock of the mapped pool works$' probe.txt > /dev/null; then
  MLOCK=works
fi

# The screen check of the smoke test, and a rehearsal of it now, with the
# probe in the pane: whether tmux starts under run.pl, prints the process
# id of its server, takes a typed line and ends, and what the shell of the
# pane leaves in its home directory, are all things nobody has seen, and
# this is the place to learn them, not the end of the compile.
# tm: one tmux command on the server of the test, through run.pl, which
# gives it an alarm and a HOME of its own (the server reads no
# configuration: -f /dev/null).
tm() {
  "$PERL" "$R/gnupg-run.pl" 60 "$T" "$PHOME" "$TM" -S "$T/tmux.sock" "$@"
}
# pane <tag> <program> <argument>...: run the program in a pane of 80 by
# 24 and leave the screen in screen.txt, with a line "<tag>-exit-<status>"
# after the output of the program.
# - The shell of the pane is /usr/bin/sh started by run.pl: HOME in a
#   directory of its own, HISTFILE there too (so that a HISTFILE of the
#   queue's environment is not written to), TMOUT=600 (left alone at its
#   prompt the shell ends after ten minutes), the terminal on its standard
#   input (RUN_STDIN=-), and an alarm of 600 seconds. The
#   tmux server is a child of the first tmux command and has no alarm
#   itself; it ends when its one pane ends, so the alarm of that shell is
#   its time limit. The loop below gives up long before.
# - The program is started by a second run.pl, with 60 seconds, the home
#   directory of the tests and the terminal on its standard input.
# - The command is in a file and what is typed is short: a shell in a pane
#   on this host gets 253 characters of a typed line.
# - The server is ended by kill-server, here and in the EXIT trap, and
#   then looked for by its process id.
pane() {
  tag=$1; shift
  PH=$PHOME
  mkdir "$PH"
  chmod 700 "$PH"
  {
    echo "RUN_STDIN=-"
    echo "export RUN_STDIN"
    echo "$PERL $R/gnupg-run.pl 60 $T $H $*"
    echo 'rc=$?'
    echo "echo"
    echo "echo $tag-exit-\$rc"
  } > "$T/go.sh"
  RUN_STDIN=/dev/null
  export RUN_STDIN
  tm -f /dev/null new-session -d -s n -x 80 -y 24 -c "$T" \
    "/usr/bin/env RUN_STDIN=- HISTFILE=$PH/.sh_history TMOUT=600 $PERL $R/gnupg-run.pl 600 $T $PH /usr/bin/sh" ||
    { echo "FAIL: tmux new-session (exit $?; 142 is the time limit of run.pl)"; exit 1; }
  TP=$(tm display-message -p -t n '#{pid}' 2> /dev/null) || TP=
  case "$TP" in
    ''|*[!0-9]*)
      echo "note: tmux did not print the process id of its server [$TP]; kill-server alone ends it"
      TP=
      ;;
  esac
  sleep 2
  tm send-keys -t n "/usr/bin/sh $T/go.sh" Enter ||
    { echo "FAIL: tmux send-keys"; exit 1; }
  i=0
  while ! tm capture-pane -p -t n | grep "^$tag-exit-" > /dev/null; do
    i=$((i + 1))
    if [ $i -gt 90 ]; then
      echo "FAIL: the command typed into the tmux pane did not end; the screen:"
      tm capture-pane -p -t n || true
      exit 1
    fi
    sleep 1
  done
  tm capture-pane -p -t n > "$T/screen.txt" || { echo "FAIL: tmux capture-pane"; exit 1; }
  cat "$T/screen.txt"
  tm kill-server || { echo "FAIL: tmux kill-server"; exit 1; }
  if [ -n "$TP" ]; then
    n=0
    while kill -0 "$TP" 2> /dev/null && [ $n -lt 10 ]; do
      sleep 1
      n=$((n + 1))
    done
    if kill -0 "$TP" 2> /dev/null; then
      echo "FAIL: the tmux server of the test, process $TP, is still running after kill-server"
      exit 1
    fi
  else
    # No process id to look for: the socket has to refuse.
    sleep 2
    if tm list-sessions > /dev/null 2>&1; then
      echo "FAIL: the tmux server of the test still answers on its socket after kill-server"
      exit 1
    fi
  fi
  TP=
  ls -la "$PH"
  rm -f "${PH:?}/.sh_history"
  rmdir "$PH" || { echo "FAIL: the shell of the tmux pane left files in its home directory (only .sh_history was expected):"; ls -la "$PH"; exit 1; }
  PH=
  rm -f "${T:?}/go.sh"
  rm -f "${T:?}/tmux.sock"
}
pane probe "$T/probe"
eq "$(grep -c '^probe-exit-0$' screen.txt || true)" "1" "exit status of the probe in the tmux pane"
# util/ttyio.c reads a passphrase with the echo off, through tcgetattr.
grep -E 'probe: (standard input|tcgetattr)' screen.txt || echo "note: the line of the probe about its standard input has left the screen"

# The manual pages, before the compile: yat2m is one C file, and what HP's
# tbl, neqn and nroff make of its output was never seen. The command line
# is the one of doc/Makefile.am (YAT2M_OPTIONS and --store).
"$CC" -o "$T/yat2m" "$SRC/doc/yat2m.c" > yat2m.out 2>&1 ||
  { cat yat2m.out; echo "FAIL: doc/yat2m.c did not compile"; exit 1; }
for t in gpg gpgv; do
  rc=0
  "$PERL" "$R/gnupg-run.pl" 120 "$M" "$H" "$T/yat2m" -I "$SRC/doc" -D gpgone \
    --release "GnuPG $VER" --source "GNU Privacy Guard 1.4" --store "$SRC/doc/$t.texi" >> yat2m.out 2>&1 || rc=$?
  if [ "$rc" != 0 ]; then
    cat yat2m.out
    echo "FAIL: yat2m on doc/$t.texi: exit $rc"
    exit 1
  fi
done
cat yat2m.out
eq "$(ls "$M" | tr '\n' ' ')" "gpg.1 gpgv.1 " "the files yat2m wrote"
# mancheck <page> <last heading> <phrase>...: the page goes through what
# man(1) runs, nothing complains, the last section is there and so is each
# phrase. A section heading is looked for with blanks in front of it: HP's
# macros indent one by a space in some pages.
mancheck() {
  page=$1; last=$2; shift 2
  cp /dev/null "$T/man.err"
  tbl -TX "$page" 2>> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
  if [ -s "$T/man.err" ]; then
    head -n 20 "$T/man.err"
    echo "FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" "$T/man.txt" > /dev/null ||
    { echo "FAIL: no heading '$last' in the formatted $page"; exit 1; }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "FAIL: the formatted manual page does not say [$w]\n" }' "$@" < "$T/man.txt"
  echo "ok: $page formats, $(wc -l < "$T/man.txt" | tr -d ' ') lines"
}
# yat2m writes \(oq and \(cq around file names; HP's nroff prints nothing
# for those. tools/man-hpux.pl writes the ASCII quotes. The two phrases of
# each page: its NAME line, and a file name between such quotes.
for t in gpg gpgv; do
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$M/$t.1" > "$T/$t.1" ||
    { echo "FAIL: tools/man-hpux.pl refused $t.1"; exit 1; }
done
mancheck "$T/gpg.1" "SEE ALSO" 'gpg - OpenPGP encryption and signing tool' "${BQ}~/.gnupg${SQ}"
mancheck "$T/gpgv.1" "SEE ALSO" 'gpgv - Verify OpenPGP signatures' "${BQ}trustedkeys.gpg${SQ}"

cd "$SRC"
# GnuPG's own sources hold no printf format that the 11.11 libc cannot
# print (%zu, %jd, %td) and no %lc, so the package is not compiled against
# tools/hpuxc99.c. The one line found is a comment in util/pka.c.
"$PERL" -ne 'print "$ARGV:$.: $_" if /%[-+ #0-9.*]*([jtz][diouxX]|lc)/; close ARGV if eof' \
  util/*.c util/*.h g10/*.c g10/*.h cipher/*.c cipher/*.h mpi/*.c mpi/*.h \
  mpi/generic/*.c mpi/generic/*.h include/*.h > "$T/c99fmt.txt"
cat "$T/c99fmt.txt"
eq "$(wc -l < "$T/c99fmt.txt" | tr -d ' ')" "1" "lines of the sources with a C99-only printf format"
has "$T/c99fmt.txt" '^util/pka.c:241: *[/][*] fprintf' "the one line with a C99-only format is the comment in util/pka.c"

# configure. The choices are explained at the top. The rest:
# --libexecdir and the data directory are compiled in as names only:
#   GNUPG_LIBEXECDIR is where keyserver helpers would be (none under
#   NO_EXEC) and GNUPG_DATADIR where options.skel is read when gpg creates
#   a home directory named like the default one. No run of this recipe
#   does that: every gpg gets --homedir with a directory that exists.
# gpg reads no file under /etc and no configuration file before its
#   options: the first pass over the command line takes --homedir,
#   --options and --no-options, and the options file is gpg.conf in the
#   home directory (g10/gpg.c, main).
# --without-libiconv-prefix --without-libintl-prefix and the two am_cv
#   values: gettext's macros run their iconv test even under
#   --disable-nls, and LIBICONV goes on the link line of gpg.
# AWK: config.status with HP's awk has failed for other packages.
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2" CPPFLAGS="-DNO_ASM" AWK="$GAWK" ./configure \
  --prefix=/opt/gnupg --libexecdir=/opt/gnupg/libexec --disable-dependency-tracking \
  --disable-nls --disable-gnupg-iconv --disable-asm \
  --enable-static-rnd=egd --with-egd-socket=/var/run/egd-pool --disable-dev-random \
  --disable-exec --disable-photo-viewers --disable-keyserver-helpers \
  --disable-card-support --disable-agent-support \
  --disable-dns-srv --disable-dns-cert \
  --without-readline --without-libcurl \
  --without-libiconv-prefix --without-libintl-prefix \
  --with-zlib="$K/z" $WITHBZ \
  am_cv_func_iconv=no am_cv_lib_iconv=no \
  > configure.out 2>&1 || { tail -n 40 configure.out; echo "FAIL: configure"; exit 1; }
tail -n 25 configure.out
# Every option above is one this configure has (each name was looked up in
# the script); a misspelt one would be passed over with a warning.
hasnot configure.out 'unrecognized options' "an option configure does not know"
# What configure decided where the answer was not known beforehand.
grep -E 'mlock|gethrtime|regex|regcomp|endian|strsep|timegm|mkdtemp|memrchr|isascii|intmax|langinfo|tcgetattr|getrusage|clock_gettime|plock|zlib|deflateInit|bzlib|BZ2_|random|egd|asm' configure.out || true
# define <name> <value>: config.h has that line. nodefine <name>: no line
# defines the name.
define() {
  if ! grep "^#define $1 $2\$" config.h > /dev/null; then
    echo "FAIL: config.h does not have: #define $1 $2"
    grep "$1" config.h || true
    exit 1
  fi
}
nodefine() {
  if grep -E "^#define $1( |\$)" config.h > /dev/null; then
    echo "FAIL: config.h defines $1:"
    grep "$1" config.h || true
    exit 1
  fi
}
# The random gatherer is rndegd and nothing else, on the socket of prngd.
define USE_RNDEGD 1
grep '^#define EGD_SOCKET_NAME "/var/run/egd-pool"$' config.h > /dev/null ||
  { echo "FAIL: config.h does not name /var/run/egd-pool:"; grep EGD_SOCKET_NAME config.h || true; exit 1; }
for m in USE_RNDUNIX USE_RNDLINUX USE_RNDW32 USE_ALL_RANDOM_MODULES \
    USE_DNS_SRV USE_DNS_CERT USE_GNUPG_ICONV ENABLE_NLS USE_SIMPLE_GETTEXT \
    ENABLE_CARD_SUPPORT ENABLE_AGENT_SUPPORT USE_DYNAMIC_LINKING \
    USE_CAPABILITIES HAVE_LIBREADLINE USE_INTERNAL_REGEX DISABLE_REGEX \
    HAVE_DOSISH_SYSTEM USE_ONLY_8DOT3; do
  nodefine $m
done
define NO_EXEC 1
define BIG_ENDIAN_HOST 1
define _FILE_OFFSET_BITS 64
# The 11.11 libc has no stpcpy, timegm or unsetenv, and GnuPG brings its
# own for the first two (util/strgutil.c, util/timegm.c). A configure that
# found one of them was fooled (GCC 7 and later fold some link tests), and
# the link of gpg would miss the function an hour from here.
for m in HAVE_STPCPY HAVE_TIMEGM HAVE_UNSETENV; do
  nodefine $m
done
grep -E '^#define HAVE_(MKDTEMP|MEMRCHR|STRSEP|ISASCII|WAIT4|GETADDRINFO|STRTOUL|GETHRTIME|MLOCK|PLOCK|BROKEN_MLOCK|LANGINFO_CODESET|INTMAX_T|UINTMAX_T|STDINT_H|INTTYPES_H|GETRUSAGE|CLOCK_GETTIME|DEV_RANDOM|SYS_SHM_H)( |$)' config.h || true
# The algorithms the smoke test compares the lists of gpg --version with.
for m in USE_RSA USE_IDEA USE_CAST5 USE_BLOWFISH USE_AES USE_TWOFISH USE_CAMELLIA \
    USE_SHA256 USE_SHA512; do
  define $m 1
done
if [ "$HAVEBZ" = yes ]; then
  define HAVE_BZIP2 1
else
  nodefine HAVE_BZIP2
fi
# The libraries on the link line of gpg: zlib from the archive-only
# directory (not ../zlib/libzlib.a, the fallback), and no iconv, intl,
# resolver, capability, readline, dl or usb library. NETLIBS is printed
# and not judged: configure adds -lnsl or -lsocket there only when libc
# has no gethostbyname or setsockopt, and the load list is checked after
# the link.
grep "^ZLIBS = $WANTZLIBS *\$" g10/Makefile > /dev/null ||
  { echo "FAIL: ZLIBS of g10/Makefile is not [$WANTZLIBS]:"; grep '^ZLIBS' g10/Makefile || true; exit 1; }
for v in LIBICONV LIBINTL DNSLIBS CAPLIBS LIBREADLINE DLLIBS LIBUSB W32LIBS; do
  if ! grep "^$v = *\$" g10/Makefile > /dev/null; then
    echo "FAIL: $v of g10/Makefile is not empty:"
    grep "^$v" g10/Makefile || true
    exit 1
  fi
done
grep '^NETLIBS' g10/Makefile || true
grep '^LDFLAGS' g10/Makefile || true
eq "$(grep '^LDFLAGS' g10/Makefile | tr ' ' '\n' | grep '^-L' | grep -v -c -E "^-L$K/(z|bz)/lib\$" || true)" "0" \
  "-L options of g10/Makefile that are not the archive-only directories"
# The arithmetic: no assembler file is linked into mpi/, and the compile of
# mpi/ gets -DNO_ASM.
grep 'Assembler modules disabled on request' mpi/asm-syntax.h > /dev/null ||
  { echo "FAIL: mpi/asm-syntax.h does not say that the assembler modules are off:"; cat mpi/asm-syntax.h; exit 1; }
eq "$(ls mpi | grep -c '[.]S$' || true)" "0" "assembler files linked into mpi/"
grep '^MPI_EXTRA_ASM_OBJS = *$' mpi/Makefile > /dev/null ||
  { echo "FAIL: MPI_EXTRA_ASM_OBJS of mpi/Makefile is not empty:"; grep '^MPI_EXTRA_ASM_OBJS' mpi/Makefile || true; exit 1; }
"$MAKE" -n -C mpi mpih-div.o > "$T/mpih-div.cmd" 2>&1 ||
  { cat "$T/mpih-div.cmd"; echo "FAIL: make -n -C mpi mpih-div.o"; exit 1; }
cat "$T/mpih-div.cmd"
grep -e '-DNO_ASM' "$T/mpih-div.cmd" > /dev/null ||
  { echo "FAIL: the compile of mpi/mpih-div.c would not get -DNO_ASM"; exit 1; }
# What longlong.h makes of the division with and without it. With NO_ASM
# the C macro __udiv_qrnnd_c is used and the name __udiv_qrnnd does not
# appear; a call of __udiv_qrnnd would be an unsatisfied symbol at the link
# of gpg, an hour from here.
cd mpi
"$CC" -E -DHAVE_CONFIG_H -I. -I.. -I../include -DNO_ASM mpih-div.c > "$T/mpih-div.i" 2> "$T/mpih-div.err" ||
  { cat "$T/mpih-div.err"; echo "FAIL: the preprocessor on mpi/mpih-div.c"; exit 1; }
eq "$(grep -c '__udiv_qrnnd' "$T/mpih-div.i" || true)" "0" "lines of the preprocessed mpih-div.c that name __udiv_qrnnd, with -DNO_ASM"
"$CC" -E -DHAVE_CONFIG_H -I. -I.. -I../include mpih-div.c > "$T/mpih-div.i" 2> "$T/mpih-div.err" ||
  { cat "$T/mpih-div.err"; echo "FAIL: the preprocessor on mpi/mpih-div.c without -DNO_ASM"; exit 1; }
echo "note: without -DNO_ASM the preprocessed mpih-div.c names __udiv_qrnnd on $(grep -c '__udiv_qrnnd' "$T/mpih-div.i" || true) lines (0 would mean the flag is not needed with this compiler)"
cd "$SRC"
# HAVE_BROKEN_MLOCK makes util/secmem.c lock the whole data segment with
# plock() and never call mlock(). The probe ran configure's test before.
BROKEN=no
if grep '^#define HAVE_BROKEN_MLOCK 1$' config.h > /dev/null; then
  BROKEN=yes
fi
echo "note: HAVE_BROKEN_MLOCK in config.h: $BROKEN; $(grep '^probe: the mlock test of configure' "$T/probe.txt" || true)"

# The four directories gpg and gpgv are made of, in the order of the
# top-level SUBDIRS. intl, zlib, tools, keyserver, po, doc and checks are
# left out.
echo "== make: $(date)"
cp /dev/null make.out
for d in util mpi cipher g10; do
  echo "== make -C $d: $(date)"
  "$MAKE" -j1 -C "$d" >> make.out 2>&1 || { tail -n 40 make.out; echo "FAIL: make -C $d"; exit 1; }
done
echo "== make done: $(date)"
grep 'warning:' make.out || true
echo "warnings in make.out: $(grep -c 'warning:' make.out || true)"
# A function called without a declaration that takes or returns 64 bits is
# a wrong call on this machine (lseek, ftruncate and fseeko are used here
# with a 64-bit off_t).
sh /sd/xfer/tools/make-implicit.sh make.out ||
  { echo "FAIL: tools/make-implicit.sh found a call without a declaration that is wrong on 32-bit PA-RISC"; exit 1; }
for f in g10/gpg g10/gpgv; do
  if [ ! -x "$f" ]; then
    echo "FAIL: make did not build $f"
    exit 1
  fi
done
# What the programs hold. nm reads the symbols if it lists the ones that
# have to be there. Not there: the assembler division, the gatherers that
# were not chosen, anything that starts a program, the resolver, host
# lookups and iconv.
for b in gpg gpgv; do
  /usr/ccs/bin/nm "g10/$b" > "$T/nm.txt" 2> "$T/nm.err" ||
    { cat "$T/nm.err"; echo "FAIL: nm of g10/$b"; exit 1; }
  "$PERL" -ne 'print "$_\n" for grep { length } split /[\s|]+/' "$T/nm.txt" > "$T/syms.txt"
  for s in main deflate inflate; do
    if [ "$(grep -c "^$s\$" "$T/syms.txt" || true)" -lt 1 ]; then
      echo "FAIL: nm does not list $s in g10/$b, so it proves nothing about the symbols that must not be there"
      exit 1
    fi
  done
  grep -E '^(__udiv_qrnnd|rndunix_gather_random|rndlinux_gather_random|fork|vfork|execl|execlp|execv|execvp|system|popen|res_query|__res_query|res_search|dn_expand|__dn_expand|gethostbyname|getaddrinfo|iconv|iconv_open)$' "$T/syms.txt" || true
  eq "$(grep -c -E '^(__udiv_qrnnd|rndunix_gather_random|rndlinux_gather_random|fork|vfork|execl|execlp|execv|execvp|system|popen|res_query|__res_query|res_search|dn_expand|__dn_expand|gethostbyname|getaddrinfo|iconv|iconv_open)$' "$T/syms.txt" || true)" "0" \
    "symbols of g10/$b, listed above, for assembler arithmetic, other gatherers, starting programs, DNS and iconv"
done
# gpg holds the EGD gatherer; gpgv has stubs in place of cipher/random.c.
/usr/ccs/bin/nm g10/gpg 2> /dev/null | "$PERL" -ne 'print "$_\n" for grep { length } split /[\s|]+/' > "$T/syms.txt"
for s in rndegd_gather_random rndegd_connect_socket; do
  if [ "$(grep -c "^$s\$" "$T/syms.txt" || true)" -lt 1 ]; then
    echo "FAIL: g10/gpg does not hold $s"
    exit 1
  fi
done
if [ "$HAVEBZ" = yes ]; then
  if [ "$(grep -c '^BZ2_bzCompressInit$' "$T/syms.txt" || true)" -lt 1 ]; then
    echo "FAIL: g10/gpg does not hold BZ2_bzCompressInit"
    exit 1
  fi
fi
# The libraries they load are in /usr/lib (the libc; libz and libbz2 came
# from their archives).
for b in gpg gpgv; do
  /usr/ccs/bin/odump -sllibloadlist "g10/$b" | grep -E '^ +[1-9][0-9]* ' > "$T/loadlist.txt" || true
  cat "$T/loadlist.txt"
  if [ ! -s "$T/loadlist.txt" ]; then
    echo "FAIL: odump lists no library for g10/$b"
    exit 1
  fi
  eq "$(grep -v -c -E '[ 	]/usr/lib/[^/ 	]+$' "$T/loadlist.txt" || true)" "0" "libraries in the load list of g10/$b from outside /usr/lib"
done

# Stage by hand. The programs are not stripped: the depot gates read
# their symbols.
mkdir -p "$P/bin" "$P/share/man/man1" "$P/share/doc/gnupg"
for b in gpg gpgv; do
  cp "g10/$b" "$P/bin/$b"
  chmod 755 "$P/bin/$b"
  cp "$T/$b.1" "$P/share/man/man1/$b.1"
  chmod 644 "$P/share/man/man1/$b.1"
done
for f in COPYING README NEWS; do
  cp "$f" "$P/share/doc/gnupg/$f"
  chmod 644 "$P/share/doc/gnupg/$f"
done
echo "GnuPG $VER for HP-UX 11.11 (PA-RISC, 32-bit)" > "$P/share/doc/gnupg/README.hpux"
cat >> "$P/share/doc/gnupg/README.hpux" << 'EOF'

In the depot
  /opt/gnupg/bin/gpg          OpenPGP: sign, verify, encrypt, decrypt, keys
  /opt/gnupg/bin/gpgv         verifies signatures against a keyring of
                              trusted keys (~/.gnupg/trustedkeys.gpg)
  /opt/gnupg/share/man/man1   gpg.1 and gpgv.1
  /opt/gnupg/share/doc/gnupg  COPYING (GPL 3), README and NEWS of the
                              release, this file
  The depot's configure script links the two programs into /usr/local/bin
  and the two pages into /usr/local/man/man1. Neither program is setuid.

Why the 1.4 branch and not GnuPG 2
  GnuPG 2 is gpg, gpg-agent, dirmngr and a pinentry program on top of the
  libraries libgpg-error, libgcrypt, libassuan, libksba and npth, and its
  gpg cannot use a secret key without a running agent. GnuPG 1.4 is one
  program with its own arithmetic and ciphers and no daemon.
  The price: the README of this release calls 1.4 a legacy branch, kept
  for old messages made with PGP-2 keys and for "ancient pre-POSIX
  platforms which are not capable of building the modern GnuPG-2". It
  says the branch "will not see any updates except for severe security
  problems" and "Side-channel attacks and the like won't be fixed in
  this branch." This release is of 2018-06-11. Do not keep a secret key
  on this host that matters elsewhere; verifying signatures and
  decrypting files is what this depot is for.

What this gpg cannot do
  - Keys on elliptic curves (ECDSA, ECDH, EdDSA: nistp256, ed25519,
    cv25519 and the others). Its public-key algorithms are RSA, Elgamal
    and DSA; "gpg --version" prints the list. A signature made with a
    curve key cannot be checked here and nothing can be encrypted to one.
  - Messages in the AEAD (OCB) packet format that newer GnuPG 2 releases
    can write. 1.4 reads the CFB format with an integrity check (MDC) and
    the older one without. A key made by this gpg does not announce AEAD
    in its preferences.
  - No gpg-agent and no smartcards. Secret keys are in ~/.gnupg/secring.gpg;
    gpg 2.1 and later keeps its own in ~/.gnupg/private-keys-v1.d, so the
    two do not share secret keys by sharing a home directory.
  - No keyserver, no DNS lookups (PKA, CERT records), no photo viewer:
    the program cannot start another program ("no remote program
    execution supported") and opens no network connection. Keys come and
    go as files, with --import and --export.
  - Messages are in English only (no NLS), --edit-key has no line editing
    (no readline), and there is no iconv: user ids are shown in
    iso-8859-1 unless --display-charset names utf-8, iso-8859-2 or koi8-r.

Random numbers
  HP-UX 11.11 has no /dev/random. This gpg takes random bytes from prngd
  on the socket /var/run/egd-pool and from nowhere else (configured with
  --enable-static-rnd=egd --with-egd-socket=/var/run/egd-pool).
  - When prngd is not running, every command that needs a random byte
    ends with "can't connect to" and the socket name. Verifying a
    signature, decrypting, importing and listing keys and printing
    digests need none and work without prngd.
  - The first command that needs random bytes in a home directory takes
    up to 600 bytes (4,800 bits) from prngd and writes
    ~/.gnupg/random_seed at its end. Later commands start from that file
    and take little or nothing from prngd, except the next point.
  - Generating a key (--gen-key) takes 300 bytes and more from prngd at
    the strongest level and waits for them without a limit: "Please
    wait, entropy is being gathered". prngd 0.9.29 counts 4,096 bytes at
    most, and sshd on this host refuses logins while prngd is empty.
    Generate keys elsewhere and import them, or generate them when
    nobody else needs the host.

"WARNING: using insecure memory!"
  gpg keeps passphrases and secret keys in memory that it locks with
  mlock(), so that they are never written to swap. On HP-UX only root (or
  a group with the MLOCK privilege, see setprivgrp(1M)) may lock memory.
  Other users get this warning at every start; the program works, its
  secrets can reach the swap device. "no-secmem-warning" in
  ~/.gnupg/gpg.conf turns the warning off. The program is not installed
  setuid root, which is the other cure the README of the release names.

Other things to know
  - The arithmetic is the C code of the release (configured with
    --disable-asm), so RSA is slower than the assembler files for PA-RISC
    would make it.
  - A new ~/.gnupg is created without a gpg.conf, and the first run
    prints one line "can't open" /opt/gnupg/share/gnupg/options.skel: the
    template of the release names a keyserver and is not in the depot.
  - The lock files in ~/.gnupg have names longer than 14 characters and
    are made with link(): the home directory has to be on a file system
    with long file names.
  - Exit status: 0 when everything was fine, 1 when at least one
    signature was bad, other values for errors (2 after an error
    message).
EOF

# The staged tree is what the depot is to hold, and nothing in it is
# setuid or setgid.
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > "$T/staged.txt"
cat "$T/staged.txt"
eq "$(tr '\n' ' ' < "$T/staged.txt")" \
  "bin/gpg bin/gpgv share/doc/gnupg/COPYING share/doc/gnupg/NEWS share/doc/gnupg/README share/doc/gnupg/README.hpux share/man/man1/gpg.1 share/man/man1/gpgv.1 " \
  "the files of the staged tree"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the stage"
eq "$(find "$STAGE" -name '*.key' -print | wc -l | tr -d ' ')" "0" "files named *.key in the stage"

echo "== smoke test: $(date)"
cd "$T"
X="$P/bin/gpg"
V="$P/bin/gpgv"
# Every program below is started by run.pl: from the scratch directory,
# HOME and GNUPGHOME in the home directory of the test, TMPDIR in the
# scratch directory, standard input from /dev/null or from the file IN
# names, and an alarm. Every gpg gets --homedir, --batch and --no-tty.
# The options file of that home directory turns off what could look
# anything up (none of it can in this build, see the nm check), keeps the
# trust database out of it and has no-secmem-warning.
cat > "$H/gpg.conf" << 'EOF'
no-greeting
no-secmem-warning
no-auto-key-locate
keyserver-options no-auto-key-retrieve,no-honor-keyserver-url,no-honor-pka-record
verify-options no-pka-lookups
no-auto-check-trustdb
trust-model always
EOF
chmod 600 "$H/gpg.conf"
# judge <want> <got> <what>: want is a status, or "fail" for any status
# from 1 to 127 (a signal is 128 and more; 142 is the alarm of run.pl).
judge() {
  ok=no
  if [ "$1" = fail ]; then
    if [ "$2" != 0 ] && [ "$2" -lt 128 ]; then
      ok=yes
    fi
  elif [ "$2" = "$1" ]; then
    ok=yes
  fi
  if [ "$ok" != yes ]; then
    echo "SMOKE FAIL: $3: exit status $2, want $1 (142 is the time limit of run.pl)"
    echo "--- standard error:"
    cat err.txt
    echo "--- standard output, first lines:"
    head -n 20 out.txt
    exit 1
  fi
  echo "ok: $3 (exit $2)"
}
# gp <want> <what> <argument>...: one gpg run. gv: one gpgv run, with the
# keyring gpg imported the test key into.
IN=/dev/null
gp() {
  want=$1; what=$2; shift 2
  RUN_STDIN=$IN
  export RUN_STDIN
  IN=/dev/null
  rc=0
  "$PERL" "$R/gnupg-run.pl" 120 "$T" "$H" "$X" --homedir "$H" --batch --no-tty "$@" > out.txt 2> err.txt || rc=$?
  judge "$want" "$rc" "gpg: $what"
}
gv() {
  want=$1; what=$2; shift 2
  RUN_STDIN=/dev/null
  export RUN_STDIN
  rc=0
  "$PERL" "$R/gnupg-run.pl" 120 "$T" "$H" "$V" --homedir "$H" --keyring "$H/pubring.gpg" "$@" > out.txt 2> err.txt || rc=$?
  judge "$want" "$rc" "gpgv: $what"
}
for f in message.txt message.sig.asc clear.txt clear.txt.asc secret.txt secret.txt.asc testkey-pub.asc; do
  cp "$R/gnupg-$f" "$T/$f"
done

# 1. --version: the release, the home directory, and the lists. gpg folds
# a list after 60 characters; the folds are taken out before comparing.
gp 0 "--version" --version
cat out.txt
"$PERL" -e 'local $/; $_ = <STDIN>; s/,[ \t]*\n[ \t]+/, /g; s/[ \t]+/ /g; s/ +$//mg; print' < out.txt > version.txt
eq "$(sed -n 1p version.txt)" "gpg (GnuPG) $VER" "the first line of gpg --version"
hasline version.txt "Home: $H" "the home directory in gpg --version"
hasline version.txt "Pubkey: RSA, RSA-E, RSA-S, ELG-E, DSA" "the public-key algorithms"
hasline version.txt "Cipher: IDEA, 3DES, CAST5, BLOWFISH, AES, AES192, AES256, TWOFISH, CAMELLIA128, CAMELLIA192, CAMELLIA256" "the ciphers"
hasline version.txt "Hash: MD5, SHA1, RIPEMD160, SHA256, SHA384, SHA512, SHA224" "the digests"
hasline version.txt "$WANTCOMP" "the compression algorithms"
rc=0
RUN_STDIN=/dev/null
export RUN_STDIN
"$PERL" "$R/gnupg-run.pl" 120 "$T" "$H" "$V" --homedir "$H" --version > out.txt 2> err.txt || rc=$?
judge 0 "$rc" "gpgv: --version"
eq "$(sed -n 1p out.txt)" "gpgv (GnuPG) $VER" "the first line of gpgv --version"

# 2. The staged manual pages, as man(1) would format them.
mancheck "$P/share/man/man1/gpg.1" "SEE ALSO" 'gpg - OpenPGP encryption and signing tool' "${BQ}~/.gnupg${SQ}"
mancheck "$P/share/man/man1/gpgv.1" "SEE ALSO" 'gpgv - Verify OpenPGP signatures' "${BQ}trustedkeys.gpg${SQ}"

# 3. Digests of a known text and of a file of 100,000 bytes, against the
# values that sha1sum, sha256sum and sha512sum of coreutils and, for
# RIPEMD-160, python's hashlib gave on the workstation (2026-12-25).
# --with-colons prints name, number of the algorithm and the digest in
# capitals (g10/gpg.c, print_hashline).
BIG=a-binary-file-of-100000-bytes.bin
"$PERL" -e 'binmode STDOUT; my $s = ""; for my $i (0 .. 99999) { $s .= chr(($i * 7 + ($i >> 8)) & 255) } print $s' > "$BIG"
eq "$(cksum < "$BIG" | awk '{ print $1, $2 }')" "27392304 100000" "cksum and size of the file of 100,000 bytes"
md() {
  gp 0 "--print-md $1 $3" --with-colons --print-md "$1" "$3"
  eq "$(cat out.txt)" "$3:$2:$4:" "the $1 digest of $3"
}
md SHA1 2 message.txt BE417768B5C3C5C1D9BCB2E7C119196DD76B5570
md RIPEMD160 3 message.txt EE061F0400729D0095695DA9E2C95168326610FF
md SHA256 8 message.txt C03905FCDAB297513A620EC81ED46CA44DDB62D41CBBD83EB4A5A3592BE26A69
md SHA512 10 message.txt A12AC6BDD854AC30C5CC5B576E1EE2C060C0D8C2BEC8797423D7119AA2B962F7F30CE2E39879CBFF0109C8F0A3FD9389A369DAAE45DF7D7B286D7D98272DC5B1
md SHA1 2 "$BIG" 557878B8118E7A9BDC75BCFC419F9B082CE073E6
md RIPEMD160 3 "$BIG" B93484DCC4F23D67D6A61B6EA4FE9C99DAF09C76
md SHA256 8 "$BIG" 55AF394C980C7A7FB68AA904C4AFDD93D76E5F826487105FC06F92A25BAB8CBE
md SHA512 10 "$BIG" 5C917CB5CB57ECAD27BDD6BF4C102CCBBD4B07807A73850068774E4ABE25A3E1EFC88656D51292A7C22A85B88EA703CEE4838DF4A07DD5E68B26F240F7090D4B
# The warning about memory that cannot be locked. Every run so far read
# no-secmem-warning from gpg.conf and printed none.
hasnot err.txt 'insecure memory' "the warning that no-secmem-warning turns off"
# One run without the options file. The recipe runs as root, and root may
# lock memory: when the probe locked a mapping of the same size and
# configure did not choose plock(), util/secmem.c has no reason for the
# warning. In the other cases the count is printed and not judged.
gp 0 "--no-options --print-md SHA1 (no no-secmem-warning)" --no-options --print-md SHA1 message.txt
cat err.txt
n=$(grep -c 'using insecure memory' err.txt || true)
echo "lines of the insecure-memory warning without no-secmem-warning: $n (the probe's mlock: $MLOCK; HAVE_BROKEN_MLOCK: $BROKEN)"
if [ "$MLOCK" = works ] && [ "$BROKEN" = no ]; then
  eq "$n" "0" "lines of the insecure-memory warning for root, whose mlock works"
fi

# 4. The public key: import, then the listing with its fingerprint.
gp 0 "--import of the test key" --status-fd 1 --import testkey-pub.asc
cat out.txt
cat err.txt
hasline out.txt "[GNUPG:] IMPORT_OK 1 $FPR" "the status line of the import"
hasnot err.txt 'insecure memory' "the warning that no-secmem-warning turns off"
gp 0 "--list-keys --fingerprint --with-colons" --with-colons --fingerprint --list-keys
cat out.txt
has out.txt "^pub:[^:]*:2048:1:$KEYID:" "the pub line of the listing (RSA, 2048 bits, the key id)"
has out.txt "^fpr:.*:$FPR:\$" "the fingerprint in the listing"
has out.txt "$WHO" "the user id in the listing"

# 5. Signatures. Good ones: status 0 and the lines GOODSIG and VALIDSIG
# (g10/mainproc.c: fingerprint, date, time, expiry, version 4, a reserved
# 0, RSA 1, SHA256 8, class, fingerprint of the primary key). One byte
# changed: BADSIG and status 1, "at least a signature was bad" in the
# words of gpg.1 and gpgv.1.
"$PERL" -pe 's/quick/quack/' message.txt > message-with-one-byte-changed.txt
"$PERL" -pe 's/the last line/the lost line/' clear.txt.asc > clear-with-one-byte-changed.asc
eq "$(cmp -l message.txt message-with-one-byte-changed.txt | wc -l | tr -d ' ')" "1" "bytes changed in the copy of message.txt"
eq "$(cmp -l clear.txt.asc clear-with-one-byte-changed.asc | wc -l | tr -d ' ')" "1" "bytes changed in the copy of clear.txt.asc"
gp 0 "--verify of the detached signature" --status-fd 1 --verify message.sig.asc message.txt
cat out.txt
hasline out.txt "[GNUPG:] GOODSIG $KEYID $WHO" "GOODSIG of the detached signature"
hasline out.txt "[GNUPG:] VALIDSIG $FPR 2026-01-01 1767225660 0 4 0 1 8 00 $FPR" "VALIDSIG of the detached signature"
gp 0 "--verify of the clear-signed text" --status-fd 1 --verify clear.txt.asc
cat out.txt
hasline out.txt "[GNUPG:] GOODSIG $KEYID $WHO" "GOODSIG of the clear-signed text"
hasline out.txt "[GNUPG:] VALIDSIG $FPR 2026-01-01 1767225660 0 4 0 1 8 01 $FPR" "VALIDSIG of the clear-signed text"
gp 1 "--verify of the detached signature over a changed text" --status-fd 1 --verify message.sig.asc message-with-one-byte-changed.txt
cat out.txt
hasline out.txt "[GNUPG:] BADSIG $KEYID $WHO" "BADSIG for the changed text"
hasnot out.txt 'GOODSIG' "a good signature over a changed text"
hasnot out.txt 'VALIDSIG' "a valid signature over a changed text"
gp 1 "--verify of the changed clear-signed text" --status-fd 1 --verify clear-with-one-byte-changed.asc
hasline out.txt "[GNUPG:] BADSIG $KEYID $WHO" "BADSIG for the changed clear-signed text"
hasnot out.txt 'GOODSIG' "a good signature over a changed clear-signed text"
# gpgv, the same four.
gv 0 "the detached signature" --status-fd 1 message.sig.asc message.txt
cat out.txt
hasline out.txt "[GNUPG:] GOODSIG $KEYID $WHO" "gpgv: GOODSIG of the detached signature"
hasline out.txt "[GNUPG:] VALIDSIG $FPR 2026-01-01 1767225660 0 4 0 1 8 00 $FPR" "gpgv: VALIDSIG of the detached signature"
gv 0 "the clear-signed text" --status-fd 1 clear.txt.asc
hasline out.txt "[GNUPG:] GOODSIG $KEYID $WHO" "gpgv: GOODSIG of the clear-signed text"
hasline out.txt "[GNUPG:] VALIDSIG $FPR 2026-01-01 1767225660 0 4 0 1 8 01 $FPR" "gpgv: VALIDSIG of the clear-signed text"
gv 1 "the detached signature over a changed text" --status-fd 1 message.sig.asc message-with-one-byte-changed.txt
hasline out.txt "[GNUPG:] BADSIG $KEYID $WHO" "gpgv: BADSIG for the changed text"
hasnot out.txt 'GOODSIG' "gpgv: a good signature over a changed text"
gv 1 "the changed clear-signed text" --status-fd 1 clear-with-one-byte-changed.asc
hasline out.txt "[GNUPG:] BADSIG $KEYID $WHO" "gpgv: BADSIG for the changed clear-signed text"
hasnot out.txt 'GOODSIG' "gpgv: a good signature over a changed clear-signed text"

# 6. The file encrypted on the workstation with AES256 and the passphrase
# "test" (S2K iterated and salted, SHA256; an MDC; zlib inside). The
# passphrase is read from standard input, the plaintext goes to standard
# output and has to be the 71 bytes that were encrypted. With another
# passphrase: no plaintext, DECRYPTION_FAILED and a status that is not 0.
echo test > pass.txt
echo wrong > wrongpass.txt
IN="$T/pass.txt"
gp 0 "--decrypt of secret.txt.asc" --passphrase-fd 0 --status-fd 2 --decrypt secret.txt.asc
cat err.txt
cmp out.txt secret.txt || { echo "SMOKE FAIL: the decrypted text is not secret.txt"; exit 1; }
hasline err.txt "[GNUPG:] DECRYPTION_OKAY" "the status of the decryption"
hasline err.txt "[GNUPG:] GOODMDC" "the integrity check of the decryption"
IN="$T/wrongpass.txt"
gp fail "--decrypt with a wrong passphrase" --passphrase-fd 0 --status-fd 2 --decrypt secret.txt.asc
hasline err.txt "[GNUPG:] DECRYPTION_FAILED" "the status of a decryption with a wrong passphrase"
hasnot err.txt 'DECRYPTION_OKAY' "a decryption with a wrong passphrase"
eq "$(grep -c 'symmetric test text' out.txt || true)" "0" "lines of the plaintext after a wrong passphrase"

# 7. Armor: the file of 100,000 bytes there and back, and the packets of
# the shipped signature (g10/parse-packet.c: RSA is 1, SHA256 is 8, a
# signature over a binary document has class 0x00).
gp 0 "--enarmor" --output "$T/a-binary-file-in-ascii-armor.asc" --enarmor "$BIG"
eq "$(sed -n 1p a-binary-file-in-ascii-armor.asc)" "-----BEGIN PGP ARMORED FILE-----" "the first line of the armored file"
gp 0 "--dearmor" --output "$T/a-binary-file-after-the-round-trip.bin" --dearmor a-binary-file-in-ascii-armor.asc
cmp "$BIG" a-binary-file-after-the-round-trip.bin ||
  { echo "SMOKE FAIL: --enarmor and --dearmor did not give the file back"; exit 1; }
gp 0 "--list-packets of the detached signature" --list-packets message.sig.asc
cat out.txt
has out.txt "^:signature packet: algo 1, keyid $KEYID" "the signature packet"
has out.txt 'version 4, created 1767225660, md5len 0, sigclass 0x00' "version, time and class of the signature packet"
has out.txt 'digest algo 8, begin of digest' "the digest algorithm of the signature packet"

# 8. The two runs that may draw random bytes (see the top). Nothing so far
# reached cipher/random.c: gpg writes random_seed at the end of every run
# that filled its pool, and there is none.
if [ -f "$H/random_seed" ]; then
  ls -la "$H"
  echo "SMOKE FAIL: a random_seed file exists before the first run that is to draw random bytes: one of the runs above drew some, and the count of such runs at the top of the recipe is wrong"
  exit 1
fi
# bits: the count of prngd, by the probe's request, which takes nothing.
bits() {
  rc=0
  "$PERL" "$R/gnupg-run.pl" 30 "$T" "$H" "$T/probe" egd > egd.txt 2>&1 || rc=$?
  if [ "$rc" != 0 ]; then
    cat egd.txt
    echo "SMOKE FAIL: prngd on /var/run/egd-pool did not answer the count request (exit $rc)"
    exit 1
  fi
  BITS=$("$PERL" -ne 'print "$1\n" if /^probe: prngd counts (\d+) bits$/' egd.txt)
  case "$BITS" in
    ''|*[!0-9]*)
      cat egd.txt
      echo "SMOKE FAIL: no count in the answer of the probe"
      exit 1
      ;;
  esac
}
bits
i=0
while [ "$BITS" -lt 8192 ]; do
  i=$((i + 1))
  if [ $i -gt 20 ]; then
    echo "SMOKE FAIL: prngd counts $BITS bits after ten minutes of waiting. R1 takes up to 4,800 and is not made below 8,192, so that a login (2,048) still gets its seed."
    exit 1
  fi
  echo "prngd counts $BITS bits; waiting for 8,192"
  sleep 30
  bits
done
echo "prngd counts $BITS bits before R1"
# R1. 16 bytes in base64 are 22 characters and "==".
gp 0 "R1: --gen-random --armor 0 16" --gen-random --armor 0 16
cat out.txt
cat err.txt
"$PERL" -e 'local $/; $_ = <STDIN>; exit(m{\A[A-Za-z0-9+/]{22}==\n\z} ? 0 : 1)' < out.txt ||
  { echo "SMOKE FAIL: --gen-random --armor 0 16 did not print 24 characters of base64 and a newline"; exit 1; }
bits
echo "prngd counts $BITS bits after R1"
if [ ! -f "$H/random_seed" ]; then
  ls -la "$H"
  echo "SMOKE FAIL: gpg wrote no random_seed after R1; every later run that needs random bytes would fill its pool from prngd again"
  exit 1
fi
eq "$(wc -c < "$H/random_seed" | tr -d ' ')" "600" "the size of random_seed (POOLSIZE of cipher/random.c)"
# R2. The pool comes from random_seed now. With bzip2 in the program the
# message is compressed with it, so that the archive that was linked in
# has packed and unpacked something.
ZALGO=zlib
if [ "$HAVEBZ" = yes ]; then
  ZALGO=bzip2
fi
IN="$T/pass.txt"
gp 0 "R2: --symmetric --cipher-algo AES256" --passphrase-fd 0 --cipher-algo AES256 --compress-algo "$ZALGO" \
  --armor --output "$T/encrypted-by-this-build.asc" --symmetric secret.txt
cat err.txt
bits
echo "prngd counts $BITS bits after R2"
eq "$(sed -n 1p encrypted-by-this-build.asc)" "-----BEGIN PGP MESSAGE-----" "the first line of the encrypted file"
# Decrypting needs no random bytes.
IN="$T/pass.txt"
gp 0 "--decrypt of the file of R2" --passphrase-fd 0 --status-fd 2 --decrypt encrypted-by-this-build.asc
cmp out.txt secret.txt || { echo "SMOKE FAIL: the text encrypted by R2 did not decrypt to secret.txt"; exit 1; }
hasline err.txt "[GNUPG:] DECRYPTION_OKAY" "the status of the decryption of R2's file"
hasline err.txt "[GNUPG:] GOODMDC" "the integrity check of R2's file"
# The packets of that file: AES256 is cipher 9, and the compressed packet
# inside says zlib (2) or bzip2 (3). Listing them decrypts once more.
ZNUM=2
if [ "$HAVEBZ" = yes ]; then
  ZNUM=3
fi
IN="$T/pass.txt"
gp 0 "--list-packets of the file of R2" --passphrase-fd 0 --list-packets encrypted-by-this-build.asc
cat out.txt
has out.txt '^:symkey enc packet: version 4, cipher 9,' "the cipher of R2's file"
has out.txt "^:compressed packet: algo=$ZNUM\$" "the compression of R2's file"

# 9. On a terminal: gpg --version in a tmux pane, by the function that ran
# the probe there before the compile. It has to end by itself with status
# 0, the terminal on all three of its descriptors, and not sit at a
# prompt.
pane gnupg "$X" --homedir "$H" --batch --version
eq "$(grep -c '^gnupg-exit-0$' screen.txt || true)" "1" "exit status of gpg --version in the tmux pane"
has screen.txt "^gpg (GnuPG) $VER" "the first line of gpg --version on the screen"

# What the runs left in the home directory, for the log, and then the
# cleanup by name. Anything else in these directories is a file the test
# did not expect a program to write.
ls -la "$H"
for f in gpg.conf pubring.gpg pubring.gpg~ secring.gpg trustdb.gpg random_seed \
    pubring.gpg.lock secring.gpg.lock trustdb.gpg.lock random_seed.lock; do
  rm -f "${H:?}/$f"
done
rmdir "$H" || { echo "SMOKE FAIL: the smoke test left files behind in $H:"; ls -la "$H"; exit 1; }
for f in gpg.1 gpgv.1; do
  rm -f "${M:?}/$f"
done
rmdir "$M" || { echo "SMOKE FAIL: yat2m left files behind in $M:"; ls -la "$M"; exit 1; }
for f in probe probe.out probe.txt yat2m yat2m.out gpg.1 gpgv.1 man.err man.txt c99fmt.txt \
    mpih-div.cmd mpih-div.i mpih-div.err nm.txt nm.err syms.txt loadlist.txt staged.txt \
    out.txt err.txt version.txt egd.txt \
    message.txt message.sig.asc clear.txt clear.txt.asc secret.txt secret.txt.asc testkey-pub.asc \
    message-with-one-byte-changed.txt clear-with-one-byte-changed.asc pass.txt wrongpass.txt \
    a-binary-file-of-100000-bytes.bin a-binary-file-in-ascii-armor.asc a-binary-file-after-the-round-trip.bin \
    encrypted-by-this-build.asc screen.txt go.sh tmux.sock; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
rmdir "$T" || { echo "SMOKE FAIL: the smoke test left files behind:"; ls -la "$T"; exit 1; }

# The gates. No program in the depot may load a library from outside
# /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# 64-bit file offsets: no 32-bit pread or pwrite. No libc iconv.
sh /sd/xfer/tools/depot-pread.sh "$P" || { echo "FAIL: depot-pread.sh"; exit 1; }
sh /sd/xfer/tools/depot-iconv.sh "$P" || { echo "FAIL: depot-iconv.sh"; exit 1; }
# printf formats of C99. gpg is not linked with tools/hpuxc99.c, so a
# program of the depot that holds such a format and calls the libc's
# printf stops the recipe, as in recipes/fping. The sources of GnuPG were
# searched before the build (one line, a comment); the objects the link
# took from libz.a and libbz2.a were not. The tool reads the output of
# strings -a, which can find three bytes like "%zu" in a cipher table by
# chance: a report of that kind is read once, with depot-printf.sh -t over
# the object directories, and then written in here as a named exception.
rc=0
sh /sd/xfer/tools/depot-printf.sh "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: depot-printf.sh: exit $rc (1: the lines above are C99 formats in a program that calls the libc printf; 2: the tool looked at nothing)"
  exit 1
fi

cp /sd/xfer/recipes/gnupg.psf "$PSF"
for cs in gnupg.configure gnupg.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gnupg-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
cp /build/depots/gnupg-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gnupg-build.status
trap - EXIT

#!/usr/bin/sh
# Mutt 2.5.0 for HP-UX 11.11 (PA-RISC, 32-bit), built with GCC 9.5.0.
#
# On the build host this file is /sd/xfer/recipes/build-mutt.sh. Beside it:
#   mutt.psf mutt.configure mutt.unconfigure
#   mutt-hpux.patch mutt-probe.c mutt-run.pl mutt-relay.pl mutt-sendmail.pl
# The archive is /sd/xfer/src/mutt-2.5.0.tar.gz, and /sd/xfer/tools holds
#   hpuxc99.sh hpuxc99.c hpuxc99-iconv.c hpuxc99.h hpuxc99-test.c
#   man-hpux.pl man-body.pl man-scan.pl egd-level.pl make-implicit.sh
#   depot-deps.sh depot-printf.sh depot-pread.sh depot-iconv.sh
# It runs as root from the queue, under HP's sh, with its output in a log.
#
# Source: http://ftp.mutt.org/pub/mutt/mutt-2.5.0.tar.gz (the project has
# no https download and publishes no checksum file). The archive was
# checked on the workstation against its detached OpenPGP signature
# mutt-2.5.0.tar.gz.asc: a good signature of 2026-12-19 by the release key
# 8975 A9B3 3AA3 7910 385C 5308 ADEF 7684 8031 6BDA (Kevin J. McCarthy),
# the key the project's download page names. The sha256 below is of that
# archive.
#
# What is built
#   mutt with IMAP, POP and SMTP over OpenSSL 3.5.10, wide ncurses 6.6 and
#   GNU libiconv 1.19, all three linked in from their static archives, the
#   sidebar, and the classic PGP and S/MIME code (external gpg/openssl
#   commands). The programs load libraries of /usr/lib and nothing else.
#   Left out, because each needs a library this collection does not have
#   as a static archive, or a service the host does not run: SASL and
#   GSSAPI, zlib (IMAP COMPRESS), IDN, GPGME, autocrypt (sqlite), the
#   header cache, message catalogues, compressed folders, inotify. What
#   that costs is in README.hpux, which this file writes.
#
# What an HP-UX 11.11 build needs, and where it is done
#   - printf: Mutt takes a C99 snprintf() for granted (buffer.c and
#     safe_asprintf.c grow a buffer by its return value; there is no
#     configure test). Every compile has the printf names of
#     tools/hpuxc99.h forced in. The iconv name of that header is left
#     out: GNU libiconv is linked, because Mutt (and its configure test)
#     calls iconv(cd, 0, 0, &ob, &obl), on which the libc's iconv faults.
#   - strtoll(), strtoull(): not in the libc. hpux.patch maps them to
#     strtoimax() and strtoumax() of <inttypes.h> in lib.c.
#   - _SC_HOST_NAME_MAX: hpux.patch guards it in getdomain.c.
#   - --with-libiconv-prefix: the configure of the release tests "if test
#     $gl_cv_elf; then" (m4/lib-prefix.m4), which is true for "no" too, and
#     on a host without ELF it then turns down every library it finds for
#     its fifth byte. The option did nothing, and the third run (queue job
#     306) linked the iconv of the libc: this recipe's search for
#     libiconv_open in the program stopped it. hpux.patch corrects the
#     line in configure.
#   - open: with _FILE_OFFSET_BITS=64 (configure's AC_SYS_LARGEFILE) the
#     <fcntl.h> of 11.11 has "#define open __open64", and struct mx_ops of
#     mutt.h has a member named open. mbox.c, mh.c and mx.c read <fcntl.h>
#     after mutt.h and did not compile (the second run, queue job 304,
#     ended there). hpux.patch reads <fcntl.h> in mutt.h, in front of the
#     structure.
#   - SIGTERM and SIGHUP: the kill of HP's sh sends SIGCONT behind each of
#     them (perl's kill does not). mutt restored the terminal,
#     printed "Caught signal 15...  Exiting." and was then drawn again by
#     its SIGCONT handler, which left the terminal in raw mode (the fifth
#     run, queue job 309, stopped there). hpux.patch keeps SIGCONT blocked
#     in exit_handler().
#   - name lookups: hpux.patch makes mutt_socket.c ask getaddrinfo() with
#     AI_NUMERICHOST first, so a host given as an address reaches no name
#     service. The other lookup is at start: without "hostname" in the
#     configuration, init.c asks getaddrinfo() for the canonical name of
#     the node. Every run of the test has "set hostname" on the first line
#     of its configuration, and "mutt -v" ends before that code.
#   - <stdint.h>: included without a test by charset.c, headers.c,
#     history.c and rfc2047.c. HP's headers have none; GCC 9.5 may bring
#     its own. This file tries it and writes a stand-in that includes
#     <inttypes.h> only when the compiler has none.
#   - <sys/select.h>: HP has none; a stand-in as in recipes/tig.
#   - strtok_r() is declared by <string.h> only under _REENTRANT.
#   - conststrings.c: the Makefile fills it with "gcc -v" and the
#     configure line, both full of /build paths, and "mutt -v" prints
#     them. This file writes it itself, with the same txt2c the Makefile
#     uses: three lines of "gcc -v" and the options with the build's
#     directories shortened.
#   - "make install" is not run: its hook gives mutt_dotlock the group
#     mail and mode 2755. The files are copied by name. mutt_dotlock is
#     staged mode 755 without a setgid bit; README.hpux says what follows.
#   - the system Muttrc and mime.types are staged in /opt/mutt/share/mutt,
#     the second place Mutt looks, so that /opt/mutt/etc belongs to the
#     administrator and a reinstall replaces nothing of his.
#   - flea and muttbug (five lines that print the address of the bug
#     tracker) are not shipped. smime_keys gets /opt/perl/bin/perl and
#     /opt/openssl/bin/openssl written into it.
#   - the documentation is not rebuilt (--disable-doc: no xsltproc, lynx or
#     w3m is started, and nothing is fetched). The manual pages and
#     manual.html of the archive are shipped; the archive has no
#     manual.txt.
#
# The package's own "make check" is not run: it is check_sec.sh (grep over
# the sources), shellcheck, a tab check and xmllint. It tests no program.
#
# The smoke test (after the build, before packaging) is described at its
# head below. It talks to 127.0.0.1 only, looks up no name, starts no
# /usr/sbin/sendmail, and starts OpenSSL's random generator four times.
set -e
VER=2.5.0
RELDATE=2026-12-19
TARSUM=79f6570357a8b9c85360e60c7729e7df271916781a4f3eb53b01b644dc4faa09
TARCK="389060118 5566058"
TARBALL=/sd/xfer/src/mutt-${VER}.tar.gz
SRC=/build/src/mutt-${VER}
STAGE=/build/pkg/mutt-${VER}
DEPOT=/build/depots/mutt-${VER}
PSF=/build/src/mutt.psf
PREFIX=/opt/mutt
P="$STAGE$PREFIX"
T=/build/tmp/mutt-smoke-check.$$
H="$T/home"
K=/build/src/mutt-compat
C99=/build/src/mutt-hpuxc99
R=/sd/xfer/recipes
RUN=$R/mutt-run.pl
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
PERL=/opt/perl/bin/perl
GAWK=/opt/gawk/bin/gawk
GTAR=/build/tools/gtar
[ -x "$GTAR" ] || GTAR=/opt/gtar/bin/tar
SSL=/build/pkg/openssl-3.5.10/opt/openssl
[ -f "$SSL/lib/pa1.1/libcrypto.a" ] || SSL=/opt/openssl
OSSL=/opt/openssl/bin/openssl
OSSLLIB=/opt/openssl/lib/pa1.1
if [ ! -x "$OSSL" ]; then
  OSSL=/build/pkg/openssl-3.5.10/opt/openssl/bin/openssl
  OSSLLIB=/build/pkg/openssl-3.5.10/opt/openssl/lib/pa1.1
fi
NC=/build/pkg/ncurses-6.6/opt/ncurses
[ -f "$NC/lib/libncursesw.a" ] || NC=/opt/ncurses
# The terminal descriptions the panes of the test use.
TI="$NC/share/terminfo"
[ -f "$TI/v/vt100" ] || TI=/opt/ncurses/share/terminfo
ICONV=/build/pkg/libiconv-1.19.1/opt/libiconv
[ -f "$ICONV/lib/libiconv.a" ] || ICONV=/opt/libiconv
STUNNEL=/build/pkg/stunnel-5.83/opt/stunnel/bin/stunnel
[ -x "$STUNNEL" ] || STUNNEL=/opt/stunnel/bin/stunnel
# The screen checks run in panes of a tmux server of the recipe's own,
# whose socket is in the scratch directory.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux

# The processes the test keeps running behind its checks: the stand-in
# relay (BGR), the stunnel in front of it (BGS) and the tmux server
# (TMUXUP). Each is stopped by its own process id or through its own
# socket, on every way out.
BGR=
BGS=
TMUXUP=
stopall() {
  if [ -n "$TMUXUP" ]; then
    "$TM" -S "$T/tmux.sock" kill-server > /dev/null 2>&1 || true
  fi
  for p in $BGS $BGR; do
    kill "$p" 2> /dev/null || true
  done
  for p in $BGS $BGR; do
    n=0
    while kill -0 "$p" 2> /dev/null && [ $n -lt 10 ]; do
      sleep 1
      n=$((n + 1))
    done
    if kill -0 "$p" 2> /dev/null; then
      kill -9 "$p" 2> /dev/null || true
      echo "stopall: process $p did not end after TERM and got KILL"
    fi
  done
  rm -f "${T:?}/key.txt"
}
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/mutt-build.status; stopall || true' EXIT
# A signal ends the recipe through the same trap.
trap 'exit 143' HUP INT TERM

if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  echo "REFUSE: no /wrk/pa20_32-4.6.1/lib (a link to /usr/local/pa20_32/lib) for the assembler of GCC 9.5"
  exit 1
fi
if ! /sbin/mount | grep '^/sd/out ' > /dev/null; then
  echo "REFUSE: /sd/out is not mounted (the other recipes: mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out)"
  exit 1
fi
umask 022
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset COLUMNS LINES TMUX TMUX_PANE || true
unset CONFIG_SITE CONFIG_SHELL MAKEFLAGS MFLAGS MAKELEVEL || true

# Everything this file needs is asked for here, before the first minute of
# compiling.
for f in "$TARBALL" "$RUN" $R/mutt-relay.pl $R/mutt-sendmail.pl $R/mutt-probe.c \
    $R/mutt-hpux.patch $R/mutt.psf $R/mutt.configure $R/mutt.unconfigure \
    /sd/xfer/tools/hpuxc99.sh /sd/xfer/tools/hpuxc99.c /sd/xfer/tools/hpuxc99-iconv.c \
    /sd/xfer/tools/hpuxc99.h /sd/xfer/tools/hpuxc99-test.c \
    /sd/xfer/tools/man-hpux.pl /sd/xfer/tools/man-body.pl /sd/xfer/tools/man-scan.pl \
    /sd/xfer/tools/egd-level.pl /sd/xfer/tools/make-implicit.sh \
    /sd/xfer/tools/depot-deps.sh /sd/xfer/tools/depot-printf.sh \
    /sd/xfer/tools/depot-pread.sh /sd/xfer/tools/depot-iconv.sh \
    /sd/xfer/tools/depot-buildpaths.pl \
    "$SSL/lib/pa1.1/libssl.a" "$SSL/lib/pa1.1/libcrypto.a" \
    "$SSL/include/openssl/ssl.h" "$SSL/include/openssl/opensslv.h" \
    "$NC/lib/libncursesw.a" "$NC/include/curses.h" "$TI/v/vt100" \
    "$ICONV/lib/libiconv.a" "$ICONV/include/iconv.h"; do
  if [ ! -f "$f" ]; then
    echo "REFUSE: no file $f"
    exit 1
  fi
done
for f in "$CC" "$MAKE" "$PERL" "$GAWK" "$GTAR" "$OSSL" "$STUNNEL" "$TM" \
    /usr/contrib/bin/gzip /usr/bin/patch /usr/bin/env /usr/bin/id /usr/bin/sh \
    /usr/bin/sleep /usr/ccs/bin/nm /usr/ccs/bin/odump \
    /usr/sbin/swpackage /usr/sbin/swlist; do
  if [ ! -x "$f" ]; then
    echo "REFUSE: no program $f"
    exit 1
  fi
done
for c in tbl neqn nroff col netstat cksum awk sed find sort cmp wc tr head tail \
    ls chmod grep date ar cut cat cp mv ln mkdir rmdir kill; do
  if ! type "$c" > /dev/null 2>&1; then
    echo "REFUSE: no command $c on PATH ($PATH)"
    exit 1
  fi
done
for f in "$RUN" $R/mutt-relay.pl $R/mutt-sendmail.pl; do
  "$PERL" -c "$f" > /dev/null 2>&1 || { echo "REFUSE: perl -c $f fails"; exit 1; }
done
"$PERL" -MDigest::SHA -MIO::Socket::INET -MIO::Select -MPOSIX -e 1 ||
  { echo "REFUSE: $PERL lacks Digest::SHA, IO::Socket::INET, IO::Select or POSIX"; exit 1; }
if [ "$(/usr/bin/id -u)" != 0 ]; then
  echo "REFUSE: not root (swpackage and the file modes of the depot need it)"
  exit 1
fi
"$PERL" -e 'exit(-S $ARGV[0] ? 0 : 1)' /var/run/egd-pool ||
  { echo "REFUSE: no socket /var/run/egd-pool (prngd): OpenSSL would find no random bytes"; exit 1; }
# The staged mutt has /opt/mutt compiled in. Every run of the test has -n
# (no system Muttrc), names its mailcap path and its dotlock program, and
# the test checks the result of a mime.types lookup, so a file of an
# installed depot in one of these places could change what a staged
# program does.
for f in "$PREFIX/etc/Muttrc-${VER}" "$PREFIX/etc/Muttrc" "$PREFIX/share/mutt/Muttrc-${VER}" \
    "$PREFIX/share/mutt/Muttrc" "$PREFIX/etc/mime.types" "$PREFIX/share/mutt/mime.types" \
    "$PREFIX/etc/mailcap" "$PREFIX/share/mutt/mailcap"; do
  if [ -f "$f" ] || [ -h "$f" ]; then
    echo "REFUSE: $f exists. Remove the installed mutt depot first (swremove mutt)."
    exit 1
  fi
done
if [ -d "$T" ]; then
  echo "REFUSE: $T exists already"
  exit 1
fi

# ---------------------------------------------------------------------
# Helper functions.
eq() {
  if [ "$1" != "$2" ]; then
    echo "FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
has() {
  if ! grep -e "$2" "$1" > /dev/null; then
    echo "FAIL: $3: no line with [$2] in $1"
    cat "$1"
    exit 1
  fi
}
hasnot() {
  if grep -e "$2" "$1" > /dev/null; then
    echo "FAIL: $3: a line with [$2] in $1"
    cat "$1"
    exit 1
  fi
}
hasf() {
  if ! grep -F -e "$2" "$1" > /dev/null; then
    echo "FAIL: $3: no line with the text [$2] in $1"
    cat "$1"
    exit 1
  fi
}
# pidgone <pid> <what>: up to ten seconds for a process to be gone.
pidgone() {
  n=0
  while kill -0 "$1" 2> /dev/null && [ $n -lt 10 ]; do
    sleep 1
    n=$((n + 1))
  done
  if kill -0 "$1" 2> /dev/null; then
    echo "SMOKE FAIL: $2 (process $1) is still running"
    exit 1
  fi
}
# stopit <pid> <what> <its output>: TERM by process id; STATUS is its exit
# status.
stopit() {
  if ! kill "$1" 2> /dev/null; then
    echo "SMOKE FAIL: $2 (process $1) was not running any more when the test went to stop it"
    cat "$3"
    exit 1
  fi
  STATUS=0
  wait "$1" || STATUS=$?
  pidgone "$1" "$2"
}
dirgone() {
  rmdir "$1" || { echo "SMOKE FAIL: the smoke test left something in $1:"; ls -la "$1"; exit 1; }
}
# leftmail <subject> <what>: send.c send_message() writes the mail to a file
# mutt-<host>-<uid>-<pid>-<number> in $tmpdir, and of the SMTP code only
# smtp_data() unlinks it. A send that ends before that leaves the file, on
# every system (the sixth run, queue job 311, stopped at two of them). So
# there is one file, only its owner can read it, and it is that mail; the
# test takes it away by its name.
leftmail() {
  lm=$(ls "$T/tmp")
  case "$lm" in
    mutt-*) ;;
    *) echo "SMOKE FAIL: $2: files in $T/tmp: [$lm], want one mutt-*"; exit 1 ;;
  esac
  eq "$(ls "$T/tmp" | wc -l | tr -d ' ')" "1" "files in $T/tmp ($2)"
  eq "$(ls -l "$T/tmp/$lm" | cut -c1-10)" "-rw-------" "mode of $lm ($2)"
  hasf "$T/tmp/$lm" "Subject: $1" "the subject in $lm ($2)"
  rm -f "${T:?}/tmp/${lm:?}"
}
pickport() {
  PORT=$1
  i=0
  while netstat -an | grep "\.$PORT .*LISTEN" > /dev/null && [ $i -lt 50 ]; do
    PORT=$((PORT + 1))
    i=$((i + 1))
  done
}
waitlisten() {
  n=0
  while ! netstat -an | grep "\.$2 .*LISTEN" > /dev/null; do
    if ! kill -0 "$1" 2> /dev/null; then
      echo "SMOKE FAIL: $3 ended before it listened on port $2"
      cat "$4"
      exit 1
    fi
    if [ $n -ge 60 ]; then
      echo "SMOKE FAIL: $3 does not listen on port $2 after 60 seconds"
      cat "$4"
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
}
# waitline <file> <pattern> <what>: up to ten seconds for a line of a
# file that another process writes when it is done.
waitline() {
  n=0
  while ! grep -e "$2" "$1" > /dev/null 2>&1; do
    if [ $n -ge 10 ]; then
      echo "SMOKE FAIL: $3 (no line [$2] in $1 after 10 seconds)"
      cat "$1" || true
      exit 1
    fi
    sleep 1
    n=$((n + 1))
  done
}
onlylocal() {
  netstat -an | grep "\.$1 .*LISTEN" > "$T/listen.txt" || true
  cat "$T/listen.txt"
  eq "$(wc -l < "$T/listen.txt" | tr -d ' ')" "1" "listeners on port $1 ($2)"
  if ! grep "127\.0\.0\.1\.$1 .*LISTEN" "$T/listen.txt" > /dev/null; then
    echo "SMOKE FAIL: $2 listens on port $1, but not on 127.0.0.1 alone"
    exit 1
  fi
}
# mancheck <page> <last heading> <phrase>...: the page through HP's own
# formatter, as man(1) runs it, without a word on standard error; its last
# section heading is there (HP's nroff goes silent in the middle of a page
# it does not like); and the phrases are in the text of the page, read
# without the page breaks (tools/man-body.pl).
mancheck() {
  page=$1
  last=$2
  shift 2
  cp /dev/null "$T/man.err"
  tbl -TX "$page" 2>> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
  if [ -s "$T/man.err" ]; then
    head -n 20 "$T/man.err"
    echo "FAIL: tbl, neqn or nroff complained about $page"
    exit 1
  fi
  grep "^ *$last *\$" "$T/man.txt" > /dev/null ||
    { echo "FAIL: no heading '$last' in the formatted $page"; tail -n 20 "$T/man.txt"; exit 1; }
  "$PERL" /sd/xfer/tools/man-body.pl < "$T/man.txt" > "$T/man.body" ||
    { echo "FAIL: man-body.pl did not find the sheets of the formatted $page"; exit 1; }
  "$PERL" -e 'local $/; $_ = <STDIN>; $_ = join(" ", split); for my $w (@ARGV) { index($_, $w) >= 0 or die "FAIL: the formatted manual page does not say [$w]\n" }' -- "$@" < "$T/man.body"
}
# manpage <file in doc/> <name> <last heading> <phrase>...: a page of the
# archive with the paths of this build (the sed commands of doc/Makefile.am,
# EDIT, and of doc/instdoc.sh), through tools/man-hpux.pl, into $K/man.
manpage() {
  msrc=$1
  mname=$2
  shift 2
  eq "$(tail -n 1 "$SRC/doc/$msrc" | wc -l | tr -d ' ')" "1" "newline at the end of doc/$msrc (HP's sed drops a last line without one)"
  sed -e 's,@docdir@/manual\.txt,/opt/mutt/share/doc/mutt/manual.html,g' \
      -e 's,@sysconfdir@,/opt/mutt/etc,g' -e 's,@pkgdatadir@,/opt/mutt/share/mutt,g' \
      -e 's,@bindir@,/opt/mutt/bin,g' -e 's,@docdir@,/opt/mutt/share/doc/mutt,g' \
      -e 's;/usr/local/bin/;/opt/mutt/bin/;g' -e 's;/usr/local/doc/mutt/;/opt/mutt/share/doc/mutt/;g' \
      "$SRC/doc/$msrc" > "$T/man.raw"
  eq "$(wc -l < "$T/man.raw" | tr -d ' ')" "$(wc -l < "$SRC/doc/$msrc" | tr -d ' ')" "lines of doc/$msrc after sed"
  "$PERL" /sd/xfer/tools/man-hpux.pl -s < "$T/man.raw" > "$K/man/$mname" ||
    { echo "FAIL: man-hpux.pl -s stopped at doc/$msrc"; exit 1; }
  # (muttrc.man keeps "%@name@", an expando, and /usr/local/libexec/imapd
  # in an example of the tunnel variable.)
  if grep -E '@[a-z]*dir@|/usr/local/bin/|/usr/local/doc/' "$K/man/$mname"; then
    echo "FAIL: $mname still has a placeholder or a path of /usr/local (the lines above)"
    exit 1
  fi
  mancheck "$K/man/$mname" "$@"
}
# probe: recipes/mutt/probe.c with the flags of the build.
probe() {
  rm -f "${T:?}/probe"
  "$CC" -O2 -Wall $BCPP -I"$K/iconv/include" -o "$T/probe" $R/mutt-probe.c \
    "$K/iconv/lib/libiconv.a" "$C99/libhpuxc99.a" > "$T/probe.cc" 2>&1 || {
    cat "$T/probe.cc"
    echo "FAIL: $R/mutt-probe.c does not compile with the flags of the build"
    exit 1
  }
  cat "$T/probe.cc"
  sh /sd/xfer/tools/make-implicit.sh "$T/probe.cc" ||
    { echo "FAIL: the probe calls a function without a declaration (above)"; exit 1; }
  rc=0
  "$PERL" "$RUN" file 60 "$T" "$H" "$T/probe" > "$T/probe.txt" 2> "$T/probe.err" || rc=$?
  cat "$T/probe.txt" "$T/probe.err"
  if [ "$rc" != 0 ]; then
    echo "FAIL: the probe ended with $rc: an assumption of this recipe about the host is wrong (the lines above)"
    exit 1
  fi
  eq "$(tail -n 1 "$T/probe.txt")" "probe: done" "the last line of the probe"
  eq "$(grep -c 'FAIL' "$T/probe.txt" || true)" "0" "lines of the probe with FAIL"
}

# ---------------------------------------------------------------------
# The archive.
eq "$(cksum < "$TARBALL" | awk '{ print $1, $2 }')" "$TARCK" "cksum and size of mutt-${VER}.tar.gz"
sum=$("$PERL" -MDigest::SHA -e 'print Digest::SHA->new(256)->addfile($ARGV[0], "b")->hexdigest' \
  "$TARBALL" 2> /dev/null) || sum=
eq "$sum" "$TARSUM" "sha256 of mutt-${VER}.tar.gz"

# A rerun starts from clean trees. The old ones are kept beside them.
for d in "$SRC" "$STAGE" "$DEPOT" "$C99" "$K"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
# Everything the checks write is in a directory of its own, and every
# program that can crash is started from there.
mkdir -p "$H" "$T/tmp" "$T/m" "$T/out" "$T/spool" "$K/man" "$K/inc/sys" \
  "$K/ssl/lib" "$K/nc/lib" "$K/iconv/lib" "$K/iconv/include"
# The compiler's temporary files stay under /build.
TMPDIR0=${TMPDIR:-}
TMPDIR=/build/tmp
export TMPDIR
# In two steps: a pipeline would hide a failure of gzip.
/usr/contrib/bin/gzip -dc "$TARBALL" > "$T/src.tar"
"$GTAR" -C /build/src -xf "$T/src.tar"
rm -f "${T:?}/src.tar"
for f in configure Makefile.in config.h.in VERSION ChangeLog lib.c getdomain.c \
    mutt_socket.c signal.c dotlock.c init.h txt2c.c smime_keys.pl mime.types \
    COPYRIGHT GPL INSTALL README NEWS README.SECURITY README.SSL \
    doc/mutt.man doc/muttrc.man doc/dotlock.man doc/mbox.man doc/mmdf.man \
    doc/pgpewrap.man doc/pgpring.man doc/smime_keys.man doc/manual.html \
    doc/Muttrc.head doc/makedoc.pl doc/TODO doc/PGP-Notes.txt \
    doc/applying-patches.txt doc/devel-notes.txt doc/patch-notes.txt \
    doc/smime-notes.txt contrib/gpg.rc contrib/smime.rc contrib/sample.muttrc \
    contrib/sample.muttrc-starter contrib/sample.mailcap contrib/colors.default \
    contrib/colors.linux contrib/mutt_oauth2.py contrib/mutt_oauth2.py.README; do
  [ -f "$SRC/$f" ] || { echo "FAIL: the archive did not unpack to $SRC: no $f"; exit 1; }
done
if [ -d "$SRC/.git" ]; then
  echo "FAIL: $SRC/.git exists; version.sh and mkreldate.sh would ask git"
  exit 1
fi
eq "$(cat "$SRC/VERSION")" "$VER" "the VERSION file of the archive"
# mkreldate.sh: head -n 1 ChangeLog | LC_ALL=C cut -d ' ' -f 1
eq "$(head -n 1 "$SRC/ChangeLog" | cut -d ' ' -f 1)" "$RELDATE" "the date at the head of ChangeLog, which mutt -v prints"

cd "$T"
ulimit -c 0

# ---------------------------------------------------------------------
# What the compile is given.
echo "== hpuxc99: $(date)"
sh /sd/xfer/tools/hpuxc99.sh "$C99" "$CC" > "$T/c99.out" 2>&1 || {
  cat "$T/c99.out"
  echo "FAIL: tools/hpuxc99.sh did not build $C99/libhpuxc99.a or its test failed"
  exit 1
}
cat "$T/c99.out"
[ -f "$C99/libhpuxc99.a" ] || { echo "FAIL: no $C99/libhpuxc99.a"; exit 1; }
# The printf names only: iconv is GNU libiconv's.
grep -v '^#define iconv' "$C99/hpuxc99.h" > "$K/hpuxc99-printf.h" || {
  echo "FAIL: $C99/hpuxc99.h has no line but the iconv one"
  exit 1
}
eq "$(grep -c '^#define ' "$K/hpuxc99-printf.h" || true)" "8" "defines in hpuxc99-printf.h"
eq "$(grep -c '^#define v*f*s*n*printf' "$K/hpuxc99-printf.h" || true)" "8" "printf defines in hpuxc99-printf.h"
eq "$(grep -c '#include' "$K/hpuxc99-printf.h" || true)" "0" "#include lines in hpuxc99-printf.h"

# Links to the archives and headers, and nothing else in those directories:
# ld prefers a shared library to an archive of the same name, and the
# OpenSSL and ncurses depots have both.
for a in libssl.a libcrypto.a; do
  ln -s "$SSL/lib/pa1.1/$a" "$K/ssl/lib/$a"
done
ln -s "$SSL/include" "$K/ssl/include"
ln -s "$NC/lib/libncursesw.a" "$K/nc/lib/libncursesw.a"
ln -s "$NC/include" "$K/nc/include"
ln -s "$ICONV/lib/libiconv.a" "$K/iconv/lib/libiconv.a"
ln -s "$ICONV/include/iconv.h" "$K/iconv/include/iconv.h"
OV=$(sed -n 's/^ *# *define  *OPENSSL_VERSION_TEXT  *"\(.*\)" *$/\1/p' "$SSL/include/openssl/opensslv.h")
case "$OV" in
  "OpenSSL 3.5.10 "*) ;;
  *) echo "REFUSE: $SSL/include/openssl/opensslv.h says [$OV], and README.hpux of this recipe says OpenSSL 3.5.10"; exit 1 ;;
esac
ncver=$("$GAWK" '$1 == "#define" && $2 == "NCURSES_VERSION" { gsub(/"/, "", $3); print $3 }' "$NC/include/curses.h")
eq "$ncver" "6.6" "NCURSES_VERSION in $NC/include/curses.h"
echo "archives: $SSL/lib/pa1.1 ($OV), $NC/lib/libncursesw.a ($ncver), $ICONV/lib/libiconv.a; terminfo $TI"
echo "the openssl program of the test: $OSSL; stunnel: $STUNNEL; tmux: $TM"

# <sys/select.h>, as recipes/tig has it: HP-UX 11.11 declares select() in
# <sys/time.h>.
printf '%s\n' '/* recipes/mutt: HP-UX 11.11 has no <sys/select.h>. */' \
  '#include <sys/types.h>' '#include <sys/time.h>' > "$K/inc/sys/select.h"
BCPP="-include $K/hpuxc99-printf.h -D_REENTRANT -I$K/inc"
# <stdint.h>: the compiler's, when it has one.
printf '%s\n' '#include <stdint.h>' \
  'int main(void) { uint32_t a = 1; uint64_t b = 2; intptr_t c = 3; return (int) (a + b + c) - 6; }' > "$T/stdint-test.c"
if "$CC" -O2 $BCPP -c -o "$T/stdint-test.o" "$T/stdint-test.c" > "$T/stdint-test.out" 2>&1; then
  STDINT="the <stdint.h> of GCC"
else
  cat "$T/stdint-test.out"
  printf '%s\n' '/* recipes/mutt: neither HP-UX 11.11 nor this compiler has a <stdint.h>;' \
    ' * <inttypes.h> of 11.11 has the types. */' '#include <inttypes.h>' > "$K/inc/stdint.h"
  "$CC" -O2 $BCPP -c -o "$T/stdint-test.o" "$T/stdint-test.c" > "$T/stdint-test.out" 2>&1 || {
    cat "$T/stdint-test.out"
    echo "FAIL: no uint32_t, uint64_t and intptr_t even with a <stdint.h> that includes <inttypes.h>"
    exit 1
  }
  STDINT="a stand-in <stdint.h> that includes <inttypes.h> ($K/inc/stdint.h)"
fi
echo "stdint: $STDINT"

# ---------------------------------------------------------------------
# Three cheap steps nobody has seen on this host come before the compile:
# run.pl, the probe and the manual pages.
echo "== run.pl, probe and manual pages: $(date)"
# bits: BITS becomes what prngd counts. seedwait <what>: up to ten minutes
# for 8,192 bits, so that a login (2,048) still gets its seed after the
# start of OpenSSL that follows (about 350).
bits() {
  rc=0
  "$PERL" "$RUN" file 30 "$T" "$H" "$PERL" /sd/xfer/tools/egd-level.pl /var/run/egd-pool > "$T/egd.txt" 2>&1 || rc=$?
  if [ "$rc" != 0 ]; then
    cat "$T/egd.txt"
    echo "SMOKE FAIL: prngd on /var/run/egd-pool did not answer the count request (exit $rc)"
    exit 1
  fi
  BITS=$(sed -n 's|^/var/run/egd-pool: \([0-9][0-9]*\) bits counted$|\1|p' "$T/egd.txt")
  case "$BITS" in
    ''|*[!0-9]*)
      cat "$T/egd.txt"
      echo "SMOKE FAIL: no count in the answer of tools/egd-level.pl"
      exit 1
      ;;
  esac
}
seedwait() {
  bits
  i=0
  while [ "$BITS" -lt 8192 ]; do
    i=$((i + 1))
    if [ $i -gt 20 ]; then
      echo "SMOKE FAIL: prngd counts $BITS bits after ten minutes of waiting, before $1"
      exit 1
    fi
    echo "prngd counts $BITS bits; waiting for 8,192 before $1"
    sleep 30
    bits
  done
  echo "prngd counts $BITS bits before $1"
}
# The panes (recipes/tig). The shell of a pane has HOME and its history
# file in the scratch directory and ends by itself after ten idle minutes.
newpane() {
  PN=$1
  ( HOME="$H" && HISTFILE="$H/sh_history" && TMOUT=600 &&
    export HOME HISTFILE TMOUT &&
    exec "$TM" -S "$T/tmux.sock" -f /dev/null new-session -d -s "$PN" -x 80 -y 24 -c "$T" ) ||
    { echo "SMOKE FAIL: tmux did not start the session $PN on $T/tmux.sock"; exit 1; }
  TMUXUP=1
  sleep 2
}
pane() {
  "$TM" -S "$T/tmux.sock" capture-pane -p -t "$PN"
}
shot() {
  pane > "$T/screen.txt"
  echo "---- the screen of $PN: $1"
  cat "$T/screen.txt"
  echo "----"
}
key() {
  "$TM" -S "$T/tmux.sock" send-keys -t "$PN" "$@"
}
waitpane() {
  i=0
  while ! pane | grep -e "$1" > /dev/null; do
    i=$((i + 1))
    if [ $i -gt 60 ]; then
      echo "SMOKE FAIL: $2 (no [$1] on the screen of $PN after 60 seconds):"
      pane || true
      exit 1
    fi
    sleep 1
  done
}
# gofile <tag> <command>: the command of a pane goes into a file, and the
# line typed is "sh <file>": a typed line ends at 253 characters.
gofile() {
  cat > "$T/go-$1.sh" << EOF
$2
rc=\$?
echo
echo $1-exit-\$rc
EOF
}
ended() {
  waitpane "^$1-exit-" "$3: the run did not end"
  shot "$3, ended"
  eq "$(grep -c "^$1-exit-$2\$" "$T/screen.txt" || true)" "1" "lines $1-exit-$2 on the screen ($3)"
}
# killpanes: the tmux server of the test is stopped through its own socket,
# and the process whose id it reported is gone afterwards.
killpanes() {
  TMPID=$("$TM" -S "$T/tmux.sock" display-message -p -t "$PN" '#{pid}') || TMPID=
  case "$TMPID" in
    ''|*[!0-9]*) echo "SMOKE FAIL: tmux did not report the process id of its server: [$TMPID]"; exit 1 ;;
  esac
  "$TM" -S "$T/tmux.sock" kill-server ||
    { echo "SMOKE FAIL: tmux kill-server on $T/tmux.sock"; exit 1; }
  pidgone "$TMPID" "the tmux server of the test"
  TMUXUP=
  if "$TM" -S "$T/tmux.sock" list-sessions > /dev/null 2>&1; then
    echo "SMOKE FAIL: a tmux server still answers on $T/tmux.sock"
    exit 1
  fi
}

# 0. run.pl itself. A program started through it finds HOME and TMPDIR in
# the scratch directory, the word given to run.pl, and none of the names
# mutt reads that the caller had set.
( MAIL=/nowhere/mail && MAILCAPS=/nowhere/mailcap && EMAIL=nobody@example.invalid &&
  EDITOR=/nowhere/editor && VISUAL=/nowhere/visual && EGDSOCKET=/nowhere/egd &&
  RANDFILE=/nowhere/rnd && PGPPATH=/nowhere/pgp && COLUMNS=132 && LINES=50 &&
  export MAIL MAILCAPS EMAIL EDITOR VISUAL EGDSOCKET RANDFILE PGPPATH COLUMNS LINES &&
  exec "$PERL" "$RUN" file 60 "$T" "$H" MUTT_TEST_WORD=kept /usr/bin/env > "$T/env.out" ) ||
  { echo "FAIL: mutt-run.pl did not run /usr/bin/env"; exit 1; }
cat > "$T/env.want" << EOF
HOME=$H
LC_ALL=C
MUTT_TEST_WORD=kept
PATH=$PATH
TMPDIR=$H
TZ=UTC0
EOF
sort "$T/env.out" > "$T/env.sorted"
sort "$T/env.want" > "$T/env.wanted"
cmp "$T/env.sorted" "$T/env.wanted" ||
  { echo "FAIL: the environment under mutt-run.pl is:"; cat "$T/env.sorted"; exit 1; }
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" /usr/bin/sh -c 'exit 7' || rc=$?
eq "$rc" "7" "exit status of a program under mutt-run.pl"
rc=0
"$PERL" "$RUN" file 2 "$T" "$H" /usr/bin/sleep 30 2> /dev/null || rc=$?
eq "$rc" "124" "exit status of mutt-run.pl after its time limit"
# It refuses a mutt without -n, without -F, and with a file of the
# installed depot (nothing is started for these three).
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" /nowhere/bin/mutt -F "$T/rc-none.txt" -v > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of mutt-run.pl asked for a mutt without -n"
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" /nowhere/bin/mutt -n -v > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of mutt-run.pl asked for a mutt without -F"
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" /nowhere/bin/mutt -n -F "$PREFIX/etc/Muttrc" -v > /dev/null 2>&1 || rc=$?
eq "$rc" "123" "exit status of mutt-run.pl asked for a mutt with the installed Muttrc"

# Before the compile, as recipes/tig, recipes/cscope and recipes/texinfo
# ask: a pane of the tmux found above has a controlling terminal and
# mutt-run.pl works in its "tty" form, and prngd answers a count request.
# A tmux whose panes have no terminal would otherwise stop the run at
# the screen checks, with the compile done and four seeds taken.
# 8a. run.pl on the terminal of a pane: the program it starts is in the
# foreground group, reads a typed line and gets TERM=vt100.
newpane p0
gofile p0 "$PERL $RUN tty 60 $T $H /usr/bin/sh -c 'read word; echo pane-read-\$word-\$TERM'"
key "sh $T/go-p0.sh" Enter
sleep 2
key -l "hello"
key Enter
waitpane '^pane-read-hello-vt100$' "a program under mutt-run.pl did not read a line typed into the pane"
ended p0 0 "mutt-run.pl on a terminal"
killpanes
bits
echo "prngd counts $BITS bits before the compile"

probe
# What README.hpux says about the host comes from these lines.
PR_CODESET=$(sed -n 's/^probe: nl_langinfo(CODESET) is \[\(.*\)]$/\1/p' "$T/probe.txt")
# (The texts are lines of that file as they stand: two blanks in front.)
if grep '^probe: /dev/urandom opens$' "$T/probe.txt" > /dev/null; then
  PR_URANDOM="  The build host has a /dev/urandom, and Mutt's own generator (message
  ids, MIME boundaries, names of temporary files) mixes it into its seed
  (mutt_random.c). It is not used for TLS."
else
  PR_URANDOM="  The build host has no /dev/urandom. Mutt's own generator (message
  ids, MIME boundaries, names of temporary files) then takes its seed
  from the clock, the process ids and an address (mutt_random.c): that is
  upstream's fallback. It is not used for TLS."
fi
if grep '^probe: getaddrinfo AF_UNSPEC .* is \[127\.0\.0\.1] port 25$' "$T/probe.txt" > /dev/null; then
  PR_UNSPEC="  The probe of the build found that this also holds while use_ipv6 is
  set, which is the default."
else
  PR_UNSPEC="  The probe of the build found that this numeric call fails while
  use_ipv6 is set, which is the default: put \"unset use_ipv6\" into the
  configuration when a server is given as an IPv4 address and no name
  service may be asked."
fi

# The manual pages of the archive, with this build's paths.
cp "$SRC/doc/muttrc.man" "$T/muttrc.man.orig"
manpage mutt.man mutt.1 AUTHOR "The Mutt Mail User Agent" \
  "/opt/mutt/etc/Muttrc or /opt/mutt/share/mutt/Muttrc" "/opt/mutt/bin/mutt_dotlock" \
  "/opt/mutt/share/doc/mutt/manual.html" "Michael Elkins, and others."
manpage muttrc.man muttrc.5 AUTHOR "Configuration file for the Mutt Mail User Agent" \
  "/opt/mutt/bin/mutt_dotlock"
manpage dotlock.man mutt_dotlock.1 AUTHOR "Lock mail spool files."
manpage mbox.man mbox.5 HISTORY "Format for mail message storage."
manpage mmdf.man mmdf.5 AUTHOR "Memorandum Distribution Facility"
manpage pgpewrap.man pgpewrap.1 EXAMPLE "Mutt command line munging tool"
manpage pgpring.man mutt_pgpring.1 AUTHORS "Mutt key ring dumper"
manpage smime_keys.man smime_keys.1 "NO WARRANTIES" "Utility to add S/MIME certificate"
eq "$(grep -c 'manual\.html' "$K/man/mutt.1" || true)" "1" "lines of mutt.1 that name manual.html (the archive has no manual.txt)"

# ---------------------------------------------------------------------
# The sources.
cd "$SRC"
/usr/bin/patch -p0 < $R/mutt-hpux.patch > "$T/patch.out" 2>&1 || {
  cat "$T/patch.out"
  echo "FAIL: /usr/bin/patch did not apply $R/mutt-hpux.patch"
  exit 1
}
cat "$T/patch.out"
for f in configure getdomain.c lib.c mutt.h mutt_socket.c signal.c; do
  if [ -f "$f.rej" ]; then
    echo "FAIL: $f.rej: a hunk of mutt-hpux.patch was rejected"
    exit 1
  fi
  eq "$(grep -c 'recipes/mutt/hpux.patch' "$f" || true)" "1" "hunks of hpux.patch in $f"
done

# configure. Nothing is looked for outside the directories named here:
# - ac_cv_lib_z_deflate=no: the OpenSSL test would add -lz when it finds
#   one, and ld would take the shared libz of the system or of a depot.
# - the sendmail of the system by its full name, no ispell, no debugger
#   for the bug script and no documentation tools, whatever is on PATH.
# - mutt_cv_worldwrite and mutt_cv_groupwrite: what configure's test
#   program finds for /var/mail of HP-UX 11.11 (drwxrwxr-x bin mail), said
#   here so that the build does not depend on the mode of that directory
#   on the day. It selects USE_DOTLOCK, USE_SETGID and the external
#   mutt_dotlock.
CONFOPTS="--prefix=/opt/mutt --sysconfdir=/opt/mutt/etc --mandir=/opt/mutt/share/man --with-docdir=/opt/mutt/share/doc/mutt --with-mailpath=/var/mail --enable-imap --enable-pop --enable-smtp --enable-sidebar --with-ssl=$K/ssl --with-curses=$K/nc --with-libiconv-prefix=$K/iconv --without-zlib --without-idn --without-idn2 --without-gss --without-sasl --without-gsasl --without-gnutls --disable-gpgme --disable-autocrypt --without-sqlite3 --disable-hcache --disable-nls --disable-doc --disable-filemonitor --disable-debug --disable-dependency-tracking"
echo "== configure: $(date)"
CC="$CC" CFLAGS="-O2" CPPFLAGS="$BCPP" LDFLAGS="-L$C99" LIBS="-lhpuxc99" AWK="$GAWK" \
  ./configure $CONFOPTS \
  ac_cv_lib_z_deflate=no ac_cv_path_SENDMAIL=/usr/sbin/sendmail ac_cv_path_ISPELL=no \
  ac_cv_path_GDB=no ac_cv_path_DBX=no ac_cv_path_SDB=no \
  ac_cv_path_OSPCAT=no ac_cv_path_DB2XTEXI=no ac_cv_path_MAKEINFO=no \
  mutt_cv_worldwrite=no mutt_cv_groupwrite=yes > "$T/configure.out" 2>&1 || {
  tail -n 40 "$T/configure.out"
  [ ! -f config.log ] || tail -n 60 config.log
  echo "FAIL: configure"
  exit 1
}
tail -n 25 "$T/configure.out"
hasnot "$T/configure.out" 'unrecognized options' "an option configure does not know"
# What configure decided, read in config.h (every name below is in the
# config.h.in of this release).
for m in HAVE_GETADDRINFO USE_SSL_OPENSSL USE_IMAP USE_POP USE_SMTP USE_SIDEBAR \
    USE_DOTLOCK USE_SETGID DL_STANDALONE USE_FCNTL HAVE_ICONV HAVE_REGCOMP; do
  if ! grep "^#define $m 1" config.h > /dev/null; then
    grep "$m" config.h || true
    echo "FAIL: config.h does not define $m"
    exit 1
  fi
done
# HAVE_SETEGID: the libc of 11.11 has no setegid() (the first run, queue
# job 301, ended at the link of the probe, which called it), so dotlock.c
# takes setgid() for its SETEGID, and the probe asks for that call.
for m in USE_GNU_REGEX USE_FLOCK USE_SASL USE_GSS USE_HCACHE ENABLE_NLS DEBUG \
    HAVE_LIBIDN HAVE_LIBIDN2 USE_COMPRESSED USE_INOTIFY CRYPT_BACKEND_GPGME HOMESPOOL DOMAIN \
    HAVE_SETEGID; do
  if grep "^#define $m " config.h; then
    echo "FAIL: config.h defines $m (the line above)"
    exit 1
  fi
done
has config.h '^#define SENDMAIL "/usr/sbin/sendmail"$' "the sendmail compiled in"
has config.h '^#define MAILPATH "/var/mail"$' "the mail directory compiled in"
# configure: DOTLOCK_TARGET="mutt_dotlock\$(EXEEXT)"
has Makefile '^DOTLOCK_TARGET = mutt_dotlock' "the external dotlock program in the Makefile"
# --with-libiconv-prefix took effect (see the top of this file): the
# archive of GNU libiconv is in the Makefile, and configure's test of iconv
# was linked with it.
has Makefile '^LIBICONV = .*libiconv\.a' "the archive of GNU libiconv in the Makefile"
has config.log '^am_cv_lib_iconv=yes$' "configure's answer that iconv comes from a library"
echo "config.h, for the log:"
grep -E '^# *define (HAVE_RAND_EGD|ICONV_NONTRANS|HAVE_NCURSES[A-Z_]*|HAVE_TERM_H|HAVE_SETCCHAR|HAVE_COLOR|HAVE_WC[A-Z_]*|HAVE_DECL_SYS_SIGLIST|HAVE_STDINT_H|HAVE_INTTYPES_H|HAVE_SYS_SELECT_H|HAVE_STRTOK_R|HAVE_FSEEKO|_XOPEN_SOURCE|_FILE_OFFSET_BITS|_HPUX_ALT_XOPEN_SOCKET_API) ' config.h || true
# mutt_ssl.c ssl_init(): what Mutt tries when OpenSSL reports no seed.
if grep '^#define HAVE_RAND_EGD 1' config.h > /dev/null; then
  PR_EGD="  Should OpenSSL report that it has no seed, this mutt tries, in this
  order: the file the variable entropy_file names, the file of \$RANDFILE
  or ~/.rnd, and the EGD sockets \$EGDSOCKET, ~/.entropy and /tmp/entropy
  (the libcrypto linked in has RAND_egd). It then writes ~/.rnd."
else
  PR_EGD="  Should OpenSSL report that it has no seed, this mutt tries the file
  the variable entropy_file names and the file of \$RANDFILE or ~/.rnd,
  and no EGD socket of its own (the libcrypto linked in has no RAND_egd).
  It then writes ~/.rnd."
fi

# conststrings.c, written here (see the head of this file). The Makefile
# makes it from txt2c and config.status, so txt2c is built first and the
# file written after it is newer than both.
echo "== make txt2c: $(date)"
"$MAKE" -j1 V=1 txt2c > "$T/make-txt2c.out" 2>&1 || {
  tail -n 40 "$T/make-txt2c.out"
  echo "FAIL: make txt2c"
  exit 1
}
sh /sd/xfer/tools/make-implicit.sh "$T/make-txt2c.out" ||
  { echo "FAIL: make txt2c called a function without a declaration (above)"; exit 1; }
[ -x ./txt2c ] || { echo "FAIL: make txt2c built no ./txt2c"; exit 1; }
"$CC" -v > "$T/ccv.txt" 2>&1 || { cat "$T/ccv.txt"; echo "FAIL: $CC -v"; exit 1; }
grep -E '^Target: |^Thread model: |^gcc version ' "$T/ccv.txt" > "$T/cc-version.txt" || true
has "$T/cc-version.txt" '^gcc version 9\.5\.0 ' "the version line of $CC -v"
echo "$CONFOPTS" | sed -e "s|$K/|(build)/|g" > "$T/configure-options.txt"
hasnot "$T/cc-version.txt" '/build/' "a build path in the compiler lines for mutt -v"
hasnot "$T/configure-options.txt" '/build/' "a build path in the configure options for mutt -v"
has "$T/configure-options.txt" ' --with-ssl=(build)/ssl ' "the shortened OpenSSL option for mutt -v"
./txt2c cc_version < "$T/cc-version.txt" > "$T/conststrings.c" ||
  { echo "FAIL: ./txt2c cc_version"; exit 1; }
printf '%s\n' "-O2" | ./txt2c cc_cflags >> "$T/conststrings.c"
./txt2c configure_options < "$T/configure-options.txt" >> "$T/conststrings.c" ||
  { echo "FAIL: ./txt2c configure_options"; exit 1; }
eq "$(grep -c '^unsigned char [a-z_]*\[\] = {$' "$T/conststrings.c" || true)" "3" "arrays in the conststrings.c written here"
cp "$T/conststrings.c" conststrings.c

echo "== make: $(date)"
"$MAKE" -j1 V=1 > "$T/make.out" 2>&1 || {
  tail -n 60 "$T/make.out"
  echo "FAIL: make"
  exit 1
}
tail -n 5 "$T/make.out"
sh /sd/xfer/tools/make-implicit.sh "$T/make.out" ||
  { echo "FAIL: make called a function without a declaration (above)"; exit 1; }
cmp conststrings.c "$T/conststrings.c" ||
  { echo "FAIL: make wrote conststrings.c again; mutt -v would print the paths of the build"; exit 1; }
for f in mutt mutt_dotlock mutt_pgpring pgpewrap doc/Muttrc; do
  [ -f "$f" ] || { echo "FAIL: make built no $f"; exit 1; }
done
# doc/Makefile installs doc/muttrc.man as muttrc.5. The archive has that
# page ready-made (it is newer than init.h, so make leaves it alone), and
# it was checked above. Should make have written it again, the new one is
# the page of this build and goes through the same checks.
if cmp -s doc/muttrc.man "$T/muttrc.man.orig"; then
  echo "doc/muttrc.man is the one of the archive"
else
  echo "make wrote doc/muttrc.man again: that page is the one staged"
  manpage muttrc.man muttrc.5 AUTHOR "Configuration file for the Mutt Mail User Agent" \
    "/opt/mutt/bin/mutt_dotlock"
fi
# What is linked in, and what is loaded.
/usr/ccs/bin/nm mutt > "$T/nm.txt" 2> "$T/nm.err" || { cat "$T/nm.err"; echo "FAIL: nm of mutt"; exit 1; }
for s in hpux_vsnprintf SSL_connect libiconv_open initscr; do
  if ! grep "$s" "$T/nm.txt" > /dev/null; then
    echo "FAIL: nm finds no $s in mutt (tools/hpuxc99.c, libssl.a, GNU libiconv and libncursesw.a are all linked in)"
    exit 1
  fi
done
for b in mutt mutt_dotlock mutt_pgpring pgpewrap; do
  /usr/ccs/bin/odump -sllibloadlist "$b" | grep -E '^ +[1-9][0-9]* ' > "$T/loadlist.txt" || true
  echo "$b loads:"
  cat "$T/loadlist.txt"
  if [ ! -s "$T/loadlist.txt" ]; then
    echo "FAIL: odump lists no library for $b"
    exit 1
  fi
  eq "$(grep -v -c -E '/usr/lib/[^/]*$' "$T/loadlist.txt" || true)" "0" "libraries in the load list of $b that are not files of /usr/lib"
  eq "$(grep -c -E 'curses|libz|iconv|ssl|crypto' "$T/loadlist.txt" || true)" "0" "curses, zlib, iconv or OpenSSL libraries in the load list of $b"
done

# ---------------------------------------------------------------------
# The stage, by name. "make install" is not run (see the head).
echo "== stage: $(date)"
umask 022
mkdir -p "$P/bin" "$P/share/mutt" "$P/share/man/man1" "$P/share/man/man5" \
  "$P/share/doc/mutt/samples"
for b in mutt mutt_dotlock mutt_pgpring pgpewrap; do
  cp "$b" "$P/bin/$b"
  chmod 755 "$P/bin/$b"
done
# smime_keys: the perl and the openssl of this collection.
eq "$(sed -n 1p smime_keys.pl)" "#! /usr/bin/perl -w" "the first line of smime_keys.pl"
eq "$(grep -c '^my \$opensslbin = "/usr/bin/openssl";$' smime_keys.pl || true)" "1" "lines of smime_keys.pl that name /usr/bin/openssl"
eq "$(tail -n 1 smime_keys.pl | wc -l | tr -d ' ')" "1" "newline at the end of smime_keys.pl"
sed -e '1s|^#! /usr/bin/perl -w$|#!/opt/perl/bin/perl -w|' \
    -e 's|^my \$opensslbin = "/usr/bin/openssl";$|my $opensslbin = "/opt/openssl/bin/openssl";|' \
    smime_keys.pl > "$P/bin/smime_keys"
chmod 755 "$P/bin/smime_keys"
eq "$(sed -n 1p "$P/bin/smime_keys")" "#!/opt/perl/bin/perl -w" "the first line of the staged smime_keys"
eq "$(grep -c '^my \$opensslbin = "/opt/openssl/bin/openssl";$' "$P/bin/smime_keys" || true)" "1" "lines of the staged smime_keys that name /opt/openssl/bin/openssl"
eq "$(wc -l < "$P/bin/smime_keys" | tr -d ' ')" "$(wc -l < smime_keys.pl | tr -d ' ')" "lines of the staged smime_keys"
# The system Muttrc of the build (doc/Makefile: Muttrc.head and the
# variables of init.h, all commented out). One line of its head starts
# "less" on a manual.txt this depot does not have.
eq "$(grep -c '^macro generic,pager <F1> ' doc/Muttrc || true)" "1" "F1 macro lines in doc/Muttrc"
sed -e 's|^macro generic,pager <F1> |# (not in this depot: there is no manual.txt) macro generic,pager <F1> |' \
  doc/Muttrc > "$P/share/mutt/Muttrc"
eq "$(wc -l < "$P/share/mutt/Muttrc" | tr -d ' ')" "$(wc -l < doc/Muttrc | tr -d ' ')" "lines of the staged Muttrc"
eq "$(grep -c '^macro generic' "$P/share/mutt/Muttrc" || true)" "0" "active F1 macro lines in the staged Muttrc"
eq "$(grep -c '^# (not in this depot' "$P/share/mutt/Muttrc" || true)" "1" "F1 macro lines commented out in the staged Muttrc"
nset=$(grep -c '^# set ' "$P/share/mutt/Muttrc" || true)
echo "the staged Muttrc documents $nset variables"
if [ "$nset" -lt 300 ]; then
  echo "FAIL: the staged Muttrc has $nset lines '# set ...'; makedoc.pl did not get all of init.h"
  exit 1
fi
cp mime.types "$P/share/mutt/mime.types"
for m in mutt mutt_dotlock mutt_pgpring pgpewrap smime_keys; do
  cp "$K/man/$m.1" "$P/share/man/man1/$m.1"
done
for m in muttrc mbox mmdf; do
  cp "$K/man/$m.5" "$P/share/man/man5/$m.5"
done
cp COPYRIGHT GPL INSTALL README NEWS README.SECURITY README.SSL "$P/share/doc/mutt/"
cp doc/TODO doc/PGP-Notes.txt doc/applying-patches.txt doc/devel-notes.txt \
  doc/patch-notes.txt doc/smime-notes.txt doc/manual.html "$P/share/doc/mutt/"
cp contrib/gpg.rc contrib/smime.rc contrib/sample.muttrc contrib/sample.muttrc-starter \
  contrib/sample.mailcap contrib/colors.default contrib/colors.linux \
  contrib/mutt_oauth2.py contrib/mutt_oauth2.py.README "$P/share/doc/mutt/samples/"
cat > "$P/share/doc/mutt/README.hpux" << EOF
Mutt ${VER} for HP-UX 11.11 (PA-RISC, 32-bit)

Built with GCC 9.5.0 by recipes/mutt/build.sh of the hpux-depots
repository, from http://ftp.mutt.org/pub/mutt/mutt-${VER}.tar.gz
(OpenPGP signature of the release key checked). OpenSSL 3.5.10, wide
ncurses ${ncver} and GNU libiconv are linked in from their static archives;
the programs load the system's own libraries from /usr/lib and nothing
else. The ncurses depot is needed at run time for the terminal
descriptions in /opt/ncurses/share/terminfo (or set TERMINFO).

Programs
  /opt/mutt/bin/mutt          the mail reader
  /opt/mutt/bin/mutt_dotlock  locks a mailbox file for mutt (see Locking)
  /opt/mutt/bin/mutt_pgpring  lists PGP 2 and PGP 5 key rings
  /opt/mutt/bin/pgpewrap      command line helper for gpg (samples/gpg.rc)
  /opt/mutt/bin/smime_keys    S/MIME certificate store; a perl script that
                              runs /opt/perl/bin/perl and
                              /opt/openssl/bin/openssl (both depots)
swinstall links all five and the manual pages into /usr/local. flea and
muttbug, which only print the address of the bug tracker, are left out.

What is in, what is out
  in   IMAP, POP3 and SMTP, each also over TLS (imaps, pops, smtps and
       STARTTLS); the sidebar; PGP and S/MIME through external commands
       (samples/gpg.rc uses /usr/local/bin/gpg of the gnupg depot,
       samples/smime.rc uses openssl).
  out  SASL and GSSAPI. For SMTP that leaves OAUTHBEARER and XOAUTH2 only
       (samples/mutt_oauth2.py); a relay that wants a password is reached
       by setting the variable sendmail to /opt/msmtp/bin/msmtp of the
       msmtp depot. IMAP keeps LOGIN, CRAM-MD5, anonymous and the two
       OAuth methods; POP keeps USER/PASS, APOP and the two OAuth methods.
  out  zlib (no IMAP COMPRESS=DEFLATE), IDN (no international domain
       names), GPGME, autocrypt, the header cache, compressed folders,
       file monitoring, and message catalogues: every message is English.

Configuration
  mutt reads the first of
      /opt/mutt/etc/Muttrc-${VER}         /opt/mutt/etc/Muttrc
      /opt/mutt/share/mutt/Muttrc-${VER}  /opt/mutt/share/mutt/Muttrc
  that exists, and then the user's ~/.muttrc or ~/.mutt/muttrc.
  The depot ships /opt/mutt/share/mutt/Muttrc (upstream's
  defaults, every variable listed and commented out) and
  /opt/mutt/share/mutt/mime.types. It ships nothing in /opt/mutt/etc: a
  site's own /opt/mutt/etc/Muttrc survives a reinstall, and can begin
  with "source /opt/mutt/share/mutt/Muttrc". /opt/mutt/etc/mime.types is
  read in addition when it exists.
  The F1 macro of upstream's Muttrc is commented out: the release has no
  manual.txt. The manual is /opt/mutt/share/doc/mutt/manual.html, and the
  manual pages are mutt(1) and muttrc(5). /opt/mutt/share/mutt/Muttrc
  lists exactly the variables this build knows; the manual, and muttrc(5)
  when it is the ready-made page of the release, also describe variables
  of the features left out here.

Host name
  Unless the variable hostname is set, mutt asks the name service at every
  start for the canonical name of this machine (getaddrinfo with
  AI_CANONNAME), and waits when no name server answers. Put
      set hostname="the.full.name.of.this.host"
  into /opt/mutt/etc/Muttrc or ~/.muttrc to avoid that; "mutt -v" never
  asks.
  A server given as an address (imaps://192.0.2.1/, smtp://127.0.0.1:25)
  is not looked up: this build asks getaddrinfo with AI_NUMERICHOST first.
${PR_UNSPEC}

Random numbers
  TLS takes its random numbers from OpenSSL, which on this system gets
  its seed from prngd on /var/run/egd-pool.
${PR_EGD}
${PR_URANDOM}

Locking
  mutt locks a mailbox file with fcntl() and with a dot-lock file made by
  /opt/mutt/bin/mutt_dotlock, as upstream does for a mail directory that
  is writable by a group (/var/mail is drwxrwxr-x bin mail). Upstream
  installs mutt_dotlock setgid mail for that. This depot installs it mode
  755 without the bit. A user who is not in the group mail then cannot
  make the lock file in /var/mail: mutt opens /var/mail/<user> read-only
  (reading works; deleting and marking do not). Mailboxes in the home
  directory are not affected. To get upstream's behaviour, as root:
      chgrp mail /opt/mutt/bin/mutt_dotlock
      chmod 2755 /opt/mutt/bin/mutt_dotlock
  (swverify will then report the changed mode), or put the mail users
  into the group mail.

Sending
  The default is /usr/sbin/sendmail -oem -oi, the sendmail of HP-UX. The
  variable sendmail names another program; smtp_url sends through a relay
  directly. ssl_force_tls is set by default: mutt refuses a relay that
  offers no STARTTLS unless that variable is unset.
  When a send through smtp_url fails before the relay takes the message
  (no connection, no TLS, a certificate that is not trusted, a refused
  address), mutt leaves the whole mail in a file mutt-<host>-<uid>-...
  in the directory of the variable tmpdir (TMPDIR, or /tmp). Only its
  owner can read it. This is mutt 2.5.0 on every system, not a change of
  this depot: look there after such a failure, and remove the file.

Character sets
  In the C locale nl_langinfo(CODESET) of this host answers
  "${PR_CODESET}", and that is what the variable charset starts as
  (iso-8859-1 when the answer is empty). Conversions are GNU libiconv's.
  The width of a character on the screen is the libc's wcwidth(), which
  knows nothing above U+FFFF.

Other limits of this system
  time_t has 32 bits: dates end in January 2038.
  The regular expressions are the libc's (regcomp); they match characters
  rather than bytes only in a locale whose LC_COLLATE is a UTF-8 one.
EOF
has "$P/share/doc/mutt/README.hpux" '^Mutt 2\.5\.0 for HP-UX 11\.11' "the head of README.hpux"
hasnot "$P/share/doc/mutt/README.hpux" '/build/' "a build path in README.hpux"

# The files of the stage are these and no others; no setuid or setgid bit.
cat > "$K/files.list" << 'EOF'
bin/mutt
bin/mutt_dotlock
bin/mutt_pgpring
bin/pgpewrap
bin/smime_keys
share/mutt/Muttrc
share/mutt/mime.types
share/man/man1/mutt.1
share/man/man1/mutt_dotlock.1
share/man/man1/mutt_pgpring.1
share/man/man1/pgpewrap.1
share/man/man1/smime_keys.1
share/man/man5/mbox.5
share/man/man5/mmdf.5
share/man/man5/muttrc.5
share/doc/mutt/COPYRIGHT
share/doc/mutt/GPL
share/doc/mutt/INSTALL
share/doc/mutt/NEWS
share/doc/mutt/README
share/doc/mutt/README.SECURITY
share/doc/mutt/README.SSL
share/doc/mutt/README.hpux
share/doc/mutt/TODO
share/doc/mutt/PGP-Notes.txt
share/doc/mutt/applying-patches.txt
share/doc/mutt/devel-notes.txt
share/doc/mutt/patch-notes.txt
share/doc/mutt/smime-notes.txt
share/doc/mutt/manual.html
share/doc/mutt/samples/gpg.rc
share/doc/mutt/samples/smime.rc
share/doc/mutt/samples/sample.muttrc
share/doc/mutt/samples/sample.muttrc-starter
share/doc/mutt/samples/sample.mailcap
share/doc/mutt/samples/colors.default
share/doc/mutt/samples/colors.linux
share/doc/mutt/samples/mutt_oauth2.py
share/doc/mutt/samples/mutt_oauth2.py.README
EOF
LC_ALL=C sort "$K/files.list" > "$K/files.want"
find "$P" -type f -print | sed "s|^$P/||" | LC_ALL=C sort > "$T/staged.txt"
cmp "$T/staged.txt" "$K/files.want" ||
  { echo "FAIL: the files of the stage are:"; cat "$T/staged.txt"; exit 1; }
eq "$(find "$STAGE" ! -type f ! -type d -print | wc -l | tr -d ' ')" "0" "things in the stage that are neither file nor directory"
eq "$(find "$STAGE" \( -perm -4000 -o -perm -2000 \) -print | wc -l | tr -d ' ')" "0" "setuid or setgid files in the stage"
ls -l "$P/bin"
# No file of the stage names a directory of the build.
# (tools/depot-buildpaths.pl: a plain search for "/build/" would stop at
# the names every program of gcc carries, as cscope's first run did.)
"$PERL" /sd/xfer/tools/depot-buildpaths.pl -v "$P" ||
  { echo "FAIL: the staged files above name a directory of the build tree"; exit 1; }
# The manual pages of the stage, read once more as a set: a page HP's man
# would cut short is listed (exit 1); exit 2 means it read no page.
rc=0
"$PERL" /sd/xfer/tools/man-scan.pl "$P" > "$T/manscan.out" 2>&1 || rc=$?
cat "$T/manscan.out"
eq "$rc" "0" "exit status of man-scan.pl (1: a page is listed above, 2: it read no page)"
cmp COPYRIGHT "$P/share/doc/mutt/COPYRIGHT" ||
  { echo "FAIL: the staged COPYRIGHT is not the one of the release"; exit 1; }

# ---------------------------------------------------------------------
# The smoke test, with the staged programs.
#
# Everything in it is on 127.0.0.1 and nothing leaves the box. The servers
# are named by address with a port, which hpux.patch turns into an address
# without a name service; every configuration of the test begins with
# "set hostname", so the lookup at start is not made; the addresses in the
# mails are of example.com and example.invalid and are only data. No run
# starts /usr/sbin/sendmail: the variable sendmail names
# recipes/mutt/sendmail.pl, which stores what it gets, or smtp_url names
# the stand-in relay (recipes/mutt/relay.pl, bound to 127.0.0.1, port
# picked by the system) or the stunnel in front of it.
#
# Every mutt runs through run.pl: an environment made from nothing, HOME
# and TMPDIR in the scratch directory, a time limit, -n and -F with a file
# of the test. That file puts every path mutt writes into the scratch
# directory: folder, spoolfile, mbox, record, postponed, tmpdir,
# tmpdraftdir, certificate_file, history_file, alias_file, signature,
# mailcap_path, and dotlock_program names the staged mutt_dotlock.
#
# OpenSSL's random generator is started four times and nowhere in a loop
# (the limit is five): openssl req, stunnel, and two mutt runs with TLS.
# Each waits until prngd counts 8,192 bits; the count is printed before
# and after.
#
#  1  mutt -v: version and date, and the features decided above
#  2  mutt -Q: values of the test's configuration and of the defaults
#     compiled in, and the Muttrc of the depot read without an error
#  3  three ways to get it wrong: an unknown variable asked for, an
#     unknown variable in a configuration file, a configuration file that
#     is not there
#  4  mutt_dotlock by itself: usage, lock, a second lock refused, unlock
#  5  a mail with an attachment through the sendmail stand-in: arguments,
#     headers, MIME parts, the type from the depot's mime.types, the copy
#     in the record mailbox (locked through the staged mutt_dotlock), and
#     a sendmail that fails
#  6  the same through SMTP to the stand-in relay; and with ssl_force_tls
#     (the default) the relay without STARTTLS is refused
#  7  SMTP over TLS (smtps) through stunnel: accepted with the
#     certificate in certificate_file, refused without it
#  8  a mailbox of three messages on the screen of a tmux pane: index,
#     read one, delete one, quit; the mailbox file afterwards
#  9  SIGTERM to a mutt that shows the index: "Caught signal 15...
#     Exiting.", status 0, mailbox untouched (signal.c exit_handler())
# POP and IMAP are compiled in and not exercised: see "unknowns" of the
# recipe's hand-over.
echo "== smoke test: $(date)"
cd "$T"
X="$P/bin/mutt"

# rcfile <name> : $T/rc-<name>.txt with the settings every run has; the
# caller appends its own.
rcfile() {
  cat > "$T/rc-$1.txt" << EOF
set hostname="mutt.example.invalid"
set realname="Smoke Test"
set from="sender@example.invalid"
unset use_ipv6
set connect_timeout=7
set folder="$T/m"
set spoolfile="$T/m/inbox"
set mbox="$T/m/read-mail"
set record="$T/m/sent-mail"
set postponed="$T/m/postponed"
set tmpdir="$T/tmp"
set tmpdraftdir="$T/tmp"
set alias_file="$H/aliases"
set history_file="$H/history"
set signature="$H/signature"
set mailcap_path="$H/mailcap"
set certificate_file="$T/certs-empty.txt"
unset ssl_usesystemcerts
set dotlock_program="$P/bin/mutt_dotlock"
set sendmail="$PERL $R/mutt-sendmail.pl $T/out -oem -oi"
set delete=yes
EOF
}
# mt <want status> <label> <stdin> <mutt arguments after -n>: one mutt
# without a terminal; out.txt and err.txt.
mt() {
  want=$1
  label=$2
  min=$3
  shift 3
  rc=0
  "$PERL" "$RUN" file 120 "$T" "$H" "RUN_STDIN=$min" "$X" -n "$@" > "$T/out.txt" 2> "$T/err.txt" || rc=$?
  if [ "$rc" != "$want" ]; then
    cat "$T/out.txt" "$T/err.txt"
    echo "SMOKE FAIL: $label: mutt ended with $rc, want $want"
    exit 1
  fi
}

# 1. mutt -v. main.c show_version() prints, and ends before mutt_init().
rcfile q
mt 0 "mutt -v" /dev/null -F "$T/rc-q.txt" -v
cat "$T/out.txt" "$T/err.txt"
# muttlib.c mutt_make_version(): "Mutt %s (%s)", MUTT_VERSION, ReleaseDate
eq "$(sed -n 1p "$T/out.txt")" "Mutt ${VER} (${RELDATE})" "the first line of mutt -v"
has "$T/out.txt" '^System: HP-UX B\.11\.11 ' "the system line of mutt -v"
# main.c: "\nncurses: %s (compiled with %s)" and "\nlibiconv: %d.%d"
has "$T/out.txt" '^ncurses: ncurses 6\.6\..* (compiled with 6\.6)$' "the ncurses line of mutt -v (the header and the library of the ncurses depot)"
has "$T/out.txt" '^libiconv: 1\.19$' "the libiconv line of mutt -v (GNU libiconv's header)"
has "$T/out.txt" '^gcc version 9\.5\.0 ' "the compiler line of mutt -v"
has "$T/out.txt" '^Configure options: --prefix=/opt/mutt ' "the configure options of mutt -v"
has "$T/out.txt" '^Compilation CFLAGS: -O2$' "the CFLAGS line of mutt -v"
hasnot "$T/out.txt" '/build/' "a path of the build in mutt -v"
for w in '+USE_POP' '+USE_IMAP' '+USE_SMTP' '+USE_SSL_OPENSSL' '-USE_SSL_GNUTLS' \
    '-USE_SASL' '-USE_GSASL' '-USE_GSS' '+HAVE_GETADDRINFO' '-HOMESPOOL' '+USE_SETGID' \
    '+USE_DOTLOCK' '+DL_STANDALONE' '+USE_FCNTL' '-USE_FLOCK' '+HAVE_REGCOMP' \
    '-USE_GNU_REGEX' '+CRYPT_BACKEND_CLASSIC_PGP' '+CRYPT_BACKEND_CLASSIC_SMIME' \
    '-CRYPT_BACKEND_GPGME' '-ENABLE_NLS' '+HAVE_ICONV' '-HAVE_LIBIDN' '-HAVE_LIBIDN2' \
    '-USE_HCACHE' '+USE_SIDEBAR' '-USE_COMPRESSED' '-USE_INOTIFY' '-DOMAIN' '-DEBUG' \
    '-ISPELL' 'SENDMAIL="/usr/sbin/sendmail"' 'MAILPATH="/var/mail"' \
    'PKGDATADIR="/opt/mutt/share/mutt"' 'SYSCONFDIR="/opt/mutt/etc"' 'EXECSHELL="/bin/sh"'; do
  hasf "$T/out.txt" "$w" "the compile options of mutt -v"
done

# 2. mutt -Q (init.c mutt_query_variables(): "set ?name", one line each).
mt 0 "mutt -Q hostname" /dev/null -F "$T/rc-q.txt" -Q hostname
eq "$(cat "$T/out.txt")" 'hostname="mutt.example.invalid"' "mutt -Q hostname"
mt 0 "mutt -Q connect_timeout" /dev/null -F "$T/rc-q.txt" -Q connect_timeout
eq "$(cat "$T/out.txt")" 'connect_timeout=7' "mutt -Q connect_timeout"
mt 0 "mutt -Q use_ipv6" /dev/null -F "$T/rc-q.txt" -Q use_ipv6
eq "$(cat "$T/out.txt")" 'use_ipv6 is unset' "mutt -Q use_ipv6"
mt 0 "mutt -Q dotlock_program" /dev/null -F "$T/rc-q.txt" -Q dotlock_program
eq "$(cat "$T/out.txt")" "dotlock_program=\"$P/bin/mutt_dotlock\"" "mutt -Q dotlock_program with the test's configuration"
# The defaults compiled in, with a configuration of one line.
echo 'set hostname="mutt.example.invalid"' > "$T/rc-min.txt"
mt 0 "mutt -Q dotlock_program, default" /dev/null -F "$T/rc-min.txt" -Q dotlock_program
eq "$(cat "$T/out.txt")" 'dotlock_program="/opt/mutt/bin/mutt_dotlock"' "the dotlock program compiled in"
mt 0 "mutt -Q sendmail, default" /dev/null -F "$T/rc-min.txt" -Q sendmail
eq "$(cat "$T/out.txt")" 'sendmail="/usr/sbin/sendmail -oem -oi"' "the sendmail command compiled in"
mt 0 "mutt -Q ssl_force_tls, default" /dev/null -F "$T/rc-min.txt" -Q ssl_force_tls
eq "$(cat "$T/out.txt")" 'ssl_force_tls is set' "the default of ssl_force_tls"
mt 0 "mutt -Q charset, default" /dev/null -F "$T/rc-min.txt" -Q charset
echo "in the C locale: $(cat "$T/out.txt")"
# The Muttrc the depot ships, read by this mutt: no complaint.
rcfile sys
echo "source $P/share/mutt/Muttrc" >> "$T/rc-sys.txt"
mt 0 "mutt with the staged Muttrc" /dev/null -F "$T/rc-sys.txt" -Q hostname
cat "$T/err.txt"
eq "$(cat "$T/out.txt")" 'hostname="mutt.example.invalid"' "mutt -Q hostname after the staged Muttrc"
hasnot "$T/err.txt" 'Error in ' "an error in the staged Muttrc"
hasnot "$T/err.txt" 'source: errors' "an error in the staged Muttrc"

# 3. Three ways to get it wrong.
# init.c:2293 "%s: unknown variable"; mutt_query_variables() prints it to
# standard error and returns 1.
mt 1 "mutt -Q nosuchvariable" /dev/null -F "$T/rc-q.txt" -Q nosuchvariable
eq "$(cat "$T/err.txt")" 'nosuchvariable: unknown variable' "standard error of mutt -Q nosuchvariable"
eq "$(wc -c < "$T/out.txt" | tr -d ' ')" "0" "bytes on standard output of mutt -Q nosuchvariable"
# init.c:2915 "Error in %s, line %d: %s" and :2939 "source: errors in %s".
# Without a terminal mutt goes on after that and answers the query.
# The name does not begin with "no" or "inv": init.c parse_set() takes those
# off a name first (the fourth run, queue job 308, wrote "set
# nosuchvariable=1" and mutt, rightly, named "suchvariable").
printf '%s\n' 'set hostname="mutt.example.invalid"' 'set depotvariable=1' > "$T/rc-bad.txt"
mt 0 "mutt with an unknown variable in its configuration" /dev/null -F "$T/rc-bad.txt" -Q hostname
cat "$T/err.txt"
hasf "$T/err.txt" "Error in $T/rc-bad.txt, line 2: depotvariable: unknown variable" "the error for line 2 of rc-bad.txt"
hasf "$T/err.txt" "source: errors in $T/rc-bad.txt" "the summary line for rc-bad.txt"
eq "$(cat "$T/out.txt")" 'hostname="mutt.example.invalid"' "mutt -Q hostname after the error"
# init.c:3943: access() fails, "%s: %s" with strerror() through
# mutt_endwin() to standard output, exit(1).
mt 1 "mutt -F with a file that is not there" /dev/null -F "$T/rc-none.txt" -Q hostname
cat "$T/out.txt" "$T/err.txt"
hasf "$T/out.txt" "$T/rc-none.txt: " "the message for the missing configuration file"

# 4. mutt_dotlock by itself (dotlock.c: usage() exits 1; DL_EX_EXIST is 3).
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" "$P/bin/mutt_dotlock" > "$T/out.txt" 2> "$T/err.txt" || rc=$?
cat "$T/err.txt"
eq "$rc" "1" "exit status of mutt_dotlock without an argument"
eq "$(sed -n 1p "$T/err.txt")" "dotlock [Mutt ${VER} (${RELDATE})]" "the first line of mutt_dotlock's usage"
hasf "$T/err.txt" "usage: $P/bin/mutt_dotlock [-t|-f|-u|-d] [-p] [-r <retries>] file" "the usage line of mutt_dotlock"
echo "a file to lock" > "$T/m/lock-target-file.txt"
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" "$P/bin/mutt_dotlock" "$T/m/lock-target-file.txt" || rc=$?
eq "$rc" "0" "exit status of mutt_dotlock <file>"
[ -f "$T/m/lock-target-file.txt.lock" ] || { echo "SMOKE FAIL: mutt_dotlock made no $T/m/lock-target-file.txt.lock"; ls -la "$T/m"; exit 1; }
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" "$P/bin/mutt_dotlock" -r 0 "$T/m/lock-target-file.txt" || rc=$?
eq "$rc" "3" "exit status of mutt_dotlock -r 0 on a file that is locked (DL_EX_EXIST)"
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" "$P/bin/mutt_dotlock" -u "$T/m/lock-target-file.txt" || rc=$?
eq "$rc" "0" "exit status of mutt_dotlock -u"
ls -la "$T/m"
eq "$(ls "$T/m" | tr '\n' ' ')" "lock-target-file.txt " "files in $T/m after lock and unlock"
# The two other programs: a usage line each, nothing started.
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" "$P/bin/pgpewrap" > "$T/out.txt" 2> "$T/err.txt" || rc=$?
eq "$rc" "1" "exit status of pgpewrap without an argument"
# pgpewrap.c: "Command line usage: %s [flags] -- prefix [recipients]\n"
hasf "$T/err.txt" "Command line usage: $P/bin/pgpewrap [flags] -- prefix [recipients]" "the usage line of pgpewrap"
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" "$P/bin/mutt_pgpring" -x > "$T/out.txt" 2> "$T/err.txt" || rc=$?
eq "$rc" "1" "exit status of mutt_pgpring -x"
# pgppubring.c: "usage: %s [-k <key ring> | [-2 | -5] [ -s] [-S] [-f]] [hints]\n"
cat "$T/err.txt"
hasf "$T/err.txt" "usage: $P/bin/mutt_pgpring [-k <key ring> | [-2 | -5] [ -s] [-S] [-f]] [hints]" "the usage line of mutt_pgpring"
rc=0
"$PERL" "$RUN" file 60 "$T" "$H" "$PERL" -c "$P/bin/smime_keys" > "$T/out.txt" 2> "$T/err.txt" || rc=$?
cat "$T/err.txt"
eq "$rc" "0" "exit status of perl -c on the staged smime_keys"

# 5. A mail through the sendmail stand-in.
rcfile sm
printf '%s\n' 'body line of the mutt smoke test' '.a line that starts with a dot' > "$T/body-of-the-smoke-test.txt"
echo '<html><body><p>attachment line of the mutt smoke test</p></body></html>' > "$T/attachment-of-the-smoke-test.html"
# sendlib.c mutt_lookup_mime_type() reads ~/.mime.types first: the file of
# the depot stands there for this test, and "html" is in it. Without a
# mime.types mutt would call the file text/plain.
cp "$P/share/mutt/mime.types" "$H/.mime.types"
mt 0 "a mail through the sendmail stand-in" "$T/body-of-the-smoke-test.txt" -F "$T/rc-sm.txt" \
  -s "mutt smoke test through sendmail" -a "$T/attachment-of-the-smoke-test.html" -- first@example.com
cat "$T/out.txt" "$T/err.txt"
ls -la "$T/out" "$T/m"
[ -f "$T/out/args.1.txt" ] || { echo "SMOKE FAIL: the sendmail stand-in was not started"; exit 1; }
# sendlib.c mutt_invoke_sendmail(): the words of the variable, "--", the
# recipients; no -f without use_envelope_from.
eq "$(tr '\n' ' ' < "$T/out/args.1.txt")" "-oem -oi -- first@example.com " "the arguments the sendmail stand-in got"
M="$T/out/stdin.1.txt"
cat "$M"
has "$M" '^From: Smoke Test <sender@example\.invalid>$' "the From line (realname and from)"
has "$M" '^To: first@example\.com$' "the To line"
has "$M" '^Subject: mutt smoke test through sendmail$' "the Subject line"
has "$M" '^Message-ID: <[^@ ]*@mutt\.example\.invalid>$' "the Message-ID with the host name of the configuration"
has "$M" '^Date: ' "the Date line"
has "$M" '^MIME-Version: 1\.0$' "the MIME-Version line"
has "$M" '^Content-Type: multipart/mixed; boundary="' "the type of the mail with an attachment"
has "$M" '^Content-Type: text/plain; charset=us-ascii$' "the type of the body part"
has "$M" '^Content-Type: text/html; charset=us-ascii$' "the type of the attachment, from the mime.types of the depot"
has "$M" '^Content-Disposition: attachment;' "the disposition of the attachment"
has "$M" 'filename=attachment-of-the-smoke-test\.html$' "the file name of the attachment"
has "$M" '^body line of the mutt smoke test$' "the body"
has "$M" '^\.a line that starts with a dot$' "the body line with a dot"
has "$M" '^<html><body><p>attachment line of the mutt smoke test</p></body></html>$' "the attachment"
# The copy ($copy is yes by default) went to the record mailbox, which
# mutt locked and unlocked through the staged mutt_dotlock.
eq "$(grep -c '^From ' "$T/m/sent-mail" || true)" "1" "messages in the record mailbox"
has "$T/m/sent-mail" '^Subject: mutt smoke test through sendmail$' "the copy in the record mailbox"
eq "$(ls "$T/m" | tr '\n' ' ')" "lock-target-file.txt sent-mail " "files in $T/m after the mail (no lock file left)"
# A sendmail that fails: sendlib.c "Error sending message, child exited %d
# (%s)." and send.c "Could not send the message.", status 1, no copy.
mt 1 "a mail the sendmail stand-in refuses" "$T/body-of-the-smoke-test.txt" -F "$T/rc-sm.txt" \
  -s "mutt smoke test refused" -- failme@example.invalid
cat "$T/err.txt"
has "$T/err.txt" '^Error sending message, child exited 75 (' "the message for a sendmail that ended with 75"
has "$T/err.txt" '^Could not send the message\.$' "the last message of a failed send"
eq "$(tr '\n' ' ' < "$T/out/args.2.txt")" "-oem -oi -- failme@example.invalid " "the arguments of the second start of the sendmail stand-in"
eq "$(grep -c '^From ' "$T/m/sent-mail" || true)" "1" "messages in the record mailbox after the failed send"
eq "$(ls "$T/out" | tr '\n' ' ')" "args.1.txt args.2.txt stdin.1.txt stdin.2.txt " "the files of the sendmail stand-in"

# 6. SMTP to the stand-in relay.
"$PERL" "$RUN" file 3700 "$T" "$H" RUN_EXEC=1 "$PERL" $R/mutt-relay.pl "$T/port" "$T/spool" "$T/relay.log" 3600 > "$T/relay.out" 2>&1 &
BGR=$!
n=0
while [ ! -s "$T/port" ]; do
  if ! kill -0 "$BGR" 2> /dev/null || [ $n -ge 30 ]; then
    cat "$T/relay.out"
    echo "SMOKE FAIL: the stand-in relay wrote no port file within 30 seconds"
    exit 1
  fi
  sleep 1
  n=$((n + 1))
done
RPORT=$(cat "$T/port")
case "$RPORT" in
  ''|*[!0-9]*) echo "SMOKE FAIL: the port file of the relay holds [$RPORT]"; exit 1 ;;
esac
waitlisten $BGR "$RPORT" "the stand-in relay" "$T/relay.out"
onlylocal "$RPORT" "the stand-in relay"
rcfile smtp
cat >> "$T/rc-smtp.txt" << EOF
set smtp_url="smtp://127.0.0.1:$RPORT/"
unset ssl_force_tls
EOF
mt 0 "a mail through SMTP" "$T/body-of-the-smoke-test.txt" -F "$T/rc-smtp.txt" \
  -s "mutt smoke test through smtp" -- first@example.com
cat "$T/out.txt" "$T/err.txt"
[ -f "$T/spool/msg.1.env" ] || { echo "SMOKE FAIL: the relay stored no message"; cat "$T/relay.log"; exit 1; }
# smtp.c: EHLO with mutt_fqdn(), MAIL FROM:<the From address>, RCPT TO.
eq "$(tr '\n' ' ' < "$T/spool/msg.1.env")" "helo mutt.example.invalid from sender@example.invalid rcpt first@example.com " "the envelope of message 1 at the relay"
has "$T/spool/msg.1.data" '^Subject: mutt smoke test through smtp$' "the Subject at the relay"
has "$T/spool/msg.1.data" '^body line of the mutt smoke test$' "the body at the relay"
has "$T/spool/msg.1.data" '^\.a line that starts with a dot$' "the body line with a dot at the relay"
cat "$T/spool/msg.1.count"
# smtp.c smtp_data(): every line ends in CR LF, and a line that begins
# with a dot gets a second one.
has "$T/spool/msg.1.count" ' stuffed=1$' "lines sent with a stuffed dot"
nl=$(sed -n 's/^lines=\([0-9]*\) crlf=\([0-9]*\) .*/\1/p' "$T/spool/msg.1.count")
ncr=$(sed -n 's/^lines=\([0-9]*\) crlf=\([0-9]*\) .*/\2/p' "$T/spool/msg.1.count")
eq "$ncr" "$nl" "lines of message 1 that ended in CR LF (all $nl)"
waitline "$T/relay.log" '^CONN 1 ' "the relay has not logged the end of connection 1"
has "$T/relay.log" '^CONN 1 helo=mutt\.example\.invalid from=sender@example\.invalid rcpt=1 refused=0 stored=1 end=quit$' "the relay's log line of the first connection"
eq "$(grep -c '^From ' "$T/m/sent-mail" || true)" "2" "messages in the record mailbox after the SMTP mail"
# ssl_force_tls is set by default: smtp.c smtp_open() sends STARTTLS
# although the relay did not offer it, and smtp_get_resp() reports the
# answer: "SMTP session failed: %s".
rcfile force
echo "set smtp_url=\"smtp://127.0.0.1:$RPORT/\"" >> "$T/rc-force.txt"
mt 1 "a mail to a relay without STARTTLS, ssl_force_tls set" "$T/body-of-the-smoke-test.txt" -F "$T/rc-force.txt" \
  -s "mutt smoke test without tls" -- first@example.com
cat "$T/err.txt"
has "$T/err.txt" '^SMTP session failed: 500 5\.5\.2 Error: command not recognized$' "the message for the refused STARTTLS"
has "$T/err.txt" '^Could not send the message\.$' "the last message of the refused send"
waitline "$T/relay.log" '^CONN 2 ' "the relay has not logged the end of connection 2"
has "$T/relay.log" '^CONN 2 helo=mutt\.example\.invalid from=- rcpt=0 refused=0 stored=0 end=' "the relay's log line of the second connection"
eq "$(ls "$T/spool" | grep -c '\.data$' || true)" "1" "messages in the relay's spool after the refused send"
leftmail "mutt smoke test without tls" "the mail of the refused STARTTLS"

# 7. TLS. One EC key and a certificate for 127.0.0.1 that is its own
# authority, as recipes/msmtp and recipes/stunnel make theirs. The key is
# removed on every way out (stopall); the recipe ships neither.
bits
echo "prngd counts $BITS bits before the four starts of OpenSSL"
seedwait "R1, openssl req"
rc=0
"$PERL" "$RUN" file 300 "$T" "$H" "SHLIB_PATH=$OSSLLIB" "$OSSL" req -x509 -newkey ec \
  -pkeyopt ec_paramgen_curve:prime256v1 -nodes -subj /CN=127.0.0.1 \
  -addext subjectAltName=IP:127.0.0.1 -days 2 -keyout "$T/key.txt" -out "$T/cert.txt" > "$T/req.out" 2> "$T/req.err" || rc=$?
if [ "$rc" != 0 ] || [ ! -s "$T/cert.txt" ] || [ ! -s "$T/key.txt" ]; then
  cat "$T/req.out" "$T/req.err"
  echo "SMOKE FAIL: openssl req did not make the test certificate (exit $rc)"
  exit 1
fi
chmod 600 "$T/key.txt"
has "$T/cert.txt" '^-----BEGIN CERTIFICATE-----$' "the certificate of the test"
pickport 47125
TP=$PORT
cat > "$T/stunnel.conf" << EOF
foreground = yes
syslog = no
debug = 7
output = $T/stunnel.log

[relay-tls]
accept = 127.0.0.1:$TP
connect = 127.0.0.1:$RPORT
cert = $T/cert.txt
key = $T/key.txt
EOF
seedwait "R2, stunnel"
"$PERL" "$RUN" file 1800 "$T" "$H" RUN_EXEC=1 "$STUNNEL" "$T/stunnel.conf" > "$T/stunnel.out" 2>&1 &
BGS=$!
waitlisten $BGS "$TP" "the stunnel in front of the relay" "$T/stunnel.out"
onlylocal "$TP" "the stunnel in front of the relay"
# R3. smtps with the certificate in certificate_file: mutt_ssl.c
# ssl_load_certificates() and check_certificate_file() accept it, the name
# check compares the common name 127.0.0.1 (the certificate has no DNS
# name), and ssl_negotiate() reports "%s connection using %s (%s)", which
# without a terminal goes to standard error.
rcfile tls
cat >> "$T/rc-tls.txt" << EOF
set smtp_url="smtps://127.0.0.1:$TP/"
set certificate_file="$T/cert.txt"
EOF
seedwait "R3, mutt with TLS"
mt 0 "a mail through SMTP over TLS" "$T/body-of-the-smoke-test.txt" -F "$T/rc-tls.txt" \
  -s "mutt smoke test through tls" -- first@example.com
cat "$T/out.txt" "$T/err.txt"
has "$T/err.txt" '^TLSv1\.[23] connection using TLSv1\.[23] (' "the TLS line of mutt (protocol and cipher)"
[ -f "$T/spool/msg.2.env" ] || { echo "SMOKE FAIL: the relay stored no message from the TLS run"; cat "$T/relay.log" "$T/stunnel.log"; exit 1; }
eq "$(tr '\n' ' ' < "$T/spool/msg.2.env")" "helo mutt.example.invalid from sender@example.invalid rcpt first@example.com " "the envelope of message 2 at the relay"
has "$T/spool/msg.2.data" '^Subject: mutt smoke test through tls$' "the Subject of the TLS mail at the relay"
eq "$(grep -c '^From ' "$T/m/sent-mail" || true)" "3" "messages in the record mailbox after the TLS mail"
# R4. The same without the certificate: mutt_ssl.c interactive_check_cert()
# cannot ask without a terminal, "Untrusted server certificate".
rcfile tlsno
echo "set smtp_url=\"smtps://127.0.0.1:$TP/\"" >> "$T/rc-tlsno.txt"
cp /dev/null "$T/certs-empty.txt"
seedwait "R4, mutt with TLS and no certificate to trust"
mt 1 "a mail through TLS to a server whose certificate is not trusted" "$T/body-of-the-smoke-test.txt" -F "$T/rc-tlsno.txt" \
  -s "mutt smoke test untrusted" -- first@example.com
cat "$T/err.txt"
has "$T/err.txt" '^Untrusted server certificate$' "the message for the certificate that is not trusted"
has "$T/err.txt" '^Could not send the message\.$' "the last message of the refused send"
eq "$(ls "$T/spool" | grep -c '\.data$' || true)" "2" "messages in the relay's spool after the refused certificate"
leftmail "mutt smoke test untrusted" "the mail of the refused certificate"
eq "$(wc -c < "$T/certs-empty.txt" | tr -d ' ')" "0" "bytes in the empty certificate file after the refusal (nothing saved)"
eq "$(grep -c '^From ' "$T/m/sent-mail" || true)" "3" "messages in the record mailbox after the refused certificate"
bits
echo "prngd counts $BITS bits after the four starts of OpenSSL"
# stunnel: stopped by its process id; its log has the two sessions.
sleep 1
stopit $BGS "the stunnel in front of the relay" "$T/stunnel.out"
BGS=
cat "$T/stunnel.log"
has "$T/stunnel.log" 'Service \[relay-tls\] accepted connection from 127\.0\.0\.1:' "a connection in stunnel's log"
has "$T/stunnel.log" ': TLSv1\.[23] ciphersuite: ' "the TLS version in stunnel's log"
# The relay: stopped by its process id, two messages stored.
stopit $BGR "the stand-in relay" "$T/relay.out"
BGR=
eq "$STATUS" "0" "exit status of the relay after TERM"
cat "$T/relay.log" "$T/relay.out"
has "$T/relay.log" '^END term conns=[0-9]* msgs=2$' "the last line of the relay's log: two messages"
eq "$(grep -c ' stored=[1-9]' "$T/relay.log" || true)" "2" "connections in the relay's log that stored a message"
eq "$(wc -c < "$T/relay.out" | tr -d ' ')" "0" "bytes the relay wrote to its standard output and error"
eq "$(ls "$T/spool" | tr '\n' ' ')" "msg.1.count msg.1.data msg.1.env msg.2.count msg.2.data msg.2.env " "the files of the relay's spool"
for p in "$RPORT" "$TP"; do
  if netstat -an | grep "127\.0\.0\.1\.$p .*LISTEN" > /dev/null; then
    echo "SMOKE FAIL: something still listens on 127.0.0.1 port $p after the test"
    exit 1
  fi
done

# 8. The screen. A mailbox of three messages; the configuration reads the
# Muttrc of the depot. The patterns are short enough for a line of 80
# columns: the status line ("-%r-Mutt: %f [Msgs:%?M?%M/?%m%?n? New:%n?...")
# shows the mailbox as "=inbox", because it is under $folder.
cat > "$T/m/inbox" << 'EOF'
From sender@example.invalid Sat Dec 19 10:00:00 2026
Date: Sat, 19 Dec 2026 10:00:00 +0000
From: Sender Example <sender@example.invalid>
To: reader@example.invalid
Subject: mutt smoke one
Message-ID: <smoke-one@example.invalid>

body line of message one

From sender@example.invalid Sat Dec 19 10:01:00 2026
Date: Sat, 19 Dec 2026 10:01:00 +0000
From: Sender Example <sender@example.invalid>
To: reader@example.invalid
Subject: mutt smoke two
Message-ID: <smoke-two@example.invalid>

body line of message two

From sender@example.invalid Sat Dec 19 10:02:00 2026
Date: Sat, 19 Dec 2026 10:02:00 +0000
From: Sender Example <sender@example.invalid>
To: reader@example.invalid
Subject: mutt smoke three
Message-ID: <smoke-three@example.invalid>

body line of message three

EOF
rcfile idx
echo "source $P/share/mutt/Muttrc" >> "$T/rc-idx.txt"
# 8b (8a ran before the compile). The index (functions.h: j next-undeleted, k previous-undeleted,
# Return display-message, i exit the pager, d delete-message, q quit).
newpane idx
gofile idx "$PERL $RUN tty 300 $T $H TERMINFO=$TI $X -n -F $T/rc-idx.txt -f $T/m/inbox"
key "sh $T/go-idx.sh" Enter
waitpane 'Msgs:3 New:3' "the index of the test mailbox did not come up"
shot "the index"
for s in one two three; do
  eq "$(grep -c "mutt smoke $s *\$" "$T/screen.txt" || true)" "1" "index lines with the subject of message $s"
done
has "$T/screen.txt" 'q:Quit' "the help line of the index"
key j
sleep 1
key Enter
waitpane 'body line of message two' "the pager did not show message two"
shot "message two in the pager"
has "$T/screen.txt" '^Subject: mutt smoke two *$' "the Subject line in the pager"
hasnot "$T/screen.txt" 'body line of message one' "message one on the screen of the pager"
key i
waitpane 'Msgs:3 New:2' "the index did not come back with message two read"
key k
sleep 1
key d
waitpane 'Del:1' "the status line does not count a deleted message"
shot "after d on message one"
# hdrline.c, %Z: new or old, then D for a deleted message.
has "$T/screen.txt" '^ *1 [NO ]D.*mutt smoke one' "the D flag on message one"
key q
ended idx 0 "mutt on the test mailbox"
# mx.c mx_close_mailbox(): "%d kept, %d deleted.", printed again after
# endwin() by main.c (mutt_endwin(Errorbuf)).
has "$T/screen.txt" '2 kept, 1 deleted\.' "the message of mutt when it left"
cat "$T/m/inbox"
eq "$(grep -c '^From ' "$T/m/inbox" || true)" "2" "messages in the mailbox after the delete"
eq "$(grep -c '^Subject: mutt smoke one$' "$T/m/inbox" || true)" "0" "message one in the mailbox after the delete"
eq "$(grep -c '^Subject: mutt smoke two$' "$T/m/inbox" || true)" "1" "message two in the mailbox"
eq "$(grep -c '^Subject: mutt smoke three$' "$T/m/inbox" || true)" "1" "message three in the mailbox"
# copy.c mutt_copy_header(): "Status: " and "RO" for a message that was
# read.
eq "$(grep -c '^Status: RO$' "$T/m/inbox" || true)" "1" "messages marked read in the mailbox (message two)"
eq "$(ls "$T/m" | tr '\n' ' ')" "inbox lock-target-file.txt sent-mail " "files in $T/m after the index (no lock file left)"

# 9. SIGTERM (signal.c exit_handler(): endwin(), "Caught signal ", the
# number, "...  Exiting.\n", exit(0)). run.pl writes the process id of the
# mutt it started; the signal goes to that number.
# The kill below is the one of HP's sh, on purpose: it sends SIGCONT too.
cp "$T/m/inbox" "$T/inbox.before"
newpane sg
gofile sg "$PERL $RUN tty 300 $T $H TERMINFO=$TI RUN_PIDFILE=$T/mutt.pid $X -n -F $T/rc-idx.txt -f $T/m/inbox"
key "sh $T/go-sg.sh" Enter
waitpane 'Msgs:2' "the index of the mailbox of two messages did not come up"
MPID=$(cat "$T/mutt.pid")
case "$MPID" in
  ''|*[!0-9]*) echo "SMOKE FAIL: $T/mutt.pid holds [$MPID]"; exit 1 ;;
esac
kill -TERM "$MPID" || { echo "SMOKE FAIL: no process $MPID to send TERM to"; exit 1; }
ended sg 0 "mutt after SIGTERM"
has "$T/screen.txt" 'Caught signal 15\.\.\.  Exiting\.' "the line of mutt's signal handler"
pidgone "$MPID" "the mutt that got TERM"
cmp "$T/m/inbox" "$T/inbox.before" ||
  { echo "SMOKE FAIL: the mailbox changed in a mutt that was ended by TERM"; exit 1; }
eq "$(ls "$T/m" | tr '\n' ' ')" "inbox lock-target-file.txt sent-mail " "files in $T/m after TERM"
# The three sessions were panes of one tmux server; it goes now.
killpanes

# 10. What the test left behind. In its HOME: the mime.types put there,
# the history of the panes' shell, and ~/.rnd if mutt_ssl.c wrote one
# (it does only when OpenSSL had no seed). Nothing in mutt's temporary
# directory. Then everything goes, by name.
ls -la "$H" "$T/tmp"
ls -a "$H" > "$T/home.list"
for f in $(cat "$T/home.list"); do
  case "$f" in
    .|..|.mime.types|sh_history|.sh_history) ;;
    .rnd) echo "note: mutt wrote $H/.rnd: OpenSSL reported no seed at its start" ;;
    *) echo "SMOKE FAIL: the test left $f in its HOME $H"; exit 1 ;;
  esac
done
echo "== smoke test done: $(date)"
for f in .mime.types sh_history .sh_history .rnd; do
  rm -f "${H:?}/$f"
done
for f in inbox sent-mail lock-target-file.txt; do
  rm -f "${T:?}/m/$f"
done
for f in args.1.txt args.2.txt stdin.1.txt stdin.2.txt; do
  rm -f "${T:?}/out/$f"
done
for n in 1 2; do
  for s in env data count; do
    rm -f "${T:?}/spool/msg.$n.$s"
  done
done
for f in c99.out stdint-test.c stdint-test.o stdint-test.out env.out env.want \
    env.sorted env.wanted probe probe.cc probe.txt probe.err lock.tmp \
    man.raw man.err man.txt man.body muttrc.man.orig patch.out configure.out \
    make-txt2c.out ccv.txt cc-version.txt configure-options.txt conststrings.c \
    make.out nm.txt nm.err loadlist.txt staged.txt manscan.out \
    out.txt err.txt egd.txt rc-q.txt rc-min.txt rc-sys.txt rc-bad.txt rc-sm.txt \
    rc-smtp.txt rc-force.txt rc-tls.txt rc-tlsno.txt rc-idx.txt \
    body-of-the-smoke-test.txt attachment-of-the-smoke-test.html \
    port port.tmp relay.log relay.out listen.txt key.txt cert.txt req.out req.err \
    stunnel.conf stunnel.log stunnel.out certs-empty.txt screen.txt \
    go-p0.sh go-idx.sh go-sg.sh mutt.pid mutt.pid.tmp inbox.before home.list tmux.sock; do
  rm -f "${T:?}/$f"
done
cd /build/tmp
dirgone "$H"
dirgone "$T/tmp"
dirgone "$T/m"
dirgone "$T/out"
dirgone "$T/spool"
dirgone "$T"
echo "== smoke test passed: $(date)"

# ---------------------------------------------------------------------
# The gates of every depot, and the depot. The programs load libraries of
# /usr/lib only; no object of the build calls the libc printf family by
# its own name or holds a %lc (status 1), and the gate found objects to
# look at (status 2); no program reads or writes by offset with a 32-bit
# pread; no program calls the libc's iconv.
# swpackage and swlist get the TMPDIR the recipe was started with
# (recipes/automake/build.sh).
if [ -n "$TMPDIR0" ]; then
  TMPDIR=$TMPDIR0
  export TMPDIR
else
  unset TMPDIR
fi
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "FAIL: depot-deps.sh: exit $rc"
  exit 1
fi
rc=0
sh /sd/xfer/tools/depot-printf.sh -t "$SRC" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: tools/depot-printf.sh -t $SRC: exit $rc (1: an object listed above calls the libc printf family or holds %lc; 2: it found no object to look at)"
  exit 1
fi
rc=0
sh /sd/xfer/tools/depot-printf.sh "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: tools/depot-printf.sh $P: exit $rc (1: a program listed above; 2: it found no program)"
  exit 1
fi
rc=0
sh /sd/xfer/tools/depot-pread.sh "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: tools/depot-pread.sh $P: exit $rc"
  exit 1
fi
rc=0
sh /sd/xfer/tools/depot-iconv.sh "$P" || rc=$?
if [ "$rc" != 0 ]; then
  echo "FAIL: tools/depot-iconv.sh $P: exit $rc (1: a program calls the libc's iconv; 2: it found no program)"
  exit 1
fi

cp "$R/mutt.psf" "$PSF"
for cs in mutt.configure mutt.unconfigure; do
  cp "$R/$cs" /build/src/$cs
  chmod 755 /build/src/$cs
done
echo "== swpackage: $(date)"
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" @ /build/depots/mutt-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
/usr/sbin/swlist -d -l file -s "$DEPOT" > "$K/swlist-files.out" 2>&1 || {
  tail -n 20 "$K/swlist-files.out"
  echo "FAIL: swlist -d -l file -s $DEPOT"
  exit 1
}
for f in $(cat "$K/files.want"); do
  # The first field of a line is the name, whole; swlist puts a tab and
  # blanks behind it.
  if ! awk -v n="$PREFIX/$f" '$1 == n { found = 1 } END { exit found ? 0 : 1 }' "$K/swlist-files.out"; then
    grep "$PREFIX/" "$K/swlist-files.out" || true
    echo "FAIL: the depot does not list $PREFIX/$f"
    exit 1
  fi
done
# The scratch directory of the test is gone and stays gone: nothing of the
# packaging wrote into it.
if [ -d "$T" ]; then
  ls -la "$T"
  echo "FAIL: $T is there again after swpackage and swlist"
  exit 1
fi
cp /build/depots/mutt-${VER}-hppa-11.11.depot /sd/out/
ls -l /sd/out/mutt-${VER}-hppa-11.11.depot
echo BUILD_OK > /var/tmp/mutt-build.status
trap - EXIT

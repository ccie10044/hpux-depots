#!/bin/sh
# Build GNU which 2.26. HP's which stays which: it is a csh script that reads
# ~/.cshrc. This one is gwhich, a program that looks at PATH and nothing else,
# with -a for every match and an exit status that says whether all were found.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command.
trap 'echo BUILD_FAIL:$? > /var/tmp/gwhich-build.status' EXIT
VER=2.26
SRC=/build/src/which-${VER}
STAGE=/build/pkg/gwhich-${VER}
DEPOT=/build/depots/gwhich-${VER}
PSF=/build/src/gwhich.psf
P="$STAGE/opt/gwhich"
T=/build/tmp/gwhich-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# configure is run by bash: it holds a test written as [[ "2" =~ ^[0-9]+$ ]],
# and HP's sh stops there with "Syntax error at line 6459 : `=~' is not
# expected". bash is the bash depot's.
BASH=/opt/bash/bin/bash
if [ ! -x "$BASH" ]; then
  echo "REFUSE: no $BASH. Install the bash depot first."
  exit 1
fi

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/perl/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH

# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/which-${VER}.tar.gz
cd "$SRC"

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# CXX: the same configure asks a C++ compiler which flag stops it at the
# first error. Nothing of which is C++.
CONFIG_SHELL="$BASH" CC="$CC" CXX=/opt/gcc95/bin/g++ CFLAGS="-O2" \
  "$BASH" ./configure --prefix=/opt/gwhich
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Smoke test from the staged tree: two directories with a program of the same
# name, a file without an x bit, a directory, and a program only its owner
# may run.
X="$P/bin/which"
mkdir -p "$T/a/dir" "$T/b"
eq "$("$X" --version | head -1)" "GNU which v$VER, Copyright (C) 1999 - 2026 Carlo Wood." "--version"
for d in a b; do
  printf '#!/usr/bin/sh\necho %s\n' "$d" > "$T/$d/prog"
  chmod 755 "$T/$d/prog"
done
echo text > "$T/a/plain"
chmod 644 "$T/a/plain"
echo text > "$T/b/only"
chmod 700 "$T/b/only"
eq "$(PATH=$T/a:$T/b "$X" prog)" "$T/a/prog" "the first match in the path"
eq "$(PATH=$T/b:$T/a "$X" prog)" "$T/b/prog" "the first match, the path turned round"
eq "$(PATH=$T/a:$T/b "$X" -a prog | tr '\n' ' ')" "$T/a/prog $T/b/prog " "-a prints every match"
rc=0
out=$(PATH=$T/a:$T/b "$X" plain 2>&1) || rc=$?
eq "$rc|$out" "1|$X: no plain in ($T/a:$T/b)" "a file without an x bit"
rc=0
out=$(PATH=$T/a:$T/b "$X" dir 2>&1) || rc=$?
eq "$rc|$out" "1|$X: no dir in ($T/a:$T/b)" "a directory"
rc=0
out=$(PATH=$T/a "$X" prog nosuch 2> /dev/null) || rc=$?
eq "$rc|$out" "1|$T/a/prog" "two names, one of them missing"
eq "$(PATH=/nonexistent "$X" "$T/b/prog")" "$T/b/prog" "a name with a slash is taken as it is"
# A path entry that begins with a dot.
cd "$T/a"
eq "$(PATH=.:$T/b "$X" prog)" "$T/a/prog" "a dot in the path gives the full name"
eq "$(PATH=.:$T/b "$X" --show-dot prog)" "./prog" "--show-dot"
eq "$(PATH=.:$T/b "$X" --skip-dot prog)" "$T/b/prog" "--skip-dot"
cd /build/tmp
# An alias read from the standard input, as bash's "alias" prints it.
eq "$(echo "alias ll='ls -l'" | PATH=/usr/bin "$X" --read-alias ll | tr '\n\t' '| ')" "alias ll='ls -l'| /usr/bin/ls|" "--read-alias"
# Who may run it: root runs a file that has any x bit, another user needs
# one that is for him. bin is not the owner of "only".
eq "$(PATH=$T/b "$X" only)" "$T/b/only" "root, a program with the owner's x bit only"
rc=0
out=$(su bin -c "PATH=$T/b $X only" 2>&1) || rc=$?
eq "$rc|$out" "1|$X: no only in ($T/b)" "another user, a program with the owner's x bit only"
eq "$(su bin -c "PATH=$T/b $X prog")" "$T/b/prog" "another user, a program anyone may run"
# The manual through HP's man pipeline.
tbl -TX "$P/share/man/man1/which.1" 2> "$T/man.err" | neqn 2>> "$T/man.err" | nroff -man 2>> "$T/man.err" | col -bx > "$T/man.txt"
eq "$(wc -l < "$T/man.err" | tr -d ' ')" "0" "lines tbl, neqn and nroff complained about in which.1"
grep 'which - shows the full path of (shell) commands' "$T/man.txt" > /dev/null
grep -e '--skip-dot' "$T/man.txt" > /dev/null

for f in a/prog a/plain b/prog b/only man.err man.txt; do
  rm -f "${T:?}/$f"
done
rmdir "$T/a/dir" "$T/a" "$T/b" "$T"

# No program in the depot may load a library from outside /usr/lib.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# which prints with %s. This reports a format the libc does not have.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/gwhich.psf "$PSF"
for cs in gwhich.configure gwhich.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/gwhich-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/gwhich-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/gwhich-build.status
trap - EXIT

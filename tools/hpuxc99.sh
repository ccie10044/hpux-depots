#!/usr/bin/sh
# Build tools/hpuxc99.c, hpuxc99-iconv.c and hpux-fflush.c into <dir>/libhpuxc99.a with
# <cc>, and run their test.
#   hpuxc99.sh <dir> <cc> [flags...]
# The flags go to every compile: a recipe on gcc 4.6.1 gives -fno-tree-sra.
# The recipe then configures its package with
#   CPPFLAGS="-include <dir>/hpuxc99.h" LDFLAGS="-L<dir>" LIBS="-lhpuxc99"
set -e
dir=$1
cc=$2
shift 2
src=`dirname "$0"`
mkdir -p "$dir"
cp "$src/hpuxc99.c" "$src/hpux-fflush.c" "$src/hpuxc99-iconv.c" "$src/hpuxc99.h" "$src/hpuxc99-test.c" "$dir"
cd "$dir"
"$cc" -std=gnu99 -O2 "$@" -c hpuxc99.c
"$cc" -std=gnu99 -O2 "$@" -c hpuxc99-iconv.c
"$cc" -std=gnu99 -O2 "$@" -c hpux-fflush.c
rm -f libhpuxc99.a
ar rc libhpuxc99.a hpuxc99.o hpuxc99-iconv.o hpux-fflush.o
"$cc" -std=gnu99 -O2 "$@" -include "$dir/hpuxc99.h" -o hpuxc99-test hpuxc99-test.c -L"$dir" -lhpuxc99
./hpuxc99-test

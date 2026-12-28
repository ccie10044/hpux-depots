#!/usr/bin/sh
# xxhash-slow.sh <xxhash.h>: GCC 9.5 for PA-RISC takes a minute or more for
# each multiplication of 64 bits by a constant, and xxHash is made of them,
# inlined many times. The factors become volatile variables, in place.
set -e
f=$1
/opt/gsed/bin/sed -E \
  -e 's/^#( *)define (XXH_PRIME64_[1-5]|PRIME_MX[12])( +)(0x[0-9A-Fa-f]+ULL).*/static const volatile unsigned long long \2 = \4;/' \
  -e 's/^static const xxh_u64 PRIME_MX/static const volatile xxh_u64 PRIME_MX/' \
  -e 's/^static const xxh_u64 (XXH_PRIME64_[1-5]) *= *(0x[0-9A-Fa-f]+ULL);.*/static const volatile unsigned long long \1 = \2;/' \
  -e 's/^(static const volatile unsigned long long XXH_PRIME64_5 = .*)$/\1\nstatic const volatile unsigned long long slow_mx3 = 0x165667919E3779F9ULL, slow_mx4 = 0x9FB21C651E98DF25ULL, slow_p1 = 0x9E3779B1U;/' \
  -e 's/ \*= 0x165667919E3779F9ULL;/ *= slow_mx3;/' \
  -e 's/ \*= 0x9FB21C651E98DF25ULL;/ *= slow_mx4;/' \
  -e 's/acc64 \*= XXH_PRIME32_1;/acc64 *= slow_p1;/' "$f" > "$f.slow"
n=$(grep -c '^static const volatile unsigned long long XXH_PRIME64_[1-5] = 0x' "$f.slow" || true)
left=$(grep -E -c '\*=? *0x[0-9A-Fa-f]{9,}ULL' "$f.slow" || true)
if [ "$n" != 5 ] || [ "$left" != 0 ] || [ "$(grep -c 'slow_p1 = ' "$f.slow")" != 1 ]; then
  echo "xxhash-slow.sh: $f is not the text that this script knows ($n, $left)"
  exit 1
fi
cat "$f.slow" > "$f"
rm -f "$f.slow"
echo "xxhash-slow.sh: ok"

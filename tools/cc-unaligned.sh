#!/usr/bin/sh
# PA-RISC faults on a word load or store at an address that is not a multiple
# of four. Portable code copies bytes into a union with memcpy() first and
# reads the words from there. gcc 4.6.1 above -O0 replaces that copy with a
# word load from the byte pointer, and with a word store on the way out:
# OpenSSL 3.5.10's CRYPTO_ccm128_encrypt ended with a bus error that way.
# -fno-tree-sra turns the replacement off. GCC 9.5 and 15.3 do not make it.
# This compiles that copy with the given compiler and flags and runs it at
# every offset of the input and of the output. A recipe runs it on its own
# compiler and flags before it builds.
#   cc-unaligned.sh /usr/local/pa20_32/bin/gcc -O2 -fno-tree-sra
# Exit 0: every offset gave the right bytes. 1: the program died or gave
# wrong bytes. 2: it did not compile.
[ $# -ge 1 ] || { echo "usage: cc-unaligned.sh <compiler> [flags...]" >&2; exit 2; }
cc=$1
shift
d=${TMPDIR:-/var/tmp}/cc-unaligned.$$
mkdir "$d" || exit 2
cat > "$d/copy.c" << 'EOF'
#include <string.h>
typedef unsigned long long u64;
typedef unsigned char u8;
struct ctx { union { u64 u[2]; u8 c[16]; } cmac, key; };
void mix(struct ctx *ctx, const unsigned char *inp, unsigned char *out)
{
	union { u64 u[2]; u8 c[16]; } temp;
	memcpy(temp.c, inp, 16);
	ctx->cmac.u[0] ^= temp.u[0];
	ctx->cmac.u[1] ^= temp.u[1];
	temp.u[0] ^= ctx->key.u[0];
	temp.u[1] ^= ctx->key.u[1];
	memcpy(out, temp.c, 16);
}
EOF
cat > "$d/main.c" << 'EOF'
#include <stdio.h>
#include <string.h>
typedef unsigned long long u64;
typedef unsigned char u8;
struct ctx { union { u64 u[2]; u8 c[16]; } cmac, key; };
extern void mix(struct ctx *, const unsigned char *, unsigned char *);
static union { u64 align; unsigned char b[48]; } in, out;
int main(void)
{
	static struct ctx c;
	int i, io, oo, bad = 0;
	for (io = 0; io < 8; io++) {
		for (oo = 0; oo < 8; oo++) {
			for (i = 0; i < 48; i++) in.b[i] = (unsigned char)(i * 7 + io);
			for (i = 0; i < 16; i++) { c.cmac.c[i] = 0; c.key.c[i] = (unsigned char)(0xa0 + i); }
			memset(out.b, 0, sizeof(out.b));
			printf("input offset %d, output offset %d\n", io, oo);
			fflush(stdout);
			mix(&c, in.b + io, out.b + oo);
			for (i = 0; i < 16; i++)
				if (c.cmac.c[i] != in.b[io + i] ||
				    out.b[oo + i] != (unsigned char)(in.b[io + i] ^ (0xa0 + i)))
					bad = 1;
			if (bad) { printf("wrong bytes\n"); return 1; }
		}
	}
	printf("all offsets right\n");
	return 0;
}
EOF
rc=0
( cd "$d" && "$cc" "$@" -c copy.c && "$cc" "$@" -c main.c && "$cc" "$@" -o t copy.o main.o ) > "$d/cc.out" 2>&1 || rc=2
if [ $rc = 0 ]; then
	( cd "$d" && ./t > run.out 2>&1 )
	st=$?
	last=`tail -n 1 "$d/run.out"`
	if [ $st = 0 ] && [ "$last" = "all offsets right" ]; then
		echo "cc-unaligned.sh: $cc $*: ok"
	else
		echo "cc-unaligned.sh: $cc $*: status $st after \"$last\""
		rc=1
	fi
else
	echo "cc-unaligned.sh: $cc $*: did not compile"
	head -n 5 "$d/cc.out"
fi
rm -f "$d/copy.c" "$d/main.c" "$d/copy.o" "$d/main.o" "$d/t" "$d/cc.out" "$d/run.out" "$d/core"
rmdir "$d"
exit $rc

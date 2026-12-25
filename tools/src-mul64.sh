#!/bin/sh
# List the lines of C sources that multiply by a 64-bit constant.
#
# GCC 9.5 for 32-bit PA-RISC takes about a minute of CPU to turn one 64-bit
# multiplication by a constant that does not fit in 32 bits into shifts and
# additions.  A hash with dozens of them after inlining looks like a hung
# compiler: on 2026-12-24 cc1 was stopped after 22 minutes of CPU on lz4's
# lib/xxhash.c with no assembly written.  A multiplication by a variable is
# compiled at once, so the cure is a "volatile" on the constant's definition
# (recipes/lz4/xxh64-primes.patch, recipes/zstd/prime64.patch).
#
#   src-mul64.sh file...          exit 1 when a line is listed
#
# Run it on the file a compiler sits on.  It reads text and does not follow
# #if; on the output of "gcc -E" it sees what the compiler sees.  A name
# counts as a constant when one line gives it a literal over 32 bits with
# "=" or "#define" and has no "volatile".

[ $# -gt 0 ] || { echo "usage: $0 file..." >&2; exit 2; }
for f in "$@"; do
	[ -f "$f" ] || { echo "$0: no file $f" >&2; exit 2; }
done
awk '
# 1 when the literal s (digits and suffix letters) does not fit in 32 bits.
function wide(s,    d) {
	d = s
	sub(/[uUlL]+$/, "", d)
	if (d ~ /^0[xX]/) {
		d = substr(d, 3)
		sub(/^0+/, "", d)
		return length(d) > 8
	}
	if (d ~ /^0[0-7]/) return length(d) > 12
	return length(d) > 10 || (length(d) == 10 && d > "4294967295")
}
# The first literal over 32 bits in the text, or "".
function widelit(text,    t) {
	t = text
	while (match(t, /0[xX][0-9A-Fa-f]+[uUlL]*|[0-9]+[uUlL]*/)) {
		if (RSTART == 1 || substr(t, RSTART - 1, 1) !~ /[A-Za-z0-9_.]/)
			if (wide(substr(t, RSTART, RLENGTH))) return substr(t, RSTART, RLENGTH)
		t = substr(t, RSTART + RLENGTH)
	}
	return ""
}
# 1 when the line multiplies by the word w: "* w", "*= w" or "w *".
function mult(line, w,    t, p, before, after) {
	t = line
	while ((p = index(t, w)) > 0) {
		before = substr(t, 1, p - 1)
		after = substr(t, p + length(w))
		if (before !~ /[A-Za-z0-9_]$/ && after !~ /^[A-Za-z0-9_]/) {
			sub(/[ \t(]+$/, "", before)
			sub(/^[ \t)]+/, "", after)
			if (before ~ /\*=?$/ || after ~ /^\*[^\/=]|^\*$/) return 1
		}
		t = substr(t, p + length(w))
	}
	return 0
}
# First pass: the names that stand for a wide literal.
pass == 1 {
	if ($0 ~ /volatile/) next
	lit = widelit($0)
	if (lit == "") next
	line = $0
	if (line ~ /^[ \t]*#[ \t]*define[ \t]+[A-Za-z_][A-Za-z0-9_]*[ \t]/) {
		sub(/^[ \t]*#[ \t]*define[ \t]+/, "", line)
		sub(/[^A-Za-z0-9_].*$/, "", line)
		name[line] = 1
	} else if (match(line, /[A-Za-z_][A-Za-z0-9_]*[ \t]*=[ \t]*[(A-Za-z0-9_) \t]*(0[xX][0-9A-Fa-f]+|[0-9]+)[uUlL]*[ \t]*[;,]/)) {
		line = substr(line, RSTART, RLENGTH)
		sub(/[^A-Za-z0-9_].*$/, "", line)
		name[line] = 1
	}
	next
}
# Second pass: the lines that multiply by a wide literal or by such a name.
{
	hit = ""
	lit = widelit($0)
	if (lit != "" && mult($0, lit)) hit = lit
	if (hit == "")
		for (n in name)
			if (index($0, n) && mult($0, n)) { hit = n; break }
	if (hit != "") {
		t = $0
		sub(/^[ \t]+/, "", t)
		printf "%s:%d: %s: %s\n", FILENAME, FNR, hit, substr(t, 1, 100)
		bad = 1
	}
}
END { exit bad }
' pass=1 "$@" pass=2 "$@"

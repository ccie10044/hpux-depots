#!/bin/sh
# Build jq 1.8.2, the JSON processor. 11.11 has nothing that reads JSON, and
# curl and llmc both speak it.
# The regular expressions (oniguruma) and the decimal numbers (decNumber) are
# the copies in jq's archive, linked into the one program.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
trap 'echo BUILD_FAIL:$? > /var/tmp/jq-build.status' EXIT
VER=1.8.2
SRC=/build/src/jq-${VER}
STAGE=/build/pkg/jq-${VER}
DEPOT=/build/depots/jq-${VER}
PSF=/build/src/jq.psf
P="$STAGE/opt/jq"
T=/build/tmp/jq-check.$$
# GCC 9.5.0 from recipes/gcc95. jq keeps three variables per thread with
# __thread, which gcc on this target turns into calls of its own library.
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar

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
"$GTAR" -C /build/src -xzf /sd/xfer/src/jq-${VER}.tar.gz
cd "$SRC"

# Dates. The libc of 11.11 has no timegm(); jq then sets TZ aside with
# setenv(), which is not there either, and the first build stopped at
# "Unsatisfied symbols: setenv". And its strptime() reads neither a letter
# between two conversions nor two numbers that touch: for
# "%Y-%m-%dT%H:%M:%SZ", the format of jq's fromdate, and for "%Y%m%d" it
# answers NULL. hpux-time.c has both functions, as static ones that
# src/builtin.c includes, so libjq.a needs no other library for them.
cp /sd/xfer/recipes/jq-hpux-time.c src/hpux-time.c
/usr/bin/patch -p0 < /sd/xfer/recipes/jq-hpux-time.patch
grep '^#include "hpux-time.c"$' src/builtin.c > /dev/null
[ ! -f src/builtin.c.rej ]

# --disable-shared: libjq and oniguruma are archives only, so the program
# holds them and loads nothing outside /usr/lib.
# --disable-docs: the manual page comes ready made; building it needs Python.
./configure CC="$CC" CFLAGS="-O2" --prefix=/opt/jq \
  --disable-shared --enable-static --disable-docs --with-oniguruma=builtin
# For the log: byte order, and what configure found in libc and libm. A math
# function that libm lacks is a jq builtin that does not exist.
# jq has no config.h: the answers are -D words in the Makefile's DEFS.
grep '^DEFS = ' Makefile | tr ' ' '\n' | grep -E '^-D(IEEE_MC68k|IEEE_8087|WORDS_BIGENDIAN|USE_DECNUM|HAVE_TIMEGM|HAVE_GMTIME_R|HAVE_LOCALTIME_R|HAVE_STRPTIME|HAVE_SETENV|HAVE_PTHREAD_KEY_CREATE|HAVE_PTHREAD_ONCE|HAVE_MEMMEM|HAVE_TM_TM_GMT_OFF)=' | tr '\n' ' '
echo
grep '^DEFS = .*-DIEEE_MC68k=1' Makefile > /dev/null
"$MAKE" -j1
"$MAKE" install DESTDIR="$STAGE"
test -f "$P/share/man/man1/jq.1"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Run jq with the given arguments, stdin from $T/in, and give its status.
st() {
  rc=0
  "$X" "$@" < "$T/in" > "$T/out" 2> "$T/err" || rc=$?
  echo $rc
}
# Smoke test from the staged tree, in the scratch directory.
X="$P/bin/jq"
mkdir -p "$T/mod"
cd "$T"
eq "$("$X" --version)" "jq-$VER" "jq --version"
# One program of 56 expressions: numbers through jq's own conversion code on
# a big-endian CPU and through decNumber, UTF-8, regular expressions, sort
# and group (the per-thread variables), paths, reduce, recursion, dates
# without timegm(), and the C89 part of libm. The answers are those of jq
# 1.8.1 on Linux, with -a so that this file holds only ASCII.
cat > "$T/a.jq" << 'EOF'
[1.5, 0.1+0.2, 1/3, 3/2, 10/4, 1e1000, -1e1000, 1e-5+0, 123456789012, 2*3.5, 7%3, -7%3, 1e17+0, 9007199254740993+0, 0.000001+0, 1e21+0, 123456789.125+0],
100000000000000000000000000001,
[have_decnum, have_literal_numbers],
([1.1, 1e-5, 0.5, -0.25, 3, 1e3, 255] | tojson),
("1.5e3" | tonumber + 1),
("\u00e9\u4e2d\ud83d\ude00" | [length, utf8bytelength, explode, @json, @base64, @uri]),
("Hello, World" | [ascii_downcase, ascii_upcase, test("^hello"; "i"), sub("(?<w>W\\w+)"; "\(.w | ascii_upcase)!"), [match("o"; "g").offset], split(", "), ltrimstr("Hello"), .[7:], indices("o"), capture("(?<a>[A-Z])(?<rest>[a-z]+)")]),
("a,b, c" | [splits(", *")]),
("\u00e9t\u00e9 \u65e5\u672c\u8a9e" | [test("^\\p{L}+ \\p{L}+$"), ([match("\\p{L}"; "g").string] | length), gsub("\\s+"; "_"), ascii_downcase]),
([1, "a", null, true, [2], {"k": 1}] | map(type)),
(["x y", "it's", 1.5, null] | @sh),
([1, "a,b", "q\"q"] | @csv),
([1, "a\tb"] | @tsv),
("<&'\">" | @html),
("aGVsbG8=" | @base64d),
([3, 1, 2, 10, -1, 2.5, null, "b", "a", [1], {"z": 1}, true, false] | sort),
([{"a": 2, "b": "x"}, {"a": 1, "b": "y"}, {"a": 2, "b": "z"}] | [sort_by(.a), group_by(.a), unique_by(.a), min_by(.a), max_by(.b)]),
(["b", "a", "c", "a"] | [unique, index("c"), (to_entries | map(.key)), any(. == "a"), all(. == "a")]),
({"b": 1, "a": {"d": [1, 2], "c": null}} | [keys, keys_unsorted, to_entries[0], [paths], [paths(type == "number")], getpath(["a", "d", 1]), (setpath(["a", "c"]; 5) | .a.c), del(.a.d[0]), with_entries(.value |= type), tostring, (tojson | fromjson) == .]),
[range(0; 10; 3)],
[limit(3; range(100))],
(reduce range(1; 101) as $i (0; . + $i)),
[foreach range(5) as $i (0; . + $i)],
([range(100000)] | [length, add, (map(. * 2) | .[99999])]),
(def fib: if . < 2 then . else (. - 1 | fib) + (. - 2 | fib) end; [range(15) | fib]),
[1 | recurse(if . < 3 then . + 1 else empty end)],
(try error("x") catch .),
(try ("a" | tonumber) catch "not a number"),
[label $out | foreach (1, 2, 3) as $i (0; . + $i; if . > 2 then ., break $out else empty end)],
([1, [2, [3, [4]]]] | [flatten, flatten(1), walk(if type == "number" then . + 1 else . end)]),
([[1, 2], [3, 4]] | transpose),
("abc" | [.[1:2], (explode | implode), test("B"; "i"), "\(. + "d")-\(1 + 2)"]),
(null | [.a.b, (.x // "alt"), ([.[]?] | length)]),
({"k": "key", "v": 7} | {(.k): .v, "lit": 1, v}),
([{"name": "a", "value": 1}] | from_entries),
(0 | todate),
(1798070400 | [todate, (gmtime | mktime), strftime("%A %d %B %Y %H:%M:%S"), gmtime]),
("2026-12-24T10:20:30Z" | [fromdate, (strptime("%Y-%m-%dT%H:%M:%SZ") | mktime)]),
("20261224" | strptime("%Y%m%d") | mktime),
("Thursday, December 24, 2026" | strptime("%A, %B %d, %Y") | [., mktime]),
("24 Dec 2026 10:20 PM" | strptime("%d %b %Y %I:%M %p") | [., mktime]),
("2026-358" | strptime("%Y-%j") | mktime),
("2026-12-24T10:20:30+0100" | strptime("%Y-%m-%dT%H:%M:%S%z") | mktime),
(try ("24.12.2026" | strptime("%Y-%m-%d")) catch .),
(1798107630 | strftime("%j %U %a %b %e %H:%M:%S %Y")),
([2026,11,24,10,20,30.5,0,0] | mktime),
([2026,13,1,0,0,0,0,0] | todate),
(now | type),
[pow(2; 10), (16 | sqrt), (3.7 | floor), (3.2 | ceil), (-2.5 | fabs), (100 | log10), (1 | exp | log), fmod(7; 3), (0 | sin), (0 | cos)],
([{"a": [1, 2]} | tostream]),
fromstream({"a": [1, 2]} | tostream),
("  x " | trim),
(-5 | abs),
({"a": 1, "b": {"c": 2, "d": 3}} | pick(.b.c)),
([1, 2, 3] | [first, last, nth(1), (.[1:] | length), IN(2), (map(select(. > 1)))]),
"done"
EOF
cat > "$T/a.want" << 'EOF'
[1.5,0.30000000000000004,0.3333333333333333,1.5,2.5,1E+1000,-1E+1000,1e-05,123456789012,7,1,-1,1e+17,9007199254740992,1e-06,1e+21,123456789.125]
100000000000000000000000000001
[true,true]
"[1.1,0.00001,0.5,-0.25,3,1E+3,255]"
1501
[3,9,[233,20013,128512],"\"\u00e9\u4e2d\ud83d\ude00\"","w6nkuK3wn5iA","%C3%A9%E4%B8%AD%F0%9F%98%80"]
["hello, world","HELLO, WORLD",true,"Hello, WORLD!",[4,8],["Hello","World"],", World","World",[4,8],{"a":"H","rest":"ello"}]
["a","b","c"]
[true,6,"\u00e9t\u00e9_\u65e5\u672c\u8a9e","\u00e9t\u00e9 \u65e5\u672c\u8a9e"]
["number","string","null","boolean","array","object"]
"'x y' 'it'\\''s' 1.5 null"
"1,\"a,b\",\"q\"\"q\""
"1\ta\\tb"
"&lt;&amp;&apos;&quot;&gt;"
"hello"
[null,false,true,-1,1,2,2.5,3,10,"a","b",[1],{"z":1}]
[[{"a":1,"b":"y"},{"a":2,"b":"x"},{"a":2,"b":"z"}],[[{"a":1,"b":"y"}],[{"a":2,"b":"x"},{"a":2,"b":"z"}]],[{"a":1,"b":"y"},{"a":2,"b":"x"}],{"a":1,"b":"y"},{"a":2,"b":"z"}]
[["a","b","c"],2,[0,1,2,3],true,false]
[["a","b"],["b","a"],{"key":"b","value":1},[["b"],["a"],["a","d"],["a","d",0],["a","d",1],["a","c"]],[["b"],["a","d",0],["a","d",1]],2,5,{"b":1,"a":{"d":[2],"c":null}},{"b":"number","a":"object"},"{\"b\":1,\"a\":{\"d\":[1,2],\"c\":null}}",true]
[0,3,6,9]
[0,1,2]
5050
[0,1,3,6,10]
[100000,4999950000,199998]
[0,1,1,2,3,5,8,13,21,34,55,89,144,233,377]
[1,2,3]
"x"
"not a number"
[3]
[[1,2,3,4],[1,2,[3,[4]]],[2,[3,[4,[5]]]]]
[[1,3],[2,4]]
["b","abc",true,"abcd-3"]
[null,"alt",0]
{"key":7,"lit":1,"v":7}
{"a":1}
"1970-01-01T00:00:00Z"
["2026-12-24T00:00:00Z",1798070400,"Thursday 24 December 2026 00:00:00",[2026,11,24,0,0,0,4,357]]
[1798107630,1798107630]
1798070400
[[2026,11,24,0,0,0,4,357],1798070400]
[[2026,11,24,22,20,0,4,357],1798150800]
1798070400
1798107630
"date \"24.12.2026\" does not match format \"%Y-%m-%d\""
"358 51 Thu Dec 24 10:20:30 2026"
1798107630
"2027-02-01T00:00:00Z"
"number"
[1024,4,3,4,2.5,2,1,1,0,1]
[[["a",0],1],[["a",1],2],[["a",1]],[["a"]]]
{"a":[1,2]}
"x"
5
{"b":{"c":2}}
[1,3,2,2,false,[2,3]]
"done"
EOF
rc=0
"$X" -n -c -a -f "$T/a.jq" > "$T/a.got" 2> "$T/a.err" || rc=$?
if [ "$rc" != 0 ] || ! cmp -s "$T/a.got" "$T/a.want"; then
  cat "$T/a.err"
  echo "SMOKE FAIL: a.jq (exit $rc); want on the left, got on the right"
  diff "$T/a.want" "$T/a.got" || true
  exit 1
fi
echo "a.jq: `grep -c . "$T/a.got"` answers as expected"
# time_t has 32 bits on 11.11. A date after 2038-01-19 is refused and not
# wrapped; jq on a 64-bit system answers 2208988800 here.
eq "$("$X" -n -r 'try ("2040-01-01T00:00:00Z" | fromdate) catch .')" "invalid gmtime representation" "fromdate of a date after 2038"
# Without -a the same characters come out as UTF-8.
"$X" -n -r '"\u00e9\u4e2d"' > "$T/out"
printf '\303\251\344\270\255\n' > "$T/want"
cmp "$T/out" "$T/want"

# The command line.
eq "$(echo '{"b":1,"a":[1,2]}' | "$X" -S -c .)" '{"a":[1,2],"b":1}' "-S"
eq "$("$X" -n -c --arg x hello --argjson y '{"k":[1]}' '[$x, $y.k[0], $ARGS.named.x]')" '["hello",1,"hello"]' "--arg and --argjson"
eq "$(printf '1 2\n3' | "$X" -s -c .)" "[1,2,3]" "-s"
eq "$(printf '1 2 3' | "$X" -n -c '[inputs]')" "[1,2,3]" "inputs"
eq "$(printf 'a\nb\n' | "$X" -R -s -c 'split("\n")')" '["a","b",""]' "-R -s"
eq "$(echo '["a b",1]' | "$X" -r '.[]' | tr '\n' '|')" "a b|1|" "-r"
eq "$(echo '{"a":[1,{"b":null}]}' | "$X" --indent 1 . | tr '\n' '|')" '{| "a": [|  1,|  {|   "b": null|  }| ]|}|' "--indent 1"
eq "$(echo '{"a":[1,2]}' | "$X" -c --stream . | tr '\n' ' ')" '[["a",0],1] [["a",1],2] [["a",1]] [["a"]] ' "--stream"
eq "$(JQ_SMOKE=from-env "$X" -n -c '[$ENV.JQ_SMOKE, env.JQ_SMOKE]')" '["from-env","from-env"]' "the environment"
case "$("$X" -n -C -c '{"a":1}' | tr '\033' '^')" in
  *'^['*) ;;
  *) echo "SMOKE FAIL: -C printed no colour"; exit 1 ;;
esac
# A module, found through -L by a full and by a relative path.
echo 'def twice: . * 2;' > "$T/mod/m.jq"
eq "$("$X" -n -L "$T/mod" 'import "m" as m; 21 | m::twice')" "42" "import from -L"
eq "$("$X" -n -L mod 'include "m"; 4 | twice')" "8" "include from a relative -L"
echo '[1,2]' > "$T/f.json"
eq "$("$X" -n -c --slurpfile s "$T/f.json" --rawfile r "$T/f.json" '[$s, $r]')" '[[[1,2]],"[1,2]\n"]' "--slurpfile and --rawfile"
eq "$("$X" -c 'input_filename' f.json)" '"f.json"' "input_filename"
# Exit statuses, and where the messages go.
echo false > "$T/in"
eq "$(st -e .)" "1" "-e with false"
echo '{' > "$T/in"
rc=$(st .)
[ "$rc" != 0 ] && grep 'parse error' "$T/err" > /dev/null ||
  { cat "$T/err"; echo "SMOKE FAIL: a broken JSON text: exit $rc"; exit 1; }
eq "$(st -n '}')" "3" "a program that does not compile"
grep 'syntax error' "$T/err" > /dev/null
eq "$(st -n 'error("boom")')" "5" "error"
grep 'boom' "$T/err" > /dev/null
eq "$(st -n '"bye\n" | halt_error(7)')" "7" "halt_error(7)"
eq "$(cat "$T/err")" "bye" "halt_error text on stderr"
# 20,000 objects in one line of 787 KB: read, written again the same, and
# summed.
awk 'BEGIN { printf "["; for (i = 0; i < 20000; i++) printf "%s{\"i\":%d,\"s\":\"line %d\",\"f\":%d.5}", (i ? "," : ""), i, i, i; print "]" }' > "$T/big.json"
"$X" -c . "$T/big.json" | cmp - "$T/big.json"
eq "$("$X" -c '[(map(.i) | add), (map(.f) | add), (sort_by(-.i) | .[0].i), (group_by(.i % 7) | map(length)), (map(select(.s | test("9999$"))) | length), (.[12345] | tojson)]' "$T/big.json")" \
  '[199990000,200000000,19999,[2858,2857,2857,2857,2857,2857,2857],2,"{\"i\":12345,\"s\":\"line 12345\",\"f\":12345.5}"]' "sums over the large file"
# For the notes: the math builtins that this libm leaves out.
miss=
for f in round trunc cbrt exp2 exp10 expm1 log1p log2 logb gamma lgamma tgamma \
    rint nearbyint significand drem ceil floor sqrt asinh acosh atanh; do
  "$X" -n "1 | $f" > /dev/null 2>&1 || miss="$miss $f"
done
echo "NOTE: math builtins that are not defined in this build:${miss:- none}"
echo "builtins: `"$X" -n 'builtins | length'`"
cd "$SRC"
rm -f "$T/a.jq" "$T/a.want" "$T/a.got" "$T/a.err" "$T/in" "$T/out" "$T/err" "$T/want"
rm -f "$T/mod/m.jq" "$T/f.json" "$T/big.json"
rmdir "$T/mod" "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# jq's sources hold no C99-only printf format, and jq is not linked with
# hpuxc99.c. This reports a program that holds one and calls the libc printf
# family.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/jq.psf "$PSF"
for cs in jq.configure jq.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/jq-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/jq-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/jq-build.status
trap - EXIT

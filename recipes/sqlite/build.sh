#!/bin/sh
# Build the sqlite3 command-line program, 3.55.0, from the two files of the
# amalgamation. HP-UX 11.11 ships no SQL database.
# The program is linked with GNU readline from recipes/readline: on a
# terminal a line can be edited, a keyword completed with the Tab key, and
# the lines of earlier sessions called back.
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
SOCK=sqlite-check.$$
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/usr/local/bin/tmux
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/sqlite-build.status; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT
VER=3.55.0
# The archive's name carries the version as seven digits.
NUM=3550000
SRC=/build/src/sqlite-autoconf-${NUM}
STAGE=/build/pkg/sqlite-${VER}
DEPOT=/build/depots/sqlite-${VER}
PSF=/build/src/sqlite.psf
P="$STAGE/opt/sqlite"
T=/build/tmp/sqlite-check.$$
# GCC 9.5.0 from recipes/gcc95.
CC=/opt/gcc95/bin/gcc
GTAR=/build/tools/gtar
# libreadline.a of recipes/readline: from the stage until that depot is
# installed. It goes into the program, which then needs no depot.
RL=/build/pkg/readline-8.3/opt/readline
[ -f "$RL/lib/libreadline.a" ] || RL=/opt/readline
if [ ! -f "$RL/lib/libreadline.a" ] || [ ! -f "$RL/include/readline/readline.h" ]; then
  echo "REFUSE: no libreadline.a. Build the readline recipe first."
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
# HP's sh exports COLUMNS and LINES; the pane of the check below would take
# them for its size. "|| true": unset of an unset variable returns 1.
unset COLUMNS LINES TMUX TMUX_PANE || true
[ -x "$TM" ]
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/sqlite-autoconf-${NUM}.tar.gz
cd "$SRC"
grep "^#define SQLITE_VERSION  *\"$VER\"\$" sqlite3.h > /dev/null
mkdir -p "$T"

# The archive's configure is a Tcl-like script that first compiles its own
# interpreter. The program is two C files, and this compiles them.
# _FILE_OFFSET_BITS=64: a database file may pass 2 GB.
# SQLITE_THREADSAFE=0: the program has one thread, and no library is shipped.
# SQLITE_OMIT_LOAD_EXTENSION: no dlopen; 11.11 loads with shl_load.
# The rest is what upstream's own build turns on for the program.
DEF="-D_LARGEFILE_SOURCE -D_FILE_OFFSET_BITS=64 -DSQLITE_THREADSAFE=0 -DSQLITE_OMIT_LOAD_EXTENSION"
DEF="$DEF -DSQLITE_DQS=0 -DSQLITE_ENABLE_FTS4 -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_RTREE"
DEF="$DEF -DSQLITE_ENABLE_EXPLAIN_COMMENTS -DSQLITE_ENABLE_UNKNOWN_SQL_FUNCTION"
DEF="$DEF -DSQLITE_ENABLE_STMTVTAB -DSQLITE_ENABLE_DBPAGE_VTAB -DSQLITE_ENABLE_DBSTAT_VTAB"
DEF="$DEF -DSQLITE_ENABLE_BYTECODE_VTAB -DSQLITE_ENABLE_OFFSET_SQL_FUNC"
# The longest path is FILENAME_MAX in sqlite, and HP's <stdio.h> has 14 for
# that. Built so, getcwd() and readlink() were given 14 bytes: a database
# named without its directory did not open ("unable to open database file"),
# nor did one behind a symbolic link to a longer name. PATH_MAX is 1023 here.
DEF="$DEF -DSQLITE_MAX_PATHLEN=1024"
# The same 14 cut the name of the output file that .show prints.
sed 's/^  char outfile\[FILENAME_MAX\];/  char outfile[1024];/' shell.c > shell.c.new
if [ "$(grep -c '^  char outfile\[1024\];' shell.c.new)" != 1 ] || grep '^  char outfile\[FILENAME_MAX' shell.c.new; then
  echo "FAIL: shell.c declares outfile in another way than 3.55.0 did"
  exit 1
fi
mv shell.c.new shell.c
# The SQL math functions call the C library's. Those of C99 are tried here:
# with all of them in libm the full set is built, and without, the set that
# C89 has.
cat > "$T/m.c" << 'EOF'
#include <math.h>
double a[6];
int main(int argc, char **argv)
{
	double x = argc;
	a[0] = trunc(x); a[1] = log2(x); a[2] = acosh(x);
	a[3] = asinh(x); a[4] = atanh(x / 2); a[5] = log10(x);
	return a[0] != 1.0;
}
EOF
if "$CC" -o "$T/m" "$T/m.c" -lm && "$T/m"; then
  echo "libm has the C99 functions sqlite asks for"
  DEF="$DEF -DSQLITE_ENABLE_MATH_FUNCTIONS"
else
  echo "libm lacks a C99 function sqlite asks for: math functions without them"
  DEF="$DEF -DSQLITE_ENABLE_MATH_FUNCTIONS -DSQLITE_HAVE_C99_MATH_FUNCS=0 -DHAVE_LOG2=0"
fi
rm -f "$T/m.c" "$T/m"
# shell.c calls strtoll(), setenv() and unsetenv(), which the 11.11 libc does
# not have: the link stopped at "Unsatisfied symbols". hpux-compat.c has the
# three. shell.c is given their declarations, because a call to a function it
# has no declaration for returns an int, and strtoll() returns 64 bits.
cp /sd/xfer/recipes/sqlite-hpux-compat.c hpux-compat.c
cat > hpux-compat.h << 'EOF'
long long strtoll(const char *, char **, int);
int setenv(const char *, const char *, int);
int unsetenv(const char *);
EOF
echo "cc: $CC -O2 $DEF"
date
"$CC" -O2 $DEF -c sqlite3.c -o sqlite3.o
date
# HAVE_READLINE: the shell reads its lines with readline() and keeps them in
# the file SQLITE_HISTORY names, or .sqlite_history in the home directory.
"$CC" -O2 $DEF -DHAVE_READLINE=1 -I"$RL/include" -include hpux-compat.h -c shell.c -o shell.o 2> shell.err || { cat shell.err; exit 1; }
cat shell.err
if grep 'implicit declaration of function' shell.err; then
  echo "shell.c calls a function it has no declaration for"
  exit 1
fi
"$CC" -O2 -Wall -c hpux-compat.c -o hpux-compat.o
date
# libtermcap.a is HP's, in /usr/lib, and comes after the archive that calls it.
"$CC" -o sqlite3 shell.o sqlite3.o hpux-compat.o -L"$RL/lib" -lreadline -ltermcap -lm
mkdir -p "$P/bin" "$P/share/man/man1"
cp sqlite3 "$P/bin/sqlite3"
chmod 755 "$P/bin/sqlite3"
cp sqlite3.1 "$P/share/man/man1/sqlite3.1"
chmod 644 "$P/share/man/man1/sqlite3.1"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# Run SQL from file $1 on database $2 and compare with file $3.
sql() {
  rc=0
  "$X" -batch "$2" < "$1" > "$T/got" 2>&1 || rc=$?
  if [ "$rc" != 0 ] || ! cmp -s "$T/got" "$3"; then
    echo "SMOKE FAIL: $1 (exit $rc); want on the left, got on the right"
    diff "$3" "$T/got" || true
    exit 1
  fi
}
# Smoke test from the staged tree, in the scratch directory.
X="$P/bin/sqlite3"
cd "$T"
"$X" -version
eq "$("$X" -version | cut -d' ' -f1)" "$VER" "-version"
"$X" -batch :memory: 'PRAGMA compile_options;' | tr '\n' ' '
# ".prompt --no-color" puts NO_COLOR in the environment with setenv() and
# "--color" takes it out with unsetenv(); a command started by .shell sees it.
eq "$("$X" -batch :memory: '.prompt --no-color' '.shell echo nc=${NO_COLOR-unset}' '.prompt --color' '.shell echo nc=${NO_COLOR-unset}' | tr '\n' ' ')" \
  "nc=1 nc=unset " ".prompt --no-color and --color"
echo
# Types, 64-bit integers, reals, text, dates past 2038 on a 32-bit time_t,
# JSON, a recursive query, window functions, a rollback, and the file check.
# The answers are those of sqlite 3.46.1 on Linux, but for 1 / 3.0: since
# 3.55.0 a double is written with 17 significant digits unless fewer read
# back as the same double (3.46.1 wrote 15). sqlite works out 18 digits,
# ...3315, and rounds them once more, so the 17 end in 2 and not in 1.
cat > "$T/a.sql" << 'EOF'
CREATE TABLE t(a INTEGER PRIMARY KEY, b TEXT, c REAL, d BLOB);
INSERT INTO t VALUES (1, 'one', 1.5, x'00ff10'), (2, 'two', -22500000000.0, NULL), (9223372036854775807, 'max', 0.1, zeroblob(100000));
CREATE INDEX tb ON t(b);
SELECT a, b, c, hex(substr(d, 1, 3)), length(d) FROM t ORDER BY a;
SELECT sum(a), count(*), group_concat(b, '+') FROM t WHERE a < 10;
SELECT typeof(1), typeof(1.0), typeof('x'), typeof(x'00'), typeof(NULL);
SELECT 9223372036854775807 + 0, -9223372036854775807 - 1, 7 / 2, 7 % 3, 1 << 40, abs(-7), 0x7fffffff + 1;
SELECT 1 / 3.0, 2.5 * 4, round(2.567, 2), 1e100, -0.0 + 0, 123456789.125, CAST('3.9' AS INTEGER), CAST(3.99 AS INTEGER);
SELECT printf('%05d|%8.3f|%s|%x|%,d|%e', 42, 3.14159, 'ab', 255, 1234567, 12345.678);
SELECT upper('abc'), length('abcde'), substr('abcdef', 2, 3), replace('aXbX', 'X', '-'), instr('hello', 'll'), trim('  x  '), 'a' || 'b';
SELECT 'abc' LIKE 'A%', 'abc' GLOB 'a*', 'abc' GLOB 'A*', coalesce(NULL, 5), nullif(1, 1) IS NULL, max(1, 2, 3), min('a', 'b');
SELECT date('2026-12-24', '+7 days'), strftime('%Y-%j %H:%M:%S', 1798070400, 'unixepoch'), julianday('2000-01-01'), unixepoch('2038-01-19 03:14:08'), datetime(4102444800, 'unixepoch');
SELECT json_extract('{"a":[1,2,{"b":"x"}]}', '$.a[2].b'), json_array_length('[1,2,3]'), json('{"k": 1.50}'), json_type('[1]');
WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < 100000) SELECT count(*), sum(x) FROM c;
SELECT b, row_number() OVER (ORDER BY b), sum(a) OVER (ORDER BY b ROWS BETWEEN 1 PRECEDING AND CURRENT ROW) FROM (SELECT 1 AS a, 'x' AS b UNION ALL SELECT 2, 'y' UNION ALL SELECT 3, 'z');
BEGIN; INSERT INTO t(b) VALUES ('gone'); ROLLBACK;
SELECT count(*) FROM t;
PRAGMA integrity_check;
EOF
cat > "$T/a.want" << 'EOF'
1|one|1.5|00FF10|3
2|two|-22500000000.0||
9223372036854775807|max|0.1|000000|100000
3|2|one+two
integer|real|text|blob|null
9223372036854775807|-9223372036854775808|3|1|1099511627776|7|2147483648
0.33333333333333332|10.0|2.57|1.0e+100|0.0|123456789.125|3|3
00042|   3.142|ab|ff|1,234,567|1.234568e+04
ABC|5|bcd|a-b-|3|x|ab
1|1|0|5|1|3|a
2026-12-31|2026-358 00:00:00|2451544.5|2147483648|2100-01-01 00:00:00
x|3|{"k":1.50}|array
100000|5000050000
x|1|1
y|2|3
z|3|5
3
ok
EOF
sql "$T/a.sql" "$T/t.db" "$T/a.want"
# A double written as text reads back as the same double, and a decimal
# number that was typed comes back as typed.
eq "$("$X" -batch :memory: 'SELECT CAST(CAST(1 / 3.0 AS TEXT) AS REAL) = 1 / 3.0, CAST(CAST(0.1 + 0.2 AS TEXT) AS REAL) = 0.1 + 0.2, CAST(49.47 AS TEXT), CAST(0.1 + 0.2 AS TEXT);')" \
  "1|1|49.47|0.30000000000000004" "doubles as text and back"
# Full-text search, the R-tree, and the math functions.
cat > "$T/b.sql" << 'EOF'
CREATE VIRTUAL TABLE f USING fts5(body);
INSERT INTO f VALUES ('the quick brown fox'), ('jumps over the lazy dog'), ('quick quick slow');
SELECT group_concat(rowid) FROM (SELECT rowid FROM f WHERE f MATCH 'quick' ORDER BY rank);
SELECT count(*) FROM f WHERE f MATCH 'the NOT fox';
SELECT highlight(f, 0, '[', ']') FROM f WHERE f MATCH 'lazy';
CREATE VIRTUAL TABLE r USING rtree(id, x0, x1, y0, y1);
INSERT INTO r VALUES (1, 0, 10, 0, 10), (2, 20, 30, 20, 30), (3, 5, 25, 5, 25);
SELECT group_concat(id) FROM (SELECT id FROM r WHERE x0 <= 22 AND x1 >= 22 AND y0 <= 22 AND y1 >= 22 ORDER BY id);
SELECT sqrt(16), pow(2, 10), ceil(1.2), floor(-1.2), round(pi(), 5);
EOF
cat > "$T/b.want" << 'EOF'
3,1
1
jumps over the [lazy] dog
2,3
4.0|1024.0|2.0|-2.0|3.14159
EOF
sql "$T/b.sql" "$T/t.db" "$T/b.want"
# The file is a database to a second run, and a dump of it loads into a new
# file that dumps the same. One row holds a blob of 100,000 bytes.
eq "$("$X" -batch "$T/t.db" 'SELECT count(*), max(a) FROM t; PRAGMA integrity_check;' | tr '\n' ' ')" "3|9223372036854775807 ok " "the file, opened again"
# The same file by a name without a directory, as a new file by such a name,
# and through a symbolic link to a name of more than 14 characters.
eq "$(cd "$T" && "$X" -batch t.db 'SELECT count(*) FROM t;' 2>&1)" "3" "the file, named without its directory"
eq "$(cd "$T" && "$X" -batch a-new-database-file.db 'CREATE TABLE n(a); INSERT INTO n VALUES (8); SELECT a FROM n;' 2>&1)" "8" "a new file, named without its directory"
ln -s "$T/a-new-database-file.db" "$T/link.db"
eq "$("$X" -batch "$T/link.db" 'SELECT a FROM n;' 2>&1)" "8" "a file behind a symbolic link"
eq "$(cd "$T" && "$X" -batch :memory: '.output a-longer-output-name.txt' .show && grep '^ *output:' a-longer-output-name.txt | sed 's/^ *//')" "output: a-longer-output-name.txt" "the name .show prints"
rm -f "${T:?}/link.db" "${T:?}/a-new-database-file.db" "${T:?}/a-longer-output-name.txt"
"$X" -batch "$T/t.db" .dump > "$T/d1.sql"
"$X" -batch "$T/t2.db" < "$T/d1.sql"
"$X" -batch "$T/t2.db" .dump > "$T/d2.sql"
cmp "$T/d1.sql" "$T/d2.sql"
eq "$("$X" -batch "$T/t2.db" 'VACUUM; PRAGMA integrity_check; SELECT length(d) FROM t WHERE a > 2;' | tr '\n' ' ')" "ok 100000 " "the loaded dump after VACUUM"
# File locks: while one process is inside a write transaction, a second
# writer is refused, and the first one's row is the only one that arrives.
( echo "BEGIN IMMEDIATE;"; echo "INSERT INTO t(b) VALUES ('held');"; sleep 6; echo "COMMIT;" ) |
  "$X" -batch "$T/t.db" &
hp=$!
sleep 2
rc=0
"$X" -batch "$T/t.db" "INSERT INTO t(b) VALUES ('second');" > "$T/lock.out" 2>&1 || rc=$?
wait $hp
cat "$T/lock.out"
if [ "$rc" = 0 ]; then
  echo "SMOKE FAIL: a second writer got in while the first held its lock"
  exit 1
fi
eq "$(grep -c 'database is locked' "$T/lock.out")" "1" "the second writer's message"
eq "$("$X" -batch "$T/t.db" "SELECT group_concat(b) FROM t WHERE b IN ('held', 'second');")" "held" "rows after the two writers"
# Write-ahead log: the index of the log is a file mapped into memory.
eq "$("$X" -batch "$T/w.db" 'PRAGMA journal_mode=wal;')" "wal" "journal_mode=wal"
"$X" -batch "$T/w.db" "CREATE TABLE w(x); INSERT INTO w VALUES (1), (2), (3);"
eq "$("$X" -batch "$T/w.db" 'SELECT sum(x) FROM w; PRAGMA wal_checkpoint(TRUNCATE); PRAGMA journal_mode;' | tr '\n' ' ')" "6 0|0|0 wal " "a table in WAL mode, and a checkpoint"
eq "$("$X" -batch "$T/w.db" 'PRAGMA journal_mode=delete; PRAGMA integrity_check;' | tr '\n' ' ')" "delete ok " "back to a rollback journal"
# The program has to call the 64-bit file functions.
n=$(/usr/bin/nm "$X" | grep -c -E 'lseek64|open64' || true)
if [ "$n" = 0 ]; then
  echo "SMOKE FAIL: no 64-bit lseek or open among the program's symbols"
  exit 1
fi
# On a terminal, in a pane of a tmux server of its own, as vt100. -list: one
# value on a line, without the frame a terminal gets otherwise. The history
# goes to a file in the scratch directory, and so does anything sqlite3 looks
# for in a home directory.
#   select 6*7;                                   -> 42
#   the up arrow, 100+ put in after "select "      -> 142
#   sel and the Tab key, then 1;                   -> SELECT, and 1
# A ";" at the end of a word is tmux's own separator, hence the backslash.
"$TM" -L "$SOCK" -f /dev/null new-session -d -s s -x 80 -y 24 \
  "TERM=vt100 SQLITE_HISTORY=$T/hist HOME=$T $X -list :memory:; echo sqlite-exit-\$?; sleep 30"
sleep 3
"$TM" -L "$SOCK" send-keys -t s 'select 6*7\;' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t s Up C-a C-f C-f C-f C-f C-f C-f C-f '100+' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t s 'sel' Tab ' 1\;' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t s '.quit' Enter
sleep 2
"$TM" -L "$SOCK" capture-pane -p -t s | grep -v '^$' | sed -e 's/ *$//' -e 's/^.*> //' | sed '1,2d' > "$T/pane.out"
"$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true
cat > "$T/pane.want" << 'EOF'
select 6*7;
42
select 100+6*7;
142
SELECT  1;
1
.quit
sqlite-exit-0
EOF
if ! cmp -s "$T/pane.out" "$T/pane.want"; then
  echo "SMOKE FAIL: line editing on a terminal; want on the left, got on the right"
  diff "$T/pane.want" "$T/pane.out" || true
  exit 1
fi
eq "$(cat "$T/hist" | tr '\n' '|')" "select 6*7;|select 100+6*7;|SELECT  1;|.quit|" "the history file"
cd "$SRC"
rm -f "${T:?}/pane.out" "${T:?}/pane.want" "${T:?}/hist"
rm -f "$T/a.sql" "$T/a.want" "$T/b.sql" "$T/b.want" "$T/got" "$T/t.db" "$T/t2.db"
rm -f "$T/d1.sql" "$T/d2.sql" "$T/lock.out" "$T/w.db" "$T/w.db-wal" "$T/w.db-shm"
rmdir "$T"

# No program in the depot may load a library from outside /usr/lib: not from
# the build tree, and not from the compiler's own directory.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# sqlite formats with code of its own and is not linked with hpuxc99.c, and
# the program calls the libc printf family with plain formats. Two strings in
# it look like C99 formats to tools/depot-printf.sh and are patterns for LIKE:
# "%.zip" and "%.txt". They have to be the only ones.
# "strings -a" also prints any three printable bytes in a row out of the
# machine code: the build of 2026-12-24 had "%zu" at byte 1429689, between
# instructions and followed by a backspace, and the source has no such format.
# A string of the program ends with a null byte, so the check reads the file
# itself and takes only the runs that do.
fm=$(perl -e 'undef $/; binmode STDIN; $_ = <STDIN>; my %s; while (/([\x20-\x7e]{3,})\0/g) { my $r = $1; $s{$r} = 1 if $r =~ /%[-+ #0-9.*]*[jtz][diouxX]/; } print map { "$_ " } sort keys %s;' < "$P/bin/sqlite3")
eq "$fm" "%.txt %.zip " "strings that look like C99 printf formats"

cp /sd/xfer/recipes/sqlite.psf "$PSF"
for cs in sqlite.configure sqlite.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/sqlite-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/sqlite-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/sqlite-build.status
trap - EXIT

#!/bin/sh
# Build Lua 5.5.1: the interpreter lua, the compiler luac, liblua.a and the
# headers. C modules are loaded with dlopen().
# Run as root on ama-hpux00. Does not install into /opt; the depot does that.
set -e
VER=5.5.1
SRC=/build/src/lua-${VER}
STAGE=/build/pkg/lua-${VER}
DEPOT=/build/depots/lua-${VER}
PSF=/build/src/lua.psf
P="$STAGE/opt/lua"
T=/build/tmp/lua-check.$$
CC=/opt/gcc95/bin/gcc
MAKE=/opt/gmake/bin/make
GTAR=/build/tools/gtar
# The check types into the interpreter in a pane of a tmux server of its own.
# The tmux built on 2026-12-23 gives a pane a configured terminal
# (recipes/tmux, forkpty-hpux.patch); until that depot is installed it is in
# the stage.
TM=/build/pkg/tmux-3.8a/opt/tmux/bin/tmux
[ -x "$TM" ] || TM=/opt/tmux/bin/tmux
SOCK=lua-check.$$
LPID=""
# The status is written first: under "set -e" HP sh ends an EXIT trap at its
# first failing command. The check writes one sparse file of 5 GB and starts
# one interpreter in the background; a failed run leaves neither.
trap 'rc=$?; echo BUILD_FAIL:$rc > /var/tmp/lua-build.status; rm -f "$T/sparse"; [ -z "$LPID" ] || kill $LPID 2> /dev/null || true; "$TM" -L "$SOCK" kill-server > /dev/null 2>&1 || true' EXIT

# GCC 9.5 uses the assembler of the gcc 4.6.1 toolchain, which looks here.
if [ ! -d /wrk/pa20_32-4.6.1/lib ]; then
  mkdir -p /wrk/pa20_32-4.6.1
  ln -s /usr/local/pa20_32/lib /wrk/pa20_32-4.6.1/lib
fi
mkdir -p /build/src /build/pkg /build/depots /build/log /build/tmp
# gzip lives in /usr/contrib/bin; gtar -z needs it on PATH.
PATH="/usr/local/pa20_32/bin:/opt/gmake/bin:/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
# HP's sh puts COLUMNS and LINES in the environment, set from the size of the
# terminal it starts on, and a shell keeps the values it is started with. The
# check below runs in a pane of a tmux server started here: without this the
# pane gets the size of the terminal this build runs on, and curses takes
# those two before it asks the terminal.
# "|| true": HP sh gives status 1 to unset of a variable that is not set,
# which ends a "set -e" script when the build is started without a terminal.
unset COLUMNS LINES || true
[ -x "$TM" ]
# A rerun starts from a clean tree. The old one is kept beside it.
for d in "$SRC" "$STAGE" "$DEPOT"; do
  [ ! -d "$d" ] || mv "$d" "$d.old.$$"
done
"$GTAR" -C /build/src -xzf /sd/xfer/src/lua-${VER}.tar.gz
cd "$SRC"

# src/luaconf.h, for what the 11.11 libc does not do as C99 says. Each was
# measured with a C program on this host on 2026-12-24:
#   strtod("0x1p4") is 0, and stops at the "x";
#   printf("%a", 1.0) writes "a";
#   strftime() writes the month name for %F, the letter for %g and %G, and
#     the zone name for %z; the other C99 conversions are right.
# Lua has its own reader and writer for hexadecimal floats, which the patch
# selects, and os.date refuses the four conversions. The patch also makes
# /opt/lua the place where modules are looked for, and ".sl" the suffix of a
# C module, which is what a shared library is called on 32-bit HP-UX.
/usr/bin/patch -p0 < /sd/xfer/recipes/lua-luaconf-hpux.patch
[ "$(grep -c '^#if !defined(LUA_USE_C89) && !defined(__hpux)$' src/luaconf.h)" = 2 ]
grep '^#define LUA_ROOT	"/opt/lua/"' src/luaconf.h > /dev/null
grep 'LUA_CDIR "?.sl;" LUA_CDIR "loadall.sl;" "./?.sl"' src/luaconf.h > /dev/null
grep '^#define LUA_STRFTIMEOPTIONS	"aAbBcCdDehHIjmMnprRStTuUVwWxXyYZ%" \\$' src/luaconf.h > /dev/null
[ ! -f src/luaconf.h.rej ]

sh /sd/xfer/tools/cc-unaligned.sh "$CC" -O2
# The Makefile's own targets are for other systems; these are the variables
# its "posix" and "bsd" targets set.
#   -std=gnu99: the Makefile's choice. GCC then defines _HPUX_SOURCE, which
#     the HP headers need for mkstemp(), popen() and the rest.
#   LUA_USE_POSIX: mkstemp, popen, isatty, sigaction, _longjmp, fseeko.
#   LUA_USE_DLOPEN, -ldld, -Wl,-E: dlopen() is in libdld on 11.11, and a
#     module finds lua_pushinteger() and the rest of the API in the program
#     that loaded it only when the program exports them.
#   _REENTRANT: the HP headers declare gmtime_r(), localtime_r(), flockfile()
#     and getc_unlocked() only under it.
# src/lprefix.h sets _FILE_OFFSET_BITS to 64 itself.
#   hpux-fflush.o: io.popen() calls fflush(NULL), and that of the 11.11 libc
#     drops what was read from a pipe: a script that starts a program for each
#     line of its input got the first line only. In liblua.a as well.
cd src
"$CC" -std=gnu99 -O2 -c /sd/xfer/tools/hpux-fflush.c
"$MAKE" -j1 all CC="$CC -std=gnu99" SYSCFLAGS="-DLUA_USE_POSIX -DLUA_USE_DLOPEN" \
  MYCFLAGS="-D_REENTRANT -Dfflush=hpux_fflush" MYOBJS=hpux-fflush.o SYSLIBS="-Wl,-E -ldld" AR="ar rc" RANLIB=ranlib
cd "$SRC"

# The Makefile installs with "install -p", which is not HP's install.
mkdir -p "$P/bin" "$P/include" "$P/lib/lua/5.5" "$P/share/lua/5.5" "$P/share/man/man1"
cp src/lua src/luac "$P/bin/"
chmod 755 "$P/bin/lua" "$P/bin/luac"
for f in lua.h luaconf.h lualib.h lauxlib.h lua.hpp; do
  cp "src/$f" "$P/include/$f"
  chmod 644 "$P/include/$f"
done
cp src/liblua.a "$P/lib/liblua.a"
cp doc/lua.1 doc/luac.1 "$P/share/man/man1/"
chmod 644 "$P/lib/liblua.a" "$P/share/man/man1/lua.1" "$P/share/man/man1/luac.1"

# A failed check says which one, and what the program printed.
eq() {
  if [ "$1" != "$2" ]; then
    echo "SMOKE FAIL: $3: got [$1], want [$2]"
    exit 1
  fi
}
# The exit status of lua with these arguments; its output is in st.out and st.err.
st() {
  rc=0
  "$X" "$@" > "$T/st.out" 2> "$T/st.err" || rc=$?
  echo $rc
}
# Two files that have to be the same; the first lines of the difference if not.
same() {
  if ! cmp -s "$1" "$2"; then
    echo "SMOKE FAIL: $3; diff of what is wanted and what came:"
    diff "$1" "$2" | head -40
    exit 1
  fi
}
# Smoke test from the staged tree.
X="$P/bin/lua"
XC="$P/bin/luac"
mkdir -p "$T/mods"
cd "$T"
unset LUA_PATH LUA_CPATH LUA_INIT LUA_PATH_5_5 LUA_CPATH_5_5 LUA_INIT_5_5 || true
eq "$("$X" -v)" "Lua $VER  Copyright (C) 1994-2026 Lua.org, PUC-Rio" "lua -v"
eq "$("$XC" -v)" "Lua $VER  Copyright (C) 1994-2026 Lua.org, PUC-Rio" "luac -v"

# io.popen() between two lines of the input.
eq "$(printf '1\n2\n3\n' | "$X" -e 'local n = 0
for l in io.lines() do local p = io.popen("echo " .. l) n = n + p:read("n") p:close() end print(n)')" 6 "io.popen() while a pipe is read"

# a.lua: 50 lines of answers that Lua 5.4.8 on Linux gives as well, which is
# where a.want comes from, but for one: error() with no value is nil in 5.4
# and the string "<no error object>" in 5.5 (ldebug.c; the suite's errors.lua
# asserts it). The lines cover 64-bit integers, floats, hexadecimal floats,
# string.format through the libc printf, patterns, pack and unpack, utf8,
# tables, metatables, coroutines, errors, load, the collector, a deep
# recursion, dates in UTC, files, popen and os.execute.
cat > a.lua << 'EOF'
-- Known answers: the same on every Lua from 5.4 on that has 64-bit integers
-- and IEEE doubles. Values are written with one space between them.
local print = function(...) local t = table.pack(...) for i = 1, t.n do t[i] = tostring(t[i]) end io.write(table.concat(t, " "), "\n") end
print(math.maxinteger, math.mininteger, 1 << 62, math.maxinteger + 1 == math.mininteger)
print(7 // 2, 7 % 3, -7 // 2, -7 % 3, 7 / 2, 7.0 // 2, 1e15, 1e100, 100 / 2, math.mininteger // -1, math.mininteger % -1)
print(3 | 5, 3 ~ 5, ~0, 1 << 63, 255 >> 4, 5 // 0.0 == math.huge, -5 // 0.0 == -math.huge, 0/0 ~= 0/0, 1e308 * 10 == math.huge)
print(math.maxinteger < math.maxinteger + 0.0, math.maxinteger + 0.0 == 2^63, math.mininteger + 0.0 == -2^63, 2^53 == 2^53 + 1, 1 == 1.0, math.tointeger(2^63), math.floor(-3.5), math.floor(2^62), 3.7 // 1)
print(select(2, pcall(function() return 1 // 0 end)):find("attempt to divide by zero", 1, true) ~= nil, select(2, pcall(function() return 1 % 0 end)):find("attempt to perform 'n%0'", 1, true) ~= nil, string.format("%d", 3.0), select(2, pcall(string.format, "%d", 3.5)):find("number has no integer representation", 1, true) ~= nil)
print(math.type(1), math.type(1.0), math.type("1"), math.tointeger(3.0), math.floor(3.7), math.ceil(3.2), math.abs(-4))
print(math.fmod(7, 3), math.fmod(-7, 3), 7.0 % 3, math.max(1, 2.5), math.min(3, -1), math.ult(1, -1), math.sqrt(16), math.huge > math.maxinteger)
print(string.format("%.6f %.6f %.6f %.6f", math.sin(1), math.cos(1), math.exp(1), math.log(10)))
print(string.format("%.6f %.6f %.10f", math.log(8, 2), math.log(100, 10), math.pi), 10 // 3, 10.0 / 4, 3 * 1.5)
print(9007199254740993, math.tointeger(2^53), 0x7fffffffffffffff, 0xffffffffffffffff, 1e2, .5e1)
-- Hexadecimal floats: Lua's own reader and writer where the libc has none.
print(0x10, 0xA.8p0, 0x.1p4, tonumber("0x1p4"), tonumber("0x1.8p1"), tonumber("  0x10  "), tonumber("1e1"), tonumber("z", 36), tonumber("7", 8))
print(string.format("%a %a %a", 1.0, 10.5, 0.1), tonumber(string.format("%a", 0.1)) == 0.1, tonumber(string.format("%a", -123.456)) == -123.456)
print(string.format("%5.2f|%d|%s|%x|%X|%5s|%-5s|%05d|%+d|%g|%g|%c|%o|%e", 3.14159, 42, "hi", 255, 255, "ab", "ab", 42, 7, 1e20, 0.5, 65, 8, 12345.678))
print(string.format("%10.3f|%-10.2f|%.0f|%i|%%|%s %s", math.pi, 2.5, 0.4, -3, nil, true))
print(("x"):rep(3, ","), ("hello world"):gsub("o", "0"), ("a,b,,c"):find(",,", 1, true), ("Hello"):upper(), ("Hello"):lower(), ("abc"):reverse(), #("abc"):rep(1000))
print(("key = value"):match("^(%w+)%s*=%s*(%w+)$"), ("2026-12-24"):match("(%d+)-(%d+)-(%d+)"), ("  trim  "):match("^%s*(.-)%s*$") .. "|", ("a1b22c333"):gsub("%d+", function(d) return "<" .. #d .. ">" end))
do local t = {} for w in ("one two  three"):gmatch("%a+") do t[#t + 1] = w end print(table.concat(t, "+"), ("%bxy"):len(), ("f(a(b)c)d"):match("%b()"), ("abc"):byte(1, -1)) end
print(string.pack(">I4", 1):byte(1, -1))
print(string.pack("<i8", -2):byte(1, -1))
print(#string.pack("j", 1), #string.pack("n", 1), string.unpack("<d", string.pack("<d", 1.5)), string.unpack(">I2", "\1\2"), string.unpack("z", "abc\0def"), string.packsize("<i4i8"))
print(string.pack(">s2", "hey"):byte(1, -1))
print(utf8.char(233, 20013, 128512):byte(1, -1))
print(utf8.len("caf\xC3\xA9"), utf8.codepoint("\xC3\xA9\xE4\xB8\xAD", 1, -1), utf8.offset("a\xC3\xA9b", 3), utf8.len("\xff"), #utf8.charpattern)
do local t = {5, 2, 8, 1, 9, 3} table.sort(t) print(table.concat(t, " "), table.unpack(t, 2, 4)) table.sort(t, function(a, b) return a > b end) print(table.concat(t, " ")) table.insert(t, 1, 0) table.insert(t, 7) print(table.remove(t), table.remove(t, 1), #t, select("#", table.unpack({1, nil, 3}, 1, 3)), table.concat(table.move({1, 2, 3}, 1, 3, 2), ",")) end
do local t = setmetatable({}, {__index = function(_, k) return k * 2 end, __call = function(_, a) return a + 1 end, __tostring = function() return "T!" end, __len = function() return 42 end, __eq = function() return true end, __concat = function(a, b) return "cat" end})
  print(t[21], t(1), tostring(t), #t, t .. "x", rawlen(t), rawget(t, 1), rawequal(t, t)) end
do local function gen(n) return coroutine.wrap(function() for i = 1, n do coroutine.yield(i * i) end end) end local s = 0 for v in gen(100) do s = s + v end
  local co = coroutine.create(function(a) local b = coroutine.yield(a + 1) error("boom " .. b) end)
  print(s, coroutine.resume(co, 1)) print(coroutine.resume(co, 5)) print(coroutine.status(co), coroutine.isyieldable(), select("#", coroutine.running())) end
print(pcall(error, "msg", 0)) print(pcall(error)) print(select(2, pcall(error, {code = 2})).code, select(2, pcall(function() local x = nil; return x.y end)):find("attempt to index a nil value", 1, true) ~= nil)
print(load("return 1 + 1")(), load("x ="), select("#", load("syntax error here")), xpcall(function() error("E", 0) end, function(m) return "handled " .. m end))
do local t = {} for i = 1, 200000 do t[i] = {i, tostring(i)} end local s = 0 for i = 1, #t do s = s + t[i][1] + #t[i][2] end t = nil collectgarbage() collectgarbage()
  print(s, type(collectgarbage("count")), collectgarbage("count") < 20000, collectgarbage("isrunning")) end
do local s = {} for i = 1, 20 do s[#s + 1] = i end local function fib(n) if n < 2 then return n end return fib(n - 1) + fib(n - 2) end
  local function deep(n) if n == 0 then return 0 end return 1 + deep(n - 1) end
  print(fib(24), deep(10000), select("#", table.unpack(s)), (function(...) return select("#", ...) end)(nil, nil, nil)) end
do local x <const> = 5; local t = {} for i = 10, 1, -3 do t[#t + 1] = i end for i = 1, 3 do goto continue; t[#t + 1] = "never"; ::continue:: end print(x, table.concat(t, ","), 3 == 3.0, "10" + 5, "3" * "4", 10 .. 20, #"\u{48}\65\x41\z
     \n", "a" < "b", 1 < 1.5, math.maxinteger < math.huge, 2^31 | 0) end
print(os.time({year = 2026, month = 12, day = 24, hour = 0}), os.date("!%Y-%m-%d %H:%M:%S %a %A %b %B %j %U %W %V %u %w %y %C %e %D %R %T %p %I", 1798070400))
print(os.date("!*t", 1798070400).yday, os.date("!*t", 86399).hour, os.date("!%H:%M", 86399), os.date("!%c", 0), os.date("!%x %X", 0), type(os.clock()), type(os.time()), os.getenv("LUA_SMOKE"), os.getenv("NO_SUCH_VARIABLE_HERE"))
do local name = os.tmpname() local f = assert(io.open(name, "w")) f:write("line 1\n", 42, " ", 1.5, "\n", ("x"):rep(70000), "\n") f:close()
  f = assert(io.open(name, "r")) local a, b, c = f:read("l", "n", "n") local d = f:read("L") local e = f:read("a") print(a, b, c, #d, #e, f:read("a") == "", f:read("l"), f:seek("set", 7), f:read(2), f:seek("end")) f:close()
  local n = 0 for l in io.lines(name) do n = n + #l end print(n, io.type(f), io.type(io.stdout), io.type(42)) f = assert(io.open(name, "a+")) f:write("tail") f:seek("set") print(f:read("l"), f:seek("end"), f:setvbuf("full", 1024)) f:close()
  local new = name .. ".2" print(os.rename(name, new), io.open(name), select("#", io.open(name))) print(os.remove(new), (select(2, os.remove(new)):gsub("^.*: ", "")), select(3, os.remove(new))) end
do local p = io.popen("echo from-popen; exit 3") print(p:read("l"), p:close()) print(os.execute("exit 5")) print(os.execute("true")) print(type(os.execute()), io.write("via io.write\n") == io.stdout) end
print(#arg, arg[0] ~= nil, ...)
EOF
cat > a.want << 'EOF'
9223372036854775807 -9223372036854775808 4611686018427387904 true
3 1 -4 2 3.5 3.0 1e+15 1e+100 50.0 -9223372036854775808 0
7 6 -1 -9223372036854775808 15 true true true true
true true true true true nil -4 4611686018427387904 3.0
true true 3 true
integer float nil 3 3 4 4
1 -1 1.0 2.5 -1 true 4.0 true
0.841471 0.540302 2.718282 2.302585
3.000000 2.000000 3.1415926536 3 2.5 4.5
9007199254740993 9007199254740992 9223372036854775807 -1 100.0 5.0
16 10.5 1.0 16.0 3.0 16 10.0 35 7
0x1p+0 0x1.5p+3 0x1.999999999999ap-4 true true
 3.14|42|hi|ff|FF|   ab|ab   |00042|+7|1e+20|0.5|A|10|1.234568e+04
     3.142|2.50      |0|-3|%|nil true
x,x,x hell0 w0rld 4 HELLO hello cba 3000
key 2026 trim| a<1>b<2>c<3> 3
one+two+three 4 (a(b)c) 97 98 99
0 0 0 1
254 255 255 255 255 255 255 255
8 8 1.5 258 abc 12
0 3 104 101 121
195 169 228 184 173 240 159 152 128
4 233 4 nil 14
1 2 3 5 8 9 2 3 5
9 8 5 3 2 1
7 0 6 3 1,1,2,3
42 2 T! 42 cat 0 nil true
338350 true 2
false a.lua:32: boom 5
dead false 2
false msg
false <no error object>
2 true
2 nil 2 false handled E
20001188895 number true true
46368 10000 20 3
5 10,7,4,1 true 15 12 1020 4 true true true 2147483648
1798070400 2026-12-24 00:00:00 Thu Thursday Dec December 358 51 51 52 4 4 26 20 24 12/24/26 00:00 00:00:00 AM 12
358 23 23:59 Thu Jan  1 00:00:00 1970 01/01/70 00:00:00 number number from-env nil
line 1 42 1.5 1 70001 true nil 7 42 70015
70012 closed file file nil
line 1 70019 true
true nil 3
true No such file or directory 2
from-popen nil exit 3
nil exit 5
true exit 0
via io.write
boolean true
2 true one two
EOF
TZ=UTC0 LUA_SMOKE=from-env "$X" a.lua one two > a.out
same a.want a.out "a.lua"

# b.lua: what is Lua 5.5's own, and this port's. The first two lines of b.want
# follow the rule of lobject.c (15 digits, then 17 if those do not read back),
# worked out with a correctly rounding printf; the libc printf and strtod have
# to agree with it.
cat > b.lua << 'EOF'
-- Lua 5.5 on this libc: how floats are written and read back, which date
-- conversions are refused, and where modules are looked for.
local print = function(...) local t = table.pack(...) for i = 1, t.n do t[i] = tostring(t[i]) end io.write(table.concat(t, " "), "\n") end
-- A float is written with 15 digits, and with 17 when the 15 do not read back
-- as the same number; ".0" is added to what would look like an integer.
print(0.1, 0.1 + 0.2, 1 / 3, 2 / 3, 2^53, 2^63, math.pi, -math.pi)
print(1e15, 1e16, 1e22, 1e23, 123456789012345.0, 1234567890123456.0, 0.5, 100.0, 1e-5, 1.7976931348623157e308)
-- 20000 doubles from a fixed generator, bit pattern by bit pattern: each has
-- to come back from tostring() and from "%.17g" as the same number.
do
  local seed, bad15, bad17, notfloat = 12345, 0, 0, 0
  local function rnd() seed = seed * 6364136223846793005 + 1442695040888963407 return seed end
  for i = 1, 20000 do
    local e = ((rnd() >> 33) % 601) - 300
    local bits = ((1023 + e) << 52) | (rnd() >> 12)
    local x = string.unpack("<d", string.pack("<i8", bits))
    local back = tonumber(tostring(x))
    if back ~= x then bad15 = bad15 + 1 end
    if math.type(back) ~= "float" then notfloat = notfloat + 1 end
    if tonumber(string.format("%.17g", x)) ~= x then bad17 = bad17 + 1 end
  end
  print("round trips that fail:", bad15, bad17, notfloat)
end
-- The four strftime conversions this libc gets wrong are refused.
for _, c in ipairs({"F", "g", "G", "z"}) do
  local ok, msg = pcall(os.date, "%" .. c)
  io.write(tostring(ok), " ", tostring(msg):find("invalid conversion specifier '%" .. c .. "'", 1, true) ~= nil and "refused" or tostring(msg), "; ")
end
print(os.date("!%Ex %EX %Oy %C %e %h %R %T %u %V", 1798070400))
print(package.path)
print(package.cpath)
print(_VERSION, math.type(collectgarbage("count")), #string.pack("j", 0), #string.pack("n", 0), #string.pack("T", 0), string.pack("=I2", 1):byte(1))
EOF
cat > b.want << 'EOF'
0.1 0.30000000000000004 0.33333333333333331 0.66666666666666663 9007199254740992.0 9.2233720368547758e+18 3.1415926535897931 -3.1415926535897931
1e+15 1e+16 1e+22 1e+23 123456789012345.0 1234567890123456.0 0.5 100.0 1e-05 1.7976931348623157e+308
round trips that fail: 0 0 0
false refused; false refused; false refused; false refused; 12/24/26 00:00:00 26 20 24 Dec 00:00 00:00:00 4 52
/opt/lua/share/lua/5.5/?.lua;/opt/lua/share/lua/5.5/?/init.lua;/opt/lua/lib/lua/5.5/?.lua;/opt/lua/lib/lua/5.5/?/init.lua;./?.lua;./?/init.lua
/opt/lua/lib/lua/5.5/?.sl;/opt/lua/lib/lua/5.5/loadall.sl;./?.sl
Lua 5.5 float 8 8 4 0
EOF
TZ=UTC0 "$X" b.lua > b.out
same b.want b.out "b.lua"

# luac: the compiled file gives the same answers, the listing names the main
# function, a stripped file is smaller and runs, and a syntax error is one.
"$XC" -o a.luac a.lua
TZ=UTC0 LUA_SMOKE=from-env "$X" a.luac one two > a2.out
same a.want a2.out "a.lua compiled by luac"
eq "$("$XC" -l a.luac | grep -c '^main <a.lua:0,0>')" "1" "luac -l"
"$XC" -s -o s.luac a.lua
test $(wc -c < s.luac) -lt $(wc -c < a.luac)
TZ=UTC0 LUA_SMOKE=from-env "$X" s.luac one two > /dev/null
printf 'x = = 1\n' > bad.lua
rc=0
"$XC" -p bad.lua 2> bad.err || rc=$?
eq "$rc" "1" "exit status of luac -p on a syntax error"
grep 'bad.lua:1:' bad.err > /dev/null

# The command line, the environment and the exit status.
eq "$("$X" -e 'io.write(6 * 7, "\n")')" "42" "-e"
eq "$(st -e 'os.exit(7)')" "7" "os.exit(7)"
eq "$(st -e 'os.exit(true)')" "0" "os.exit(true)"
eq "$(st -e 'os.exit(false)')" "1" "os.exit(false)"
eq "$(st -e 'error("boom")')" "1" "exit status after an error"
grep 'boom' st.err > /dev/null
grep '^stack traceback:' st.err > /dev/null
eq "$(st no-such-script.lua)" "1" "exit status for a script that is not there"
grep 'cannot open no-such-script.lua' st.err > /dev/null
# printf, not echo: HP's echo (like dash's) makes a newline of the "\n" and
# the script would hold an unfinished string.
eq "$(printf '%s\n' 'io.write(#arg, " ", arg[1], "\n")' | "$X" - x)" "1 x" "a script on standard input"
eq "$(LUA_INIT='smoke_init = 5' "$X" -e 'print(smoke_init)')" "5" "LUA_INIT"
eq "$(LUA_INIT='smoke_init = 5' "$X" -E -e 'print(smoke_init)')" "nil" "-E"
cat > mods/m1.lua << 'EOF'
local M = {}
function M.twice(x) return 2 * x end
return M
EOF
eq "$(LUA_PATH="$T/mods/?.lua;;" "$X" -l m1 -e 'io.write(m1.twice(21), " ", package.searchpath("m1", package.path), "\n")')" \
  "42 $T/mods/m1.lua" "-l with LUA_PATH"
"$X" -W -e 'warn("careful")' 2> w.err
grep '^Lua warning: careful$' w.err > /dev/null
# The C locale leaves byte 233 alone; in Latin-1 it is a small e with an acute
# accent, and its capital is 201.
eq "$("$X" -e 'io.write(("\233"):upper():byte(), " ", tostring(os.setlocale("en_US.iso88591", "ctype") ~= nil), " ", ("\233"):upper():byte(), "\n")')" \
  "233 true 201" "os.setlocale and string.upper"

# A file offset over 32 bits: one byte behind a hole of 5 GB.
cat > big.lua << 'EOF'
local f = assert(io.open(arg[1], "w"))
io.write(f:seek("set", 5368709120), " ")
f:write("x")
io.write(f:seek("end"), " ")
f:close()
f = assert(io.open(arg[1], "r"))
io.write(f:seek("end", -1), " ", f:read(1), "\n")
f:close()
EOF
eq "$("$X" big.lua "$T/sparse")" "5368709120 5368709121 5368709120 x" "seek and read over 4 GB"
rm -f "$T/sparse"
# 32 MB in one string; 2 GB cannot be had by a 32-bit program, and Lua says so.
eq "$("$X" -e 'io.write(#string.rep("x", 32 * 1024 * 1024), "\n")')" "33554432" "a string of 32 MB"
eq "$("$X" -e 'local ok, msg = pcall(string.rep, "x", 0x7fffff00) io.write(tostring(ok), " ", tostring(msg), "\n")')" \
  "false not enough memory" "a string of 2 GB"

# SIGINT stops a running chunk with an error, as Control-C does at a terminal.
"$X" -e 'while true do end' 2> int.err &
LPID=$!
sleep 2
kill -INT $LPID
n=0
while kill -0 $LPID 2> /dev/null && [ $n -lt 10 ]; do
  sleep 1
  n=`expr $n + 1`
done
if kill -0 $LPID 2> /dev/null; then
  echo "SMOKE FAIL: lua was still running 10 seconds after SIGINT"
  exit 1
fi
rc=0
wait $LPID || rc=$?
LPID=""
eq "$rc" "1" "exit status after SIGINT"
grep 'interrupted!' int.err > /dev/null

# A C module: compiled against the staged headers, found on package.cpath as
# ./cmod.sl, loaded with dlopen(), and calling back into the interpreter that
# loaded it. Then the two ways loadlib fails.
cat > cmod.c << 'EOF'
#include "lua.h"
#include "lauxlib.h"
static int twice(lua_State *L)
{
	lua_pushinteger(L, 2 * luaL_checkinteger(L, 1));
	return 1;
}
static const luaL_Reg fn[] = { { "twice", twice }, { NULL, NULL } };
int luaopen_cmod(lua_State *L)
{
	luaL_newlib(L, fn);
	return 1;
}
EOF
"$CC" -std=gnu99 -O2 -fPIC -shared -I"$P/include" -o cmod.sl cmod.c
eq "$("$X" -e 'local m = require("cmod") io.write(m.twice(21), " ", package.searchpath("cmod", package.cpath), "\n")')" \
  "42 ./cmod.sl" "require of a C module"
eq "$("$X" -e 'local a, b, c = package.loadlib("./cmod.sl", "luaopen_nosuch") io.write(tostring(a), " ", tostring(c), "\n")')" \
  "nil init" "loadlib of a function the module does not have"
eq "$("$X" -e 'local a, b, c = package.loadlib("./a.lua", "*") io.write(tostring(a), " ", tostring(c), "\n")')" \
  "nil open" "loadlib of a file that is no library"

# The interpreter at a terminal: a pane of a tmux server that only this check
# uses, with the size given, started in the scratch directory.
pane() {
  "$TM" -L "$SOCK" capture-pane -p -t l
}
"$TM" -L "$SOCK" -f /dev/null new-session -d -s l -x 80 -y 24 -c "$T"
sleep 2
"$TM" -L "$SOCK" send-keys -t l "$X; echo lua-exit-\$?" Enter
sleep 3
"$TM" -L "$SOCK" send-keys -t l '6 * 7' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t l 'string.rep("ab", 3)' Enter
sleep 1
"$TM" -L "$SOCK" send-keys -t l 'os.exit(3)' Enter
sleep 2
pane > screen
if [ "$(grep -c "^Lua $VER  Copyright" screen)" != 1 ] || [ "$(grep -c '^42$' screen)" != 1 ] ||
   [ "$(grep -c '^ababab$' screen)" != 1 ] || [ "$(grep -c '^lua-exit-3$' screen)" != 1 ]; then
  echo "SMOKE FAIL: the interpreter at a terminal; the screen:"
  cat screen
  exit 1
fi
"$TM" -L "$SOCK" kill-server
cd "$SRC"
rm -f "$T/a.lua" "$T/a.want" "$T/a.out" "$T/b.lua" "$T/b.want" "$T/b.out" "$T/a.luac" "$T/a2.out" "$T/s.luac"
rm -f "$T/bad.lua" "$T/bad.err" "$T/st.out" "$T/st.err" "$T/w.err" "$T/big.lua" "$T/int.err"
rm -f "$T/cmod.c" "$T/cmod.sl" "$T/screen" "$T/mods/m1.lua"
# luac -l writes luac.out as well as the listing.
rm -f "$T/luac.out"
rmdir "$T/mods" "$T"

# No program in the depot may load a library from outside /usr/lib. lua and
# luac load libdld, libm and libc from there.
rc=0
deps=$(sh /sd/xfer/tools/depot-deps.sh "$P") || rc=$?
if [ -n "$deps" ] || [ "$rc" != 0 ]; then
  echo "$deps"
  echo "depot-deps.sh: exit $rc"
  exit 1
fi
# Lua writes its own messages with a formatter of its own, and gives the libc
# printf only conversions C89 has, with "ll" for its 64-bit integers.
sh /sd/xfer/tools/depot-printf.sh "$P"

cp /sd/xfer/recipes/lua.psf "$PSF"
for cs in lua.configure lua.unconfigure; do
  cp /sd/xfer/recipes/$cs /build/src/$cs
  chmod 755 /build/src/$cs
done
/usr/sbin/swpackage -s "$PSF" @ "$DEPOT"
/usr/sbin/swpackage -x media_type=tape -s "$DEPOT" \
  @ /build/depots/lua-${VER}-hppa-11.11.depot
/usr/sbin/swlist -d -s "$DEPOT"
mkdir -p /sd/out
if ! /sbin/mount | grep '^/sd/out ' >/dev/null; then
  /sbin/mount -F nfs -o vers=3,proto=tcp 10.253.253.49:/home/neil/hpux-out /sd/out
fi
cp /build/depots/lua-${VER}-hppa-11.11.depot /sd/out/
echo BUILD_OK > /var/tmp/lua-build.status
trap - EXIT

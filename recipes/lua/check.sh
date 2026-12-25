#!/usr/bin/sh
# The test suite of Lua 5.5.1 (lua-5.5.1-tests.tar.gz, from lua.org), run with
# the interpreter of the staged depot. A failing test does not fail this
# script: the result is the summary here and the log in /build/log/lua-check.log.
#
# "_U=true" is the suite's mode for an ordinary build of Lua: it leaves out
# the tests that need the internal test library (ltests.c) and the C libraries
# under libs/, and the long ones. all.lua stops at the first assertion that
# fails, so one run shows at most one failure.
name=lua-check
log=/build/log/lua-check.log
X=/build/pkg/lua-5.5.1/opt/lua/bin/lua
D=/build/src/lua-5.5.1-tests
PATH="/usr/contrib/bin:/usr/bin:/usr/sbin:/sbin"
export PATH
unset LUA_PATH LUA_CPATH LUA_INIT LUA_PATH_5_5 LUA_CPATH_5_5 LUA_INIT_5_5 SHLIB_PATH || true
[ -x "$X" ] || { echo "CHECK_FAIL:no $X" > /var/tmp/$name-build.status; exit 1; }
# Keep the log and the tree of the run before this one.
[ ! -f "$log" ] || mv "$log" "$log.prev"
[ ! -d "$D" ] || mv "$D" "$D.old.$$"
/build/tools/gtar -C /build/src -xzf /sd/xfer/src/lua-5.5.1-tests.tar.gz ||
  { echo "CHECK_FAIL:the archive did not unpack" > /var/tmp/$name-build.status; exit 1; }
cd "$D" || { echo "CHECK_FAIL:no tree $D" > /var/tmp/$name-build.status; exit 1; }
# Lines 474 to 479 of files.lua open /dev/full for writing and expect the
# flush to fail. 11.11 has no /dev/full, and this suite runs as root: on
# 2026-12-24 the open created a regular file of that name in /dev. The six
# lines are taken out before anything runs, unless the device is there, and
# nothing runs when they are not the lines expected.
if [ ! -c /dev/full ]; then
  if [ "`sed -n 474p files.lua`" != '  local f = io.output("/dev/full")' ] ||
     [ "`sed -n 479p files.lua`" != '  assert(f:close())' ] ||
     [ "`sed -n 480p files.lua`" != 'end' ]; then
    echo "CHECK_FAIL:files.lua lines 474 to 480 are not the /dev/full block" > /var/tmp/$name-build.status
    exit 1
  fi
  sed '474,479d' files.lua > files.lua.new
  mv files.lua files.lua.orig
  mv files.lua.new files.lua
  # What is left: one more open of /dev/full in files.lua, inside a block that
  # runs only in a Lua built with its internal test library (T).
  if [ "`cat *.lua | grep -c '/dev/full'`" != 2 ] ||
     [ "`sed -n 712p files.lua`" != 'if T and T.nonblock and not _port then' ] ||
     [ "`sed -n 716p files.lua`" != '  local f = io.open("/dev/full", "w")' ]; then
    echo "CHECK_FAIL:a test file still opens /dev/full" > /var/tmp/$name-build.status
    exit 1
  fi
fi
echo "=== $name: all.lua with _U=true in $D, start `date` ==="
"$X" -e "_U=true" all.lua > "$log" 2>&1
rc=$?
echo "=== $name: exit $rc at `date` ==="
echo "--- test files started: `grep -c '^testing ' "$log"`"
echo "--- the end of the log"
tail -n 14 "$log" | cut -c1-200
# all.lua stops at its first failed assertion, and files.lua is the last file
# it runs. Lines 378 and 388 of files.lua each close a stream opened for
# writing after a read from it has failed (f:read(), then f:lines()), and
# assert that the close succeeds. On 11.11 fclose() returns -1 for such a
# stream (its error flag is set; errno stays 0), so f:close() reports a
# failure there. When the run stopped at the first of them the file is run
# once more by itself with those two assertions taken out, to see what the
# rest of it finds. The result of the suite stays the first run's.
if [ "$rc" != 0 ] && grep 'files\.lua:378:' "$log" > /dev/null; then
  sed -e '378s/^  assert(f:close())$/  f:close()/' -e '388s/^  assert(f:close())$/  f:close()/' files.lua > files-hpux.lua
  if [ "`sed -n 378p files-hpux.lua`" = "  f:close()" ] && [ "`sed -n 388p files-hpux.lua`" = "  f:close()" ]; then
    "$X" -e "_soft=true; _port=true; _nomsg=true" files-hpux.lua > "$log.files" 2>&1
    echo "--- files.lua by itself, without the assertions of lines 378 and 388: exit $?"
    tail -n 8 "$log.files" | cut -c1-200
  else
    echo "--- lines 378 and 388 of files.lua are not the closes that were expected"
  fi
fi
echo "CHECK_DONE:$rc" > /var/tmp/$name-build.status

local nmap = require "nmap"
local stdnse = require "stdnse"
local string = require "string"

description = [[
The script of the smoke test of recipes/nmap. It connects to an open port,
reads the first line the server sends and gives it back in square brackets.
It is not part of the depot. The test starts it by its file name, against
127.0.0.1 and one port of its own.
]]

author = "recipes/nmap, HP-UX 11.11 depots"
license = "Same as Nmap--See https://nmap.org/book/man-legal.html"
categories = {"safe"}

portrule = function(host, port)
  return port.protocol == "tcp" and port.state == "open"
end

action = function(host, port)
  local socket = nmap.new_socket()
  socket:set_timeout(30000)
  local status, err = socket:connect(host, port)
  if not status then
    return "connect failed: " .. tostring(err)
  end
  local ok, data = socket:receive_lines(1)
  socket:close()
  if not ok then
    return "receive failed: " .. tostring(data)
  end
  local line = string.match(data, "^[^\r\n]*")
  -- nmap.fetchfile looks for a data file the way the scripts of the release
  -- do; hpux.patch gives it a buffer longer than 14 characters.
  local file = nmap.fetchfile("nselib/data/passwords.lst")
  local lines = {
    stdnse.output_table and "stdnse is loaded" or "stdnse is not loaded",
    ("first line: [%s] of %d characters"):format(line, #line),
    "data file: " .. (file and "found" or "not found"),
  }
  return "\n" .. table.concat(lines, "\n")
end

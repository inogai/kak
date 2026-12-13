#!/usr/bin/env luajit
-- Atomic MRU recent-files tracker for Kakoune.
-- Module API: M.update_list(existing, path, limit) -> new_list
-- CLI: luajit .kak/lua/mru.lua <file-path>

local ffi = require("ffi")
pcall(ffi.cdef, "int getpid(void);")

local M = {}

local function default_state_dir()
  local xdg = os.getenv("XDG_STATE_HOME")
  if xdg and xdg ~= "" then return xdg end
  return (os.getenv("HOME") or ".") .. "/.local/state/kak"
end

function M.update_list(existing, path, limit)
  limit = limit or 200
  local out = { path }
  local n = 1
  for i = 1, #existing do
    local item = existing[i]
    if item ~= "" and item ~= path then
      n = n + 1
      out[n] = item
      if n >= limit then break end
    end
  end
  return out
end

local function run_cli(path)
  if not path or path == "" then os.exit(0) end
  local f_check = io.open(path, "r")
  if not f_check then os.exit(0) end
  f_check:close()

  local state_dir = default_state_dir()
  os.execute("mkdir -p '" .. state_dir:gsub("'", "'\\''") .. "'")

  local hist = state_dir .. "/recent-files"
  local existing = {}
  local hf = io.open(hist, "r")
  if hf then
    for line in hf:lines() do
      existing[#existing + 1] = line
    end
    hf:close()
  end

  local pid = 0
  local ok_pid, res_pid = pcall(function() return ffi.C.getpid() end)
  if ok_pid and res_pid then pid = tonumber(res_pid) or 0 end
  math.randomseed(os.time() + pid * 997 + math.floor(os.clock() * 1e6))

  local updated = M.update_list(existing, path, 200)
  local tmp = string.format("%s.tmp.%d.%d", hist, pid, math.random(100000, 999999))
  local wf = io.open(tmp, "w")
  if wf then
    wf:write(table.concat(updated, "\n"), "\n")
    wf:close()
    local ok = os.rename(tmp, hist)
    if not ok then
      os.remove(tmp)
    end
  end
end

if not pcall(debug.getlocal, 4, 1) then
  run_cli(arg[1])
end

return M

#!/usr/bin/env luajit
-- Atomic MRU recent-files tracker for Kakoune.
-- Module API: M.update_list(existing, path, limit) -> new_list
-- CLI: luajit .kak/lua/mru.lua <file-path>

local M = {}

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

  local state_dir = os.getenv("XDG_STATE_HOME")
  if not state_dir or state_dir == "" then
    state_dir = (os.getenv("PWD") or ".") .. "/.sandbox/xdg/state"
  end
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

  local updated = M.update_list(existing, path, 200)
  local tmp = hist .. ".tmp." .. tostring(os.time())
  local wf = io.open(tmp, "w")
  if wf then
    wf:write(table.concat(updated, "\n"), "\n")
    wf:close()
    os.rename(tmp, hist)
  end
end

if not pcall(debug.getlocal, 4, 1) then
  run_cli(arg[1])
end

return M

#!/usr/bin/env luajit
-- Stateless per-directory session persistence for Kakoune (like persistence.nvim):
--   save <state_dir> <cwd> <active_buf> <buf1> <buf2> ...
--   restore <state_dir> <cwd>

local M = {}

local function djb2_hex(str)
  local hash = 5381
  for i = 1, #str do
    hash = (hash * 33 + str:byte(i)) % 4294967296
  end
  return string.format("%08x", hash)
end

function M.kak_quote(s)
  return "'" .. tostring(s or ""):gsub("'", "''") .. "'"
end

function M.session_key(cwd)
  cwd = tostring(cwd or ""):gsub("/+$", "")
  if cwd == "" then cwd = "/" end
  local base = cwd:match("([^/]+)$") or "root"
  base = base:gsub("[^%w_%-]", "_")
  return base .. "_" .. djb2_hex(cwd)
end

function M.session_path(state_dir, cwd)
  return state_dir .. "/sessions/" .. M.session_key(cwd) .. ".list"
end

function M.is_real_file(path, exists_fn)
  if not path or path == "" then return false end
  if path:match("^%*.*%*$") then return false end
  if exists_fn then
    return exists_fn(path)
  end
  local f = io.open(path, "r")
  if f then
    f:close()
    return true
  end
  return false
end

local function normalize_path(cwd, path)
  if not path or path == "" then return path end
  if path:sub(1, 1) == "/" then return path end
  cwd = tostring(cwd or ""):gsub("/+$", "")
  if cwd == "" then return path end
  return cwd .. "/" .. path
end

function M.save_session(state_dir, cwd, active_buf, buflist, exists_fn)
  local seen = {}
  local files = {}
  for _, raw in ipairs(buflist or {}) do
    if raw and raw ~= "" and not raw:match("^%*.*%*$") then
      local full = normalize_path(cwd, raw)
      if not seen[full] and M.is_real_file(full, exists_fn) then
        seen[full] = true
        files[#files + 1] = full
      end
    end
  end
  -- Never overwrite a saved session with an empty buffer list (e.g. quitting from *dashboard*)
  if #files == 0 then return 0 end

  local active_full = ""
  if active_buf and active_buf ~= "" and not active_buf:match("^%*.*%*$") then
    local cand = normalize_path(cwd, active_buf)
    if seen[cand] then active_full = cand end
  end
  if active_full == "" then active_full = files[1] end

  os.execute("mkdir -p " .. "'" .. (state_dir .. "/sessions"):gsub("'", "'\\''") .. "'")
  local spath = M.session_path(state_dir, cwd)
  local tmp = spath .. ".tmp." .. tostring(math.random(100000, 999999))
  local f = io.open(tmp, "w")
  if not f then return 0 end
  f:write("ACTIVE\t" .. active_full .. "\n")
  for _, p in ipairs(files) do
    f:write(p .. "\n")
  end
  f:close()
  os.rename(tmp, spath)
  return #files
end

function M.build_restore_cmd(state_dir, cwd, exists_fn)
  local spath = M.session_path(state_dir, cwd)
  local f = io.open(spath, "r")
  if not f then
    return "echo -markup '{Information}No saved session for this directory'"
  end

  local active = nil
  local files = {}
  local seen = {}
  for line in f:lines() do
    local act = line:match("^ACTIVE\t(.+)$")
    if act then
      active = act
    elseif line ~= "" and not seen[line] and M.is_real_file(line, exists_fn) then
      seen[line] = true
      files[#files + 1] = line
    end
  end
  f:close()

  if #files == 0 then
    return "echo -markup '{Information}No saved session files found for this directory'"
  end

  local cmds = {}
  for _, p in ipairs(files) do
    cmds[#cmds + 1] = "edit -existing " .. M.kak_quote(p)
  end
  if active and seen[active] then
    cmds[#cmds + 1] = "edit -existing " .. M.kak_quote(active)
  end
  cmds[#cmds + 1] = "try %{ delete-buffer *dashboard* }"
  cmds[#cmds + 1] = string.format(
    "echo -markup '{Information}Restored %d buffer%s'",
    #files,
    #files == 1 and "" or "s"
  )
  return table.concat(cmds, "\n")
end

-- CLI entrypoint
if arg and arg[0] and arg[0]:match("session%.lua$") then
  local mode = arg[1]
  local state_dir = arg[2] or ((os.getenv("XDG_STATE_HOME") or (os.getenv("HOME") .. "/.local/state")) .. "/kak")
  local cwd = arg[3] or os.getenv("PWD") or "."
  if mode == "save" then
    local active_buf = arg[4] or ""
    local buflist = {}
    for i = 5, #arg do
      buflist[#buflist + 1] = arg[i]
    end
    M.save_session(state_dir, cwd, active_buf, buflist)
  elseif mode == "restore" then
    io.write(M.build_restore_cmd(state_dir, cwd) .. "\n")
  end
end

return M

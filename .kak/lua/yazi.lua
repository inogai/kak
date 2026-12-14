#!/usr/bin/env luajit
-- Yazi modal floating pane launcher for Kakoune (tmux 3.8 new-pane -O -W).
-- Module API: M.escape_kak(s), M.build_edit_cmds(files)
-- CLI: .kak/yazi <session> <client> [target]

local M = {}

function M.escape_kak(s)
  return (tostring(s):gsub("'", "''"))
end

function M.sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function default_state_dir()
  local xdg = os.getenv("XDG_STATE_HOME")
  if xdg and xdg ~= "" then return xdg end
  return (os.getenv("HOME") or ".") .. "/.local/state/kak"
end

function M.build_edit_cmds(files)
  local parts = {}
  for i = 1, #files do
    local f = files[i]
    if f and f ~= "" then
      parts[#parts + 1] = "edit -existing '" .. M.escape_kak(f) .. "'; "
    end
  end
  if #parts == 0 then return nil end
  return table.concat(parts)
end

function M.format_client_eval(client, cmd)
  return string.format("evaluate-commands -client '%s' '%s'\n", M.escape_kak(client), M.escape_kak(cmd))
end

local function path_exists(p)
  if not p or p == "" then return false end
  local ok = os.execute("test -e " .. M.sh_quote(p))
  return ok == 0 or ok == true
end

local function send_kak(session, payload)
  local p = io.popen("kak -p " .. M.sh_quote(session), "w")
  if p then
    p:write(payload)
    p:close()
  end
end

local script_dir = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
local popup = (function()
  local ok, mod = pcall(dofile, script_dir .. "/popup.lua")
  if ok then return mod end
  return dofile(script_dir .. "/lua/popup.lua")
end)()

local function run_cli(args)
  local session, client, target = args[1], args[2], args[3] or "."
  if not (session and client) then os.exit(2) end

  local state_dir = default_state_dir()
  os.execute("mkdir -p " .. M.sh_quote(state_dir))
  local errlog = state_dir .. "/yazi-popup.log"

  local backend = popup.detect_backend()
  if not backend then
    send_kak(session, M.format_client_eval(client, "echo -markup '{Error}yazi popup requires tmux or herdr-app'"))
    os.exit(0)
  end

  local has_yazi = os.execute("command -v yazi >/dev/null 2>&1")
  if has_yazi ~= 0 and has_yazi ~= true then
    send_kak(session, M.format_client_eval(client, "echo -markup '{Error}yazi not found in PATH'"))
    os.exit(0)
  end

  local tmpdir = os.getenv("TMPDIR") or "/tmp"
  local p_tmp = io.popen("mktemp " .. M.sh_quote(tmpdir .. "/kak-yazi.XXXXXX"), "r")
  local tmp = p_tmp and (p_tmp:read("*l") or "") or ""
  if p_tmp then p_tmp:close() end
  if tmp == "" then os.exit(1) end

  local start = path_exists(target) and target or "."
  local kak_dir = script_dir:gsub("/lua$", "")
  local yazi_cfg = kak_dir .. "/yazi-config"
  local pwd = os.getenv("PWD") or "."

  if backend == "tmux" then
    local cmd = string.format(
      "tmux new-pane -O -W -c %s -x 80%% -y 75%% -X 10%% -Y 12%% -B single -T Yazi env YAZI_CONFIG_HOME=%s yazi --chooser-file=%s %s 2>%s || true",
      M.sh_quote(pwd),
      M.sh_quote(yazi_cfg),
      M.sh_quote(tmp),
      M.sh_quote(start),
      M.sh_quote(errlog)
    )
    os.execute(cmd)
  else
    local env_vars = popup.collect_env()
    env_vars.YAZI_CONFIG_HOME = yazi_cfg
    local _, _, err = popup.run_herdr_app({
      cwd = pwd,
      cmd_str = string.format("yazi --chooser-file=%s %s", M.sh_quote(tmp), M.sh_quote(start)),
      capture_stdout = false,
      errlog = errlog,
      env_vars = env_vars,
    })
    if err then
      os.remove(tmp)
      send_kak(session, M.format_client_eval(client, "echo -markup '{Error}" .. M.escape_kak(err) .. "'"))
      os.exit(0)
    end
  end

  local files = {}
  local f = io.open(tmp, "r")
  if f then
    for line in f:lines() do
      if line ~= "" then files[#files + 1] = line end
    end
    f:close()
  end
  os.remove(tmp)

  local edit_cmds = M.build_edit_cmds(files)
  if edit_cmds then
    send_kak(session, M.format_client_eval(client, edit_cmds))
  end
end

if not pcall(debug.getlocal, 4, 1) then
  run_cli(arg)
end

return M

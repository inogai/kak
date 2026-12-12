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

local function run_cli(args)
  local session, client, target = args[1], args[2], args[3] or "."
  if not (session and client) then os.exit(2) end

  local state_dir = os.getenv("XDG_STATE_HOME")
  if not state_dir or state_dir == "" then
    state_dir = (os.getenv("PWD") or ".") .. "/.sandbox/xdg/state"
  end
  os.execute("mkdir -p " .. M.sh_quote(state_dir))
  local errlog = state_dir .. "/yazi-popup.log"

  local has_yazi = os.execute("command -v yazi >/dev/null 2>&1")
  if has_yazi ~= 0 and has_yazi ~= true then
    send_kak(session, string.format(
      "evaluate-commands -client '%s' %%{ echo -markup '{Error}yazi not found in PATH' }\n",
      M.escape_kak(client)
    ))
    os.exit(0)
  end

  local tmpdir = os.getenv("TMPDIR") or "/tmp"
  local p_tmp = io.popen("mktemp " .. M.sh_quote(tmpdir .. "/kak-yazi.XXXXXX"), "r")
  local tmp = p_tmp and (p_tmp:read("*l") or "") or ""
  if p_tmp then p_tmp:close() end
  if tmp == "" then os.exit(1) end

  local start = path_exists(target) and target or "."
  local script_dir = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
  local kak_dir = script_dir:gsub("/lua$", "")
  local yazi_cfg = kak_dir .. "/yazi-config"
  local pwd = os.getenv("PWD") or "."

  -- Ensure live tmux session has unified Moegi Dark floating-pane styling & passthrough
  os.execute("tmux set -g allow-passthrough all 2>/dev/null || true")
  os.execute("tmux set -g pane-border-style 'fg=#444444,bg=#181818' 2>/dev/null || true")
  os.execute("tmux set -g pane-active-border-style 'fg=#444444,bg=#181818' 2>/dev/null || true")
  os.execute("tmux set -g pane-border-status top-floating 2>/dev/null || true")
  os.execute("tmux set -g pane-border-format ' #[fg=#9d9d9d]#{pane_title}#[default] ' 2>/dev/null || true")

  local cmd = string.format(
    "tmux new-pane -O -W -c %s -x 80%% -y 75%% -X 10%% -Y 12%% -B single -T Yazi env YAZI_CONFIG_HOME=%s yazi --chooser-file=%s %s 2>%s || true",
    M.sh_quote(pwd),
    M.sh_quote(yazi_cfg),
    M.sh_quote(tmp),
    M.sh_quote(start),
    M.sh_quote(errlog)
  )
  os.execute(cmd)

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
    send_kak(session, string.format(
      "evaluate-commands -client '%s' %%{ %s}\n",
      M.escape_kak(client),
      edit_cmds
    ))
  end
end

if not pcall(debug.getlocal, 4, 1) then
  run_cli(arg)
end

return M

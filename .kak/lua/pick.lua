#!/usr/bin/env luajit
-- Moegi Dark fzf popup picker runner & Kakoune command builder.
-- Module API: M.escape_kak(s), M.build_cmd(action, selected), M.parse_fzf_output(out)
-- CLI: .kak/pick <session> <client> <title> <action> [fzf-args...]

local M = {}

function M.escape_kak(s)
  return (tostring(s):gsub("'", "''"))
end

function M.sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function strip_ansi(s)
  return (s:gsub("\27%[[0-9;]*m", ""))
end

local function default_state_dir()
  local xdg = os.getenv("XDG_STATE_HOME")
  if xdg and xdg ~= "" then return xdg end
  return (os.getenv("HOME") or ".") .. "/.local/state/kak"
end

function M.parse_fzf_output(out)
  if not out or out == "" then return "", "" end
  local nl1 = out:find("\n", 1, true)
  if not nl1 then
    return out, ""
  end
  local query = out:sub(1, nl1 - 1)
  local rest = out:sub(nl1 + 1)
  local nl2 = rest:find("\n", 1, true)
  local selected = nl2 and rest:sub(1, nl2 - 1) or rest
  return query, selected
end

function M.build_cmd(action, selected)
  if not selected or selected == "" then return nil end
  local esc = M.escape_kak

  if action == "edit" then
    local file = selected:match("^([^\t]+)") or selected
    return "edit -existing '" .. esc(file) .. "'"
  elseif action == "buffer" then
    local buf = selected:match("^([^\t]+)") or selected
    return "buffer '" .. esc(buf) .. "'"
  elseif action == "jump" then
    local file, line, col
    if selected:find("\t", 1, true) then
      file, line, col = selected:match("^([^\t]*)\t([^\t]*)\t([^\t]*)")
    else
      file, line, col = selected:match("^([^:]*):([^:]*):([^:]*)")
    end
    if not file or file == "" then return nil end
    line = (line and line:match("^%d+$")) and line or "1"
    col = (col and col:match("^%d+$")) and col or "1"
    return "edit '" .. esc(file) .. "' " .. line .. " " .. col
  elseif action == "jump-line" then
    local raw = selected:match("^([^:]+)") or selected
    local line = strip_ansi(raw):gsub("[^0-9]", "")
    if line == "" then return nil end
    return "execute-keys '" .. line .. "g'"
  elseif action == "git-status" then
    local clean = strip_ansi(selected)
    local file = clean:sub(4)
    local renamed = file:match(" -> (.+)$")
    if renamed then file = renamed end
    return "edit '" .. esc(file) .. "'"
  elseif action == "git-show" then
    local hash = strip_ansi(selected):match("^%s*(%x+)")
    if not hash then return nil end
    return "git-show-commit '" .. esc(hash) .. "'"
  elseif action == "git-checkout" then
    local clean = strip_ansi(selected):gsub("^[*+%s]+", ""):gsub("^remotes/origin/", "")
    local branch = clean:match("^(%S+)")
    if not branch then return nil end
    return "git-checkout-branch '" .. esc(branch) .. "'"
  elseif action == "doc" then
    return "doc '" .. esc(selected) .. "'"
  elseif action == "colorscheme" then
    return "colorscheme '" .. esc(selected) .. "'"
  elseif action == "cmd" then
    return selected
  elseif action == "paste-reg" then
    local reg = selected:match("^([^\t]+)\t") or selected:match("^([^:]+):")
    if not reg or #reg ~= 1 then return nil end
    if reg == "<" then reg = "<lt>" end
    return "execute-keys '\"" .. esc(reg) .. "p'"
  else
    return action .. " '" .. esc(selected) .. "'"
  end
end

function M.format_client_eval(client, cmd)
  return string.format("evaluate-commands -client '%s' '%s'\n", M.escape_kak(client), M.escape_kak(cmd))
end

local FZF_COLORS = "bg:#181818,fg:#cccccc,bg+:#333333,fg+:#dddddd:bold,gutter:#181818,preview-bg:#181818,border:#444444,preview-border:#444444,separator:#444444,hl:#66b395,hl+:#66b395:bold:underline,label:#9d9d9d,header:#9d9d9d,info:#777777,pointer:#ff8787,prompt:#ff8787,marker:#66b395,spinner:#ff8787"

local script_dir = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
local popup = (function()
  local ok, mod = pcall(dofile, script_dir .. "/popup.lua")
  if ok then return mod end
  return dofile(script_dir .. "/lua/popup.lua")
end)()

local function send_kak(session, payload)
  local kak_pipe = io.popen("kak -p " .. M.sh_quote(session), "w")
  if kak_pipe then
    kak_pipe:write(payload)
    kak_pipe:close()
  end
end

local function run_cli(args)
  local session, client, title, action = args[1], args[2], args[3], args[4]
  if not (session and client and title and action) then
    os.exit(2)
  end

  local backend = popup.detect_backend()
  if not backend then
    send_kak(session, M.format_client_eval(client, "echo -markup '{Error}picker popup requires tmux or herdr-app'"))
    os.exit(0)
  end

  local state_dir = default_state_dir()
  os.execute("mkdir -p " .. M.sh_quote(state_dir))
  local errlog = state_dir .. "/pick.err.log"

  local fzf_args = {
    "FZF_DEFAULT_OPTS=''",
    "fzf",
  }
  if backend == "tmux" then
    fzf_args[#fzf_args + 1] = "--tmux"
    fzf_args[#fzf_args + 1] = "80%,75%"
  end
  local common_flags = {
    "--ansi",
    "--print-query",
    "--highlight-line",
    "--layout=reverse",
    "--border=sharp",
    "--border-label=" .. M.sh_quote(" " .. title .. " "),
    "--border-label-pos=3",
    "--info=inline-right",
    "--prompt='❯ '",
    "--pointer='▌'",
    "--preview-window='right,55%,border-line'",
    "--color=" .. M.sh_quote(FZF_COLORS),
  }
  for i = 1, #common_flags do
    fzf_args[#fzf_args + 1] = common_flags[i]
  end
  for i = 5, #args do
    fzf_args[#fzf_args + 1] = M.sh_quote(args[i])
  end

  local out, rc
  if backend == "tmux" then
    fzf_args[#fzf_args + 1] = "2>" .. M.sh_quote(errlog)
    -- LuaJIT io.popen():close() always returns true, so capture fzf's real exit status via sentinel
    local sentinel = "__KAK_PICK_RC__:"
    local shell_cmd = table.concat(fzf_args, " ") .. "; printf '\\n" .. sentinel .. "%d' $?"
    local p = io.popen(shell_cmd, "r")
    if not p then os.exit(0) end
    local raw = p:read("*a") or ""
    p:close()

    local rc_str
    out, rc_str = raw:match("^(.*)\n__KAK_PICK_RC__:(%d+)$")
    rc = tonumber(rc_str) or 1
  else
    local stdin_data = io.stdin:read("*a") or ""
    local err
    rc, out, err = popup.run_herdr_app({
      cwd = os.getenv("PWD") or ".",
      cmd_str = table.concat(fzf_args, " "),
      stdin_data = stdin_data,
      capture_stdout = true,
      errlog = errlog,
    })
    if err then
      send_kak(session, M.format_client_eval(client, "echo -markup '{Error}" .. M.escape_kak(err) .. "'"))
      os.exit(0)
    end
  end

  if rc ~= 0 or not out or out == "" then os.exit(0) end

  local query, selected = M.parse_fzf_output(out)
  local qf = io.open(state_dir .. "/last-picker.query", "w")
  if qf then
    qf:write(query)
    qf:close()
  end

  local cmd = M.build_cmd(action, selected)
  if not cmd then os.exit(0) end

  send_kak(session, M.format_client_eval(client, cmd))
end

if not pcall(debug.getlocal, 4, 1) then
  run_cli(arg)
end

return M

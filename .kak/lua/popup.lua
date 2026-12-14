-- Host-aware popup backend helper for Kakoune (supports tmux and herdr-app).
-- Module API:
--   M.sh_quote(s)
--   M.detect_backend(env_fn) -> "tmux" | "herdr-app" | nil
--   M.parse_hc_id(raw) -> string | nil
--   M.host_xdg_state(env_fn) -> string | nil
--   M.collect_env(names, env_fn) -> table
--   M.build_herdr_script(opts) -> string
--   M.run_herdr_app(opts) -> rc, stdout, err

local M = {}

local ok_ffi, ffi = pcall(require, "ffi")
if ok_ffi then
  pcall(ffi.cdef, "int usleep(unsigned int usec);")
end

local function sleep_ms(ms)
  if ok_ffi then
    ffi.C.usleep(ms * 1000)
  else
    os.execute(string.format("sleep %.3f", ms / 1000))
  end
end

function M.sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.detect_backend(env_fn, tmux_socket_exists_fn)
  local getenv = env_fn or os.getenv
  local tmux = getenv("TMUX")
  if tmux and tmux ~= "" then
    local socket = tmux:match("^([^,]+)")
    local exists = tmux_socket_exists_fn or function(path)
      if not path or path == "" then return false end
      local ok = os.execute("test -S " .. M.sh_quote(path) .. " >/dev/null 2>&1")
      return ok == 0 or ok == true
    end
    if exists(socket) then
      return "tmux"
    end
  end
  local hc_id = getenv("HC_TERMINAL_ID")
  if hc_id and hc_id ~= "" then
    return "herdr-app"
  end
  return nil
end

function M.parse_hc_id(raw)
  if not raw or raw == "" then return nil end
  -- actual `hc run --json` schema: {"address":"t5y","agent":"sh","state":"live"}
  -- keep id/terminal fallbacks for older/hand-written payloads
  local id = raw:match('"address"%s*:%s*"([^"]+)"')
    or raw:match('"id"%s*:%s*"([^"]+)"')
    or raw:match('"terminal"%s*:%s*"([^"]+)"')
  if id and id ~= "" then return id end
  -- Plain-text fallback: first token on first non-empty line
  for line in raw:gmatch("[^\r\n]+") do
    local tok = line:match("^%s*([%w/_%-]+)")
    if tok and tok ~= "" then
      return tok
    end
  end
  return nil
end

-- Kakoune's Nix wrapper overrides XDG_STATE_HOME to isolate its own state
-- (e.g. .sandbox/xdg/state). `hc` resolves its daemon socket from
-- $XDG_STATE_HOME/herdr-core/<profile>/<sock>, so invoking `hc` with Kakoune's
-- sandboxed XDG_STATE_HOME would spawn a separate daemon invisible to herdr-app.
-- Recover the host XDG_STATE_HOME from HC_TERMINAL_SOCKET (or $HOME/.local/state).
function M.host_xdg_state(env_fn)
  local getenv = env_fn or os.getenv
  local sock = getenv("HC_TERMINAL_SOCKET")
  if sock and sock ~= "" then
    local base = sock:match("^(.-)/herdr%-core/[^/]+/[^/]+$")
    if base and base ~= "" then
      return base
    end
  end
  local home = getenv("HOME")
  if home and home ~= "" then
    return home .. "/.local/state"
  end
  return getenv("XDG_STATE_HOME")
end

local function hc_env_prefix(env_fn)
  local state = M.host_xdg_state(env_fn)
  if state and state ~= "" then
    return "XDG_STATE_HOME=" .. M.sh_quote(state) .. " "
  end
  return ""
end

M.FORWARDED_ENV = {
  "PATH",
  "HOME",
  "LANG",
  "LC_ALL",
  "LC_CTYPE",
  "TMPDIR",
  "BAT_CACHE_DIR",
  "BAT_THEME",
  "COLORTERM",
  "KAK_PICK_FMT",
  "KAK_PICK_FILE",
  "KAK_PICK_RT",
  "KAK_PICK_CFG",
  "YAZI_CONFIG_HOME",
  "XDG_STATE_HOME",
  "XDG_CONFIG_HOME",
  "XDG_CACHE_HOME",
  "XDG_DATA_HOME",
}

function M.collect_env(names, env_fn)
  local getenv = env_fn or os.getenv
  local out = {}
  local list = names or M.FORWARDED_ENV
  for i = 1, #list do
    local k = list[i]
    local v = getenv(k)
    if v and v ~= "" then
      out[k] = v
    end
  end
  return out
end

function M.build_herdr_script(opts)
  local lines = {
    "#!/bin/sh",
    "done_file=" .. M.sh_quote(opts.done_file),
    "sent=0",
    "rc=1",
    "finish() {",
    "  if [ \"$sent\" -eq 0 ]; then",
    "    sent=1",
    "    tmp=\"$done_file.tmp.$$\"",
    "    printf '%d\\n' \"$rc\" > \"$tmp\" 2>/dev/null && mv -f \"$tmp\" \"$done_file\" 2>/dev/null || true",
    "  fi",
    "}",
    "trap 'rc=130; finish; exit 130' INT TERM HUP",
    "trap 'finish' EXIT",
  }

  -- Deterministic env export order for easy testing
  local keys = {}
  if opts.env_vars then
    for k in pairs(opts.env_vars) do
      keys[#keys + 1] = k
    end
    table.sort(keys)
    for i = 1, #keys do
      local k = keys[i]
      lines[#lines + 1] = "export " .. k .. "=" .. M.sh_quote(opts.env_vars[k])
    end
  end

  local redir = ""
  if opts.stdin_file then
    redir = redir .. " <" .. M.sh_quote(opts.stdin_file)
  end
  if opts.stdout_file then
    redir = redir .. " >" .. M.sh_quote(opts.stdout_file)
  end
  if opts.errlog then
    redir = redir .. " 2>" .. M.sh_quote(opts.errlog)
  end

  lines[#lines + 1] = "set +e"
  lines[#lines + 1] = opts.cmd_str .. redir
  lines[#lines + 1] = "rc=$?"
  lines[#lines + 1] = "exit \"$rc\""

  return table.concat(lines, "\n") .. "\n"
end

local function has_cmd(name)
  local ok = os.execute("command -v " .. M.sh_quote(name) .. " >/dev/null 2>&1")
  return ok == 0 or ok == true
end

local function run_quiet(cmd)
  local ok = os.execute(cmd .. " >/dev/null 2>&1")
  return ok == 0 or ok == true
end

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

local function trim(s)
  return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function cleanup_terminal(hc_bin, term_id, kill_first, env_prefix)
  local pfx = env_prefix or ""
  if kill_first then
    run_quiet(pfx .. M.sh_quote(hc_bin) .. " kill " .. M.sh_quote(term_id))
  end
  -- hc rm only removes finished terminals; the EXIT trap may have just written
  -- the done file while the shell is still exiting.
  for _ = 1, 20 do
    if run_quiet(pfx .. M.sh_quote(hc_bin) .. " rm " .. M.sh_quote(term_id)) then
      return
    end
    sleep_ms(50)
  end
end

local function terminal_is_live(hc_bin, term_id, env_prefix)
  local pfx = env_prefix or ""
  local p = io.popen(
    pfx .. M.sh_quote(hc_bin) .. " get --json " .. M.sh_quote(term_id) .. " 2>/dev/null",
    "r"
  )
  if not p then return false end
  local out = p:read("*a") or ""
  p:close()
  if out == "" or out:find('"error"', 1, true) then return false end
  local state = out:match('"state"%s*:%s*"([^"]+)"')
  if state then
    return state ~= "finished" and state ~= "exited" and state ~= "dead"
  end
  return true
end

local function remove_dir(dir)
  run_quiet("rm -rf " .. M.sh_quote(dir))
end

function M.run_herdr_app(opts)
  local hc_bin = has_cmd("hc") and "hc" or (has_cmd("herdr-core") and "herdr-core" or nil)
  if not hc_bin then
    return nil, nil, "hc (herdr-core) not found in PATH"
  end
  if not has_cmd("herdr-app") then
    return nil, nil, "herdr-app not found in PATH"
  end

  local tmpbase = os.getenv("TMPDIR") or "/tmp"
  local p_dir = io.popen("mktemp -d " .. M.sh_quote(tmpbase .. "/kak-popup.XXXXXX"), "r")
  local dir = p_dir and (p_dir:read("*l") or "") or ""
  if p_dir then p_dir:close() end
  if dir == "" then
    return nil, nil, "failed to create popup temp dir"
  end
  os.execute("chmod 700 " .. M.sh_quote(dir))

  local done_file = dir .. "/done"
  local script_path = dir .. "/run.sh"
  local stdin_file = opts.stdin_data ~= nil and (dir .. "/in.txt") or nil
  local stdout_file = opts.capture_stdout and (dir .. "/out.txt") or nil

  if stdin_file then
    local f = io.open(stdin_file, "wb")
    if f then
      f:write(opts.stdin_data)
      f:close()
    end
  end

  local env_vars = opts.env_vars or M.collect_env()
  local script = M.build_herdr_script({
    done_file = done_file,
    stdin_file = stdin_file,
    stdout_file = stdout_file,
    errlog = opts.errlog,
    env_vars = env_vars,
    cmd_str = opts.cmd_str,
  })
  local sf = io.open(script_path, "wb")
  if not sf then
    remove_dir(dir)
    return nil, nil, "failed to write popup script"
  end
  sf:write(script)
  sf:close()
  os.execute("chmod 700 " .. M.sh_quote(script_path))

  local hc_prefix = hc_env_prefix()
  local cwd = opts.cwd or os.getenv("PWD") or "."
  local spawn_cmd = string.format(
    "%s%s run --bg --no-notify --cwd %s --json -- sh %s 2>%s",
    hc_prefix,
    M.sh_quote(hc_bin),
    M.sh_quote(cwd),
    M.sh_quote(script_path),
    M.sh_quote(opts.errlog or "/dev/null")
  )
  local sp = io.popen(spawn_cmd, "r")
  local spawn_out = sp and (sp:read("*a") or "") or ""
  if sp then sp:close() end

  local term_id = M.parse_hc_id(spawn_out)
  if not term_id then
    remove_dir(dir)
    local detail = trim(spawn_out)
    if detail ~= "" then detail = ": " .. detail end
    return nil, nil, "hc run failed to start popup terminal" .. detail
  end

  -- Float the spawned terminal over the current herdr-app tab.
  -- herdr-app discovers new hc child terminals asynchronously (~200-250ms),
  -- so retry briefly on "no running terminal" before giving up.
  local peek_log = dir .. "/peek.log"
  local peek_cmd = string.format(
    "%sherdr-app do terminal.peek --terminal %s >%s 2>&1",
    hc_prefix,
    M.sh_quote(term_id),
    M.sh_quote(peek_log)
  )
  local peek_ok = false
  local peek_detail = ""
  local peek_retry_ms = opts.peek_retry_ms or 30
  local peek_max_attempts = opts.peek_max_attempts or 50
  for attempt = 1, peek_max_attempts do
    local ok = os.execute(peek_cmd)
    if ok == 0 or ok == true then
      peek_ok = true
      break
    end
    peek_detail = trim(read_file(peek_log) or "")
    if not peek_detail:find("no running terminal", 1, true) then
      break
    end
    if attempt < peek_max_attempts then
      sleep_ms(peek_retry_ms)
    end
  end
  if not peek_ok then
    cleanup_terminal(hc_bin, term_id, true, hc_prefix)
    remove_dir(dir)
    if peek_detail == "" then
      return nil, nil, "herdr-app terminal.peek failed"
    end
    return nil, nil, "herdr-app terminal.peek failed: " .. peek_detail
  end

  -- Wait for the script's exit-status handoff, checking liveness so a killed
  -- terminal cannot leave the picker waiting forever.
  local timeout_ms = (opts.timeout or 1800) * 1000
  local liveness_ms = opts.liveness_ms or 500
  local poll_ms = opts.poll_ms or 50
  local elapsed = 0
  local next_liveness = liveness_ms
  local rc = nil
  while true do
    local done = read_file(done_file)
    if done and done ~= "" then
      rc = tonumber(done:match("-?%d+")) or 1
      break
    end
    if elapsed >= timeout_ms then
      cleanup_terminal(hc_bin, term_id, true, hc_prefix)
      remove_dir(dir)
      return nil, nil, "herdr-app popup timed out"
    end
    if elapsed >= next_liveness then
      if not terminal_is_live(hc_bin, term_id, hc_prefix) then
        done = read_file(done_file)
        if done and done ~= "" then
          rc = tonumber(done:match("-?%d+")) or 1
          break
        end
        cleanup_terminal(hc_bin, term_id, true, hc_prefix)
        remove_dir(dir)
        return nil, nil, "herdr-app popup terminal exited without reporting a result"
      end
      next_liveness = next_liveness + liveness_ms
    end
    sleep_ms(poll_ms)
    elapsed = elapsed + poll_ms
  end

  local out = ""
  if stdout_file then
    out = read_file(stdout_file) or ""
  end

  cleanup_terminal(hc_bin, term_id, false, hc_prefix)
  remove_dir(dir)
  return rc, out, nil
end

return M

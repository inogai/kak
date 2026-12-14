-- Host-aware popup backend helper for Kakoune (supports tmux and herdr-app).
-- Module API:
--   M.sh_quote(s)
--   M.detect_backend(env_fn) -> "tmux" | "herdr-app" | nil
--   M.parse_hc_id(raw) -> string | nil
--   M.collect_env(names, env_fn) -> table
--   M.build_herdr_script(opts) -> string
--   M.run_herdr_app(opts) -> rc, stdout, err

local M = {}

function M.sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.detect_backend(env_fn)
  local getenv = env_fn or os.getenv
  local tmux = getenv("TMUX")
  if tmux and tmux ~= "" then
    return "tmux"
  end
  local hc_id = getenv("HC_TERMINAL_ID")
  if hc_id and hc_id ~= "" then
    return "herdr-app"
  end
  return nil
end

function M.parse_hc_id(raw)
  if not raw or raw == "" then return nil end
  -- JSON format: {"id":"t7",...} or {"terminal":"t7",...}
  local id = raw:match('"id"%s*:%s*"([^"]+)"')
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

M.FORWARDED_ENV = {
  "PATH",
  "BAT_CACHE_DIR",
  "BAT_THEME",
  "COLORTERM",
  "KAK_PICK_FMT",
  "KAK_PICK_FILE",
  "KAK_PICK_RT",
  "KAK_PICK_CFG",
  "YAZI_CONFIG_HOME",
  "XDG_STATE_HOME",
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
    "done_fifo=" .. M.sh_quote(opts.done_fifo),
    "sent=0",
    "rc=1",
    "finish() {",
    "  if [ \"$sent\" -eq 0 ]; then",
    "    sent=1",
    "    printf '%d\\n' \"$rc\" > \"$done_fifo\" 2>/dev/null || true",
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

  local done_fifo = dir .. "/done.fifo"
  local script_path = dir .. "/run.sh"
  local stdin_file = opts.stdin_data ~= nil and (dir .. "/in.txt") or nil
  local stdout_file = opts.capture_stdout and (dir .. "/out.txt") or nil

  local mk_ok = os.execute("mkfifo " .. M.sh_quote(done_fifo))
  if mk_ok ~= 0 and mk_ok ~= true then
    os.execute("rm -rf " .. M.sh_quote(dir))
    return nil, nil, "failed to create popup fifo"
  end

  if stdin_file then
    local f = io.open(stdin_file, "wb")
    if f then
      f:write(opts.stdin_data)
      f:close()
    end
  end

  local env_vars = opts.env_vars or M.collect_env()
  local script = M.build_herdr_script({
    done_fifo = done_fifo,
    stdin_file = stdin_file,
    stdout_file = stdout_file,
    errlog = opts.errlog,
    env_vars = env_vars,
    cmd_str = opts.cmd_str,
  })
  local sf = io.open(script_path, "wb")
  if not sf then
    os.execute("rm -rf " .. M.sh_quote(dir))
    return nil, nil, "failed to write popup script"
  end
  sf:write(script)
  sf:close()
  os.execute("chmod 700 " .. M.sh_quote(script_path))

  local cwd = opts.cwd or os.getenv("PWD") or "."
  local spawn_cmd = string.format(
    "%s run --bg --rm --no-parent --no-notify --cwd %s --json -- sh %s 2>%s",
    hc_bin,
    M.sh_quote(cwd),
    M.sh_quote(script_path),
    M.sh_quote(opts.errlog or "/dev/null")
  )
  local sp = io.popen(spawn_cmd, "r")
  local spawn_out = sp and (sp:read("*a") or "") or ""
  if sp then sp:close() end

  local term_id = M.parse_hc_id(spawn_out)
  if not term_id then
    os.execute("rm -rf " .. M.sh_quote(dir))
    return nil, nil, "hc run failed to start popup terminal"
  end

  -- Float the spawned terminal over the current herdr-app tab
  os.execute(string.format(
    "herdr-app do terminal.peek --terminal %s >>%s 2>&1",
    M.sh_quote(term_id),
    M.sh_quote(opts.errlog or "/dev/null")
  ))

  -- Block cleanly until the popup command exits and signals done.fifo
  local rc = 1
  local rf = io.open(done_fifo, "r")
  if rf then
    local line = rf:read("*l")
    rf:close()
    rc = tonumber(line) or 1
  end

  local out = ""
  if stdout_file then
    local of = io.open(stdout_file, "rb")
    if of then
      out = of:read("*a") or ""
      of:close()
    end
  end

  os.execute("rm -rf " .. M.sh_quote(dir))
  return rc, out, nil
end

return M

-- kakd: self-restarting dev daemon for /Users/inogai/code/kak
-- 1. Watches scripts/kakd.lua -> hot-restarts itself via execvp (zero manual restarts)
-- 2. Watches flake.nix / flake.lock -> warms nix eval & build
-- 3. Watches .kak/ and tests/ -> runs kak-test and writes .sandbox/xdg/state/last-e2e.log
-- 4. Polls .sandbox/xdg/state/kakd.req -> executes queued dev commands and writes kakd.res

local ffi = require("ffi")

ffi.cdef[[
  struct timeval { long tv_sec; long tv_usec; };
  int gettimeofday(struct timeval *tv, void *tz);
  int usleep(unsigned int usec);
  int execvp(const char *file, char *const argv[]);
  int getpid(void);
]]

local function now()
  local tv = ffi.new("struct timeval")
  ffi.C.gettimeofday(tv, nil)
  return tonumber(tv.tv_sec) + tonumber(tv.tv_usec) / 1e6
end

local function sleep_ms(ms)
  ffi.C.usleep(ms * 1000)
end

local function ts()
  return os.date("%H:%M:%S")
end

local function sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function capture_cmd(cmd)
  local p = io.popen(cmd .. " 2>/dev/null", "r")
  if not p then return "" end
  local out = p:read("*a") or ""
  p:close()
  return out
end

local function write_atomic(path, content)
  local tmp = path .. ".tmp"
  local f = assert(io.open(tmp, "w"))
  f:write(content)
  f:close()
  os.rename(tmp, path)
end

local function read_file(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

local root = os.getenv("KAK_REPO_ROOT") or capture_cmd("pwd"):gsub("%s+$", "")
local state_dir = root .. "/.sandbox/xdg/state"
os.execute("mkdir -p " .. sh_quote(state_dir))

local self_script = root .. "/scripts/kakd.lua"
local log_file = state_dir .. "/last-e2e.log"
local req_file = state_dir .. "/kakd.req"
local res_file = state_dir .. "/kakd.res"
local status_file = state_dir .. "/kakd.status"

-- Detect GNU stat (-c '%Y') vs BSD stat (-f '%m') once at startup;
-- pkgs.coreutils puts GNU stat first in PATH even on macOS.
local use_gnu_stat = (capture_cmd("stat -c '%Y' " .. sh_quote(self_script)):gsub("%s+$", ""):match("^%d+$") ~= nil)

local function file_mtime(path)
  if use_gnu_stat then
    return capture_cmd("stat -c '%Y' " .. sh_quote(path)):gsub("%s+$", "")
  else
    return capture_cmd("stat -f '%m' " .. sh_quote(path)):gsub("%s+$", "")
  end
end

local function stat_sig(files_cmd)
  if use_gnu_stat then
    return capture_cmd(files_cmd .. " | while IFS= read -r f; do stat -c '%Y %n' \"$f\"; done")
  else
    return capture_cmd(files_cmd .. " | while IFS= read -r f; do stat -f '%m %N' \"$f\"; done")
  end
end

local function flake_sig()
  return file_mtime(root .. "/flake.nix") .. ":" .. file_mtime(root .. "/flake.lock")
end

local function code_sig()
  return stat_sig("find " .. sh_quote(root .. "/.kak") .. " " .. sh_quote(root .. "/tests") .. " -path '*/.kak-sandbox' -prune -o -type f -print 2>/dev/null | sort")
end

local function log(msg)
  io.stdout:write(string.format("[kakd] %s %s\n", ts(), msg))
  io.stdout:flush()
end

local function run_tests()
  local t = ts()
  log("running kak-test...")
  local tmp_log = log_file .. ".tmp"
  local cmd = string.format(
    "{ echo %s; if kak-test; then echo EXIT_CODE=0; else echo EXIT_CODE=$?; fi; } 2>&1 | tee %s",
    sh_quote("=== kak-test @ " .. t .. " ==="),
    sh_quote(tmp_log)
  )
  os.execute(cmd)
  os.rename(tmp_log, log_file)
end

local function handle_req()
  local raw = read_file(req_file)
  if not raw or raw == "" then return false end
  os.remove(req_file)

  local nl = raw:find("\n", 1, true)
  local id, cmd
  if nl then
    id = raw:sub(1, nl - 1):gsub("%s+$", "")
    cmd = raw:sub(nl + 1):gsub("^%s+", ""):gsub("%s+$", "")
  else
    id = tostring(os.time())
    cmd = raw:gsub("^%s+", ""):gsub("%s+$", "")
  end
  if cmd == "" then return false end

  log(string.format("exec [%s]: %s", id, cmd))
  local out_tmp = res_file .. ".out"
  local t0 = now()
  local shell_cmd = string.format(
    "cd %s && timeout --kill-after=5 45 sh -c %s > %s 2>&1",
    sh_quote(root),
    sh_quote(cmd),
    sh_quote(out_tmp)
  )
  local status = os.execute(shell_cmd)
  local elapsed_ms = math.floor((now() - t0) * 1000 + 0.5)
  local exit_code = 0
  if type(status) == "number" then
    exit_code = (status >= 256) and math.floor(status / 256) or status
  elseif not status then
    exit_code = 1
  end

  local output = read_file(out_tmp) or ""
  os.remove(out_tmp)
  if output ~= "" then
    io.stdout:write(output)
    if output:sub(-1) ~= "\n" then io.stdout:write("\n") end
    io.stdout:flush()
  end

  local payload = string.format(
    "ID=%s\nEXIT_CODE=%d\nELAPSED_MS=%d\nCMD=%s\n---\n%s",
    id, exit_code, elapsed_ms, cmd, output
  )
  write_atomic(res_file, payload)
  log(string.format("done [%s]: exit=%d (%dms)", id, exit_code, elapsed_ms))
  return true
end

local function hot_restart()
  log("scripts/kakd.lua changed -> hot-restarting...")
  local argv = ffi.new("const char*[4]", { "luajit", self_script, "--no-initial-test", nil })
  ffi.C.execvp("luajit", ffi.cast("char* const*", argv))
  log("execvp failed, exiting")
  os.exit(1)
end

write_atomic(status_file, string.format("PID=%d\nSTARTED=%s\nROOT=%s\n", ffi.C.getpid(), ts(), root))
log(string.format("started (pid=%d) watching .kak/, tests/, flake.nix, kakd.req (Ctrl-C to stop)", ffi.C.getpid()))

local last_self = file_mtime(self_script)
local last_flake = flake_sig()
local last_code = code_sig()

if arg[1] ~= "--no-initial-test" then
  run_tests()
end

local tick = 0
while true do
  sleep_ms(200)
  tick = tick + 1

  -- Fast path (every 200ms): command queue
  handle_req()

  -- Slower path (every 1s): file watchers
  if tick % 5 == 0 then
    local cur_self = file_mtime(self_script)
    if cur_self ~= "" and cur_self ~= last_self then
      hot_restart()
    end

    local cur_flake = flake_sig()
    if cur_flake ~= last_flake then
      last_flake = cur_flake
      log("flake changed -> warming nix eval & build...")
      local ok = os.execute("cd " .. sh_quote(root) .. " && nix print-dev-env >/dev/null 2>&1 && nix build --no-link 2>&1")
      if ok == 0 or ok == true then
        log("nix ready")
      else
        log("nix build failed")
      end
    end

    local cur_code = code_sig()
    if cur_code ~= last_code then
      last_code = cur_code
      run_tests()
    end
  end
end

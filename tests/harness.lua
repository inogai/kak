-- Minimal zero-dependency LuaJIT test harness for /Users/inogai/code/kak

local M = {}

local tests = {}
local C = {
  reset  = "\27[0m",
  green  = "\27[38;2;116;204;170m",
  red    = "\27[38;2;255;135;135m",
  cyan   = "\27[38;2;95;181;190m",
  dim    = "\27[38;2;119;119;119m",
  bold   = "\27[1m",
}

function M.test(name, fn)
  tests[#tests + 1] = { name = name, fn = fn }
end

function M.assert_true(val, msg)
  if not val then
    error(msg or "expected truthy value, got " .. tostring(val), 2)
  end
end

function M.assert_eq(actual, expected, msg)
  if actual ~= expected then
    error(string.format(
      "%s\n  expected: %q\n  actual:   %q",
      msg or "assertion failed",
      tostring(expected),
      tostring(actual)
    ), 2)
  end
end

function M.assert_match(str, pattern, msg)
  if type(str) ~= "string" or not str:find(pattern) then
    error(string.format(
      "%s\n  pattern: %q\n  actual:  %q",
      msg or "pattern match failed",
      tostring(pattern),
      tostring(str)
    ), 2)
  end
end

function M.assert_lt(actual, limit, msg)
  if not (actual < limit) then
    error(string.format(
      "%s\n  expected < %.3f, got %.3f",
      msg or "threshold exceeded",
      limit,
      actual
    ), 2)
  end
end

function M.sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.exec(cmd)
  local tmp = os.tmpname()
  local full = string.format("(%s) >%s 2>&1", cmd, M.sh_quote(tmp))
  local rc = os.execute(full)
  -- LuaJIT os.execute returns exit status (0 on success, or rc*256 on POSIX)
  if type(rc) == "number" and rc > 255 then
    rc = math.floor(rc / 256)
  elseif type(rc) == "boolean" then
    rc = rc and 0 or 1
  end
  local f = io.open(tmp, "r")
  local out = f and f:read("*a") or ""
  if f then f:close() end
  os.remove(tmp)
  return rc, out
end

function M.read_file(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return data
end

function M.file_exists(path)
  local f = io.open(path, "r")
  if f then f:close(); return true end
  return false
end

function M.mktemp_dir(prefix)
  local rc, out = M.exec("mktemp -d " .. M.sh_quote("/tmp/" .. (prefix or "kak-test") .. ".XXXXXX"))
  M.assert_eq(rc, 0, "mktemp -d failed: " .. out)
  return (out:gsub("%s+$", ""))
end

function M.sleep(sec)
  os.execute(string.format("sleep %.3f", sec))
end

function M.now()
  -- Use LuaJIT FFI gettimeofday for sub-millisecond monotonic-ish wall timing
  local ok, ffi = pcall(require, "ffi")
  if ok then
    if not M._ffi_init then
      ffi.cdef[[
        typedef long time_t;
        typedef long suseconds_t;
        struct timeval { time_t tv_sec; suseconds_t tv_usec; };
        int gettimeofday(struct timeval *tv, void *tz);
      ]]
      M._ffi_init = true
    end
    local tv = ffi.new("struct timeval")
    ffi.C.gettimeofday(tv, nil)
    return tonumber(tv.tv_sec) + tonumber(tv.tv_usec) / 1e6
  end
  return os.time()
end

function M.wait_until(timeout_sec, interval_sec, pred)
  local deadline = M.now() + timeout_sec
  while M.now() < deadline do
    local ok, res = pred()
    if ok then return true, res end
    M.sleep(interval_sec or 0.05)
  end
  local ok, res = pred()
  return ok, res
end

function M.run(suite_name)
  io.write(string.format("%s%s[%s]%s\n", C.bold, C.cyan, suite_name, C.reset))
  local passed, failed = 0, 0
  local suite_t0 = M.now()

  for _, t in ipairs(tests) do
    local t0 = M.now()
    local ok, err = pcall(t.fn)
    local dt = (M.now() - t0) * 1000
    if ok then
      passed = passed + 1
      io.write(string.format("  %s✓%s %s %s(%.0fms)%s\n", C.green, C.reset, t.name, C.dim, dt, C.reset))
    else
      failed = failed + 1
      io.write(string.format("  %s✗%s %s %s(%.0fms)%s\n", C.red, C.reset, t.name, C.dim, dt, C.reset))
      for line in tostring(err):gmatch("[^\n]+") do
        io.write(string.format("      %s%s%s\n", C.red, line, C.reset))
      end
    end
  end

  local total_ms = (M.now() - suite_t0) * 1000
  io.write(string.format(
    "  %s%d passed, %d failed (%.0fms)%s\n\n",
    failed == 0 and C.green or C.red,
    passed, failed, total_ms, C.reset
  ))

  tests = {}
  return failed == 0
end

return M

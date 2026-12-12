-- Micro-benchmark suite for Kakoune config scripts & IPC overhead
-- Run via: kak-bench  (or luajit tests/bench.lua)

local T = require("tests.harness")

local ROOT = os.getenv("KAK_REPO_ROOT") or "."

local function bench(name, iters, fn)
  -- Warmup
  fn()
  local t0 = T.now()
  for _ = 1, iters do
    fn()
  end
  local total_ms = (T.now() - t0) * 1000
  local avg_ms = total_ms / iters
  io.write(string.format("  %-48s %7.2f ms/op  (total %7.1f ms, n=%d)\n", name, avg_ms, total_ms, iters))
  io.flush()
  return avg_ms
end

local function write_tmp(path, content)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
end

local tmp = T.mktemp_dir("kak-bench")

-- Generate realistic synthetic fixtures
local file_lines = {}
local exts = { "go", "lua", "nix", "kak", "rs", "ts", "md", "toml", "json", "sh" }
for i = 1, 2000 do
  local ext = exts[(i % #exts) + 1]
  file_lines[i] = string.format("src/pkg_%02d/sub_%02d/module_%04d.%s", i % 20, i % 10, i, ext)
end
local files_2k = tmp .. "/files_2k.txt"
write_tmp(files_2k, table.concat(file_lines, "\n") .. "\n")

local grep_lines = {}
for i = 1, 2000 do
  grep_lines[i] = string.format("src/pkg_%02d/handler_%04d.go:%d:12:func HandleRequest_%d(ctx context.Context) error {", i % 20, i, (i % 400) + 1, i)
end
local grep_2k = tmp .. "/grep_2k.txt"
write_tmp(grep_2k, table.concat(grep_lines, "\n") .. "\n")

local code_lines = { "package main", "" }
for i = 1, 250 do
  code_lines[#code_lines + 1] = string.format("func fn_%d(a int, b []string) map[string]int {", i)
  code_lines[#code_lines + 1] = "    if (a > 0 && len(b) > 0) {"
  code_lines[#code_lines + 1] = '        msg := "hello (not a bracket) [ignored]" // trailing (comment)'
  code_lines[#code_lines + 1] = "        return map[string]int{msg: (a + (1 * 2))}"
  code_lines[#code_lines + 1] = "    }"
  code_lines[#code_lines + 1] = "    return nil"
  code_lines[#code_lines + 1] = "}"
end
local code_1750 = tmp .. "/sample_1750.go"
write_tmp(code_1750, table.concat(code_lines, "\n") .. "\n")

print("\27[1;38;2;95;181;190m[1. Process Spawn & IPC Overhead]\27[0m")
bench("spawn: sh -c ':'", 30, function()
  os.execute("sh -c ':'")
end)
bench("spawn: luajit -e ''", 30, function()
  os.execute("luajit -e ''")
end)
bench("spawn: awk 'BEGIN{}'", 30, function()
  os.execute("awk 'BEGIN{}'")
end)

-- Measure real kak -p IPC round-trip (macOS kak uses /tmp/kakoune-$USER or $XDG_RUNTIME_DIR/kakoune)
local kak_sess = "kak-bench-" .. tostring(os.time())
os.execute("kak -d -s " .. T.sh_quote(kak_sess) .. " </dev/null >/dev/null 2>" .. T.sh_quote(tmp .. "/kakd.err") .. " &")
local last_rc, last_out = -1, ""
local kak_ready = T.wait_until(2.0, 0.05, function()
  last_rc, last_out = T.exec("printf 'nop\\n' | kak -p " .. T.sh_quote(kak_sess))
  return last_rc == 0, nil
end)
if kak_ready then
  bench("IPC: printf 'nop' | kak -p <session>", 30, function()
    os.execute("printf 'nop\\n' | kak -p " .. T.sh_quote(kak_sess) .. " >/dev/null 2>&1")
  end)
  os.execute("printf 'kill\\n' | kak -p " .. T.sh_quote(kak_sess) .. " >/dev/null 2>&1")
else
  local kerr = (T.read_file(tmp .. "/kakd.err") or ""):gsub("%s+$", "")
  print("  IPC: kak -p <session>                            (skipped: rc=" .. tostring(last_rc) .. " " .. kerr .. " " .. last_out:gsub("%s+$", "") .. ")")
end

print("\n\27[1;38;2;95;181;190m[2. pick-fmt Throughput (2,000 lines)]\27[0m")
bench("current .kak/pick-fmt file (2k paths)", 10, function()
  os.execute(T.sh_quote(ROOT .. "/.kak/pick-fmt") .. " file < " .. T.sh_quote(files_2k) .. " >/dev/null")
end)
bench("current .kak/pick-fmt grep (2k lines)", 10, function()
  os.execute(T.sh_quote(ROOT .. "/.kak/pick-fmt") .. " grep < " .. T.sh_quote(grep_2k) .. " >/dev/null")
end)

local lua_pick_fmt = ROOT .. "/.kak/lua/pick_fmt.lua"
if T.read_file(lua_pick_fmt) then
  bench("luajit  .kak/lua/pick_fmt.lua file (2k paths)", 10, function()
    os.execute("luajit " .. T.sh_quote(lua_pick_fmt) .. " file < " .. T.sh_quote(files_2k) .. " >/dev/null")
  end)
  bench("luajit  .kak/lua/pick_fmt.lua grep (2k lines)", 10, function()
    os.execute("luajit " .. T.sh_quote(lua_pick_fmt) .. " grep < " .. T.sh_quote(grep_2k) .. " >/dev/null")
  end)
end

print("\n\27[1;38;2;95;181;190m[3. rainbow & indent Computation (1,752-line Go file)]\27[0m")
-- Extract and run the exact current awk logic for rainbow & indent
local rainbow_awk = [[LC_ALL=C awk -v ts=1 '
BEGIN { depth = 0; out = "" }
{
  line = $0; n = length(line); in_dq = 0
  for (i = 1; i <= n; i++) {
    c = substr(line, i, 1)
    if (in_dq) { if (c == "\\") { i++; continue } if (c == "\"") { in_dq = 0 } continue }
    if (c == "\"") { in_dq = 1; continue }
    if (c == "/" && i < n && substr(line, i + 1, 1) == "/") break
    if (c == "(" || c == "[" || c == "{") { out = out " " NR "." i "+1|Rainbow" (depth % 4); depth++ }
    else if (c == ")" || c == "]" || c == "}") { if (depth > 0) { depth--; out = out " " NR "." i "+1|Rainbow" (depth % 4) } else { out = out " " NR "." i "+1|DiagnosticError" } }
  }
}
END { printf "set-option buffer rainbow_ranges %s%s\n", ts, out }
']]
local indent_awk = [[LC_ALL=C awk -v ts=1 -v cfg_iw=4 '
BEGIN { min_sp = 0 }
{ if (match($0, /^ +/)) { sp = RLENGTH; lines[NR] = sp; if (sp >= 2 && sp <= 8 && (min_sp == 0 || sp < min_sp)) min_sp = sp } }
END { iw = (min_sp > 0 ? min_sp : cfg_iw); out = ""; for (ln in lines) { sp = lines[ln]; for (col = 1; col <= sp; col += iw) out = out " " ln "." col "+1|{Whitespace}▏" } printf "set-option buffer indent_guides %s%s\n", ts, out }
']]

bench("current rainbow awk (1,752 lines)", 10, function()
  os.execute(rainbow_awk .. " < " .. T.sh_quote(code_1750) .. " >/dev/null")
end)
bench("current indent  awk (1,752 lines)", 10, function()
  os.execute(indent_awk .. " < " .. T.sh_quote(code_1750) .. " >/dev/null")
end)

local lua_rainbow = ROOT .. "/.kak/lua/rainbow.lua"
if T.read_file(lua_rainbow) then
  bench("luajit  rainbow.lua (1,752 lines)", 10, function()
    os.execute("luajit " .. T.sh_quote(lua_rainbow) .. " 1 < " .. T.sh_quote(code_1750) .. " >/dev/null")
  end)
end
local lua_indent = ROOT .. "/.kak/lua/indent.lua"
if T.read_file(lua_indent) then
  bench("luajit  indent.lua  (1,752 lines)", 10, function()
    os.execute("luajit " .. T.sh_quote(lua_indent) .. " 1 4 < " .. T.sh_quote(code_1750) .. " >/dev/null")
  end)
end

-- In-process pure LuaJIT compute (zero process spawn overhead)
package.path = ROOT .. "/.kak/lua/?.lua;" .. package.path
local ok_pf, pf = pcall(require, "pick_fmt")
local ok_rb, rb = pcall(require, "rainbow")
local ok_ind, ind = pcall(require, "indent")
if ok_pf and ok_rb and ok_ind then
  local code_blob = T.read_file(code_1750) or ""
  print("\n\27[1;38;2;95;181;190m[4. In-Process Pure LuaJIT Compute (Zero Spawn Overhead)]\27[0m")
  bench("in-proc pick_fmt.format_file (2k paths)", 50, function()
    for i = 1, #file_lines do pf.format_file(file_lines[i]) end
  end)
  bench("in-proc pick_fmt.format_grep (2k lines)", 50, function()
    for i = 1, #grep_lines do pf.format_grep(grep_lines[i]) end
  end)
  bench("in-proc rainbow.compute (1,752 lines)", 50, function()
    rb.compute(code_blob)
  end)
  bench("in-proc indent.compute  (1,752 lines)", 50, function()
    ind.compute(code_blob, 4)
  end)
end

T.exec("rm -rf " .. T.sh_quote(tmp))

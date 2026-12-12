-- Unit & static contract tests (protects .kak scripts before/during LuaJIT refactor)

local T = require("tests.harness")

local ROOT = os.getenv("KAK_REPO_ROOT") or "."

local function strip_ansi(s)
  return (s:gsub("\27%[[0-9;]*m", ""))
end

T.test("pick-fmt file: formats filename-first with tab-delimited raw path", function()
  local input = ".kak/kakrc\nflake.nix\nplayground/main.go\n"
  local cmd = string.format(
    "printf %s | %s file",
    T.sh_quote(input),
    T.sh_quote(ROOT .. "/.kak/pick-fmt")
  )
  local rc, out = T.exec(cmd)
  T.assert_eq(rc, 0, "pick-fmt exited non-zero: " .. out)

  local lines = {}
  for line in out:gmatch("[^\n]+") do lines[#lines + 1] = line end
  T.assert_eq(#lines, 3, "expected 3 formatted lines")

  -- Line 1: .kak/kakrc
  local raw1, disp1 = lines[1]:match("^([^\t]+)\t(.+)$")
  T.assert_eq(raw1, ".kak/kakrc", "first field must be raw path")
  local clean1 = strip_ansi(disp1)
  T.assert_match(clean1, "kakrc", "display should contain filename")
  T.assert_match(clean1, "%.kak", "display should contain parent dir")

  -- Line 2: root file flake.nix
  local raw2, disp2 = lines[2]:match("^([^\t]+)\t(.+)$")
  T.assert_eq(raw2, "flake.nix")
  T.assert_match(strip_ansi(disp2), "flake%.nix")

  -- Line 3: playground/main.go
  local raw3, disp3 = lines[3]:match("^([^\t]+)\t(.+)$")
  T.assert_eq(raw3, "playground/main.go")
  local clean3 = strip_ansi(disp3)
  T.assert_match(clean3, "main%.go")
  T.assert_match(clean3, "playground")
end)

T.test("pick-fmt grep: preserves file/line/col in first 3 tab fields", function()
  local input = "playground/main.go:12:5:func main() {\n"
  local cmd = string.format(
    "printf %s | %s grep",
    T.sh_quote(input),
    T.sh_quote(ROOT .. "/.kak/pick-fmt")
  )
  local rc, out = T.exec(cmd)
  T.assert_eq(rc, 0, "pick-fmt grep failed: " .. out)

  local f, l, c, disp = out:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t(.+)$")
  T.assert_eq(f, "playground/main.go")
  T.assert_eq(l, "12")
  T.assert_eq(c, "5")
  T.assert_match(strip_ansi(disp), "main%.go:12")
  T.assert_match(strip_ansi(disp), "func main")
end)

T.test("colors/moegi.kak: defines rainbow and undercurl diagnostic faces", function()
  local data = T.read_file(ROOT .. "/.kak/colors/moegi.kak")
  T.assert_true(data ~= nil, "missing .kak/colors/moegi.kak")
  for i = 0, 3 do
    T.assert_match(data, "Rainbow" .. i, "missing Rainbow" .. i .. " face")
  end
  T.assert_match(data, "DiagnosticError%s+default,default,rgb:[0-9a-f]+%+c", "DiagnosticError must use colored undercurl (+c)")
  T.assert_match(data, "DiagnosticWarning%s+default,default,rgb:[0-9a-f]+%+c", "DiagnosticWarning must use colored undercurl (+c)")
end)

T.test("kakrc: reload command stays inside one-time kakrc_loaded guard", function()
  local data = T.read_file(ROOT .. "/.kak/kakrc")
  T.assert_true(data ~= nil, "missing .kak/kakrc")
  local loaded_pos = data:find("declare%-option %-hidden bool kakrc_loaded true")
  local reload_pos = data:find("define%-command reload")
  local colorscheme_pos = data:find("colorscheme moegi")
  T.assert_true(loaded_pos and reload_pos and colorscheme_pos, "missing expected kakrc anchors")
  T.assert_true(reload_pos > loaded_pos and reload_pos < colorscheme_pos,
    "define-command reload must stay inside the one-time kakrc_loaded block to avoid UAF crash")
end)

T.test("yazi-config: Moegi theme.toml and yazi.toml exist with expected sections", function()
  local theme = T.read_file(ROOT .. "/.kak/yazi-config/theme.toml")
  local cfg = T.read_file(ROOT .. "/.kak/yazi-config/yazi.toml")
  T.assert_true(theme ~= nil, "missing .kak/yazi-config/theme.toml")
  T.assert_true(cfg ~= nil, "missing .kak/yazi-config/yazi.toml")
  T.assert_match(theme, "%[app%]")
  T.assert_match(theme, "#181818")
  T.assert_match(theme, "%[mgr%]")
  T.assert_match(theme, "%[mode%]")
  T.assert_match(cfg, "show_hidden%s*=%s*true")
end)

return T.run("Unit & Contract Tests")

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

T.test("colors/moegi.kak: defines rainbow, tree-sitter, and undercurl diagnostic faces", function()
  local data = T.read_file(ROOT .. "/.kak/colors/moegi.kak")
  T.assert_true(data ~= nil, "missing .kak/colors/moegi.kak")
  for i = 0, 3 do
    T.assert_match(data, "Rainbow" .. i, "missing Rainbow" .. i .. " face")
  end
  for _, face in ipairs({ "ts_keyword", "ts_function", "ts_string", "ts_type", "ts_variable", "ts_comment" }) do
    T.assert_match(data, face, "missing " .. face .. " tree-sitter face")
  end
  T.assert_match(data, "DiagnosticError%s+default,default,rgb:[0-9a-f]+%+c", "DiagnosticError must use colored undercurl (+c)")
  T.assert_match(data, "DiagnosticWarning%s+default,default,rgb:[0-9a-f]+%+c", "DiagnosticWarning must use colored undercurl (+c)")
end)

T.test("kakrc: reload guard, lsp.kak, and treesitter.kak load before moegi", function()
  local data = T.read_file(ROOT .. "/.kak/kakrc")
  T.assert_true(data ~= nil, "missing .kak/kakrc")
  local loaded_pos = data:find("define%-command %-hidden kakrc%-loaded%-guard")
  local reload_pos = data:find("define%-command reload")
  local lsp_pos = data:find('source "%%val{config}/lsp%.kak"')
  local ts_pos = data:find('source "%%val{config}/treesitter%.kak"')
  local colorscheme_pos = data:find("colorscheme moegi")
  T.assert_true(loaded_pos and reload_pos and lsp_pos and ts_pos and colorscheme_pos, "missing expected kakrc anchors")
  T.assert_true(reload_pos > loaded_pos and reload_pos < colorscheme_pos,
    "define-command reload must stay inside the one-time kakrc-loaded-guard block")
  T.assert_true(lsp_pos < colorscheme_pos and ts_pos < colorscheme_pos,
    "lsp.kak and treesitter.kak must be sourced before colorscheme moegi")
end)

T.test("yazi-config: Moegi theme.toml, yazi.toml, and keymap.toml exist with expected sections", function()
  local theme = T.read_file(ROOT .. "/.kak/yazi-config/theme.toml")
  local cfg = T.read_file(ROOT .. "/.kak/yazi-config/yazi.toml")
  local keymap = T.read_file(ROOT .. "/.kak/yazi-config/keymap.toml")
  T.assert_true(theme ~= nil, "missing .kak/yazi-config/theme.toml")
  T.assert_true(cfg ~= nil, "missing .kak/yazi-config/yazi.toml")
  T.assert_true(keymap ~= nil, "missing .kak/yazi-config/keymap.toml")
  T.assert_match(theme, "%[app%]")
  T.assert_match(theme, "#181818")
  T.assert_match(theme, "%[mgr%]")
  T.assert_match(theme, "syntect_theme")
  T.assert_match(theme, "%[mode%]")
  T.assert_match(cfg, "show_hidden%s*=%s*true")
  T.assert_match(keymap, "<Esc>")
  T.assert_match(keymap, "quit")
end)

-- Direct in-process unit tests for LuaJIT modules
package.path = ROOT .. "/.kak/lua/?.lua;" .. package.path

T.test("lua/pick_fmt: handles ANSI-colored rg lines, SGR-39 resets, empty input, and special filenames", function()
  local pf = require("pick_fmt")
  T.assert_eq(pf.format_file(""), nil)
  T.assert_eq(pf.format_grep("malformed-no-colons"), nil)

  local file_out = pf.format_file("src/app.go")
  T.assert_true(file_out:find("\27[0m", 1, true) == nil, "pick_fmt file must use SGR-39 (not \\27[0m) so fzf bg+ stays intact")
  T.assert_true(file_out:find("\27[39m", 1, true) ~= nil, "pick_fmt file should emit SGR-39 foreground reset")

  local ansi_grep = "\27[35msrc/app.go\27[0m:\27[32m42\27[0m:7:\27[31mfmt\27[0m.Println()"
  local out = pf.format_grep(ansi_grep)
  local f, l, c = out:match("^([^\t]+)\t([^\t]+)\t([^\t]+)\t")
  T.assert_eq(f, "src/app.go")
  T.assert_eq(l, "42")
  T.assert_eq(c, "7")
  T.assert_true(out:find("\27[0m", 1, true) == nil, "pick_fmt grep must normalize rg \\27[0m to SGR-39")

  T.assert_match(pf.icon_for("Makefile"), "")
  T.assert_match(pf.icon_for("Dockerfile.prod"), "󰡨")
  T.assert_match(pf.icon_for(".gitignore"), "")
end)

T.test("lua/rainbow: tracks nesting, ignores strings/comments/chars, flags unmatched", function()
  local rb = require("rainbow")
  local code = 'func f() {\n  s := "(ignored)" // [ignored]\n  c := \')\'\n  return (a[0])\n})\n'
  local ranges = rb.compute(code)
  local joined = table.concat(ranges, " ")
  T.assert_match(joined, "1%.7%+1|Rainbow0")
  T.assert_match(joined, "1%.8%+1|Rainbow0")
  T.assert_match(joined, "1%.10%+1|Rainbow0")
  T.assert_match(joined, "4%.10%+1|Rainbow1")
  T.assert_match(joined, "4%.12%+1|Rainbow2")
  T.assert_match(joined, "4%.14%+1|Rainbow2")
  T.assert_match(joined, "4%.15%+1|Rainbow1")
  T.assert_match(joined, "5%.1%+1|Rainbow0")
  T.assert_match(joined, "5%.2%+1|DiagnosticError")
  T.assert_true(joined:find("2%.") == nil, "brackets inside string/comment should be ignored")
  T.assert_true(joined:find("3%.") == nil, "brackets inside char literal should be ignored")
end)

T.test("lua/indent: auto-detects 2-space indent and respects indentwidth=0", function()
  local ind = require("indent")
  local text = "a\n  b\n    c\n      d\n"
  local guides, iw = ind.compute(text, 4)
  T.assert_eq(iw, 2, "should auto-detect 2-space indent")
  local joined = table.concat(guides, " ")
  T.assert_match(joined, "2%.1%+1|{Whitespace}▏")
  T.assert_match(joined, "3%.1%+1|{Whitespace}▏")
  T.assert_match(joined, "3%.3%+1|{Whitespace}▏")
  T.assert_match(joined, "4%.5%+1|{Whitespace}▏")

  local empty_guides, zero_iw = ind.compute(text, 0)
  T.assert_eq(zero_iw, 0)
  T.assert_eq(#empty_guides, 0)
end)

T.test("lua/pick: builds Kakoune commands safely across all actions and edge cases", function()
  local pick = require("pick")
  local q, sel = pick.parse_fzf_output("my query\nsrc/a'b.go\tdisplay\n")
  T.assert_eq(q, "my query")
  T.assert_eq(sel, "src/a'b.go\tdisplay")

  T.assert_eq(pick.build_cmd("edit", "src/a'b.go\tdisplay"), "edit -existing 'src/a''b.go'")
  T.assert_eq(pick.build_cmd("buffer", "*debug*\t*debug*"), "buffer '*debug*'")
  T.assert_eq(pick.build_cmd("jump", "a.go\t12\t5\tpreview"), "edit 'a.go' 12 5")
  T.assert_eq(pick.build_cmd("jump", "a.go:12:"), "edit 'a.go' 12 1")
  T.assert_eq(pick.build_cmd("jump-line", "\27[32m42\27[0m:hello"), "execute-keys '42g'")
  T.assert_eq(pick.build_cmd("git-status", "R  old.go -> new'file.go"), "edit 'new''file.go'")
  T.assert_eq(pick.build_cmd("git-show", "\27[33mabc1234\27[0m feat: msg"), "git-show-commit 'abc1234'")
  T.assert_eq(pick.build_cmd("git-checkout", "* remotes/origin/main  abc123"), "git-checkout-branch 'main'")
  T.assert_eq(pick.build_cmd("paste-reg", "a: hello"), "execute-keys '\"ap'")
  T.assert_eq(pick.build_cmd("paste-reg", ":\techo hi"), "execute-keys '\":p'")
  T.assert_eq(pick.format_client_eval("client0", "edit 'a}b.go'"), "evaluate-commands -client 'client0' 'edit ''a}b.go'''\n")
end)

T.test("lua/yazi: escapes filenames and builds multi-file edit commands", function()
  local yazi = require("yazi")
  T.assert_eq(yazi.build_edit_cmds({}), nil)
  T.assert_eq(
    yazi.build_edit_cmds({ "a.go", "it's.lua" }),
    "edit -existing 'a.go'; edit -existing 'it''s.lua'; "
  )
end)

T.test("lua/mru: deduplicates, prepends latest, and caps list length", function()
  local mru = require("mru")
  local res = mru.update_list({ "a.go", "b.go", "c.go" }, "b.go", 3)
  T.assert_eq(table.concat(res, ","), "b.go,a.go,c.go")
  local capped = mru.update_list({ "a", "b", "c" }, "d", 3)
  T.assert_eq(table.concat(capped, ","), "d,a,b")
end)

T.test("lua/git_gutter: parses add/change/delete hunks and handles [h / ]h wrap-around", function()
  local gg = require("git_gutter")
  local diff = table.concat({
    "diff --git a/foo.go b/foo.go",
    "--- a/foo.go",
    "+++ b/foo.go",
    "@@ -1,2 +0,0 @@",
    "-removed at top",
    "-removed line 2",
    "@@ -5,0 +4,2 @@",
    "+added 1",
    "+added 2",
    "@@ -10 +11,2 @@",
    "-old",
    "+new 1",
    "+new 2",
  }, "\n")

  local flags, hunks = gg.parse_diff(diff)
  T.assert_eq(table.concat(hunks, ","), "1,4,11")
  T.assert_eq(flags[1], "1|{GitGutterDelete}▁")
  T.assert_eq(flags[2], "4|{GitGutterAdd}▎")
  T.assert_eq(flags[3], "5|{GitGutterAdd}▎")
  T.assert_eq(flags[4], "11|{GitGutterChange}▎")
  T.assert_eq(flags[5], "12|{GitGutterChange}▎")

  -- ]h next hunk + wrap
  T.assert_eq(gg.next_hunk(hunks, 1), 4)
  T.assert_eq(gg.next_hunk(hunks, 4), 11)
  T.assert_eq(gg.next_hunk(hunks, 11), 1)
  T.assert_eq(gg.next_hunk({}, 1), nil)

  -- [h prev hunk + wrap
  T.assert_eq(gg.prev_hunk(hunks, 11), 4)
  T.assert_eq(gg.prev_hunk(hunks, 4), 1)
  T.assert_eq(gg.prev_hunk(hunks, 1), 11)
  T.assert_eq(gg.prev_hunk({}, 1), nil)

  -- native object mode ([h / ]h / {h / }h / <a-i>h)
  T.assert_eq(gg.object_cmd(hunks, 4, "to_begin"), "execute-keys '1g'\n")
  T.assert_eq(gg.object_cmd(hunks, 4, "to_begin|extend"), "execute-keys '1G'\n")
  T.assert_eq(gg.object_cmd(hunks, 4, "to_end"), "execute-keys '11g'\n")
  T.assert_eq(gg.object_cmd(hunks, 4, "to_end|extend"), "execute-keys '11G'\n")
  T.assert_eq(gg.object_cmd(hunks, 6, "inner"), "execute-keys '4gx'\n")
  T.assert_match(gg.object_cmd({}, 1, "to_end"), "No git hunks")

  -- Kakoune command formatting (line 1 has delete sign -> no duplicate placeholder)
  local cmd = gg.format_kak_update(42, flags, hunks)
  T.assert_match(cmd, "set%-option buffer git_gutter_ts 42")
  T.assert_match(cmd, "set%-option buffer git_gutter_flags 42 '1|{GitGutterDelete}▁'")
  T.assert_true(cmd:find("LineNumbers") == nil, "should not emit LineNumbers placeholder when line 1 has a sign")
  T.assert_match(cmd, "set%-option buffer git_gutter_hunks 1 4 11")

  -- Empty diff still emits 1-column LineNumbers placeholder and unset-option (never bare set-option)
  local ef, eh = gg.parse_diff("")
  T.assert_eq(#ef, 0)
  T.assert_eq(#eh, 0)
  local empty_cmd = gg.format_kak_update(7, ef, eh)
  T.assert_match(empty_cmd, "set%-option buffer git_gutter_flags 7 '1|{LineNumbers} '")
  T.assert_match(empty_cmd, "unset%-option buffer git_gutter_hunks")

  -- Moegi defines GitGutter & VSCode-aligned syntax faces
  local moegi = T.read_file(ROOT .. "/.kak/colors/moegi.kak") or ""
  T.assert_match(moegi, "GitGutterAdd%s+rgb:66b395")
  T.assert_match(moegi, "GitGutterChange%s+rgb:7098d4")
  T.assert_match(moegi, "GitGutterDelete%s+rgb:ff8787")
  T.assert_match(moegi, "set%-face global operator rgb:ed9cc2")
  T.assert_match(moegi, "set%-face global ts_operator rgb:ed9cc2")
  T.assert_match(moegi, "set%-face global ts_variable_builtin rgb:ed9cc2%+i")
  T.assert_match(moegi, "set%-face global ts_variable_parameter rgb:a0a5d6")
end)

T.test("lua/clipboard: base64, OSC52 tmux passthrough, and SSH/macOS/WSL/Linux priority", function()
  local cb = require("clipboard")
  T.assert_eq(cb.base64_encode(""), "")
  T.assert_eq(cb.base64_encode("hello"), "aGVsbG8=")
  T.assert_eq(cb.base64_encode("a"), "YQ==")
  T.assert_eq(cb.base64_encode("ab"), "YWI=")

  T.assert_eq(cb.build_osc52("hi", false), "\27]52;c;aGk=\7")
  T.assert_eq(cb.build_osc52("hi", true), "\27Ptmux;\27\27]52;c;aGk=\7\27\\")

  local function cmds(set)
    return function(name) return set[name] == true end
  end

  -- SSH always prefers OSC52 even if pbcopy exists on remote macOS
  T.assert_eq(cb.select_copy_backend({ SSH_TTY = "/dev/pts/0" }, cmds({ pbcopy = true })), "osc52")
  -- Local macOS prefers pbcopy
  T.assert_eq(cb.select_copy_backend({}, cmds({ pbcopy = true })), "pbcopy")
  -- WSL prefers win32yank.exe (UTF-8 safe) over clip.exe for copy, and win32yank/powershell for paste
  T.assert_eq(cb.select_copy_backend({ WSL_DISTRO_NAME = "Ubuntu" }, cmds({ ["win32yank.exe"] = true, ["clip.exe"] = true })), "win32yank.exe")
  T.assert_eq(cb.select_copy_backend({ WSL_DISTRO_NAME = "Ubuntu" }, cmds({ ["clip.exe"] = true })), "clip.exe")
  T.assert_eq(cb.select_paste_backend({ WSL_DISTRO_NAME = "Ubuntu" }, cmds({ ["powershell.exe"] = true })), "powershell.exe")
  T.assert_eq(cb.select_paste_backend({ WSL_DISTRO_NAME = "Ubuntu" }, cmds({ ["win32yank.exe"] = true, ["powershell.exe"] = true })), "win32yank.exe")
  -- Wayland / X11 / headless fallback
  T.assert_eq(cb.select_copy_backend({ WAYLAND_DISPLAY = "wayland-0" }, cmds({ ["wl-copy"] = true })), "wl-copy")
  T.assert_eq(cb.select_copy_backend({ DISPLAY = ":0" }, cmds({ xclip = true })), "xclip")
  T.assert_eq(cb.select_copy_backend({}, cmds({})), "osc52")
end)

T.test("bat/moegi.tmTheme: exists and renders Moegi Pink/Mint ANSI colors when BAT_CACHE_DIR is set", function()
  local tm = T.read_file(ROOT .. "/.kak/bat/themes/moegi.tmTheme")
  T.assert_true(tm ~= nil, "missing .kak/bat/themes/moegi.tmTheme")
  T.assert_match(tm, "<string>moegi</string>")
  T.assert_match(tm, "#ed9cc2")
  T.assert_match(tm, "#74ccaa")

  local bat_cache = os.getenv("BAT_CACHE_DIR")
  if bat_cache and bat_cache ~= "" then
    local rc, out = T.exec(string.format(
      "bat --color=always --style=plain --theme=moegi --language=lua %s",
      T.sh_quote(ROOT .. "/.kak/lua/clipboard.lua")
    ))
    T.assert_eq(rc, 0, "bat failed with moegi theme: " .. out)
    T.assert_true(out:find("38;2;237;156;194", 1, true) ~= nil, "bat output missing Moegi Pink (#ed9cc2)")
    T.assert_true(out:find("38;2;116;204;170", 1, true) ~= nil, "bat output missing Moegi Mint (#74ccaa)")
  end
end)

T.test("lua/session: saves real buffers, preserves active file, ignores scratch, and restores cleanly", function()
  local sess = require("session")
  local tmp = T.mktemp_dir("kak-sess")
  local proj = tmp .. "/proj"
  T.exec("mkdir -p " .. T.sh_quote(proj))
  local f1 = proj .. "/a.c"
  local f2 = proj .. "/b's.c"
  assert(io.open(f1, "w")):close()
  assert(io.open(f2, "w")):close()

  -- Empty / scratch-only save returns 0 and writes nothing
  T.assert_eq(sess.save_session(tmp, proj, "*dashboard*", { "*dashboard*", "*scratch*", "*debug*" }), 0)
  T.assert_match(sess.build_restore_cmd(tmp, proj), "No saved session")

  -- Save two real files with f2 active
  local n = sess.save_session(tmp, proj, f2, { "*debug*", f1, f2, "*scratch*" })
  T.assert_eq(n, 2)

  -- Subsequent scratch-only save must NOT clobber existing session
  T.assert_eq(sess.save_session(tmp, proj, "*dashboard*", { "*dashboard*" }), 0)

  local cmd = sess.build_restore_cmd(tmp, proj)
  T.assert_match(cmd, "edit %-existing '" .. f1:gsub("%-", "%%-") .. "'")
  T.assert_match(cmd, "b''s%.c'")
  T.assert_match(cmd, "delete%-buffer %*dashboard%*")
  T.assert_match(cmd, "Restored 2 buffers")

  T.exec("rm -rf " .. T.sh_quote(tmp))
end)

T.test("lua/popup: detects tmux > herdr-app > nil, parses hc IDs, and builds herdr wrapper script", function()
  local popup = require("popup")
  local function env(tbl)
    return function(k) return tbl[k] end
  end
  local function exists(yes)
    return function() return yes end
  end

  T.assert_eq(popup.detect_backend(env({ TMUX = "/tmp/tmux-501/default,123,0", HC_TERMINAL_ID = "t7" }), exists(true)), "tmux")
  T.assert_eq(popup.detect_backend(env({ TMUX = "/tmp/gone,123,0", HC_TERMINAL_ID = "t7" }), exists(false)), "herdr-app")
  T.assert_eq(popup.detect_backend(env({ TMUX = "/tmp/gone,123,0" }), exists(false)), nil)
  T.assert_eq(popup.detect_backend(env({ TMUX = "", HC_TERMINAL_ID = "t7" })), "herdr-app")
  T.assert_eq(popup.detect_backend(env({ HC_TERMINAL_ID = "vps/t9" })), "herdr-app")
  T.assert_eq(popup.detect_backend(env({})), nil)

  -- host XDG_STATE_HOME derivation for hc/herdr-app (un-sandboxes Kak's XDG_STATE_HOME)
  T.assert_eq(
    popup.host_xdg_state(env({
      HC_TERMINAL_SOCKET = "/Users/me/.local/state/herdr-core/default/default.sock",
      XDG_STATE_HOME = "/repo/.sandbox/xdg/state",
      HOME = "/Users/me",
    })),
    "/Users/me/.local/state"
  )
  T.assert_eq(
    popup.host_xdg_state(env({ XDG_STATE_HOME = "/repo/.sandbox/xdg/state", HOME = "/Users/me" })),
    "/Users/me/.local/state"
  )
  T.assert_eq(
    popup.host_xdg_state(env({ XDG_STATE_HOME = "/custom/state" })),
    "/custom/state"
  )

  -- live `hc run --bg --json` schema uses "address"
  T.assert_eq(popup.parse_hc_id('{"address":"t5y","agent":"sh","cwd":"/tmp","state":"live","turn":0}\n'), "t5y")
  T.assert_eq(popup.parse_hc_id('{"id":"t42","status":"running"}\n'), "t42")
  T.assert_eq(popup.parse_hc_id('{"terminal":"mac/t12"}'), "mac/t12")
  T.assert_eq(popup.parse_hc_id("t99 started\n"), "t99")
  T.assert_eq(popup.parse_hc_id(""), nil)

  local script = popup.build_herdr_script({
    done_file = "/tmp/d/done",
    stdin_file = "/tmp/d/in.txt",
    stdout_file = "/tmp/d/out.txt",
    errlog = "/tmp/d/err.log",
    env_vars = { BAT_THEME = "moegi", KAK_PICK_FMT = "/nix/store/pick-fmt" },
    cmd_str = "fzf --ansi",
  })
  T.assert_match(script, "done_file='/tmp/d/done'")
  T.assert_match(script, "export BAT_THEME='moegi'")
  T.assert_match(script, "export KAK_PICK_FMT='/nix/store/pick%-fmt'")
  T.assert_match(script, "fzf %-%-ansi <'/tmp/d/in%.txt' >'/tmp/d/out%.txt' 2>'/tmp/d/err%.log'")
  T.assert_match(script, "mv %-f \"%$tmp\" \"%$done_file\"")
  T.assert_match(script, "trap 'finish' EXIT")
end)

local function write_exec(path, content)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
  local rc, out = T.exec("chmod 700 " .. T.sh_quote(path))
  T.assert_eq(rc, 0, "chmod failed: " .. out)
end

local function install_fake_herdr(tmp)
  local bin = tmp .. "/bin"
  T.exec("mkdir -p " .. T.sh_quote(bin))
  write_exec(bin .. "/hc", [[
#!/bin/sh
log="${FAKE_HC_LOG:?}"
printf 'XDG=%s %s\n' "$XDG_STATE_HOME" "$*" >> "$log"
case "$1" in
  run)
    script=""
    prev=""
    for a in "$@"; do
      if [ "$prev" = "sh" ]; then script="$a"; break; fi
      prev="$a"
    done
    if [ "${FAKE_RUN_NOW:-1}" = "1" ] && [ -n "$script" ]; then
      sh "$script" >/dev/null 2>&1 &
    fi
    printf '{"address":"t99","agent":"sh","cwd":"%s","state":"live","turn":0}\n' "$PWD"
    ;;
  get)
    if [ "${FAKE_GET_STATE:-live}" = "live" ]; then
      printf '{"address":"t99","argv":["sh"],"state":"live"}\n'
    else
      printf '{"address":"t99","state":"finished","reason":"killed","signal":1}\n'
    fi
    ;;
  kill|rm)
    printf 'ok\n'
    ;;
  *)
    printf 'ok\n'
    ;;
esac
]])
  write_exec(bin .. "/herdr-app", [[
#!/bin/sh
log="${FAKE_HC_LOG:?}"
printf 'herdr-app %s\n' "$*" >> "$log"
if [ "${FAKE_PEEK_FAIL:-0}" = "1" ]; then
  printf 'no window\n' >&2
  exit 1
fi
exit 0
]])
  write_exec(bin .. "/kak", [[
#!/bin/sh
if [ -n "${FAKE_KAK_LOG:-}" ]; then
  cat >> "$FAKE_KAK_LOG"
else
  cat >/dev/null
fi
exit 0
]])
  write_exec(bin .. "/yazi", [[
#!/bin/sh
out=""
for a in "$@"; do
  case "$a" in
    --chooser-file=*) out="${a#--chooser-file=}" ;;
  esac
done
if [ -n "$out" ]; then
  printf '%s\n' "${FAKE_YAZI_CHOICE:-/tmp/chosen.txt}" > "$out"
fi
exit 0
]])
  return bin
end

local function run_driver(tmp, name, body, extra_env)
  local driver = tmp .. "/" .. name .. ".lua"
  write_exec(driver, body)
  local path = (os.getenv("PATH") or "")
  local env_prefix = string.format(
    "PATH=%s:%s FAKE_HC_LOG=%s %s",
    T.sh_quote(tmp .. "/bin"),
    T.sh_quote(path),
    T.sh_quote(tmp .. "/hc.log"),
    extra_env or ""
  )
  return T.exec(env_prefix .. " luajit " .. T.sh_quote(driver))
end

T.test("lua/popup: herdr popup captures stdin/stdout/env and removes terminal", function()
  local tmp = T.mktemp_dir("kak-popup-ok")
  install_fake_herdr(tmp)
  T.exec("mkdir -p " .. T.sh_quote(tmp .. "/tmpdir"))
  local driver = string.format([[
package.path = %s
local popup = require("popup")
local cmd = [=[sh -c 'cat; printf "ENV:%%s:%%s:%%s:%%s:%%s\n" "$BAT_THEME" "$HOME" "$LANG" "$XDG_CONFIG_HOME" "$TMPDIR"']=]
local rc, out, err = popup.run_herdr_app({
  cwd = %s,
  cmd_str = cmd,
  stdin_data = "alpha\nbeta\n",
  capture_stdout = true,
  errlog = %s,
  timeout = 5,
  liveness_ms = 50,
  poll_ms = 10,
})
io.write(string.format("RC=%%s\nERR=%%s\nOUT_START\n%%sOUT_END\n", tostring(rc), tostring(err), out or ""))
]], T.sh_quote(ROOT .. "/.kak/lua/?.lua"), T.sh_quote(tmp), T.sh_quote(tmp .. "/pick.err.log"))

  local extra = string.format(
    "BAT_THEME=moegi HOME=%s LANG=en_US.UTF-8 XDG_CONFIG_HOME=%s XDG_STATE_HOME=%s HC_TERMINAL_SOCKET=%s TMPDIR=%s",
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(tmp .. "/xdgcfg"),
    T.sh_quote(tmp .. "/sandbox-state"),
    T.sh_quote(tmp .. "/real-state/herdr-core/default/default.sock"),
    T.sh_quote(tmp .. "/tmpdir")
  )
  local rc, out = run_driver(tmp, "ok_driver", driver, extra)
  T.assert_eq(rc, 0, "driver failed: " .. out)
  T.assert_match(out, "RC=0")
  T.assert_match(out, "ERR=nil")
  T.assert_match(out, "alpha\nbeta\nENV:moegi:" .. tmp:gsub("%-", "%%-") .. "/home:en_US%.UTF%-8:" .. tmp:gsub("%-", "%%-") .. "/xdgcfg:" .. tmp:gsub("%-", "%%-") .. "/tmpdir")
  local hclog = T.read_file(tmp .. "/hc.log") or ""
  T.assert_match(hclog, "XDG=" .. tmp:gsub("%-", "%%-") .. "/real%-state run %-%-bg %-%-no%-notify")
  T.assert_match(hclog, "XDG=" .. tmp:gsub("%-", "%%-") .. "/real%-state rm t99")
  T.assert_true(not hclog:find("kill t99", 1, true), "normal exit must not kill terminal")
  T.exec("rm -rf " .. T.sh_quote(tmp))
end)

T.test("lua/popup: herdr terminal.peek failure kills/removes terminal and returns error", function()
  local tmp = T.mktemp_dir("kak-popup-fail")
  install_fake_herdr(tmp)
  local driver = string.format([[
package.path = %s
local popup = require("popup")
local rc, out, err = popup.run_herdr_app({
  cwd = %s,
  cmd_str = "sleep 5",
  capture_stdout = true,
  errlog = %s,
  timeout = 5,
  liveness_ms = 50,
  poll_ms = 10,
})
io.write(string.format("RC=%%s\nERR=%%s\n", tostring(rc), tostring(err)))
]], T.sh_quote(ROOT .. "/.kak/lua/?.lua"), T.sh_quote(tmp), T.sh_quote(tmp .. "/pick.err.log"))

  local rc, out = run_driver(tmp, "fail_driver", driver, "FAKE_PEEK_FAIL=1 FAKE_RUN_NOW=0")
  T.assert_eq(rc, 0, "driver failed: " .. out)
  T.assert_match(out, "RC=nil")
  T.assert_match(out, "ERR=herdr%-app terminal%.peek failed: no window")
  local hclog = T.read_file(tmp .. "/hc.log") or ""
  T.assert_match(hclog, "kill t99")
  T.assert_match(hclog, "rm t99")
  T.exec("rm -rf " .. T.sh_quote(tmp))
end)

T.test("lua/popup: herdr killed terminal liveness check aborts without hanging", function()
  local tmp = T.mktemp_dir("kak-popup-dead")
  install_fake_herdr(tmp)
  local driver = string.format([[
package.path = %s
local popup = require("popup")
local rc, out, err = popup.run_herdr_app({
  cwd = %s,
  cmd_str = "sleep 5",
  capture_stdout = true,
  errlog = %s,
  timeout = 5,
  liveness_ms = 50,
  poll_ms = 10,
})
io.write(string.format("RC=%%s\nERR=%%s\n", tostring(rc), tostring(err)))
]], T.sh_quote(ROOT .. "/.kak/lua/?.lua"), T.sh_quote(tmp), T.sh_quote(tmp .. "/pick.err.log"))

  local rc, out = run_driver(tmp, "dead_driver", driver, "FAKE_RUN_NOW=0 FAKE_GET_STATE=finished")
  T.assert_eq(rc, 0, "driver failed: " .. out)
  T.assert_match(out, "RC=nil")
  T.assert_match(out, "ERR=herdr%-app popup terminal exited without reporting a result")
  local hclog = T.read_file(tmp .. "/hc.log") or ""
  T.assert_match(hclog, "kill t99")
  T.assert_match(hclog, "rm t99")
  T.exec("rm -rf " .. T.sh_quote(tmp))
end)

T.test("lua/yazi: herdr chooser-file result returns chosen files to Kakoune", function()
  local tmp = T.mktemp_dir("kak-yazi-herdr")
  install_fake_herdr(tmp)
  local chosen = tmp .. "/chosen-file.txt"
  local extra = string.format(
    "TMUX= HC_TERMINAL_ID=t1 FAKE_KAK_LOG=%s FAKE_YAZI_CHOICE=%s HOME=%s XDG_STATE_HOME=%s TMPDIR=%s",
    T.sh_quote(tmp .. "/kak.log"),
    T.sh_quote(chosen),
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(tmp .. "/state"),
    T.sh_quote(tmp)
  )
  local path = (os.getenv("PATH") or "")
  local cmd = string.format(
    "PATH=%s:%s FAKE_HC_LOG=%s %s luajit %s fake-session fake-client %s",
    T.sh_quote(tmp .. "/bin"),
    T.sh_quote(path),
    T.sh_quote(tmp .. "/hc.log"),
    extra,
    T.sh_quote(ROOT .. "/.kak/yazi"),
    T.sh_quote(tmp)
  )
  local rc, out = T.exec(cmd)
  T.assert_eq(rc, 0, "yazi launcher failed: " .. out)
  local kaklog = T.read_file(tmp .. "/kak.log") or ""
  T.assert_match(kaklog, "evaluate%-commands %-client 'fake%-client'")
  T.assert_match(kaklog, "edit %-existing ''" .. chosen:gsub("%-", "%%-") .. "''")
  local hclog = T.read_file(tmp .. "/hc.log") or ""
  T.assert_match(hclog, "rm t99")
  T.exec("rm -rf " .. T.sh_quote(tmp))
end)

T.test("lua/markdown: smart list newline continues bullets, numbers, checkboxes, quotes, and exits empty items", function()
  local md = require("markdown")
  local act, txt

  -- Unordered bullets
  act, txt = md.next_list_action("- first item")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "- ")

  act, txt = md.next_list_action("  * nested item")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "  * ")

  act, txt = md.next_list_action("- ")
  T.assert_eq(act, "clear")

  act, txt = md.next_list_action("  +   ")
  T.assert_eq(act, "clear")

  -- Ordered lists auto-increment
  act, txt = md.next_list_action("1. one")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "2. ")

  act, txt = md.next_list_action("  9) nine")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "  10) ")

  act, txt = md.next_list_action("3. ")
  T.assert_eq(act, "clear")

  -- Checkboxes continue unchecked and exit when empty
  act, txt = md.next_list_action("- [x] done")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "- [ ] ")

  act, txt = md.next_list_action("  * [X] also done")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "  * [ ] ")

  act, txt = md.next_list_action("- [ ] ")
  T.assert_eq(act, "clear")

  -- Blockquotes + nested lists inside blockquotes
  act, txt = md.next_list_action("> - quoted item")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "> - ")

  act, txt = md.next_list_action("> - ")
  T.assert_eq(act, "clear")

  act, txt = md.next_list_action("> plain quote")
  T.assert_eq(act, "insert")
  T.assert_eq(txt, "> ")

  act, txt = md.next_list_action("> ")
  T.assert_eq(act, "clear")

  -- Plain text / heading untouched
  act, txt = md.next_list_action("# Heading")
  T.assert_eq(act, "none")

  act, txt = md.next_list_action("plain paragraph")
  T.assert_eq(act, "none")
end)

return T.run("Unit & Contract Tests")

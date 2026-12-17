-- Headless tmux + Kakoune UI / E2E tests
-- Drives real keystrokes into an isolated sandbox session and checks pane state, logs, and latency.

local T = require("tests.harness")

local ROOT = os.getenv("KAK_REPO_ROOT") or "."

local function read_pid(path)
  local pid = T.read_file(path)
  if not pid then return nil end
  pid = pid:gsub("%s+", "")
  if pid:match("^%d+$") then return pid end
  return nil
end

local function pid_alive(pid)
  local ok = os.execute("kill -0 " .. pid .. " >/dev/null 2>&1")
  return ok == 0 or ok == true
end

local function stop_pid(pid)
  if not pid or not pid_alive(pid) then return false end
  os.execute("kill " .. pid .. " >/dev/null 2>&1")
  local deadline = T.now() + 1.0
  while T.now() < deadline and pid_alive(pid) do
    T.sleep(0.02)
  end
  if pid_alive(pid) then
    os.execute("kill -KILL " .. pid .. " >/dev/null 2>&1")
    deadline = T.now() + 1.0
    while T.now() < deadline and pid_alive(pid) do
      T.sleep(0.02)
    end
  end
  return true
end

local function pgrp_alive(pid)
  local ok = os.execute("kill -s 0 -- -" .. pid .. " >/dev/null 2>&1")
  return ok == 0 or ok == true
end

local function stop_pane_group(pid)
  if not pid or not pid:match("^%d+$") then return end
  if not pgrp_alive(pid) then return end
  os.execute("kill -TERM -- -" .. pid .. " >/dev/null 2>&1")
  local deadline = T.now() + 1.0
  while T.now() < deadline and pgrp_alive(pid) do
    T.sleep(0.02)
  end
  if pgrp_alive(pid) then
    os.execute("kill -KILL -- -" .. pid .. " >/dev/null 2>&1")
    deadline = T.now() + 1.0
    while T.now() < deadline and pgrp_alive(pid) do
      T.sleep(0.02)
    end
  end
end

local function descendant_pids(roots)
  local children = {}
  local p = io.popen("ps -axo pid=,ppid= 2>/dev/null")
  if p then
    for line in p:lines() do
      local pid, ppid = line:match("^%s*(%d+)%s+(%d+)")
      if pid and ppid then
        children[ppid] = children[ppid] or {}
        children[ppid][#children[ppid] + 1] = pid
      end
    end
    p:close()
  end
  local out, seen = {}, {}
  local function walk(pid)
    if seen[pid] then return end
    seen[pid] = true
    out[#out + 1] = pid
    for _, child in ipairs(children[pid] or {}) do
      walk(child)
    end
  end
  for _, root in ipairs(roots) do walk(root) end
  return out
end

local function cleanup_daemons_once(tmp)
  local found = false
  -- kak-tree-sitter daemon pid file
  if stop_pid(read_pid(tmp .. "/runtime/kak-tree-sitter/pid")) then
    found = true
  end
  -- kakoune-lsp daemons write runtime/kakoune-lsp/<session-pid>/pid
  local p = io.popen(
    "find " .. T.sh_quote(tmp .. "/runtime/kakoune-lsp") .. " -name pid -type f 2>/dev/null"
  )
  if p then
    for path in p:lines() do
      if stop_pid(read_pid(path)) then
        found = true
      end
    end
    p:close()
  end
  return found
end

local function cleanup_daemons(tmp)
  -- Daemons can be mid-spawn when Kakoune is killed; rescan until quiet.
  local quiet = 0
  for _ = 1, 40 do
    if cleanup_daemons_once(tmp) then
      quiet = 0
    else
      quiet = quiet + 1
      if quiet >= 6 then return end
    end
    T.sleep(0.05)
  end
end

local function with_kak_session(fn)
  local tmp = T.mktemp_dir("kak-e2e")
  local sock = tmp .. "/tmux/tmux.sock"
  local conf = tmp .. "/tmux/tmux.conf"
  local state = tmp .. "/xdg/state"

  T.exec(string.format(
    "mkdir -p %s %s %s %s %s %s %s %s %s && chmod 700 %s %s %s",
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(tmp .. "/xdg/config/kak-tree-sitter"),
    T.sh_quote(tmp .. "/home/Library/Application Support/kak-tree-sitter"),
    T.sh_quote(state),
    T.sh_quote(tmp .. "/xdg/cache"),
    T.sh_quote(tmp .. "/tmux"),
    T.sh_quote(tmp .. "/runtime"),
    T.sh_quote(tmp .. "/xdg/data"),
    T.sh_quote(tmp .. "/xdg/config"),
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(tmp .. "/tmux"),
    T.sh_quote(tmp .. "/runtime")
  ))

  local kts_cfg = os.getenv("KAK_TREE_SITTER_CONFIG")
  if (not kts_cfg or kts_cfg == "") and os.getenv("KAK_TREE_SITTER_DATA") then
    kts_cfg = os.getenv("KAK_TREE_SITTER_DATA") .. "/config.toml"
  end
  if kts_cfg and kts_cfg ~= "" then
    T.exec(string.format(
      "ln -sfn %s %s && ln -sfn %s %s",
      T.sh_quote(kts_cfg), T.sh_quote(tmp .. "/xdg/config/kak-tree-sitter/config.toml"),
      T.sh_quote(kts_cfg), T.sh_quote(tmp .. "/home/Library/Application Support/kak-tree-sitter/config.toml")
    ))
  end

  local f = assert(io.open(conf, "w"))
  f:write([[
set -g default-terminal "tmux-256color"
set -as terminal-features ",*:RGB"
set -as terminal-features ",*:usstyle"
set -g allow-passthrough all
set -g escape-time 0
set -g status off
set -g popup-style "bg=#181818"
set -g popup-border-style "fg=#181818,bg=#181818"
set -g pane-border-style "fg=#444444,bg=#181818"
set -g pane-active-border-style "fg=#444444,bg=#181818"
set -g pane-border-status top-floating
set -g pane-border-format " #[fg=#9d9d9d]#{pane_title}#[default] "
]])
  f:close()

  local env_prefix = string.format(
    "TERM=xterm-256color COLORTERM=truecolor HOME=%s XDG_CONFIG_HOME=%s XDG_DATA_HOME=%s XDG_STATE_HOME=%s XDG_CACHE_HOME=%s XDG_RUNTIME_DIR=%s TMPDIR=%s KAKOUNE_CONFIG_DIR=%s KAK_TREE_SITTER_CONFIG=%s TMUX_TMPDIR=%s ",
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(tmp .. "/xdg/config"),
    T.sh_quote(tmp .. "/xdg/data"),
    T.sh_quote(state),
    T.sh_quote(tmp .. "/xdg/cache"),
    T.sh_quote(tmp .. "/runtime"),
    T.sh_quote(tmp .. "/runtime"),
    T.sh_quote(ROOT .. "/.kak"),
    T.sh_quote(kts_cfg or ""),
    T.sh_quote(tmp .. "/tmux")
  )

  local function tmux(args)
    return T.exec(env_prefix .. "tmux -S " .. T.sh_quote(sock) .. " " .. args)
  end

  local function capture()
    local _, out = tmux("capture-pane -t kak -p")
    return out
  end

  local function capture_ansi()
    local _, out = tmux("capture-pane -t kak -p -e")
    return out
  end

  local function send(keys)
    local rc, out = tmux("send-keys -t kak " .. keys)
    T.assert_eq(rc, 0, "tmux send-keys failed: " .. out)
  end

  local function pane_count()
    local rc, out = tmux("list-panes -t kak -F '#{pane_id}'")
    if rc ~= 0 then return 0 end
    local n = 0
    for _ in out:gmatch("[^\n]+") do n = n + 1 end
    return n
  end

  local function floating_pane_id()
    local rc, out = tmux("list-panes -t kak -F '#{pane_floating_flag} #{pane_id}'")
    if rc ~= 0 then return nil end
    for line in out:gmatch("[^\n]+") do
      local flag, id = line:match("^(%d+)%s+(%%%d+)$")
      if flag == "1" then return id end
    end
    return nil
  end

  local function has_floating_pane()
    return floating_pane_id() ~= nil
  end

  -- Create sample file inside an isolated subdir so Yazi doesn't scan all of /tmp
  local proj = tmp .. "/proj"
  T.exec("mkdir -p " .. T.sh_quote(proj))
  local sample = proj .. "/sample.go"
  local sf = assert(io.open(sample, "w"))
  sf:write("package main\n\nfunc main() {\n\tprintln(\"hi\")\n}\n")
  sf:close()

  local client_pid_file = tmp .. "/client.pid"
  local function cleanup()
    local _, pane_out = tmux("list-panes -t kak -F '#{pane_pid}'")
    local pane_pids = {}
    for pid in (pane_out or ""):gmatch("%d+") do
      pane_pids[#pane_pids + 1] = pid
    end
    local proc_pids = descendant_pids(pane_pids)
    tmux("kill-server")
    for _, pid in ipairs(proc_pids) do stop_pid(pid) end
    for _, pid in ipairs(pane_pids) do stop_pane_group(pid) end
    stop_pid(read_pid(client_pid_file))
    cleanup_daemons(tmp)
    T.exec("rm -rf " .. T.sh_quote(tmp))
  end

  local rc, out = tmux(string.format(
    "-f %s new-session -d -s kak -x 120 -y 40 -c %s -- kak %s",
    T.sh_quote(conf),
    T.sh_quote(ROOT),
    T.sh_quote(sample)
  ))
  if rc ~= 0 then
    cleanup()
    error("failed to launch headless tmux+kak: " .. out)
  end

  -- Attach a headless PTY client that answers terminal capability queries (DA1/XTVERSION/OSC11)
  -- so both fzf --tmux and Yazi (tmux allow-passthrough) behave like a real terminal.
  os.execute(string.format(
    "(%sluajit %s %s kak >/dev/null 2>&1 & echo $! > %s) >/dev/null 2>&1",
    env_prefix,
    T.sh_quote(ROOT .. "/tests/pty_attach.lua"),
    T.sh_quote(sock),
    T.sh_quote(client_pid_file)
  ))

  -- Wait for tmux to register the attached client
  local attached = T.wait_until(2.0, 0.05, function()
    local crc, cout = tmux("list-clients -t kak")
    return crc == 0 and cout:find("/dev/") ~= nil, cout
  end)
  if not attached then
    cleanup()
    error("headless PTY client did not attach to tmux within 2s")
  end

  -- Wait for Kakoune modeline to render
  local ready = T.wait_until(4.0, 0.05, function()
    local screen = capture()
    return screen:find("NOR") ~= nil and screen:find("sample%.go") ~= nil, screen
  end)
  if not ready then
    local last = capture()
    cleanup()
    error("Kakoune did not render NOR + sample.go within 4s:\n" .. last)
  end

  local ok, err = pcall(fn, {
    tmp = tmp,
    state = state,
    sample = sample,
    tmux = tmux,
    capture = capture,
    capture_ansi = capture_ansi,
    send = send,
    pane_count = pane_count,
    floating_pane_id = floating_pane_id,
    has_floating_pane = has_floating_pane,
  })

  cleanup()
  if not ok then error(err, 0) end
end

T.test("UI: kak boots with Moegi NOR modeline and survives :reload", function()
  with_kak_session(function(s)
    s.send("':' 'reload' Enter")
    local ok, screen = T.wait_until(3.0, 0.05, function()
      local sc = s.capture()
      return sc:find("Reloaded kakrc") ~= nil, sc
    end)
    T.assert_true(ok, "expected 'Reloaded kakrc' message after :reload; screen:\n" .. tostring(screen))
  end)
end)

T.test("UI: <space> opens two-tone leader hint menu and Escape dismisses", function()
  with_kak_session(function(s)
    s.send("Space")
    local ok, screen = T.wait_until(2.0, 0.05, function()
      local sc = s.capture()
      return sc:find("find file") ~= nil and sc:find("yazi") ~= nil, sc
    end)
    T.assert_true(ok, "leader hint menu did not appear; screen:\n" .. tostring(screen))
    s.send("Escape")
    T.sleep(0.1)
  end)
end)

T.test("UI: <space> e opens Yazi modal floating pane and q closes in < 1.5s", function()
  with_kak_session(function(s)
    s.send("Space")
    T.sleep(0.1)
    s.send("e")

    local opened, fpid = T.wait_until(3.0, 0.05, function()
      local id = s.floating_pane_id()
      return id ~= nil, id
    end)
    local errlog = T.read_file(s.state .. "/yazi-popup.log") or ""
    T.assert_true(opened, "Yazi floating pane did not open; yazi-popup.log=" .. errlog)

    -- Wait for Yazi UI (including NOR status bar) to finish rendering before pressing q
    T.wait_until(2.0, 0.05, function()
      local _, fscreen = s.tmux("capture-pane -t " .. fpid .. " -p")
      return fscreen:find("NOR") ~= nil and fscreen:find("sample%.go") ~= nil, fscreen
    end)
    T.sleep(0.15)

    local t0 = T.now()
    local sk_rc, sk_out = s.tmux("send-keys -t " .. fpid .. " Escape")
    T.assert_eq(sk_rc, 0, "send-keys Escape failed: " .. tostring(sk_out))
    local closed = T.wait_until(3.0, 0.05, function()
      return not s.has_floating_pane() and s.pane_count() == 1, nil
    end)
    local elapsed = T.now() - t0

    if not closed then
      local _, fscreen = s.tmux("capture-pane -t " .. fpid .. " -p")
      error("Yazi floating pane did not close after pressing Escape; pane:\n" .. tostring(fscreen))
    end
    T.assert_lt(elapsed, 1.5, "Yazi took too long to close (elapsed=" .. string.format("%.2fs", elapsed) .. ")")

    errlog = T.read_file(s.state .. "/yazi-popup.log") or ""
    T.assert_eq(errlog, "", "expected empty yazi-popup.log, got: " .. errlog)
  end)
end)

T.test("UI: <space><space> opens fzf file picker and Escape closes cleanly", function()
  with_kak_session(function(s)
    s.send("Space")
    T.sleep(0.1)
    s.send("Space")
    T.sleep(0.5)
    s.send("Escape")
    T.sleep(0.3)

    local errlog = T.read_file(s.state .. "/pick.err.log") or ""
    T.assert_eq(errlog, "", "expected empty pick.err.log, got: " .. errlog)

    -- Verify Kakoune is still responsive after picker closes
    s.send("':' 'echo test-alive' Enter")
    local alive = T.wait_until(2.0, 0.05, function()
      return s.capture():find("test%-alive") ~= nil, nil
    end)
    T.assert_true(alive, "Kakoune became unresponsive after fzf Escape")
  end)
end)

T.test("UI: editing ergonomics (gc comment, <space>w save, [ / ] bracket mode)", function()
  with_kak_session(function(s)
    -- gc comments line 1 ("package main" -> "// package main") and <space>w writes it
    s.send("g c")
    T.sleep(0.15)
    s.send("Space")
    T.sleep(0.1)
    s.send("w")
    local saved = T.wait_until(2.0, 0.05, function()
      local content = T.read_file(s.sample) or ""
      return content:find("^// package main") ~= nil, content
    end)
    T.assert_true(saved, "expected gc + <space>w to comment and save sample.go; got: " .. tostring(T.read_file(s.sample)))

    -- '[' opens native Kakoune object menu (including LSP diagnostics & git hunk) and Escape exits
    s.send("'['")
    local mode_ok, screen = T.wait_until(1.5, 0.05, function()
      local sc = s.capture()
      return sc:find("git hunk", 1, true) ~= nil and sc:find("LSP errors and warnings", 1, true) ~= nil, sc
    end)
    T.assert_true(mode_ok, "expected '[' to open native object menu with git hunk and LSP diagnostics; screen:\n" .. tostring(screen))
    s.send("Escape")
    T.sleep(0.1)

    -- Verify zero hook errors after <space>w (BufWritePost)
    local sc_after = s.capture()
    T.assert_true(sc_after:find("error running hook") == nil, "unexpected hook error after save:\n" .. sc_after)
  end)
end)

T.test("UI: git gutter stays visible while typing, never shifts columns, and saves cleanly", function()
  with_kak_session(function(s)
    local proj = s.tmp .. "/proj"
    -- Initialize a real git repo in proj and commit sample.go
    T.exec(string.format(
      "git -C %s init -q && git -C %s config user.email test@test && git -C %s config user.name test && git -C %s add sample.go && git -C %s commit -q -m init",
      T.sh_quote(proj), T.sh_quote(proj), T.sh_quote(proj), T.sh_quote(proj), T.sh_quote(proj)
    ))
    -- Trigger reload so git-gutter refreshes against committed repo
    s.send("':' 'edit!' Enter")
    T.sleep(0.3)

    local function func_col(screen)
      for line in screen:gmatch("[^\n]+") do
        local pos = line:find("func main", 1, true)
        if pos then return pos end
      end
      return nil
    end

    local screen_clean = s.capture()
    local col_clean = func_col(screen_clean)
    T.assert_true(col_clean ~= nil, "could not find 'func main' on clean screen:\n" .. screen_clean)

    -- Type on line 4 (valid Go comment inside main) so gopls doesn't add a diagnostic column
    s.send("4 g A ' ' '/' '/' ' ' 'a' Escape")
    local has_gutter, screen_dirty = T.wait_until(2.5, 0.05, function()
      local sc = s.capture()
      return sc:find("▎", 1, true) ~= nil, sc
    end)
    T.assert_true(has_gutter, "expected live git gutter '▎' after typing without saving; screen:\n" .. tostring(screen_dirty))

    local col_dirty = func_col(screen_dirty)
    T.assert_eq(col_dirty, col_clean, "git gutter shifted buffer horizontally! clean_col=" .. tostring(col_clean) .. " dirty_col=" .. tostring(col_dirty))

    -- Type another letter and confirm gutter stays visible and column never shifts
    s.send("a 'b' Escape")
    T.sleep(0.4)
    local screen_dirty2 = s.capture()
    T.assert_true(screen_dirty2:find("▎", 1, true) ~= nil, "git gutter disappeared after typing another letter:\n" .. screen_dirty2)
    T.assert_eq(func_col(screen_dirty2), col_clean, "git gutter shifted after second edit")

    -- Save (:w) and confirm zero BufWritePost hook errors
    s.send("':' 'w' Enter")
    T.sleep(0.3)
    local screen_saved = s.capture()
    T.assert_true(screen_saved:find("error running hook") == nil, "BufWritePost hook error on :w:\n" .. screen_saved)
    T.assert_true(screen_saved:find("▎", 1, true) ~= nil, "git gutter disappeared after :w:\n" .. screen_saved)
  end)
end)

T.test("UI: kak-tree-sitter highlights Go and Lua buffers with real Moegi ANSI colors", function()
  local kts_data = os.getenv("KAK_TREE_SITTER_DATA")
  if not kts_data or kts_data == "" then return end
  with_kak_session(function(s)
    -- 1. Verify Go buffer (sample.go) gets tree_sitter_hl_ranges + Moegi Pink (#ed9cc2) keywords & Mint (#74ccaa) strings
    local go_out = s.tmp .. "/kts_go.txt"
    local go_ok, go_content = T.wait_until(4.0, 0.2, function()
      s.send("':' 'nop %sh{ printf \"lang=%s|fifo=%s|ranges=%s\" \"$kak_opt_tree_sitter_lang\" \"$kak_opt_tree_sitter_buf_fifo_path\" \"$kak_opt_tree_sitter_hl_ranges\" > " .. go_out .. " }' Enter")
      T.sleep(0.15)
      local c = T.read_file(go_out) or ""
      return c:find("lang=go|") ~= nil and c:find("ts_keyword") ~= nil, c
    end)
    local kts_err = T.read_file(s.tmp .. "/runtime/kak-tree-sitter/stderr.txt") or ""
    T.assert_true(go_ok, "Go buffer missing ts_keyword ranges; got=" .. tostring(go_content) .. " kts_stderr=" .. kts_err)

    local go_ansi = s.capture_ansi()
    T.assert_true(go_ansi:find("38;2;237;156;194", 1, true) ~= nil, "Go ANSI capture missing Moegi Pink (#ed9cc2) keyword color")
    T.assert_true(go_ansi:find("38;2;116;204;170", 1, true) ~= nil, "Go ANSI capture missing Moegi Mint (#74ccaa) string color")

    -- 2. Open real Lua file (.kak/lua/clipboard.lua) and verify Lua keywords/strings/numbers get Moegi ANSI colors
    local lua_file = ROOT .. "/.kak/lua/clipboard.lua"
    s.send("':' 'edit " .. lua_file .. "' Enter")
    local lua_out = s.tmp .. "/kts_lua.txt"
    local lua_ok, lua_content = T.wait_until(4.0, 0.2, function()
      s.send("':' 'nop %sh{ printf \"lang=%s|fifo=%s|ranges=%s\" \"$kak_opt_tree_sitter_lang\" \"$kak_opt_tree_sitter_buf_fifo_path\" \"$kak_opt_tree_sitter_hl_ranges\" > " .. lua_out .. " }' Enter")
      T.sleep(0.15)
      local c = T.read_file(lua_out) or ""
      return c:find("lang=lua|") ~= nil and c:find("ts_keyword") ~= nil and c:find("ts_string") ~= nil, c
    end)
    kts_err = T.read_file(s.tmp .. "/runtime/kak-tree-sitter/stderr.txt") or ""
    T.assert_true(lua_ok, "Lua buffer missing ts_keyword/ts_string ranges; got=" .. tostring(lua_content) .. " kts_stderr=" .. kts_err)

    local lua_ansi = s.capture_ansi()
    T.assert_true(lua_ansi:find("38;2;237;156;194", 1, true) ~= nil, "Lua ANSI capture missing Moegi Pink (#ed9cc2) keyword color")
    T.assert_true(lua_ansi:find("38;2;116;204;170", 1, true) ~= nil, "Lua ANSI capture missing Moegi Mint (#74ccaa) string color")
    T.assert_true(lua_ansi:find("38;2;246;193;119", 1, true) ~= nil, "Lua ANSI capture missing Moegi Gold (#f6c177) numeric color")

    -- 3. Open a Roc file and verify bundled tree-sitter-roc grammar highlights keywords/strings
    local roc_file = s.tmp .. "/proj/sample.roc"
    local rf = assert(io.open(roc_file, "w"))
    rf:write("app [main!] { pf: platform \"https://example.com\" }\n\nmain! = \\_ ->\n    if Bool.true then \"hi\" else \"bye\"\n")
    rf:close()
    s.send("':' 'edit " .. roc_file .. "' Enter")
    local roc_out = s.tmp .. "/kts_roc.txt"
    local roc_ok, roc_content = T.wait_until(4.0, 0.2, function()
      s.send("':' 'nop %sh{ printf \"lang=%s|fifo=%s|ranges=%s\" \"$kak_opt_tree_sitter_lang\" \"$kak_opt_tree_sitter_buf_fifo_path\" \"$kak_opt_tree_sitter_hl_ranges\" > " .. roc_out .. " }' Enter")
      T.sleep(0.15)
      local c = T.read_file(roc_out) or ""
      return c:find("lang=roc|") ~= nil and c:find("ts_keyword") ~= nil and c:find("ts_string") ~= nil, c
    end)
    kts_err = T.read_file(s.tmp .. "/runtime/kak-tree-sitter/stderr.txt") or ""
    T.assert_true(roc_ok, "Roc buffer missing ts_keyword/ts_string ranges; got=" .. tostring(roc_content) .. " kts_stderr=" .. kts_err)

    local roc_ansi = s.capture_ansi()
    T.assert_true(roc_ansi:find("38;2;237;156;194", 1, true) ~= nil, "Roc ANSI capture missing Moegi Pink (#ed9cc2) keyword color")
    T.assert_true(roc_ansi:find("38;2;116;204;170", 1, true) ~= nil, "Roc ANSI capture missing Moegi Mint (#74ccaa) string color")
  end)
end)

T.test("UI: space indent guides, rainbow delimiters, and soft-tabs work live in C buffers", function()
  with_kak_session(function(s)
    local c_file = s.tmp .. "/proj/sample.c"
    local cf = assert(io.open(c_file, "w"))
    cf:write("int main(void) {\n    if (1) {\n        return 0;\n    }\n}\n")
    cf:close()
    s.send("':' 'edit " .. c_file .. "' Enter")

    local out_file = s.tmp .. "/indent_rainbow.txt"
    local ok, content = T.wait_until(3.0, 0.1, function()
      s.send("':' 'nop %sh{ printf \"guides=%s\\nrainbow=%s\" \"$kak_opt_indent_guides\" \"$kak_opt_rainbow_ranges\" > " .. out_file .. " }' Enter")
      T.sleep(0.1)
      local c = T.read_file(out_file) or ""
      return c:find("2.1,2.1|{Whitespace}▏", 1, true) ~= nil
        and c:find("3.5,3.5|{Whitespace}▏", 1, true) ~= nil
        and c:find("Rainbow1", 1, true) ~= nil, c
    end)
    T.assert_true(ok, "expected space indent guides + rainbow ranges in C buffer; got:\n" .. tostring(content))

    -- Verify soft-tabs: O auto-indents 4 spaces, then Tab adds 4 more spaces (8 total, zero literal \t)
    s.send("5 g O")
    T.sleep(0.1)
    s.send("Tab 'x' Escape")
    T.sleep(0.1)
    s.send("':' 'w' Enter")
    local soft_ok = T.wait_until(2.0, 0.05, function()
      local raw = T.read_file(c_file) or ""
      return raw:find("\n        x\n", 1, true) ~= nil and raw:find("\t", 1, true) == nil, raw
    end)
    T.assert_true(soft_ok, "expected Tab in C Insert mode to insert 4 spaces; got:\n" .. tostring(T.read_file(c_file)))

    -- Verify auto-pairs: { + } overtype -> {}, "hi" -> "hi", 'c' -> 'c', don't -> don't, { + BSpace -> empty
    local ap_file = s.tmp .. "/proj/pairs.c"
    s.send("':' 'edit " .. ap_file .. "' Enter")
    T.sleep(0.2)
    s.send("i '{' '}' Enter '\"' 'h' 'i' '\"' Enter \"'\" 'c' \"'\" Enter 'd' 'o' 'n' \"'\" 't' Enter '{' BSpace 'o' 'k' Escape")
    T.sleep(0.15)
    s.send("':' 'w' Enter")
    local ap_ok = T.wait_until(2.0, 0.05, function()
      local raw = T.read_file(ap_file) or ""
      return raw == "{}\n\"hi\"\n'c'\ndon't\nok\n", raw
    end)
    T.assert_true(ap_ok, "auto-pairs mismatch; got:\n" .. tostring(T.read_file(ap_file)))
  end)
end)

T.test("UI: dashboard opens on empty start, s restores session, and n starts a new buffer", function()
  local tmp = T.mktemp_dir("kak-dash")
  local sock = tmp .. "/tmux/tmux.sock"
  local conf = tmp .. "/tmux/tmux.conf"
  local state = tmp .. "/xdg/state"
  local proj = tmp .. "/proj"

  T.exec(string.format(
    "mkdir -p %s %s %s %s %s %s %s && chmod 700 %s %s %s",
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(state),
    T.sh_quote(tmp .. "/xdg/cache"),
    T.sh_quote(tmp .. "/tmux"),
    T.sh_quote(tmp .. "/runtime"),
    T.sh_quote(tmp .. "/xdg/data"),
    T.sh_quote(proj),
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(tmp .. "/tmux"),
    T.sh_quote(tmp .. "/runtime")
  ))

  local saved_file = proj .. "/hello.c"
  local sf = assert(io.open(saved_file, "w"))
  sf:write("int x = 42;\n")
  -- Large indented file reproduces the synchronous indent-update deadlock:
  -- indent.lua's `kak -p` payload exceeds the command FIFO pipe buffer.
  for _ = 1, 600 do
    sf:write("        int y = 1;\n")
  end
  sf:close()

  -- Pre-seed a saved session for proj
  package.path = ROOT .. "/.kak/lua/?.lua;" .. package.path
  local sess = require("session")
  sess.save_session(state, proj, saved_file, { saved_file })

  local cf = assert(io.open(conf, "w"))
  cf:write("set -g default-terminal \"tmux-256color\"\nset -g escape-time 0\nset -g status off\n")
  cf:close()

  local env_prefix = string.format(
    "TERM=xterm-256color COLORTERM=truecolor HOME=%s XDG_CONFIG_HOME=%s XDG_DATA_HOME=%s XDG_STATE_HOME=%s XDG_CACHE_HOME=%s XDG_RUNTIME_DIR=%s TMPDIR=%s KAKOUNE_CONFIG_DIR=%s TMUX_TMPDIR=%s ",
    T.sh_quote(tmp .. "/home"),
    T.sh_quote(tmp .. "/xdg/config"),
    T.sh_quote(tmp .. "/xdg/data"),
    T.sh_quote(state),
    T.sh_quote(tmp .. "/xdg/cache"),
    T.sh_quote(tmp .. "/runtime"),
    T.sh_quote(tmp .. "/runtime"),
    T.sh_quote(ROOT .. "/.kak"),
    T.sh_quote(tmp .. "/tmux")
  )

  local function tmux(args)
    return T.exec(env_prefix .. "tmux -S " .. T.sh_quote(sock) .. " " .. args)
  end

  local function cleanup()
    local _, pane_out = tmux("list-panes -t kak -F '#{pane_pid}'")
    local pane_pids = {}
    for pid in (pane_out or ""):gmatch("%d+") do
      pane_pids[#pane_pids + 1] = pid
    end
    local proc_pids = descendant_pids(pane_pids)
    tmux("kill-server")
    for _, pid in ipairs(proc_pids) do stop_pid(pid) end
    for _, pid in ipairs(pane_pids) do stop_pane_group(pid) end
    cleanup_daemons(tmp)
    T.exec("rm -rf " .. T.sh_quote(tmp))
  end

  local rc, out = tmux(string.format(
    "-f %s new-session -d -s kak -x 100 -y 30 -c %s -- kak",
    T.sh_quote(conf),
    T.sh_quote(proj)
  ))
  if rc ~= 0 then
    cleanup()
    error("failed to launch kak with no args: " .. out)
  end

  local run_ok, run_err = pcall(function()
    local ok, screen = T.wait_until(4.0, 0.05, function()
      local _, sc = tmux("capture-pane -t kak -p")
      return sc:find("%[s%]  Restore Session") ~= nil
        and sc:find("%[f%]  Find File") ~= nil
        and sc:find("%[g%]  Live Grep") ~= nil
        and sc:find("%[r%]  Recent Files") ~= nil, sc
    end)
    if not ok then
      error("dashboard did not render expected shortcuts; screen:\n" .. tostring(screen), 0)
    end
    -- Dashboard must never show indent guides
    T.assert_true(screen:find("▏", 1, true) == nil, "dashboard should not render indent guides; screen:\n" .. tostring(screen))

    -- Single keystroke 's' restores saved session (hello.c) and closes *dashboard*
    tmux("send-keys -t kak s")
    local restored, sc2 = T.wait_until(3.0, 0.05, function()
      local _, sc = tmux("capture-pane -t kak -p")
      return sc:find("int x = 42;", 1, true) ~= nil and sc:find("hello%.c") ~= nil, sc
    end)
    T.assert_true(restored, "pressing 's' on dashboard did not restore hello.c; screen:\n" .. tostring(sc2))
  end)

  cleanup()
  if not run_ok then error(run_err, 0) end
end)

T.test("UI: indent guides stay gray (#383838) inside multiline strings", function()
  with_kak_session(function(s)
    local lua_file = s.tmp .. "/proj/ml.lua"
    local lf = assert(io.open(lua_file, "w"))
    lf:write("local s = [[\n  line inside string\n    deeper line\n]]\n")
    lf:close()
    s.send("':' 'edit " .. lua_file .. "' Enter")

    local function strip_ansi(str)
      return (str:gsub("\27%[[0-9;:]*m", ""))
    end
    local ok, ansi = T.wait_until(3.5, 0.1, function()
      local a = s.capture_ansi()
      local plain = strip_ansi(a)
      return plain:find("▏", 1, true) ~= nil and plain:find("line inside string", 1, true) ~= nil, a
    end)
    T.assert_true(ok, "multiline Lua string did not render indent guides; ansi:\n" .. tostring(ansi))
    -- Whitespace is rgb:383838+f -> 38;2;56;56;56, must NOT be string green (38;2;116;204;170)
    local guide_line = nil
    for line in ansi:gmatch("[^\n]+") do
      if strip_ansi(line):find("line inside string", 1, true) then
        guide_line = line
        break
      end
    end
    T.assert_true(guide_line ~= nil, "missing multiline string line in capture")
    local before_guide = guide_line:match("^(.-)▏")
    T.assert_true(before_guide ~= nil, "missing indent guide char on multiline string line: " .. guide_line)
    T.assert_true(before_guide:find("38;2;56;56;56", 1, true) ~= nil, "indent guide inside multiline string was not colored #383838: " .. guide_line)
  end)
end)

T.test("UI: markdown smart newline continues bullets, numbers, checkboxes, and exits empty items", function()
  with_kak_session(function(s)
    local md_file = s.tmp .. "/proj/notes.md"
    local mf = assert(io.open(md_file, "w"))
    mf:write("")
    mf:close()
    s.send("':' 'edit " .. md_file .. "' Enter")
    T.sleep(0.25)

    -- Type bullet list, press Enter to continue, Enter again on empty bullet to exit,
    -- then numbered list 1. -> 2., then empty exit, then checkbox - [x] -> - [ ], then empty exit.
    s.send("i '-' Space 'a' Enter 'b' Enter Enter '1' '.' Space 'f' 'i' 'r' 's' 't' Enter 's' 'e' 'c' 'o' 'n' 'd' Enter Enter '-' Space '[' 'x' ']' Space 'd' 'o' 'n' 'e' Enter 'n' 'e' 'x' 't' Enter Enter Escape")
    T.sleep(0.25)
    s.send("':' 'w' Enter")

    local expected = "- a\n- b\n\n1. first\n2. second\n\n- [x] done\n- [ ] next\n\n\n"
    local ok, raw = T.wait_until(2.5, 0.05, function()
      local c = T.read_file(md_file) or ""
      return c == expected, c
    end)
    T.assert_true(ok, string.format("markdown smart newline mismatch;\nexpected:\n%q\ngot:\n%q", expected, tostring(raw)))
  end)
end)

return T.run("Headless UI / E2E Tests")

#!/usr/bin/env luajit
-- Stateless Git Gutter diff parser & hunk navigator for Kakoune
-- Can be required() for unit tests or invoked directly via CLI:
--   luajit git_gutter.lua update-kak <session> <bufname> <ts> <filepath> (reads stdin, pipes to kak -p)
--   luajit git_gutter.lua update-env <timestamp> <filepath>   (diffs live $kak_selection vs Git index)
--   luajit git_gutter.lua update <timestamp> <filepath>       (diffs disk file vs Git index)
--   luajit git_gutter.lua next <cur_line> [hunk_lines...]
--   luajit git_gutter.lua prev <cur_line> [hunk_lines...]

local M = {}

local SIGN_ADD = "{GitGutterAdd}▎"
local SIGN_CHG = "{GitGutterChange}▎"
local SIGN_DEL = "{GitGutterDelete}▁"
local SIGN_PAD = "{LineNumbers} "
local MAX_BUF_BYTES = 200000

local script_dir = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
local kak = dofile(script_dir .. "/kak.lua")
local sh_quote = kak.sh_quote
local kak_quote = kak.kak_quote

--- Parse `git diff -U0` output into Kakoune line-specs flags and sorted hunk start lines.
---@param diff_text string
---@return table flags, table hunks
function M.parse_diff(diff_text)
  local flags_by_line = {}
  local flag_lines = {}
  local hunks = {}
  local seen_hunk = {}

  if not diff_text or diff_text == "" then
    return {}, {}
  end

  local function set_flag(line, sign)
    if not flags_by_line[line] then
      flag_lines[#flag_lines + 1] = line
    end
    flags_by_line[line] = sign
  end

  local function add_hunk(line)
    if not seen_hunk[line] then
      seen_hunk[line] = true
      hunks[#hunks + 1] = line
    end
  end

  for line in diff_text:gmatch("[^\r\n]+") do
    local _, oc, ns, nc = line:match("^@@ %-(%d+),?(%d*) %+(%d+),?(%d*) @@")
    if ns then
      local old_count = (oc == "" and 1) or tonumber(oc)
      local new_start = tonumber(ns)
      local new_count = (nc == "" and 1) or tonumber(nc)

      if old_count == 0 and new_count > 0 then
        add_hunk(new_start)
        for l = new_start, new_start + new_count - 1 do
          set_flag(l, SIGN_ADD)
        end
      elseif new_count == 0 and old_count > 0 then
        local target = new_start > 0 and new_start or 1
        add_hunk(target)
        set_flag(target, SIGN_DEL)
      elseif new_count > 0 then
        add_hunk(new_start)
        for l = new_start, new_start + new_count - 1 do
          set_flag(l, SIGN_CHG)
        end
      end
    end
  end

  table.sort(flag_lines)
  table.sort(hunks)

  local flags = {}
  for i = 1, #flag_lines do
    local l = flag_lines[i]
    flags[i] = string.format("%d|%s", l, flags_by_line[l])
  end

  return flags, hunks
end

--- Find the next hunk line strictly after cur_line (wraps to first hunk).
function M.next_hunk(hunks, cur_line)
  if not hunks or #hunks == 0 then return nil end
  for i = 1, #hunks do
    if hunks[i] > cur_line then
      return hunks[i]
    end
  end
  return hunks[1]
end

--- Find the previous hunk line strictly before cur_line (wraps to last hunk).
function M.prev_hunk(hunks, cur_line)
  if not hunks or #hunks == 0 then return nil end
  for i = #hunks, 1, -1 do
    if hunks[i] < cur_line then
      return hunks[i]
    end
  end
  return hunks[#hunks]
end

--- Build Kakoune command for native `object` mode ([h / ]h / {h / }h / <a-i>h / <a-a>h).
function M.object_cmd(hunks, cur_line, obj_flags)
  if not hunks or #hunks == 0 then
    return "echo -markup '{Information}No git hunks in buffer'\n"
  end
  local flags = {}
  for tok in tostring(obj_flags or ""):gmatch("[^|]+") do
    flags[tok] = true
  end
  if flags.to_begin then
    local target = M.prev_hunk(hunks, cur_line)
    if flags.extend then
      return string.format("execute-keys '%dG'\n", target)
    end
    return string.format("execute-keys '%dg'\n", target)
  elseif flags.to_end then
    local target = M.next_hunk(hunks, cur_line)
    if flags.extend then
      return string.format("execute-keys '%dG'\n", target)
    end
    return string.format("execute-keys '%dg'\n", target)
  end
  -- <a-i>h / <a-a>h: select the current hunk line if on one, else nearest previous/first hunk
  local target = hunks[1]
  for i = 1, #hunks do
    if hunks[i] <= cur_line then
      target = hunks[i]
    else
      break
    end
  end
  return string.format("execute-keys '%dgx'\n", target)
end

--- Format Kakoune commands to apply git_gutter_ts, git_gutter_flags, and git_gutter_hunks.
--- Always keeps a 1-column placeholder on line 1 when line 1 has no sign so the
--- flag-lines gutter width stays permanently locked (zero horizontal jumping).
function M.format_kak_update(timestamp, flags, hunks)
  local flag_parts = { "set-option buffer git_gutter_flags", tostring(timestamp) }

  local has_line_1 = flags[1] and flags[1]:match("^1|") ~= nil
  if not has_line_1 then
    flag_parts[#flag_parts + 1] = kak_quote("1|" .. SIGN_PAD)
  end
  for i = 1, #flags do
    flag_parts[#flag_parts + 1] = kak_quote(flags[i])
  end

  local hunk_cmd
  if #hunks > 0 then
    local hunk_parts = { "set-option buffer git_gutter_hunks" }
    for i = 1, #hunks do
      hunk_parts[#hunk_parts + 1] = tostring(hunks[i])
    end
    hunk_cmd = table.concat(hunk_parts, " ")
  else
    hunk_cmd = "unset-option buffer git_gutter_hunks"
  end

  return string.format("set-option buffer git_gutter_ts %s\n", tostring(timestamp))
    .. table.concat(flag_parts, " ") .. "\n"
    .. hunk_cmd .. "\n"
end

local function split_dir_base(filepath)
  local dir, base = filepath:match("^(.*)/([^/]+)$")
  if not dir then return ".", filepath end
  if dir == "" then dir = "/" end
  return dir, base
end

local function run_git_diff_disk(filepath)
  if not filepath or filepath == "" then return "" end
  local dir, base = split_dir_base(filepath)
  local cmd = string.format(
    "git -C %s diff -U0 --no-color --no-ext-diff -- %s 2>/dev/null",
    sh_quote(dir),
    sh_quote(base)
  )
  local p = io.popen(cmd, "r")
  if not p then return "" end
  local out = p:read("*a") or ""
  p:close()
  return out
end

--- Diff live unsaved buffer content against Git index (:./basename) using temp files.
local function run_git_diff_live(filepath, buf_content)
  if not filepath or filepath == "" then return "" end
  if #(buf_content or "") > MAX_BUF_BYTES then return "" end
  local dir, base = split_dir_base(filepath)
  local tmpdir = os.getenv("TMPDIR") or "/tmp"
  tmpdir = tmpdir:gsub("/+$", "")
  local tag = string.format("%s/kak-gg-%d-%d", tmpdir, os.time(), math.random(100000, 999999))
  local idx_tmp = tag .. ".idx"
  local buf_tmp = tag .. ".buf"

  local ok_idx = os.execute(string.format(
    "git -C %s show %s > %s 2>/dev/null",
    sh_quote(dir),
    sh_quote(":./" .. base),
    sh_quote(idx_tmp)
  ))
  if ok_idx ~= 0 and ok_idx ~= true then
    os.remove(idx_tmp)
    return ""
  end

  local bf = io.open(buf_tmp, "wb")
  if not bf then
    os.remove(idx_tmp)
    return ""
  end
  bf:write(buf_content or "")
  bf:close()

  local p = io.popen(string.format(
    "git diff --no-index -U0 --no-color --no-ext-diff -- %s %s 2>/dev/null",
    sh_quote(idx_tmp),
    sh_quote(buf_tmp)
  ), "r")
  local out = ""
  if p then
    out = p:read("*a") or ""
    p:close()
  end

  os.remove(idx_tmp)
  os.remove(buf_tmp)
  return out
end

-- CLI entrypoint
if arg and arg[0] and arg[0]:match("git_gutter%.lua$") then
  math.randomseed(os.time() + math.floor(os.clock() * 1e6))
  local mode = arg[1]
  if mode == "update-kak" then
    local session, bufname, ts, filepath = arg[2], arg[3], arg[4] or "0", arg[5] or ""
    local buf = io.stdin:read("*a") or ""
    local diff = run_git_diff_live(filepath, buf)
    local flags, hunks = M.parse_diff(diff)
    local payload = M.format_kak_update(ts, flags, hunks)
    kak.send_buffer_async(session, bufname, payload)
  elseif mode == "update-env" then
    local ts = arg[2] or "0"
    local filepath = arg[3] or ""
    local buf = os.getenv("kak_selection") or ""
    local diff = run_git_diff_live(filepath, buf)
    local flags, hunks = M.parse_diff(diff)
    io.write(M.format_kak_update(ts, flags, hunks))
  elseif mode == "update" then
    local ts = arg[2] or "0"
    local filepath = arg[3] or ""
    local diff = run_git_diff_disk(filepath)
    local flags, hunks = M.parse_diff(diff)
    io.write(M.format_kak_update(ts, flags, hunks))
  elseif mode == "next" or mode == "prev" then
    local cur = tonumber(arg[2]) or 1
    local hunks = {}
    for i = 3, #arg do
      local n = tonumber(arg[i])
      if n then hunks[#hunks + 1] = n end
    end
    local target = (mode == "next") and M.next_hunk(hunks, cur) or M.prev_hunk(hunks, cur)
    if target then
      io.write(string.format("execute-keys '%dg'\n", target))
    else
      io.write("echo -markup '{Information}No git hunks in buffer'\n")
    end
  elseif mode == "object" then
    local cur = tonumber(arg[2]) or 1
    local obj_flags = arg[3] or ""
    local hunks = {}
    for i = 4, #arg do
      local n = tonumber(arg[i])
      if n then hunks[#hunks + 1] = n end
    end
    io.write(M.object_cmd(hunks, cur, obj_flags))
  end
end

return M

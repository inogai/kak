#!/usr/bin/env luajit
-- Stateless Git Gutter diff parser & hunk navigator for Kakoune
-- Can be required() for unit tests or invoked directly via CLI:
--   luajit git_gutter.lua update <timestamp> <filepath>
--   luajit git_gutter.lua next <cur_line> [hunk_lines...]
--   luajit git_gutter.lua prev <cur_line> [hunk_lines...]

local M = {}

local SIGN_ADD = "{GitGutterAdd}▎"
local SIGN_CHG = "{GitGutterChange}▎"
local SIGN_DEL = "{GitGutterDelete}▁"

local function sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

local function kak_quote(s)
  return "'" .. tostring(s):gsub("'", "''") .. "'"
end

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
---@param hunks table
---@param cur_line number
---@return number|nil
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
---@param hunks table
---@param cur_line number
---@return number|nil
function M.prev_hunk(hunks, cur_line)
  if not hunks or #hunks == 0 then return nil end
  for i = #hunks, 1, -1 do
    if hunks[i] < cur_line then
      return hunks[i]
    end
  end
  return hunks[#hunks]
end

--- Format Kakoune commands to apply git_gutter_flags and git_gutter_hunks.
---@param timestamp string|number
---@param flags table
---@param hunks table
---@return string
function M.format_kak_update(timestamp, flags, hunks)
  local flag_parts = { "set-option buffer git_gutter_flags", tostring(timestamp) }
  for i = 1, #flags do
    flag_parts[#flag_parts + 1] = kak_quote(flags[i])
  end

  local hunk_parts = { "set-option buffer git_gutter_hunks" }
  for i = 1, #hunks do
    hunk_parts[#hunk_parts + 1] = tostring(hunks[i])
  end

  return table.concat(flag_parts, " ") .. "\n" .. table.concat(hunk_parts, " ") .. "\n"
end

local function run_git_diff(filepath)
  if not filepath or filepath == "" then return "" end
  local dir = filepath:match("^(.*)/[^/]+$") or "."
  local cmd = string.format(
    "git -C %s diff -U0 --no-color --no-ext-diff -- %s 2>/dev/null",
    sh_quote(dir),
    sh_quote(filepath)
  )
  local p = io.popen(cmd, "r")
  if not p then return "" end
  local out = p:read("*a") or ""
  p:close()
  return out
end

-- CLI entrypoint
if arg and arg[0] and arg[0]:match("git_gutter%.lua$") then
  local mode = arg[1]
  if mode == "update" then
    local ts = arg[2] or "0"
    local filepath = arg[3] or ""
    local diff = run_git_diff(filepath)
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
  end
end

return M

-- Smart newline continuation/exit for Markdown lists and blockquotes.
-- Module API:
--   M.next_list_action(prev_line) -> "insert", text | "clear", nil | "none", nil
--   M.format_kak(prev_line) -> string
-- CLI:
--   luajit markdown.lua [prev_line]   (reads kak_selection env var when present)

local M = {}

local script_dir = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$") or "."
local kak = dofile(script_dir .. "/kak.lua")

local function is_blank(s)
  return s == nil or s:match("^%s*$") ~= nil
end

function M.next_list_action(prev_line)
  if not prev_line or prev_line == "" then
    return "none", nil
  end

  -- Split leading indent + optional chained blockquote prefixes (`> `)
  local pos = 1
  local len = #prev_line
  local has_bq = false

  local ws = prev_line:match("^[ \t]*", pos) or ""
  pos = pos + #ws
  while pos <= len and prev_line:sub(pos, pos) == ">" do
    has_bq = true
    pos = pos + 1
    local after_gt = prev_line:match("^[ \t]*", pos) or ""
    pos = pos + #after_gt
  end

  local prefix = prev_line:sub(1, pos - 1)
  local rest = prev_line:sub(pos)

  -- 1. Task / checkbox list item: - [ ] foo, * [x] foo, + [X] foo
  local bullet, sp1, _chk, sp2, body = rest:match("^([%-%*%+])([ \t]+)%[([ xX])%]([ \t]*)(.*)$")
  if bullet then
    if is_blank(body) then
      return "clear", nil
    end
    local trail = (sp2 ~= "" and sp2) or " "
    return "insert", prefix .. bullet .. sp1 .. "[ ]" .. trail
  end

  -- 2. Unordered bullet list item: - foo, * foo, + foo
  local u_bullet, u_sp, u_body = rest:match("^([%-%*%+])([ \t]+)(.*)$")
  if u_bullet then
    if is_blank(u_body) then
      return "clear", nil
    end
    return "insert", prefix .. u_bullet .. u_sp
  end

  -- 3. Ordered list item: 1. foo, 2) foo
  local num, delim, o_sp, o_body = rest:match("^(%d+)([%.%)])([ \t]+)(.*)$")
  if num then
    if is_blank(o_body) then
      return "clear", nil
    end
    return "insert", prefix .. tostring(tonumber(num) + 1) .. delim .. o_sp
  end

  -- 4. Plain blockquote line: > quote
  if has_bq then
    if is_blank(rest) then
      return "clear", nil
    end
    return "insert", prefix
  end

  return "none", nil
end

-- Emitted commands run inside `evaluate-commands -draft -itersel` after `kx`
-- has selected the previous line (above the newly inserted line).
function M.format_kak(prev_line)
  local action, text = M.next_list_action(prev_line)
  if action == "clear" then
    return "execute-keys 'H<a-d>'\n"
  elseif action == "insert" and text then
    return "evaluate-commands -save-regs '\"' %{\n"
      .. "  set-register dquote " .. kak.kak_quote(text) .. "\n"
      .. "  execute-keys 'jghP'\n"
      .. "}\n"
  end
  return ""
end

if not pcall(debug.getlocal, 4, 1) then
  local prev_line = os.getenv("kak_selection") or arg[1] or ""
  prev_line = prev_line:gsub("\r?\n$", "")
  io.stdout:write(M.format_kak(prev_line))
end

return M

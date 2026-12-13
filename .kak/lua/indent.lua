-- Space indentation guides via Kakoune replace-ranges.
-- Module API: M.compute(text, cfg_iw) -> { "line.col+1|{Whitespace}▏", ... }, detected_iw
-- CLI: luajit .kak/lua/indent.lua [--env | --kak <session> <bufname>] <timestamp> [indentwidth]

local M = {}

local string_byte = string.byte
local table_concat = table.concat

local function escape_kak(s)
  return (tostring(s):gsub("'", "''"))
end

local function sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.compute(text, cfg_iw)
  cfg_iw = tonumber(cfg_iw) or 4
  if cfg_iw <= 0 then return {}, 0 end

  local line_spaces = {}
  local line_nums = {}
  local count = 0
  local min_sp = 0

  local n = #text
  local i = 1
  local line_no = 1

  while i <= n do
    local sp = 0
    while i <= n and string_byte(text, i) == 32 do
      sp = sp + 1
      i = i + 1
    end
    if sp > 0 then
      count = count + 1
      line_nums[count] = line_no
      line_spaces[count] = sp
      if sp >= 2 and sp <= 8 and (min_sp == 0 or sp < min_sp) then
        min_sp = sp
      end
    end
    -- Skip rest of line
    local nl = text:find("\n", i, true)
    if not nl then break end
    i = nl + 1
    line_no = line_no + 1
  end

  local iw = (min_sp > 0) and min_sp or cfg_iw
  local guides = {}
  local g = 0
  for k = 1, count do
    local ln = line_nums[k]
    local sp = line_spaces[k]
    if sp >= iw then
      for col = 1, sp, iw do
        g = g + 1
        guides[g] = ln .. "." .. col .. "+1|{Whitespace}▏"
      end
    end
  end

  return guides, iw
end

function M.format_kak(ts, text, cfg_iw)
  local iw = tonumber(cfg_iw) or 4
  if iw <= 0 or #text > 200000 then
    return "set-option buffer indent_ts " .. ts .. "\nset-option buffer indent_guides " .. ts .. "\n"
  end
  local guides = M.compute(text, iw)
  if #guides == 0 then
    return "set-option buffer indent_ts " .. ts .. "\nset-option buffer indent_guides " .. ts .. "\n"
  end
  return "set-option buffer indent_ts " .. ts .. "\nset-option buffer indent_guides " .. ts .. " " .. table_concat(guides, " ") .. "\n"
end

if not pcall(debug.getlocal, 4, 1) then
  if arg[1] == "--kak" then
    local session, bufname, ts, iw = arg[2], arg[3], arg[4] or "0", arg[5] or "4"
    local text = io.stdin:read("*a") or ""
    local payload = M.format_kak(ts, text, iw)
    local p = io.popen("kak -p " .. sh_quote(session), "w")
    if p then
      p:write(string.format("evaluate-commands -buffer '%s' '%s'\n", escape_kak(bufname), escape_kak(payload)))
      p:close()
    end
  else
    local use_env = (arg[1] == "--env")
    local ts = use_env and (arg[2] or "0") or (arg[1] or "0")
    local iw = use_env and (arg[3] or "4") or (arg[2] or "4")
    local text = use_env and (os.getenv("kak_selection") or "") or (io.stdin:read("*a") or "")
    io.stdout:write(M.format_kak(ts, text, iw))
  end
end

return M

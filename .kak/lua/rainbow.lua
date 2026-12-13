-- Rainbow delimiters for (), [], {} using Moegi accent faces.
-- Module API: M.compute(text) -> { "line.col+1|Face", ... }
-- CLI: luajit .kak/lua/rainbow.lua [--env | --kak <session> <bufname>] <timestamp>

local M = {}

local string_byte = string.byte
local table_concat = table.concat

local FACES = { [0] = "Rainbow0", "Rainbow1", "Rainbow2", "Rainbow3" }

local function escape_kak(s)
  return (tostring(s):gsub("'", "''"))
end

local function sh_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.compute(text)
  local ranges = {}
  local r = 0
  local depth = 0
  local line_no = 1
  local col = 0
  local in_dq = false
  local in_line_comment = false
  local n = #text
  local i = 1

  while i <= n do
    local b = string_byte(text, i)

    if b == 10 then -- '\n'
      line_no = line_no + 1
      col = 0
      in_dq = false
      in_line_comment = false
      i = i + 1
    elseif in_line_comment then
      i = i + 1
    else
      col = col + 1
      if in_dq then
        if b == 92 then -- '\'
          if i + 1 <= n and string_byte(text, i + 1) ~= 10 then
            i = i + 2
            col = col + 1
          else
            i = i + 1
          end
        else
          if b == 34 then in_dq = false end -- '"'
          i = i + 1
        end
      elseif b == 34 then -- '"'
        in_dq = true
        i = i + 1
      elseif b == 47 and i < n and string_byte(text, i + 1) == 47 then -- '//'
        in_line_comment = true
        i = i + 2
      elseif b == 39 then -- '\'' char literal like 'a' or '\n'
        if i + 2 <= n and string_byte(text, i + 1) ~= 92 and string_byte(text, i + 1) ~= 10 and string_byte(text, i + 2) == 39 then
          i = i + 3
          col = col + 2
        elseif i + 3 <= n and string_byte(text, i + 1) == 92 and string_byte(text, i + 3) == 39 then
          i = i + 4
          col = col + 3
        else
          i = i + 1
        end
      elseif b == 40 or b == 91 or b == 123 then -- '(', '[', '{'
        r = r + 1
        ranges[r] = line_no .. "." .. col .. "+1|" .. FACES[depth % 4]
        depth = depth + 1
        i = i + 1
      elseif b == 41 or b == 93 or b == 125 then -- ')', ']', '}'
        r = r + 1
        if depth > 0 then
          depth = depth - 1
          ranges[r] = line_no .. "." .. col .. "+1|" .. FACES[depth % 4]
        else
          ranges[r] = line_no .. "." .. col .. "+1|DiagnosticError"
        end
        i = i + 1
      else
        i = i + 1
      end
    end
  end

  return ranges
end

function M.format_kak(ts, text)
  if #text > 200000 then
    return "set-option buffer rainbow_ts " .. ts .. "\nset-option buffer rainbow_ranges " .. ts .. "\n"
  end
  local ranges = M.compute(text)
  if #ranges == 0 then
    return "set-option buffer rainbow_ts " .. ts .. "\nset-option buffer rainbow_ranges " .. ts .. "\n"
  end
  return "set-option buffer rainbow_ts " .. ts .. "\nset-option buffer rainbow_ranges " .. ts .. " " .. table_concat(ranges, " ") .. "\n"
end

if not pcall(debug.getlocal, 4, 1) then
  if arg[1] == "--kak" then
    local session, bufname, ts = arg[2], arg[3], arg[4] or "0"
    local text = io.stdin:read("*a") or ""
    local payload = M.format_kak(ts, text)
    local p = io.popen("kak -p " .. sh_quote(session), "w")
    if p then
      p:write(string.format("evaluate-commands -buffer '%s' '%s'\n", escape_kak(bufname), escape_kak(payload)))
      p:close()
    end
  else
    local use_env = (arg[1] == "--env")
    local ts = use_env and (arg[2] or "0") or (arg[1] or "0")
    local text = use_env and (os.getenv("kak_selection") or "") or (io.stdin:read("*a") or "")
    io.stdout:write(M.format_kak(ts, text))
  end
end

return M

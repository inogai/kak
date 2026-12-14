-- Shared Kakoune quoting and async `kak -p` IPC helpers.

local M = {}

function M.escape_kak(s)
  return (tostring(s or ""):gsub("'", "''"))
end

function M.kak_quote(s)
  return "'" .. M.escape_kak(s) .. "'"
end

function M.sh_quote(s)
  return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

-- When invoked from Kakoune's synchronous `%<a-|>` pipe, a blocking `kak -p`
-- deadlocks once the payload exceeds the command FIFO buffer. Queue the write
-- in a detached shell so the pipe process exits and Kakoune drains the FIFO.
function M.send_async(session, payload)
  if not session or session == "" or not payload or payload == "" then
    return false
  end
  local tmp = os.tmpname()
  local f = io.open(tmp, "wb")
  if not f then return false end
  f:write(payload)
  f:close()
  os.execute(string.format(
    "(kak -p %s < %s >/dev/null 2>&1; rm -f %s) >/dev/null 2>&1 </dev/null &",
    M.sh_quote(session),
    M.sh_quote(tmp),
    M.sh_quote(tmp)
  ))
  return true
end

function M.send_buffer_async(session, bufname, payload)
  if not bufname or bufname == "" or not payload or payload == "" then
    return false
  end
  local wrapped = string.format(
    "evaluate-commands -buffer %s %s\n",
    M.kak_quote(bufname),
    M.kak_quote(payload)
  )
  return M.send_async(session, wrapped)
end

return M

#!/usr/bin/env luajit
-- Stateless cross-platform clipboard helper for Kakoune:
--   - Remote SSH: OSC52 first (tmux load-buffer -w / DCS passthrough, 74994B cap)
--   - Local macOS: pbcopy / pbpaste
--   - WSL: win32yank.exe (UTF-8 safe) / clip.exe / powershell.exe (with OSC52 fallback)
--   - Linux Wayland / X11: wl-copy / xclip / xsel (with OSC52 fallback)

local M = {}

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local OSC52_MAX_BYTES = 74994

function M.base64_encode(data)
  if not data or data == "" then return "" end
  local out = {}
  local len = #data
  local i = 1
  while i <= len do
    local b1 = data:byte(i) or 0
    local b2 = data:byte(i + 1)
    local b3 = data:byte(i + 2)
    local n = b1 * 65536 + (b2 or 0) * 256 + (b3 or 0)

    local c1 = math.floor(n / 262144) % 64 + 1
    local c2 = math.floor(n / 4096) % 64 + 1
    local c3 = math.floor(n / 64) % 64 + 1
    local c4 = n % 64 + 1

    out[#out + 1] = B64:sub(c1, c1)
    out[#out + 1] = B64:sub(c2, c2)
    out[#out + 1] = b2 and B64:sub(c3, c3) or "="
    out[#out + 1] = b3 and B64:sub(c4, c4) or "="
    i = i + 3
  end
  return table.concat(out)
end

--- Build an OSC52 escape sequence (wrapped in tmux DCS passthrough when in_tmux is true).
function M.build_osc52(text, in_tmux)
  text = text or ""
  if #text > OSC52_MAX_BYTES then
    text = text:sub(1, OSC52_MAX_BYTES)
  end
  local b64 = M.base64_encode(text)
  if in_tmux then
    return "\27Ptmux;\27\27]52;c;" .. b64 .. "\7\27\\"
  end
  return "\27]52;c;" .. b64 .. "\7"
end

--- Decide copy backend given environment & available commands.
function M.select_copy_backend(env, has_cmd)
  local is_ssh = (env.SSH_TTY and env.SSH_TTY ~= "")
    or (env.SSH_CONNECTION and env.SSH_CONNECTION ~= "")
    or (env.SSH_CLIENT and env.SSH_CLIENT ~= "")
  local is_wsl = (env.WSL_DISTRO_NAME and env.WSL_DISTRO_NAME ~= "")
    or (env.WSL_INTEROP and env.WSL_INTEROP ~= "")

  if is_ssh then
    return "osc52"
  end
  if has_cmd("pbcopy") then
    return "pbcopy"
  end
  if is_wsl then
    if has_cmd("win32yank.exe") then return "win32yank.exe" end
    if has_cmd("clip.exe") then return "clip.exe" end
  end
  if env.WAYLAND_DISPLAY and env.WAYLAND_DISPLAY ~= "" and has_cmd("wl-copy") then
    return "wl-copy"
  end
  if env.DISPLAY and env.DISPLAY ~= "" then
    if has_cmd("xclip") then return "xclip" end
    if has_cmd("xsel") then return "xsel" end
  end
  return "osc52"
end

--- Decide paste backend given environment & available commands.
function M.select_paste_backend(env, has_cmd)
  local is_wsl = (env.WSL_DISTRO_NAME and env.WSL_DISTRO_NAME ~= "")
    or (env.WSL_INTEROP and env.WSL_INTEROP ~= "")

  if has_cmd("pbpaste") then
    return "pbpaste"
  end
  if is_wsl then
    if has_cmd("win32yank.exe") then return "win32yank.exe" end
    if has_cmd("powershell.exe") then return "powershell.exe" end
  end
  if env.WAYLAND_DISPLAY and env.WAYLAND_DISPLAY ~= "" and has_cmd("wl-paste") then
    return "wl-paste"
  end
  if env.DISPLAY and env.DISPLAY ~= "" then
    if has_cmd("xclip") then return "xclip" end
    if has_cmd("xsel") then return "xsel" end
  end
  return nil
end

local function has_cmd_live(name)
  local ok = os.execute("command -v " .. name .. " >/dev/null 2>&1")
  return ok == 0 or ok == true
end

local function client_env(name)
  local v = os.getenv("kak_client_env_" .. name)
  if v and v ~= "" then return v end
  return os.getenv(name)
end

local function live_env()
  return {
    SSH_TTY = client_env("SSH_TTY"),
    SSH_CONNECTION = client_env("SSH_CONNECTION"),
    SSH_CLIENT = client_env("SSH_CLIENT"),
    WSL_DISTRO_NAME = client_env("WSL_DISTRO_NAME"),
    WSL_INTEROP = client_env("WSL_INTEROP"),
    WAYLAND_DISPLAY = client_env("WAYLAND_DISPLAY"),
    DISPLAY = client_env("DISPLAY"),
    TMUX = client_env("TMUX"),
    TMUX_PANE = client_env("TMUX_PANE"),
    TTY = client_env("TTY"),
  }
end

local function write_pipe(cmd, text)
  local p = io.popen(cmd, "w")
  if not p then return false end
  p:write(text)
  p:close()
  return true
end

local function resolve_tmux_pane_tty(pane)
  if not pane or pane == "" then return nil end
  local p = io.popen("tmux display-message -p -t '" .. pane:gsub("'", "'\\''") .. "' '#{pane_tty}' 2>/dev/null", "r")
  if not p then return nil end
  local tty = p:read("*l")
  p:close()
  if tty and tty ~= "" then return tty end
  return nil
end

local function write_osc52(text, env)
  text = text or ""
  if #text > OSC52_MAX_BYTES then
    text = text:sub(1, OSC52_MAX_BYTES)
  end
  local in_tmux = env.TMUX and env.TMUX ~= ""
  if in_tmux and has_cmd_live("tmux") then
    if write_pipe("tmux load-buffer -w - >/dev/null 2>&1", text) then
      return true
    end
  end
  local seq = M.build_osc52(text, in_tmux)
  local tty_path = (env.TTY and env.TTY ~= "") and env.TTY
    or (in_tmux and resolve_tmux_pane_tty(env.TMUX_PANE))
    or "/dev/tty"
  local f = io.open(tty_path, "wb")
  if f then
    f:write(seq)
    f:close()
    return true
  end
  return false
end

-- CLI entrypoint
if arg and arg[0] and arg[0]:match("clipboard%.lua$") then
  local mode = arg[1]
  local env = live_env()
  if mode == "copy" then
    local text = os.getenv("kak_main_reg_dquote") or io.read("*a") or ""
    local backend = M.select_copy_backend(env, has_cmd_live)
    if backend == "osc52" then
      write_osc52(text, env)
    elseif backend == "pbcopy" then
      write_pipe("pbcopy", text)
    elseif backend == "win32yank.exe" then
      write_pipe("win32yank.exe -i --crlf >/dev/null 2>&1", text)
    elseif backend == "clip.exe" then
      write_pipe("clip.exe >/dev/null 2>&1", text)
    elseif backend == "wl-copy" then
      write_pipe("wl-copy >/dev/null 2>&1", text)
    elseif backend == "xclip" then
      write_pipe("xclip -selection clipboard >/dev/null 2>&1", text)
    elseif backend == "xsel" then
      write_pipe("xsel --clipboard --input >/dev/null 2>&1", text)
    end
  elseif mode == "paste" then
    local backend = M.select_paste_backend(env, has_cmd_live)
    local cmd
    if backend == "pbpaste" then
      cmd = "pbpaste"
    elseif backend == "win32yank.exe" then
      cmd = "win32yank.exe -o --lf"
    elseif backend == "powershell.exe" then
      cmd = [[powershell.exe -NoProfile -Command "[Console]::OutputEncoding = [System.Text.Encoding]::UTF8; [Console]::Out.Write((Get-Clipboard -Raw))"]]
    elseif backend == "wl-paste" then
      cmd = "wl-paste -n"
    elseif backend == "xclip" then
      cmd = "xclip -o -selection clipboard"
    elseif backend == "xsel" then
      cmd = "xsel --clipboard --output"
    end
    if cmd then
      local p = io.popen(cmd, "r")
      if p then
        local out = p:read("*a") or ""
        p:close()
        if backend == "powershell.exe" then
          out = out:gsub("\r\n", "\n")
        end
        io.write(out)
      end
    end
  end
end

return M

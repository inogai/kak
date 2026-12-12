#!/usr/bin/env luajit
-- Moegi Dark file & grep line formatter for fzf pickers.
-- Usable both as a LuaJIT module (require("pick_fmt")) and as a CLI:
--   .kak/pick-fmt [file|grep]

local M = {}

local EXACT_ICONS = {
  makefile = "\27[38;2;243;165;128m\27[0m",
  justfile = "\27[38;2;243;165;128m\27[0m",
  dockerfile = "\27[38;2;95;181;190m󰡨\27[0m",
  kakrc = "\27[38;2;116;204;170m\27[0m",
  ["go.mod"] = "\27[38;2;95;181;190m\27[0m",
  ["go.sum"] = "\27[38;2;95;181;190m\27[0m",
}

local EXT_ICONS = {
  go = "\27[38;2;95;181;190m\27[0m",
  nix = "\27[38;2;112;152;212m\27[0m",
  kak = "\27[38;2;116;204;170m\27[0m",
  lua = "\27[38;2;112;152;212m\27[0m",
  rs = "\27[38;2;243;165;128m\27[0m",
  ts = "\27[38;2;95;181;190m\27[0m",
  tsx = "\27[38;2;95;181;190m\27[0m",
  jsx = "\27[38;2;95;181;190m\27[0m",
  js = "\27[38;2;246;193;119m\27[0m",
  mjs = "\27[38;2;246;193;119m\27[0m",
  cjs = "\27[38;2;246;193;119m\27[0m",
  json = "\27[38;2;246;193;119m\27[0m",
  jsonc = "\27[38;2;246;193;119m\27[0m",
  lock = "\27[38;2;246;193;119m\27[0m",
  toml = "\27[38;2;243;165;128m\27[0m",
  yaml = "\27[38;2;237;156;194m\27[0m",
  yml = "\27[38;2;237;156;194m\27[0m",
  md = "\27[38;2;160;165;214m\27[0m",
  markdown = "\27[38;2;160;165;214m\27[0m",
  asciidoc = "\27[38;2;160;165;214m\27[0m",
  sh = "\27[38;2;116;204;170m\27[0m",
  bash = "\27[38;2;116;204;170m\27[0m",
  zsh = "\27[38;2;116;204;170m\27[0m",
  nu = "\27[38;2;116;204;170m\27[0m",
  py = "\27[38;2;246;193;119m\27[0m",
  c = "\27[38;2;112;152;212m\27[0m",
  h = "\27[38;2;112;152;212m\27[0m",
  cpp = "\27[38;2;112;152;212m\27[0m",
  hpp = "\27[38;2;112;152;212m\27[0m",
  css = "\27[38;2;237;156;194m\27[0m",
  scss = "\27[38;2;237;156;194m\27[0m",
  html = "\27[38;2;243;165;128m\27[0m",
  scm = "\27[38;2;237;156;194mλ\27[0m",
  roc = "\27[38;2;237;156;194mλ\27[0m",
  kk = "\27[38;2;237;156;194mλ\27[0m",
  mbt = "\27[38;2;237;156;194mλ\27[0m",
  png = "\27[38;2;237;156;194m󰋩\27[0m",
  jpg = "\27[38;2;237;156;194m󰋩\27[0m",
  jpeg = "\27[38;2;237;156;194m󰋩\27[0m",
  svg = "\27[38;2;237;156;194m󰋩\27[0m",
  webp = "\27[38;2;237;156;194m󰋩\27[0m",
  conf = "\27[38;2;153;153;153m\27[0m",
  ini = "\27[38;2;153;153;153m\27[0m",
  txt = "\27[38;2;153;153;153m󰈙\27[0m",
  log = "\27[38;2;153;153;153m󰈙\27[0m",
}

local DEFAULT_ICON = "\27[38;2;153;153;153m󰈔\27[0m"
local GIT_ICON = "\27[38;2;255;135;135m\27[0m"
local DOCKER_ICON = "\27[38;2;95;181;190m󰡨\27[0m"

local DIM_OPEN = "\27[38;2;119;119;119m"
local LN_OPEN = "\27[38;2;246;193;119m"
local RST = "\27[0m"

local string_lower = string.lower
local string_sub = string.sub
local string_find = string.find
local string_byte = string.byte
local string_gsub = string.gsub

function M.icon_for(name)
  local low = string_lower(name)
  local exact = EXACT_ICONS[low]
  if exact then return exact end
  if string_sub(low, 1, 11) == "dockerfile." then return DOCKER_ICON end
  if string_sub(low, 1, 4) == ".git" then return GIT_ICON end

  local len = #low
  for i = len, 1, -1 do
    local b = string_byte(low, i)
    if b == 46 then -- '.'
      local ext = string_sub(low, i + 1)
      return EXT_ICONS[ext] or DEFAULT_ICON
    elseif b == 47 then -- '/'
      break
    end
  end
  return DEFAULT_ICON
end

function M.split_path(path)
  local len = #path
  for i = len, 1, -1 do
    if string_byte(path, i) == 47 then -- '/'
      return string_sub(path, 1, i - 1), string_sub(path, i + 1)
    end
  end
  return "", path
end

local function strip_ansi(s)
  if not string_find(s, "\27", 1, true) then return s end
  return (string_gsub(s, "\27%[[0-9;]*m", ""))
end

function M.format_file(path)
  if path == "" then return nil end
  local dir, base = M.split_path(path)
  local ic = M.icon_for(base)
  if dir ~= "" then
    return path .. "\t" .. ic .. " " .. base .. " " .. DIM_OPEN .. dir .. RST
  end
  return path .. "\t" .. ic .. " " .. base
end

function M.format_grep(line)
  if line == "" then return nil end
  local c1 = string_find(line, ":", 1, true)
  if not c1 then return nil end
  local c2 = string_find(line, ":", c1 + 1, true)
  if not c2 then return nil end
  local c3 = string_find(line, ":", c2 + 1, true)
  if not c3 then return nil end

  local file = strip_ansi(string_sub(line, 1, c1 - 1))
  local ln = strip_ansi(string_sub(line, c1 + 1, c2 - 1))
  local col = strip_ansi(string_sub(line, c2 + 1, c3 - 1))
  local text = string_sub(line, c3 + 1)

  local dir, base = M.split_path(file)
  local ic = M.icon_for(base)
  if dir ~= "" then
    return file .. "\t" .. ln .. "\t" .. col .. "\t" .. ic .. " " .. base .. ":" .. LN_OPEN .. ln .. RST .. " " .. DIM_OPEN .. dir .. RST .. "  " .. text
  end
  return file .. "\t" .. ln .. "\t" .. col .. "\t" .. ic .. " " .. base .. ":" .. LN_OPEN .. ln .. RST .. "  " .. text
end

function M.run(mode)
  local fn = (mode == "grep") and M.format_grep or M.format_file
  local out = {}
  local n = 0
  local write = io.stdout.write
  local stdout = io.stdout

  for line in io.stdin:lines() do
    local res = fn(line)
    if res then
      n = n + 1
      out[n] = res
      if n == 512 then
        write(stdout, table.concat(out, "\n"), "\n")
        n = 0
        out = {}
      end
    end
  end
  if n > 0 then
    write(stdout, table.concat(out, "\n"), "\n")
  end
end

-- Execute as CLI when invoked directly (not via require)
if not pcall(debug.getlocal, 4, 1) then
  M.run(arg[1] or "file")
end

return M

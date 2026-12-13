#!/usr/bin/env luajit
-- Moegi Dark file & grep line formatter for fzf pickers.
-- Usable both as a LuaJIT module (require("pick_fmt")) and as a CLI:
--   .kak/pick-fmt [file|grep]

local M = {}

local RST = "\27[39m"
local function fg(r, g, b, s)
  return string.format("\27[38;2;%d;%d;%dm%s%s", r, g, b, s, RST)
end

local EXACT_ICONS = {
  makefile = fg(243, 165, 128, ""),
  justfile = fg(243, 165, 128, ""),
  dockerfile = fg(95, 181, 190, "󰡨"),
  kakrc = fg(116, 204, 170, ""),
  ["go.mod"] = fg(95, 181, 190, ""),
  ["go.sum"] = fg(95, 181, 190, ""),
}

local EXT_ICONS = {
  go = fg(95, 181, 190, ""),
  nix = fg(112, 152, 212, ""),
  kak = fg(116, 204, 170, ""),
  lua = fg(112, 152, 212, ""),
  rs = fg(243, 165, 128, ""),
  ts = fg(95, 181, 190, ""),
  tsx = fg(95, 181, 190, ""),
  jsx = fg(95, 181, 190, ""),
  js = fg(246, 193, 119, ""),
  mjs = fg(246, 193, 119, ""),
  cjs = fg(246, 193, 119, ""),
  json = fg(246, 193, 119, ""),
  jsonc = fg(246, 193, 119, ""),
  lock = fg(246, 193, 119, ""),
  toml = fg(243, 165, 128, ""),
  yaml = fg(237, 156, 194, ""),
  yml = fg(237, 156, 194, ""),
  md = fg(160, 165, 214, ""),
  markdown = fg(160, 165, 214, ""),
  asciidoc = fg(160, 165, 214, ""),
  sh = fg(116, 204, 170, ""),
  bash = fg(116, 204, 170, ""),
  zsh = fg(116, 204, 170, ""),
  nu = fg(116, 204, 170, ""),
  py = fg(246, 193, 119, ""),
  c = fg(112, 152, 212, ""),
  h = fg(112, 152, 212, ""),
  cpp = fg(112, 152, 212, ""),
  hpp = fg(112, 152, 212, ""),
  css = fg(237, 156, 194, ""),
  scss = fg(237, 156, 194, ""),
  html = fg(243, 165, 128, ""),
  scm = fg(237, 156, 194, "λ"),
  roc = fg(237, 156, 194, "λ"),
  kk = fg(237, 156, 194, "λ"),
  mbt = fg(237, 156, 194, "λ"),
  png = fg(237, 156, 194, "󰋩"),
  jpg = fg(237, 156, 194, "󰋩"),
  jpeg = fg(237, 156, 194, "󰋩"),
  svg = fg(237, 156, 194, "󰋩"),
  webp = fg(237, 156, 194, "󰋩"),
  conf = fg(153, 153, 153, ""),
  ini = fg(153, 153, 153, ""),
  txt = fg(153, 153, 153, "󰈙"),
  log = fg(153, 153, 153, "󰈙"),
}

local DEFAULT_ICON = fg(153, 153, 153, "󰈔")
local GIT_ICON = fg(255, 135, 135, "")
local DOCKER_ICON = fg(95, 181, 190, "󰡨")

local DIM_OPEN = "\27[38;2;119;119;119m"
local LN_OPEN = "\27[38;2;246;193;119m"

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

local function preserve_bg_resets(s)
  if not string_find(s, "\27", 1, true) then return s end
  return (string_gsub(s, "\27%[0?m", RST))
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
  local text = preserve_bg_resets(string_sub(line, c3 + 1))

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

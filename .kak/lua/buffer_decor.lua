#!/usr/bin/env luajit
-- Combined buffer decoration pass: computes both rainbow delimiters and indent guides
-- in a single LuaJIT invocation (~0.4ms compute, 1 process spawn instead of 2).

local script_dir = debug.getinfo(1, "S").source:match("^@(.+)/[^/]+$")
if script_dir then
  package.path = script_dir .. "/?.lua;" .. package.path
end

local rainbow = require("rainbow")
local indent = require("indent")

local M = {}

function M.format_kak(ts, text, cfg_iw)
  if #text > 200000 then
    return "set-option buffer decor_ts " .. ts .. "\n"
  end
  local rb_ranges = rainbow.compute(text)
  local ind_guides = indent.compute(text, cfg_iw)
  local parts = {
    "set-option buffer decor_ts " .. ts,
    (#rb_ranges > 0)
      and ("set-option buffer rainbow_ranges " .. ts .. " " .. table.concat(rb_ranges, " "))
      or ("set-option buffer rainbow_ranges " .. ts),
    (#ind_guides > 0)
      and ("set-option buffer indent_guides " .. ts .. " " .. table.concat(ind_guides, " "))
      or ("set-option buffer indent_guides " .. ts),
  }
  return table.concat(parts, "\n") .. "\n"
end

if not pcall(debug.getlocal, 4, 1) then
  local use_env = (arg[1] == "--env")
  local ts = use_env and (arg[2] or "0") or (arg[1] or "0")
  local iw = use_env and (arg[3] or "4") or (arg[2] or "4")
  local text = use_env and (os.getenv("kak_selection") or "") or (io.stdin:read("*a") or "")
  io.stdout:write(M.format_kak(ts, text, iw))
end

return M

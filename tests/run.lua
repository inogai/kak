#!/usr/bin/env luajit
-- Test runner: luajit tests/run.lua [--unit | --e2e]

local mode = arg[1] or "all"
local ok = true

if mode == "all" or mode == "--unit" then
  ok = require("tests.unit_test") and ok
end

if mode == "all" or mode == "--e2e" then
  ok = require("tests.ui_e2e_test") and ok
end

os.exit(ok and 0 or 1)

-- SPDX-License-Identifier: MIT
-- hypr/phone.lua's refresh-rate rule under a stub of Hyprland's Lua API: the
-- saved rate, else the device default, becomes a monitor rule of the config
-- (so a reload, even with the screen off, keeps it), only when the panel lists
-- it; with neither, no rule at all. CASE names the monitor list, HOME holds
-- the saved rate, OMAMOBILE_RATE_DEFAULT_FILE the device default.
-- Run from the package directory: CASE=... HOME=... OMAMOBILE_RATE_DEFAULT_FILE=... EXPECT=... lua test/phone-rate.lua
-- EXPECT: the mode the rule must carry, or "none" for no rule.
local case, expect = os.getenv("CASE") or "husky", os.getenv("EXPECT")
local noop = function() end
local monitors = {}
local cases = {
  husky = { { name = "DSI-1", x = 0, y = 0, scale = 3.2, transform = 1, mode = { width = 1344, height = 2992 },
    available_modes = { { width = 1344, height = 2992, refresh_rate = 120.0 }, { width = 1344, height = 2992, refresh_rate = 60.0 } } } },
  none = {},
}
local function dsp(name) return function(arg) return { dsp = name, arg = arg } end end
hl = {
  on = noop, exec_cmd = noop, config = noop, window_rule = noop, layer_rule = noop, animation = noop, curve = noop,
  device = noop, unbind = noop,
  dsp = { window = { cycle_next = dsp("cycle_next"), bring_to_top = dsp("bring_to_top") }, focus = dsp("focus") },
  get_monitors = function() return cases[case] end,
  monitor = function(t) monitors[#monitors + 1] = t end,
}
o = { bind = noop, bind_hold = noop, launch = function(c) return c end, launch_on_start = noop,
  cmd_present = function() return false end }
local real_open = io.open
io.open = function(path, ...)
  if path == "/usr/share/omamobile/hypr/device.lua" then return nil end
  return real_open(path, ...)
end
dofile("hypr/phone.lua")
local label = case .. ", expect " .. tostring(expect)
if expect == "none" then
  if #monitors ~= 0 then print("not ok - " .. label .. ": a rule was added: " .. tostring(monitors[1].mode)); os.exit(1) end
else
  local m = monitors[1]
  if #monitors ~= 1 or m.output ~= "DSI-1" or m.mode ~= expect or m.transform ~= 1 or m.scale ~= 3.2 or m.position ~= "0x0" then
    print("not ok - " .. label .. ": got " .. (m and tostring(m.mode) .. " transform " .. tostring(m.transform) or "no rule")); os.exit(1)
  end
end
print("ok - " .. label)

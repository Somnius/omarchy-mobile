-- SPDX-License-Identifier: MIT
-- hypr/phone.lua's refresh-rate rule under a stub of Hyprland's Lua API: the
-- saved rate, else the device default, becomes a monitor rule of the config
-- (so a reload, even with the screen off, keeps it), only when the panel lists
-- it; with neither, no rule at all. CASE names the monitor list, HOME holds
-- the saved rate, OMAMOBILE_RATE_DEFAULT_FILE the device default.
-- Run from the package directory: CASE=... HOME=... OMAMOBILE_RATE_DEFAULT_FILE=... EXPECT=... lua test/phone-rate.lua
-- EXPECT: the mode the rule must carry, or "none" for no rule.
-- LAYOUT=<rate>|off: after loading, the panel reports that rate (or the screen off) and monitor.layout_changed
-- fires; LAYOUT_EXPECT is "apply" when the rate must be applied again, "none" when nothing may run.
local case, expect = os.getenv("CASE") or "husky", os.getenv("EXPECT")
local layout, layout_expect = os.getenv("LAYOUT"), os.getenv("LAYOUT_EXPECT")
if layout == "" then layout = nil end
local handlers, execs = {}, {}
local noop = function() end
local monitors, touch = {}, {}
-- As Hyprland 0.57's Lua monitor: width/height the pixel size, available_modes in pixels, mode the logical
-- size (pixels divided by the scale, turned when the transform is odd), which must not be used for the token.
local function mon(name, w, h, scale, transform, modes)
  local lw, lh = w / scale, h / scale
  if transform % 2 == 1 then lw, lh = lh, lw end
  local am = {}
  for _, r in ipairs(modes) do am[#am + 1] = { width = r[1], height = r[2], refresh_rate = r[3] } end
  return { name = name, x = 0, y = 0, scale = scale, transform = transform, width = w, height = h,
    mode = { width = lw, height = lh, refresh_rate = 60.0 }, available_modes = am }
end
local cases = {
  husky = { mon("DSI-1", 1344, 2992, 3.2, 1, { { 1344, 2992, 120.0 }, { 1344, 2992, 60.0 } }) },
  none = {},
  -- the pixel size reported turned: the token comes from the swapped size
  swapped = { mon("DSI-1", 2992, 1344, 3.2, 1, { { 1344, 2992, 60.0 } }) },
  -- unrotated at scale 3.2
  upright = { mon("DSI-1", 1344, 2992, 3.2, 0, { { 1344, 2992, 120.0 }, { 1344, 2992, 60.0 } }) },
  -- one monitor that is not a built-in panel name
  other = { mon("HDMI-A-1", 1344, 2992, 3.2, 1, { { 1344, 2992, 60.0 } }) },
}
local function dsp(name) return function(arg) return { dsp = name, arg = arg } end end
hl = {
  on = function(ev, fn) handlers[ev] = handlers[ev] or {}; table.insert(handlers[ev], fn) end,
  exec_cmd = function(c) execs[#execs + 1] = c end, window_rule = noop, layer_rule = noop, animation = noop, curve = noop,
  device = noop, unbind = noop,
  dsp = { window = { cycle_next = dsp("cycle_next"), bring_to_top = dsp("bring_to_top") }, focus = dsp("focus") },
  get_monitors = function() return cases[case] end,
  monitor = function(t) monitors[#monitors + 1] = t end,
  config = function(t) if t.input then touch[#touch + 1] = t.input.touchdevice end end,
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
  if #monitors ~= 0 or #touch ~= 0 then print("not ok - " .. label .. ": a rule was added: " .. tostring(monitors[1].mode)); os.exit(1) end
else
  local m, want_out = monitors[1], cases[case][1].name
  local tc = touch[1]
  if #touch ~= 1 or tc.transform ~= cases[case][1].transform or tc.output ~= want_out then
    print("not ok - " .. label .. ": the touch transform was not kept with the screen"); os.exit(1)
  end
  if #monitors ~= 1 or m.output ~= want_out or m.mode ~= expect or m.transform ~= cases[case][1].transform or m.scale ~= 3.2 or m.position ~= "0x0" then
    print("not ok - " .. label .. ": got " .. (m and tostring(m.mode) .. " transform " .. tostring(m.transform) or "no rule")); os.exit(1)
  end
end
if layout then
  for _, m in ipairs(cases[case]) do
    m.refresh_rate = tonumber(layout) or 120.0
    m.dpms_status = layout ~= "off"
  end
  execs = {}
  for _, fn in ipairs(handlers["monitor.layout_changed"] or {}) do fn() end
  local applied = #execs == 1 and execs[1]:find("display.sh", 1, true) and execs[1]:find("apply", 1, true)
  label = label .. ", layout at " .. layout .. " expect " .. tostring(layout_expect)
  if (layout_expect == "apply" and not applied) or (layout_expect ~= "apply" and #execs ~= 0) then
    print("not ok - " .. label .. ": ran " .. #execs .. " command(s)"); os.exit(1)
  end
end
print("ok - " .. label)

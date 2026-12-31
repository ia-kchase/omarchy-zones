-- Zone tiling for big 4K screens (a large TV or monitor), FancyZones style.
--
-- On a qualifying screen every workspace uses the "lua:zones" layout: windows
-- fill the active layout's zones in order (zones.conf); empty zones stay empty,
-- so a lone window does not go full screen. Past the last zone, the workspace
-- falls back to an even grid. Super + F still makes a window full screen.
-- Super + Shift + arrows move a window to the zone in that direction, empty or
-- not (a window already there swaps places); elsewhere they swap as before.
-- Every other screen keeps the normal dwindle layout by default, unless a
-- specific zone layout is picked for an individual workspace.
--
-- Each workspace can have its own layout, picked with the Zones bar widget
-- (kchase.zones), or:
--   hyprctl eval 'zones_select("quad-rows")'        the focused workspace
--   hyprctl eval 'zones_select("quad-rows", 23)'    workspace 23
--   hyprctl eval 'zones_select("auto", 23)'         Hyprland's normal tiling on 23
--   hyprctl eval 'zones_select("quad-rows", "default")'
-- On qualifying screens, a workspace with no choice uses the default zone
-- layout. On other screens, a workspace with no choice keeps Hyprland's normal
-- automatic split. "auto" gives a workspace the normal split on any screen. Choices are kept across restarts in
-- ~/.local/state/hypr/zones-workspaces (one "ID LAYOUT" per line) and the
-- default in ~/.local/state/hypr/zones-active.
--
-- A screen qualifies when its mode is at least 3840x2160 and its logical width
-- (pixels / scale) is at least MIN_LOGICAL_WIDTH: a large 4K screen run at or
-- near native scale. A 27" 4K monitor at scale 1.5-2 does not; laptop panels
-- (eDP) never do. The qualifying screens are written to
-- ~/.local/state/hypr/zones-monitors for the widget.

local MIN_LOGICAL_WIDTH = 3000
local LAYOUT = "lua:zones"
local DEFAULT = "quad-columns"

local HOME = os.getenv("HOME")
local CONF = HOME .. "/.config/hypr/zones.conf"
local STATE_DIR = (os.getenv("XDG_STATE_HOME") or (HOME .. "/.local/state")) .. "/hypr"
local ACTIVE_FILE = STATE_DIR .. "/zones-active"
local MONITORS_FILE = STATE_DIR .. "/zones-monitors"
local WORKSPACES_FILE = STATE_DIR .. "/zones-workspaces"

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

local function read_layouts()
  local layouts, order = {}, {}
  local f = io.open(CONF, "r")
  if not f then return layouts, order end
  for line in f:lines() do
    if not line:match("^%s*#") and line:match("%S") then
      local id, name, spec = line:match("^([^|]*)|([^|]*)|(.*)$")
      id = id and trim(id)
      if id and id:match("^[%w_-]+$") and not layouts[id] then
        local zones = {}
        for sx, sy, sw, sh in spec:gmatch("([%d.]+),([%d.]+),([%d.]+),([%d.]+)") do
          local x, y, w, h = tonumber(sx), tonumber(sy), tonumber(sw), tonumber(sh)
          if x and y and w and h and w > 0 and h > 0 and x + w <= 1.001 and y + h <= 1.001 then
            zones[#zones + 1] = { x = x, y = y, w = w, h = h }
          end
        end
        if #zones > 0 then
          layouts[id] = { id = id, name = trim(name), zones = zones }
          order[#order + 1] = id
        end
      end
    end
  end
  f:close()
  return layouts, order
end

local function read_line(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local s = f:read("l")
  f:close()
  return s and trim(s) or nil
end

local function write_line(path, s)
  os.execute("mkdir -p '" .. STATE_DIR .. "'")
  local f = io.open(path, "w")
  if not f then return false end
  f:write(s, "\n")
  f:close()
  return true
end

local function read_workspaces()
  local map = {}
  local f = io.open(WORKSPACES_FILE, "r")
  if not f then return map end
  for line in f:lines() do
    local ws, id = line:match("^%s*(-?%d+)%s+([%w_-]+)%s*$")
    if ws then map[tonumber(ws)] = id end
  end
  f:close()
  return map
end

local function write_workspaces(map)
  os.execute("mkdir -p '" .. STATE_DIR .. "'")
  local ids = {}
  for ws in pairs(map) do ids[#ids + 1] = ws end
  table.sort(ids)
  local f = io.open(WORKSPACES_FILE, "w")
  if not f then return false end
  for _, ws in ipairs(ids) do f:write(ws, " ", map[ws], "\n") end
  f:close()
  return true
end

local layouts, order = read_layouts()
local active = read_line(ACTIVE_FILE)   -- the default
if not layouts[active] then active = layouts[DEFAULT] and DEFAULT or order[1] end
local per_workspace = read_workspaces()

local function workspace_of(ctx)
  for _, target in ipairs(ctx.targets) do
    local window = target.window
    local ws = window and window.workspace
    if ws then return ws.id end
  end
  return nil
end

local function layout_for(ws_id)
  return layouts[ws_id and per_workspace[ws_id]] or layouts[active]
end

-- Which zone each window sits in, per workspace: { [ws] = { [address] = zone } }.
-- A window keeps its zone until moved; a new window takes the first free zone.
local slots = {}
-- How each workspace was last laid out: "zones", "stack" or "grid".
local modes = {}

local function zone_box(area, z)
  return { x = area.x + z.x * area.w, y = area.y + z.y * area.h, w = z.w * area.w, h = z.h * area.h }
end

local function address_of(target)
  local window = target.window
  return window and window.address
end

-- Zone index for each target (same order as ctx.targets), keeping earlier
-- choices and filling the rest in zone order.
local function assign(ws, targets, nzones)
  local prev = (ws and slots[ws]) or {}
  local now, used, out = {}, {}, {}
  for i, target in ipairs(targets) do
    local a = address_of(target)
    local z = a and prev[a]
    if z and z <= nzones and not used[z] then
      used[z], out[i], now[a] = true, z, z
    end
  end
  local free = 1
  for i, target in ipairs(targets) do
    if not out[i] then
      while used[free] do free = free + 1 end
      used[free], out[i] = true, free
      local a = address_of(target)
      if a then now[a] = free end
    end
  end
  if ws then slots[ws] = now end
  return out
end

-- The zone nearest `from` in direction d (l, r, u, d): it must lie that way,
-- and zones that line up with `from` (overlap across the move) win.
local function neighbour(zones, from, d)
  local f = zones[from]
  local fcx, fcy = f.x + f.w / 2, f.y + f.h / 2
  local best, best_score
  for j, z in ipairs(zones) do
    if j ~= from then
      local cx, cy = z.x + z.w / 2, z.y + z.h / 2
      local primary, gap, offset
      if d == "l" or d == "r" then
        primary = (d == "r") and (cx - fcx) or (fcx - cx)
        gap = math.max(0, math.max(f.y, z.y) - math.min(f.y + f.h, z.y + z.h))
        offset = math.abs(cy - fcy)
      else
        primary = (d == "d") and (cy - fcy) or (fcy - cy)
        gap = math.max(0, math.max(f.x, z.x) - math.min(f.x + f.w, z.x + z.w))
        offset = math.abs(cx - fcx)
      end
      if primary > 0.001 then
        local score = gap * 10 + primary + offset * 0.1
        if not best_score or score < best_score then best, best_score = j, score end
      end
    end
  end
  return best
end

hl.layout.register("zones", {
  recalculate = function(ctx)
    local n, area = #ctx.targets, ctx.area
    local ws = workspace_of(ctx)
    local layout = layout_for(ws)
    if layout and #layout.zones == 1 then
      -- No split: every window full size in the one zone, stacked.
      if ws then modes[ws] = "stack" end
      local box = zone_box(area, layout.zones[1])
      for _, target in ipairs(ctx.targets) do target:place(box) end
    elseif layout and n <= #layout.zones then
      if ws then modes[ws] = "zones" end
      local zone_of = assign(ws, ctx.targets, #layout.zones)
      for i, target in ipairs(ctx.targets) do
        target:place(zone_box(area, layout.zones[zone_of[i]]))
      end
    else
      if ws then modes[ws] = "grid" end
      local cols = math.ceil(math.sqrt(n))
      local rows = math.ceil(n / cols)
      for i, target in ipairs(ctx.targets) do
        target:place(ctx:grid_cell(i, cols, rows))
      end
    end
  end,

  -- "move l|r|u|d": move the focused window to the zone that way, empty or
  -- not; a window already there swaps into the zone it left.
  layout_msg = function(ctx, msg)
    local d = msg:match("^%s*move%s+([lrud])")
    if not d then return "zones: unknown message '" .. msg .. "' (use: move l|r|u|d)" end
    local ws = workspace_of(ctx)
    local layout = layout_for(ws)
    if not layout or #layout.zones < 2 or #ctx.targets > #layout.zones then return end
    local zone_of = assign(ws, ctx.targets, #layout.zones)
    local me
    for i, target in ipairs(ctx.targets) do
      if target.window and target.window.active then me = i end
    end
    if not me then return end
    local to = neighbour(layout.zones, zone_of[me], d)
    if not to then return end
    local map = slots[ws]
    for i, target in ipairs(ctx.targets) do
      local a = address_of(target)
      if a and i ~= me and zone_of[i] == to then map[a] = zone_of[me] end
    end
    local mine = address_of(ctx.targets[me])
    if mine then map[mine] = to end
  end,
})

-- Super + Shift + arrow: on a zones workspace move the window between zones,
-- elsewhere swap as usual (also in the grid fallback and No split).
function zones_move(d)
  local window = hl.get_active_window()
  local ws = window and window.workspace and window.workspace.id
  local layout = window and window.layout
  if layout and layout.name == LAYOUT and modes[ws] == "zones" then
    hl.dispatch(hl.dsp.layout("move " .. d))
  else
    hl.dispatch(hl.dsp.window.swap({ direction = d }))
  end
end

-- Replaces any earlier Super + Shift + arrow binds, so load this file after
-- your own bindings.
for d, key in pairs({ l = "LEFT", r = "RIGHT", u = "UP", d = "DOWN" }) do
  local fn = function() zones_move(d) end
  if o and o.bind_expressions then o.bind_expressions[fn] = 'zones_move("' .. d .. '")' end
  local name = ({ l = "left", r = "right", u = "up", d = "down" })[d]
  local keys = "SUPER + SHIFT + " .. key
  hl.unbind(keys)
  hl.bind(keys, fn, { description = "Move window " .. name .. " (zone or swap)" })
end

-- Workspaces given their own layout rule at load time: "zones" or "auto".
local ruled_workspaces = {}
local loaded_set = {}

local function workspace_on_zoned_monitor(ws_id)
  if not ws_id then return false end
  for _, ws in ipairs(hl.get_workspaces()) do
    if ws.id == ws_id and ws.monitor then
      return loaded_set[ws.monitor.name] == true
    end
  end
  return false
end

-- Re-tile at once when the workspace's current rule already gives the wanted
-- kind ("zones" or "auto"); otherwise reload, since rules are fixed per load.
local function apply(ws, kind)
  local rule = ruled_workspaces[ws]
  local by_screen = workspace_on_zoned_monitor(ws) and "zones" or "auto"
  if rule == kind or (rule == nil and by_screen == kind) then
    -- Re-setting a layout option makes Hyprland recalculate every monitor.
    hl.config({ general = { layout = hl.get_config("general.layout") } })
  else
    hl.exec_cmd("hyprctl reload")
  end
end

-- Set a workspace's layout (the focused one when ws is nil): a layout id, or
-- "auto" for Hyprland's normal tiling. With ws "default", set the default zone
-- layout for workspaces with no choice on qualifying screens.
function zones_select(id, ws)
  layouts, order = read_layouts()
  if id ~= "auto" and not layouts[id] then return false end
  if ws == "default" then
    if id == "auto" then return false end
    active = id
    write_line(ACTIVE_FILE, id)
    hl.config({ general = { layout = hl.get_config("general.layout") } })
    return true
  end
  if ws == nil then
    local focused = hl.get_active_workspace()
    ws = focused and focused.id
  end
  ws = tonumber(ws)
  if not ws then return false end
  per_workspace[ws] = id
  write_workspaces(per_workspace)
  apply(ws, id == "auto" and "auto" or "zones")
  return true
end

-- The layout a workspace uses (the focused one when ws is nil).
function zones_active(ws)
  if ws == nil then
    local focused = hl.get_active_workspace()
    ws = focused and focused.id
  end
  ws = tonumber(ws)
  if per_workspace[ws] == "auto" then return "auto" end
  local layout = layout_for(ws)
  return layout and layout.id
end

-- Which screens get the layout.
local function qualifies(monitor)
  if not monitor or monitor.name:match("^eDP") then return false end
  local mode = monitor.mode
  if not mode or mode.width < 3840 or mode.height < 2160 then return false end
  local scale = (monitor.scale and monitor.scale > 0) and monitor.scale or 1
  return mode.width / scale >= MIN_LOGICAL_WIDTH
end

local function qualifying_names()
  local names = {}
  for _, monitor in ipairs(hl.get_monitors()) do
    if qualifies(monitor) then names[#names + 1] = monitor.name end
  end
  table.sort(names)
  return names
end

-- Workspace rules are fixed per config load, so attach the layout to the
-- qualifying screens connected now and to any workspace with an explicit
-- choice, and reload when the set of qualifying screens changes.
local loaded = qualifying_names()
for _, name in ipairs(loaded) do
  loaded_set[name] = true
  hl.workspace_rule({ workspace = "m[" .. name .. "]", layout = LAYOUT })
end
local normal = hl.get_config("general.layout")
if type(normal) ~= "string" or normal == "" or normal == LAYOUT then normal = "dwindle" end
for ws, id in pairs(per_workspace) do
  if id == "auto" then
    hl.workspace_rule({ workspace = tostring(ws), layout = normal })
    ruled_workspaces[ws] = "auto"
  elseif layouts[id] then
    hl.workspace_rule({ workspace = tostring(ws), layout = LAYOUT })
    ruled_workspaces[ws] = "zones"
  end
end
local loaded_key = table.concat(loaded, ",")
write_line(MONITORS_FILE, loaded_key)

local function recheck()
  hl.timer(function()
    local now = table.concat(qualifying_names(), ",")
    if now ~= loaded_key then
      write_line(MONITORS_FILE, now)
      hl.exec_cmd("hyprctl reload")
    end
  end, { type = "oneshot", timeout = 1500 })
end

hl.on("monitor.added", recheck)
hl.on("monitor.removed", recheck)

-- Mirror painting: diffs the active cel against a snapshot on every
-- pixelsChanged and writes each changed pixel's mirror image. Mirror writes
-- join the caller's open transaction, so a stroke undoes as one step.
local constable = require("constable")

local axis = "off" -- "x" | "y" | "both" | "off"
local snap = nil

local function refresh()
  local d = constable.app.activeDocument()
  snap = d and d:cel():image() or nil
end

local function updateOverlay()
  constable.overlay.clear("symmetry")
  local d = constable.app.activeDocument()
  if axis == "off" or not d then return end
  local w, h = d:width(), d:height()
  local items = {}
  if axis ~= "y" then
    items[#items + 1] = { type = "line", x0 = w / 2, y0 = 0, x1 = w / 2, y1 = h,
      color = 0xFF40E0FF, dashed = true }
  end
  if axis ~= "x" then
    items[#items + 1] = { type = "line", x0 = 0, y0 = h / 2, x1 = w, y1 = h / 2,
      color = 0xFF40E0FF, dashed = true }
  end
  constable.overlay.set("symmetry", items)
end

local function sync()
  if axis == "off" then return end
  local d = constable.app.activeDocument()
  if not d then snap = nil return end
  local img = d:cel():image()
  if not snap or snap:width() ~= img:width() or snap:height() ~= img:height() then
    snap = img
    return
  end
  local w, h = img:width(), img:height()
  local out = nil
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local c = img:get(x, y)
      if c ~= snap:get(x, y) then
        out = out or img:clone()
        if axis ~= "y" then out:set(w - 1 - x, y, c) end
        if axis ~= "x" then out:set(x, h - 1 - y, c) end
        if axis == "both" then out:set(w - 1 - x, h - 1 - y, c) end
      end
    end
  end
  if out then d:cel():put(out, 0, 0, { clip = true }) end
  snap = d:cel():image()
end

local function setAxis(a)
  axis = a
  refresh()
  updateOverlay()
  constable.app.notify(a == "off" and "Symmetry off" or "Symmetry: " .. a)
end

return {
  activate = function()
    constable.commands.register("symmetry.x", function() setAxis("x") end)
    constable.commands.register("symmetry.y", function() setAxis("y") end)
    constable.commands.register("symmetry.both", function() setAxis("both") end)
    constable.commands.register("symmetry.off", function() setAxis("off") end)
    constable.events.on("pixelsChanged", sync)
    constable.events.on("activeChanged", function() refresh() end)
    constable.events.on("documentActivated", function() refresh() end)
    constable.events.on("structureChanged", function() refresh() updateOverlay() end)
    refresh()
  end,
  deactivate = function()
    axis = "off"
    constable.overlay.clear("symmetry")
  end,
}

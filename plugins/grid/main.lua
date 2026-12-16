-- Grid overlay and snapping.
local constable = require("constable")
local settings = constable.settings

local defaults = {
  show = false, pixel = true, pixelMinZoom = 8,
  width = 16, height = 16, offsetX = 0, offsetY = 0,
  color = 0x8000A0FF, pixelColor = 0x30FFFFFF, snapTo = "cells",
}

local function get(key)
  local v = settings.get(key)
  if v == nil then return defaults[key] end
  return v
end

local function refresh()
  local items = {}
  if get("pixel") then
    items[#items + 1] = { type = "grid", w = 1, h = 1, color = get("pixelColor"), minZoom = get("pixelMinZoom") }
  end
  if get("show") then
    items[#items + 1] = {
      type = "grid", w = get("width"), h = get("height"),
      offsetX = get("offsetX"), offsetY = get("offsetY"), color = get("color"),
    }
  end
  constable.overlay.set("grid", items)
end

local function snap(x, y, source, offx, offy)
  local w, h, ox, oy = get("width"), get("height"), get("offsetX"), get("offsetY")
  if w < 1 or h < 1 then return x, y end
  local cx = math.floor((x - ox) / w) * w + ox
  local cy = math.floor((y - oy) / h) * h + oy
  if source == "brush" then
    -- Stamps anchor at the cell so a cell-sized brush fills it exactly; the
    -- caller supplies its anchor offset ((size-1)//2 or size//2 for custom
    -- brushes), defaulting to the cell centre pixel.
    return cx + (offx or (w - 1) // 2), cy + (offy or (h - 1) // 2)
  end
  if get("snapTo") == "cells" then
    return cx + (w - 1) // 2, cy + (h - 1) // 2
  end
  return math.floor((x - ox) / w + 0.5) * w + ox, math.floor((y - oy) / h + 0.5) * h + oy
end

local function toggle(key)
  settings.set(key, not get(key))
  refresh()
end

local function openSettings()
  constable.ui.dialog({
    title = "Grid Settings",
    fields = {
      { id = "width", type = "number", label = "Cell width", min = 1, max = 1024 },
      { id = "height", type = "number", label = "Cell height", min = 1, max = 1024 },
      { id = "offsetX", type = "number", label = "Offset X", min = -1024, max = 1024 },
      { id = "offsetY", type = "number", label = "Offset Y", min = -1024, max = 1024 },
      { id = "color", type = "color", label = "Grid colour" },
      { id = "show", type = "toggle", label = "Show grid" },
      { id = "pixel", type = "toggle", label = "Show pixel grid" },
      { id = "pixelMinZoom", type = "slider", label = "Pixel grid from zoom", min = 2, max = 32 },
      { id = "pixelColor", type = "color", label = "Pixel grid colour" },
      { id = "snapTo", type = "dropdown", label = "Snap to", options = {
        { value = "lines", label = "Grid lines" }, { value = "cells", label = "Cell centres" } } },
    },
    values = {
      width = get("width"), height = get("height"), offsetX = get("offsetX"), offsetY = get("offsetY"),
      color = get("color"), show = get("show"), pixel = get("pixel"), pixelMinZoom = get("pixelMinZoom"),
      pixelColor = get("pixelColor"), snapTo = get("snapTo"),
    },
  }, function(result)
    if not result then return end
    for k, v in pairs(result) do settings.set(k, v) end
    refresh()
  end)
end

return {
  activate = function()
    constable.snap.register("grid", snap)
    constable.commands.register("grid.toggle", function() toggle("show") end)
    constable.commands.register("grid.togglePixel", function() toggle("pixel") end)
    constable.commands.register("grid.toggleSnap", function()
      constable.snap.setEnabled(not constable.snap.enabled())
      constable.app.notify(constable.snap.enabled() and "Snapping on" or "Snapping off")
    end)
    constable.commands.register("grid.settings", openSettings)
    refresh()
  end,
}

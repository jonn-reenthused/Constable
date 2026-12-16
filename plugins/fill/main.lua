-- Flood fill tool.
local constable = require("constable")

local function fill(e)
  local doc = constable.app.activeDocument()
  local layer = doc:layer()
  if layer.locked then
    constable.app.notify("Layer \"" .. layer.name .. "\" is locked", "warning")
    return
  end
  if e.x < 0 or e.y < 0 or e.x >= doc:width() or e.y >= doc:height() then return end
  local o = e.options
  local region = constable.raster.flood(e.x, e.y, {
    tolerance = o.tolerance or 0,
    contiguous = o.contiguous ~= false,
    diagonal = o.diagonal == true,
    sample = o.sample or "layer",
  })
  constable.history.transaction("Fill", function()
    doc:cel():fill(region, e.color, { replace = true })
  end)
end

return {
  activate = function()
    constable.tools.register("fill", { onPointerDown = fill })
  end,
}

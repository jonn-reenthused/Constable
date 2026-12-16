local constable = require("constable")

local function paint(e)
  local doc = constable.app.activeDocument()
  if not doc then return end
  if doc:layer().locked then return end
  local cel = doc:cel()
  local size = e.options.size or 1
  local lo = -((size - 1) // 2)
  for dy = 0, size - 1 do
    for dx = 0, size - 1 do
      cel:set(e.x + lo + dx, e.y + lo + dy, e.color)
    end
  end
end

return {
  activate = function()
    constable.tools.register("mytool", {
      onPointerDown = function(e)
        constable.history.begin("My Tool")
        paint(e)
      end,
      onPointerMove = paint,
      -- onPointerUp commits the transaction automatically.
      onHover = function(e)
        local size = (e.options.size or 1)
        local lo = -((size - 1) // 2)
        constable.overlay.set("cursor", {
          { type = "rect", x = e.x + lo, y = e.y + lo, w = size, h = size,
            color = 0xFFFFFFFF, dashed = true },
        })
      end,
      onDeactivate = function() constable.overlay.clear("cursor") end,
    })
  end,
}

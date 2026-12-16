-- Eyedropper tool: click or drag to sample a colour into primary (left
-- button) or secondary (right button).
local constable = require("constable")

local function pick(e)
  local d = constable.app.activeDocument()
  if not d then return end
  local x, y = math.floor(e.fx), math.floor(e.fy)
  if x < 0 or y < 0 or x >= d:width() or y >= d:height() then return end
  local img = (e.options.sample or "merged") == "layer" and d:cel():image() or d:composite()
  local c = img:get(x, y)
  if c >> 24 == 0 then return end
  if e.button == "secondary" then
    constable.app.setSecondaryColor(c)
  else
    constable.app.setPrimaryColor(c)
  end
end

return {
  activate = function()
    constable.tools.register("picker", {
      onPointerDown = pick,
      onPointerMove = pick,
      onHover = function(e)
        constable.overlay.set("cursor", {
          { type = "rect", x = math.floor(e.fx), y = math.floor(e.fy), w = 1, h = 1,
            color = 0xFFFFFFFF, dashed = true },
        })
      end,
    })
  end,
}

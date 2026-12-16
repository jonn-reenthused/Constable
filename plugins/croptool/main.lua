-- Interactive crop: drag to mark a rectangle, Enter applies, Escape cancels.
local constable = require("constable")

local rect = nil -- {x, y, w, h} pending crop in doc pixels
local start = nil

local function show()
  constable.overlay.clear("crop")
  if rect then
    constable.overlay.set("crop", {
      { type = "rect", x = rect[1], y = rect[2], w = rect[3], h = rect[4],
        color = 0xFFFFFFFF },
    })
  end
end

local function norm(x0, y0, x1, y1)
  local l, t = math.min(x0, x1), math.min(y0, y1)
  local r, b = math.max(x0, x1), math.max(y0, y1)
  return { l, t, math.max(1, r - l + 1), math.max(1, b - t + 1) }
end

local function apply()
  local d = constable.app.activeDocument()
  if not d or not rect then return end
  d:resize(rect[3], rect[4], { offsetX = -rect[1], offsetY = -rect[2] })
  rect = nil
  show()
end

local function cancel()
  rect = nil
  show()
end
return {
  activate = function()
  constable.commands.register("crop.apply", apply)
    constable.commands.register("crop.cancel", cancel)
  
    constable.tools.register("crop", {
  onPointerDown = function(e)
    local d = constable.app.activeDocument()
    if not d or e.button == "secondary" then return end
    start = { math.floor(e.fx), math.floor(e.fy) }
    rect = norm(start[1], start[2], start[1], start[2])
    show()
  end,
  onPointerMove = function(e)
    if not start then return end
    local x, y = math.floor(e.fx), math.floor(e.fy)
    local d = constable.app.activeDocument()
    if e.shift then -- square aspect from the start corner
      local dx, dy = x - start[1], y - start[2]
      local m = math.max(math.abs(dx), math.abs(dy))
      x = start[1] + (dx < 0 and -m or m)
      y = start[2] + (dy < 0 and -m or m)
    end
    if d then
      x = math.max(0, math.min(d:width() - 1, x))
      y = math.max(0, math.min(d:height() - 1, y))
    end
    rect = norm(start[1], start[2], x, y)
    show()
  end,
  onPointerUp = function() start = nil end,
  onKey = function(e)
    if e.key == "Enter" then apply() return true end
    if e.key == "Escape" then cancel() return true end
  end,
  onCancel = cancel,
  onDeactivate = cancel,
  })
  
  end,
}

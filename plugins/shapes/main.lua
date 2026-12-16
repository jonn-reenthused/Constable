-- Shape tools. Shift constrains (45-degree lines, squares, circles), Alt draws from the centre.
local constable = require("constable")
local raster = constable.raster
local KAPPA = 0.5522847498

local function doc() return constable.app.activeDocument() end

local function snapped(e)
  local x, y = constable.snap.point(e.fx, e.fy, "shape")
  return math.floor(x), math.floor(y)
end

local function editable(d)
  local layer = d:layer()
  if layer.locked then
    constable.app.notify("Layer \"" .. layer.name .. "\" is locked", "warning")
    return false
  end
  return true
end

local function sign(v) if v < 0 then return -1 end return 1 end

-- Returns the corner points of the dragged shape after modifiers.
local function geometry(kind, sx, sy, x, y, e)
  if e.shift then
    local dx, dy = x - sx, y - sy
    if kind == "line" then
      local adx, ady = math.abs(dx), math.abs(dy)
      if adx > ady * 2 then dy = 0
      elseif ady > adx * 2 then dx = 0
      else local m = math.max(adx, ady); dx, dy = m * sign(dx), m * sign(dy) end
    else
      local m = math.max(math.abs(dx), math.abs(dy))
      dx, dy = m * sign(dx), m * sign(dy)
    end
    x, y = sx + dx, sy + dy
  end
  if e.alt and kind ~= "line" then
    return sx - (x - sx), sy - (y - sy), x, y
  end
  return sx, sy, x, y
end

local function colors(e)
  local d = doc()
  local style = e.options.style or "outline"
  local primary = e.button == "secondary" and constable.app.secondaryColor() or constable.app.primaryColor()
  local secondary = e.button == "secondary" and constable.app.primaryColor() or constable.app.secondaryColor()
  if style == "filled" then return nil, primary end
  if style == "both" then return primary, secondary end
  return primary, nil
end

-- Pixel masks for the shape: stroke mask and fill mask (either may be nil).
local function masks(kind, x0, y0, x1, y1, e, points)
  local o = e.options
  local t = math.max(1, math.floor(o.thickness or 1))
  local stroke, fill = colors(e)
  local sm, fm
  if kind == "line" then
    local line = raster.line(x0, y0, x1, y1)
    if t == 1 then
      if o.pixelPerfect ~= false then line = raster.pixelPerfect(line) end
      sm = raster.points(line)
    else
      sm = raster.stamp(line, raster.brush("circle", t))
    end
    return sm, nil, e.color, nil
  end
  if kind == "polygon" then
    if fill then fm = raster.polygon(points) end
    if stroke then
      local outline = raster.polyline(points, true)
      sm = t == 1 and raster.points(outline) or raster.stamp(outline, raster.brush("circle", t))
    end
    return sm, fm, stroke, fill
  end
  local fn = kind == "rect" and raster.rect or raster.ellipse
  if fill then fm = fn(x0, y0, x1, y1, { filled = true }) end
  if stroke then sm = fn(x0, y0, x1, y1, { thickness = t }) end
  return sm, fm, stroke, fill
end

local function vectorPath(kind, x0, y0, x1, y1, e, points)
  local stroke, fill = colors(e)
  if kind == "line" then stroke, fill = e.color, nil end
  local t = math.max(1, math.floor(e.options.thickness or 1))
  local nodes = {}
  if kind == "line" then
    nodes = { { x = x0 + 0.5, y = y0 + 0.5 }, { x = x1 + 0.5, y = y1 + 0.5 } }
  elseif kind == "polygon" then
    for i = 1, #points, 2 do nodes[#nodes + 1] = { x = points[i], y = points[i + 1] } end
  else
    local l, r = math.min(x0, x1) + 0.5, math.max(x0, x1) + 0.5
    local tp, b = math.min(y0, y1) + 0.5, math.max(y0, y1) + 0.5
    if kind == "rect" then
      nodes = { { x = l, y = tp }, { x = r, y = tp }, { x = r, y = b }, { x = l, y = b } }
    else
      local cx, cy, rx, ry = (l + r) / 2, (tp + b) / 2, (r - l) / 2, (b - tp) / 2
      local kx, ky = rx * KAPPA, ry * KAPPA
      nodes = {
        { x = cx, y = tp, inX = cx - kx, inY = tp, outX = cx + kx, outY = tp },
        { x = r, y = cy, inX = r, inY = cy - ky, outX = r, outY = cy + ky },
        { x = cx, y = b, inX = cx + kx, inY = b, outX = cx - kx, outY = b },
        { x = l, y = cy, inX = l, inY = cy + ky, outX = l, outY = cy - ky },
      }
    end
  end
  return { nodes = nodes, closed = kind ~= "line", stroke = stroke, fill = fill, width = t }
end

local function preview(kind, x0, y0, x1, y1, e, points)
  local sm, fm, stroke, fill = masks(kind, x0, y0, x1, y1, e, points)
  local items = {}
  if fm then items[#items + 1] = { type = "mask", mask = fm, color = fill } end
  if sm then items[#items + 1] = { type = "mask", mask = sm, color = stroke } end
  constable.overlay.set("preview", items)
end

local function commit(kind, x0, y0, x1, y1, e, points)
  local d = doc()
  constable.overlay.clear("preview")
  constable.history.transaction(kind:sub(1, 1):upper() .. kind:sub(2), function()
    local cel = d:cel()
    if d:layer().type == "vector" then
      cel:addPath(vectorPath(kind, x0, y0, x1, y1, e, points))
      return
    end
    local sm, fm, stroke, fill = masks(kind, x0, y0, x1, y1, e, points)
    if fm then cel:fill(fm, fill) end
    if sm then cel:fill(sm, stroke) end
  end)
end

local drag = nil

local function dragTool(kind)
  return {
    onPointerDown = function(e)
      if not editable(doc()) then return end
      local x, y = snapped(e)
      drag = { x = x, y = y, button = e.button }
      preview(kind, x, y, x, y, e)
    end,
    onPointerMove = function(e)
      if not drag then return end
      local x, y = snapped(e)
      e.button = drag.button
      local x0, y0, x1, y1 = geometry(kind, drag.x, drag.y, x, y, e)
      preview(kind, x0, y0, x1, y1, e)
    end,
    onPointerUp = function(e)
      if not drag then return end
      local x, y = snapped(e)
      e.button = drag.button
      local x0, y0, x1, y1 = geometry(kind, drag.x, drag.y, x, y, e)
      drag = nil
      commit(kind, x0, y0, x1, y1, e)
    end,
    onCancel = function() drag = nil; constable.overlay.clear("preview") end,
    onDeactivate = function() drag = nil; constable.overlay.clear("preview") end,
  }
end

local poly = nil

local function polyItems(hx, hy, e)
  local pts = {}
  for i = 1, #poly.points do pts[i] = poly.points[i] end
  if hx then pts[#pts + 1] = hx; pts[#pts + 1] = hy end
  local items = { { type = "polyline", points = pts, color = e.color } }
  items[#items + 1] = { type = "handle", x = poly.points[1], y = poly.points[2], color = 0xFFFFFFFF, size = 7 }
  constable.overlay.set("preview", items)
end

local function finishPoly()
  if poly and #poly.points >= 6 then
    commit("polygon", 0, 0, 0, 0, poly.event, poly.points)
  end
  poly = nil
  constable.overlay.clear("preview")
end

local polygonTool = {
  onPointerDown = function(e)
    if not editable(doc()) then return end
    local x, y = snapped(e)
    x, y = x + 0.5, y + 0.5
    if poly then
      local dx, dy = x - poly.points[1], y - poly.points[2]
      if #poly.points >= 6 and dx * dx + dy * dy <= 2 then finishPoly() return end
      poly.points[#poly.points + 1] = x
      poly.points[#poly.points + 1] = y
    else
      poly = { points = { x, y } }
    end
    poly.event = e
    polyItems(nil, nil, e)
  end,
  onHover = function(e)
    if not poly then return end
    local x, y = snapped(e)
    polyItems(x + 0.5, y + 0.5, e)
  end,
  onKey = function(e)
    if e.key == "Enter" then finishPoly() return true end
    if e.key == "Escape" then poly = nil; constable.overlay.clear("preview") return true end
  end,
  onCancel = function() poly = nil; constable.overlay.clear("preview") end,
  onDeactivate = function() poly = nil; constable.overlay.clear("preview") end,
}

return {
  activate = function()
    constable.tools.register("shape.line", dragTool("line"))
    constable.tools.register("shape.rect", dragTool("rect"))
    constable.tools.register("shape.ellipse", dragTool("ellipse"))
    constable.tools.register("shape.polygon", polygonTool)
  end,
}

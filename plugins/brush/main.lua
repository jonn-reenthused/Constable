-- Brush and eraser tools.
local constable = require("constable")
local raster, color = constable.raster, constable.color

local stroke = nil      -- state of the stroke in progress
local lastEnd = nil     -- end point of the previous stroke (for shift-click lines)

local function snapped(e, ox, oy)
  local x, y = constable.snap.point(e.fx, e.fy, "brush", ox, oy)
  return math.floor(x), math.floor(y)
end

local function key(x, y) return y * 65536 + x end

local function editableCel(doc)
  local layer = doc:layer()
  if layer.locked then
    constable.app.notify("Layer \"" .. layer.name .. "\" is locked", "warning")
    return nil
  end
  if layer.type == "vector" then
    constable.app.notify("Pixel tools draw on pixel layers", "warning")
    return nil
  end
  return doc:cel()
end

local function strokeColor(e, erase)
  if erase then return 0 end
  local opacity = (e.options.opacity or 100) / 100
  local r, g, b, a = color.unpack(e.color)
  return color.rgba(r, g, b, math.floor(a * opacity + 0.5))
end

-- Paints pixel (x, y) against the pre-stroke image so overlapping parts of a
-- stroke never accumulate opacity.
local function paintPixel(s, x, y)
  if x < 0 or y < 0 or x >= s.w or y >= s.h then return end
  if s.selection and not s.selection:contains(x, y) then return end
  if s.erase then
    s.cel:set(x, y, 0)
  else
    s.cel:set(x, y, color.blend(s.before:get(x, y), s.color))
  end
end

local function restorePixel(s, x, y)
  if x < 0 or y < 0 or x >= s.w or y >= s.h then return end
  s.cel:set(x, y, s.before:get(x, y))
end

-- Pixel-perfect 1px strokes: recompute the corner-free path over all points
-- and repaint only the difference.
local function updatePixelPerfect(s)
  local pts = raster.pixelPerfect(s.points)
  local want = {}
  for i = 1, #pts, 2 do want[key(pts[i], pts[i + 1])] = { pts[i], pts[i + 1] } end
  for k, p in pairs(s.painted) do
    if not want[k] then restorePixel(s, p[1], p[2]); s.painted[k] = nil end
  end
  for k, p in pairs(want) do
    if not s.painted[k] then paintPixel(s, p[1], p[2]); s.painted[k] = p end
  end
end

local function stampSegment(s, x0, y0, x1, y1)
  local line = raster.line(x0, y0, x1, y1)
  -- Snap every stamp position, not just the segment ends, so a dragged
  -- stroke fills grid cells instead of painting between them.
  for i = 1, #line, 2 do
    local sx, sy = constable.snap.point(line[i], line[i + 1], "brush", s.snapx, s.snapy)
    line[i], line[i + 1] = math.floor(sx), math.floor(sy)
  end
  if s.custom then
    local img, w, h = s.custom, s.custom:width(), s.custom:height()
    for i = 1, #line, 2 do
      local k = key(line[i], line[i + 1])
      if not s.painted[k] then
        s.painted[k] = true
        s.cel:put(img, line[i] - w // 2, line[i + 1] - h // 2, { blend = true, clip = true })
      end
    end
    return
  end
  if s.pixelPerfect then
    for i = 1, #line, 2 do
      local n = #s.points
      if n < 2 or s.points[n - 1] ~= line[i] or s.points[n] ~= line[i + 1] then
        s.points[n + 1] = line[i]
        s.points[n + 2] = line[i + 1]
      end
    end
    updatePixelPerfect(s)
    return
  end
  local seg = raster.stamp(line, s.offsets)
  local fresh = seg:combine(s.mask, "subtract")
  s.mask = s.mask:combine(seg, "add")
  if s.erase then
    s.cel:clear(s.selection and fresh:combine(s.selection, "intersect") or fresh)
  else
    s.cel:fill(fresh, s.color)
  end
end

local function begin(e, erase)
  local doc = constable.app.activeDocument()
  if e.alt and not erase then
    -- Alt-click samples the merged colour under the cursor.
    local x, y = math.floor(e.fx), math.floor(e.fy)
    if x < 0 or y < 0 or x >= doc:width() or y >= doc:height() then return end
    local c = doc:composite():get(x, y)
    if c >> 24 == 0 then return end
    if e.button == "secondary" then
      constable.app.setSecondaryColor(c)
    else
      constable.app.setPrimaryColor(c)
    end
    return
  end
  local cel = editableCel(doc)
  if not cel then return end
  local o = e.options
  local size = o.size or 1
  local s = {
    doc = doc, cel = cel, erase = erase, w = doc:width(), h = doc:height(),
    color = strokeColor(e, erase),
    selection = doc:selection(),
    offsets = raster.brush(o.shape == "custom" and "square" or (o.shape or "square"), o.size or 1),
    mask = doc:mask(),
    points = {}, painted = {},
    last = { 0, 0 },
  }
  s.pixelPerfect = o.pixelPerfect and (o.size or 1) == 1 and o.shape ~= "custom"
  if o.shape == "custom" and not erase then
    s.custom = constable.clipboard.get()
    if not s.custom then constable.app.notify("Copy an image to use it as a brush", "warning") return end
  end
  -- Anchor offset for grid snapping: cell origin + this lands the stamp
  -- aligned to the cell (offsets are biased low for even sizes).
  if s.custom then
    s.snapx, s.snapy = s.custom:width() // 2, s.custom:height() // 2
  else
    s.snapx, s.snapy = (size - 1) // 2, (size - 1) // 2
  end
  local x, y = snapped(e, s.snapx, s.snapy)
  s.last = { x, y }
  if s.pixelPerfect or not erase then s.before = cel:image() end
  constable.history.begin(erase and "Erase" or "Brush")
  stroke = s
  if e.shift and lastEnd then
    stampSegment(s, lastEnd[1], lastEnd[2], x, y)
  else
    stampSegment(s, x, y, x, y)
  end
end

local function move(e)
  local s = stroke
  if not s then return end
  local x, y = snapped(e, s.snapx, s.snapy)
  if x == s.last[1] and y == s.last[2] then return end
  stampSegment(s, s.last[1], s.last[2], x, y)
  s.last = { x, y }
end

local function finish()
  if not stroke then return end
  lastEnd = stroke.last
  stroke = nil
  constable.history.commit()
  constable.overlay.clear("cursor")
end

local function hover(e, erase)
  local o = e.options
  local size = o.size or 1
  local x, y = snapped(e, (size - 1) // 2, (size - 1) // 2)
  local lo = -((size - 1) // 2)
  constable.overlay.set("cursor", {
    { type = "rect", x = x + lo, y = y + lo, w = size, h = size,
      color = erase and 0xFFFF4040 or 0xFFFFFFFF, dashed = true },
  })
end

local function tool(erase)
  return {
    onPointerDown = function(e) begin(e, erase) end,
    onPointerMove = move,
    onPointerUp = finish,
    onHover = function(e) hover(e, erase) end,
    onCancel = function() stroke = nil end,
    onDeactivate = function() constable.overlay.clear("cursor") end,
  }
end

return {
  activate = function()
    constable.tools.register("brush", tool(false))
    constable.tools.register("eraser", tool(true))
  end,
}

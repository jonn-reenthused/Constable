-- Retouch brushes: clone stamp, smudge, blur/sharpen, dodge/burn.
local constable = require("constable")
local color = constable.color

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

-- Runs fn(px, py) over a size×size stamp anchored like the brush
-- (-(size-1)//2 up/left) at every point along (fx,fy) -> (tx,ty).
local function stampLine(fx, fy, tx, ty, size, fn)
  local lo = -((size - 1) // 2)
  local n = math.max(1, math.ceil(math.max(math.abs(tx - fx), math.abs(ty - fy)) * 2))
  for i = 0, n do
    local x = math.floor(fx + (tx - fx) * i / n + 0.5) + lo
    local y = math.floor(fy + (ty - fy) * i / n + 0.5) + lo
    for dy = 0, size - 1 do
      for dx = 0, size - 1 do fn(x + dx, y + dy) end
    end
  end
end

local function clamp255(v) return v < 0 and 0 or (v > 255 and 255 or v) end

local function mix(a, b, t)
  local ar, ag, ab, aa = color.unpack(a)
  local br, bg, bb, ba = color.unpack(b)
  return color.rgba(
    math.floor(ar + (br - ar) * t + 0.5),
    math.floor(ag + (bg - ag) * t + 0.5),
    math.floor(ab + (bb - ab) * t + 0.5),
    math.floor(aa + (ba - aa) * t + 0.5))
end

-- Generic paint-on-drag tool. `init(e, d)` runs before the first stamp and may
-- return false to abort; `stamp(e, d, cel, x, y)` applies one stamp pixel.
local function dragTool(id, stamp, init)
  local last = nil
  constable.tools.register(id, {
    onPointerDown = function(e)
      if e.button == "secondary" then return end
      local d = constable.app.activeDocument()
      if not d then return end
      local cel = editableCel(d)
      if not cel then return end
      local img = cel:image()
      if init and not init(e, d, cel, img) then return end
      local x, y = math.floor(e.fx), math.floor(e.fy)
      stampLine(x, y, x, y, e.options.size or 5, function(px, py) stamp(e, d, cel, img, px, py) end)
      last = { x, y }
    end,
    onPointerMove = function(e)
      if e.button == "secondary" or not last then return end
      local d = constable.app.activeDocument()
      if not d then return end
      local cel = editableCel(d)
      if not cel then return end
      local img = cel:image()
      local x, y = math.floor(e.fx), math.floor(e.fy)
      stampLine(last[1], last[2], x, y, e.options.size or 5, function(px, py) stamp(e, d, cel, img, px, py) end)
      last = { x, y }
    end,
    onPointerUp = function() last = nil end,
    onCancel = function() last = nil end,
  })
end

-- ------------------------------------------------------------- clone stamp
local clone = { src = nil, img = nil }
return {
  activate = function()
  constable.tools.register("clonestamp", {
  onPointerDown = function(e)
    local d = constable.app.activeDocument()
    if not d then return end
    local x, y = math.floor(e.fx), math.floor(e.fy)
    if e.alt or e.button == "secondary" then
      clone.src = { x, y }
      constable.app.notify("Clone source set", "info")
      return
    end
    if not clone.src then
      constable.app.notify("Alt-click to set the clone source", "info")
      return
    end
    local cel = editableCel(d)
    if not cel then return end
    clone.img = (e.options.sample or "layer") == "layer" and d:cel():image() or d:composite()
    clone.ox, clone.oy = clone.src[1] - x, clone.src[2] - y
    clone.last = { x, y }
    stampLine(x, y, x, y, e.options.size or 5, function(px, py)
      local sx, sy = px + clone.ox, py + clone.oy
      if sx < 0 or sy < 0 or sx >= clone.img:width() or sy >= clone.img:height() then return end
      local c = clone.img:get(sx, sy)
      if c >> 24 ~= 0 then cel:set(px, py, c) end
    end)
  end,
  onPointerMove = function(e)
    if e.button == "secondary" or not clone.last then return end
    local d = constable.app.activeDocument()
    if not d then return end
    local cel = editableCel(d)
    if not cel then return end
    local x, y = math.floor(e.fx), math.floor(e.fy)
    stampLine(clone.last[1], clone.last[2], x, y, e.options.size or 5, function(px, py)
      local sx, sy = px + clone.ox, py + clone.oy
      if sx < 0 or sy < 0 or sx >= clone.img:width() or sy >= clone.img:height() then return end
      local c = clone.img:get(sx, sy)
      if c >> 24 ~= 0 then cel:set(px, py, c) end
    end)
    clone.last = { x, y }
  end,
  onPointerUp = function() clone.last = nil end,
  onCancel = function() clone.last = nil end,
  })
  
  -- ------------------------------------------------------------------ smudge
  local pickup = nil
  
    dragTool("smudge", function(e, d, cel, img, x, y)
  if x < 0 or y < 0 or x >= d:width() or y >= d:height() then return end
  local here = cel:get(x, y)
  local strength = (e.options.strength or 50) / 100
  if here >> 24 == 0 then
    local r, g, b, a = color.unpack(pickup)
    cel:set(x, y, color.rgba(r, g, b, math.floor(a * strength + 0.5)))
  else
    cel:set(x, y, mix(here, pickup, strength))
    pickup = mix(pickup, here, 0.35)
  end
  end, function(e, d, cel, img)
  pickup = cel:get(math.floor(e.fx), math.floor(e.fy))
  return true
  end)
  
  -- ------------------------------------------------------------ blur/sharpen
    dragTool("blurbrush", function(e, d, cel, img, x, y)
  if x < 0 or y < 0 or x >= img:width() or y >= img:height() then return end
  local strength = (e.options.strength or 50) / 100
  local sr, sg, sb, n = 0, 0, 0, 0
  for dy = -1, 1 do
    for dx = -1, 1 do
      local px, py = x + dx, y + dy
      if px >= 0 and py >= 0 and px < img:width() and py < img:height() then
        local r, g, b = color.unpack(img:get(px, py))
        sr, sg, sb, n = sr + r, sg + g, sb + b, n + 1
      end
    end
  end
  local c = cel:get(x, y)
  if c >> 24 == 0 then return end
  local r, g, b, a = color.unpack(c)
  if (e.options.mode or "blur") == "sharpen" then
    local k = 1 + strength * 3
    cel:set(x, y, color.rgba(
      clamp255(math.floor(r * k - (sr / n) * (k - 1) + 0.5)),
      clamp255(math.floor(g * k - (sg / n) * (k - 1) + 0.5)),
      clamp255(math.floor(b * k - (sb / n) * (k - 1) + 0.5)), a))
  else
    cel:set(x, y, color.rgba(
      math.floor(r + (sr / n - r) * strength + 0.5),
      math.floor(g + (sg / n - g) * strength + 0.5),
      math.floor(b + (sb / n - b) * strength + 0.5), a))
  end
  end)
  
  -- --------------------------------------------------------------- dodge/burn
    dragTool("dodgeburn", function(e, d, cel, img, x, y)
  if x < 0 or y < 0 or x >= d:width() or y >= d:height() then return end
  local c = cel:get(x, y)
  if c >> 24 == 0 then return end
  local strength = (e.options.strength or 30) / 100
  local r, g, b, a = color.unpack(c)
  local f = (e.options.mode or "dodge") == "dodge"
      and function(v) return math.floor(v + (255 - v) * strength + 0.5) end
      or  function(v) return math.floor(v * (1 - strength) + 0.5) end
  cel:set(x, y, color.rgba(f(r), f(g), f(b), a))
  end)
  
  end,
}

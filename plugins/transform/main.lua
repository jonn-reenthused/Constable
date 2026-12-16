-- Free transform: lifts the selection (or whole layer) into a floating
-- image with handles — drag corners to scale (Shift = uniform), inside to
-- move, outside to rotate. Enter commits, Escape cancels.
local constable = require("constable")

local function doc() return constable.app.activeDocument() end
local unpack = constable.color.unpack
local pack = constable.color.rgba

local tr, drag = nil, nil

local function lift(d)
  local cel = d:cel()
  local sel = d:selection()
  if not sel then
    sel = d:mask()
    sel:fillRect(0, 0, d:width(), d:height())
  end
  local x, y, w, h = sel:bounds()
  if not x or w < 1 or h < 1 then return nil end
  local img = cel:image():masked(sel):crop(x, y, w, h)
  return { cel = cel, sel = sel, img = img, x = x, y = y, w = w, h = h,
           hadSelection = d:hasSelection(), rot = 0, sx = 1, sy = 1, dx = 0, dy = 0 }
end

-- src image coords -> transformed-image coords (rotation about the centre)
local function forward(t, x, y)
  local px, py = (x - t.w / 2) * t.sx, (y - t.h / 2) * t.sy
  local c, s = math.cos(t.rot), math.sin(t.rot)
  return t.w / 2 + px * c - py * s + t.dx, t.h / 2 + px * s + py * c + t.dy
end

-- doc point -> centre-relative unrotated coords (for handle logic)
local function toLocal(t, px, py)
  local lx = px - (t.x + t.w / 2 + t.dx)
  local ly = py - (t.y + t.h / 2 + t.dy)
  local c, s = math.cos(-t.rot), math.sin(-t.rot)
  return lx * c - ly * s, lx * s + ly * c
end

local function bilinear(img, u, v)
  local x0, y0 = math.floor(u), math.floor(v)
  local fx, fy = u - x0, v - y0
  local function g(x, y)
    if x < 0 or y < 0 or x >= img:width() or y >= img:height() then return 0, 0, 0, 0 end
    return unpack(img:get(x, y))
  end
  local r0, g0, b0, a0 = g(x0, y0)
  local r1, g1, b1, a1 = g(x0 + 1, y0)
  local r2, g2, b2, a2 = g(x0, y0 + 1)
  local r3, g3, b3, a3 = g(x0 + 1, y0 + 1)
  local function l(a, b, c, d)
    return a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + c * (1 - fx) * fy + d * fx * fy
  end
  return pack(math.floor(l(r0, r1, r2, r3) + 0.5), math.floor(l(g0, g1, g2, g3) + 0.5),
    math.floor(l(b0, b1, b2, b3) + 0.5), math.floor(l(a0, a1, a2, a3) + 0.5))
end

local function render(t)
  local pts = { { forward(t, 0, 0) }, { forward(t, t.w, 0) },
                { forward(t, 0, t.h) }, { forward(t, t.w, t.h) } }
  local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
  for _, p in ipairs(pts) do
    x0, y0 = math.min(x0, p[1]), math.min(y0, p[2])
    x1, y1 = math.max(x1, p[1]), math.max(y1, p[2])
  end
  local bx, by = math.floor(x0), math.floor(y0)
  local out = constable.image.new(math.max(1, math.ceil(x1) - bx), math.max(1, math.ceil(y1) - by))
  local c, s = math.cos(-t.rot), math.sin(-t.rot)
  local sw, sh = t.w / 2, t.h / 2
  for oy = 0, out:height() - 1 do
    for ox = 0, out:width() - 1 do
      -- out pixel centre → inverse transform → src pixel coords
      local px, py = bx + ox + 0.5 - t.dx - sw, by + oy + 0.5 - t.dy - sh
      local lx, ly = px * c - py * s, px * s + py * c
      local u, v = lx / t.sx + sw - 0.5, ly / t.sy + sh - 0.5
      if t.filter == "bilinear" then
        local px2 = bilinear(t.img, u, v)
        if px2 >> 24 ~= 0 then out:set(ox, oy, px2) end
      else
        local sx2, sy2 = math.floor(u + 0.5), math.floor(v + 0.5)
        if sx2 >= 0 and sy2 >= 0 and sx2 < t.w and sy2 < t.h then
          out:set(ox, oy, t.img:get(sx2, sy2))
        end
      end
    end
  end
  return out, t.x + bx, t.y + by
end

local CORNERS = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }

local function refresh(t)
  local img, bx, by = render(t)
  t.out, t.bx, t.by = img, bx, by
  local items = { { type = "image", image = img, x = bx, y = by } }
  for _, cnr in ipairs(CORNERS) do
    local hx, hy = forward(t, cnr[1] * t.w, cnr[2] * t.h)
    items[#items + 1] = { type = "handle", x = t.x + hx, y = t.y + hy, filled = true }
  end
  items[#items + 1] = { type = "handle", x = t.x + t.w / 2 + t.dx, y = t.y + t.h / 2 + t.dy,
    shape = "circle", color = 0xFFFFFF00 }
  constable.overlay.set("transform", items)
end

local function commit()
  local t = tr
  if not t then return end
  if t.out then
    t.cel:put(t.out, t.bx, t.by, { blend = true })
    if t.hadSelection then
      local m = constable.mask.new(t.cel:image():width(), t.cel:image():height())
      m:fillRect(t.bx, t.by, t.out:width(), t.out:height())
      doc():setSelection(m)
    end
  end
  constable.history.commit()
  tr, drag = nil, nil
  constable.overlay.clear("transform")
end

local function cancel()
  local t = tr
  tr, drag = nil, nil
  constable.overlay.clear("transform")
  if not t then return end
  if constable.history.isOpen() then
    constable.history.abort() -- mid-drag: undo the lift
  else
    t.cel:put(t.img, t.x, t.y) -- already committed: restore the lifted pixels
  end
end

local function handleAt(t, fx, fy)
  local r = math.max(0.5, 5 / constable.app.zoom())
  for i, cnr in ipairs(CORNERS) do
    local hx, hy = forward(t, cnr[1] * t.w, cnr[2] * t.h)
    hx, hy = t.x + hx, t.y + hy
    if math.abs(fx - hx) <= r and math.abs(fy - hy) <= r then return i end
  end
  return nil
end

local function insideBox(t, fx, fy)
  local lx, ly = toLocal(t, fx, fy)
  return math.abs(lx) <= t.w / 2 and math.abs(ly) <= t.h / 2
end

return {
  activate = function()
    constable.commands.register("edit.transform", function()
      constable.tools.select("transform")
    end)

    constable.tools.register("transform", {
      onPointerDown = function(e)
        local d = doc()
        if not d or d:layer().locked then return end
        if not tr then
          tr = lift(d)
          if not tr then return end
          tr.filter = e.options.filter or "nearest"
          constable.history.begin("Transform")
          tr.cel:clear(tr.sel)
          refresh(tr)
        end
        local ci = handleAt(tr, e.fx, e.fy)
        if ci then
          drag = { kind = "scale", corner = ci, sx0 = tr.sx, sy0 = tr.sy }
        elseif insideBox(tr, e.fx, e.fy) then
          drag = { kind = "move", fx = e.fx, fy = e.fy, dx0 = tr.dx, dy0 = tr.dy }
        else
          local cx, cy = tr.x + tr.w / 2 + tr.dx, tr.y + tr.h / 2 + tr.dy
          drag = { kind = "rotate", a0 = tr.rot, cx = cx, cy = cy,
            start = math.atan2(e.fy - cy, e.fx - cx) }
        end
      end,

      onPointerMove = function(e)
        local t = tr
        if not t or not drag then return end
        if drag.kind == "move" then
          t.dx, t.dy = drag.dx0 + e.fx - drag.fx, drag.dy0 + e.fy - drag.fy
        elseif drag.kind == "rotate" then
          local a = math.atan2(e.fy - drag.cy, e.fx - drag.cx)
          t.rot = drag.a0 + a - drag.start
          if e.shift then t.rot = math.floor(t.rot / (math.pi / 12) + 0.5) * (math.pi / 12) end
        else -- scale
          local lx, ly = toLocal(t, e.fx, e.fy)
          local cnr = CORNERS[drag.corner]
          local clx = cnr[1] == 1 and t.w / 2 or -t.w / 2
          local cly = cnr[2] == 1 and t.h / 2 or -t.h / 2
          if e.shift then
            local u = math.sqrt(lx * lx + ly * ly) / math.sqrt(clx * clx + cly * cly)
            t.sx, t.sy = drag.sx0 * u, drag.sy0 * u
          else
            t.sx, t.sy = drag.sx0 * (lx / clx), drag.sy0 * (ly / cly)
          end
          t.sx = math.max(-64, math.min(64, t.sx))
          t.sy = math.max(-64, math.min(64, t.sy))
          if t.sx == 0 then t.sx = 0.01 end
          if t.sy == 0 then t.sy = 0.01 end
        end
        refresh(t)
      end,

      onPointerUp = function() drag = nil end,
      onHover = function(e) end,
      onKey = function(e)
        if e.key == "Enter" then commit() return true end
        if e.key == "Escape" then cancel() return true end
      end,
      onCancel = cancel,
      onDeactivate = cancel,
    })
  end,
}

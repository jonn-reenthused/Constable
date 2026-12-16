-- Gradient tool: drag to fill the active cel (clipped to the selection)
-- with a primary→secondary gradient. Dithered modes quantize to the
-- document palette.
local constable = require("constable")

local function doc() return constable.app.activeDocument() end
local unpack = constable.color.unpack
local pack = constable.color.rgba

local drag = nil

local bayer4 = {
  { 0, 8, 2, 10 }, { 12, 4, 14, 6 }, { 3, 11, 1, 9 }, { 15, 7, 13, 5 },
}

local function lerp(a, b, t) return a + (b - a) * t end

local function gradFn(x0, y0, x1, y1, kind)
  local dx, dy = x1 - x0, y1 - y0
  local len2 = dx * dx + dy * dy
  local len = math.sqrt(len2)
  if len < 1 then len, len2 = 1, 1 end
  if kind == "radial" then
    return function(x, y) return math.min(1, math.sqrt((x - x0) ^ 2 + (y - y0) ^ 2) / len) end
  end
  return function(x, y) return math.max(0, math.min(1, ((x - x0) * dx + (y - y0) * dy) / len2)) end
end

-- Nearest palette colour to (r,g,b) — palette is a flat list of argb ints.
local function nearest(pal, r, g, b)
  local best, bd = pal[1], math.huge
  for _, c in ipairs(pal) do
    local pr, pg, pb = unpack(c)
    local d = (r - pr) ^ 2 + (g - pg) ^ 2 + (b - pb) ^ 2
    if d < bd then bd, best = d, c end
  end
  return best
end

local function render(d, g, x0, y0, x1, y1, kind, dither)
  local w, h = d:width(), d:height()
  local img = constable.image.new(w, h)
  local r0, g0, b0, a0 = unpack(constable.app.primaryColor())
  local r1, g1, b1, a1 = unpack(constable.app.secondaryColor())
  local pal = #d:palette() > 0 and d:palette() or nil
  local useDither = dither ~= "none" and pal ~= nil

  if dither == "floyd" and pal then
    local er, eg, eb = {}, {}, {}
    for i = 1, w * h do er[i], eg[i], eb[i] = 0, 0, 0 end
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        local i = y * w + x + 1
        local t = g(x, y)
        local r, gg, b = lerp(r0, r1, t) + er[i], lerp(g0, g1, t) + eg[i], lerp(b0, b1, t) + eb[i]
        local c = nearest(pal, r, gg, b)
        img:set(x, y, c)
        local pr, pg, pb = unpack(c)
        local fr, fg, fb = r - pr, gg - pg, b - pb
        local function push(px, py, f)
          if px >= 0 and px < w and py < h then
            local j = py * w + px + 1
            er[j], eg[j], eb[j] = er[j] + fr * f, eg[j] + fg * f, eb[j] + fb * f
          end
        end
        push(x + 1, y, 7 / 16); push(x - 1, y + 1, 3 / 16)
        push(x, y + 1, 5 / 16); push(x + 1, y + 1, 1 / 16)
      end
    end
    return img
  end

  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local t = g(x, y)
      local r, gg, b = lerp(r0, r1, t), lerp(g0, g1, t), lerp(b0, b1, t)
      if useDither then
        local n = (bayer4[y % 4 + 1][x % 4 + 1] + 0.5) / 16 - 0.5
        img:set(x, y, nearest(pal, r + n * 64, gg + n * 64, b + n * 64))
      else
        img:set(x, y, pack(math.floor(r + 0.5), math.floor(gg + 0.5), math.floor(b + 0.5),
          math.floor(lerp(a0, a1, t) + 0.5)))
      end
    end
  end
  return img
end

local function preview(e)
  local d = doc()
  if not d or not drag then return end
  local kind = e.options.type or "linear"
  local g = gradFn(drag.x, drag.y, e.fx, e.fy, kind)
  local img = render(d, g, drag.x, drag.y, e.fx, e.fy, kind, e.options.dither or "none")
  constable.overlay.set("gradient", {
    { type = "image", image = img, x = 0, y = 0 },
    { type = "line", x0 = drag.x, y0 = drag.y, x1 = e.fx, y1 = e.fy, color = 0xFFFFFFFF },
  })
end

return {
  activate = function()
    constable.tools.register("gradient", {
      onPointerDown = function(e)
        local d = doc()
        if not d or d:layer().locked then return end
        drag = { x = e.fx, y = e.fy }
        preview(e)
      end,
      onPointerMove = preview,
      onPointerUp = function(e)
        local d = doc()
        if not d or not drag then return end
        local kind = e.options.type or "linear"
        local g = gradFn(drag.x, drag.y, e.fx, e.fy, kind)
        local img = render(d, g, drag.x, drag.y, e.fx, e.fy, kind, e.options.dither or "none")
        constable.overlay.clear("gradient")
        d:cel():put(img, 0, 0, { blend = true, clip = true })
        drag = nil
      end,
      onHover = function(e)
        constable.overlay.set("cursor", {
          { type = "rect", x = math.floor(e.fx), y = math.floor(e.fy), w = 1, h = 1,
            color = 0xFFFFFFFF, dashed = true },
        })
      end,
      onKey = function(e)
        if e.key == "Escape" and drag then
          drag = nil
          constable.overlay.clear("gradient")
          return true
        end
      end,
    })
  end,
}

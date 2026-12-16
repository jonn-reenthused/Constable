-- Standard image filters. Each applies to the active cel, clipped to the
-- current selection, as a single undo step.

local function doc()
  return constable.app.activeDocument()
end

-- Runs fn(src, dst) on the active cel and writes dst back clipped to the
-- selection (cel:put already records one undo transaction).
local function applyFilter(fn)
  local d = doc()
  if not d then return end
  local cel = d:cel()
  local src = cel:image()
  local dst = constable.image.new(src:width(), src:height())
  fn(src, dst)
  cel:put(dst, 0, 0, { clip = true })
end

local function eachPixel(src, dst, fn)
  dst:mapPixels(src, fn)
end

local function clamp(v)
  if v < 0 then return 0 elseif v > 255 then return 255 end
  return math.floor(v + 0.5)
end

local pack = constable.color.rgba
local unpack = constable.color.unpack

local function convolve(src, dst, kernel, n, divisor, bias)
  dst:convolve(src, kernel, n, divisor, bias)
end

local function gaussianKernel(radius)
  local sigma = math.max(radius / 2, 0.4)
  local k, sum, n = {}, 0, radius * 2 + 1
  for y = -radius, radius do
    for x = -radius, radius do
      local v = math.exp(-(x * x + y * y) / (2 * sigma * sigma))
      k[#k + 1] = v
      sum = sum + v
    end
  end
  return k, n, sum
end

local function luminance(r, g, b)
  return 0.299 * r + 0.587 * g + 0.114 * b
end

-- rgb <-> hsl (h in degrees, s/l in 0..1)
local function rgbToHsl(r, g, b)
  r, g, b = r / 255, g / 255, b / 255
  local max, min = math.max(r, g, b), math.min(r, g, b)
  local l = (max + min) / 2
  if max == min then return 0, 0, l end
  local d = max - min
  local s = l > 0.5 and d / (2 - max - min) or d / (max + min)
  local h
  if max == r then h = (g - b) / d + (g < b and 6 or 0)
  elseif max == g then h = (b - r) / d + 2
  else h = (r - g) / d + 4 end
  return h * 60, s, l
end

local function hueToRgb(p, q, t)
  if t < 0 then t = t + 1 elseif t > 1 then t = t - 1 end
  if t < 1 / 6 then return p + (q - p) * 6 * t end
  if t < 1 / 2 then return q end
  if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
  return p
end

local function hslToRgb(h, s, l)
  if s == 0 then local v = l * 255; return v, v, v end
  local q = l < 0.5 and l * (1 + s) or l + s - l * s
  local p = 2 * l - q
  h = (h % 360) / 360
  return hueToRgb(p, q, h + 1 / 3) * 255, hueToRgb(p, q, h) * 255, hueToRgb(p, q, h - 1 / 3) * 255
end

-- Opens a parameter dialog then runs fn(src, dst, values).
local function dialogFilter(title, fields, values, fn)
  return function()
    if not doc() then return end
    constable.ui.dialog({ title = title, fields = fields, values = values }, function(res)
      if not res then return end
      applyFilter(function(src, dst) fn(src, dst, res) end)
    end)
  end
end

local function simpleFilter(fn)
  return function() applyFilter(function(src, dst) eachPixel(src, dst, fn) end) end
end

local function buildLut(fn)
  local lut = {}
  for i = 0, 255 do lut[i + 1] = fn(i) end
  return lut
end

local function simpleLut(fn)
  return function() applyFilter(function(src, dst) dst:applyLut(src, buildLut(fn)) end) end
end

return {
  activate = function()
    -- ----------------------------------------------------------- colours
    constable.commands.register("filter.invert", simpleLut(function(i)
      return 255 - i
    end))

    constable.commands.register("filter.desaturate", simpleFilter(function(c)
      local r, g, b, a = unpack(c)
      local l = clamp(luminance(r, g, b))
      return pack(l, l, l, a)
    end))

    constable.commands.register("filter.sepia", simpleFilter(function(c)
      local r, g, b, a = unpack(c)
      return pack(clamp(0.393 * r + 0.769 * g + 0.189 * b),
        clamp(0.349 * r + 0.686 * g + 0.168 * b),
        clamp(0.272 * r + 0.534 * g + 0.131 * b), a)
    end))

    constable.commands.register("filter.brightness", dialogFilter("Brightness/Contrast", {
      { id = "brightness", type = "slider", label = "Brightness", min = -100, max = 100 },
      { id = "contrast", type = "slider", label = "Contrast", min = -100, max = 100 },
    }, { brightness = 0, contrast = 0 }, function(src, dst, v)
      local bright = v.brightness * 2.55
      local f = (259 * (v.contrast * 2.55 + 255)) / (255 * (259 - v.contrast * 2.55))
      dst:applyLut(src, buildLut(function(i)
        return clamp(f * (i - 128 + bright) + 128)
      end))
    end))

    constable.commands.register("filter.hueSat", dialogFilter("Hue/Saturation", {
      { id = "hue", type = "slider", label = "Hue", min = -180, max = 180 },
      { id = "saturation", type = "slider", label = "Saturation", min = -100, max = 100 },
      { id = "lightness", type = "slider", label = "Lightness", min = -100, max = 100 },
    }, { hue = 0, saturation = 0, lightness = 0 }, function(src, dst, v)
      eachPixel(src, dst, function(c)
        local r, g, b, a = unpack(c)
        local h, s, l = rgbToHsl(r, g, b)
        h = (h + v.hue) % 360
        s = math.min(1, math.max(0, s * (1 + v.saturation / 100)))
        l = math.min(1, math.max(0, l + v.lightness / 100 * (l < 0.5 and l or 1 - l) * 2))
        local nr, ng, nb = hslToRgb(h, s, l)
        return pack(clamp(nr), clamp(ng), clamp(nb), a)
      end)
    end))

    constable.commands.register("filter.threshold", dialogFilter("Threshold", {
      { id = "level", type = "slider", label = "Level", min = 0, max = 255 },
    }, { level = 128 }, function(src, dst, v)
      eachPixel(src, dst, function(c)
        local r, g, b, a = unpack(c)
        local l = luminance(r, g, b) >= v.level and 255 or 0
        return pack(l, l, l, a)
      end)
    end))

    constable.commands.register("filter.posterize", dialogFilter("Posterize", {
      { id = "levels", type = "slider", label = "Levels", min = 2, max = 16 },
    }, { levels = 4 }, function(src, dst, v)
      local lv = math.floor(v.levels)
      dst:applyLut(src, buildLut(function(i)
        return clamp(math.floor(i / 255 * (lv - 1) + 0.5) * 255 / (lv - 1))
      end))
    end))

    constable.commands.register("filter.levels", dialogFilter("Levels", {
      { id = "inBlack", type = "slider", label = "Input black", min = 0, max = 254 },
      { id = "inWhite", type = "slider", label = "Input white", min = 1, max = 255 },
      { id = "gamma", type = "slider", label = "Gamma", min = 10, max = 500 },
      { id = "outBlack", type = "slider", label = "Output black", min = 0, max = 255 },
      { id = "outWhite", type = "slider", label = "Output white", min = 0, max = 255 },
    }, { inBlack = 0, inWhite = 255, gamma = 100, outBlack = 0, outWhite = 255 }, function(src, dst, v)
      local ib, iw = v.inBlack, math.max(v.inBlack + 1, v.inWhite)
      local g, ob, ow = v.gamma / 100, v.outBlack, v.outWhite
      local lut = {}
      for i = 0, 255 do
        local n = clamp((i - ib) / (iw - ib) * 255) / 255
        lut[i + 1] = clamp(math.floor((ob + (ow - ob) * n ^ (1 / g)) + 0.5))
      end
      dst:applyLut(src, lut)
    end))

    constable.commands.register("filter.curves", dialogFilter("Curves", {
      { id = "p0", type = "slider", label = "Black point", min = 0, max = 255 },
      { id = "p1", type = "slider", label = "Shadows", min = 0, max = 255 },
      { id = "p2", type = "slider", label = "Midtones", min = 0, max = 255 },
      { id = "p3", type = "slider", label = "Highlights", min = 0, max = 255 },
      { id = "p4", type = "slider", label = "White point", min = 0, max = 255 },
    }, { p0 = 0, p1 = 64, p2 = 128, p3 = 192, p4 = 255 }, function(src, dst, v)
      local pts = { v.p0, v.p1, v.p2, v.p3, v.p4 }
      local lut = {}
      for i = 0, 255 do
        local seg = math.min(3, i // 64)
        local t = (i - seg * 64) / 64
        lut[i + 1] = clamp(math.floor(pts[seg + 1] + (pts[seg + 2] - pts[seg + 1]) * t + 0.5))
      end
      dst:applyLut(src, lut)
    end))

    constable.commands.register("filter.colorBalance", dialogFilter("Color Balance", {
      { id = "cr", type = "slider", label = "Cyan - Red", min = -100, max = 100 },
      { id = "mg", type = "slider", label = "Magenta - Green", min = -100, max = 100 },
      { id = "yb", type = "slider", label = "Yellow - Blue", min = -100, max = 100 },
    }, { cr = 0, mg = 0, yb = 0 }, function(src, dst, v)
      dst:applyLut(src,
        buildLut(function(i) return clamp(i + v.cr * 2.55) end),
        buildLut(function(i) return clamp(i + v.mg * 2.55) end),
        buildLut(function(i) return clamp(i + v.yb * 2.55) end))
    end))

    constable.commands.register("filter.replaceColor", dialogFilter("Replace Color", {
      { id = "from", type = "color", label = "From" },
      { id = "to", type = "color", label = "To" },
      { id = "tolerance", type = "slider", label = "Tolerance", min = 0, max = 255 },
    }, { from = 0xFF000000, to = 0xFFFF0000, tolerance = 32 }, function(src, dst, v)
      local fr, fg, fb = unpack(v.from)
      local tol = v.tolerance
      eachPixel(src, dst, function(c)
        local r, g2, b, a = unpack(c)
        if math.abs(r - fr) <= tol and math.abs(g2 - fg) <= tol and math.abs(b - fb) <= tol then
          local tr, tg, tb = unpack(v.to)
          return pack(tr, tg, tb, a)
        end
        return c
      end)
    end))

    -- ------------------------------------------------------------- blur
    constable.commands.register("filter.gaussian", dialogFilter("Gaussian Blur", {
      { id = "radius", type = "slider", label = "Radius", min = 1, max = 10, suffix = " px" },
    }, { radius = 2 }, function(src, dst, v)
      local k, n, sum = gaussianKernel(math.floor(v.radius))
      convolve(src, dst, k, n, sum, 0)
    end))

    constable.commands.register("filter.box", function()
      applyFilter(function(src, dst)
        convolve(src, dst, { 1, 1, 1, 1, 1, 1, 1, 1, 1 }, 3, 9, 0)
      end)
    end)

    constable.commands.register("filter.motion", dialogFilter("Motion Blur", {
      { id = "angle", type = "slider", label = "Angle", min = 0, max = 360, suffix = "°" },
      { id = "distance", type = "slider", label = "Distance", min = 1, max = 64, suffix = " px" },
    }, { angle = 0, distance = 8 }, function(src, dst, v)
      local w, h = src:width(), src:height()
      local rad = math.rad(v.angle)
      local dx, dy = math.cos(rad), math.sin(rad)
      local n = math.max(2, math.floor(v.distance))
      for y = 0, h - 1 do
        for x = 0, w - 1 do
          local r, g, b, a = 0, 0, 0, 0
          for i = 0, n - 1 do
            local t = (i / (n - 1) - 0.5) * v.distance
            local sx = math.floor(x + dx * t + 0.5)
            local sy = math.floor(y + dy * t + 0.5)
            if sx < 0 then sx = 0 elseif sx > w - 1 then sx = w - 1 end
            if sy < 0 then sy = 0 elseif sy > h - 1 then sy = h - 1 end
            local cr, cg, cb, ca = unpack(src:get(sx, sy))
            r = r + cr; g = g + cg; b = b + cb; a = a + ca
          end
          dst:set(x, y, pack(r // n, g // n, b // n, a // n))
        end
      end
    end))

    -- ---------------------------------------------------------- sharpen
    constable.commands.register("filter.sharpen", function()
      applyFilter(function(src, dst)
        convolve(src, dst, { 0, -1, 0, -1, 5, -1, 0, -1, 0 }, 3, 1, 0)
      end)
    end)

    constable.commands.register("filter.unsharp", dialogFilter("Unsharp Mask", {
      { id = "amount", type = "slider", label = "Amount", min = 0, max = 300, suffix = "%" },
      { id = "radius", type = "slider", label = "Radius", min = 1, max = 10, suffix = " px" },
    }, { amount = 100, radius = 1 }, function(src, dst, v)
      local blur = constable.image.new(src:width(), src:height())
      local k, n, sum = gaussianKernel(math.floor(v.radius))
      convolve(src, blur, k, n, sum, 0)
      local amt = v.amount / 100
      for y = 0, src:height() - 1 do
        for x = 0, src:width() - 1 do
          local r, g, b, a = unpack(src:get(x, y))
          local br, bg, bb = unpack(blur:get(x, y))
          dst:set(x, y, pack(clamp(r + (r - br) * amt), clamp(g + (g - bg) * amt),
            clamp(b + (b - bb) * amt), a))
        end
      end
    end))

    -- ---------------------------------------------------------- stylize
    constable.commands.register("filter.edges", function()
      applyFilter(function(src, dst)
        local w, h = src:width(), src:height()
        local function lum(x, y)
          if x < 0 then x = 0 elseif x > w - 1 then x = w - 1 end
          if y < 0 then y = 0 elseif y > h - 1 then y = h - 1 end
          local r, g, b = unpack(src:get(x, y))
          return luminance(r, g, b)
        end
        for y = 0, h - 1 do
          for x = 0, w - 1 do
            local gx = -lum(x - 1, y - 1) - 2 * lum(x - 1, y) - lum(x - 1, y + 1)
                + lum(x + 1, y - 1) + 2 * lum(x + 1, y) + lum(x + 1, y + 1)
            local gy = -lum(x - 1, y - 1) - 2 * lum(x, y - 1) - lum(x + 1, y - 1)
                + lum(x - 1, y + 1) + 2 * lum(x, y + 1) + lum(x + 1, y + 1)
            local m = clamp(math.sqrt(gx * gx + gy * gy))
            local _, _, _, a = unpack(src:get(x, y))
            dst:set(x, y, pack(m, m, m, a))
          end
        end
      end)
    end)

    constable.commands.register("filter.emboss", function()
      applyFilter(function(src, dst)
        convolve(src, dst, { -2, -1, 0, -1, 1, 1, 0, 1, 2 }, 3, 1, 128)
      end)
    end)

    -- ------------------------------------------------------------ noise
    constable.commands.register("filter.noise", dialogFilter("Add Noise", {
      { id = "amount", type = "slider", label = "Amount", min = 0, max = 100, suffix = "%" },
      { id = "mono", type = "toggle", label = "Monochromatic" },
    }, { amount = 25, mono = true }, function(src, dst, v)
      local amp = v.amount * 2.55
      eachPixel(src, dst, function(c)
        local r, g, b, a = unpack(c)
        if v.mono then
          local nz = (math.random() * 2 - 1) * amp
          return pack(clamp(r + nz), clamp(g + nz), clamp(b + nz), a)
        end
        return pack(clamp(r + (math.random() * 2 - 1) * amp),
          clamp(g + (math.random() * 2 - 1) * amp), clamp(b + (math.random() * 2 - 1) * amp), a)
      end)
    end))

    constable.commands.register("filter.despeckle", function()
      applyFilter(function(src, dst)
        local w, h = src:width(), src:height()
        local rs, gs, bs = {}, {}, {}
        for y = 0, h - 1 do
          for x = 0, w - 1 do
            local n = 0
            for ky = -1, 1 do
              for kx = -1, 1 do
                local sx, sy = x + kx, y + ky
                if sx < 0 then sx = 0 elseif sx > w - 1 then sx = w - 1 end
                if sy < 0 then sy = 0 elseif sy > h - 1 then sy = h - 1 end
                local r, g, b = unpack(src:get(sx, sy))
                n = n + 1; rs[n] = r; gs[n] = g; bs[n] = b
              end
            end
            table.sort(rs); table.sort(gs); table.sort(bs)
            local _, _, _, a = unpack(src:get(x, y))
            dst:set(x, y, pack(rs[5], gs[5], bs[5], a))
          end
        end
      end)
    end)

    -- --------------------------------------------------------- pixelate
    constable.commands.register("filter.pixelate", dialogFilter("Pixelate", {
      { id = "size", type = "slider", label = "Cell size", min = 2, max = 64, suffix = " px" },
    }, { size = 8 }, function(src, dst, v)
      local s = math.floor(v.size)
      local w, h = src:width(), src:height()
      for cy = 0, h - 1, s do
        for cx = 0, w - 1, s do
          local r, g, b, a, n = 0, 0, 0, 0, 0
          for y = cy, math.min(cy + s, h) - 1 do
            for x = cx, math.min(cx + s, w) - 1 do
              local cr, cg, cb, ca = unpack(src:get(x, y))
              r = r + cr; g = g + cg; b = b + cb; a = a + ca; n = n + 1
            end
          end
          local c = pack(r // n, g // n, b // n, a // n)
          for y = cy, math.min(cy + s, h) - 1 do
            for x = cx, math.min(cx + s, w) - 1 do dst:set(x, y, c) end
          end
        end
      end
    end))
  end,
}

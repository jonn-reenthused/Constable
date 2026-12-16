-- ZX Spectrum conversion: snaps the active layer to the Spectrum palette and
-- enforces the attribute clash rule — every 8×8 pixel cell may contain at
-- most two colours which must share one brightness level.

local unpack = constable.color.unpack
local pack = constable.color.rgba

-- palette[1] = normal (intensity 0xCD), palette[2] = bright (0xFF).
-- Each entry is { r, g, b }; index 1 of each group is black (bright black is
-- identical to normal black on the hardware, and is still a legal pair member).
local palette = { {}, {} }
do
  local bits = {
    { 0, 0, 0 }, { 0, 0, 1 }, { 0, 1, 0 }, { 0, 1, 1 },
    { 1, 0, 0 }, { 1, 0, 1 }, { 1, 1, 0 }, { 1, 1, 1 },
  }
  for group, level in ipairs({ 0xCD, 0xFF }) do
    for _, c in ipairs(bits) do
      palette[group][#palette[group] + 1] = { r = c[1] * level, g = c[2] * level, b = c[3] * level }
    end
  end
end

local bayer4 = {
  { 0, 8, 2, 10 }, { 12, 4, 14, 6 }, { 3, 11, 1, 9 }, { 15, 7, 13, 5 },
}

-- distance cache: src argb -> {d to each of the 16 palette entries}
local dcache = {}
local function dists(r, g, b, key)
  local d = dcache[key]
  if not d then
    d = {}
    for group = 1, 2 do
      for i = 1, 8 do
        local p = palette[group][i]
        local dr, dg, db = r - p.r, g - p.g, b - p.b
        d[group * 8 + i] = dr * dr + dg * dg + db * db
      end
    end
    dcache[key] = d
  end
  return d
end
local function palDist(d, group, i) return d[group * 8 + i] end

local function opaque(c) return (c >> 24) >= 128 end

-- Pick the best (ink, paper, group) for one cell. Returns flat entries
-- { r,g,b, r,g,b } or nil when the cell has no opaque pixels.
local function choosePair(src, x0, y0, x1, y1)
  local counts, order = {}, {}
  for y = y0, y1 - 1 do
    for x = x0, x1 - 1 do
      local c = src:get(x, y)
      if opaque(c) then
        local rgb = c & 0xFFFFFF
        if not counts[rgb] then counts[rgb] = 0; order[#order + 1] = rgb end
        counts[rgb] = counts[rgb] + 1
      end
    end
  end
  if #order == 0 then return nil end
  -- distance table per unique colour
  local cds = {}
  for _, rgb in ipairs(order) do
    local c = 0xFF000000 | rgb
    local r, g, b = unpack(c)
    cds[rgb] = dists(r, g, b, c)
  end
  local bestErr, bi, bj, bg = math.huge, 1, 2, 1
  for group = 1, 2 do
    for i = 1, 8 do
      for j = i + 1, 8 do
        local err = 0
        for _, rgb in ipairs(order) do
          local d = cds[rgb]
          local di, dj = palDist(d, group, i), palDist(d, group, j)
          err = err + counts[rgb] * (di < dj and di or dj)
          if err >= bestErr then break end
        end
        if err < bestErr then bestErr, bi, bj, bg = err, i, j, group end
      end
    end
  end
  return { ink = palette[bg][bi], paper = palette[bg][bj], group = bg, gi = bi, gj = bj }
end

local function palColor(p) return pack(p.r, p.g, p.b, 255) end

local function convert(dither)
  local d = constable.app.activeDocument()
  if not d then return end
  local cel = d:cel()
  local src = cel:image()
  local w, h = src:width(), src:height()
  local dst = constable.image.new(w, h)

  -- pass 1: choose ink/paper per 8x8 cell (partial cells at the edges count)
  local cols, rows = (w + 7) // 8, (h + 7) // 8
  local cells = {}
  for cy = 0, rows - 1 do
    for cx = 0, cols - 1 do
      cells[cy * cols + cx + 1] = choosePair(src, cx * 8, cy * 8,
        math.min(cx * 8 + 8, w), math.min(cy * 8 + 8, h))
    end
  end

  if dither == "floyd" then
    -- error diffusion, snapping each pixel to its cell's ink/paper
    local er, eg, eb = {}, {}, {}
    for i = 1, w * h do er[i], eg[i], eb[i] = 0, 0, 0 end
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        local i = y * w + x + 1
        local c = src:get(x, y)
        local cell = cells[(y // 8) * cols + (x // 8) + 1]
        if not opaque(c) or not cell then
          dst:set(x, y, 0)
        else
          local r, g, b = unpack(c)
          r, g, b = r + er[i], g + eg[i], b + eb[i]
          local ink, paper = cell.ink, cell.paper
          local di = (r - ink.r) ^ 2 + (g - ink.g) ^ 2 + (b - ink.b) ^ 2
          local dp = (r - paper.r) ^ 2 + (g - paper.g) ^ 2 + (b - paper.b) ^ 2
          local p = di <= dp and ink or paper
          dst:set(x, y, palColor(p))
          local fr, fg, fb = r - p.r, g - p.g, b - p.b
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
    end
  else
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        local c = src:get(x, y)
        local cell = cells[(y // 8) * cols + (x // 8) + 1]
        if not opaque(c) or not cell then
          dst:set(x, y, 0)
        else
          local r, g, b = unpack(c)
          local dd = dists(r, g, b, c)
          local ink, paper, g2 = cell.ink, cell.paper, cell.group
          local di, dp = palDist(dd, g2, cell.gi), palDist(dd, g2, cell.gj)
          local pickInk
          if dither == "ordered" then
            local t = (bayer4[y % 4 + 1][x % 4 + 1] + 0.5) / 16
            local sum = di + dp
            pickInk = sum == 0 or (di / sum) <= t
          else
            pickInk = di <= dp
          end
          dst:set(x, y, palColor(pickInk and ink or paper))
        end
      end
    end
  end

  cel:put(dst, 0, 0, { clip = true })
  constable.app.notify(("Converted: %d×%d attribute cells"):format(cols, rows), "info")
end

local gridOn = false
local function toggleGrid()
  gridOn = not gridOn
  constable.overlay.set("zxcells", gridOn and {
    { type = "grid", w = 8, h = 8, color = 0x80FF00FF },
  } or {})
end

return {
  activate = function()
    constable.commands.register("zx.convert", function()
      if not constable.app.activeDocument() then return end
      constable.ui.dialog({
        title = "Convert to ZX Spectrum",
        fields = {
          { id = "dither", type = "dropdown", label = "Dithering", options = {
            { value = "none", label = "None" },
            { value = "ordered", label = "Ordered (Bayer)" },
            { value = "floyd", label = "Floyd–Steinberg" },
          } },
          { id = "grid", type = "toggle", label = "Show attribute cells" },
        },
        values = { dither = "ordered", grid = gridOn },
      }, function(res)
        if not res then return end
        convert(res.dither)
        if res.grid ~= gridOn then toggleGrid() end
      end)
    end)
    constable.commands.register("zx.grid", toggleGrid)
  end,
}

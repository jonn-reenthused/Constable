-- SVG export: vector paths as <path>, pixel layers as merged horizontal runs.
local constable = require("constable")

local function hexColor(c)
  return string.format("#%02x%02x%02x", (c >> 16) & 255, (c >> 8) & 255, c & 255)
end

local function alpha(c) return ((c >> 24) & 255) / 255 end

local function num(v) return string.format("%g", v) end

local function pathData(p)
  local n = #p.nodes
  if n == 0 then return "" end
  local d = { "M" .. num(p.nodes[1].x) .. " " .. num(p.nodes[1].y) }
  local segs = p.closed and n or n - 1
  for i = 1, segs do
    local a, b = p.nodes[i], p.nodes[i % n + 1]
    if a.outX == a.x and a.outY == a.y and b.inX == b.x and b.inY == b.y then
      d[#d + 1] = "L" .. num(b.x) .. " " .. num(b.y)
    else
      d[#d + 1] = string.format("C%s %s %s %s %s %s", num(a.outX), num(a.outY), num(b.inX), num(b.inY), num(b.x), num(b.y))
    end
  end
  if p.closed then d[#d + 1] = "Z" end
  return table.concat(d, " ")
end

local function export(doc, o)
  local s = math.max(1, math.floor(o.scale or 1))
  local w, h = doc:width(), doc:height()
  local out = {
    string.format('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">', w * s, h * s, w, h),
  }
  local frame = doc:activeFrameIndex()
  for li, layer in ipairs(doc:layers()) do
    if layer.visible then
      out[#out + 1] = string.format('<g id="%s" opacity="%s">', layer.id, num(layer.opacity / 255))
      local cel = doc:cel(li, frame)
      if o.pixels ~= false then
        local img = cel:image()
        local rects = {}
        for y = 0, h - 1 do
          local x = 0
          while x < w do
            local c = img:get(x, y)
            local x2 = x + 1
            while x2 < w and img:get(x2, y) == c do x2 = x2 + 1 end
            if (c >> 24) & 255 ~= 0 then
              local a = alpha(c)
              rects[#rects + 1] = string.format('<rect x="%d" y="%d" width="%d" height="1" fill="%s"%s/>',
                x, y, x2 - x, hexColor(c), a < 1 and (' fill-opacity="' .. num(a) .. '"') or "")
            end
            x = x2
          end
        end
        if #rects > 0 then
          out[#out + 1] = '<g shape-rendering="crispEdges">' .. table.concat(rects) .. "</g>"
        end
      end
      for _, p in ipairs(cel:paths()) do
        local attrs = { 'd="' .. pathData(p) .. '"' }
        attrs[#attrs + 1] = p.fill and p.closed and ('fill="' .. hexColor(p.fill) .. '"') or 'fill="none"'
        if p.fill and alpha(p.fill) < 1 then attrs[#attrs + 1] = 'fill-opacity="' .. num(alpha(p.fill)) .. '"' end
        if p.stroke and p.width > 0 then
          attrs[#attrs + 1] = 'stroke="' .. hexColor(p.stroke) .. '" stroke-width="' .. p.width .. '" stroke-linejoin="round" stroke-linecap="round"'
          if alpha(p.stroke) < 1 then attrs[#attrs + 1] = 'stroke-opacity="' .. num(alpha(p.stroke)) .. '"' end
        end
        out[#out + 1] = "<path " .. table.concat(attrs, " ") .. "/>"
      end
      out[#out + 1] = "</g>"
    end
  end
  out[#out + 1] = "</svg>"
  return table.concat(out, "\n")
end

return {
  activate = function()
    constable.formats.registerExporter("export.svg", export)
  end,
}

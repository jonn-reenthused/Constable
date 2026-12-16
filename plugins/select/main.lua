-- Selection tools, move tool and clipboard commands.
local constable = require("constable")
local raster = constable.raster

local function doc() return constable.app.activeDocument() end

local function snapped(e)
  local x, y = constable.snap.point(e.fx, e.fy, "select")
  return math.floor(x + 0.5), math.floor(y + 0.5)
end

-- Modifiers override the mode option: shift = add, alt = subtract, both = intersect.
local function modeFor(e)
  if e.shift and e.alt then return "intersect" end
  if e.shift then return "add" end
  if e.alt then return "subtract" end
  return e.options.mode or "replace"
end

local function apply(mask, mode)
  local d = doc()
  constable.history.transaction("Select", function() d:setSelection(mask, mode) end)
end

local function ordered(a, b) if a <= b then return a, b end return b, a end

---------------------------------------------------------------- shape select
local drag = nil

local function shapeTool(kind)
  local function box(e)
    local x, y = snapped(e)
    local x0, x1 = ordered(drag.x, x)
    local y0, y1 = ordered(drag.y, y)
    return x0, y0, x1, y1
  end
  return {
    onPointerDown = function(e)
      local x, y = snapped(e)
      drag = { x = x, y = y, mode = modeFor(e) }
    end,
    onPointerMove = function(e)
      if not drag then return end
      local x0, y0, x1, y1 = box(e)
      constable.overlay.set("preview", {
        { type = kind == "rect" and "rect" or "ellipse", x = x0, y = y0, w = x1 - x0, h = y1 - y0,
          color = 0xFFFFFFFF, dashed = true },
      })
    end,
    onPointerUp = function(e)
      if not drag then return end
      local x0, y0, x1, y1 = box(e)
      local mode = drag.mode
      drag = nil
      constable.overlay.clear("preview")
      if x1 - x0 < 1 or y1 - y0 < 1 then
        if mode == "replace" then
          local d = doc()
          constable.history.transaction("Deselect", function() d:deselect() end)
        end
        return
      end
      local fn = kind == "rect" and raster.rect or raster.ellipse
      apply(fn(x0, y0, x1 - 1, y1 - 1, { filled = true }), mode)
    end,
    onCancel = function() drag = nil; constable.overlay.clear("preview") end,
  }
end

---------------------------------------------------------------- polygon & lasso
local poly = nil

local function polyPreview(hx, hy)
  if not poly then constable.overlay.clear("preview") return end
  local pts = {}
  for i = 1, #poly.points do pts[i] = poly.points[i] end
  if hx then pts[#pts + 1] = hx; pts[#pts + 1] = hy end
  local items = { { type = "polyline", points = pts, color = 0xFFFFFFFF, dashed = true } }
  if #poly.points >= 2 then
    items[#items + 1] = { type = "handle", x = poly.points[1], y = poly.points[2], color = 0xFFFFFFFF, size = 7 }
  end
  constable.overlay.set("preview", items)
end

local function finishPolygon()
  if poly and #poly.points >= 6 then
    apply(raster.polygon(poly.points), poly.mode)
  end
  poly = nil
  constable.overlay.clear("preview")
end

local polygonTool = {
  onPointerDown = function(e)
    local x, y = snapped(e)
    if not poly then
      poly = { points = { x, y }, mode = modeFor(e) }
    else
      local dx, dy = x - poly.points[1], y - poly.points[2]
      if #poly.points >= 6 and dx * dx + dy * dy <= 2 then
        finishPolygon()
        return
      end
      poly.points[#poly.points + 1] = x
      poly.points[#poly.points + 1] = y
    end
    polyPreview()
  end,
  onHover = function(e)
    if poly then
      local x, y = snapped(e)
      polyPreview(x, y)
    end
  end,
  onKey = function(e)
    if e.key == "Enter" then finishPolygon() return true end
    if e.key == "Escape" then poly = nil; constable.overlay.clear("preview") return true end
    if e.key == "Backspace" and poly and #poly.points > 2 then
      poly.points[#poly.points] = nil
      poly.points[#poly.points] = nil
      polyPreview()
      return true
    end
  end,
  onCancel = function() poly = nil; constable.overlay.clear("preview") end,
  onDeactivate = function() poly = nil; constable.overlay.clear("preview") end,
}

local lassoTool = {
  onPointerDown = function(e)
    poly = { points = { e.fx, e.fy }, mode = modeFor(e) }
  end,
  onPointerMove = function(e)
    if not poly then return end
    local n = #poly.points
    local dx, dy = e.fx - poly.points[n - 1], e.fy - poly.points[n]
    if dx * dx + dy * dy >= 0.25 then
      poly.points[n + 1] = e.fx
      poly.points[n + 2] = e.fy
      constable.overlay.set("preview", { { type = "polyline", points = poly.points, closed = true, color = 0xFFFFFFFF, dashed = true } })
    end
  end,
  onPointerUp = function() finishPolygon() end,
  onCancel = function() poly = nil; constable.overlay.clear("preview") end,
}

---------------------------------------------------------------- wand & colour
local function regionTool(contiguous)
  return {
    onPointerDown = function(e)
      local d = doc()
      if e.x < 0 or e.y < 0 or e.x >= d:width() or e.y >= d:height() then return end
      local o = e.options
      apply(raster.flood(e.x, e.y, {
        tolerance = o.tolerance or 0, contiguous = contiguous,
        diagonal = o.diagonal == true, sample = o.sample or "layer",
      }), modeFor(e))
    end,
  }
end

---------------------------------------------------------------- selection modify

local function morph(sel, r, erode)
  local w, h = sel:width(), sel:height()
  local out = constable.mask.new(w, h)
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local v = 0
      if erode then
        v = sel:get(x, y)
        for dy = -r, r do
          for dx = -r, r do
            if sel:get(x + dx, y + dy) == 0 then v = 0 end
          end
        end
      else
        for dy = -r, r do
          for dx = -r, r do
            local p = sel:get(x + dx, y + dy)
            if p > v then v = p end
          end
        end
      end
      if v > 0 then out:set(x, y, v) end
    end
  end
  return out
end

local function blurMask(sel, r)
  local w, h = sel:width(), sel:height()
  local out = constable.mask.new(w, h)
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local sum, n = 0, 0
      for dy = -r, r do
        for dx = -r, r do
          sum = sum + sel:get(x + dx, y + dy)
          n = n + 1
        end
      end
      out:set(x, y, sum // n)
    end
  end
  return out
end

local function modifySelection(title, apply)
  local d = doc()
  if not d or not d:selection() then
    constable.app.notify("Make a selection first", "warning")
    return
  end
  constable.ui.dialog({
    title = title,
    fields = { { id = "px", type = "number", label = "Amount", min = 1, max = 128 } },
    values = { px = 2 },
  }, function(res)
    if not res then return end
    local d = doc()
    local s = d and d:selection()
    if not s then return end
    local m = apply(s, math.floor(res.px))
    constable.history.transaction(title, function() d:setSelection(m) end)
  end)
end

---------------------------------------------------------------- move
local moving = nil

local function liftSelection(d)
  local cel = d:cel()
  local sel = d:selection()
  if not sel then
    sel = d:mask()
    sel:fillRect(0, 0, d:width(), d:height())
  end
  local x, y, w, h = sel:bounds()
  if not x then return nil end
  local img = cel:image():masked(sel):crop(x, y, w, h)
  return { cel = cel, sel = sel, img = img, x = x, y = y, hadSelection = d:hasSelection() }
end

local function moveOverlay(m, dx, dy)
  constable.overlay.set("move", {
    { type = "image", image = m.img, x = m.x + dx, y = m.y + dy },
    { type = "mask", mask = m.sel:translate(dx, dy), outline = true, color = 0xFFFFFFFF },
  })
end

local function dropMove(m, dx, dy)
  m.cel:put(m.img, m.x + dx, m.y + dy, { blend = true })
  if m.hadSelection then doc():setSelection(m.sel:translate(dx, dy)) end
end

local function nudge(dx, dy)
  local d = doc()
  if d:layer().locked then return end
  local m = liftSelection(d)
  if not m then return end
  constable.history.transaction("Move", function()
    m.cel:clear(m.sel)
    dropMove(m, dx, dy)
  end)
end

local moveTool = {
  onPointerDown = function(e)
    local d = doc()
    if d:layer().locked then
      constable.app.notify("Layer \"" .. d:layer().name .. "\" is locked", "warning")
      return
    end
    local m = liftSelection(d)
    if not m then return end
    local x, y = snapped(e)
    m.startX, m.startY = x, y
    constable.history.begin("Move")
    m.cel:clear(m.sel)
    moving = m
    moveOverlay(m, 0, 0)
  end,
  onPointerMove = function(e)
    if not moving then return end
    local x, y = snapped(e)
    moveOverlay(moving, x - moving.startX, y - moving.startY)
  end,
  onPointerUp = function(e)
    if not moving then return end
    local x, y = snapped(e)
    dropMove(moving, x - moving.startX, y - moving.startY)
    moving = nil
    constable.overlay.clear("move")
    constable.history.commit()
  end,
  onKey = function(e)
    local step = e.shift and 10 or 1
    local dirs = { ArrowLeft = { -step, 0 }, ArrowRight = { step, 0 }, ArrowUp = { 0, -step }, ArrowDown = { 0, step } }
    local dir = dirs[e.key]
    if dir then nudge(dir[1], dir[2]) return true end
  end,
  onCancel = function()
    moving = nil
    constable.overlay.clear("move")
  end,
}

---------------------------------------------------------------- commands
local function copy(merged)
  local d = doc()
  local sel = d:selection()
  local img = merged and d:composite() or d:cel():image()
  local x, y, w, h = 0, 0, d:width(), d:height()
  if sel then
    x, y, w, h = sel:bounds()
    img = img:masked(sel)
  end
  local cropped = img:crop(x, y, w, h)
  local bx, by, bw, bh = cropped:bounds()
  if not bx then
    constable.app.notify("Nothing to copy", "warning")
    return false
  end
  constable.clipboard.set(cropped:crop(bx, by, bw, bh), x + bx, y + by)
  return true
end

local function paste(newLayer)
  local img, x, y = constable.clipboard.get()
  if not img then return end
  local d = doc()
  if x + img:width() > d:width() or y + img:height() > d:height() then x, y = 0, 0 end
  constable.history.transaction("Paste", function()
    if newLayer then d:addLayer { name = "Pasted" } end
    if d:layer().locked then error("layer is locked", 0) end
    d:cel():put(img, x, y, { blend = true })
    local m = d:mask()
    m:fillRect(x, y, img:width(), img:height())
    local alpha = d:mask()
    for py = 0, img:height() - 1 do
      for px = 0, img:width() - 1 do
        if img:get(px, py) >> 24 ~= 0 then alpha:set(x + px, y + py) end
      end
    end
    d:setSelection(alpha)
  end)
  constable.tools.select("move")
end

local function flip(direction)
  local d = doc()
  local m = liftSelection(d)
  if not m then return end
  m.img:flip(direction)
  constable.history.transaction("Flip", function()
    m.cel:clear(m.sel)
    m.cel:put(m.img, m.x, m.y, { blend = true })
  end)
end

return {
  activate = function()
    constable.tools.register("select.rect", shapeTool("rect"))
    constable.tools.register("select.ellipse", shapeTool("ellipse"))
    constable.tools.register("select.polygon", polygonTool)
    constable.tools.register("select.lasso", lassoTool)
    constable.tools.register("select.wand", regionTool(true))
    constable.tools.register("select.color", regionTool(false))
    constable.tools.register("move", moveTool)

    constable.commands.register("select.all", function() doc():selectAll() end)
    constable.commands.register("select.none", function() doc():deselect() end)
    constable.commands.register("select.invert", function()
      local d = doc()
      local s = d:selection()
      if s then d:setSelection(s:invert()) else d:selectAll() end
    end)
    constable.commands.register("select.grow",
      function() modifySelection("Grow Selection", function(s, n) return morph(s, n, false) end) end)
    constable.commands.register("select.shrink",
      function() modifySelection("Contract Selection", function(s, n) return morph(s, n, true) end) end)
    constable.commands.register("select.border",
      function()
        modifySelection("Border Selection", function(s, n)
          return morph(s, n, false):combine(morph(s, n, true), "subtract")
        end)
      end)
    constable.commands.register("select.feather",
      function() modifySelection("Feather Selection", blurMask) end)
    constable.commands.register("select.layer", function()
      local d = doc()
      local img = d:cel():image()
      local m = d:mask()
      for y = 0, d:height() - 1 do
        for x = 0, d:width() - 1 do
          if img:get(x, y) >> 24 ~= 0 then m:set(x, y) end
        end
      end
      d:setSelection(m)
    end)
    constable.commands.register("edit.copy", function() copy(false) end)
    constable.commands.register("edit.copyMerged", function() copy(true) end)
    constable.commands.register("edit.cut", function()
      if copy(false) then
        local d = doc()
        constable.history.transaction("Cut", function() d:cel():clear() end)
      end
    end)
    constable.commands.register("edit.paste", function() paste(false) end)
    constable.commands.register("edit.pasteLayer", function() paste(true) end)
    constable.commands.register("edit.delete", function()
      local d = doc()
      if d:layer().locked then return end
      constable.history.transaction("Delete", function() d:cel():clear() end)
    end)
    constable.commands.register("edit.flipH", function() flip("horizontal") end)
    constable.commands.register("edit.flipV", function() flip("vertical") end)
    constable.commands.register("image.crop", function()
      local d = doc()
      local s = d:selection()
      if not s then constable.app.notify("Make a selection first", "warning") return end
      local x, y, w, h = s:bounds()
      constable.history.transaction("Crop", function()
        d:resize(w, h, { offsetX = -x, offsetY = -y })
      end)
    end)
  end,
}

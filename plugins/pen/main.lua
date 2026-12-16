-- Pen tool (create bezier paths) and path editing tool.
local constable = require("constable")

local drawing = nil   -- { id, nodes } path being drawn
local drag = nil      -- current drag state
local selected = nil  -- { id, node, part } for the edit tool
local activeTool = nil

local function doc() return constable.app.activeDocument() end

local function tolerance() return math.max(0.5, 6 / constable.app.zoom()) end

local function point(e)
  local x, y = constable.snap.point(e.fx, e.fy, "pen")
  return math.floor(x) + 0.5, math.floor(y) + 0.5
end

local function dist2(ax, ay, bx, by) return (ax - bx) ^ 2 + (ay - by) ^ 2 end

local function copyPath(p)
  local nodes = {}
  for i, n in ipairs(p.nodes) do
    nodes[i] = { x = n.x, y = n.y, inX = n.inX, inY = n.inY, outX = n.outX, outY = n.outY }
  end
  return { id = p.id, closed = p.closed, stroke = p.stroke, fill = p.fill, width = p.width, nodes = nodes }
end

local function outline(p)
  local pts = {}
  local n = #p.nodes
  if n == 0 then return pts end
  local segs = p.closed and n or n - 1
  pts[1], pts[2] = p.nodes[1].x, p.nodes[1].y
  for i = 1, segs do
    local a, b = p.nodes[i], p.nodes[i % n + 1]
    local seg = constable.raster.bezier(a.x, a.y, a.outX, a.outY, b.inX, b.inY, b.x, b.y)
    for j = 3, #seg do pts[#pts + 1] = seg[j] end
  end
  return pts
end

local function refreshOverlay()
  local d = doc()
  if not d or d:layer().type ~= "vector" or not activeTool then
    constable.overlay.clear("paths")
    return
  end
  local items = {}
  local focus = activeTool == "pen" and (drawing and drawing.id) or (selected and selected.id)
  for _, p in ipairs(d:cel():paths()) do
    items[#items + 1] = { type = "polyline", points = outline(p), closed = false,
      color = p.id == focus and 0xFF00A0FF or 0x8000A0FF }
    if p.id == focus or activeTool == "pen.edit" then
      for i, n in ipairs(p.nodes) do
        if p.id == focus then
          for _, h in ipairs { { n.inX, n.inY, "in" }, { n.outX, n.outY, "out" } } do
            if h[1] ~= n.x or h[2] ~= n.y then
              items[#items + 1] = { type = "line", x0 = n.x, y0 = n.y, x1 = h[1], y1 = h[2], color = 0xFF00A0FF }
              items[#items + 1] = { type = "handle", x = h[1], y = h[2], shape = "circle", size = 6, color = 0xFF00A0FF }
            end
          end
        end
        local isSel = selected and selected.id == p.id and selected.node == i
        items[#items + 1] = { type = "handle", x = n.x, y = n.y, size = p.id == focus and 7 or 5,
          filled = isSel, color = 0xFF00A0FF }
      end
    end
  end
  constable.overlay.set("paths", items)
end

local function ensureVectorLayer(d)
  local layer = d:layer()
  if layer.type ~= "vector" then
    d:addLayer { name = "Vector", type = "vector" }
  elseif layer.locked then
    constable.app.notify("Layer \"" .. layer.name .. "\" is locked", "warning")
    return false
  end
  return true
end

---------------------------------------------------------------- pen
local function finishDrawing()
  drawing = nil
  refreshOverlay()
end

local penTool = {
  onActivate = function() activeTool = "pen"; refreshOverlay() end,
  onDeactivate = function() drawing = nil; activeTool = nil; constable.overlay.clear("paths") end,
  onPointerDown = function(e)
    local d = doc()
    constable.history.begin("Pen")
    if not ensureVectorLayer(d) then constable.history.abort() return end
    local cel = d:cel()
    local x, y = point(e)
    if drawing then
      local p = cel:path(drawing.id)
      if not p then drawing = nil end
    end
    if drawing then
      local p = cel:path(drawing.id)
      local first = p.nodes[1]
      if #p.nodes >= 2 and dist2(x, y, first.x, first.y) <= tolerance() ^ 2 then
        p.closed = true
        cel:updatePath(p.id, p)
        finishDrawing()
        return
      end
      p.nodes[#p.nodes + 1] = { x = x, y = y }
      cel:updatePath(p.id, p)
      drag = { node = #p.nodes }
    else
      local o = e.options
      local id = cel:addPath {
        nodes = { { x = x, y = y } },
        stroke = (o.width or 1) > 0 and e.color or nil,
        fill = o.fill and constable.app.secondaryColor() or nil,
        width = o.width or 1,
      }
      drawing = { id = id }
      drag = { node = 1 }
    end
    refreshOverlay()
  end,
  onPointerMove = function(e)
    if not drag or not drawing then return end
    local cel = doc():cel()
    local p = cel:path(drawing.id)
    if not p then return end
    local n = p.nodes[drag.node]
    local hx, hy = e.fx, e.fy
    n.outX, n.outY = hx, hy
    n.inX, n.inY = 2 * n.x - hx, 2 * n.y - hy
    cel:updatePath(p.id, p)
    refreshOverlay()
  end,
  onPointerUp = function() drag = nil end,
  onHover = function() end,
  onKey = function(e)
    if e.key == "Enter" or e.key == "Escape" then finishDrawing() return true end
    if e.key == "Backspace" and drawing then
      local cel = doc():cel()
      local p = cel:path(drawing.id)
      constable.history.transaction("Pen", function()
        if p and #p.nodes > 1 then
          p.nodes[#p.nodes] = nil
          cel:updatePath(p.id, p)
        elseif p then
          cel:removePath(p.id)
          drawing = nil
        end
      end)
      refreshOverlay()
      return true
    end
  end,
}

---------------------------------------------------------------- edit
local function hit(cel, x, y)
  local tol2 = tolerance() ^ 2
  local paths = cel:paths()
  if selected then
    for _, p in ipairs(paths) do
      if p.id == selected.id then
        for i, n in ipairs(p.nodes) do
          if (n.inX ~= n.x or n.inY ~= n.y) and dist2(x, y, n.inX, n.inY) <= tol2 then return { id = p.id, node = i, part = "in" } end
          if (n.outX ~= n.x or n.outY ~= n.y) and dist2(x, y, n.outX, n.outY) <= tol2 then return { id = p.id, node = i, part = "out" } end
        end
      end
    end
  end
  for k = #paths, 1, -1 do
    local p = paths[k]
    for i, n in ipairs(p.nodes) do
      if dist2(x, y, n.x, n.y) <= tol2 then return { id = p.id, node = i, part = "anchor" } end
    end
  end
  local id = cel:hitTest(x, y, tolerance())
  if id then return { id = id, part = "path" } end
  return nil
end

local editTool = {
  onActivate = function() activeTool = "pen.edit"; refreshOverlay() end,
  onDeactivate = function() selected = nil; activeTool = nil; constable.overlay.clear("paths") end,
  onPointerDown = function(e)
    local d = doc()
    if d:layer().type ~= "vector" then
      constable.app.notify("Select a vector layer to edit paths", "warning")
      return
    end
    local cel = d:cel()
    local h = hit(cel, e.fx, e.fy)
    selected = h
    if h then
      constable.history.begin("Edit path")
      drag = { hit = h, x = e.fx, y = e.fy, orig = copyPath(cel:path(h.id)) }
    end
    refreshOverlay()
  end,
  onPointerMove = function(e)
    if not drag then return end
    local cel = doc():cel()
    local p = copyPath(drag.orig)
    local h = drag.hit
    local sx, sy = constable.snap.point(e.fx, e.fy, "pen")
    local dx, dy = sx - drag.x, sy - drag.y
    if h.part == "path" then
      dx, dy = math.floor(dx + 0.5), math.floor(dy + 0.5)
      for _, n in ipairs(p.nodes) do
        n.x, n.y, n.inX, n.inY, n.outX, n.outY = n.x + dx, n.y + dy, n.inX + dx, n.inY + dy, n.outX + dx, n.outY + dy
      end
    elseif h.part == "anchor" then
      dx, dy = math.floor(dx + 0.5), math.floor(dy + 0.5)
      local n = p.nodes[h.node]
      n.x, n.y, n.inX, n.inY, n.outX, n.outY = n.x + dx, n.y + dy, n.inX + dx, n.inY + dy, n.outX + dx, n.outY + dy
    else
      local n = p.nodes[h.node]
      local other = h.part == "in" and "out" or "in"
      n[h.part .. "X"], n[h.part .. "Y"] = e.fx, e.fy
      if not e.alt then
        n[other .. "X"], n[other .. "Y"] = 2 * n.x - e.fx, 2 * n.y - e.fy
      end
    end
    cel:updatePath(p.id, p)
    refreshOverlay()
  end,
  onPointerUp = function() drag = nil end,
  onKey = function(e)
    if (e.key == "Delete" or e.key == "Backspace") and selected then
      local cel = doc():cel()
      local p = cel:path(selected.id)
      constable.history.transaction("Delete", function()
        if p and selected.node and #p.nodes > 2 then
          table.remove(p.nodes, selected.node)
          cel:updatePath(p.id, p)
        elseif p then
          cel:removePath(p.id)
        end
      end)
      selected = nil
      refreshOverlay()
      return true
    end
    if e.key == "Escape" then selected = nil; refreshOverlay() return true end
  end,
}

return {
  activate = function()
    constable.tools.register("pen", penTool)
    constable.tools.register("pen.edit", editTool)
    constable.commands.register("vector.newLayer", function()
      doc():addLayer { name = "Vector", type = "vector" }
    end)
    constable.commands.register("vector.rasterize", function()
      local d = doc()
      local i = d:activeLayerIndex()
      constable.history.transaction("Rasterize layer", function()
        for f = 1, d:frameCount() do d:cel(i, f):rasterizePaths() end
        d:updateLayer(i, { type = "pixel" })
      end)
    end)
    for _, ev in ipairs { "historyChanged", "activeChanged", "structureChanged", "documentActivated" } do
      constable.events.on(ev, function() if not drag then refreshOverlay() end end)
    end
  end,
}

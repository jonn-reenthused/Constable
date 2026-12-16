-- Quick mask: while active, every paint operation (brush, fill, filters…) is
-- diverted into a coverage mask shown as a red overlay. Painted luminance
-- becomes coverage: white reveals (selects), black covers (protects).
-- Exiting converts the mask into the document selection.
local constable = require("constable")

local active = false
local mask = nil  -- 255 = protected (unselected)
local snap = nil  -- cel snapshot; diverted pixels are restored to it

local function doc() return constable.app.activeDocument() end

local function showMask()
  constable.overlay.clear("quickmask")
  if active and mask then
    constable.overlay.set("quickmask", {
      { type = "mask", mask = mask, color = 0x66FF0000 },
    })
  end
end

local function enter()
  local d = doc()
  if not d then return end
  -- existing selection becomes coverage: selected=editable, unselected=protected
  local sel = d:selection()
  local w, h = d:width(), d:height()
  mask = constable.mask.new(w, h)
  if sel then
    for y = 0, h - 1 do
      for x = 0, w - 1 do
        mask:set(x, y, 255 - sel:get(x, y))
      end
    end
  end
  snap = d:cel():image()
  active = true
  showMask()
  constable.app.notify("Quick mask on — paint to edit the selection, Q to apply")
end

local function exit()
  local d = doc()
  active = false
  constable.overlay.clear("quickmask")
  if d and mask then
    -- mask coverage < 128 means selected (white-painted or untouched-in-sel)
    local sel = constable.mask.new(mask:width(), mask:height())
    for y = 0, mask:height() - 1 do
      for x = 0, mask:width() - 1 do
        if mask:get(x, y) < 128 then sel:set(x, y, 255) end
      end
    end
    d:setSelection(sel, "replace")
    if sel:isEmpty() then d:setSelection(nil) end
  end
  mask = nil
  snap = nil
  constable.app.notify("Quick mask applied to selection")
end

local function divert()
  if not active then return end
  local d = doc()
  if not d or not snap then return end
  local img = d:cel():image()
  local w, h = img:width(), img:height()
  local out = nil
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local c = img:get(x, y)
      if c ~= snap:get(x, y) then
        out = out or img:clone()
        local r, g, b, a = constable.color.unpack(c)
        -- coverage = painted darkness (white paint = select, black = protect)
        mask:set(x, y, math.max(0, math.min(255, 255 - ((r * 299 + g * 587 + b * 114) // 1000))))
        out:set(x, y, snap:get(x, y))
      end
    end
  end
  if out then
    d:cel():put(out, 0, 0, {})
    showMask()
  end
end

local function toggle()
  if active then exit() else enter() end
end

return {
  activate = function()
    constable.commands.register("quickmask.toggle", toggle)
    constable.events.on("pixelsChanged", divert)
    constable.events.on("activeChanged", function()
      if active then snap = doc() and doc():cel():image() or nil end
    end)
    constable.events.on("documentActivated", function()
      if active then enter() end -- rebind to the new document
    end)
  end,
  deactivate = function()
    active = false
    constable.overlay.clear("quickmask")
  end,
}

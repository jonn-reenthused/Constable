-- Timeline, playback and onion skinning.
local constable = require("constable")
local settings = constable.settings

local playing = nil   -- { timer, direction }

local defaults = { onion = false, before = 1, after = 1, opacity = 40, tint = true, mode = "loop", below = true }
local function get(k)
  local v = settings.get(k)
  if v == nil then return defaults[k] end
  return v
end

local function doc() return constable.app.activeDocument() end

local function refreshOnion()
  local d = doc()
  if not d or not get("onion") or playing then
    constable.overlay.clear("onion")
    return
  end
  local items = {}
  local cur, count = d:activeFrameIndex(), d:frameCount()
  local base = get("opacity") / 100
  local z = get("below") and "below" or "above"
  for i = 1, get("before") do
    local f = cur - i
    if f >= 1 then
      items[#items + 1] = { type = "frame", frame = f, opacity = base / i, tint = get("tint") and 0xFFFF3030 or nil, z = z }
    end
  end
  for i = 1, get("after") do
    local f = cur + i
    if f <= count then
      items[#items + 1] = { type = "frame", frame = f, opacity = base / i, tint = get("tint") and 0xFF3060FF or nil, z = z }
    end
  end
  constable.overlay.set("onion", items)
end

local function refresh()
  refreshOnion()
  constable.ui.refresh("timeline")
end

local function go(index)
  local d = doc()
  if not d then return end
  local n = d:frameCount()
  if index < 1 then index = n elseif index > n then index = 1 end
  d:setActiveFrame(index)
  refresh()
end

local function stop()
  if playing then
    constable.timer.cancel(playing.timer)
    playing = nil
    refresh()
  end
end

local function scheduleNext()
  local d = doc()
  if not d or not playing then return end
  local cur = d:activeFrameIndex()
  playing.timer = constable.timer.after(d:frame(cur).duration, function()
    if not playing then return end
    local dd = doc()
    if not dd then stop() return end
    local n, i = dd:frameCount(), dd:activeFrameIndex()
    local mode = get("mode")
    local nexti = i + playing.direction
    if nexti > n or nexti < 1 then
      if mode == "pingpong" and n > 1 then
        playing.direction = -playing.direction
        nexti = i + playing.direction
      elseif mode == "once" then
        stop()
        return
      else
        nexti = nexti > n and 1 or n
      end
    end
    dd:setActiveFrame(nexti)
    constable.ui.refresh("timeline")
    scheduleNext()
  end)
end

local function play()
  if playing then stop() return end
  local d = doc()
  if not d or d:frameCount() < 2 then return end
  playing = { direction = 1 }
  constable.overlay.clear("onion")
  scheduleNext()
  constable.ui.refresh("timeline")
end

local function edit(name, fn)
  stop()
  local d = doc()
  if not d then return end
  constable.history.transaction(name, function() fn(d) end)
  refresh()
end

local panel = {
  build = function()
    local d = doc()
    if not d then return { { type = "label", text = "No document" } } end
    local cur = d:activeFrameIndex()
    return {
      { type = "row", children = {
        { type = "button", id = "first", icon = "first_page", tooltip = "First frame" },
        { type = "button", id = "prev", icon = "chevron_left", tooltip = "Previous frame" },
        { type = "button", id = "play", icon = playing and "pause" or "play_arrow", tooltip = "Play / pause" },
        { type = "button", id = "next", icon = "chevron_right", tooltip = "Next frame" },
        { type = "button", id = "last", icon = "last_page", tooltip = "Last frame" },
        { type = "separator" },
        { type = "button", id = "add", icon = "add", tooltip = "New frame" },
        { type = "button", id = "duplicate", icon = "copy", tooltip = "Duplicate frame" },
        { type = "button", id = "delete", icon = "delete", tooltip = "Delete frame" },
        { type = "separator" },
        { type = "number", id = "duration", label = "ms", value = d:frame(cur).duration, min = 1, max = 60000, width = 70 },
        { type = "dropdown", id = "mode", value = get("mode"), options = {
          { value = "loop", label = "Loop" }, { value = "pingpong", label = "Ping-pong" }, { value = "once", label = "Once" } } },
        { type = "separator" },
        { type = "toggle", id = "onion", label = "Onion", value = get("onion") },
        { type = "number", id = "before", label = "−", value = get("before"), min = 0, max = 8, width = 44 },
        { type = "number", id = "after", label = "+", value = get("after"), min = 0, max = 8, width = 44 },
        { type = "slider", id = "opacity", value = get("opacity"), min = 5, max = 100, width = 90 },
      } },
      { type = "timeline", id = "frames" },
    }
  end,
  onAction = function(id, value)
    if id == "play" then play()
    elseif id == "next" then stop(); go(doc():activeFrameIndex() + 1)
    elseif id == "prev" then stop(); go(doc():activeFrameIndex() - 1)
    elseif id == "first" then stop(); go(1)
    elseif id == "last" then stop(); go(doc():frameCount())
    elseif id == "add" then edit("New frame", function(d) d:addFrame {} end)
    elseif id == "duplicate" then edit("Duplicate frame", function(d) d:addFrame { duplicate = true } end)
    elseif id == "delete" then edit("Delete frame", function(d) d:removeFrame() end)
    elseif id == "frames" and type(value) == "number" then stop(); go(value)
    end
  end,
  onChange = function(id, value)
    if id == "duration" then
      edit("Frame duration", function(d) d:setFrameDuration(d:activeFrameIndex(), value) end)
    elseif id == "frames" and type(value) == "table" then
      edit("Move frame", function(d) d:moveFrame(value.from, value.to) end)
    elseif id == "onion" or id == "before" or id == "after" or id == "opacity" or id == "mode" then
      settings.set(id, value)
      refresh()
    end
  end,
}

return {
  activate = function()
    constable.ui.registerPanel("timeline", panel)
    constable.commands.register("anim.play", play)
    constable.commands.register("anim.next", function() stop(); go(doc():activeFrameIndex() + 1) end)
    constable.commands.register("anim.prev", function() stop(); go(doc():activeFrameIndex() - 1) end)
    constable.commands.register("anim.first", function() stop(); go(1) end)
    constable.commands.register("anim.last", function() stop(); go(doc():frameCount()) end)
    constable.commands.register("anim.add", function() panel.onAction("add") end)
    constable.commands.register("anim.duplicate", function() panel.onAction("duplicate") end)
    constable.commands.register("anim.delete", function() panel.onAction("delete") end)
    constable.commands.register("anim.moveLeft", function()
      edit("Move frame", function(d) local i = d:activeFrameIndex(); if i > 1 then d:moveFrame(i, i - 1) end end)
    end)
    constable.commands.register("anim.moveRight", function()
      edit("Move frame", function(d) local i = d:activeFrameIndex(); if i < d:frameCount() then d:moveFrame(i, i + 1) end end)
    end)
    constable.commands.register("anim.onion", function() settings.set("onion", not get("onion")); refresh() end)
    for _, ev in ipairs { "activeChanged", "structureChanged", "documentActivated", "historyChanged" } do
      constable.events.on(ev, function() if not playing then refresh() end end)
    end
  end,
  deactivate = function() stop() end,
}

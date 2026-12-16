-- Sprite sheet export (PNG / JSON / ZIP) and import by slicing.
local constable = require("constable")

local function layout(doc, o)
  local n = doc:frameCount()
  local s = math.max(1, math.floor(o.scale or 1))
  local fw, fh = doc:width() * s, doc:height() * s
  local pad = math.max(0, math.floor(o.padding or 0))
  local cols, rows = n, 1
  if o.layout == "vertical" then cols, rows = 1, n
  elseif o.layout == "grid" then
    cols = math.floor(o.columns or 0)
    if cols <= 0 then cols = math.ceil(math.sqrt(n)) end
    rows = math.ceil(n / cols)
  end
  local cells = {}
  for i = 1, n do
    local c, r = (i - 1) % cols, (i - 1) // cols
    cells[i] = { x = pad + c * (fw + pad), y = pad + r * (fh + pad), w = fw, h = fh }
  end
  return cells, pad + cols * (fw + pad), pad + rows * (fh + pad), s
end

local function sheet(doc, o)
  local cells, w, h, s = layout(doc, o)
  local img = constable.image.new(w, h)
  for i, c in ipairs(cells) do
    local frame = doc:composite { frame = i }
    if s > 1 then frame = frame:scaled(s) end
    img:blit(frame, c.x, c.y)
  end
  return img, cells, w, h
end

local function metadata(doc, cells, w, h, imageName)
  local frames = {}
  local base = doc:name():gsub("%.[^.]+$", "")
  for i, c in ipairs(cells) do
    frames[i] = {
      filename = base .. " " .. (i - 1) .. ".png",
      frame = { x = c.x, y = c.y, w = c.w, h = c.h },
      rotated = false, trimmed = false,
      spriteSourceSize = { x = 0, y = 0, w = c.w, h = c.h },
      sourceSize = { w = c.w, h = c.h },
      duration = doc:frame(i).duration,
    }
  end
  return constable.json.encode({
    frames = frames,
    meta = { app = "Constable", version = "1.0", image = imageName, format = "RGBA8888",
      size = { w = w, h = h }, scale = "1" },
  }, true)
end

local function baseName(doc) return (doc:name():gsub("%.[^.]+$", "")) end

local function slice(bytes, name)
  local decoded, err = constable.codec.decode(bytes)
  if not decoded then error(err, 0) end
  local src = decoded.frames[1]
  constable.ui.dialog({
    title = "Import Sprite Sheet", ok = "Import",
    fields = {
      { id = "w", type = "number", label = "Frame width", min = 1, max = 4096 },
      { id = "h", type = "number", label = "Frame height", min = 1, max = 4096 },
      { id = "padding", type = "number", label = "Padding", min = 0, max = 256 },
      { id = "count", type = "number", label = "Frame count (0 = all)", min = 0, max = 10000 },
      { id = "duration", type = "number", label = "Frame duration (ms)", min = 1, max = 60000 },
    },
    values = { w = math.min(src:width(), src:height()), h = src:height(), padding = 0, count = 0, duration = 100 },
  }, function(o)
    if not o then return end
    local cols = math.max(1, (src:width() - o.padding) // (o.w + o.padding))
    local rows = math.max(1, (src:height() - o.padding) // (o.h + o.padding))
    local total = cols * rows
    if o.count > 0 then total = math.min(total, o.count) end
    local doc = constable.documents.create { width = o.w, height = o.h, name = name }
    for i = 1, total do
      local c, r = (i - 1) % cols, (i - 1) // cols
      if i > 1 then doc:addFrame { index = i } end
      doc:cel(1, i):put(src:crop(o.padding + c * (o.w + o.padding), o.padding + r * (o.h + o.padding), o.w, o.h), 0, 0)
      doc:setFrameDuration(i, o.duration)
    end
    doc:setActiveFrame(1)
    constable.app.open(doc)
  end)
end

return {
  slice = slice,
  activate = function()
    constable.formats.registerExporter("spritesheet.png", function(doc, o)
      local img = sheet(doc, o)
      return constable.codec.encode(img, "png")
    end)
    constable.formats.registerExporter("spritesheet.json", function(doc, o)
      local cells, w, h = layout(doc, o)
      return metadata(doc, cells, w, h, baseName(doc) .. ".png")
    end)
    constable.formats.registerExporter("spritesheet.zip", function(doc, o)
      local img, cells, w, h = sheet(doc, o)
      local base = baseName(doc)
      return constable.io.zip {
        [base .. ".png"] = constable.codec.encode(img, "png"),
        [base .. ".json"] = metadata(doc, cells, w, h, base .. ".png"),
      }
    end)
    constable.commands.register("spritesheet.import", function()
      constable.ui.openFile({ "png", "gif", "bmp", "webp", "tga" }, function(bytes, name)
        if bytes then slice(bytes, name) end
      end)
    end)
  end,
}

-- Standard raster formats via the host codec (package:image).
local constable = require("constable")

local function extension(name)
  return (name:match("%.([^.]+)$") or ""):lower()
end

local function import(bytes, filename)
  local ext = extension(filename)
  if ext == "apng" then ext = "png" end
  if ext == "pbm" or ext == "pgm" or ext == "ppm" then ext = "pnm" end
  local decoded, err = constable.codec.decode(bytes, ext)
  if not decoded then error(err or "could not decode image", 0) end
  local doc = constable.documents.create {
    width = decoded.width, height = decoded.height,
    name = filename:match("([^/\\]+)$") or filename,
  }
  for i, frame in ipairs(decoded.frames) do
    if i > 1 then doc:addFrame { index = i } end
    doc:cel(1, i):put(frame, 0, 0)
    doc:setFrameDuration(i, decoded.durations[i] or 100)
  end
  doc:setActiveFrame(1)
  return doc
end

local function frames(doc, which)
  local list, durations = {}, {}
  local first, last = doc:activeFrameIndex(), doc:activeFrameIndex()
  if which == "all" then first, last = 1, doc:frameCount() end
  for i = first, last do
    list[#list + 1] = doc:composite { frame = i }
    durations[#durations + 1] = doc:frame(i).duration
  end
  return list, durations
end

local function exporter(format)
  return function(doc, options)
    local images, durations = frames(doc, options.frames or "current")
    local scale = math.max(1, math.floor(options.scale or 1))
    for i, img in ipairs(images) do
      if format == "jpeg" then
        local bg = constable.image.new(img:width(), img:height(), options.background or 0xFFFFFFFF)
        bg:draw(img, 0, 0)
        img = bg
      end
      if scale > 1 then img = img:scaled(scale) end
      images[i] = img
    end
    return constable.codec.encode(images, format == "jpeg" and "jpg" or format, {
      durations = durations,
      quality = options.quality or 92,
      loop = options.loop or 0,
    })
  end
end

return {
  activate = function()
    for _, id in ipairs { "png", "gif", "bmp", "jpeg", "webp", "tga", "ico", "tiff", "psd", "pnm" } do
      constable.formats.registerImporter("import." .. id, import)
    end
    for _, id in ipairs { "png", "gif", "bmp", "jpeg", "webp", "tga", "ico", "tiff" } do
      constable.formats.registerExporter("export." .. id, exporter(id))
    end
  end,
}

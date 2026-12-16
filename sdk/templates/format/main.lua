-- Format: 'RAW1' + u16 width + u16 height + u16 frame count,
-- then w*h*4 RGBA bytes per frame.
local constable = require("constable")
local image, io = constable.image, constable.io

local function import(bytes, filename)
  local r = io.reader(bytes, "big")
  if r:string(4) ~= "RAW1" then error("not a RAW file", 0) end
  local w, h, n = r:u16(), r:u16(), r:u16()
  local doc = constable.documents.create {
    width = w, height = h,
    name = filename:match("([^/\\]+)$") or filename,
  }
  for f = 1, math.max(1, n) do
    if f > 1 then doc:addFrame {} end
    doc:cel(1, f):put(image.fromRgba(w, h, r:bytes(w * h * 4)))
  end
  doc:setActiveFrame(1)
  return doc
end

local function export(doc, options)
  local frames = options.allFrames and doc:frameCount() or 1
  local w = io.writer("big")
  w:string("RAW1")
  w:u16(doc:width())
  w:u16(doc:height())
  w:u16(frames)
  for f = 1, frames do
    w:bytes(doc:composite { frame = f }:rgba())
  end
  return w:data()
end

return {
  activate = function()
    constable.formats.registerImporter("raw", import)
    constable.formats.registerExporter("raw", export)
  end,
}

-- Aseprite (.ase/.aseprite) reader and writer.
-- Spec: https://github.com/aseprite/aseprite/blob/main/docs/ase-file-specs.md
local constable = require("constable")
local io_, image = constable.io, constable.image

local HEADER_MAGIC, FRAME_MAGIC = 0xA5E0, 0xF1FA
local CHUNK_OLD_PALETTE, CHUNK_LAYER, CHUNK_CEL, CHUNK_PALETTE = 0x0004, 0x2004, 0x2005, 0x2019

local function readString(r)
  local n = r:u16()
  return r:string(n)
end

local function rgbaImage(w, h, depth, data, palette, transparentIndex)
  if depth == 32 then return image.fromRgba(w, h, data) end
  local out = {}
  local r = io_.reader(data)
  for i = 1, w * h do
    if depth == 16 then
      local v, a = r:u8(), r:u8()
      out[i] = string.char(v, v, v, a)
    else
      local idx = r:u8()
      local c = palette[idx]
      if idx == transparentIndex or not c then
        out[i] = "\0\0\0\0"
      else
        out[i] = string.char((c >> 16) & 255, (c >> 8) & 255, c & 255, (c >> 24) & 255)
      end
    end
  end
  return image.fromRgba(w, h, table.concat(out))
end

local function import(bytes, filename)
  local r = io_.reader(bytes)
  r:u32()
  if r:u16() ~= HEADER_MAGIC then error("not an Aseprite file", 0) end
  local frameCount, width, height, depth = r:u16(), r:u16(), r:u16(), r:u16()
  r:u32(); r:u16(); r:u32(); r:u32()
  local transparentIndex = r:u8()
  r:skip(3)
  r:u16()
  r:seek(128)
  if depth ~= 32 and depth ~= 16 and depth ~= 8 then error("unsupported colour depth " .. depth, 0) end

  local doc = constable.documents.create {
    width = width, height = height, name = filename:match("([^/\\]+)$") or filename,
  }
  local palette = {}
  local layers = {}     -- file layer index (0-based) -> { docIndex=?, opacity=? }
  local layerCount = 0
  local docLayers = 0
  local cels = {}       -- [layer][frame] = { img, x, y }

  for f = 1, frameCount do
    local frameStart = r:pos()
    local frameBytes = r:u32()
    if r:u16() ~= FRAME_MAGIC then error("corrupt frame " .. f, 0) end
    local oldChunks, duration = r:u16(), r:u16()
    r:skip(2)
    local chunks = r:u32()
    if chunks == 0 then chunks = oldChunks end
    if f > 1 then doc:addFrame { index = f } end
    doc:setFrameDuration(f, math.max(1, duration))

    for _ = 1, chunks do
      local chunkStart = r:pos()
      local size, ctype = r:u32(), r:u16()
      local chunkEnd = chunkStart + size
      if ctype == CHUNK_LAYER then
        local flags, ltype = r:u16(), r:u16()
        r:u16(); r:u16(); r:u16(); r:u16()
        local opacity = r:u8()
        r:skip(3)
        local name = readString(r)
        local info = { opacity = opacity }
        if ltype == 0 then
          docLayers = docLayers + 1
          info.docIndex = docLayers
          local props = { name = name, visible = flags & 1 ~= 0, locked = flags & 2 == 0, opacity = opacity }
          if docLayers > 1 then doc:addLayer { name = name, index = docLayers } end
          doc:updateLayer(docLayers, props)
        end
        layers[layerCount] = info
        layerCount = layerCount + 1
      elseif ctype == CHUNK_CEL then
        local li, x, y = r:u16(), r:i16(), r:i16()
        local opacity, celType = r:u8(), r:u16()
        r:i16()
        r:skip(5)
        local info = layers[li]
        local img
        if celType == 0 or celType == 2 then
          local w, h = r:u16(), r:u16()
          local data = r:bytes(chunkEnd - r:pos())
          if celType == 2 then data = io_.inflate(data) end
          img = rgbaImage(w, h, depth, data, palette, depth == 8 and transparentIndex or -1)
        elseif celType == 1 then
          local src = cels[li] and cels[li][r:u16() + 1]
          if src then img, x, y = src.img, src.x, src.y end
        end
        if img and info and info.docIndex then
          if opacity < 255 then
            local faded = image.new(img:width(), img:height())
            faded:draw(img, 0, 0, opacity / 255)
            img = faded
          end
          cels[li] = cels[li] or {}
          cels[li][f] = { img = img, x = x, y = y }
          doc:cel(info.docIndex, f):put(img, x, y)
        end
      elseif ctype == CHUNK_PALETTE then
        r:u32()
        local first, last = r:u32(), r:u32()
        r:skip(8)
        for i = first, last do
          local flags = r:u16()
          local cr, cg, cb, ca = r:u8(), r:u8(), r:u8(), r:u8()
          palette[i] = constable.color.rgba(cr, cg, cb, ca)
          if flags & 1 ~= 0 then readString(r) end
        end
      elseif ctype == CHUNK_OLD_PALETTE and next(palette) == nil then
        local packets, idx = r:u16(), 0
        for _ = 1, packets do
          idx = idx + r:u8()
          local n = r:u8()
          if n == 0 then n = 256 end
          for _ = 1, n do
            palette[idx] = constable.color.rgba(r:u8(), r:u8(), r:u8(), 255)
            idx = idx + 1
          end
        end
      end
      r:seek(chunkEnd)
    end
    r:seek(frameStart + frameBytes)
  end

  local colors = {}
  for i = 0, 255 do if palette[i] then colors[#colors + 1] = palette[i] end end
  if #colors > 0 then doc:setPalette(colors) end
  doc:setActiveFrame(1)
  doc:setActiveLayer(1)
  return doc
end

---------------------------------------------------------------- export
local function str(w, s)
  local tmp = io_.writer()
  tmp:string(s)
  w:u16(tmp:size())
  w:bytes(tmp:data())
end

local function chunk(ctype, body)
  local w = io_.writer()
  w:u32(#body + 6)
  w:u16(ctype)
  w:bytes(body)
  return w:data()
end

local function layerChunk(layer)
  local w = io_.writer()
  local flags = (layer.visible and 1 or 0) | (layer.locked and 0 or 2)
  w:u16(flags); w:u16(0); w:u16(0); w:u16(0); w:u16(0); w:u16(0)
  w:u8(layer.type == "vector" and 255 or layer.opacity)
  w:zeros(3)
  str(w, layer.name)
  return chunk(CHUNK_LAYER, w:data())
end

local function paletteChunk(colors)
  local w = io_.writer()
  local n = math.min(#colors, 256)
  w:u32(n); w:u32(0); w:u32(math.max(0, n - 1)); w:zeros(8)
  for i = 1, n do
    local c = colors[i]
    w:u16(0)
    w:u8((c >> 16) & 255); w:u8((c >> 8) & 255); w:u8(c & 255); w:u8((c >> 24) & 255)
  end
  return chunk(CHUNK_PALETTE, w:data())
end

local function celChunk(layerIndex, x, y, img)
  local w = io_.writer()
  w:u16(layerIndex); w:i16(x); w:i16(y); w:u8(255); w:u16(2); w:i16(0); w:zeros(5)
  w:u16(img:width()); w:u16(img:height())
  w:bytes(io_.deflate(img:rgba()))
  return chunk(CHUNK_CEL, w:data())
end

local function export(doc)
  local layers = doc:layers()
  local frames = {}
  for f = 1, doc:frameCount() do
    local chunks = {}
    if f == 1 then
      chunks[#chunks + 1] = paletteChunk(doc:palette())
      for _, l in ipairs(layers) do chunks[#chunks + 1] = layerChunk(l) end
    end
    for li, l in ipairs(layers) do
      local img
      if l.type == "vector" then
        img = doc:composite { frame = f, layers = { li }, includeHidden = true }
      else
        img = doc:cel(li, f):image()
      end
      local x, y, w, h = img:bounds()
      if x then chunks[#chunks + 1] = celChunk(li - 1, x, y, img:crop(x, y, w, h)) end
    end
    local body = table.concat(chunks)
    local fw = io_.writer()
    fw:u32(#body + 16); fw:u16(FRAME_MAGIC); fw:u16(math.min(#chunks, 0xFFFF))
    fw:u16(doc:frame(f).duration); fw:zeros(2); fw:u32(#chunks)
    frames[#frames + 1] = fw:data() .. body
  end
  local data = table.concat(frames)
  local h = io_.writer()
  h:u32(#data + 128); h:u16(HEADER_MAGIC); h:u16(doc:frameCount())
  h:u16(doc:width()); h:u16(doc:height()); h:u16(32); h:u32(1); h:u16(100)
  h:u32(0); h:u32(0); h:u8(0); h:zeros(3); h:u16(math.min(#doc:palette(), 256))
  h:u8(1); h:u8(1); h:i16(0); h:i16(0); h:u16(16); h:u16(16)
  h:zeros(84)
  return h:data() .. data
end

return {
  activate = function()
    constable.formats.registerImporter("import.aseprite", import)
    constable.formats.registerExporter("export.aseprite", export)
  end,
}

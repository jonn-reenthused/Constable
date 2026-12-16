-- Named palettes stored as real .ase/.aseprite files: a 32-bpp sprite with
-- one layer, a PAL chunk carrying the colours (with per-colour names), and a
-- cel rendering the palette as a swatch grid so the file previews as an image.
local constable = require("constable")
local color, io_, image = constable.color, constable.io, constable.image

local HEADER_MAGIC, FRAME_MAGIC = 0xA5E0, 0xF1FA
local CHUNK_LAYER, CHUNK_CEL, CHUNK_PALETTE, CHUNK_OLD_PALETTE = 0x2004, 0x2005, 0x2019, 0x0004

local M = {}

local function readString(r)
  return r:string(r:u16())
end

-- Parses the palette of an .ase/.aseprite file.
-- Returns { colors = {color,…}, names = {index→name}? } or nil, err.
function M.read(bytes)
  if #bytes < 128 then return nil, "file too small" end
  local r = io_.reader(bytes)
  r:u32()
  if r:u16() ~= HEADER_MAGIC then return nil, "not an aseprite file" end
  local frames = r:u16()
  r:seek(128)
  local palette, names
  for _ = 1, frames do
    local frameStart = r:pos()
    if r:remaining() < 16 then break end
    local frameBytes = r:u32()
    if r:u16() ~= FRAME_MAGIC then return nil, "corrupt frame" end
    local oldChunks = r:u16()
    r:u16(); r:skip(2)
    local chunks = r:u32()
    if chunks == 0 then chunks = oldChunks end
    for _ = 1, chunks do
      local chunkStart = r:pos()
      local size, ctype = r:u32(), r:u16()
      local chunkEnd = chunkStart + size
      if ctype == CHUNK_PALETTE then
        palette, names = {}, {}
        r:u32()
        local first, last = r:u32(), r:u32()
        r:skip(8)
        for i = first, last do
          local flags = r:u16()
          palette[i] = color.rgba(r:u8(), r:u8(), r:u8(), r:u8())
          if flags & 1 ~= 0 then names[i + 1] = readString(r) end
        end
      elseif ctype == CHUNK_OLD_PALETTE and palette == nil then
        palette = {}
        local packets, idx = r:u16(), 0
        for _ = 1, packets do
          idx = idx + r:u8()
          local n = r:u8()
          if n == 0 then n = 256 end
          for _ = 1, n do
            palette[idx] = color.rgba(r:u8(), r:u8(), r:u8(), 255)
            idx = idx + 1
          end
        end
      end
      r:seek(chunkEnd)
    end
    r:seek(frameStart + frameBytes)
  end
  if palette == nil then return nil, "no palette in file" end
  local colors = {}
  for i = 0, 255 do
    if palette[i] then colors[#colors + 1] = palette[i] end
  end
  if #colors == 0 then return nil, "empty palette" end
  return { colors = colors, names = names }
end

local function chunk(ctype, body)
  local w = io_.writer()
  w:u32(#body + 6)
  w:u16(ctype)
  w:bytes(body)
  return w:data()
end

local function str(w, s)
  local t = io_.writer()
  t:string(s)
  w:u16(t:size())
  w:bytes(t:data())
end

-- Serialises a palette as a standalone .ase file.
-- colors: {color,…}; name: palette name (stored on the layer); names: optional
-- {index→name} written as PAL entry names.
function M.write(colors, name, names)
  local n = math.min(#colors, 256)
  if n == 0 then error("cannot write an empty palette", 0) end
  name = name or "Palette"

  -- Swatch grid cel: up to 8 columns of 16px squares.
  local sw = 16
  local cols = math.max(1, math.min(8, n))
  local rows = math.max(1, math.ceil(n / cols))
  local w, h = cols * sw, rows * sw
  local img = image.new(w, h)
  for i = 1, n do
    img:blit(image.new(sw, sw, colors[i]), ((i - 1) % cols) * sw, ((i - 1) // cols) * sw)
  end

  local lw = io_.writer()
  lw:u16(3); lw:u16(0); lw:u16(0); lw:u16(0); lw:u16(0); lw:u16(0)
  lw:u8(255); lw:zeros(3)
  str(lw, name)
  local layerChunk = chunk(CHUNK_LAYER, lw:data())

  local pw = io_.writer()
  pw:u32(n); pw:u32(0); pw:u32(n - 1); pw:zeros(8)
  for i = 1, n do
    local c = colors[i]
    local nm = names and names[i]
    pw:u16(nm and 1 or 0)
    pw:u8((c >> 16) & 255); pw:u8((c >> 8) & 255); pw:u8(c & 255); pw:u8((c >> 24) & 255)
    if nm then str(pw, nm) end
  end
  local paletteChunk = chunk(CHUNK_PALETTE, pw:data())

  local cw = io_.writer()
  cw:u16(0); cw:i16(0); cw:i16(0); cw:u8(255); cw:u16(2); cw:i16(0); cw:zeros(5)
  cw:u16(w); cw:u16(h)
  cw:bytes(io_.deflate(img:rgba()))
  local celChunk = chunk(CHUNK_CEL, cw:data())

  local body = layerChunk .. paletteChunk .. celChunk
  local fw = io_.writer()
  fw:u32(#body + 16); fw:u16(FRAME_MAGIC); fw:u16(3); fw:u16(100); fw:zeros(2); fw:u32(3)
  local frame = fw:data() .. body

  local hd = io_.writer()
  hd:u32(#frame + 128); hd:u16(HEADER_MAGIC); hd:u16(1)
  hd:u16(w); hd:u16(h); hd:u16(32); hd:u32(1); hd:u16(100)
  hd:u32(0); hd:u32(0); hd:u8(0); hd:zeros(3); hd:u16(n)
  hd:u8(1); hd:u8(1); hd:i16(0); hd:i16(0); hd:u16(16); hd:u16(16)
  hd:zeros(84)
  return hd:data() .. frame
end

return M

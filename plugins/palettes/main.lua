-- Palette file formats and presets.
local constable = require("constable")
local color, io_, settings = constable.color, constable.io, constable.settings
local ase = require("ase")

local presets = {
  { id = "pico8", name = "PICO-8", hex = "000000 1D2B53 7E2553 008751 AB5236 5F574F C2C3C7 FFF1E8 FF004D FFA300 FFEC27 00E436 29ADFF 83769C FF77A8 FFCCAA" },
  { id = "db16", name = "DawnBringer 16", hex = "140C1C 442434 30346D 4E4A4E 854C30 346524 D04648 757161 597DCE D27D2C 8595A1 6DAA2C D2AA99 6DC2CA DAD45E DEEED6" },
  { id = "db32", name = "DawnBringer 32", hex = "000000 222034 45283C 663931 8F563B DF7126 D9A066 EEC39A FBF236 99E550 6ABE30 37946E 4B692F 524B24 323C39 3F3F74 306082 5B6EE1 639BFF 5FCDE4 CBDBFC FFFFFF 9BADB7 847E87 696A6A 595652 76428A AC3232 D95763 D77BBA 8F974A 8A6F30" },
  { id = "sweetie16", name = "Sweetie 16", hex = "1A1C2C 5D275D B13E53 EF7D57 FFCD75 A7F070 38B764 257179 29366F 3B5DC9 41A6F6 73EFF7 F4F4F4 94B0C2 566C86 333C57" },
  { id = "gameboy", name = "Game Boy", hex = "0F380F 306230 8BAC0F 9BBC0F" },
  { id = "cga", name = "CGA 16", hex = "000000 0000AA 00AA00 00AAAA AA0000 AA00AA AA5500 AAAAAA 555555 5555FF 55FF55 55FFFF FF5555 FF55FF FFFF55 FFFFFF" },
}

local function fromHexList(s)
  local out = {}
  for h in s:gmatch("%x%x%x%x%x%x%x?%x?") do
    local c = color.parse(h)
    if c then out[#out + 1] = c end
  end
  return out
end

local function lines(s)
  local out = {}
  for line in (s .. "\n"):gmatch("([^\r\n]*)\r?\n") do out[#out + 1] = line end
  return out
end

local parsers = {}

function parsers.gpl(s)
  local out = {}
  for _, line in ipairs(lines(s)) do
    local r, g, b = line:match("^%s*(%d+)%s+(%d+)%s+(%d+)")
    if r then out[#out + 1] = color.rgba(tonumber(r), tonumber(g), tonumber(b)) end
  end
  return out
end

function parsers.pal(s)
  if s:sub(1, 4) == "RIFF" then
    local r = io_.reader(s)
    r:seek(20)
    r:u16()
    local n = r:u16()
    local out = {}
    for i = 1, n do
      local cr, cg, cb = r:u8(), r:u8(), r:u8()
      r:u8()
      out[i] = color.rgba(cr, cg, cb)
    end
    return out
  end
  local out = {}
  for i, line in ipairs(lines(s)) do
    if i > 3 then
      local r, g, b = line:match("^%s*(%d+)%s+(%d+)%s+(%d+)")
      if r then out[#out + 1] = color.rgba(tonumber(r), tonumber(g), tonumber(b)) end
    end
  end
  return out
end

function parsers.hex(s) return fromHexList(s) end
parsers.txt = parsers.hex

function parsers.ase(s)
  local p, err = ase.read(s)
  if not p then error(err, 0) end
  return p.colors
end
parsers.aseprite = parsers.ase

function parsers.act(s)
  local r = io_.reader(s, "big")
  local n = 256
  if #s >= 772 then r:seek(768); n = r:u16() * 1; r:seek(0) end
  if n == 0 or n > 256 then n = 256 end
  local out = {}
  for i = 1, math.min(n, #s // 3) do out[i] = color.rgba(r:u8(), r:u8(), r:u8()) end
  return out
end

local function fromImage(bytes, ext)
  local decoded, err = constable.codec.decode(bytes, ext)
  if not decoded then error(err, 0) end
  local colors = decoded.frames[1]:colors()
  if #colors > 256 then error("image has more than 256 colours", 0) end
  return colors
end

local writers = {}

function writers.gpl(colors, name)
  local out = { "GIMP Palette", "Name: " .. name, "Columns: 8", "#" }
  for _, c in ipairs(colors) do
    local r, g, b = color.unpack(c)
    out[#out + 1] = string.format("%3d %3d %3d\t%s", r, g, b, color.hex(c):sub(4))
  end
  return table.concat(out, "\n") .. "\n"
end

function writers.hex(colors)
  local out = {}
  for _, c in ipairs(colors) do out[#out + 1] = color.hex(c):sub(4):lower() end
  return table.concat(out, "\n") .. "\n"
end

function writers.pal(colors)
  local out = { "JASC-PAL", "0100", tostring(#colors) }
  for _, c in ipairs(colors) do
    local r, g, b = color.unpack(c)
    out[#out + 1] = r .. " " .. g .. " " .. b
  end
  return table.concat(out, "\r\n") .. "\r\n"
end

function writers.act(colors)
  local w = io_.writer("big")
  for i = 1, 256 do
    local c = colors[i] or 0
    local r, g, b = color.unpack(c)
    w:u8(r); w:u8(g); w:u8(b)
  end
  w:u16(math.min(#colors, 256)); w:u16(0xFFFF)
  return w:data()
end

function writers.ase(colors, name, names) return ase.write(colors, name, names) end
writers.aseprite = writers.ase

local function setPalette(colors)
  local d = constable.app.activeDocument()
  if not d then return end
  if #colors == 0 then constable.app.notify("No colours found", "warning") return end
  d:setPalette(colors)
  constable.app.notify("Palette set (" .. #colors .. " colours)")
end

local function hue(c)
  local r, g, b = color.unpack(c)
  r, g, b = r / 255, g / 255, b / 255
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local d = mx - mn
  if d == 0 then return -1, mx end
  local h
  if mx == r then h = ((g - b) / d) % 6 elseif mx == g then h = (b - r) / d + 2 else h = (r - g) / d + 4 end
  return h, mx
end

----------------------------------------------------------------- library
-- Named palettes persist in plugin settings: { {name, colors, names?}, … }

local function library() return settings.get("library") or {} end
local function saveLibrary(lib) settings.set("library", lib) end

local function findPalette(lib, name)
  for i, p in ipairs(lib) do if p.name == name then return i, p end end
end

local function uniqueName(lib, base)
  if base == "" then base = "Palette" end
  local n, i = base, 2
  while findPalette(lib, n) do n = base .. " " .. i; i = i + 1 end
  return n
end

local function paletteList()
  local out = {}
  local d = constable.app.activeDocument()
  if d then
    out[#out + 1] = { key = "__doc__", name = "Document", colors = d:palette(), doc = true,
    exportName = (d:name():gsub("%.[^.]+$", "")) }
  end
  for _, p in ipairs(library()) do
    out[#out + 1] = { key = p.name, name = p.name, colors = p.colors, names = p.names }
  end
  for _, p in ipairs(presets) do
    out[#out + 1] = { key = "preset:" .. p.id, name = p.name, colors = fromHexList(p.hex), builtin = true }
  end
  return out
end

local selected = "__doc__"
local lastPick = nil -- index of the last clicked swatch in the document palette

local function current(list)
  for _, p in ipairs(list) do if p.key == selected then return p end end
  return list[1]
end

local function basename(path)
  local b = (path:match("([^/\\]+)$") or path):gsub("%.[^.]+$", "")
  return b
end

local function build()
  local list = paletteList()
  local cur = current(list)
  selected = cur and cur.key
  local options = {}
  for _, p in ipairs(list) do
    options[#options + 1] = { value = p.key, label = p.builtin and (p.name .. " (built-in)") or p.name }
  end
  local fields = {
    { type = "row", children = {
      { type = "color", id = "primary", label = "Primary", value = constable.app.primaryColor() },
      { type = "color", id = "secondary", label = "Secondary", value = constable.app.secondaryColor() },
      { type = "button", id = "swap", label = "Swap", tooltip = "Swap colours" },
    } },
    { type = "label", text = color.hex(constable.app.primaryColor()) },
    { type = "separator" },
    { type = "dropdown", id = "palette", label = "Palette", value = selected, options = options },
  }
  if cur then
    fields[#fields + 1] = { type = "swatches", id = "colors", colors = cur.colors,
      selected = constable.app.primaryColor() }
    fields[#fields + 1] = { type = "label", text = #cur.colors .. " colours" }
    if cur.doc then
      fields[#fields + 1] = { type = "row", children = {
        { type = "button", id = "addswatch", label = "Add", tooltip = "Add the primary colour" },
        { type = "button", id = "editswatch", label = "Edit…", tooltip = "Edit the last clicked colour" },
        { type = "button", id = "removeswatch", label = "Remove", tooltip = "Remove the last clicked colour" },
      } }
      fields[#fields + 1] = { type = "row", children = {
        { type = "button", id = "save", label = "Save as…" },
      } }
    else
      fields[#fields + 1] = { type = "row", children = {
        { type = "button", id = "apply", label = "Apply" },
        { type = "button", id = "save", label = "Save as…" },
      } }
      if not cur.builtin then
        fields[#fields + 1] = { type = "row", children = {
          { type = "button", id = "rename", label = "Rename…" },
          { type = "button", id = "update", label = "Update" },
          { type = "button", id = "delete", label = "Delete" },
        } }
      end
    end
  end
  fields[#fields + 1] = { type = "row", children = {
    { type = "button", id = "import", label = "Import…" },
    { type = "button", id = "export", label = "Export…" },
  } }
  return fields
end

local function nameDialog(title, ok, initial, fn)
  constable.ui.dialog({
    title = title, ok = ok,
    fields = { { id = "name", type = "text", label = "Name" } },
    values = { name = initial or "" },
  }, function(result)
    if result and result.name and result.name ~= "" then fn(result.name) end
  end)
end

local function exportPalette(cur)
  constable.ui.dialog({
    title = "Export Palette", ok = "Save",
    fields = { { id = "format", type = "dropdown", label = "Format", options = {
      { value = "ase", label = "Aseprite palette (.ase)" },
      { value = "gpl", label = "GIMP palette (.gpl)" },
      { value = "pal", label = "JASC palette (.pal)" },
      { value = "hex", label = "Hex list (.hex)" },
      { value = "act", label = "Adobe colour table (.act)" } } } },
    values = { format = "ase" },
  }, function(result)
    if not result then return end
    constable.ui.saveFile(writers[result.format](cur.colors, cur.name, cur.names), cur.name .. "." .. result.format)
  end)
end

local function importPalette()
  constable.ui.openFile({ "ase", "aseprite", "gpl", "pal", "hex", "txt", "act", "png", "gif", "bmp" },
    function(bytes, filename)
      if not bytes then return end
      local ext = (filename:match("%.([^.]+)$") or ""):lower()
      local colors, names
      if ext == "ase" or ext == "aseprite" then
        local p, err = ase.read(bytes)
        if not p then constable.app.notify(err, "error") return end
        colors, names = p.colors, p.names
      else
        local ok, res = pcall(function()
          local p = parsers[ext]
          return p and p(bytes) or fromImage(bytes, ext)
        end)
        if not ok then constable.app.notify(res, "error") return end
        colors = res
      end
      if not colors or #colors == 0 then constable.app.notify("No colours found", "warning") return end
      local lib = library()
      local name = uniqueName(lib, basename(filename))
      lib[#lib + 1] = { name = name, colors = colors, names = names }
      saveLibrary(lib)
      selected = name
      constable.app.notify('Imported palette "' .. name .. '"')
    end)
end

-- Replaces the colour at index i in the document palette.
local function editSwatch(i, c)
  local d = constable.app.activeDocument()
  if not d then return end
  local pal = d:palette()
  if pal[i] == nil then return end
  pal[i] = c
  d:setPalette(pal)
end

local panel = {
  build = build,
  onChange = function(id, value)
    if id == "palette" then
      selected = value
    elseif id == "primary" then
      constable.app.setPrimaryColor(value)
    elseif id == "secondary" then
      constable.app.setSecondaryColor(value)
    end
  end,
  onAction = function(id, value)
    local list = paletteList()
    local cur = current(list)
    if id == "colors" and type(value) == "table" then
      if value.secondary then
        constable.app.setSecondaryColor(value.color)
      else
        constable.app.setPrimaryColor(value.color)
      end
      if cur and cur.doc then lastPick = value.index end
      return
    end
    if id == "swap" then constable.app.swapColors() return end
    if id == "import" then importPalette() return end
    if not cur then return end
    if id == "save" then
      local d = constable.app.activeDocument()
      if not d then return end
      nameDialog("Save Palette", "Save", d:name():gsub("%.[^.]+$", ""), function(name)
        local lib = library()
        local entry = { name = uniqueName(lib, name), colors = d:palette() }
        lib[#lib + 1] = entry
        saveLibrary(lib)
        selected = entry.name
      end)
      return
    end
    if id == "export" then
      exportPalette({ name = cur.exportName or cur.name, colors = cur.colors, names = cur.names })
      return
    end
    if cur.doc then
      -- Document palette editing (the merged colour panel).
      local d = constable.app.activeDocument()
      if not d then return end
      if id == "addswatch" then
        local pal = d:palette()
        local c = constable.app.primaryColor()
        for _, p in ipairs(pal) do if p == c then return end end
        pal[#pal + 1] = c
        d:setPalette(pal)
      elseif id == "removeswatch" and lastPick then
        local pal = d:palette()
        if pal[lastPick] ~= nil then table.remove(pal, lastPick) d:setPalette(pal) end
      elseif id == "editswatch" and lastPick then
        local pal = d:palette()
        if pal[lastPick] == nil then return end
        constable.ui.dialog({
          title = "Edit Colour", ok = "Apply",
          fields = { { id = "c", type = "color", label = "Colour" } },
          values = { c = pal[lastPick] },
        }, function(result)
          if result then editSwatch(lastPick, result.c) end
        end)
      end
      return
    end
    if id == "apply" then
      setPalette(cur.colors)
    elseif id == "rename" and not cur.builtin then
      nameDialog("Rename Palette", "Rename", cur.name, function(name)
        local lib = library()
        local _, p = findPalette(lib, cur.name)
        if p then
          p.name = name == cur.name and name or uniqueName(lib, name)
          saveLibrary(lib)
          selected = p.name
        end
      end)
    elseif id == "update" and not cur.builtin then
      local d = constable.app.activeDocument()
      if not d then return end
      local lib = library()
      local _, p = findPalette(lib, cur.name)
      if p then
        local colors = d:palette()
        if #colors ~= #p.colors then p.names = nil end
        p.colors = colors
        saveLibrary(lib)
      end
    elseif id == "delete" and not cur.builtin then
      local lib = library()
      local i = findPalette(lib, cur.name)
      if i then
        table.remove(lib, i)
        saveLibrary(lib)
      end
    end
  end,
}

return {
  parse = function(bytes, ext)
    if ext == "ase" or ext == "aseprite" then
      local p = ase.read(bytes)
      return p and p.colors
    end
    local p = parsers[ext]
    if p then return p(bytes) end
    return fromImage(bytes, ext)
  end,
  write = function(colors, ext, name) return writers[ext](colors, name or "Palette") end,
  activate = function()
    constable.commands.register("palette.load", function()
      constable.ui.openFile({ "ase", "aseprite", "gpl", "pal", "hex", "txt", "act", "png", "gif", "bmp" }, function(bytes, name)
        if not bytes then return end
        local ext = (name:match("%.([^.]+)$") or ""):lower()
        local p = parsers[ext]
        setPalette(p and p(bytes) or fromImage(bytes, ext))
      end)
    end)
    constable.commands.register("palette.save", function()
      local d = constable.app.activeDocument()
      if not d then return end
      constable.ui.dialog({
        title = "Save Palette", ok = "Save",
        fields = { { id = "format", type = "dropdown", label = "Format", options = {
          { value = "ase", label = "Aseprite palette (.ase)" },
          { value = "gpl", label = "GIMP palette (.gpl)" }, { value = "pal", label = "JASC palette (.pal)" },
          { value = "hex", label = "Hex list (.hex)" }, { value = "act", label = "Adobe colour table (.act)" } } } },
        values = { format = "ase" },
      }, function(result)
        if not result then return end
        local base = d:name():gsub("%.[^.]+$", "")
        constable.ui.saveFile(writers[result.format](d:palette(), base), base .. "." .. result.format)
      end)
    end)
    constable.commands.register("palette.preset", function()
      local options = {}
      for _, p in ipairs(presets) do options[#options + 1] = { value = p.id, label = p.name } end
      constable.ui.dialog({
        title = "Palette Presets", ok = "Apply",
        fields = { { id = "preset", type = "dropdown", label = "Preset", options = options } },
        values = { preset = "pico8" },
      }, function(result)
        if not result then return end
        for _, p in ipairs(presets) do
          if p.id == result.preset then setPalette(fromHexList(p.hex)) end
        end
      end)
    end)
    constable.commands.register("palette.fromImage", function()
      local d = constable.app.activeDocument()
      if not d then return end
      local colors = d:composite():colors()
      if #colors > 256 then
        constable.app.notify("Image has more than 256 colours; using the first 256", "warning")
        for i = #colors, 257, -1 do colors[i] = nil end
      end
      setPalette(colors)
    end)
    constable.ui.registerPanel("palettes", panel)
    for _, ev in ipairs({ "activeChanged", "documentActivated" }) do
      constable.events.on(ev, function() constable.ui.refresh("palettes") end)
    end
    constable.commands.register("palette.sort", function()
      local d = constable.app.activeDocument()
      if not d then return end
      local colors = d:palette()
      table.sort(colors, function(a, b)
        local ha, va = hue(a)
        local hb, vb = hue(b)
        if ha ~= hb then return ha < hb end
        return va < vb
      end)
      d:setPalette(colors)
    end)
  end,
}

---@meta
--- Constable plugin host API, v1.
--- Add this file to your LuaLS workspace (`workspace.library`) for completion
--- and type checking of plugin code.
---
--- Conventions: colours are 0xAARRGGBB integers; layer and frame indices are
--- 1-based; "bytes" means a binary string; masks are 8-bit coverage (0-255).

---@alias color integer @0xAARRGGBB
---@alias bytes string @binary string

---@class ConstableEvent
---@field x integer      canvas pixel x (floored)
---@field y integer      canvas pixel y (floored)
---@field fx number      fractional canvas x
---@field fy number      fractional canvas y
---@field button 'primary'|'secondary'
---@field color color    primary colour (secondary when button=='secondary')
---@field pressure number
---@field shift boolean
---@field ctrl boolean
---@field alt boolean
---@field meta boolean
---@field key? string    key name for onKey ('A', 'Enter', 'ArrowLeft', ...)
---@field options table<string,any>  current tool option values

---@class ConstableToolHandlers
---@field onActivate? fun(options: table<string,any>)
---@field onDeactivate? fun()
---@field onPointerDown? fun(e: ConstableEvent)
---@field onPointerMove? fun(e: ConstableEvent)
---@field onPointerUp? fun(e: ConstableEvent)
---@field onHover? fun(e: ConstableEvent)
---@field onKey? fun(e: ConstableEvent): boolean|nil @return true when handled
---@field onCancel? fun()

---@class ConstablePlugin
---@field id string
---@field name string
---@field version string

---@class ConstableLayerInfo
---@field index integer
---@field id string
---@field name string
---@field type 'pixel'|'vector'|'text'
---@field visible boolean
---@field locked boolean
---@field opacity integer @0-255
---@field active boolean

---@class ConstableFrameInfo
---@field index integer
---@field id string
---@field duration integer @ms

---@class ConstableDocument
local Document = {}
---@return integer
function Document:width() end
---@return integer
function Document:height() end
---@return string
function Document:name() end
---@param n string
function Document:setName(n) end
---@return boolean
function Document:isActive() end

---@return integer
function Document:layerCount() end
---@param i? integer @1-based, defaults to active layer
---@return ConstableLayerInfo
function Document:layer(i) end
---@return ConstableLayerInfo[]
function Document:layers() end
---@return integer
function Document:activeLayerIndex() end
---@param i integer
function Document:setActiveLayer(i) end
---@param opts? {index?: integer, name?: string, type?: 'pixel'|'vector'|'text'}
---@return integer new active layer index
function Document:addLayer(opts) end
---@param i integer
function Document:removeLayer(i) end
---@param from integer
---@param to integer
function Document:moveLayer(from, to) end
---@param i integer
---@return integer new active layer index
function Document:duplicateLayer(i) end
---@param i integer
function Document:mergeDown(i) end
---@param i integer
---@param props {name?: string, visible?: boolean, locked?: boolean, opacity?: integer, blendMode?: string, type?: 'pixel'|'vector'|'text'}
function Document:updateLayer(i, props) end

---@return integer
function Document:frameCount() end
---@param i? integer
---@return ConstableFrameInfo
function Document:frame(i) end
---@return integer
function Document:activeFrameIndex() end
---@param i integer
function Document:setActiveFrame(i) end
---@param opts? {index?: integer, duplicate?: boolean}
function Document:addFrame(opts) end
---@param i integer
function Document:removeFrame(i) end
---@param from integer
---@param to integer
function Document:moveFrame(from, to) end
---@param i integer
---@param ms integer
function Document:setFrameDuration(i, ms) end

---@param layer? integer|string @1-based index or layer id
---@param frame? integer @1-based
---@return ConstableCel
function Document:cel(layer, frame) end
---@param opts? {frame?: integer, layers?: (integer|string)[], includeHidden?: boolean}
---@return ConstableImage
function Document:composite(opts) end

---@return ConstableMask|nil
function Document:selection() end
---@return boolean
function Document:hasSelection() end
---@param m ConstableMask|nil
---@param op? 'replace'|'add'|'subtract'|'intersect'
function Document:setSelection(m, op) end
function Document:selectAll() end
function Document:deselect() end
---@return ConstableMask empty document-sized mask
function Document:mask() end
---@return color[]
function Document:palette() end
---@param colors color[]
function Document:setPalette(colors) end
---@param w integer
---@param h integer
---@param opts? {offsetX?: integer, offsetY?: integer}
function Document:resize(w, h, opts) end
---@param k string
---@param default? any
function Document:setting(k, default) end
---@param k string
---@param v any @JSON-encodable
function Document:setSetting(k, v) end
function Document:undo() end
function Document:redo() end

---@class ConstableVectorNode
---@field x number
---@field y number
---@field inX? number
---@field inY? number
---@field outX? number
---@field outY? number

---@class ConstablePath
---@field id? string
---@field nodes ConstableVectorNode[]
---@field closed boolean
---@field stroke? color
---@field width? number
---@field fill? color

---@class ConstableCel
local Cel = {}
---@return ConstableLayerInfo
function Cel:layer() end
---@return integer
function Cel:frameIndex() end
---@return integer
function Cel:width() end
---@return integer
function Cel:height() end
---@param x integer
---@param y integer
---@return color
function Cel:get(x, y) end
---@param x integer
---@param y integer
---@param c color
function Cel:set(x, y, c) end
---@param x integer
---@param y integer
---@param c color @alpha-composited over the pixel
function Cel:blend(x, y, c) end
---@param mask ConstableMask
---@param c color
---@param opts? {clip?: boolean, replace?: boolean}
function Cel:fill(mask, c, opts) end
---@param mask? ConstableMask @nil erases selection (or all)
function Cel:clear(mask) end
---@return ConstableImage copy of the cel pixels
function Cel:image() end
---@param x integer
---@param y integer
---@param w integer
---@param h integer
---@return ConstableImage
function Cel:region(x, y, w, h) end
---@param img ConstableImage
---@param x? integer
---@param y? integer
---@param opts? {blend?: boolean, clip?: boolean, mask?: ConstableMask}
function Cel:put(img, x, y, opts) end
---@return boolean
function Cel:isEmpty() end
---@return integer|nil x, integer|nil y, integer|nil w, integer|nil h
function Cel:bounds() end
---@return ConstablePath[]
function Cel:paths() end
---@param id string
---@return ConstablePath|nil
function Cel:path(id) end
---@param p ConstablePath
---@return string the path's id
function Cel:addPath(p) end
---@param id string
---@param p ConstablePath
function Cel:updatePath(id, p) end
---@param id string
function Cel:removePath(id) end
---@param ps ConstablePath[]
function Cel:setPaths(ps) end
---@return {x: number, y: number, runs: TextRun[]}|nil @text-layer content
function Cel:text() end
---Sets or clears the text-layer content. Renders at composite time, so the
---text stays re-editable and crisp at any scale.
---@param spec? {x: number, y: number, runs: TextRun[]}
function Cel:setText(spec) end
---@param x number
---@param y number
---@param tolerance? number
---@return string|nil path id under the point
function Cel:hitTest(x, y, tolerance) end
---@return ConstableImage
function Cel:rasterizePaths() end

---@class ConstableMask 8-bit coverage mask (0-255)
local Mask = {}
---@return integer
function Mask:width() end
---@return integer
function Mask:height() end
---@param x integer
---@param y integer
---@return integer @0-255
function Mask:get(x, y) end
---@param x integer
---@param y integer
---@return boolean
function Mask:contains(x, y) end
---@param x integer
---@param y integer
---@param v integer @0-255
function Mask:set(x, y, v) end
---@param x integer
---@param y integer
---@param w integer
---@param h integer
---@param v? integer @0-255
function Mask:fillRect(x, y, w, h, v) end
---@return integer
function Mask:count() end
---@return boolean
function Mask:isEmpty() end
---@return integer|nil x, integer|nil y, integer|nil w, integer|nil h
function Mask:bounds() end
---@return ConstableMask
function Mask:clone() end
---@return ConstableMask
function Mask:invert() end
---@param dx integer
---@param dy integer
---@return ConstableMask
function Mask:translate(dx, dy) end
---@param other ConstableMask
---@param op? 'replace'|'add'|'subtract'|'intersect' @default 'add'
---@return ConstableMask a new mask (self is unchanged)
function Mask:combine(other, op) end

---@class ConstableImage offscreen RGBA buffer
local Image = {}
---@return integer
function Image:width() end
---@return integer
function Image:height() end
---@param x integer
---@param y integer
---@return color
function Image:get(x, y) end
---@param x integer
---@param y integer
---@param c color
function Image:set(x, y, c) end
---@param c color
function Image:fill(c) end
---@return ConstableImage
function Image:clone() end
---@param x integer
---@param y integer
---@param w integer
---@param h integer
---@return ConstableImage
function Image:crop(x, y, w, h) end
---@param factor integer @1-64, nearest-neighbour
---@return ConstableImage
function Image:scaled(factor) end
---@param img ConstableImage alpha-composited into self
---@param x? integer
---@param y? integer
---@param opacity? number @0-1
function Image:draw(img, x, y, opacity) end
---@param img ConstableImage raw copy into self
---@param x? integer
---@param y? integer
function Image:blit(img, x, y) end
---@param direction? 'horizontal'|'vertical' @mutates self
function Image:flip(direction) end
---@param src ConstableImage
---@param fn fun(c: color): color @called per pixel; nil return keeps the pixel
---@mutates self @Dart-iterated: much cheaper than a Lua pixel loop
function Image:mapPixels(src, fn) end
---@param src ConstableImage
---@param lut integer[] @256-entry channel lookup; index i+1 maps channel value i
---@param lutG? integer[] @defaults to lut
---@param lutB? integer[] @defaults to lut
---@mutates self @applies the LUT(s) to R,G,B; alpha preserved
function Image:applyLut(src, lut, lutG, lutB) end
---@param src ConstableImage
---@param kernel number[] @flat n*n kernel
---@param n integer kernel size
---@param divisor? number @0 = kernel sum
---@param bias? number
---@mutates self @n×n convolution with edge clamping
function Image:convolve(src, kernel, n, divisor, bias) end
---@return bytes straight (non-premultiplied) RGBA
function Image:rgba() end
---@param mask ConstableMask
---@param x? integer mask offset
---@param y? integer mask offset
---@return ConstableImage pixels outside the mask are transparent
function Image:masked(mask, x, y) end
---@return integer|nil x, integer|nil y, integer|nil w, integer|nil h
function Image:bounds() end
---@param from color
---@param to color
function Image:replaceColor(from, to) end
---@return color[] up to 4096 opaque colours
function Image:colors() end

---@class ConstableReader
local Reader = {}
---@return integer
function Reader:u8() end
---@return integer
function Reader:i8() end
---@return integer
function Reader:u16() end
---@return integer
function Reader:i16() end
---@return integer
function Reader:u32() end
---@return integer
function Reader:i32() end
---@return number
function Reader:f32() end
---@param n integer
---@return bytes
function Reader:bytes(n) end
---@param n integer
---@return string @utf8
function Reader:string(n) end
---@return string @utf8, NUL-terminated
function Reader:cstring() end
---@return integer
function Reader:pos() end
---@param p integer
function Reader:seek(p) end
---@param n integer
function Reader:skip(n) end
---@return integer
function Reader:size() end
---@return integer
function Reader:remaining() end
---@return boolean
function Reader:eof() end
---@param b? boolean @default true
function Reader:bigEndian(b) end

---@class ConstableWriter
local Writer = {}
---@param v integer
function Writer:u8(v) end
---@param v integer
function Writer:i8(v) end
---@param v integer
function Writer:u16(v) end
---@param v integer
function Writer:i16(v) end
---@param v integer
function Writer:u32(v) end
---@param v integer
function Writer:i32(v) end
---@param v number
function Writer:f32(v) end
---@param b bytes
function Writer:bytes(b) end
---@param s string @utf8
function Writer:string(s) end
---@param n integer
function Writer:zeros(n) end
---@return integer
function Writer:size() end
---@return bytes
function Writer:data() end
---@param b? boolean @default true
function Writer:bigEndian(b) end

---@class ConstableOverlayShape
---@field type 'line'|'rect'|'ellipse'|'polyline'|'handle'|'mask'|'image'|'frame'
---@field x? number
---@field y? number
---@field w? number
---@field h? number
---@field x0? number
---@field y0? number
---@field x1? number
---@field y1? number
---@field points? number[]
---@field closed? boolean
---@field mask? ConstableMask
---@field image? ConstableImage
---@field frame? integer
---@field size? number
---@field shape? string
---@field opacity? number
---@field fill? boolean
---@field filled? boolean
---@field dashed? boolean
---@field outline? boolean
---@field color? color
---@field z? 'below'

---@class ConstablePanelHandlers
---@field build fun(): table[] @returns UI schema fields
---@field onChange? fun(id: string, value: any)
---@field onAction? fun(id: string, value: any)

---@class constable
local constable = {}

---@type string
constable.apiVersion = nil
---@type ConstablePlugin
constable.plugin = nil

---@param ... any
function constable.log(...) end

constable.app = {
  ---@return ConstableDocument|nil
  activeDocument = function() end,
  ---@return ConstableDocument[]
  documents = function() end,
  ---@param path? string
  ---@return ConstableDocument|nil
  open = function(path) end,
  ---@param d ConstableDocument
  activate = function(d) end,
  ---@return color
  primaryColor = function() end,
  ---@return color
  secondaryColor = function() end,
  ---@param c color
  setPrimaryColor = function(c) end,
  ---@param c color
  setSecondaryColor = function(c) end,
  swapColors = function() end,
  ---@return number
  zoom = function() end,
  ---@param msg string
  ---@param level? 'info'|'warning'|'error'
  notify = function(msg, level) end,
  repaint = function() end,
  ---@return string|nil
  activeTool = function() end,
}

constable.documents = {
  ---@param opts {width?: integer, height?: integer, name?: string, palette?: color[]}
  ---@return ConstableDocument
  create = function(opts) end,
}

constable.history = {
  ---@param label? string
  begin = function(label) end,
  commit = function() end,
  abort = function() end,
  ---@return boolean
  isOpen = function() end,
  ---@param label string
  ---@param fn fun(): ...
  ---@return any
  transaction = function(label, fn) end,
  undo = function() end,
  redo = function() end,
}

constable.color = {
  ---@param r integer
  ---@param g integer
  ---@param b integer
  ---@param a? integer @default 255
  ---@return color
  rgba = function(r, g, b, a) end,
  ---@param c color
  ---@return integer r, integer g, integer b, integer a
  unpack = function(c) end,
  ---@param c color
  ---@return string @'#AARRGGBB'
  hex = function(c) end,
  ---@param s string
  ---@return color
  parse = function(s) end,
  ---@param dst color
  ---@param src color
  ---@param opacity? number @0-1
  ---@return color src over dst
  blend = function(dst, src, opacity) end,
  ---@param a color
  ---@param b color
  ---@return number
  distance = function(a, b) end,
  ---@param c color
  ---@param a integer
  ---@return color
  withAlpha = function(c, a) end,
}

---@class ConstableTextOptions
---@field scale? integer glyph scale (1 = 8x8 pixels)
---@field color? color ink colour, default white
---@field spacing? integer extra pixels between glyphs
---@field lineSpacing? integer extra pixels between lines

constable.text = {
  ---@param s string @supports '\n' line breaks; non-ASCII renders blank
  ---@param opts? ConstableTextOptions
  ---@return ConstableImage
  render = function(s, opts) end,
  ---@param s string
  ---@param opts? ConstableTextOptions @plus optional x,y origin
  ---@return table[] @path tables consumable by cel:setPaths()
  outline = function(s, opts) end,
  ---Renders styled text runs into an image (async; the app uses real fonts).
  ---@param runs TextRun[] @{text, font?, size?, bold?, italic?, color?}
  ---@param callback fun(image: ConstableImage|nil) @nil when empty/unrenderable
  rasterize = function(runs, callback) end,
}

---@class TextRun
---@field text string
---@field font? string @e.g. 'sans-serif'|'serif'|'monospace'
---@field size? number @in document pixels, default 8
---@field bold? boolean
---@field italic? boolean
---@field color? color

constable.raster = {
  ---@return integer[] flat {x,y,...}
  line = function(x0, y0, x1, y1) end,
  ---@param pts integer[] flat {x,y,...}
  ---@return integer[] corner-free path
  pixelPerfect = function(pts) end,
  ---@param shape 'square'|'circle'|'diamond'|'hline'|'vline'|'slash'|'backslash'
  ---@param size? integer
  ---@return integer[] flat {dx,dy,...} stamp offsets centred on 0,0
  brush = function(shape, size) end,
  ---@param points integer[] flat {x,y,...}
  ---@param offsets integer[] flat {dx,dy,...}
  ---@param doc? ConstableDocument
  ---@return ConstableMask
  stamp = function(points, offsets, doc) end,
  ---@param points integer[] flat {x,y,...}
  ---@param doc? ConstableDocument
  ---@return ConstableMask
  points = function(points, doc) end,
  ---@param opts? {filled?: boolean, thickness?: integer, document?: ConstableDocument}
  ---@return ConstableMask
  rect = function(x0, y0, x1, y1, opts) end,
  ---@param opts? {filled?: boolean, thickness?: integer, document?: ConstableDocument}
  ---@return ConstableMask
  ellipse = function(x0, y0, x1, y1, opts) end,
  ---@param points number[] flat {x,y,...}
  ---@param doc? ConstableDocument
  ---@return ConstableMask filled polygon
  polygon = function(points, doc) end,
  ---@param points number[] flat {x,y,...}
  ---@param closed? boolean
  ---@return number[] flat {x,y,...}
  polyline = function(points, closed) end,
  ---@return number[] flat {x,y,...} flattened cubic bezier
  bezier = function(x0, y0, cx0, cy0, cx1, cy1, x1, y1) end,
  ---@param x integer
  ---@param y integer
  ---@param opts? {document?: ConstableDocument, sample?: 'merged', layer?: integer, frame?: integer, tolerance?: number, contiguous?: boolean, diagonal?: boolean}
  ---@return ConstableMask
  flood = function(x, y, opts) end,
}

constable.tools = {
  ---@param id string @must be declared in plugin.json
  ---@param handlers ConstableToolHandlers
  register = function(id, handlers) end,
  ---@param id string
  ---@return table<string,any>
  options = function(id) end,
  ---@param id string
  ---@param key string
  ---@param value any
  setOption = function(id, key, value) end,
  ---@param id string
  select = function(id) end,
  ---@return string|nil
  active = function() end,
}

constable.commands = {
  ---@param id string @must be declared in plugin.json
  ---@param fn fun(...: any)
  register = function(id, fn) end,
  ---@param id string
  ---@param ... any
  run = function(id, ...) end,
}

constable.formats = {
  ---@param id string @must be declared in plugin.json
  ---@param fn fun(bytes: bytes, filename: string): ConstableDocument
  registerImporter = function(id, fn) end,
  ---@param id string @must be declared in plugin.json
  ---@param fn fun(doc: ConstableDocument, options: table<string,any>): bytes
  registerExporter = function(id, fn) end,
}

constable.overlay = {
  ---@param key string
  ---@param shapes ConstableOverlayShape[]
  set = function(key, shapes) end,
  ---@param key string
  clear = function(key) end,
}

constable.snap = {
  ---@param id string
  ---@param fn fun(x: number, y: number, source?: string, ...: any): number, number
  register = function(id, fn) end,
  ---@param x number
  ---@param y number
  ---@param source? string
  ---@param ... any extra args forwarded to the provider
  ---@return number x, number y
  point = function(x, y, source, ...) end,
  ---@return boolean
  enabled = function() end,
  ---@param b boolean
  setEnabled = function(b) end,
}

constable.ui = {
  ---@param id string @must be declared in plugin.json
  ---@param handlers ConstablePanelHandlers
  registerPanel = function(id, handlers) end,
  ---@param id string
  refresh = function(id) end,
  ---@param spec {title?: string, ok?: string, fields: table[], values?: table<string,any>}
  ---@param callback fun(values: table<string,any>|nil) @nil when cancelled
  dialog = function(spec, callback) end,
  ---@param msg string
  ---@param level? 'info'|'warning'|'error'
  notify = function(msg, level) end,
  ---@param extensions string[]
  ---@param callback fun(bytes: bytes, filename: string)
  openFile = function(extensions, callback) end,
  ---@param bytes bytes
  ---@param suggestedName? string
  saveFile = function(bytes, suggestedName) end,
  ---Opens the interactive canvas rich-text editor: a movable, editable box
  ---at (x, y) in document coordinates holding styled runs. `layer` (1-based)
  ---optionally hides that layer while editing. The callback receives
  ---{x, y, runs} on commit or nil on cancel.
  ---@param spec {x: number, y: number, layer?: integer, runs: TextRun[]}
  ---@param callback fun(result: {x: number, y: number, runs: TextRun[]}|nil)
  textEditor = function(spec, callback) end,
}

constable.settings = {
  ---@param key string
  ---@param default? any
  get = function(key, default) end,
  ---@param key string
  ---@param value any @plain JSON-encodable data only
  set = function(key, value) end,
}

constable.events = {
  ---@param name string @e.g. 'documentActivated', 'pixelsChanged', 'selectionChanged'
  ---@param fn fun(...: any)
  on = function(name, fn) end,
  ---@param name string
  ---@param ... any
  emit = function(name, ...) end,
}

constable.timer = {
  ---@param ms integer
  ---@param fn fun(): boolean|nil @return false to cancel a repeating timer
  ---@return integer timer id
  every = function(ms, fn) end,
  ---@param ms integer
  ---@param fn fun()
  ---@return integer
  after = function(ms, fn) end,
  ---@param id integer
  cancel = function(id) end,
}

constable.clipboard = {
  ---@param img ConstableImage
  ---@param x? integer
  ---@param y? integer
  set = function(img, x, y) end,
  ---@return ConstableImage|nil image, integer x, integer y
  get = function() end,
  ---@return boolean
  hasImage = function() end,
}

constable.image = {
  ---@param w integer
  ---@param h integer
  ---@param fill? color
  ---@return ConstableImage
  new = function(w, h, fill) end,
  ---@param w integer
  ---@param h integer
  ---@param data bytes straight RGBA
  ---@return ConstableImage
  fromRgba = function(w, h, data) end,
}

constable.mask = {
  ---@param w? integer @defaults to active document size
  ---@param h? integer
  ---@return ConstableMask
  new = function(w, h) end,
}

constable.io = {
  ---@param data bytes
  ---@param endian? 'big' @little-endian otherwise
  ---@return ConstableReader
  reader = function(data, endian) end,
  ---@param endian? 'big'
  ---@return ConstableWriter
  writer = function(endian) end,
  ---@param data bytes
  ---@param zlib? boolean @default true; false = raw deflate stream
  ---@return bytes
  inflate = function(data, zlib) end,
  ---@param data bytes
  ---@param zlib? boolean
  ---@return bytes
  deflate = function(data, zlib) end,
  ---@param data bytes
  ---@return integer
  crc32 = function(data) end,
  ---@param files table<string,bytes>
  ---@return bytes zip archive
  zip = function(files) end,
  ---@param data bytes
  ---@return table<string,bytes>|nil files, string|nil err
  unzip = function(data) end,
}

constable.codec = {
  ---@param data bytes
  ---@param format? string
  ---@return {width: integer, height: integer, frames: ConstableImage[], durations: integer[]}|nil decoded, string|nil err
  decode = function(data, format) end,
  ---@param images ConstableImage|ConstableImage[]
  ---@param format string @e.g. 'png', 'gif'
  ---@param opts? {durations?: integer[], quality?: integer, loop?: integer}
  ---@return bytes
  encode = function(images, format, opts) end,
  ---@return {decode: string[], encode: string[]}
  formats = function() end,
}

constable.json = {
  ---@param v any
  ---@param pretty? boolean
  ---@return string
  encode = function(v, pretty) end,
  ---@param s string
  ---@return any|nil value, string|nil err
  decode = function(s) end,
}

return constable

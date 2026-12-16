# Constable Plugin API (v1)

Everything the user can see or touch in Constable — tools, file formats,
panels, snapping — is a Lua plugin. Bundled plugins live in `plugins/` in the
repository; users install replacements or additions as `.zip` files via
**Plugins → Install Plugin…**. A user plugin whose `id` matches a bundled
plugin *overrides* it entirely; a plugin whose contribution ids match another
plugin's contributions overrides just those contributions.

## Package layout

A plugin is a folder (bundled) or zip (installed) containing:

```
my-plugin/
  plugin.json     -- manifest (required)
  main.lua        -- entry point named by the manifest
  *.lua           -- extra modules, loaded with require("name")
```

`require("foo")` inside a plugin resolves `foo.lua` relative to the plugin
root (dots become path separators). There is no access to files or modules
outside the package. `require("constable")` returns the host API.

## Manifest (`plugin.json`)

```jsonc
{
  "id": "example.myplugin",      // unique, reverse-domain style
  "name": "My Plugin",           // shown in the plugin manager
  "version": "1.0.0",            // semver
  "apiVersion": "^1.0.0",        // semver range; host must satisfy it
  "main": "main.lua",            // entry point
  "description": "…",            // optional
  "author": "…",                 // optional
  "contributes": {
    "tools":     [ {…} ],        // pointer/keyboard tools
    "commands":  [ {…} ],        // menu commands
    "importers": [ {…} ],        // file → document
    "exporters": [ {…} ],        // document → file
    "panels":    [ {…} ],        // side/bottom panels
    "snaps":     [ {…} ]         // snapping providers
  }
}
```

### Tool contribution

```jsonc
{ "id": "brush", "name": "Brush", "icon": "brush", "shortcut": "B",
  "group": "1-draw", "order": 10, "cursor": "precise",
  "layerTypes": ["pixel"],       // optional layer-type restriction
  "options": [ /* UI schema fields, see below */ ] }
```

Shortcuts: `"B"`, `"Mod+E"`, `"Mod+Shift+Z"`, `"Alt+Backspace"`. `Mod` is
⌘ on macOS and Ctrl elsewhere.

### Command contribution

```jsonc
{ "id": "flatten", "name": "Flatten Image", "menu": "Layer",
  "shortcut": "Mod+Shift+F", "order": 50 }
```

Commands appear in the named menu (top-level menus are created on demand).

### Importer / exporter contributions

```jsonc
{ "id": "png", "name": "PNG image", "extensions": ["png"], "priority": 10,
  "options": [ /* exporter-only: UI schema shown in the export dialog */ ] }
```

Higher `priority` wins when several importers claim an extension.

### Panel contribution

```jsonc
{ "id": "timeline", "name": "Timeline", "location": "bottom", "icon": "movie" }
```

`location` is `"right"` or `"bottom"`. Panel contents are declared in Lua by
`constable.ui.registerPanel(id, schemaTable)` and rebuilt by
`constable.ui.refresh(id)`.

### Snap contribution

```jsonc
{ "id": "grid", "name": "Grid snap" }
```

## Entry point

`main.lua` runs once when the plugin loads and returns a table:

```lua
local constable = require("constable")
return {
  activate   = function() end,  -- called when the plugin is enabled
  deactivate = function() end,  -- called on disable/unload
}
```

Registration functions (`constable.tools.register`, `commands.register`,
`formats.registerImporter`, …) may be called at load time or in `activate`;
they are all cleared when the plugin unloads.

## Tool handler

`constable.tools.register(toolId, handlers)` where `handlers` is a table:

```lua
{
  onActivate    = function(options) end,
  onDeactivate  = function() end,
  onPointerDown = function(e) end,
  onPointerMove = function(e) end,
  onPointerUp   = function(e) end,
  onHover       = function(e) end,
  onKey         = function(e) return true end, -- true = handled
  onCancel      = function() end,              -- Esc / tool switch mid-gesture
}
```

Event table `e`:

| field      | meaning                                            |
|------------|----------------------------------------------------|
| `x`, `y`   | canvas pixel coordinates, floored                  |
| `fx`, `fy` | fractional canvas coordinates                      |
| `button`   | `"primary"` or `"secondary"`                       |
| `color`    | primary colour, or secondary when `button` is secondary |
| `pressure` | stylus pressure, 0–1 (1 for mouse)                 |
| `shift`, `ctrl`, `alt`, `meta` | modifier keys                  |
| `key`      | key name for `onKey` (`"A"`, `"Enter"`, `"ArrowLeft"`, …) |
| `options`  | current tool-option values from the manifest schema |

Open a history transaction with `constable.history.begin("Label")` on
pointer-down; it is committed automatically on pointer-up. Mutating without a
transaction creates one implicitly per call (one undo step each).

## UI schema (options, panels, dialogs)

Declarative rows rendered by the host. Fields used in `options`, panel
schemas, and `constable.ui.dialog`:

```jsonc
{ "id": "size",  "type": "slider",  "label": "Size", "min": 1, "max": 64, "default": 1, "suffix": "px", "width": 160 }
{ "id": "ok",    "type": "toggle",  "label": "Enabled", "default": true }
{ "id": "mode",  "type": "dropdown","label": "Mode", "default": "a",
               "options": [{"value":"a","label":"A"}] }
{ "id": "n",     "type": "number",  "label": "Count", "min": 0, "max": 10, "default": 1 }
{ "id": "name",  "type": "text",    "label": "Name", "default": "" }
{ "id": "c",     "type": "color",   "label": "Colour", "default": 0xFF000000 }
{ "id": "pal",   "type": "palette" }                              // pick from document palette
{ "id": "b",     "type": "button",  "label": "Do it" }            // fires onAction
{ "id": "msg",   "type": "label",   "label": "static text" }
{ "id": "sep",   "type": "separator" }
{ "id": "prev",  "type": "brushPreview", "size": 9 }              // shows raster.brush offsets
{ "id": "tl",    "type": "timeline" }                             // frame strip (panels only)
{ "id": "sw",    "type": "swatches","colors": [4294901760], "size": 16 }   // swatch row; "selected" marks a colour
                    // onAction(id, {index, color}) — right click adds secondary=true
{ "id": "row",   "type": "row", "children": [ …fields… ] }        // horizontal group
```

Panel handlers: `constable.ui.registerPanel(id, fields, { onChange = f(id,value), onAction = f(id,value) })`.


## Host API (`require("constable")`)

Colours are `0xAARRGGBB` integers. Layer and frame indices are 1-based.
Binary strings are byte strings (use `string.byte`/`#s` on them freely).
Functions that read files are asynchronous and take callbacks; there is no
synchronous filesystem access.

### `constable.app`
`activeDocument() → Document|nil` · `documents() → {Document,…}` ·
`open(path?) → Document|nil` · `activate(doc)` ·
`primaryColor() → c` · `secondaryColor() → c` · `setPrimaryColor(c)` ·
`setSecondaryColor(c)` · `swapColors()` · `zoom() → number` ·
`activeTool() → id|nil` · `notify(msg, level?)` · `repaint()`.

### `constable.documents`
`create{ width=, height=, name?, palette? } → Document` — takes a table.
New documents are not opened automatically; the host opens the one an
importer returns.

### `constable.history`
`begin(label)` · `commit()` · `abort()` · `isOpen()` ·
`transaction(label, fn) → fn results` · `undo()` · `redo()`.

### `constable.color`
`rgba(r, g, b, a?) → c` · `unpack(c) → r, g, b, a` · `hex(c) → "#AARRGGBB"` ·
`parse(s) → c` · `blend(dst, src, opacity?) → c` (src over dst) ·
`distance(a, b) → number` · `withAlpha(c, a) → c`.

### `constable.raster`
Pure kernels returning data — combine with `cel:fill`, `cel:put`, masks.

| fn | returns |
|----|---------|
| `line(x0,y0,x1,y1)` | flat `{x,y,…}` |
| `pixelPerfect(points)` | flat `{x,y,…}` with L-corners removed |
| `brush(shape, size)` | flat `{dx,dy,…}` stamp offsets centred on 0,0; shapes: `square circle diamond hline vline slash backslash` |
| `stamp(points, offsets[, doc])` | Mask covering every offset stamped at every point |
| `points(list[, doc])` | Mask from a flat point list |
| `rect(x0,y0,x1,y1,{filled?,thickness?,document?})` | Mask |
| `ellipse(x0,y0,x1,y1,{filled?,thickness?,document?})` | Mask |
| `polygon(points[, doc])` | filled polygon Mask |
| `polyline(points, closed?)` | flat `{x,y,…}` |
| `bezier(x0,y0, cx0,cy0, cx1,cy1, x1,y1)` | flat `{x,y,…}` flattened cubic |
| `flood(x, y, opts)` | Mask; `opts{document?, sample='merged'|nil, layer?, frame?, tolerance=0..100, contiguous=true, diagonal=false}` — samples the active cel unless `sample='merged'` |

### `constable.tools` / `constable.commands`
`tools.register(id, handlers)` · `tools.options(id) → table` ·
`tools.setOption(id, key, value)` · `tools.select(id)` · `tools.active() → id`.
`commands.register(id, fn)` · `commands.run(id, args…)`.

### `constable.formats`
`registerImporter(id, fn)` — `fn(bytes, filename) → Document`. Build the
document with `documents.create`, `doc:cel(l,f):put(img)`, `doc:addFrame`,
`doc:setFrameDuration`, `doc:updateLayer`; return it.
`registerExporter(id, fn)` — `fn(doc, options) → bytes` (string).
`options` holds the manifest-declared exporter options.

### `constable.overlay`
`overlay.set(key, shapes)` · `overlay.clear(key)`. Every shape takes
`color` and `z` (`'below'` draws under the document image). Types:
`{type='rect', x,y,w,h, fill?, dashed?}` · `{type='line', x0,y0,x1,y1, dashed?}` ·
`{type='ellipse', x,y,w,h}` · `{type='polyline', points={…}, closed?, dashed?}` ·
`{type='handle', x,y, size?, shape?, filled?}` (resize/vector handles) ·
`{type='mask', mask, outline?}` · `{type='image', image, x,y, opacity?}` ·
`{type='frame', frame, opacity?}` (onion-skin preview of another frame).

### `constable.snap`
`snap.register(id, fn)` — `fn(x, y, source?, ...) → x', y'` ·
`snap.point(x, y, source?, ...) → x', y'` (extra args forward to the
provider — e.g. the brush passes its stamp offset) ·
`snap.enabled()` · `snap.setEnabled(b)`.

### `constable.blend`
`blend.modes() → {name,…}` — registered blend modes ·
`blend.register(name, fn)` — `fn(dst, src) → colour` composites `src` over
`dst`; the mode appears in the Layers panel and is removed when the plugin
unloads · `blend.unregister(name)`.
Built-ins: `normal multiply screen overlay darken lighten difference
addition subtract hardLight softLight dodge burn`. Set per layer with
`doc:updateLayer(i, {blendMode=…})` and read it from `layer().blendMode`.

### `constable.ui`
`registerPanel(id, handlers)` where `handlers = { build = fn() → fields,
onChange = fn(id, value), onAction = fn(id, value) }` — the panel UI is
rebuilt whenever `refresh(id)` is called or a handler runs.
`refresh(id)` · `dialog(spec, callback)` — async; `spec{title, ok?, fields,
values?}`, `callback(values|nil)`.
`openFile(extensions, callback)` — `callback(bytes, filename)`;
`saveFile(bytes, suggestedName)` — asks the user where to save.

### `constable.settings` / `constable.events` / `constable.timer`
`settings.get(key, default?)` · `settings.set(key, value)` (plain data only).
`events.on(name, fn)` · `events.emit(name, args…)` — handlers receive the
args. Built-in events: `documentActivated(document)` plus `pixelsChanged`,
`structureChanged`, `selectionChanged`, `activeChanged`, `historyChanged`
fired when the observed document changes.
`timer.every(ms, fn) → id` · `timer.after(ms, fn) → id` ·
`timer.cancel(id)` — returning `false` from a repeating timer cancels it.

### `constable.clipboard`
`clipboard.set(image, x?, y?)` · `clipboard.get() → image, x, y` (nil when
empty) · `clipboard.hasImage()`.

### `constable.image` / `constable.mask`
`image.new(w, h, fillColor?) → Image` ·
`image.fromRgba(w, h, bytes) → Image` · `mask.new(w?, h?) → Mask`
(defaults to the active document's size).

### `constable.io`
`io.reader(bytes, 'big'?) → Reader` · `io.writer('big'?) → Writer` ·
`io.inflate(bytes, zlib?) → bytes` · `io.deflate(bytes, zlib?) → bytes`
(zlib wrapper on by default; pass false for raw deflate) ·
`io.crc32(bytes) → u32` · `io.zip{name=bytes,…} → bytes` ·
`io.unzip(bytes) → {name=bytes} | nil, err`.

Reader: `u8() i8() u16() i16() u32() i32() f32() → number` ·
`bytes(n) → string` · `string(n) → utf8 string` · `cstring() → string` ·
`pos() seek(p) skip(n) size() remaining() eof()` · `bigEndian(b?)`.
Writer: `u8(v) i8(v) u16(v) i16(v) u32(v) i32(v) f32(v)` · `bytes(b)` ·
`string(s)` · `zeros(n)` · `size()` · `data() → bytes` · `bigEndian(b?)`.

### `constable.codec`
`codec.decode(bytes, format?) → {width, height, frames={Image,…},
durations={ms,…}} | nil, err` ·
`codec.encode(imageOrList, format, {durations?, quality?, loop?}) → bytes`.
`codec.formats() → {decode={…}, encode={…}}`.
Backs png, gif, jpeg, webp, bmp, tga, ico, tiff, pnm and more.

### `constable.json` / `constable.log`
`json.encode(v, pretty?) → string` · `json.decode(s) → v | nil, err` ·
`log(…)` writes to the plugin log · `constable.plugin.id/.name/.version` ·
`constable.apiVersion`.

## Object types

### Document
`width() height() name() setName(n) isActive()`

Layers — `layerCount() layer(i?) → {index,id,name,type,visible,locked,
opacity,active} layers() activeLayerIndex() setActiveLayer(i)`
`addLayer{index?,name?,type?} → activeIndex removeLayer(i) moveLayer(f,t)
duplicateLayer(i) → activeIndex mergeDown(i)`
`updateLayer(i, {name?,visible?,locked?,opacity?,blendMode?,type?})`

Frames — `frameCount() frame(i) → {index,id,duration} activeFrameIndex()
setActiveFrame(i) addFrame{index?,duplicate?} removeFrame(i) moveFrame(f,t)
setFrameDuration(i, ms)`

Cels & pixels — `cel(layer?, frame?) → Cel`
`composite{frame?, layers?, includeHidden?} → Image`

Selection — `selection() → Mask|nil hasSelection() setSelection(mask, op?)
selectAll() deselect()` — `op` is `replace|add|subtract|intersect`.

Other — `mask() → Mask` (empty doc-sized) `palette() → {c,…}`
`setPalette{…}` `resize(w, h, {offsetX?,offsetY?})`
`setting(k, default?) setSetting(k, v)` `undo() redo()`

### Cel (one layer×frame)
`layer() → layerInfo frameIndex() width() height()`
`get(x,y) → c set(x,y,c) blend(x,y,c)`
`fill(mask, color, {clip?,replace?})` — paints through the mask; `clip`
(default true) also clips to the selection; `replace` ignores colour alpha.
`clear(mask?)` — erases the mask, or the selection/whole cel when nil.
`image() → Image` (copy) `region(x,y,w,h) → Image`
`put(img, x?, y?, {blend?, clip?, mask?})`
`isEmpty() bounds() → x,y,w,h | nil`

Vector paths — `paths() → {path,…} path(id) addPath(path) → id
updatePath(id, path) removePath(id) setPaths({path,…})
hitTest(x, y, tolerance?) → pathId|nil rasterizePaths() → Image`.
A path is `{id?, nodes={{x,y,inX,inY,outX,outY},…}, closed, stroke?, width?,
fill?}` — `in*`/`out*` are absolute control-point positions; colours nil =
not stroked/filled.

### Mask (8-bit coverage, 0–255)
`width() height() get(x,y) → 0..255 contains(x,y) → bool`
`set(x,y,v) fillRect(x,y,w,h,v)` — `v` is coverage 0–255
`count() isEmpty() bounds() → x,y,w,h | nil clone() invert()
translate(dx,dy) → Mask combine(other, op?) → Mask` — new mask, op
`replace|add|subtract|intersect`, default `add`.

### Image (offscreen RGBA)
`width() height() get(x,y) → c set(x,y,c) fill(c) clone()
crop(x,y,w,h) → Image scaled(factor) → Image` (integer 1–64)
`draw(img, x?, y?, opacity?)` — alpha-composites into self
`blit(img, x?, y?)` — raw copy into self
`flip('horizontal'|'vertical')` — mutates self
`rgba() → bytes` (straight RGBA) `masked(mask, x?, y?) → Image`
`bounds() → x,y,w,h | nil replaceColor(from, to)`
`colors() → {c,…}` (≤4096 opaque colours)


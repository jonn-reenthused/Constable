# Constable Plugin SDK

Write tools, file formats, panels and snapping providers in Lua. Everything
in Constable — the brush, selection, .aseprite support, the timeline — is a
plugin on this API, so a plugin can replace any built-in behaviour.

- **`PLUGIN_API.md`** — manifest schema and full host API reference.
- **`luals/constable.d.lua`** — LuaLS/EmmyLua annotations for `require("constable")`.
- **`templates/`** — minimal working plugins: `tool`, `format`, `panel`.

## Getting started

1. Copy a template:

   ```
   cp -r templates/tool ~/.constable/plugins/my-tool   # or any folder
   ```

2. Edit `plugin.json` (give it a unique `id`) and `main.lua`.

3. Zip the folder contents so `plugin.json` sits at the zip root:

   ```
   (cd my-tool && zip -r ../my-tool.zip .)
   ```

4. In Constable: **Plugins → Install Plugin…** and pick the zip. Installed
   plugins live in the user plugin folder shown under
   **Plugins → Manage Plugins…** — you can also drop an unzipped folder
   there and use **Plugins → Reload Plugins**.

5. Iterate: edit the files in the user plugin folder, press
   **⌘⇧R / Ctrl+Shift+R** (Plugins → Reload Plugins), and check
   **Plugins → Plugin Log…** for errors.

## Overriding built-ins

A user plugin with the same `id` as a bundled plugin replaces it wholesale.
Contribution ids are global: a `tools` entry with `id: "brush"` replaces the
bundled brush while leaving the rest of that plugin intact (a whole-plugin
override shadows all of its contributions).

## Editor setup (LuaLS)

For completion and diagnostics, tell lua-language-server about the stubs and
the plugin's globals. Example `.luarc.json` in a plugin folder:

```json
{
  "workspace.library": ["<repo>/sdk/luals"],
  "runtime.version": "Lua 5.4",
  "diagnostics.globals": []
}
```

## Notes on the Lua dialect

Lua 5.4, minus coroutines and `goto`. No `os`/`io`/`debug` filesystem access —
use `constable.io`, `constable.codec`, `constable.ui.openFile/saveFile`. An
instruction budget kills runaway loops. See `PLUGIN_API.md` for details.

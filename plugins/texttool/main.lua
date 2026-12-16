-- Text tool: creates a *vector* text layer (one filled rect path per
-- glyph run), so the text stays re-editable and re-scalable. Clicking an
-- existing text layer re-opens the dialog with its stored parameters.
-- Left button paints in the primary colour, right button secondary.
local constable = require("constable")

local function isTextLayer(layer)
  return layer.type == "vector" and layer.meta and layer.meta.text ~= nil
end

return {
  activate = function()
    constable.tools.register("text", {
      onPointerDown = function(e)
        local d = constable.app.activeDocument()
        if not d then return end
        local px, py = math.floor(e.fx), math.floor(e.fy)

        -- re-editing an existing text layer prefills its stored params
        local layer = d:layer()
        local editing = isTextLayer(layer)
        local meta = editing and layer.meta or {}

        constable.ui.dialog({
          title = editing and "Edit Text" or "Text",
          fields = {
            { id = "text", type = "text", label = "Text", width = 320 },
            { id = "scale", type = "slider", label = "Size", min = 1, max = 8 },
            { id = "spacing", type = "slider", label = "Spacing", min = 0, max = 8 },
            { id = "lineSpacing", type = "slider", label = "Line spacing", min = 0, max = 8 },
          },
          values = {
            text = meta.text or "",
            scale = meta.scale or e.options.scale or 1,
            spacing = meta.spacing or e.options.spacing or 1,
            lineSpacing = meta.lineSpacing or 2,
          },
        }, function(res)
          if not res or res.text == "" then return end
          local x = editing and (meta.x or 0) or px
          local y = editing and (meta.y or 0) or py
          local paths = constable.text.outline(res.text:gsub("\\n", "\n"), {
            x = x, y = y,
            scale = res.scale,
            spacing = res.spacing,
            lineSpacing = res.lineSpacing,
            color = e.color,
          })
          constable.tools.setOption("text", "scale", res.scale)
          constable.tools.setOption("text", "spacing", res.spacing)

          constable.history.transaction("Text", function()
            local idx
            if editing then
              idx = layer.index
              d:cel():setPaths(paths)
            else
              idx = d:addLayer {
                name = res.text:sub(1, 24),
                type = "vector",
              }
              d:cel():setPaths(paths)
            end
            d:updateLayer(idx, { meta = {
              text = res.text,
              scale = res.scale,
              spacing = res.spacing,
              lineSpacing = res.lineSpacing,
              x = x,
              y = y,
            } })
          end)
        end)
      end,
    })
  end,
}

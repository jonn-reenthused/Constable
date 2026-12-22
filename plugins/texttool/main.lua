-- Text tool: click the canvas to open a movable, editable rich-text box.
-- Committing rasterizes the styled runs onto a layer whose meta stores the
-- source text and position, so it stays re-editable and re-scalable
-- non-destructively. Left button seeds the primary colour, right button the
-- secondary. Clicking an existing text layer re-opens the editor.
local constable = require("constable")

local function isTextLayer(layer)
  return layer and layer.meta and layer.meta.type == "constable.text"
end

local function layerName(runs)
  local text = ""
  for _, r in ipairs(runs) do text = text .. (r.text or "") end
  text = text:gsub("\n", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return text ~= "" and text:sub(1, 24) or "Text"
end

return {
  activate = function()
    constable.tools.register("text", {
      onPointerDown = function(e)
        local d = constable.app.activeDocument()
        if not d then return end

        local layer = d:layer()
        local editing = isTextLayer(layer)
        local meta = editing and layer.meta or nil

        constable.ui.textEditor({
          x = (meta and meta.x) or math.floor(e.fx),
          y = (meta and meta.y) or math.floor(e.fy),
          layer = editing and layer.index or nil,
          runs = (meta and meta.runs) or {
            { text = "", size = 8, color = e.color },
          },
        }, function(res)
          if not res then return end
          local blank = true
          for _, r in ipairs(res.runs or {}) do
            if (r.text or "") ~= "" then blank = false end
          end
          if blank then return end
          constable.text.rasterize(res.runs, function(img)
            if not img then return end
            constable.history.transaction("Text", function()
              local idx
              if editing then
                idx = layer.index
                local cel = d:cel()
                cel:clear()
                cel:put(img, math.floor(res.x), math.floor(res.y))
              else
                idx = d:addLayer { name = layerName(res.runs) }
                d:setActiveLayer(idx)
                d:cel():put(img, math.floor(res.x), math.floor(res.y))
              end
              d:updateLayer(idx, { meta = {
                type = "constable.text",
                x = res.x,
                y = res.y,
                runs = res.runs,
              } })
            end)
          end)
        end)
      end,
    })
  end,
}

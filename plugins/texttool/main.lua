-- Text tool: click the canvas to open a movable, editable rich-text box.
-- Committing stores the styled runs on a dedicated "text" layer, which the
-- compositor renders on demand — so the text stays crisp at any scale,
-- re-editable non-destructively, and transforms with the document.
-- Clicking a text layer re-opens the editor prefilled; the layer is hidden
-- while its edit session is open.
local constable = require("constable")

local function isTextLayer(layer)
  return layer and layer.type == "text"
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
        local spec = editing and d:cel():text() or nil

        constable.ui.textEditor({
          x = (spec and spec.x) or math.floor(e.fx),
          y = (spec and spec.y) or math.floor(e.fy),
          layer = editing and layer.index or nil,
          runs = (spec and spec.runs) or {
            { text = "", size = 8, color = e.color },
          },
        }, function(res)
          if not res then return end
          local blank = true
          for _, r in ipairs(res.runs or {}) do
            if (r.text or "") ~= "" then blank = false end
          end
          if blank then return end
          constable.history.transaction("Text", function()
            local idx
            if editing then
              idx = layer.index
            else
              idx = d:addLayer { name = layerName(res.runs), type = "text" }
              d:setActiveLayer(idx)
            end
            d:cel():setText { x = res.x, y = res.y, runs = res.runs }
          end)
        end)
      end,
    })
  end,
}

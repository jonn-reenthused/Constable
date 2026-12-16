local constable = require("constable")

local function build()
  local doc = constable.app.activeDocument()
  if not doc then return { { id = "none", type = "label", label = "No document" } } end
  local n = 0
  for _ in ipairs(doc:composite():colors()) do n = n + 1 end
  return {
    { id = "size", type = "label", label = doc:width() .. " × " .. doc:height() },
    { id = "colors", type = "label", label = n .. " colours" },
  }
end

return {
  activate = function()
    constable.ui.registerPanel("docinfo", { build = build })
    -- Rebuild when the document's pixels change.
    constable.events.on("pixelsChanged", function()
      constable.ui.refresh("docinfo")
    end)
    constable.events.on("documentActivated", function()
      constable.ui.refresh("docinfo")
    end)
  end,
}

-- embark-become: re-run the current query in a different picker.
local config = require("embark.config")
local registry = require("embark.registry")
local ui = require("embark.ui")

---@param picker embark.PickerHandle
return function(picker)
  local query = picker.query
  local acts = {}
  for _, b in ipairs(registry.list("become")) do
    if b.source ~= picker.source then
      acts[#acts + 1] = {
        key = b.key,
        label = b.source,
        fn = function()
          picker.close()
          vim.schedule(function()
            config.adapter.picker.open(b.source, { query = query, cwd = picker.cwd, live = b.live })
          end)
        end,
      }
    end
  end
  ui.menu(("Become (%s)"):format(query ~= "" and query or "empty query"), acts, { hooks = picker.hold() })
end

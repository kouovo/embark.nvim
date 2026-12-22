-- embark-collect: snapshot picker items into a reopenable collection.
-- A collection keeps the original picker's snapshot, so the embark menu keeps
-- its source-specific actions.
local config = require("embark.config")
local ui = require("embark.ui")

local M = {}

local collections = {} ---@type embark.Collection[] newest first

--- Collect raw `items` from `picker` and open the collection.
---@param picker embark.PickerHandle
---@param items any[]
function M.collect(picker, items)
  if #items == 0 then
    return ui.notify("Nothing to collect", vim.log.levels.WARN)
  end
  local from = picker.collection
  local query = picker.query ~= "" and (" " .. picker.query) or ""
  ---@type embark.Collection
  local c = {
    title = from and from.title or ((picker.source or "custom") .. query),
    snapshot = from and from.snapshot or picker.snapshot(),
    items = vim.tbl_map(function(it)
      -- telescope entries compute their fields in a metatable
      return setmetatable(vim.tbl_extend("force", {}, it), getmetatable(it))
    end, items),
    time = os.time(),
  }
  table.insert(collections, 1, c)
  while #collections > config.max_collections do
    table.remove(collections)
  end
  picker.close()
  vim.schedule(function()
    config.adapter.picker.open_collection(c)
  end)
end

--- Drop `items` from the collection shown in `picker` and refresh it.
---@param picker embark.PickerHandle
---@param items embark.Item[]
function M.remove(picker, items)
  local c = assert(picker.collection, "picker shows no collection")
  local drop, keep = {}, {}
  for _, it in ipairs(items) do
    drop[it.index] = true
  end
  for i, it in ipairs(c.items) do
    if not drop[i] then
      keep[#keep + 1] = it
    end
  end
  c.items = keep
  picker.refresh()
end

--- Pick one of the recent collections and reopen it.
function M.list()
  if #collections == 0 then
    return ui.notify("No collections yet (press C in the embark menu of a picker)")
  end
  config.adapter.select(collections, {
    prompt = "Embark collections",
    format_item = function(c)
      return ("%s  %-30s %d items"):format(os.date("%H:%M", c.time), c.title, #c.items)
    end,
  }, function(c)
    if c then
      config.adapter.picker.open_collection(c)
    end
  end)
end

return M

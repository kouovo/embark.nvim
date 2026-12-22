-- embark-act inside a picker (also act-all on marked items).
local config = require("embark.config")
local registry = require("embark.registry")
local ui = require("embark.ui")

---@param raw_picker any the UI's picker object
---@param raw_item any? the UI's current item
return function(raw_picker, raw_item)
  if not raw_item then
    return
  end
  if not config.adapter.picker then
    return ui.notify("The configured embark adapter has no picker support", vim.log.levels.WARN)
  end
  local picker = config.adapter.picker.wrap(raw_picker)
  local item, sel = picker.normalize(raw_item), picker.selected()
  ---@type embark.PickerCtx
  local ctx = {
    picker = picker,
    source = picker.source,
    item = item,
    sel = sel,
    multi = #sel > 1,
    run = function(name)
      return function()
        picker.run(name)
      end
    end,
    after_close = function(fn)
      return function()
        picker.close()
        vim.schedule(fn)
      end
    end,
  }
  local label = ctx.multi and (#sel .. " items")
    or (item.path and vim.fn.fnamemodify(item.path, ":t") or vim.trim(item.text))
  ui.menu("Act on " .. label, registry.actions("picker", ctx), { hooks = picker.hold() })
end

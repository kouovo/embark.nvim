-- embark-act at point: actions for the selection / thing under the cursor.
local registry = require("embark.registry")
local target = require("embark.target")
local ui = require("embark.ui")
local util = require("embark.util")

return function()
  if util.is_visual() then
    local selection = target.selection()
    util.exit_visual()
    return ui.menu("Act on selection", registry.actions("selection", selection), { hooks = ui.keep_view(true) })
  end

  local word = vim.fn.expand("<cword>")
  local found, label = target.detect()
  local acts = registry.actions("point", {
    word = word,
    lnum = vim.fn.line("."),
    buf = vim.api.nvim_get_current_buf(),
    is_file = vim.bo.buftype == "",
    targets = found,
    on_target = next(found) ~= nil,
  })
  ui.menu("Act on " .. (label or word), acts, { hooks = ui.keep_view() })
end

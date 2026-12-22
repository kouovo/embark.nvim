-- Built-in actions for a visual selection.
local ui = require("embark.ui")

---@type embark.Provider[]
return {
  {
    name = "search",
    order = 100,
    acts = function(add, ctx)
      add("g", "Grep project for selection", function()
        ui.finder().grep({ search = ctx.first_line, regex = false })
      end)
      add("o", "Occur selection in buffer", function()
        ui.finder().lines(ctx.first_line)
      end)
      add("r", "Replace selection in buffer", function()
        local pat = vim.fn.escape(ctx.first_line, [[\/]])
        vim.api.nvim_feedkeys(":%s/\\V" .. pat .. "//g" .. vim.keycode("<Left><Left>"), "n", false)
      end)
    end,
  },
  {
    name = "copy",
    order = 120,
    acts = function(add, ctx)
      add("w", "Copy selection", function()
        ui.copy(ctx.text)
      end)
    end,
  },
}

-- Snacks.gitbrowse: the current line on GitHub. Needs snacks.nvim, not its adapter.
local ui = require("embark.ui")

---@return embark.Extension
return function()
  return {
    point = {
      {
        name = "gitbrowse",
        order = 610,
        match = function(ctx)
          return ctx.is_file and vim.fs.root(ctx.buf, ".git")
        end,
        acts = function(add)
          add("G", "Open line on GitHub", function()
            Snacks.gitbrowse({ what = "permalink" })
          end)
          add("Y", "Copy GitHub permalink", function()
            Snacks.gitbrowse({ what = "permalink", open = ui.copy, notify = false })
          end)
        end,
      },
    },
  }
end

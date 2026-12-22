-- jake-stewart/multicursor.nvim: a cursor on every match of the selection or word.

---@return embark.Extension
return function()
  return {
    selection = {
      {
        name = "multicursor",
        order = 110,
        acts = function(add)
          add("m", "Multicursor on all matches", function()
            vim.cmd("normal! gv")
            require("multicursor-nvim").matchAllAddCursors()
          end)
        end,
      },
    },
    point = {
      {
        name = "multicursor",
        order = 710,
        match = function(ctx)
          return ctx.word ~= "" and not ctx.on_target
        end,
        acts = function(add)
          add("m", "Multicursor on all matches", function()
            require("multicursor-nvim").matchAllAddCursors()
          end)
        end,
      },
    },
  }
end

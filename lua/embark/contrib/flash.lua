-- folke/flash.nvim: select a treesitter node.

---@return embark.Extension
return function()
  return {
    point = {
      {
        name = "flash",
        order = 720,
        match = function(ctx)
          return ctx.word ~= "" and not ctx.on_target
        end,
        acts = function(add)
          add("S", "Select treesitter node (flash)", function()
            require("flash").treesitter()
          end)
        end,
      },
    },
  }
end

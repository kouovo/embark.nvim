-- mfussenegger/nvim-dap breakpoints; evaluation uses igorlfs/nvim-dap-view.

local function conditional_breakpoint()
  vim.ui.input({ prompt = "Breakpoint condition: " }, function(condition)
    if condition and condition ~= "" then
      require("dap").set_breakpoint(condition)
    end
  end)
end

---@return embark.Extension
return function()
  return {
    point = {
      {
        name = "dap",
        order = 510,
        match = function(ctx)
          return ctx.is_file
        end,
        acts = function(add, ctx)
          add("B", "Toggle breakpoint", function()
            require("dap").toggle_breakpoint()
          end)
          add("C", "Conditional breakpoint", conditional_breakpoint)
          -- a session can only exist once dap is loaded, so don't load it for the check
          local dap = package.loaded.dap
          if dap and dap.session() and ctx.word ~= "" then
            add("?", "Evaluate in debugger", function()
              require("dap-view").hover(ctx.word, true)
            end)
          end
        end,
      },
    },
  }
end

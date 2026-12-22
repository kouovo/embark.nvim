-- lewis6991/gitsigns.nvim: hunk at point, blame.

---@return boolean
local function on_hunk(hunks, lnum)
  for _, h in ipairs(hunks) do
    local first = h.added.start
    if lnum >= first and lnum < first + math.max(h.added.count, 1) then
      return true
    end
  end
  return false
end

---@return embark.Extension
return function()
  return {
    point = {
      {
        name = "gitsigns",
        order = 600,
        match = function(ctx)
          return vim.b[ctx.buf].gitsigns_head ~= nil
        end,
        acts = function(add, ctx)
          local gs = require("gitsigns")
          if on_hunk(gs.get_hunks(ctx.buf) or {}, ctx.lnum) then
            add("hp", "Preview git hunk", function()
              gs.preview_hunk()
            end)
            add("hs", "Stage git hunk", function()
              gs.stage_hunk()
            end)
            add("hr", "Reset git hunk", function()
              gs.reset_hunk()
            end)
          end
          add("b", "Git blame line", function()
            gs.blame_line({ full = true })
          end)
        end,
      },
    },
  }
end

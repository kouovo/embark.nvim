-- folke/sidekick.nvim: send things to an AI CLI. The picker action needs the snacks adapter.

local function send(msg)
  require("sidekick.cli").send({ msg = msg })
end

local function fix_diagnostic(message)
  send("Can you fix this diagnostic at {position}?\n" .. message)
end

---@return embark.Extension
return function()
  return {
    selection = {
      {
        name = "sidekick",
        order = 130,
        acts = function(add, ctx)
          add("a", "Send selection to AI (sidekick)", function()
            send(ctx.text)
          end)
        end,
      },
    },
    point = {
      {
        name = "sidekick_diagnostic",
        order = 210,
        acts = function(add, ctx)
          local diags = vim.diagnostic.get(ctx.buf, { lnum = ctx.lnum - 1 })
          if #diags == 0 then
            return
          end
          add("A", "Fix diagnostic with AI (sidekick)", function()
            fix_diagnostic(table.concat(
              vim.tbl_map(function(d)
                return d.message
              end, diags),
              "\n"
            ))
          end)
        end,
      },
      {
        name = "sidekick",
        order = 900,
        acts = function(add)
          add("a", "Ask AI about this (sidekick)", function()
            send("{this}")
          end)
        end,
      },
    },
    picker = {
      {
        name = "sidekick_diagnostic",
        order = 110,
        match = function(ctx)
          return ctx.source and ctx.source:match("^diagnostics") and ctx.item.raw.item
        end,
        acts = function(add, ctx)
          add(
            "A",
            "Fix with AI (sidekick)",
            ctx.after_close(function()
              require("embark.util").goto_item(ctx.item)
              fix_diagnostic(ctx.item.raw.item.message)
            end)
          )
        end,
      },
      {
        name = "sidekick",
        order = 240,
        acts = function(add, ctx)
          add("a", "Send to AI (sidekick)", function()
            require("sidekick.cli.picker.snacks").send(ctx.picker.raw)
          end)
        end,
      },
    },
    files = {
      {
        name = "sidekick",
        order = 500,
        acts = function(add, ctx)
          add("a", "Send to AI (sidekick)", function()
            send(table.concat(
              vim.tbl_map(function(e)
                return "@" .. require("embark.util").relative(e.path)
              end, ctx.sel),
              " "
            ))
          end)
        end,
      },
    },
  }
end

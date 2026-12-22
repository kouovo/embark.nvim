-- Search the web for the selection or word.

---@param opts { url: string } search URL the encoded query is appended to
---@return embark.Extension
return function(opts)
  local function search(text)
    return function()
      vim.ui.open(opts.url .. vim.uri_encode(text))
    end
  end
  return {
    selection = {
      {
        name = "web_search",
        order = 140,
        acts = function(add, ctx)
          add("s", "Search the web", search(ctx.first_line))
        end,
      },
    },
    point = {
      {
        name = "web_search",
        order = 740,
        match = function(ctx)
          return ctx.word ~= "" and not ctx.on_target
        end,
        acts = function(add, ctx)
          add("s", "Search the web", search(ctx.word))
        end,
      },
    },
  }
end

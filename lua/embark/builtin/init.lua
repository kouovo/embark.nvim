-- Built-in extension: registered through the same path as user extensions.
local target = require("embark.target")
local util = require("embark.util")

---@type embark.Extension
return {
  targets = {
    {
      name = "url",
      order = 100,
      detect = function()
        local url = target.url()
        return url and { label = url, url = url }
      end,
      open = function(found)
        vim.ui.open(found.url)
      end,
    },
    {
      name = "path",
      order = 200,
      detect = function(found)
        -- URLs and links contain path-like text
        return next(found) == nil and target.path() or nil
      end,
      open = function(found)
        util.open_path(found.path, found.is_dir)
      end,
    },
  },
  selection = require("embark.builtin.selection"),
  point = require("embark.builtin.point"),
  picker = require("embark.builtin.picker"),
  files = require("embark.builtin.files"),
}

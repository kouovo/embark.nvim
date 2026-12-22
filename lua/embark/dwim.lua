-- embark-dwim: run the default action for the thing at point, no menu.
-- Priority: selection > registered targets (URL, path, ...) > LSP definition >
-- line diagnostic > :help (lua/vim/help) > grep word.
local target = require("embark.target")
local ui = require("embark.ui")
local util = require("embark.util")

local HELP_FILETYPES = { lua = true, vim = true, help = true }

return function()
  if util.is_visual() then
    local selection = target.selection()
    util.exit_visual()
    return ui.finder().grep({ search = selection.first_line, regex = false })
  end
  if target.open() then
    return
  end

  local word = vim.fn.expand("<cword>")
  if word ~= "" and #vim.lsp.get_clients({ bufnr = 0, method = "textDocument/definition" }) > 0 then
    return ui.finder().lsp("definitions")
  end
  if #vim.diagnostic.get(0, { lnum = vim.fn.line(".") - 1 }) > 0 then
    vim.diagnostic.open_float({ scope = "line" })
    return
  end
  if word == "" then
    return ui.notify("Nothing to do here")
  end
  if HELP_FILETYPES[vim.bo.filetype] and pcall(vim.cmd.help, word) then
    return
  end
  ui.finder().grep_word(word)
end
